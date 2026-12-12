package dev.branchpocket.android.data

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.time.Instant
import java.time.OffsetDateTime
import java.time.format.DateTimeFormatter

/** The one JSON configuration used for both directions. */
val BranchPocketJson = Json {
    ignoreUnknownKeys = true
    explicitNulls = false
    encodeDefaults = false
    coerceInputValues = true
}

/** Request bodies keep their defaults: the groups document's `revision: 0` must reach the computer. */
val BranchPocketJsonOut = Json {
    ignoreUnknownKeys = true
    explicitNulls = false
    encodeDefaults = true
}

/** ISO-8601 with an offset ("2026-10-21T22:00:00+08:00"); tolerant of plain instants. */
fun parseDate(value: String?): Instant? {
    if (value.isNullOrBlank()) return null
    return runCatching { OffsetDateTime.parse(value, DateTimeFormatter.ISO_OFFSET_DATE_TIME).toInstant() }
        .recoverCatching { Instant.parse(value) }
        .getOrNull()
}

@Serializable
data class Repository(
    val id: String,
    val name: String,
    val path: String,
    val location: String,
    val root: String,
    val available: Boolean = true,
    val branch: String? = null,
    val upstream: String? = null,
    val ahead: Int? = null,
    val behind: Int? = null,
    val changes: Int? = null,
    val lastCommitDate: String? = null,
    val lastCommitSubject: String? = null,
    /** "github.com/example"; null when there is no usable remote. */
    val source: String? = null,
    /** Enclosing repository for submodules and vendored repos. */
    val parentId: String? = null,
    /** null = complete response from an older computer, "pending" = not read yet, "cached" = last snapshot. */
    val summaryState: String? = null,
) {
    val hasSummary: Boolean get() = summaryState != "pending"
    val summaryIsFresh: Boolean get() = summaryState == null || summaryState == "ready"

    /** "Projects/iOS" for "Projects/iOS/BranchPocket": the name already gets its own line. */
    val parentLocation: String get() = location.substringBeforeLast('/', "")
    val isDirty: Boolean get() = (changes ?: 0) > 0
    val hasPendingWork: Boolean get() = hasSummary && available && (isDirty || (ahead ?: 0) > 0)
    val needsAttention: Boolean
        get() = hasSummary && (!available || isDirty || (ahead ?: 0) > 0 || source == null)
    val commitInstant: Instant? get() = parseDate(lastCommitDate)
    val initial: String get() = name.firstOrNull()?.uppercase() ?: "#"

    /** Keeps the old Git state while the fresh overview only says "pending". */
    fun carryingSummary(previous: Repository): Repository = copy(
        available = previous.available,
        branch = previous.branch,
        upstream = previous.upstream,
        ahead = previous.ahead,
        behind = previous.behind,
        changes = previous.changes,
        lastCommitDate = previous.lastCommitDate,
        lastCommitSubject = previous.lastCommitSubject,
        source = previous.source,
        summaryState = "cached",
    )
}

@Serializable
data class RepositoryDetail(
    val revision: String? = null,
    val branch: String? = null,
    val upstream: String? = null,
    val ahead: Int = 0,
    val behind: Int = 0,
    val files: List<FileChange> = emptyList(),
    val commits: List<Commit> = emptyList(),
    val branches: List<Branch> = emptyList(),
    val remotes: List<String>? = null,
    val branchOperations: Boolean? = null,
    val writable: Boolean? = null,
    val ai: Boolean? = null,
)

@Serializable
data class FileChange(
    val path: String,
    val oldPath: String? = null,
    /** staged, unstaged, untracked, conflict, commit */
    val kind: String,
    /** Git status letter: M A D R C T U ? */
    val status: String,
    val additions: Int? = null,
    val deletions: Int? = null,
) {
    val id: String get() = kind + "\u0000" + path
    val fileName: String get() = path.substringAfterLast('/')
    val directory: String get() = path.substringBeforeLast('/', "")
}

@Serializable
data class Commit(
    val hash: String,
    val shortHash: String,
    val author: String,
    val date: String? = null,
    val subject: String,
) {
    val id: String get() = hash
    val instant: Instant? get() = parseDate(date)
}

@Serializable
data class CommitDetail(
    val hash: String,
    val author: String,
    val date: String? = null,
    val message: String,
    val files: List<FileChange> = emptyList(),
)

@Serializable
data class Branch(
    val name: String,
    val current: Boolean = false,
    val remote: Boolean = false,
    val upstream: String? = null,
    /** "ahead 1, behind 2" or "gone". */
    val track: String? = null,
    val date: String? = null,
) {
    val id: String get() = (if (remote) "remote/" else "local/") + name
    val instant: Instant? get() = parseDate(date)

    /** ↑1 ↓2 suffix for the branch row. */
    val trackLabel: String
        get() {
            val value = track ?: return ""
            if (value == "gone") return " · 上游已删除"
            val arrows = value.split(',').mapNotNull { part ->
                val text = part.trim()
                when {
                    text.startsWith("ahead ") -> "↑" + text.removePrefix("ahead ")
                    text.startsWith("behind ") -> "↓" + text.removePrefix("behind ")
                    else -> null
                }
            }
            return if (arrows.isEmpty()) "" else " · " + arrows.joinToString(" ")
        }
}

