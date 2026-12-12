package dev.branchpocket.android.data

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import kotlinx.serialization.Serializable
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import java.io.File

/**
 * What the widgets show: written by the app after each refresh, read by the widget providers.
 * Exactly matches `ios/Shared/WidgetSnapshot.swift`.
 */
@Serializable
data class WidgetSnapshot(
    val date: Long = System.currentTimeMillis(),
    val macName: String = "Mac",
    val paired: Boolean = false,
    val items: List<WidgetSnapshotItem> = emptyList(),
    val favorites: List<String> = emptyList(),
) {
    /**
     * Uncommitted or unpushed work first, then the rest (no remote, unavailable);
     * matches iOS `attention` property.
     */
    val attention: List<WidgetSnapshotItem>
        get() {
            val all = items.filter { it.needsAttention }
            val pending: (WidgetSnapshotItem) -> Boolean = { it.available && (it.changes > 0 || it.ahead > 0) }
            return all.filter(pending) + all.filter { !pending(it) }
        }

    val favoriteItems: List<WidgetSnapshotItem>
        get() {
            val byId = items.associateBy { it.id }
            return favorites.mapNotNull { byId[it] }
        }

    companion object {
        val Unpaired = WidgetSnapshot(macName = "Mac", paired = false)
        private const val FILE_NAME = "widget-snapshot.json"

        fun load(context: Context): WidgetSnapshot? = runCatching {
            val file = File(context.filesDir, FILE_NAME)
            if (!file.exists()) return null
            BranchPocketJson.decodeFromString<WidgetSnapshot>(file.readText())
        }.getOrNull()

        fun save(context: Context, snapshot: WidgetSnapshot): Boolean = runCatching {
            val file = File(context.filesDir, FILE_NAME)
            file.writeText(BranchPocketJsonOut.encodeToString(snapshot))
            true
        }.getOrDefault(false)

        /** Triggers widget updates across all BranchPocket widgets. */
        fun notifyWidgetsChanged(context: Context) {
            val intent = Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
            context.sendBroadcast(intent)
        }
    }
}

@Serializable
data class WidgetSnapshotItem(
    val id: String,
    val name: String,
    val branch: String? = null,
    val changes: Int = 0,
    val ahead: Int = 0,
    val behind: Int = 0,
    val lastCommitDate: String? = null,
    val lastCommitSubject: String? = null,
    val available: Boolean = true,
    val hasRemote: Boolean = true,
    val needsAttention: Boolean = false,
)
