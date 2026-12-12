package dev.branchpocket.android.data

import android.content.Context
import android.content.SharedPreferences
import java.security.MessageDigest

/** App-private storage excluded from system backup. */
class Store(context: Context) {

    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences("dev.branchpocket.android", Context.MODE_PRIVATE)

    fun string(key: String): String? = prefs.getString(key, null)

    fun string(key: String, fallback: String): String = prefs.getString(key, fallback) ?: fallback

    fun put(key: String, value: String?) {
        prefs.edit().apply {
            if (value == null) remove(key) else putString(key, value)
        }.apply()
    }

    fun bool(key: String, fallback: Boolean = false): Boolean = prefs.getBoolean(key, fallback)

    fun putBool(key: String, value: Boolean) {
        prefs.edit().putBoolean(key, value).apply()
    }
}

fun sha256Hex(value: String): String =
    MessageDigest.getInstance("SHA-256").digest(value.encodeToByteArray())
        .joinToString("") { "%02x".format(it) }
