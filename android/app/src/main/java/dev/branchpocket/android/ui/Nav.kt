package dev.branchpocket.android.ui

import dev.branchpocket.android.data.Commit
import dev.branchpocket.android.data.CustomGroup
import dev.branchpocket.android.data.FileChange
import dev.branchpocket.android.data.RepoGroup
import dev.branchpocket.android.data.Repository

/** One entry in the app's back stack. Android has no value-typed navigation here on purpose:
 *  the stack is tiny, and this keeps the screens readable without a navigation library. */
sealed interface Screen {
    data object Home : Screen
    data class Group(val group: RepoGroup) : Screen
    data class Repo(val repository: Repository) : Screen
    data class Diff(
        val repository: Repository,
        val file: FileChange,
        val commit: String?,
        val aiEnabled: Boolean = false,
    ) : Screen
    data class CommitDetail(
        val repository: Repository,
        val commit: Commit,
        val aiEnabled: Boolean = false,
    ) : Screen
    data object Settings : Screen
    data object Pairing : Screen
}

/** What the "name this thing" dialog is currently renaming. */
sealed interface Naming {
    data object NewGroup : Naming
    data class RenameGroup(val group: CustomGroup) : Naming
    data class RenameSource(val source: String) : Naming

    val title: String
        get() = when (this) {
            NewGroup -> "新建分组"
            is RenameGroup -> "重命名分组"
            is RenameSource -> "重命名来源"
        }
}
