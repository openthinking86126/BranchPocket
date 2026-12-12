package dev.branchpocket.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.AddCircleOutline
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.CloudSync
import androidx.compose.material.icons.filled.CreateNewFolder
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.RemoveCircleOutline
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import dev.branchpocket.android.AppViewModel
import dev.branchpocket.android.data.AI
import dev.branchpocket.android.data.AICommitMessage
import dev.branchpocket.android.data.Branch
import dev.branchpocket.android.data.Commit
import dev.branchpocket.android.data.FileChange
import dev.branchpocket.android.data.Repository
import dev.branchpocket.android.data.RepositoryDetail
import dev.branchpocket.android.ui.theme.Brand
import kotlinx.coroutines.launch

private const val TabChanges = 0
private const val TabCommits = 1
private const val TabBranches = 2

/** Same rules as `GitOperationAvailability` on iOS: the reason doubles as the helper caption. */
private class Availability(val detail: RepositoryDetail) {
    val stagedCount: Int get() = detail.files.count { it.kind == "staged" }

    fun reason(action: String): String? {
        if (detail.writable == false) return "设备只读，请在 Mac 上允许写入后刷新。"
        if (detail.revision == null) return "请更新电脑上的 BranchPocket 服务后使用 Git 操作。"
        if (action == "fetch") return null
        if (action == "commit") {
            if (detail.files.any { it.kind == "conflict" }) return "请先在电脑上解决冲突。"
            return if (stagedCount == 0) "先点击文件旁的加号，将要提交的改动加入暂存区。" else null
        }
        if (detail.branch == null || detail.upstream == null) return "请先在电脑上为当前分支设置上游。"
        if (action == "pull") {
            if (detail.files.isNotEmpty()) return "拉取前请先提交或在电脑上处理工作区改动。"
            if (detail.ahead > 0 && detail.behind > 0) return "分支已分叉，请在电脑上合并或变基。"
        }
        if (action == "push" && detail.behind > 0) return "推送前请先处理落后的远程提交。"
        return null
    }
}

