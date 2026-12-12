package dev.branchpocket.android.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.CreateNewFolder
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import dev.branchpocket.android.data.BranchOperationRequest
import dev.branchpocket.android.data.CustomGroup
import dev.branchpocket.android.data.FileChange
import dev.branchpocket.android.data.Library
import dev.branchpocket.android.data.Repository
import dev.branchpocket.android.data.RepositoryDetail
import dev.branchpocket.android.ui.theme.Brand
import kotlinx.coroutines.launch
import java.util.UUID

/** Long-press actions shared by every repository row. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun RepositoryActionsSheet(
    repository: Repository,
    library: Library,
    onDismiss: () -> Unit,
    onPickGroup: () -> Unit,
    onRemoveFromGroup: (() -> Unit)? = null,
) {
    val scope = rememberCoroutineScope()
    val favorite = library.isFavorite(repository)
    ModalBottomSheet(onDismissRequest = onDismiss) {
        Column(Modifier.padding(bottom = 20.dp)) {
            Text(
                repository.name,
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.padding(horizontal = 24.dp, vertical = 4.dp),
            )
            Text(
                repository.path,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(horizontal = 24.dp),
            )
            Spacer(Modifier.height(8.dp))
            ListItem(
                headlineContent = { Text(if (favorite) "移出常用" else "加入常用") },
                leadingContent = {
                    Icon(if (favorite) Icons.Filled.StarBorder else Icons.Filled.Star, null, tint = Brand.Sun)
                },
                modifier = Modifier.clickable {
                    scope.launch { library.toggleFavorite(repository) }
                    onDismiss()
                },
                colors = ListItemDefaults.colors(containerColor = Color.Transparent),
            )
            ListItem(
                headlineContent = { Text("添加到分组…") },
                leadingContent = { Icon(Icons.Filled.CreateNewFolder, null, tint = Brand.Indigo) },
                modifier = Modifier.clickable(onClick = onPickGroup),
                colors = ListItemDefaults.colors(containerColor = Color.Transparent),
            )
            if (onRemoveFromGroup != null) {
                ListItem(
                    headlineContent = { Text("移出当前分组", color = MaterialTheme.colorScheme.error) },
                    leadingContent = {
                        Icon(Icons.Filled.CreateNewFolder, null, tint = MaterialTheme.colorScheme.error)
                    },
                    modifier = Modifier.clickable {
                        onRemoveFromGroup()
                        onDismiss()
                    },
                    colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                )
            }
        }
    }
}

/** Favorite and group membership for one repository. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun GroupPickerSheet(
    repository: Repository,
    library: Library,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var creating by remember { mutableStateOf(false) }
    var newName by remember { mutableStateOf("") }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    ) {
        Column(
            Modifier
                .padding(bottom = 20.dp)
                .verticalScroll(rememberScrollState()),
        ) {
            Text(
                repository.name,
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.padding(horizontal = 24.dp, vertical = 6.dp),
            )
            ListItem(
                headlineContent = { Text("常用") },
                leadingContent = { Icon(Icons.Filled.Star, null, tint = Brand.Sun) },
                trailingContent = {
                    Checkbox(
                        checked = library.isFavorite(repository),
                        onCheckedChange = { scope.launch { library.toggleFavorite(repository) } },
                    )
                },
                modifier = Modifier.clickable { scope.launch { library.toggleFavorite(repository) } },
                colors = ListItemDefaults.colors(containerColor = Color.Transparent),
            )
            HorizontalDivider(Modifier.padding(horizontal = 24.dp))
            Text(
                "我的分组",
                style = MaterialTheme.typography.labelLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 24.dp, vertical = 8.dp),
            )
            if (library.groups.groups.isEmpty()) {
                Text(
                    "还没有分组，新建一个把相关仓库放在一起。",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 24.dp, vertical = 4.dp),
                )
            }
            library.groups.groups.forEach { group ->
                ListItem(
                    headlineContent = { Text(group.name) },
                    leadingContent = { Icon(Icons.Filled.Folder, null, tint = Brand.Indigo) },
                    trailingContent = {
                        Checkbox(
                            checked = group.repositories.contains(repository.id),
                            onCheckedChange = { scope.launch { library.toggle(repository, group.id) } },
                        )
                    },
                    modifier = Modifier.clickable { scope.launch { library.toggle(repository, group.id) } },
                    colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                )
            }
            ListItem(
                headlineContent = { Text("新建分组…") },
                leadingContent = { Icon(Icons.Filled.Add, null) },
                modifier = Modifier.clickable {
                    newName = ""
                    creating = true
                },
                colors = ListItemDefaults.colors(containerColor = Color.Transparent),
            )
        }
    }

    if (creating) {
        AlertDialog(
            onDismissRequest = { creating = false },
            title = { Text("新建分组") },
            text = {
                OutlinedTextField(
                    value = newName,
                    onValueChange = { newName = it.take(40) },
                    label = { Text("名称") },
                    singleLine = true,
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    val name = newName.trim().take(40)
                    creating = false
                    if (name.isNotEmpty()) {
                        val group = CustomGroup(UUID.randomUUID().toString(), name, listOf(repository.id))
                        scope.launch { library.updateGroups { it.copy(groups = it.groups + group) } }
                    }
                }) { Text("创建并添加") }
            },
            dismissButton = { TextButton(onClick = { creating = false }) { Text("取消") } },
        )
    }
}

data class CommitDraft(
    val branch: String,
    val revision: String,
    val files: List<FileChange>,
)

/** The commit composer: message, the staged files, one button that only commits local history. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CommitSheet(
    draft: CommitDraft,
    initialMessage: String,
    submitting: Boolean,
    failure: String? = null,
    onGenerateAiMessage: (suspend () -> String)? = null,
    onDismiss: () -> Unit,
    onSubmit: (String) -> Unit,
) {
    var message by remember { mutableStateOf(initialMessage) }
    var generating by remember { mutableStateOf(false) }
    var generateError by remember { mutableStateOf<String?>(null) }
    val scope = androidx.compose.runtime.rememberCoroutineScope()

    ModalBottomSheet(
        onDismissRequest = { if (!submitting && !generating) onDismiss() },
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    ) {
        Column(
            Modifier
                .fillMaxWidth()
                .imePadding()
                .padding(horizontal = 20.dp)
                .padding(bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text("提交改动", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            BranchLabel(draft.branch, modifier = Modifier.fillMaxWidth())
            OutlinedTextField(
                value = message,
                onValueChange = { if (it.length <= 4000) message = it },
                modifier = Modifier
                    .fillMaxWidth()
                    .height(130.dp),
                label = { Text("简要说明这次改动") },
                placeholder = { Text("例如：修复配网超时后无法重试") },
                enabled = !submitting && !generating,
            )

            if (onGenerateAiMessage != null) {
                OutlinedButton(
                    onClick = {
                        generating = true
                        generateError = null
                        scope.launch {
                            try {
                                message = onGenerateAiMessage()
                            } catch (e: Exception) {
                                generateError = e.message ?: "AI 生成失败"
                            } finally {
                                generating = false
                            }
                        }
                    },
                    modifier = Modifier.fillMaxWidth(),
                    enabled = !generating && !submitting,
                ) {
                    if (generating) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(16.dp),
                            strokeWidth = 2.dp,
                        )
                        Spacer(Modifier.width(8.dp))
                        Text("AI 正在生成…")
                    } else {
                        Icon(Icons.Filled.AutoAwesome, contentDescription = null, Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text("AI 生成提交说明")
                    }
                }
                if (generateError != null) {
                    Text(
                        generateError ?: "",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.error,
                    )
                }
            }

            Text(
                "提交只保存到本地仓库，不会自动推送。最多 4000 字。",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Text("本次提交 · ${draft.files.size} 个已暂存文件", style = MaterialTheme.typography.labelLarge)
            Column(
                Modifier
                    .heightIn(max = 180.dp)
                    .verticalScroll(rememberScrollState()),
            ) {
                draft.files.forEach { file ->
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .padding(vertical = 3.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        StatusBadge(file.status)
                        Spacer(Modifier.width(8.dp))
                        FileLabel(file, Modifier.weight(1f))
                        LineCounts(file.additions, file.deletions)
                    }
                }
            }
            if (failure != null) {
                Text(
                    failure,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.error,
                )
            }
            Button(
                onClick = { onSubmit(message.trim()) },
                modifier = Modifier
                    .fillMaxWidth()
                    .height(48.dp),
                enabled = !submitting && !generating && message.isNotBlank() && message.length <= 4000,
            ) {
                if (submitting) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(18.dp),
                        strokeWidth = 2.dp,
                        color = MaterialTheme.colorScheme.onPrimary,
                    )
                    Spacer(Modifier.width(8.dp))
                }
                Text("确认提交到本地")
            }
            TextButton(onClick = onDismiss, modifier = Modifier.fillMaxWidth(), enabled = !submitting && !generating) {
                Text("取消")
            }
        }
    }
}

enum class BranchAction(val wire: String) {
    Create("createBranch"),
    Switch("switchBranch"),
    Delete("deleteBranch"),
    Rename("renameBranch"),
    Push("pushBranch"),
    Track("trackBranch");

    val title: String
        get() = when (this) {
            Create -> "新建分支"
            Switch -> "切换分支"
            Delete -> "删除本地分支"
            Rename -> "重命名分支"
            Push -> "推送分支"
            Track -> "跟踪远程分支"
        }

    companion object {
        val LocalActions = listOf(Switch, Push, Track, Rename, Delete)
    }
}

data class BranchContext(
    val action: BranchAction,
    val detail: RepositoryDetail,
    val branch: String? = null,
    val remoteBranch: String? = null,
)

/** One sheet for every branch operation: create / switch / rename / delete / push / track. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BranchSheet(
    context: BranchContext,
    repository: Repository,
    library: Library,
    onDismiss: () -> Unit,
    onFinished: suspend () -> Unit,
) {
    val scope = rememberCoroutineScope()
    val detail = context.detail
    val remotes = detail.remotes.orEmpty()
    val localBranches = detail.branches.filter { !it.remote }
    val remoteBranches = detail.branches.filter { it.remote }

    var name by remember {
        mutableStateOf(
            when {
                context.action == BranchAction.Rename -> context.branch ?: detail.branch ?: ""
                context.remoteBranch != null -> context.remoteBranch.split('/').drop(1).joinToString("/")
                else -> ""
            },
        )
    }
    var selected by remember { mutableStateOf(context.branch ?: detail.branch.orEmpty()) }
    var start by remember { mutableStateOf("HEAD") }
    var customSha by remember { mutableStateOf("") }
    var checkout by remember { mutableStateOf(true) }
    var remote by remember {
        val upstream = localBranches.firstOrNull { it.name == selected }?.upstream
        mutableStateOf(
            remotes.sortedByDescending { it.length }.firstOrNull { upstream?.startsWith("$it/") == true }
                ?: if (remotes.contains("origin")) "origin" else remotes.firstOrNull().orEmpty(),
        )
    }
    var remoteName by remember { mutableStateOf("") }
    var remoteBranch by remember { mutableStateOf(context.remoteBranch ?: remoteBranches.firstOrNull()?.name.orEmpty()) }
    var createLocal by remember { mutableStateOf(context.remoteBranch != null) }
    var setUpstream by remember { mutableStateOf(true) }
    var running by remember { mutableStateOf(false) }
    var failure by remember { mutableStateOf<String?>(null) }

    val valid = detail.revision != null && when (context.action) {
        BranchAction.Create -> name.isNotBlank() && (start != "custom" || customSha.isNotBlank())
        BranchAction.Rename -> name.isNotBlank() && name != selected
        BranchAction.Push -> selected.isNotBlank() && remote.isNotBlank() && remoteName.isNotBlank()
        BranchAction.Track -> remoteBranch.isNotBlank() && (if (createLocal) name else selected).isNotBlank()
        else -> selected.isNotBlank()
    }

    fun execute() {
        val revision = detail.revision ?: return
        val target = if (context.action == BranchAction.Create ||
            (context.action == BranchAction.Track && createLocal)
        ) name else selected
        running = true
        failure = null
        scope.launch {
            try {
                library.connection.client().branchOperation(
                    repository.id,
                    BranchOperationRequest(
                        action = context.action.wire,
                        revision = revision,
                        branch = target,
                        start = if (start == "custom") customSha else start,
                        checkout = checkout,
                        newName = name,
                        remote = remote,
                        remoteName = remoteName,
                        setUpstream = setUpstream,
                        remoteBranch = remoteBranch,
                        createLocal = createLocal,
                    ),
                )
                onFinished()
                running = false
                onDismiss()
            } catch (error: Exception) {
                failure = error.message
                runCatching { onFinished() }
                running = false
            }
        }
    }

    ModalBottomSheet(
        onDismissRequest = { if (!running) onDismiss() },
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    ) {
        Column(
            Modifier
                .fillMaxWidth()
                .imePadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(context.action.title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            Surface(shape = RoundedCornerShape(12.dp), color = MaterialTheme.colorScheme.surfaceContainerHigh) {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .padding(12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        "当前分支",
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(Modifier.weight(1f))
                    BranchLabel(detail.branch)
                }
            }

            when (context.action) {
                BranchAction.Create -> {
                    OutlinedTextField(
                        value = name,
                        onValueChange = { name = it },
                        label = { Text("分支名称") },
                        placeholder = { Text("feature/login") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                        enabled = !running,
                    )
                    val startOptions = buildList {
                        add("HEAD" to "当前提交（HEAD）")
                        add("custom" to "指定提交 SHA")
                        detail.commits.take(20).forEach { add(it.hash to "${it.shortHash} · ${it.subject}") }
                    }
                    PickerField(
                        label = "起点",
                        value = startOptions.firstOrNull { it.first == start }?.second ?: start,
                        options = startOptions,
                        enabled = !running,
                        onSelect = { start = it },
                    )
                    if (start == "custom") {
                        OutlinedTextField(
                            value = customSha,
                            onValueChange = { customSha = it },
                            label = { Text("提交 SHA") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth(),
                            enabled = !running,
                        )
                    }
                    SwitchRow("创建后切换到新分支", checkout, enabled = !running) { checkout = it }
                }

                BranchAction.Rename -> {
                    OutlinedTextField(
                        value = selected,
                        onValueChange = {},
                        readOnly = true,
                        label = { Text("原名称") },
                        modifier = Modifier.fillMaxWidth(),
                    )
                    OutlinedTextField(
                        value = name,
                        onValueChange = { name = it },
                        label = { Text("新名称") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                        enabled = !running,
                    )
                }

                BranchAction.Delete, BranchAction.Switch -> {
                    Text(
                        selected.ifEmpty { "分离的 HEAD" },
                        style = MaterialTheme.typography.bodyLarge,
                        modifier = Modifier.padding(vertical = 4.dp),
                    )
                }

                BranchAction.Push -> {
                    Text("本地分支：$selected", style = MaterialTheme.typography.bodyMedium)
                    if (remotes.isEmpty()) {
                        Text(
                            "尚未配置远程，请先在电脑上添加 origin 等远程仓库。",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    PickerField(
                        label = "远程",
                        value = remote.ifEmpty { "未配置" },
                        options = remotes.map { it to it },
                        enabled = !running && remotes.isNotEmpty(),
                        onSelect = { choice ->
                            remote = choice
                            if (remoteName.isBlank()) remoteName = selected
                        },
                    )
                    OutlinedTextField(
                        value = remoteName,
                        onValueChange = { remoteName = it },
                        label = { Text("远程分支名称") },
                        placeholder = { Text(selected) },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                        enabled = !running,
                    )
                    SwitchRow("设为此本地分支的上游", setUpstream, enabled = !running) { setUpstream = it }
                }

                BranchAction.Track -> {
                    if (remoteBranches.isEmpty()) {
                        Text(
                            "暂无远程分支，请先配置远程并点击“获取”。",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    PickerField(
                        label = "远程分支",
                        value = remoteBranch.ifEmpty { "未选择" },
                        options = remoteBranches.map { it.name to it.name },
                        enabled = !running && remoteBranches.isNotEmpty(),
                        onSelect = { remoteBranch = it },
                    )
                    SwitchRow("新建本地跟踪分支", createLocal, enabled = !running) { createLocal = it }
                    if (createLocal) {
                        OutlinedTextField(
                            value = name,
                            onValueChange = { name = it },
                            label = { Text("新本地分支名称") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth(),
                            enabled = !running,
                        )
                        SwitchRow("创建后切换", checkout, enabled = !running) { checkout = it }
                    } else {
                        PickerField(
                            label = "本地分支",
                            value = selected.ifEmpty { "未选择" },
                            options = localBranches.map { it.name to it.name },
                            enabled = !running && localBranches.isNotEmpty(),
                            onSelect = { selected = it },
                        )
                    }
                }
            }

            Text(
                explanation(context.action),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            failure?.let {
                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
                Text(
                    "请返回刷新后的分支列表检查状态，再重新操作。草稿不会自动重试。",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }

            Button(
                onClick = { execute() },
                modifier = Modifier
                    .fillMaxWidth()
                    .height(48.dp),
                enabled = valid && !running && failure == null,
                colors = if (context.action == BranchAction.Delete) {
                    ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.error)
                } else {
                    ButtonDefaults.buttonColors()
                },
            ) {
                if (running) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(18.dp),
                        strokeWidth = 2.dp,
                        color = MaterialTheme.colorScheme.onPrimary,
                    )
                    Spacer(Modifier.width(8.dp))
                }
                Text(context.action.title)
            }
            TextButton(
                onClick = { if (!running) onDismiss() },
                modifier = Modifier.fillMaxWidth(),
                enabled = !running,
            ) {
                Text(if (failure == null) "取消" else "返回检查")
            }
        }
    }
}

private fun explanation(action: BranchAction): String = when (action) {
    BranchAction.Create -> "从所选提交创建本地分支。切换前工作区必须干净；未开启切换时保持当前分支。"
    BranchAction.Switch -> "切换工作区到此分支。存在未处理改动时停止，不会丢弃文件。"
    BranchAction.Delete -> "仅删除所选本地分支，不删除远程。当前分支、其他工作树使用中的分支及 Git 判定未合并的分支不能删除。"
    BranchAction.Rename -> "更改本地分支名称，保留现有上游设置。不会重命名远程分支。"
    BranchAction.Push -> "将本地分支推送到所选远程及分支名称。首次推送会创建远程分支；已有分支仅允许快进更新，不强推。"
    BranchAction.Track -> "选择已获取的远程分支。设置现有分支上游不会合并或移动本地提交；新建跟踪分支从远程分支起点创建。"
}

@Composable
private fun SwitchRow(label: String, checked: Boolean, enabled: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .padding(vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
        Switch(checked = checked, onCheckedChange = onChange, enabled = enabled)
    }
}

/** Outlined button + drop-down, the Material way to pick from a short list. */
@Composable
private fun PickerField(
    label: String,
    value: String,
    options: List<Pair<String, String>>,
    enabled: Boolean,
    onSelect: (String) -> Unit,
) {
    var expanded by remember { mutableStateOf(false) }
    Box {
        OutlinedButton(
            onClick = { expanded = true },
            enabled = enabled,
            modifier = Modifier.fillMaxWidth(),
        ) {
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.Start) {
                Text(
                    label,
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                Text(value, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            Icon(Icons.Filled.ArrowDropDown, null)
        }
        DropdownMenu(
            expanded = expanded,
            onDismissRequest = { expanded = false },
            modifier = Modifier.heightIn(max = 320.dp),
        ) {
            options.forEach { (key, title) ->
                DropdownMenuItem(
                    text = { Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                    onClick = {
                        expanded = false
                        onSelect(key)
                    },
                )
            }
        }
    }
}
