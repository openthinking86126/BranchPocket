package dev.branchpocket.android.data

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import java.util.UUID

/**
 * The Mac this phone paired with: its address, this phone's own token, and the Mac's certificate pin.
 * Matches `ios/BranchPocket/Connection.swift` 1:1.
 */
class Connection(private val store: Store, private val scope: CoroutineScope) {

    var address by mutableStateOf(store.string("serverAddress", ""))
        private set
    var token by mutableStateOf(store.string("serverToken", ""))
        private set
    /** SHA-256 of the paired Mac's self-signed certificate, learned while pairing. */
    var pin by mutableStateOf(store.string("serverPin", ""))
        private set
    var localName by mutableStateOf(store.string("serverName"))
        private set
    /** Set when the Mac removed this phone; Home explains it and offers to pair again. */
    var unpaired by mutableStateOf(false)
        private set
    var revision by mutableStateOf(UUID.randomUUID())
        private set

    val isConfigured: Boolean get() = token.isNotEmpty() && pin.isNotEmpty()
    val deviceName: String get() = if (isConfigured) localName ?: "Mac" else "BranchPocket"

    fun save(address: String, token: String, pin: String, name: String) {
        val trimmedAddress = address.trim()
        val trimmedToken = token.trim()
        val trimmedPin = pin.trim().lowercase()
        val trimmedName = name.trim()

        // Validate by creating the client
        ApiClient.create(trimmedAddress, trimmedToken, pin = trimmedPin)

        store.put("serverAddress", trimmedAddress)
        store.put("serverToken", trimmedToken)
        store.put("serverPin", trimmedPin)
        store.put("serverName", trimmedName)

        this.address = trimmedAddress
        this.token = trimmedToken
        this.pin = trimmedPin
        this.localName = trimmedName
        this.unpaired = false
        this.revision = UUID.randomUUID()
    }

    /** The Mac rejected this phone's token (removed in its menu, or reinstalled): forget it. */
    fun forgetPairing(notice: Boolean) {
        store.put("serverToken", "")
        token = ""
        unpaired = notice
        revision = UUID.randomUUID()
    }

    fun client(): ApiClient {
        if (!isConfigured) throw ApiException("请先连接 Mac")
        return ApiClient.create(address, token, pin = pin)
    }
}
