package dev.branchpocket.android.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.encodeToJsonElement
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.net.URLEncoder
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import javax.net.ssl.HostnameVerifier
import javax.net.ssl.SSLContext
import javax.net.ssl.X509TrustManager

enum class ApiErrorKind { MESSAGE, CONFLICT, BAD_REQUEST, UNAUTHORIZED }

class ApiException(message: String, val kind: ApiErrorKind = ApiErrorKind.MESSAGE) : Exception(message)

/**
 * Minimal Git-server client. Matches `ios/BranchPocket/Connection.swift`:
 * bearer token and pinned certificate SHA-256 for the direct home-network route.
 */
class ApiClient private constructor(
    private val base: String,
    val token: String,
    val pin: String,
) {
    private fun encode(value: String): String = URLEncoder.encode(value, "UTF-8")

    fun url(path: String, query: Map<String, String> = emptyMap()): HttpUrl {
        val full = buildString {
            append(base)
            append('/').append(path.trimStart('/'))
            if (query.isNotEmpty()) {
                append('?')
                append(query.toSortedMap().entries.joinToString("&") { (key, value) ->
                    "${encode(key)}=${encode(value)}"
                })
            }
        }
        return full.toHttpUrl()
    }

    private fun readRequest(path: String, query: Map<String, String>): Request =
        Request.Builder().url(url(path, query)).header("Authorization", "Bearer $token").get().build()

    suspend fun getRaw(
        path: String,
        query: Map<String, String> = emptyMap(),
        timeoutMs: Long = 90_000,
    ): String = send(readRequest(path, query), timeoutMs)

    suspend inline fun <reified T> get(
        path: String,
        query: Map<String, String> = emptyMap(),
        timeoutMs: Long = 90_000,
    ): T = BranchPocketJson.decodeFromString(getRaw(path, query, timeoutMs))

    suspend inline fun <reified B, reified T> put(path: String, body: B): T =
        BranchPocketJson.decodeFromString(putRaw(path, BranchPocketJsonOut.encodeToString(body)))

    suspend fun putRaw(path: String, json: String): String {
        val call = Request.Builder()
            .url(url(path))
            .header("Authorization", "Bearer $token")
            .put(json.toRequestBody(jsonMedia))
            .build()
        return send(call, 90_000)
    }

    suspend fun postRaw(path: String, json: String, timeoutMs: Long = 90_000): String {
        val call = Request.Builder()
            .url(url(path))
            .header("Authorization", "Bearer $token")
            .post(json.toRequestBody(jsonMedia))
            .build()
        return send(call, timeoutMs)
    }

    suspend inline fun <reified B, reified T> postJson(
        path: String,
        body: B,
        timeoutMs: Long = 90_000,
    ): T = BranchPocketJson.decodeFromString(postRaw(path, BranchPocketJsonOut.encodeToString(body), timeoutMs))

    suspend fun operate(
        id: String,
        action: String,
        revision: String,
        path: String? = null,
        message: String? = null,
    ): OperationResult = post(
        "v1/repositories/$id/operations",
        buildJsonObject {
            put("action", JsonPrimitive(action))
            put("revision", JsonPrimitive(revision))
            if (path != null) put("path", JsonPrimitive(path))
            if (message != null) put("message", JsonPrimitive(message))
        },
    )

    suspend fun branchOperation(id: String, request: BranchOperationRequest): OperationResult =
        post("v1/repositories/$id/operations", BranchPocketJsonOut.encodeToJsonElement(request))

    private suspend fun post(path: String, body: JsonElement): OperationResult =
        postJson(path, body)

    // MARK: Transport

    private suspend fun send(
        request: Request,
        timeoutMs: Long,
        client: OkHttpClient = httpClient(pin),
    ): String = withContext(Dispatchers.IO) {
        val scoped = client.newBuilder().callTimeout(timeoutMs, TimeUnit.MILLISECONDS).build()
        try {
            scoped.newCall(request).execute().use { response ->
                val body = response.body?.string().orEmpty()
                if (!response.isSuccessful) throw errorFor(response.code, body, request.method, request.url.encodedPath)
                body
            }
        } catch (e: java.io.InterruptedIOException) {
            if (request.url.encodedPath.contains("/ai/")) {
                throw ApiException("AI 响应超时。若是执行操作，可能已部分完成，请刷新后检查")
            }
            throw e
        }
    }

    private fun errorFor(code: Int, body: String, method: String, path: String = ""): ApiException {
        val failure = runCatching { BranchPocketJson.decodeFromString<ServerFailure>(body).error }.getOrNull()
        if (code == 401) {
            return ApiException("这台 Mac 已解除与本机的配对，请重新配对", ApiErrorKind.UNAUTHORIZED)
        }
        if (path.contains("/ai/")) {
            if (code == 404) return ApiException("Mac 上的 BranchPocket 版本过旧，请先更新 Mac 版")
            if (failure != null) return ApiException(failure)
        }
        if (code == 400 && method == "GET") return ApiException("请求参数错误", ApiErrorKind.BAD_REQUEST)
        if (method == "POST") {
            return ApiException(failure ?: "操作结果未知，请刷新后检查，勿重复提交")
        }
        return when (code) {
            409 -> ApiException("分组已在另一台设备上修改", ApiErrorKind.CONFLICT)
            404 -> ApiException("找不到该仓库或提交，可能已被移动，请下拉刷新")
            504 -> ApiException("Git 操作超时，仓库可能过大")
            else -> ApiException(failure ?: "请求失败（$code），请检查 Mac 服务")
        }
    }

    companion object {
        val jsonMedia = "application/json".toMediaType()

        fun create(
            address: String,
            token: String,
            pin: String,
        ): ApiClient {
            val trimmed = address.trim()
            val url = runCatching { trimmed.toHttpUrl() }.getOrNull()
            if (url == null || url.scheme != "https" || url.host.isBlank() ||
                url.username.isNotEmpty() || url.password.isNotEmpty() ||
                url.query != null || url.fragment != null || url.encodedPath != "/"
            ) {
                throw ApiException("Mac 地址无效，请重新配对")
            }
            if (token.isBlank()) throw ApiException("请先连接 Mac")
            if (pin.isBlank()) throw ApiException("证书指纹缺失，请重新配对")
            return ApiClient(trimmed.trimEnd('/'), token.trim(), pin.trim().lowercase())
        }

        private val baseClient: OkHttpClient = OkHttpClient.Builder()
            .followRedirects(false)
            .followSslRedirects(false)
            .connectTimeout(10, TimeUnit.SECONDS)
            .readTimeout(90, TimeUnit.SECONDS)
            .writeTimeout(60, TimeUnit.SECONDS)
            .build()

        private val pinnedClients = ConcurrentHashMap<String, OkHttpClient>()

        fun httpClient(pin: String): OkHttpClient =
            pinnedClients.getOrPut(pin.lowercase()) { pinnedClient(pin) }

        /**
         * Trust exactly one self-signed certificate, identified by its SHA-256 — the same rule
         * iOS applies through `PinnedTrust`. Hostname checking is skipped on purpose: the certificate
         * was issued for whatever `.local` name or IP the computer had, and the pin is the identity.
         */
        fun pinnedClient(fingerprint: String): OkHttpClient {
            val manager = PinnedTrustManager(fingerprint)
            val context = SSLContext.getInstance("TLS")
            context.init(null, arrayOf<X509TrustManager>(manager), SecureRandom())
            val verifier = HostnameVerifier { _, _ -> true }
            return baseClient.newBuilder()
                .sslSocketFactory(context.socketFactory, manager)
                .hostnameVerifier(verifier)
                .build()
        }
    }
}

private class PinnedTrustManager(private val fingerprint: String) : X509TrustManager {
    override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) = Unit

    override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {
        val leaf = chain?.firstOrNull() ?: throw CertificateException("缺少服务器证书")
        val digest = MessageDigest.getInstance("SHA-256").digest(leaf.encoded)
            .joinToString("") { "%02x".format(it) }
        if (!digest.equals(fingerprint, ignoreCase = true)) {
            throw CertificateException("证书指纹不匹配")
        }
    }

    override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
}

object AI {
    /** DeepSeek plus the Mac's read-only tool loop can take a while (matches iOS AI.timeout). */
    const val TIMEOUT_MS = 150_000L

    /** A confirmed plan may run several Git operations on the Mac (matches iOS AI.executeTimeout). */
    const val EXECUTE_TIMEOUT_MS = 30 * 60 * 1000L
}