@Serializable
data class DiffResponse(val diff: String)

@Serializable
data class OperationResult(val message: String)

@Serializable
data class ServerFailure(val error: String)

/** Stored on the computer so every phone sees the same groups; `revision` guards concurrent edits. */
@Serializable
data class GroupsDocument(
    val revision: Int = 0,
    val favorites: List<String> = emptyList(),
    val groups: List<CustomGroup> = emptyList(),
    val sourceNames: Map<String, String> = emptyMap(),
) {
    companion object {
        val Empty = GroupsDocument()
    }
}

@Serializable
data class CustomGroup(
    val id: String,
    val name: String,
    val repositories: List<String> = emptyList(),
)

@Serializable
data class BranchOperationRequest(
    val action: String,
    val revision: String,
    val branch: String,
    val start: String? = null,
    val checkout: Boolean? = null,
    val newName: String? = null,
    val remote: String? = null,
    val remoteName: String? = null,
    val setUpstream: Boolean? = null,
    val remoteBranch: String? = null,
    val createLocal: Boolean? = null,
)

/** Group of repositories shown on the home screen and in list screens. */
sealed interface RepoGroup {
    data object Favorites : RepoGroup
    data object Attention : RepoGroup
    data object Active : RepoGroup
    data object Stale : RepoGroup
    data object All : RepoGroup
    data object OtherSources : RepoGroup
    data class Folder(val root: String) : RepoGroup
    data class Source(val source: String?) : RepoGroup
    data class Custom(val id: String) : RepoGroup
}

// MARK: - AI Features

@Serializable
data class AIStep(
    val action: String,
    val path: String? = null,
    val message: String? = null,
    val branch: String? = null,
    val start: String? = null,
    val checkout: Boolean? = null,
    val newName: String? = null,
    val remote: String? = null,
    val remoteName: String? = null,
    val setUpstream: Boolean? = null,
    val remoteBranch: String? = null,
    val createLocal: Boolean? = null,
) {
    /**
     * Rendered from action + params only, never from model prose, so the user sees exactly what runs.
     * Matches iOS AIStep.title 1:1.
     */
    val title: String?
        get() {
            val b = branch ?: "?"
            return when (action) {
                "stage" -> "暂存 ${path ?: "?"}"
                "unstage" -> "取消暂存 ${path ?: "?"}"
                "commit" -> "提交：${message ?: ""}"
                "fetch" -> "获取远程更新"
                "pull" -> "拉取"
                "push" -> "推送"
                "createBranch" -> {
                    val from = start?.let { if (it == "HEAD") "" else "（基于 $it）" } ?: ""
                    "新建分支 $b$from${if (checkout == true) "（并切换）" else ""}"
                }
                "switchBranch" -> "切换到分支 $b"
                "deleteBranch" -> "删除分支 $b"
                "renameBranch" -> "重命名分支 $b → ${newName ?: "?"}"
                "pushBranch" ->
                    "推送分支 $b 到 ${remote ?: "origin"}/${remoteName ?: b}${if (setUpstream == true) "（设为上游）" else ""}"
                "trackBranch" -> {
                    val local = if (createLocal == true) "（建本地分支 $b${if (checkout == true) "并切换" else ""}）" else ""
                    "跟踪远程分支 ${remoteBranch ?: "?"}$local"
                }
                else -> null
            }
        }
}

@Serializable
data class AIPlan(
    val summary: String? = null,
    val steps: List<AIStep> = emptyList(),
)

@Serializable
data class AIMessage(
    val role: String,
    val content: String,
)

@Serializable
data class AIChatRequest(
    val messages: List<AIMessage>,
)

@Serializable
data class AIChatResponse(
    val reply: String? = null,
    val plan: AIPlan? = null,
    val revision: String? = null,
)

@Serializable
data class AIExecuteRequest(
    val revision: String,
    val steps: List<AIStep>,
)

@Serializable
data class AIStepResult(
    val action: String,
    val ok: Boolean,
    val message: String,
)

@Serializable
data class AIExecuteResponse(
    val results: List<AIStepResult> = emptyList(),
)

@Serializable
data class AICommitMessage(
    val message: String,
)

@Serializable
data class AIExplainRequest(
    val commit: String? = null,
    val path: String? = null,
    val oldPath: String? = null,
    val staged: Boolean? = null,
)

@Serializable
data class AIExplainResponse(
    val text: String,
)
