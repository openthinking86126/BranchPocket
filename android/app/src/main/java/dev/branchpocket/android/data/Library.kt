package dev.branchpocket.android.data

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import java.text.Collator
import java.util.Locale
import java.util.UUID

@Serializable
data class RepositoryVisit(val date: Long, val count: Int = 1)

@Serializable
data class RepositoryHistory(
    val repositories: List<Repository> = emptyList(),
    val visits: Map<String, RepositoryVisit> = emptyMap(),
    val groups: GroupsDocument? = null,
)

/**
 * Repositories and groups for the whole app, loaded once and shared by every screen.
 * Ported from `Library.swift`, including the "show the last snapshot instantly, then refresh
 * the important repositories first" behaviour.
 */
class Library(
    val connection: Connection,
    private val store: Store,
    private val scope: CoroutineScope,
    private val context: android.content.Context? = null,
) {
    var repositories by mutableStateOf<List<Repository>>(emptyList())
        private set
    var groups by mutableStateOf(GroupsDocument.Empty)
        private set
    var loading by mutableStateOf(false)
        private set
    var loadedRevision by mutableStateOf<UUID?>(null)
        private set
    var error by mutableStateOf<String?>(null)
    var summaryLoading by mutableStateOf(false)
        private set
    var summaryError by mutableStateOf<String?>(null)
        private set

    private var summaryJob: Job? = null
    private var refreshJob: Job? = null
    private var queue = mutableListOf<String>()
    private var inFlight = mutableSetOf<String>()
    private var maxBatchSize = 32
    private var batchesStarted = 0
    private var visits = mutableMapOf<String, RepositoryVisit>()

    /** The revision whose repositories are on screen, from the server or from the saved snapshot. */
    private var contentRevision: UUID? = null

    /** True while the list is the last saved snapshot and the computer has not answered yet. */
    val showingSnapshot: Boolean
        get() = contentRevision == connection.revision &&
            loadedRevision != connection.revision &&
            repositories.isNotEmpty()

    companion object {
        const val ActiveDays = 30
        const val StaleDays = 180
        const val SummaryConcurrency = 3
        const val FirstBatchSize = 8
        const val MinimumSourceSize = 2
    }

    val remainingSummaryCount: Int get() = repositories.count { !it.summaryIsFresh }
    val updatedSummaryCount: Int get() = repositories.size - remainingSummaryCount

    private fun historyKey(): String =
        "repositoryHistory." + sha256Hex("local|${connection.address}|${connection.token}")

    /** Loading belongs to the shared library: navigating away must not cancel it. */
    suspend fun refresh() {
        refreshJob?.cancel()
        val job = scope.launch { refreshContents() }
        refreshJob = job
        job.join()
    }

    private suspend fun refreshContents() {
        summaryJob?.cancel()
        summaryJob = null
        queue = mutableListOf()
        inFlight = mutableSetOf()
        batchesStarted = 0
        summaryLoading = false
        summaryError = null

        val revision = connection.revision
        val history = loadHistory()
        visits = history?.visits?.toMutableMap() ?: mutableMapOf()
        if (contentRevision == revision) {
            // Everything on screen came from an earlier run: refresh it again, keep showing it meanwhile.
            repositories = repositories.map { if (it.hasSummary) it.carryingSummary(it) else it }
        }
        if (loadedRevision != revision) {
            repositories = emptyList()
            groups = GroupsDocument.Empty
            loadedRevision = null
            contentRevision = null
            error = null
        }
        if (!connection.isConfigured) {
            loading = false
            publishWidgetSnapshot()
            return
        }
        if (contentRevision != revision && history != null && history.repositories.isNotEmpty()) {
            // Instant start: show the last snapshot now, clearly marked as old.
            repositories = history.repositories
            groups = history.groups ?: GroupsDocument.Empty
            contentRevision = revision
            publishWidgetSnapshot()
        }
        loading = true
        try {
            if (connection.revision != revision) return
            val client = connection.client()
            coroutineScope {
                val groupsRequest = async { client.get<GroupsDocument>("v1/groups") }
                val overviewRequest = async {
                    client.get<List<Repository>>("v1/repositories", mapOf("view" to "overview"))
                }
                // Overview and groups go out first; with a snapshot the important summaries follow at once.
                if (contentRevision == revision) enqueue(automaticRefreshOrder(), first = false)

                val overview = overviewRequest.await()
                if (connection.revision != revision) return@coroutineScope

                val current = repositories.associateBy { it.id }
                val saved = history?.repositories?.filter { it.hasSummary }?.associateBy { it.id } ?: emptyMap()
                repositories = overview.map { item ->
                    if (item.hasSummary) return@map item
                    val now = current[item.id]
                    if (now != null && now.path == item.path && now.hasSummary) {
                        if (now.summaryIsFresh) now else item.carryingSummary(now)
                    } else {
                        val old = saved[item.id]
                        if (old != null && old.path == item.path) item.carryingSummary(old) else item
                    }
                }
                loadedRevision = revision
                contentRevision = revision
                loading = false
                error = null

                try {
                    groups = groupsRequest.await()
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (failure: Exception) {
                    error = "分组读取失败：" + failure.message
                }
                persistHistory()
                enqueue(automaticRefreshOrder(), first = false)
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (failure: ApiException) {
            if (failure.kind == ApiErrorKind.UNAUTHORIZED) {
                connection.forgetPairing(notice = true)
            } else {
                if (contentRevision != revision) repositories = emptyList()
                error = failure.message
            }
        } catch (failure: Exception) {
            if (contentRevision != revision) repositories = emptyList()
            error = failure.message
        } finally {
            loading = false
        }
    }

    // MARK: Summary refresh

    private fun automaticRefreshOrder(): List<String> =
        repositories.filter { shouldRefreshAutomatically(it) }.sortedWith { a, b -> comparePriority(a, b) }.map { it.id }

    private fun isFrequentlyVisited(repository: Repository): Boolean {
        val visit = visits[repository.id] ?: return false
        val days = (System.currentTimeMillis() - visit.date) / 86_400_000.0
        return days <= 30 || (visit.count >= 3 && days <= 90)
    }

    private fun shouldRefreshAutomatically(repository: Repository): Boolean {
        if (groups.favorites.contains(repository.id) || isFrequentlyVisited(repository)) return true
        if (repository.needsAttention) return true
        val date = repository.commitInstant ?: return true
        return System.currentTimeMillis() - date.toEpochMilli() <= StaleDays * 86_400_000L
    }

    private fun rank(repository: Repository): Int {
        val age = repository.commitInstant?.let { (System.currentTimeMillis() - it.toEpochMilli()) / 86_400_000.0 }
        return when {
            groups.favorites.contains(repository.id) -> 0
            isFrequentlyVisited(repository) -> 1
            repository.needsAttention -> 2
            age != null && age <= ActiveDays -> 3
            !repository.hasSummary -> 4
            else -> 5
        }
    }

    private fun comparePriority(a: Repository, b: Repository): Int {
        val byRank = rank(a) - rank(b)
        if (byRank != 0) return byRank
        val byVisits = (visits[b.id]?.count ?: 0) - (visits[a.id]?.count ?: 0)
        if (byVisits != 0) return byVisits
        val dateA = a.commitInstant?.toEpochMilli() ?: 0L
        val dateB = b.commitInstant?.toEpochMilli() ?: 0L
        if (dateA != dateB) return if (dateA > dateB) -1 else 1
        return a.path.compareTo(b.path)
    }

    fun prioritize(ids: List<String>) = enqueue(ids, first = true)

    fun refreshRemaining() {
        summaryError = null
        enqueue(
            repositories.filter { !it.summaryIsFresh }.sortedWith { a, b -> comparePriority(a, b) }.map { it.id },
            first = false,
        )
    }

    fun didVisit(repository: Repository) {
        if (contentRevision != connection.revision) return
        val previous = visits[repository.id]
        visits[repository.id] = RepositoryVisit(System.currentTimeMillis(), (previous?.count ?: 0) + 1)
        persistHistory()
        prioritize(listOf(repository.id))
    }

    private fun enqueue(ids: List<String>, first: Boolean) {
        if (contentRevision != connection.revision) return
        val pending = repositories.filter { !it.summaryIsFresh }.map { it.id }.toSet() - inFlight
        val additions = ids.filter { it in pending }.distinct()
        if (first) {
            queue.removeAll(additions.toSet())
            queue.addAll(0, additions)
        } else {
            val existing = queue.toSet()
            queue.addAll(additions.filter { it !in existing })
        }
        if (summaryJob?.isActive == true || queue.isEmpty()) return
        summaryLoading = true
        summaryJob = scope.launch { loadSummaries() }
    }

    private suspend fun loadSummaries() {
        coroutineScope {
            repeat(SummaryConcurrency) { launch { summaryWorker() } }
        }
        summaryJob = null
        summaryLoading = false
        inFlight.clear()
        // Work prioritized while the last worker was finishing.
        if (summaryError == null && queue.isNotEmpty()) enqueue(emptyList(), first = false)
    }

    private suspend fun summaryWorker() {
        while (queue.isNotEmpty() && summaryError == null) {
            // Small first batches bring the most important repositories back quickly;
            // larger ones then cut the number of relayed round trips.
            val size = if (batchesStarted < SummaryConcurrency) FirstBatchSize else maxBatchSize
            batchesStarted += 1
            val batch = queue.take(size)
            queue.subList(0, batch.size).clear()
            inFlight.addAll(batch)
            try {
                val items = connection.client().get<List<Repository>>(
                    "v1/repositories",
                    mapOf("view" to "summary", "ids" to batch.joinToString(",")),
                )
                val updated = items.associateBy { it.id }
                val requested = batch.toSet()
                repositories = repositories.mapNotNull { item ->
                    updated[item.id] ?: if (item.id in requested) null else item // Deleted since discovery.
                }
                inFlight.removeAll(requested)
                persistHistory()
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: ApiException) {
                if (failure.kind == ApiErrorKind.BAD_REQUEST && batch.size > FirstBatchSize) {
                    // Older computers accept at most 8 ids per request.
                    maxBatchSize = FirstBatchSize
                    inFlight.removeAll(batch.toSet())
                    queue.addAll(0, batch)
                } else {
                    inFlight.removeAll(batch.toSet())
                    summaryError = "部分仓库状态更新失败：" + failure.message
                    queue.clear()
                    return
                }
            } catch (failure: Exception) {
                inFlight.removeAll(batch.toSet())
                summaryError = "部分仓库状态更新失败：" + failure.message
                queue.clear()
                return
            }
        }
    }

    // MARK: Groups

    /**
     * Applies `change` optimistically, then saves. If another phone saved first, re-applies the
     * same change to the latest document instead of overwriting it.
     */
    suspend fun updateGroups(change: (GroupsDocument) -> GroupsDocument) {
        val revision = connection.revision
        val previous = groups
        groups = change(groups)
        try {
            val client = connection.client()
            try {
                val saved: GroupsDocument = client.put("v1/groups", groups)
                if (connection.revision == revision) groups = saved
            } catch (conflict: ApiException) {
                if (conflict.kind != ApiErrorKind.CONFLICT) throw conflict
                val latest: GroupsDocument = client.get("v1/groups")
                if (connection.revision != revision) return
                val saved: GroupsDocument = client.put("v1/groups", change(latest))
                if (connection.revision == revision) groups = saved
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (failure: Exception) {
            if (connection.revision != revision) return
            groups = previous
            error = "分组未保存：${failure.message}"
        }
    }

    fun isFavorite(repository: Repository): Boolean = groups.favorites.contains(repository.id)

    suspend fun toggleFavorite(repository: Repository) {
        val id = repository.id
        updateGroups { document ->
            if (document.favorites.contains(id)) {
                document.copy(favorites = document.favorites - id)
            } else {
                document.copy(favorites = document.favorites + id)
            }
        }
        if (groups.favorites.contains(id)) prioritize(listOf(id))
    }

    suspend fun toggle(repository: Repository, groupId: String) {
        val id = repository.id
        updateGroups { document ->
            document.copy(
                groups = document.groups.map { group ->
                    if (group.id != groupId) group
                    else if (group.repositories.contains(id)) {
                        group.copy(repositories = group.repositories - id)
                    } else {
                        group.copy(repositories = group.repositories + id)
                    }
                },
            )
        }
    }

    // MARK: Derived

    /** Top-level repositories with uncommitted or unpushed work, most recent first. */
    val pendingWork: List<Repository>
        get() = topLevel.filter { it.hasPendingWork }.sortedWith { a, b ->
            val dateA = a.commitInstant?.toEpochMilli() ?: Long.MIN_VALUE
            val dateB = b.commitInstant?.toEpochMilli() ?: Long.MIN_VALUE
            dateB.compareTo(dateA)
        }

    /** Nested repositories (submodules, vendored components) fold under their parent. */
    val topLevel: List<Repository> get() = repositories.filter { it.parentId == null }

    fun childrenOf(repository: Repository): List<Repository> =
        repositories.filter { it.parentId == repository.id }

    fun repositoriesIn(group: RepoGroup): List<Repository> = when (group) {
        RepoGroup.Favorites -> {
            val ids = groups.favorites.toSet()
            repositories.filter { it.id in ids }
        }
        is RepoGroup.Custom -> {
            val ids = groups.groups.firstOrNull { it.id == group.id }?.repositories?.toSet() ?: emptySet()
            repositories.filter { it.id in ids }
        }
        else -> topLevel.filter { matches(it, group) }
    }

    private fun matches(repository: Repository, group: RepoGroup): Boolean {
        val age = repository.commitInstant?.let {
            (System.currentTimeMillis() - it.toEpochMilli()) / 86_400_000.0
        }
        return when (group) {
            RepoGroup.Attention -> repository.needsAttention
            RepoGroup.Active -> age != null && age <= ActiveDays
            RepoGroup.Stale -> age != null && age > StaleDays
            RepoGroup.All -> true
            is RepoGroup.Folder -> repository.root == group.root
            is RepoGroup.Source -> repository.hasSummary && repository.source == group.source
            RepoGroup.OtherSources -> repository.source?.let { (sourceCounts[it] ?: 0) < MinimumSourceSize } ?: false
            RepoGroup.Favorites, is RepoGroup.Custom -> false
        }
    }

    /** Root folders configured on the computer, in name order. */
    val folders: List<String>
        get() = topLevel.map { it.root }.distinct().sortedWith(
            compareBy(Collator.getInstance(Locale.CHINA)) { it.substringAfterLast('/') },
        )

    private val sourceCounts: Map<String?, Int>
        get() = topLevel.filter { it.hasSummary }.groupingBy { it.source }.eachCount()

    /** Sources with at least [MinimumSourceSize] repositories, largest first; "no remote" last. */
    val sources: List<String?>
        get() {
            val counts = sourceCounts
            return counts.keys
                .filter { it == null || (counts[it] ?: 0) >= MinimumSourceSize }
                .sortedWith { a, b ->
                    when {
                        a == null -> 1
                        b == null -> -1
                        else -> {
                            val byCount = (counts[b] ?: 0) - (counts[a] ?: 0)
                            if (byCount != 0) byCount else sourceName(b).compareTo(sourceName(a))
                        }
                    }
                }
        }

    fun sourceName(source: String?): String {
        if (source == null) return "无远程"
        groups.sourceNames[source]?.let { return it }
        val parts = source.split("/", limit = 2)
        val host = parts[0]
        val owner = parts.getOrElse(1) { "" }
        val hostName = mapOf(
            "github.com" to "GitHub",
            "gitee.com" to "Gitee",
            "gitlab.com" to "GitLab",
            "codeup.aliyun.com" to "阿里云 Codeup",
            "bitbucket.org" to "Bitbucket",
        )[host] ?: host
        // Codeup owners are opaque organisation ids; showing them adds noise, not meaning.
        val opaque = owner.length > 16 && owner.all { it.isDigit() || it in 'a'..'f' || it in 'A'..'F' }
        return if (owner.isEmpty() || opaque) hostName else "$owner · $hostName"
    }

    fun title(group: RepoGroup): String = when (group) {
        RepoGroup.Favorites -> "常用"
        RepoGroup.Attention -> "需要处理"
        RepoGroup.Active -> "最近活跃"
        RepoGroup.Stale -> "长期未动"
        RepoGroup.All -> "全部仓库"
        RepoGroup.OtherSources -> "其他来源"
        is RepoGroup.Folder -> group.root.substringAfterLast('/')
        is RepoGroup.Source -> sourceName(group.source)
        is RepoGroup.Custom -> groups.groups.firstOrNull { it.id == group.id }?.name ?: "分组"
    }

    fun emptyMessage(group: RepoGroup): String = when (group) {
        RepoGroup.Favorites -> "长按仓库，选择“加入常用”。"
        RepoGroup.Attention -> "所有仓库都已提交、已推送，并且有远程备份。"
        RepoGroup.Active -> "最近 $ActiveDays 天没有新的提交。"
        RepoGroup.Stale -> "没有超过半年未提交的仓库。"
        is RepoGroup.Custom -> "长按仓库，选择“添加到分组…”。"
        else -> "没有仓库。"
    }

    // MARK: Persistence

    private fun loadHistory(): RepositoryHistory? = store.string(historyKey())?.let {
        runCatching { BranchPocketJson.decodeFromString<RepositoryHistory>(it) }.getOrNull()
    }

    private fun persistHistory() {
        val ids = repositories.map { it.id }.toSet()
        val history = RepositoryHistory(
            repositories = repositories.take(2000),
            visits = visits.filterKeys { it in ids },
            groups = if (loadedRevision == connection.revision) groups else null,
        )
        runCatching { store.put(historyKey(), BranchPocketJsonOut.encodeToString(history)) }
        publishWidgetSnapshot()
    }

    /**
     * Widgets read this copy: written by the app after each refresh.
     * Mirrors iOS `Library.publishWidgetSnapshot()`.
     */
    fun publishWidgetSnapshot() {
        val ctx = context ?: return
        val snapshot: WidgetSnapshot
        if (connection.isConfigured) {
            val favorites = groups.favorites.toSet()
            val items = repositories
                .filter { it.hasSummary && (it.parentId == null || it.id in favorites) }
                .sortedWith { a, b ->
                    val dateA = a.commitInstant?.toEpochMilli() ?: Long.MIN_VALUE
                    val dateB = b.commitInstant?.toEpochMilli() ?: Long.MIN_VALUE
                    dateB.compareTo(dateA)
                }
                .map { repository ->
                    WidgetSnapshotItem(
                        id = repository.id,
                        name = repository.name,
                        branch = repository.branch,
                        changes = repository.changes ?: 0,
                        ahead = repository.ahead ?: 0,
                        behind = repository.behind ?: 0,
                        lastCommitDate = repository.lastCommitDate,
                        lastCommitSubject = repository.lastCommitSubject,
                        available = repository.available,
                        hasRemote = repository.source != null,
                        needsAttention = repository.parentId == null && repository.needsAttention,
                    )
                }
            snapshot = WidgetSnapshot(
                date = System.currentTimeMillis(),
                macName = connection.deviceName,
                paired = true,
                items = items,
                favorites = groups.favorites,
            )
        } else {
            snapshot = WidgetSnapshot.Unpaired
        }
        if (WidgetSnapshot.save(ctx, snapshot)) {
            WidgetSnapshot.notifyWidgetsChanged(ctx)
        }
    }
}
