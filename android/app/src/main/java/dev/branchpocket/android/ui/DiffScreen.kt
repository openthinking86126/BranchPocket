package dev.branchpocket.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.WrapText
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.branchpocket.android.AppViewModel
import dev.branchpocket.android.data.AIExplainRequest
import dev.branchpocket.android.data.DiffResponse
import dev.branchpocket.android.data.FileChange
import dev.branchpocket.android.data.Repository
import dev.branchpocket.android.ui.theme.Brand

/** Unified diff → display lines with old/new numbers; file headers are dropped. */
data class DiffLine(
    val kind: Kind,
    val text: String,
    val old: Int? = null,
    val new: Int? = null,
    val id: Int = 0,
) {
    enum class Kind { Hunk, Added, Removed, Context, Note }
}

private val hunkPattern = Regex("^@@ -(\\d+)(?:,\\d+)? \\+(\\d+)(?:,\\d+)? @@ ?(.*)")

fun parseDiff(diff: String): List<DiffLine> {
    val result = mutableListOf<DiffLine>()
    var old = 0
    var new = 0
    var inHunk = false

    fun add(kind: DiffLine.Kind, text: String, oldLine: Int? = null, newLine: Int? = null) {
        result += DiffLine(kind, text, oldLine, newLine, result.size)
    }

    val rows = diff.split("\n").toMutableList()
    if (rows.lastOrNull()?.isEmpty() == true) rows.removeAt(rows.lastIndex)
    for (row in rows) {
        val match = hunkPattern.find(row)
        when {
            row.startsWith("diff --git ") -> inHunk = false
            match != null -> {
                old = match.groupValues[1].toIntOrNull() ?: 0
                new = match.groupValues[2].toIntOrNull() ?: 0
                inHunk = true
                val section = match.groupValues[3]
                add(DiffLine.Kind.Hunk, if (section.isEmpty()) "···" else section)
            }
            !inHunk -> {
                if (row.startsWith("Binary files")) add(DiffLine.Kind.Note, "二进制文件，无法显示文本差异")
                else if (row.startsWith("[Output truncated")) add(DiffLine.Kind.Note, "输出超过 2 MiB，已截断")
            }
            row.startsWith("+") -> {
                add(DiffLine.Kind.Added, row.drop(1), newLine = new)
                new += 1
            }
            row.startsWith("-") -> {
                add(DiffLine.Kind.Removed, row.drop(1), oldLine = old)
                old += 1
            }
            row.startsWith("\\") -> add(DiffLine.Kind.Note, "文件末尾没有换行")
            row.startsWith("[Output truncated") -> add(DiffLine.Kind.Note, "输出超过 2 MiB，已截断")
            else -> {
                add(DiffLine.Kind.Context, row.drop(1), oldLine = old, newLine = new)
                old += 1
                new += 1
            }
        }
    }
    return result
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DiffScreen(
    model: AppViewModel,
    repository: Repository,
    file: FileChange,
    commit: String?,
    aiEnabled: Boolean = false,
) {
    val connection = model.connection
    var lines by remember { mutableStateOf<List<DiffLine>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var wraps by rememberSaveable { mutableStateOf(true) }
    var explaining by remember { mutableStateOf(false) }

    LaunchedEffect(repository.id, file.id, commit) {
        try {
            val query = buildMap {
                put("path", file.path)
                file.oldPath?.let { put("oldPath", it) }
                commit?.let { put("commit", it) }
                if (file.kind == "staged") put("staged", "1")
            }
            val response: DiffResponse = connection.client().get("v1/repositories/${repository.id}/diff", query)
            lines = parseDiff(response.diff)
        } catch (cancelled: kotlinx.coroutines.CancellationException) {
            throw cancelled
        } catch (failure: Exception) {
            error = failure.message
        }
    }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        topBar = {
            Column {
                TopAppBar(
                    title = {
                        Text(file.fileName, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    },
                    navigationIcon = {
                        IconButton(onClick = { model.pop() }) {
                            Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回")
                        }
                    },
                    actions = {
                        IconButton(onClick = { wraps = !wraps }) {
                            Icon(
                                Icons.Filled.WrapText,
                                contentDescription = if (wraps) "不换行" else "自动换行",
                                tint = if (wraps) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        if (aiEnabled) {
                            IconButton(onClick = { explaining = true }) {
                                Icon(Icons.Filled.AutoAwesome, contentDescription = "AI 解释")
                            }
                        }
                    },
                    colors = TopAppBarDefaults.topAppBarColors(
                        containerColor = MaterialTheme.colorScheme.background,
                    ),
                )
                Surface(color = MaterialTheme.colorScheme.surfaceContainerHigh) {
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            file.path,
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                        Spacer(Modifier.width(8.dp))
                        LineCounts(file.additions, file.deletions)
                    }
                }
                HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.4f))
            }
        },
    ) { padding ->
        val loaded = lines
        when {
            loaded == null && error != null -> Box(
                Modifier
                    .fillMaxSize()
                    .padding(padding),
                contentAlignment = Alignment.Center,
            ) {
                IllustratedEmpty(
                    title = "无法读取差异",
                    description = error,
                    illustration = { EmptyBoxIllustration(Icons.Filled.Warning, Brand.Coral) },
                )
            }

            loaded == null -> Box(
                Modifier
                    .fillMaxSize()
                    .padding(padding),
                contentAlignment = Alignment.Center,
            ) {
                CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.dp)
            }

            loaded.isEmpty() -> Box(
                Modifier
                    .fillMaxSize()
                    .padding(padding),
                contentAlignment = Alignment.Center,
            ) {
                IllustratedEmpty(
                    title = "没有可显示的文本差异",
                    description = "可能只修改了文件权限。",
                    illustration = { EmptyBoxIllustration(Icons.Filled.Edit, Brand.Violet) },
                )
            }

            wraps -> LazyColumn(Modifier.padding(padding)) {
                items(loaded, key = { it.id }) { line -> DiffLineRow(line, wraps = true) }
                if (loaded.size > LineLimit) {
                    item(key = "limit") {
                        Text(
                            "仅显示前 $LineLimit 行，共 ${loaded.size} 行",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(16.dp),
                        )
                    }
                }
            }

            else -> {
                val widest = loaded.maxOfOrNull { it.text.length } ?: 40
                val contentWidth = (widest.coerceIn(40, 400) * 7 + 110).dp
                Row(
                    Modifier
                        .fillMaxSize()
                        .padding(padding)
                        .horizontalScroll(rememberScrollState()),
                ) {
                    LazyColumn(Modifier.width(contentWidth)) {
                        items(loaded, key = { it.id }) { line -> DiffLineRow(line, wraps = false) }
                    }
                }
            }
        }
    }

    if (explaining) {
        AIExplainSheet(
            connection = connection,
            repositoryId = repository.id,
            request = AIExplainRequest(
                commit = commit,
                path = file.path,
                oldPath = file.oldPath,
                staged = if (commit == null) file.kind == "staged" else null,
            ),
            onDismiss = { explaining = false },
        )
    }
}

