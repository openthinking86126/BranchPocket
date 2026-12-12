package dev.branchpocket.android.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import dev.branchpocket.android.AppViewModel
import dev.branchpocket.android.data.AIExplainRequest
import dev.branchpocket.android.data.Commit
import dev.branchpocket.android.data.CommitDetail
import dev.branchpocket.android.data.Repository
import dev.branchpocket.android.ui.theme.Brand

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CommitDetailScreen(
    model: AppViewModel,
    repository: Repository,
    commit: Commit,
    aiEnabled: Boolean = false,
) {
    val connection = model.connection
    var detail by remember { mutableStateOf<CommitDetail?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var expanded by remember { mutableStateOf(false) }
    var explaining by remember { mutableStateOf(false) }

    LaunchedEffect(repository.id, commit.hash) {
        try {
            detail = connection.client().get("v1/repositories/${repository.id}/commits/${commit.hash}")
        } catch (cancelled: kotlinx.coroutines.CancellationException) {
            throw cancelled
        } catch (failure: Exception) {
            error = failure.message
        }
    }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        topBar = {
            TopAppBar(
                title = { Text(commit.shortHash) },
                navigationIcon = {
                    IconButton(onClick = { model.pop() }) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回")
                    }
                },
                actions = {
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
        },
    ) { padding ->
        val loaded = detail
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
            contentPadding = PaddingValues(bottom = 24.dp),
        ) {
            item(key = "header") {
                Column(
                    Modifier.padding(horizontal = 16.dp, vertical = 10.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(commit.subject, style = MaterialTheme.typography.titleMedium)
                    val body = loaded?.message?.substringAfter('\n', "")?.trim().orEmpty()
                    if (body.isNotEmpty()) {
                        Text(
                            body,
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = if (expanded) Int.MAX_VALUE else 4,
                            overflow = TextOverflow.Ellipsis,
                        )
                        if (body.lines().size > 4 || body.length > 160) {
                            TextButton(onClick = { expanded = !expanded }) {
                                Text(if (expanded) "收起" else "展开全文")
                            }
                        }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            commit.author,
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                        )
                        commit.instant?.let {
                            Text("·", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            Text(
                                absoluteTime(it),
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                    Text(
                        commit.hash,
                        style = MaterialTheme.typography.labelSmall,
                        fontFamily = FontFamily.Monospace,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.4f))
            }

            when {
                loaded != null -> {
                    item(key = "files-head") {
                        Text(
                            "改动的文件 · ${loaded.files.size}",
                            style = MaterialTheme.typography.titleSmall,
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp),
                        )
                    }
                    items(loaded.files, key = { "file-${it.id}" }) { file ->
                        Row(
                            Modifier
                                .fillMaxWidth()
                                .clickable { model.push(Screen.Diff(repository, file, commit.hash, aiEnabled = aiEnabled)) }
                                .padding(horizontal = 16.dp, vertical = 9.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            StatusBadge(file.status)
                            Spacer(Modifier.width(10.dp))
                            FileLabel(file, Modifier.weight(1f))
                            LineCounts(
                                file.additions,
                                file.deletions,
                                binary = file.status != "?",
                            )
                        }
                        HorizontalDivider(
                            Modifier.padding(start = 16.dp),
                            color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.35f),
                        )
                    }
                }

                error != null -> item(key = "error") {
                    InlineMessage(error.orEmpty(), modifier = Modifier.padding(16.dp))
                }

                else -> item(key = "loading") {
                    Box(
                        Modifier
                            .fillMaxWidth()
                            .height(160.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.dp)
                    }
                }
            }
        }
    }

    if (explaining) {
        AIExplainSheet(
            connection = connection,
            repositoryId = repository.id,
            request = AIExplainRequest(commit = commit.hash),
            onDismiss = { explaining = false },
        )
    }
}
