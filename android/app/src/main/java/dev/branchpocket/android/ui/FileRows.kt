package dev.branchpocket.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import dev.branchpocket.android.data.FileChange

/** Git status letter in a tinted square: the same colour language as the iOS badge. */
@Composable
fun StatusBadge(status: String, modifier: Modifier = Modifier) {
    val color = statusColor(status)
    Box(
        modifier
            .size(22.dp)
            .clip(RoundedCornerShape(5.dp))
            .background(color.copy(alpha = 0.15f)),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            statusLetter(status),
            style = MaterialTheme.typography.labelSmall,
            fontFamily = FontFamily.Monospace,
            fontWeight = FontWeight.Bold,
            color = color,
        )
    }
}

@Composable
fun LineCounts(additions: Int?, deletions: Int?, binary: Boolean = false, modifier: Modifier = Modifier) {
    when {
        additions != null && deletions != null -> Row(
            modifier,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            if (additions > 0) {
                Text(
                    "+$additions",
                    style = MaterialTheme.typography.labelSmall,
                    color = StatusGreen,
                    fontFamily = FontFamily.Monospace,
                )
            }
            if (deletions > 0) {
                Text(
                    "−$deletions",
                    style = MaterialTheme.typography.labelSmall,
                    color = StatusRed,
                    fontFamily = FontFamily.Monospace,
                )
            }
        }

        binary -> Text(
            "二进制",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = modifier,
        )
    }
}

/** File name + directory (or "renamed from"), shared by change lists and commit details. */
@Composable
fun FileLabel(file: FileChange, modifier: Modifier = Modifier) {
    Column(modifier) {
        Text(
            file.fileName,
            style = MaterialTheme.typography.bodyMedium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        if (file.oldPath != null) {
            Text(
                "由 ${file.oldPath} 重命名",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        } else if (file.directory.isNotEmpty()) {
            Text(
                file.directory,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}
