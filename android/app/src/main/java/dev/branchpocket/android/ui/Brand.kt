package dev.branchpocket.android.ui

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.filled.CloudOff
import androidx.compose.material.icons.filled.Computer
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.Inbox
import androidx.compose.material.icons.filled.Lan
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Warning
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import dev.branchpocket.android.data.RepoGroup
import dev.branchpocket.android.ui.theme.Brand
import dev.branchpocket.android.ui.theme.Ink

/** Icons mirror the SF Symbols used by the iOS app, mapped to the Material set. */
val RepoGroup.icon: ImageVector
    get() = when (this) {
        RepoGroup.Favorites -> Icons.Filled.Star
        RepoGroup.Attention -> Icons.Filled.Warning
        RepoGroup.Active -> Icons.Filled.Schedule
        RepoGroup.Stale -> Icons.Filled.Bedtime
        RepoGroup.All -> Icons.Filled.Inbox
        is RepoGroup.Folder -> Icons.Filled.Computer
        is RepoGroup.Source -> if (source == null) Icons.Filled.CloudOff else Icons.Filled.Lan
        RepoGroup.OtherSources -> Icons.Filled.MoreHoriz
        is RepoGroup.Custom -> Icons.Filled.Folder
    }

val RepoGroup.tint: Color
    get() = when (this) {
        RepoGroup.Favorites -> Brand.Sun
        RepoGroup.Attention -> Brand.Coral
        RepoGroup.Active -> Brand.Teal
        RepoGroup.Stale -> Ink.Stale
        RepoGroup.All, is RepoGroup.Custom -> Brand.Indigo
        is RepoGroup.Folder -> Brand.colorFor(root.substringAfterLast('/'))
        is RepoGroup.Source -> if (source == null) Ink.Stale else Brand.Violet
        RepoGroup.OtherSources -> Ink.Stale
    }

/** Git status letters → the same colour language as the iOS badge. */
fun statusColor(status: String): Color = when (status) {
    "A", "?" -> StatusGreen
    "D" -> StatusRed
    "R", "C" -> StatusBlue
    "U" -> StatusPurple
    else -> StatusOrange
}

fun statusDescription(status: String): String = when (status) {
    "A" -> "新增"
    "?" -> "未跟踪"
    "D" -> "删除"
    "R" -> "重命名"
    "C" -> "复制"
    "U" -> "冲突"
    "T" -> "类型变更"
    else -> "修改"
}

fun statusLetter(status: String): String = if (status == "?") "U" else status

val StatusGreen = Color(0xFF2FA36B)
val StatusRed = Color(0xFFDE5A50)
val StatusBlue = Color(0xFF3E7BE0)
val StatusPurple = Color(0xFF9660CF)
val StatusOrange = Color(0xFFDE8B2E)