private fun operationTitle(action: String): String = when (action) {
    "fetch" -> "获取远程更新 (fetch)"
    "pull" -> "拉取 (pull)"
    "push" -> "推送 (push)"
    "commit" -> "提交 (commit)"
    "stage" -> "暂存"
    "unstage" -> "取消暂存"
    else -> action
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun RepositoryScreen(model: AppViewModel, repository: Repository) {
    val library = model.library
    val connection = model.connection
    val scope = rememberCoroutineScope()

    var detail by remember(repository.id) { mutableStateOf<RepositoryDetail?>(null) }
    var loading by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var tab by rememberSaveable { mutableIntStateOf(TabChanges) }
    var operating by remember { mutableStateOf(false) }
    var operationMessage by remember { mutableStateOf<String?>(null) }
    var confirming by remember { mutableStateOf<String?>(null) }
    var commitDraft by remember { mutableStateOf<CommitDraft?>(null) }
    var commitMessage by rememberSaveable { mutableStateOf("") }
    var submittingCommit by remember { mutableStateOf(false) }
    var commitFailure by remember { mutableStateOf<String?>(null) }
    var branchContext by remember { mutableStateOf<BranchContext?>(null) }
    var picking by remember { mutableStateOf(false) }

    suspend fun load() {
        loading = true
        try {
            val loaded: RepositoryDetail = connection.client().get("v1/repositories/${repository.id}")
            detail = loaded
            error = null
        } catch (failure: kotlinx.coroutines.CancellationException) {
            throw failure
        } catch (failure: Exception) {
            error = failure.message
        } finally {
            loading = false
        }
    }

    suspend fun perform(
        action: String,
        path: String? = null,
        revisionOverride: String? = null,
        message: String? = null,
    ): Boolean {
        val revision = revisionOverride ?: detail?.revision ?: return false
        if (operating) return false
        operating = true
        operationMessage = null
        val success = try {
            val result = connection.client().operate(repository.id, action, revision, path, message)
            operationMessage = operationTitle(action) + "：" + result.message
            if (action == "commit") commitMessage = ""
            true
        } catch (failure: Exception) {
            operationMessage = (failure.message ?: "操作失败") + "\n请检查刷新后的状态再重试。"
            false
        } finally {
            operating = false
        }
        load()
        library.refresh()
        return success
    }

    LaunchedEffect(repository.id, connection.revision) {
        model.assistant.repository = repository
        library.didVisit(repository)
        load()
    }

    LaunchedEffect(model.assistant.executions[repository.id]) {
        if (detail != null) {
            load()
        }
    }

    val current = detail
    val availability = current?.let { Availability(it) }
    val canBranch = current?.branchOperations == true

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        topBar = {
            Column {
                TopAppBar(
                    title = {
                        Text(repository.name, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    },
                    navigationIcon = {
                        IconButton(onClick = { model.pop() }) {
                            Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回")
                        }
                    },
                    actions = {
                        val favorite = library.isFavorite(repository)
                        IconButton(onClick = { scope.launch { library.toggleFavorite(repository) } }) {
                            Icon(
                                if (favorite) Icons.Filled.Star else Icons.Filled.StarBorder,
                                contentDescription = if (favorite) "移出常用" else "加入常用",
                                tint = if (favorite) Color(0xFFF2B21B) else MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        IconButton(onClick = { picking = true }) {
                            Icon(Icons.Filled.CreateNewFolder, contentDescription = "添加到分组")
                        }
                    },
                    colors = TopAppBarDefaults.topAppBarColors(
                        containerColor = MaterialTheme.colorScheme.background,
                    ),
                )
                if (current != null) {
                    TabRow(
                        selectedTabIndex = tab,
                        containerColor = MaterialTheme.colorScheme.background,
                    ) {
                        Tab(
                            selected = tab == TabChanges,
                            onClick = { tab = TabChanges },
                            text = { Text("改动 ${current.files.map { it.path }.distinct().size}") },
                        )
                        Tab(selected = tab == TabCommits, onClick = { tab = TabCommits }, text = { Text("提交") })
                        Tab(selected = tab == TabBranches, onClick = { tab = TabBranches }, text = { Text("分支") })
                    }
                }
            }
        },
        bottomBar = {
            if (current?.writable == false) {
                Text("只读模式 · 在 Mac 上允许写入后刷新", modifier = Modifier.navigationBarsPadding().padding(16.dp))
            } else if (current != null) {
                Surface(color = MaterialTheme.colorScheme.surfaceContainerLow, tonalElevation = 3.dp) {
                    Column(
                        Modifier
                            .fillMaxWidth()
                            .navigationBarsPadding()
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            SyncButton("拉取", Icons.Filled.ArrowDownward, enabled = !operating && !loading && availability?.reason("pull") == null) {
                                confirming = "pull"
                            }
                            SyncButton("推送", Icons.Filled.ArrowUpward, enabled = !operating && !loading && canBranch &&
                                (current.branch != null && current.remotes.orEmpty().isNotEmpty())) {
                                branchContext = BranchContext(BranchAction.Push, current, branch = current.branch)
                            }
                            SyncButton("获取", Icons.Filled.CloudSync, enabled = !operating && !loading && availability?.reason("fetch") == null) {
                                confirming = "fetch"
                            }
                        }
                        if (tab == TabChanges) {
                            Button(
                                onClick = {
                                    val revision = current.revision ?: return@Button
                                    commitDraft = CommitDraft(
                                        branch = current.branch ?: "分离的 HEAD",
                                        revision = revision,
                                        files = current.files.filter { it.kind == "staged" },
                                    )
                                },
                                modifier = Modifier.fillMaxWidth(),
                                enabled = !operating && !loading && availability?.reason("commit") == null,
                            ) {
                                Text("提交已暂存的 ${availability?.stagedCount ?: 0} 个文件…")
                            }
                            Text(
                                availability?.reason("commit") ?: "仅提交暂存区内容；提交后可从上方推送。",
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                }
            }
        },
    ) { padding ->
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
            contentPadding = PaddingValues(bottom = 20.dp),
        ) {
            item(key = "header") {
                HeaderBlock(
                    repository = repository,
                    detail = current,
                    error = error,
                    loading = loading,
                    onRetry = { scope.launch { load() } },
                )
            }

            val children = library.childrenOf(repository)
            if (children.isNotEmpty()) {
                item(key = "children-header") {
                    SectionTitleRow("包含的仓库 · ${children.size}")
                }
                items(children, key = { "child-${it.id}" }) { child ->
                    RepositoryRow(repository = child, onClick = { model.push(Screen.Repo(child)) })
                    HorizontalDivider(Modifier.padding(start = 16.dp), color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.4f))
                }
            }

            if (operating || operationMessage != null) {
                item(key = "operation") {
                    Column(
                        Modifier.padding(horizontal = 16.dp, vertical = 10.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        if (operating) {
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp)
                                Text("正在执行 Git 操作…", style = MaterialTheme.typography.bodySmall)
                            }
                        }
                        operationMessage?.let { InlineMessage(it, tone = StatusBlue, icon = Icons.Filled.CloudSync) }
                    }
                }
            }

            if (current == null) {
                if (error != null) {
                    item(key = "load-error") {
                        InlineMessage(error.orEmpty(), modifier = Modifier.padding(16.dp))
                    }
                } else {
                    item(key = "loading") {
                        Box(
                            Modifier
                                .fillMaxWidth()
                                .height(180.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.dp)
                        }
                    }
                }
                return@LazyColumn
            }

            when (tab) {
                TabChanges -> changesSection(
                    detail = current,
                    onOpen = { file -> model.push(Screen.Diff(repository, file, null, aiEnabled = current.ai == true)) },
                    onToggleStage = { file, action -> scope.launch { perform(action, path = file.path) } },
                    operating = operating,
                )

                TabCommits -> commitsSection(
                    detail = current,
                    onOpen = { commit -> model.push(Screen.CommitDetail(repository, commit, aiEnabled = current.ai == true)) },
                )

                else -> branchesSection(
                    detail = current,
                    enabled = canBranch && !operating && !loading,
                    onCreate = { branchContext = BranchContext(BranchAction.Create, current) },
                    onLocalAction = { action, branch -> branchContext = BranchContext(action, current, branch = branch) },
                    onRemote = { branch -> branchContext = BranchContext(BranchAction.Track, current, remoteBranch = branch.name) },
                )
            }
        }
    }

    if (picking) {
        GroupPickerSheet(repository = repository, library = library, onDismiss = { picking = false })
    }

    branchContext?.let { context ->
        BranchSheet(
            context = context,
            repository = repository,
            library = library,
            onDismiss = { branchContext = null },
            onFinished = {
                load()
                library.refresh()
            },
        )
    }

    commitDraft?.let { draft ->
        CommitSheet(
            draft = draft,
            initialMessage = commitMessage,
            submitting = submittingCommit,
            failure = commitFailure,
            onGenerateAiMessage = if (current?.ai == true) {
                suspend {
                    val response: AICommitMessage = connection.client().postJson(
                        "v1/repositories/${repository.id}/ai/commit-message",
                        emptyMap<String, String>(),
                        AI.TIMEOUT_MS,
                    )
                    response.message
                }
            } else null,
            onDismiss = { if (!submittingCommit) commitDraft = null },
            onSubmit = { message ->
                commitMessage = message
                commitFailure = null
                submittingCommit = true
                scope.launch {
                    val success = perform("commit", revisionOverride = draft.revision, message = message)
                    submittingCommit = false
                    if (success) {
                        commitDraft = null
                    } else {
                        commitFailure = "提交未确认成功。请返回查看操作结果和最新状态，避免重复提交。"
                    }
                }
            },
        )
    }

    confirming?.let { action ->
        AlertDialog(
            onDismissRequest = { confirming = null },
            title = { Text("确认 ${operationTitle(action)}") },
            text = {
                Text(
                    when (action) {
                        "fetch" -> "获取所有远程的最新状态，不合并到当前工作分支。"
                        "pull" -> "从 ${current?.upstream ?: "上游"} 拉取并快进合并到 ${current?.branch ?: repository.name}。分叉时停止，不自动合并。"
                        else -> "将当前分支的本地提交推送到 ${current?.upstream ?: "上游"}，不会强制覆盖远程历史。"
                    },
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    confirming = null
                    scope.launch {
                        if (action == "pull") perform("pull") else perform(action)
                    }
                }) { Text(operationTitle(action)) }
            },
            dismissButton = { TextButton(onClick = { confirming = null }) { Text("取消") } },
        )
    }
}

@Composable
private fun HeaderBlock(
    repository: Repository,
    detail: RepositoryDetail?,
    error: String?,
    loading: Boolean,
    onRetry: () -> Unit,
) {
    Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 12.dp)) {
        Row(verticalAlignment = Alignment.Top) {
            RepositoryAvatar(repository.name, size = 44.dp)
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                when {
                    detail != null -> BranchLabel(detail.branch, ahead = detail.ahead, behind = detail.behind)
                    repository.hasSummary -> BranchLabel(
                        repository.branch,
                        ahead = repository.ahead ?: 0,
                        behind = repository.behind ?: 0,
                    )
                    else -> Text(
                        "正在读取分支…",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                val upstream = detail?.upstream ?: repository.upstream
                if (upstream != null) {
                    Text(
                        "→ $upstream",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                    )
                }
                Text(
                    repository.path,
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                if (error != null && detail != null) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        Icon(Icons.Filled.Warning, null, tint = StatusOrange, modifier = Modifier.size(14.dp))
                        Text(error, style = MaterialTheme.typography.labelSmall, color = StatusOrange)
                    }
                }
                if (detail == null && error != null) {
                    TextButton(onClick = onRetry) { Text("重试") }
                }
            }
        }
    }
}

