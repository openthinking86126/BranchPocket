package dev.branchpocket.android.data

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLContext
import javax.net.ssl.X509TrustManager

data class DiscoveredMac(
    val name: String,
    val host: String,
    val port: Int,
) {
    val id: String get() = "$host:$port"
    val endpoint: String
        get() {
            val formattedHost = if (host.contains(':') && !host.startsWith("[")) "[$host]" else host
            return "https://$formattedHost:$port"
        }
}

data class PairingResult(
    val token: String,
    val name: String,
    val pin: String,
)

/**
 * Finds BranchPocket Macs on the Wi‑Fi (advertises `_branchpocket._tcp`, TXT carries host / port).
 * Mirrors iOS `MacDiscovery`.
 */
class MacDiscovery(private val context: Context) {
    var macs by mutableStateOf<List<DiscoveredMac>>(emptyList())
        private set

    private var nsdManager: NsdManager? = null
    private var discoveryListener: NsdManager.DiscoveryListener? = null
    private val discovered = mutableMapOf<String, DiscoveredMac>()

    fun start() {
        if (nsdManager != null) return
        val manager = context.applicationContext.getSystemService(Context.NSD_SERVICE) as? NsdManager ?: return
        nsdManager = manager

        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(regType: String) {}

            override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                if (serviceInfo.serviceType.contains("_branchpocket")) {
                    resolve(serviceInfo)
                }
            }

            override fun onServiceLost(serviceInfo: NsdServiceInfo) {
                val name = serviceInfo.serviceName
                synchronized(discovered) {
                    discovered.remove(name)
                    macs = discovered.values.sortedBy { it.name }
                }
            }

            override fun onDiscoveryStopped(serviceType: String) {}
            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) { stop() }
            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) { stop() }
        }

        discoveryListener = listener
        try {
            manager.discoverServices("_branchpocket._tcp", NsdManager.PROTOCOL_DNS_SD, listener)
        } catch (e: Exception) {
            stop()
        }
    }

    private fun resolve(serviceInfo: NsdServiceInfo) {
        val manager = nsdManager ?: return
        try {
            manager.resolveService(serviceInfo, object : NsdManager.ResolveListener {
                override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {}

                override fun onServiceResolved(resolved: NsdServiceInfo) {
                    val rawIp = resolved.host?.hostAddress?.let { raw ->
                        if (raw.contains('%')) raw.substringBefore('%') else raw
                    }
                    val port = resolved.port
                    val name = resolved.serviceName

                    // Read TXT attributes if available
                    val txtHost = runCatching {
                        resolved.attributes["host"]?.let { String(it, Charsets.UTF_8) }
                    }.getOrNull()
                    val txtPort = runCatching {
                        resolved.attributes["port"]?.let { String(it, Charsets.UTF_8).toIntOrNull() }
                    }.getOrNull()

                    // Prefer raw resolved IP address over Bonjour .local name because Android DNS
                    // cannot resolve mDNS .local hostnames, and local VPN/proxies may intercept them.
                    val effectiveHost = rawIp?.takeIf { it.isNotBlank() } ?: txtHost ?: return
                    val effectivePort = txtPort ?: port
                    val mac = DiscoveredMac(name = name, host = effectiveHost, port = effectivePort)

                    synchronized(discovered) {
                        discovered[mac.id] = mac
                        macs = discovered.values.sortedBy { it.name }
                    }
                }
            })
        } catch (e: Exception) {
            // Android may reject parallel resolves; ignore and continue
        }
    }

    fun stop() {
        val manager = nsdManager
        val listener = discoveryListener
        if (manager != null && listener != null) {
            runCatching { manager.stopServiceDiscovery(listener) }
        }
        nsdManager = null
        discoveryListener = null
    }
}

/**
 * Trades the 6-digit code shown on the Mac for this phone's own token, and remembers the
 * certificate SHA-256 fingerprint it saw so every later request trusts exactly that Mac.
 * Mirrors iOS `Pairing`.
 */
object Pairing {
    @Serializable
    private data class PairReply(val token: String, val name: String)

    @Serializable
    private data class PairFailure(val error: String)

    suspend fun pair(
        address: String,
        code: String,
        deviceName: String = "Android",
    ): PairingResult = withContext(Dispatchers.IO) {
        val normalized = if (!address.startsWith("http://") && !address.startsWith("https://")) {
            "https://$address"
        } else address
        val url = runCatching { (normalized.trimEnd('/') + "/v1/pair").toHttpUrl() }.getOrNull()
            ?: throw ApiException("地址无效")

        if (!url.isHttps || url.username.isNotEmpty() || url.password.isNotEmpty() ||
            url.query != null || url.fragment != null || url.encodedPath != "/v1/pair"
        ) throw ApiException("请使用 HTTPS 的 Mac 地址")
        val trustManager = CapturingTrustManager()
        val sslContext = SSLContext.getInstance("TLS").apply {
            init(null, arrayOf<X509TrustManager>(trustManager), SecureRandom())
        }
        val client = OkHttpClient.Builder()
            .followRedirects(false)
            .sslSocketFactory(sslContext.socketFactory, trustManager)
            .hostnameVerifier { _, _ -> true }
            .connectTimeout(10, TimeUnit.SECONDS)
            .readTimeout(10, TimeUnit.SECONDS)
            .build()

        val jsonBody = BranchPocketJsonOut.encodeToString(
            mapOf("code" to code.trim(), "name" to deviceName.trim())
        )
        val request = Request.Builder()
            .url(url)
            .post(jsonBody.toRequestBody("application/json".toMediaType()))
            .build()

        try {
            client.newCall(request).execute().use { response ->
                val body = response.body?.string().orEmpty()
                val pin = trustManager.fingerprint
                if (response.code == 200 && pin != null) {
                    val reply = BranchPocketJson.decodeFromString<PairReply>(body)
                    PairingResult(token = reply.token, name = reply.name, pin = pin)
                } else {
                    val failure = runCatching { BranchPocketJson.decodeFromString<PairFailure>(body).error }.getOrNull()
                    val message = failure ?: when (response.code) {
                        404 -> "Mac 上的 BranchPocket 版本过旧，请更新"
                        else -> "配对失败（${response.code}）"
                    }
                    throw ApiException(message)
                }
            }
        } catch (e: Exception) {
            if (e is ApiException) throw e
            throw ApiException(
                if (e is java.net.SocketTimeoutException || e is java.net.ConnectException) {
                    "连不上这台 Mac，请确认手机和 Mac 在同一 Wi‑Fi，且 Mac 上的 BranchPocket 正在运行"
                } else {
                    "连接失败：${e.message}"
                }
            )
        }
    }
}

/**
 * Accepts the Mac's self-signed certificate for the pairing request only and records its SHA-256.
 * Mirrors iOS `CaptureTrust`.
 */
private class CapturingTrustManager : X509TrustManager {
    var fingerprint: String? = null

    override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) = Unit

    override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {
        val leaf = chain?.firstOrNull() ?: throw CertificateException("缺少服务器证书")
        fingerprint = MessageDigest.getInstance("SHA-256").digest(leaf.encoded)
            .joinToString("") { "%02x".format(it) }
    }

    override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
}
