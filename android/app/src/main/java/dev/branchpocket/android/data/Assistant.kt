package dev.branchpocket.android.data

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import java.util.UUID

/** One message entry in an AI conversation. */
data class AIEntry(
    val id: String = UUID.randomUUID().toString(),
    val role: Role,
    val text: String,
    val plan: AIPlan? = null,
    val revision: String? = null,
    val planHandled: Boolean = false,
) {
    enum class Role { User, Assistant, Result, Error }
}

/**
 * One conversation. A repository's conversation can propose Git plans;
 * the general one (no repository) cannot.
 */
class AIConversation(
    val repository: Repository?,
    private val scope: CoroutineScope,
) {
    var entries by mutableStateOf<List<AIEntry>>(emptyList())
        private set
    var waiting by mutableStateOf(false)
        private set
    var draft by mutableStateOf("")

    private val route: String
        get() = repository?.let { "v1/repositories/${it.id}/ai/" } ?: "v1/ai/"

    fun reset() {
        if (!waiting) entries = emptyList()
    }

    fun cancelPlan(id: String) {
        entries = entries.map { if (it.id == id) it.copy(planHandled = true) else it }
    }

    fun send(raw: String, connection: Connection) {
        val text = raw.trim()
        if (text.isEmpty() || waiting) return
        draft = ""
        val userEntry = AIEntry(role = AIEntry.Role.User, text = text)
        entries = entries + userEntry
        waiting = true

        scope.launch {
            try {
                // History lives only on the phone; execution results go along as assistant turns so the model knows what ran.
                val messages = entries.mapNotNull { entry ->
                    when (entry.role) {
                        AIEntry.Role.User -> AIMessage(role = "user", content = entry.text)
                        AIEntry.Role.Assistant, AIEntry.Role.Result ->
                            if (entry.text.isEmpty()) null else AIMessage(role = "assistant", content = entry.text)
                        AIEntry.Role.Error -> null
                    }
                }
                val response: AIChatResponse = connection.client().postJson(
                    route + "chat",
                    AIChatRequest(messages = messages),
                    AI.TIMEOUT_MS,
                )
                entries = entries + AIEntry(
                    role = AIEntry.Role.Assistant,
                    text = response.reply ?: "",
                    plan = response.plan,
                    revision = response.revision,
                )
            } catch (c: CancellationException) {
                throw c
            } catch (failure: Exception) {
                entries = entries + AIEntry(
                    role = AIEntry.Role.Error,
                    text = describe(failure),
                )
            } finally {
                waiting = false
            }
        }
    }

    suspend fun execute(id: String, connection: Connection): Boolean {
        if (repository == null || waiting) return false
        val entry = entries.firstOrNull { it.id == id } ?: return false
        val plan = entry.plan ?: return false
        val revision = entry.revision ?: return false

        entries = entries.map { if (it.id == id) it.copy(planHandled = true) else it }
        waiting = true
        try {
            val response: AIExecuteResponse = connection.client().postJson(
                route + "execute",
                AIExecuteRequest(revision = revision, steps = plan.steps),
                AI.EXECUTE_TIMEOUT_MS,
            )
            val lines = response.results.map { (if (it.ok) "✓ " else "✗ ") + it.message }.toMutableList()
            if (response.results.size < plan.steps.size) {
                lines.add("其余 ${plan.steps.size - response.results.size} 步未执行")
            }
            entries = entries + AIEntry(
                role = AIEntry.Role.Result,
                text = "执行结果\n" + lines.joinToString("\n"),
            )
            return true
        } catch (c: CancellationException) {
            throw c
        } catch (failure: Exception) {
            entries = entries + AIEntry(
                role = AIEntry.Role.Error,
                text = describe(failure) + "\n请检查刷新后的状态再重试。",
            )
            return true
        } finally {
            waiting = false
        }
    }

    private fun describe(error: Throwable): String {
        val text = error.message ?: "未知错误"
        return if (text == "Not found" || text.contains("404")) {
            "Mac 上的 BranchPocket 版本过旧，请先更新 Mac 版"
        } else {
            text
        }
    }
}

/**
 * The floating assistant for the whole app. Screens report their repository as they appear,
 * so the panel always talks about the screen underneath it.
 */
class Assistant(
    private val library: Library,
    private val scope: CoroutineScope,
) {
    var isPresented by mutableStateOf(false)

    /** The repository of the screen on top; null on Home and the group lists (general mode). */
    var repository by mutableStateOf<Repository?>(null)

    /** Bumped after a plan ran in a repository, so its screen reloads. */
    val executions = mutableStateMapOf<String, Int>()

    private val conversations = mutableMapOf<String, AIConversation>()

    val connection: Connection get() = library.connection

    /** One conversation per repository (and one general), kept while the app runs. */
    val conversation: AIConversation
        get() {
            val key = repository?.id ?: ""
            return conversations.getOrPut(key) {
                AIConversation(repository, scope)
            }
        }

    fun present() {
        isPresented = true
    }

    fun dismiss() {
        isPresented = false
    }

    fun execute(entryId: String) {
        val targetRepo = repository
        scope.launch {
            val conv = conversation
            if (conv.execute(entryId, connection)) {
                if (targetRepo != null) {
                    executions[targetRepo.id] = (executions[targetRepo.id] ?: 0) + 1
                }
                library.refresh()
            }
        }
    }

    companion object {
        /** "/Users/me/Projects/app" → "~/Projects/app". */
        fun displayPath(path: String): String =
            path.replace(Regex("^/Users/[^/]+"), "~")
    }
}