@Composable
private fun SectionTitleRow(title: String) {
    Text(
        title,
        style = MaterialTheme.typography.titleSmall,
        modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 6.dp),
    )
}

@Composable
private fun RowScope.SyncButton(
    title: String,
    icon: ImageVector,
    enabled: Boolean,
    onClick: () -> Unit,
) {
    FilledTonalButton(
        onClick = onClick,
        enabled = enabled,
        modifier = Modifier.weight(1f),
        contentPadding = PaddingValues(horizontal = 8.dp, vertical = 10.dp),
    ) {
        Icon(icon, null, modifier = Modifier.size(16.dp))
        Spacer(Modifier.width(5.dp))
        Text(title, maxLines = 1)
    }
}

private fun LazyListScope.changesSection(
    detail: RepositoryDetail,
    onOpen: (FileChange) -> Unit,
    onToggleStage: (FileChange, String) -> Unit,
    operating: Boolean,
) {
    if (detail.files.isEmpty()) {
        item(key = "clean") {
            Box(
                Modifier
                    .fillMaxWidth()
                    .padding(vertical = 40.dp),
                contentAlignment = Alignment.Center,
            ) {
                IllustratedEmpty(
                    title = "工作区干净",
                    description = "没有未提交的改动。",
                    illustration = { AllCleanIllustration() },
                )
            }
        }
        return
    }
    listOf(
        "conflict" to "冲突",
        "staged" to "已暂存",
        "unstaged" to "未暂存",
        "untracked" to "未跟踪",
    ).forEach { (kind, title) ->
        val files = detail.files.filter { it.kind == kind }
        if (files.isEmpty()) return@forEach
        item(key = "head-$kind") {
            Row(
                Modifier
                    .fillMaxWidth()
                    .padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    "$title · ${files.size}",
                    style = MaterialTheme.typography.titleSmall,
                )
                Spacer(Modifier.weight(1f))
                if (kind == "staged") {
                    Text(
                        "${files.size} 个文件将进入本次提交",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
        items(files, key = { "$kind-${it.path}" }) { file ->
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable(enabled = kind != "untracked" && kind != "conflict") { onOpen(file) }
                    .padding(start = 16.dp, end = 6.dp, top = 8.dp, bottom = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                StatusBadge(file.status)
                Spacer(Modifier.width(10.dp))
                FileLabel(file, Modifier.weight(1f))
                LineCounts(
                    file.additions,
                    file.deletions,
                    binary = file.status != "?" && kind != "conflict",
                )
                if (kind != "conflict" && detail.revision != null) {
                    val action = if (kind == "staged") "unstage" else "stage"
                    IconButton(onClick = { onToggleStage(file, action) }, enabled = !operating) {
                        Icon(
                            if (kind == "staged") Icons.Filled.RemoveCircleOutline else Icons.Filled.AddCircleOutline,
                            contentDescription = operationTitle(action) + " " + file.path,
                            tint = if (kind == "staged") StatusOrange else MaterialTheme.colorScheme.primary,
                        )
                    }
                } else {
                    Spacer(Modifier.width(6.dp))
                }
            }
            HorizontalDivider(
                Modifier.padding(start = 16.dp),
                color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.35f),
            )
        }
        item(key = "foot-$kind") {
            val hint = if (detail.writable == false) "设备只读" else when (kind) {
                "untracked" -> "新文件暂存后才会包含在提交中。"
                "unstaged" -> "点击加号选择本次要提交的改动。"
                "staged" -> "这些改动将包含在下一次提交中；减号仅取消暂存，保留工作区内容。"
                else -> "请先在电脑上解决冲突，再刷新。"
            }
            Text(
                hint,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 6.dp, bottom = 4.dp),
            )
        }
    }
}

private fun LazyListScope.commitsSection(detail: RepositoryDetail, onOpen: (Commit) -> Unit) {
    if (detail.commits.isEmpty()) {
        item(key = "no-commits") {
            Box(
                Modifier
                    .fillMaxWidth()
                    .padding(vertical = 40.dp),
                contentAlignment = Alignment.Center,
            ) {
                illustratedPlaceholder("暂无提交")
            }
        }
        return
    }
    items(detail.commits, key = { "commit-${it.hash}" }) { commit ->
        Column(
            Modifier
                .fillMaxWidth()
                .clickable { onOpen(commit) }
                .padding(horizontal = 16.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Text(
                commit.subject,
                style = MaterialTheme.typography.bodyMedium,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    commit.shortHash,
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    fontFamily = androidx.compose.ui.text.font.FontFamily.Monospace,
                )
                Text(
                    commit.author,
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                Spacer(Modifier.weight(1f))
                commit.instant?.let {
                    Text(
                        relativeTime(it),
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
        HorizontalDivider(
            Modifier.padding(start = 16.dp),
            color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.35f),
        )
    }
    if (detail.commits.size >= 100) {
        item(key = "commit-foot") {
            Text(
                "显示最近 100 个提交",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(16.dp),
            )
        }
    }
}

@Composable
private fun illustratedPlaceholder(title: String) {
    IllustratedEmpty(
        title = title,
        illustration = {
            EmptyBoxIllustration(Icons.Filled.CloudSync, Brand.Violet)
        },
    )
}

private fun LazyListScope.branchesSection(
    detail: RepositoryDetail,
    enabled: Boolean,
    onCreate: () -> Unit,
    onLocalAction: (BranchAction, String) -> Unit,
    onRemote: (Branch) -> Unit,
) {
    val local = detail.branches.filter { !it.remote }
    val remote = detail.branches.filter { it.remote }

    item(key = "branch-create") {
        Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
            FilledTonalButton(onClick = onCreate, enabled = enabled, modifier = Modifier.fillMaxWidth()) {
                Icon(Icons.Filled.AddCircleOutline, null, Modifier.size(18.dp))
                Spacer(Modifier.width(6.dp))
                Text("新建分支")
            }
            if (detail.branchOperations != true && detail.writable != false) {
                Text(
                    "请更新电脑上的服务以启用分支管理。",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(top = 6.dp),
                )
            }
        }
    }

    if (local.isNotEmpty()) {
        item(key = "local-head") { SectionTitleRow("本地 · ${local.size}") }
        items(local, key = { "local-${it.name}" }) { branch ->
            var menu by remember(branch.name) { mutableStateOf(false) }
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable(enabled = enabled) { menu = true }
                    .padding(start = 16.dp, end = 6.dp, top = 8.dp, bottom = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                BranchRowContent(branch, Modifier.weight(1f))
                Box {
                    IconButton(onClick = { menu = true }, enabled = enabled) {
                        Icon(Icons.Filled.MoreVert, "分支操作", modifier = Modifier.size(18.dp))
                    }
                    DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                        BranchAction.LocalActions.forEach { action ->
                            DropdownMenuItem(
                                text = { Text(action.title) },
                                enabled = !((action == BranchAction.Delete || action == BranchAction.Switch) && branch.current),
                                onClick = {
                                    menu = false
                                    onLocalAction(action, branch.name)
                                },
                            )
                        }
                    }
                }
            }
            HorizontalDivider(
                Modifier.padding(start = 16.dp),
                color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.35f),
            )
        }
    }

    if (remote.isNotEmpty()) {
        item(key = "remote-head") { SectionTitleRow("远程 · ${remote.size}") }
        items(remote, key = { "remote-${it.name}" }) { branch ->
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable(enabled = enabled) { onRemote(branch) }
                    .padding(horizontal = 16.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                BranchRowContent(branch, Modifier.weight(1f))
                Spacer(Modifier.width(10.dp))
                Text(
                    "跟踪",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.primary,
                )
            }
            HorizontalDivider(
                Modifier.padding(start = 16.dp),
                color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.35f),
            )
        }
    }

    if (local.isEmpty() && remote.isEmpty()) {
        item(key = "no-branch") {
            Box(
                Modifier
                    .fillMaxWidth()
                    .padding(vertical = 40.dp),
                contentAlignment = Alignment.Center,
            ) {
                illustratedPlaceholder("尚未创建分支")
            }
        }
    }
}

@Composable
private fun BranchRowContent(branch: Branch, modifier: Modifier = Modifier) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Text(
            branch.name,
            style = MaterialTheme.typography.bodyMedium,
            fontWeight = if (branch.current) FontWeight.SemiBold else FontWeight.Normal,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        if (branch.upstream != null) {
            Text(
                "跟踪 ${branch.upstream}${branch.trackLabel}",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
    Spacer(Modifier.width(8.dp))
    if (branch.current) {
        Box(
            Modifier
                .clip(RoundedCornerShape(50))
                .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.12f))
                .padding(horizontal = 8.dp, vertical = 3.dp),
        ) {
            Text(
                "当前",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.primary,
            )
        }
    } else {
        branch.instant?.let {
            Text(
                relativeTime(it),
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
