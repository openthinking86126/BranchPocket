@file:OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)

package dev.branchpocket.android.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Cloud
import androidx.compose.material.icons.filled.CloudOff
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Lan
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.Wifi
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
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
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import dev.branchpocket.android.AppViewModel
import dev.branchpocket.android.data.CustomGroup
import dev.branchpocket.android.data.Library
import dev.branchpocket.android.data.RepoGroup
import dev.branchpocket.android.data.Repository
import dev.branchpocket.android.ui.theme.Brand
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.UUID

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(model: AppViewModel) {
    val library = model.library
    val connection = model.connection
    val scope = rememberCoroutineScope()

    var searching by rememberSaveable { mutableStateOf(false) }
    var query by rememberSaveable { mutableStateOf("") }
    var refreshing by remember { mutableStateOf(false) }
    var actionTarget by remember { mutableStateOf<Repository?>(null) }
    var groupPicker by remember { mutableStateOf<Repository?>(null) }
    var naming by remember { mutableStateOf<Naming?>(null) }
    var nameText by remember { mutableStateOf("") }
    var deleting by remember { mutableStateOf<CustomGroup?>(null) }
    val searchFocus = remember { FocusRequester() }
    val keyboard = LocalSoftwareKeyboardController.current

    LaunchedEffect(Unit) {
        model.assistant.repository = null
    }

    LaunchedEffect(searching) {
        if (searching) {
            delay(300)
            searchFocus.requestFocus()
            keyboard?.show()
        }
    }

    LaunchedEffect(connection.revision) {
        if (library.loadedRevision != connection.revision) library.refresh()
    }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        topBar = {
            Column {
                TopAppBar(
                    title = {
                        Text(
                            connection.deviceName,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    },
                    colors = TopAppBarDefaults.topAppBarColors(
                        containerColor = MaterialTheme.colorScheme.background,
                    ),
                    actions = {
                        IconButton(onClick = {
                            searching = !searching
                            if (!searching) query = ""
                        }) {
                            Icon(if (searching) Icons.Filled.Close else Icons.Filled.Search, contentDescription = "搜索全部仓库")
                        }
                        IconButton(onClick = { model.push(Screen.Settings) }) {
                            Icon(Icons.Filled.Settings, contentDescription = "连接设置")
                        }
                    },
                )
                AnimatedVisibility(searching) {
                    OutlinedTextField(
                        value = query,
                        onValueChange = { query = it },
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 4.dp)
                            .focusRequester(searchFocus),
                        placeholder = { Text("搜索全部仓库") },
                        leadingIcon = { Icon(Icons.Filled.Search, null) },
                        trailingIcon = {
                            IconButton(onClick = { query = "" }) {
                                Icon(Icons.Filled.Close, contentDescription = "清除搜索")
                            }
                        },
                        singleLine = true,
                        shape = RoundedCornerShape(28.dp),
                    )
                }
            }
        },
    ) { padding ->
        val refresh = {
            refreshing = true
            scope.launch {
                library.refresh()
                refreshing = false
            }
            Unit
        }
        PullToRefreshBox(
            isRefreshing = refreshing,
            onRefresh = refresh,
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .imePadding(),
        ) {
            when {
                !connection.isConfigured -> ConnectEmptyState(
                    unpaired = connection.unpaired,
                    onConnect = { model.push(Screen.Pairing) },
                    modifier = Modifier.verticalScroll(rememberScrollState()),
                )

                query.isNotBlank() -> SearchResults(
                    library = library,
                    query = query,
                    onOpen = { model.push(Screen.Repo(it)) },
                    onLongPress = { actionTarget = it },
                )

                library.repositories.isEmpty() && library.loading -> LoadingState(connection.deviceName)

                library.repositories.isEmpty() && library.error != null -> ErrorState(
                    message = library.error.orEmpty(),
                    onRetry = refresh,
                    onOpenSettings = { model.push(Screen.Settings) },
                )

                library.repositories.isEmpty() && library.loadedRevision != null -> NoReposState()

                else -> HomeContent(
                    library = library,
                    onOpenGroup = { model.push(Screen.Group(it)) },
                    onOpenRepo = { model.push(Screen.Repo(it)) },
                    onLongPress = { actionTarget = it },
                    onRenameSource = { source ->
                        naming = Naming.RenameSource(source)
                        nameText = library.sourceName(source)
                    },
                    onRenameGroup = { group ->
                        naming = Naming.RenameGroup(group)
                        nameText = group.name
                    },
                    onDeleteGroup = { deleting = it },
                    onNewGroup = {
                        naming = Naming.NewGroup
                        nameText = ""
                    },
                    onOpenSettings = { model.push(Screen.Settings) },
                    onRefreshRemaining = { library.refreshRemaining() },
                )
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
                groupPicker = repository
            },
        )
    }

    groupPicker?.let { repository ->
        GroupPickerSheet(
            repository = repository,
            library = library,
            onDismiss = { groupPicker = null },
        )
    }

    if (naming != null) {
        AlertDialog(
            onDismissRequest = { naming = null },
            title = { Text(naming!!.title) },
            text = {
                OutlinedTextField(
                    value = nameText,
                    onValueChange = { nameText = it.take(40) },
                    label = { Text("名称") },
                    singleLine = true,
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    val action = naming
                    naming = null
                    scope.launch { saveName(library, action, nameText) }
                }) { Text("保存") }
            },
            dismissButton = {
                TextButton(onClick = { naming = null }) { Text("取消") }
            },
        )
    }

    if (deleting != null) {
        AlertDialog(
            onDismissRequest = { deleting = null },
            title = { Text("删除分组“${deleting?.name.orEmpty()}”？") },
            text = { Text("只删除分组，不影响其中的仓库。所有设备同步生效。") },
            confirmButton = {
                TextButton(onClick = {
                    val id = deleting?.id
                    deleting = null
                    if (id != null) {
                        scope.launch {
                            library.updateGroups { document ->
                                document.copy(groups = document.groups.filterNot { it.id == id })
                            }
                        }
                    }
                }) { Text("删除分组", color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = {
                TextButton(onClick = { deleting = null }) { Text("取消") }
            },
        )
    }
}

private suspend fun saveName(library: Library, action: Naming?, raw: String) {
    val name = raw.trim()
    if (name.isEmpty() || action == null) return
    val text = name.take(40)
    when (action) {
        Naming.NewGroup -> {
            val group = CustomGroup(id = UUID.randomUUID().toString(), name = text)
            library.updateGroups { it.copy(groups = it.groups + group) }
        }
        is Naming.RenameGroup -> library.updateGroups { document ->
            document.copy(groups = document.groups.map { if (it.id == action.group.id) it.copy(name = text) else it })
        }
        is Naming.RenameSource -> library.updateGroups { document ->
            document.copy(sourceNames = document.sourceNames + (action.source to text))
        }
    }
}

@Composable
private fun HomeContent(
    library: Library,
    onOpenGroup: (RepoGroup) -> Unit,
    onOpenRepo: (Repository) -> Unit,
    onLongPress: (Repository) -> Unit,
    onRenameSource: (String) -> Unit,
    onRenameGroup: (CustomGroup) -> Unit,
    onDeleteGroup: (CustomGroup) -> Unit,
    onNewGroup: () -> Unit,
    onOpenSettings: () -> Unit,
    onRefreshRemaining: () -> Unit,
) {
    val favorites = library.repositoriesIn(RepoGroup.Favorites)
    val folders = library.folders
    val sources = library.sources

    LazyColumn(
        contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 32.dp),
        verticalArrangement = Arrangement.spacedBy(22.dp),
    ) {
        item(key = "hero") {
            HomeHero(library = library, onOpenSettings = onOpenSettings)
        }

        library.error?.let { message ->
            item(key = "error") { InlineMessage(message) }
        }

        item(key = "attention") {
            AttentionBlock(
                library = library,
                onOpenGroup = onOpenGroup,
                onOpenRepo = onOpenRepo,
                onLongPress = onLongPress,
            )
        }

        if (favorites.isNotEmpty()) {
            item(key = "favorites") {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .clickable { onOpenGroup(RepoGroup.Favorites) }
                            .padding(horizontal = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text("常用", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                        Spacer(Modifier.weight(1f))
                        Text(
                            "${favorites.size}",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.outline)
                    }
                    LazyRow(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        items(favorites, key = { it.id }) { repository ->
                            FavoriteTile(
                                repository = repository,
                                onClick = { onOpenRepo(repository) },
                                onLongClick = { onLongPress(repository) },
                            )
                        }
                    }
                }
            }
        }

        item(key = "smart") {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                SectionHeader("智能分组")
                listOf(RepoGroup.Attention, RepoGroup.Active, RepoGroup.Stale, RepoGroup.All)
                    .chunked(2)
                    .forEach { row ->
                        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            row.forEach { group ->
                                GroupTile(
                                    title = library.title(group),
                                    count = library.repositoriesIn(group).size,
                                    icon = group.icon,
                                    tint = group.tint,
                                    onClick = { onOpenGroup(group) },
                                    modifier = Modifier.weight(1f),
                                )
                            }
                            if (row.size == 1) Spacer(Modifier.weight(1f))
                        }
                    }
            }
        }

        if (folders.isNotEmpty()) {
            item(key = "folders") {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    SectionHeader("按文件夹")
                    GroupedCard {
                        folders.forEachIndexed { index, root ->
                            if (index > 0) {
                                HorizontalDivider(
                                    Modifier.padding(start = 56.dp),
                                    color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.5f),
                                )
                            }
                            val group = RepoGroup.Folder(root)
                            GroupRow(
                                title = library.title(group),
                                count = library.repositoriesIn(group).size,
                                icon = group.icon,
                                tint = group.tint,
                                onClick = { onOpenGroup(group) },
                            )
                        }
                    }
                }
            }
        }

        if (sources.isNotEmpty()) {
            item(key = "sources") {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    SectionHeader("按来源")
                    GroupedCard {
                        val rows = sources.map { RepoGroup.Source(it) } +
                            if (library.repositoriesIn(RepoGroup.OtherSources).isEmpty()) emptyList()
                            else listOf(RepoGroup.OtherSources)
                        rows.forEachIndexed { index, group ->
                            if (index > 0) {
                                HorizontalDivider(
                                    Modifier.padding(start = 56.dp),
                                    color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.5f),
                                )
                            }
                            var menuOpen by remember(group) { mutableStateOf(false) }
                            val canRename = group is RepoGroup.Source && group.source != null
                            val renameMenu: (@Composable () -> Unit)? = if (canRename) {
                                {
                                    Box {
                                        IconButton(onClick = { menuOpen = true }) {
                                            Icon(Icons.Filled.MoreVert, "重命名来源", modifier = Modifier.size(18.dp))
                                        }
                                        DropdownMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }) {
                                            if (group is RepoGroup.Source && group.source != null) {
                                                DropdownMenuItem(
                                                    text = { Text("重命名") },
                                                    leadingIcon = { Icon(Icons.Filled.Edit, null) },
                                                    onClick = {
                                                        menuOpen = false
                                                        onRenameSource(group.source)
                                                    },
                                                )
                                            }
                                        }
                                    }
                                }
                            } else {
                                null
                            }
                            GroupRow(
                                title = library.title(group),
                                count = library.repositoriesIn(group).size,
                                icon = group.icon,
                                tint = group.tint,
                                onClick = { onOpenGroup(group) },
                                trailing = renameMenu,
                            )
                        }
                    }
                }
            }
        }

        item(key = "custom") {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    SectionHeader("我的分组", Modifier.weight(1f))
                    TextButton(onClick = onNewGroup) {
                        Icon(Icons.Filled.Add, null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("新建分组")
                    }
                }
                if (library.groups.groups.isEmpty()) {
                    GroupedCard {
                        Row(
                            Modifier.padding(12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            Box(Modifier.size(70.dp, 64.dp)) {
                                EmptyBoxIllustration(
                                    icon = Icons.Filled.Folder,
                                    color = Brand.Indigo,
                                    modifier = Modifier.scale(0.6f),
                                )
                            }
                            Text(
                                "长按任意仓库，可以加入常用或添加到分组。分组保存在电脑上，所有设备共享。",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                } else {
                    GroupedCard {
                        library.groups.groups.forEachIndexed { index, group ->
                            if (index > 0) {
                                HorizontalDivider(
                                    Modifier.padding(start = 56.dp),
                                    color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.5f),
                                )
                            }
                            val repoGroup = RepoGroup.Custom(group.id)
                            var menuOpen by remember(group.id) { mutableStateOf(false) }
                            GroupRow(
                                title = group.name,
                                count = library.repositoriesIn(repoGroup).size,
                                icon = repoGroup.icon,
                                tint = repoGroup.tint,
                                onClick = { onOpenGroup(repoGroup) },
                                trailing = {
                                    Box {
                                        IconButton(onClick = { menuOpen = true }) {
                                            Icon(Icons.Filled.MoreVert, "分组操作", modifier = Modifier.size(18.dp))
                                        }
                                        DropdownMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }) {
                                            DropdownMenuItem(
                                                text = { Text("重命名") },
                                                leadingIcon = { Icon(Icons.Filled.Edit, null) },
                                                onClick = {
                                                    menuOpen = false
                                                    onRenameGroup(group)
                                                },
                                            )
                                            DropdownMenuItem(
                                                text = { Text("删除") },
                                                leadingIcon = {
                                                    Icon(Icons.Filled.Delete, null, tint = MaterialTheme.colorScheme.error)
                                                },
                                                onClick = {
                                                    menuOpen = false
                                                    onDeleteGroup(group)
                                                },
                                            )
                                        }
                                    }
                                },
                            )
                        }
                    }
                }
            }
        }

        if (!library.summaryLoading && (library.remainingSummaryCount > 0 || library.summaryError != null)) {
            item(key = "remaining") {
                Card(
                    shape = MaterialTheme.shapes.large,
                    colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow),
                ) {
                    Row(
                        Modifier.padding(14.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Icon(
                            if (library.summaryError == null) Icons.Filled.Bedtime else Icons.Filled.Warning,
                            null,
                            tint = if (library.summaryError == null) Brand.Violet else StatusOrange,
                        )
                        Column(Modifier.weight(1f)) {
                            Text(
                                library.summaryError
                                    ?: "${library.remainingSummaryCount} 个久未改动的仓库按需更新",
                                style = MaterialTheme.typography.bodyMedium,
                            )
                            Text(
                                "显示的是上次记录的状态",
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        TextButton(onClick = onRefreshRemaining) {
                            Text(if (library.summaryError == null) "更新剩余仓库" else "重试更新状态")
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun HomeHero(library: Library, onOpenSettings: () -> Unit) {
    val attention = library.pendingWork.size
    val total = library.repositories.size
    val done = library.updatedSummaryCount
    val headline = when {
        attention > 0 -> "$attention 个仓库有改动待处理"
        library.remainingSummaryCount > 0 -> "$total 个仓库"
        else -> "一切都已妥当"
    }
    val (routeText, routeIcon) = routeInfo(library)

    Box(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(28.dp))
            .background(Brush.linearGradient(Brand.Hero))
            .padding(20.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    greeting(),
                    color = Color.White.copy(alpha = 0.85f),
                    style = MaterialTheme.typography.bodyMedium,
                    fontWeight = FontWeight.Medium,
                )
                Text(
                    headline,
                    color = Color.White,
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.Bold,
                )
                Row(
                    Modifier
                        .clip(CircleShape)
                        .background(Color.White.copy(alpha = 0.2f))
                        .clickable(onClick = onOpenSettings)
                        .padding(horizontal = 10.dp, vertical = 5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                ) {
                    Icon(routeIcon, null, tint = Color.White, modifier = Modifier.size(13.dp))
                    Text(
                        routeText,
                        color = Color.White,
                        style = MaterialTheme.typography.labelMedium,
                        fontWeight = FontWeight.SemiBold,
                    )
                }
                if (library.summaryLoading) {
                    Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                        LinearProgressIndicator(
                            progress = { done.toFloat() / maxOf(total, 1) },
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(4.dp)
                                .clip(CircleShape),
                            color = Color.White,
                            trackColor = Color.White.copy(alpha = 0.25f),
                            gapSize = 0.dp,
                            drawStopIndicator = {},
                        )
                        Text(
                            "正在更新状态 · $done/$total",
                            color = Color.White.copy(alpha = 0.85f),
                            style = MaterialTheme.typography.labelSmall,
                        )
                    }
                }
            }
            Spacer(Modifier.width(8.dp))
            HeroIllustration()
        }
    }
}

@Composable
private fun AttentionBlock(
    library: Library,
    onOpenGroup: (RepoGroup) -> Unit,
    onOpenRepo: (Repository) -> Unit,
    onLongPress: (Repository) -> Unit,
) {
    val pending = library.pendingWork
    if (pending.isNotEmpty()) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable { onOpenGroup(RepoGroup.Attention) }
                    .padding(horizontal = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text("待提交与推送", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                Text(
                    "需要处理 ${library.repositoriesIn(RepoGroup.Attention).size}",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                Spacer(Modifier.weight(1f))
                Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.outline)
            }
            GroupedCard {
                pending.take(4).forEachIndexed { index, repository ->
                    if (index > 0) {
                        HorizontalDivider(
                            Modifier.padding(start = 66.dp),
                            color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.5f),
                        )
                    }
                    RepositoryRow(
                        repository = repository,
                        onClick = { onOpenRepo(repository) },
                        onLongClick = { onLongPress(repository) },
                    )
                }
            }
        }
    } else if (library.remainingSummaryCount == 0 && library.repositories.isNotEmpty()) {
        GroupedCard {
            Row(
                Modifier.padding(14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Box(Modifier.size(88.dp, 80.dp)) {
                    AllCleanIllustration(Modifier.scale(0.8f))
                }
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text("全部妥当", style = MaterialTheme.typography.titleSmall)
                    Text(
                        "没有未提交的改动，也没有待推送的提交。",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
    }
}

@Composable
private fun FavoriteTile(repository: Repository, onClick: () -> Unit, onLongClick: () -> Unit) {
    Card(
        modifier = Modifier
            .width(132.dp)
            .combinedClickable(onClick = onClick, onLongClick = onLongClick),
        shape = MaterialTheme.shapes.medium,
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow),
        elevation = CardDefaults.cardElevation(defaultElevation = 0.dp),
    ) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                RepositoryAvatar(repository.name, size = 34.dp)
                Spacer(Modifier.weight(1f))
                Icon(Icons.Filled.Star, null, tint = Brand.Sun, modifier = Modifier.size(14.dp))
            }
            Text(
                repository.name,
                style = MaterialTheme.typography.titleSmall,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (repository.isDirty) {
                StatusPill("${repository.changes ?: 0} 处改动", StatusOrange)
            } else if (repository.commitInstant != null) {
                Text(
                    relativeTime(repository.commitInstant),
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            } else {
                Text(
                    "状态待更新",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}

@Composable
private fun GroupTile(
    title: String,
    count: Int,
    icon: ImageVector,
    tint: Color,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Card(
        modifier = modifier.combinedClickable(onClick = onClick),
        shape = MaterialTheme.shapes.large,
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow),
        elevation = CardDefaults.cardElevation(defaultElevation = 0.dp),
    ) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.Top) {
                Box(
                    Modifier
                        .size(32.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(tint.copy(alpha = 0.16f)),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(icon, null, tint = tint, modifier = Modifier.size(17.dp))
                }
                Spacer(Modifier.weight(1f))
                Text(
                    "$count",
                    style = MaterialTheme.typography.headlineSmall,
                    fontWeight = FontWeight.Bold,
                )
            }
            Text(
                title,
                style = MaterialTheme.typography.labelLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun SearchResults(
    library: Library,
    query: String,
    onOpen: (Repository) -> Unit,
    onLongPress: (Repository) -> Unit,
) {
    val results = library.repositories.filter { it.location.contains(query, ignoreCase = true) }
    if (results.isEmpty()) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            IllustratedEmpty(
                title = "没有匹配的仓库",
                description = "换个关键字，或清空搜索查看全部。",
                illustration = { EmptyBoxIllustration(Icons.Filled.Search, Brand.Violet) },
            )
        }
        return
    }
    LazyColumn(
        contentPadding = PaddingValues(16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        item {
            GroupedCard {
                results.forEachIndexed { index, repository ->
                    if (index > 0) {
                        HorizontalDivider(
                            Modifier.padding(start = 66.dp),
                            color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.5f),
                        )
                    }
                    RepositoryRow(
                        repository = repository,
                        onClick = { onOpen(repository) },
                        onLongClick = { onLongPress(repository) },
                    )
                }
            }
        }
    }
}

@Composable
private fun ConnectEmptyState(
    unpaired: Boolean,
    onConnect: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Column(
        modifier
            .fillMaxSize()
            .padding(horizontal = 28.dp, vertical = 40.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        ConnectIllustration()
        Text(
            if (unpaired) "已解除配对" else "把电脑装进口袋",
            style = MaterialTheme.typography.titleLarge,
            fontWeight = FontWeight.Bold,
            textAlign = TextAlign.Center,
        )
        Spacer(Modifier.height(8.dp))
        Text(
            if (unpaired) {
                "这台 Mac 已在菜单栏移除了本机。重新输入配对码即可继续使用。"
            } else {
                "在 Mac 上打开 BranchPocket，手机输入菜单栏显示的配对码，就能随时看到代码改动、提交和推送。"
            },
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
        )
        Spacer(Modifier.height(20.dp))
        Button(onClick = onConnect) {
            Text(if (unpaired) "重新配对" else "连接 Mac")
        }
    }
}

@Composable
private fun LoadingState(deviceName: String) {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Box(
                Modifier
                    .size(150.dp)
                    .clip(CircleShape)
                    .background(Brush.linearGradient(Brand.Hero)),
                contentAlignment = Alignment.Center,
            ) {
                Box(Modifier.size(130.dp, 110.dp)) {
                    HeroIllustration()
                }
            }
            CircularProgressIndicator(color = Brand.Indigo, strokeWidth = 3.dp, modifier = Modifier.size(24.dp))
            Text(
                "正在连接 $deviceName…",
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun ErrorState(message: String, onRetry: () -> Unit, onOpenSettings: () -> Unit) {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        IllustratedEmpty(
            title = "暂时连不上电脑",
            description = message,
            illustration = {
                EmptyBoxIllustration(
                    icon = Icons.Filled.CloudOff,
                    color = Brand.Coral,
                )
            },
            action = {
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Button(onClick = onRetry) { Text("重试") }
                    TextButton(onClick = onOpenSettings) { Text("检查连接设置") }
                }
            },
        )
    }
}

@Composable
private fun NoReposState() {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        IllustratedEmpty(
            title = "没有找到仓库",
            description = "检查电脑上配置的共享代码目录。",
            illustration = { EmptyBoxIllustration(Icons.Filled.Folder, Brand.Violet) },
        )
    }
}

private fun greeting(): String = when (java.time.LocalTime.now().hour) {
    in 5..10 -> "早上好"
    in 11..13 -> "中午好"
    in 14..17 -> "下午好"
    else -> "晚上好"
}

private fun routeInfo(library: Library): Pair<String, ImageVector> = when {
    library.showingSnapshot && library.error == null -> "上次状态 · 正在连接" to Icons.Filled.History
    library.showingSnapshot -> "离线 · 显示上次状态" to Icons.Filled.History
    else -> "局域网" to Icons.Filled.Lan
}