private const val LineLimit = 5000

@Composable
private fun DiffLineRow(line: DiffLine, wraps: Boolean) {
    val background = when (line.kind) {
        DiffLine.Kind.Added -> StatusGreen.copy(alpha = 0.14f)
        DiffLine.Kind.Removed -> StatusRed.copy(alpha = 0.14f)
        DiffLine.Kind.Hunk -> Brand.Indigo.copy(alpha = 0.08f)
        else -> Color.Transparent
    }
    val style = MaterialTheme.typography.labelMedium.copy(
        fontFamily = FontFamily.Monospace,
        fontSize = 11.sp,
        lineHeight = 15.sp,
    )
    Row(
        Modifier
            .fillMaxWidth()
            .background(background)
            .padding(vertical = 1.dp),
        verticalAlignment = Alignment.Top,
    ) {
        if (line.kind == DiffLine.Kind.Hunk || line.kind == DiffLine.Kind.Note) {
            Text(
                line.text,
                style = style,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = if (wraps) Int.MAX_VALUE else 1,
                softWrap = wraps,
                modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
            )
        } else {
            Text(
                line.old?.toString() ?: "",
                style = style,
                color = MaterialTheme.colorScheme.outline,
                textAlign = TextAlign.End,
                modifier = Modifier
                    .width(36.dp)
                    .padding(end = 4.dp),
            )
            Text(
                line.new?.toString() ?: "",
                style = style,
                color = MaterialTheme.colorScheme.outline,
                textAlign = TextAlign.End,
                modifier = Modifier
                    .width(36.dp)
                    .padding(end = 4.dp),
            )
            Text(
                when (line.kind) {
                    DiffLine.Kind.Added -> "+"
                    DiffLine.Kind.Removed -> "−"
                    else -> ""
                },
                style = style,
                color = when (line.kind) {
                    DiffLine.Kind.Added -> StatusGreen
                    DiffLine.Kind.Removed -> StatusRed
                    else -> MaterialTheme.colorScheme.outline
                },
                textAlign = TextAlign.Center,
                modifier = Modifier.width(16.dp),
            )
            Text(
                line.text.ifEmpty { " " },
                style = style,
                color = MaterialTheme.colorScheme.onSurface,
                softWrap = wraps,
                maxLines = if (wraps) Int.MAX_VALUE else 1,
                modifier = Modifier.padding(end = 8.dp),
            )
        }
    }
}
