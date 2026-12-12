package dev.branchpocket.android.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Sort
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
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
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import dev.branchpocket.android.AppViewModel
import dev.branchpocket.android.data.Library
import dev.branchpocket.android.data.RepoGroup
import dev.branchpocket.android.data.Repository
import dev.branchpocket.android.ui.theme.Brand
import kotlinx.coroutines.launch
import java.text.Collator
import java.util.Locale

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun GroupScreen(model: AppViewModel, group: RepoGroup) {
    val library = model.library
    val connection = model.connection
    val scope = rememberCoroutineScope()
    var refreshing by remember { mutableStateOf(false) }
    var actionTarget by remember { mutableStateOf<Repository?>(null) }
    var picking by remember { mutableStateOf<Repository?>(null) }
    var sortMenu by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        model.assistant.repository = null
    }

    LaunchedEffect(connection.revision) {
        if (library.loadedRevision != connection.revision) library.refresh()
    }

    val sort = model.repositorySort
    val visible = remember(library.repositories, group, sort, library.groups) {
        val all = library.repositoriesIn(group)
        when (sort) {
            "name" -> all.sortedWith(compareBy(Collator.getInstance(Locale.CHINA)) { it.name })
            else -> all.sortedByDescending { it.commitInstant?.toEpochMilli() ?: 0L }
        }
    }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        topBar = {
            TopAppBar(
                title = { Text(library.title(group)) },
                navigationIcon = {
                    IconButton(onClick = { model.pop() }) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回")
                    }
                },
                actions = {
                    Box {
                        IconButton(onClick = { sortMenu = true }) {
                            Icon(Icons.Filled.Sort, contentDescription = "排序")
                        }
                        DropdownMenu(expanded = sortMenu, onDismissRequest = { sortMenu = false }) {
                            DropdownMenuItem(
                                text = { Text("最近提交") },
                                leadingIcon = { Icon(Icons.Filled.Check, null, tint = if (sort == "recent") Brand.Indigo else MaterialTheme.colorScheme.onSurfaceVariant) },
                                onClick = {
                                    sortMenu = false
                                    model.updateRepositorySort("recent")
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("名称") },
                                leadingIcon = { Icon(Icons.Filled.Check, null, tint = if (sort == "name") Brand.Indigo else MaterialTheme.colorScheme.onSurfaceVariant) },
                                onClick = {
                                    sortMenu = false
                                    model.updateRepositorySort("name")
                                },
                            )
                        }
                    }
                },
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background,
                ),
            )
        },
    ) { padding ->
        PullToRefreshBox(
            isRefreshing = refreshing,
            onRefresh = {
                refreshing = true
                scope.launch {
                    library.refresh()
                    refreshing = false
                }
            },
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
        ) {
            if (visible.isEmpty()) {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        modifier = Modifier.padding(horizontal = 28.dp),
                    ) {
                        if (group == RepoGroup.Attention) {
                            AllCleanIllustration()
                        } else {
                            EmptyBoxIllustration(group.icon, group.tint)
                        }
                        Spacer(Modifier.size(12.dp))
                        Text(
                            if (group == RepoGroup.Attention) "全部妥当" else library.title(group),
                            style = MaterialTheme.typography.titleMedium,
                        )
                        Spacer(Modifier.size(6.dp))
                        Text(
                            if (library.remainingSummaryCount > 0) {
                                "部分仓库状态尚未更新，分组结果会随更新补齐。"
                            } else {
                                library.emptyMessage(group)
                            },
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            textAlign = TextAlign.Center,
                        )
                        if (library.remainingSummaryCount > 0) {
                            TextButton(onClick = { library.refreshRemaining() }) { Text("更新剩余仓库") }
                        }
                    }
                }
                return@PullToRefreshBox
            }

            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(bottom = 24.dp),
            ) {
                if (library.remainingSummaryCount > 0 || library.summaryError != null) {
                    item(key = "status") {
                        FreshnessRow(library)
                        HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.4f))
                    }
                }
                items(visible, key = { it.id }) { repository ->
                    RepositoryRow(
                        repository = repository,
                        onClick = { model.push(Screen.Repo(repository)) },
                        onLongClick = { actionTarget = repository },
                    )
                    HorizontalDivider(
                        Modifier.padding(start = 66.dp),
                        color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.35f),
                    )
                }
            }
        }
    }

    actionTarget?.let { repository ->
        RepositoryActionsSheet(
            repository = repository,
            library = library,
            onDismiss = { actionTarget = null },
            onPickGroup = {
                actionTarget = null
                picking = repository
            },
            onRemoveFromGroup = if (group is RepoGroup.Custom) {
                {
                    actionTarget = null
                    scope.launch { library.toggle(repository, group.id) }
                }
            } else {
                null
            },
        )
    }

    picking?.let { repository ->
        GroupPickerSheet(repository = repository, library = library, onDismiss = { picking = null })
    }
}

@Composable
private fun FreshnessRow(library: Library) {
    Row(
        Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        if (library.summaryLoading) {
            CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp)
            Text(
                "正在更新状态 · ${library.updatedSummaryCount}/${library.repositories.size}",
                style = MaterialTheme.typography.labelSmall,
            )
        } else {
            Icon(
                if (library.summaryError == null) Icons.Filled.Bedtime else Icons.Filled.Warning,
                null,
                tint = if (library.summaryError == null) Brand.Violet else StatusOrange,
                modifier = Modifier.size(18.dp),
            )
            Text(
                library.summaryError ?: "${library.remainingSummaryCount} 个仓库按需更新",
                style = MaterialTheme.typography.labelSmall,
                modifier = Modifier.weight(1f),
            )
            TextButton(onClick = { library.refreshRemaining() }) {
                Text(if (library.summaryError == null) "更新剩余仓库" else "重试")
            }
        }
    }
}
