package dev.branchpocket.android

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import dev.branchpocket.android.data.Assistant
import dev.branchpocket.android.data.Connection
import dev.branchpocket.android.data.Library
import dev.branchpocket.android.data.Store
import dev.branchpocket.android.ui.Screen

/**
 * Holds the two long-lived objects (connection + library) and the back stack, so rotation
 * and process-level recreation keep the data instead of refetching.
 */
class AppViewModel(application: Application) : AndroidViewModel(application) {

    private val store = Store(application)
    val connection = Connection(store, viewModelScope)
    val library = Library(connection, store, viewModelScope, application)
    val assistant = Assistant(library, viewModelScope)

    var stack by mutableStateOf<List<Screen>>(listOf(Screen.Home))
        private set

    /** Sort order for repository lists, shared by every group and remembered across launches. */
    var repositorySort by mutableStateOf(store.string("repositorySort", "recent"))
        private set

    fun updateRepositorySort(value: String) {
        repositorySort = value
        store.put("repositorySort", value)
    }

    val current: Screen get() = stack.last()

    fun push(screen: Screen) {
        if (stack.lastOrNull() == screen) return
        stack = stack + screen
    }

    fun pop() {
        if (stack.size > 1) stack = stack.dropLast(1)
    }

    /** Switches computer or LAN server: the old screens no longer make sense. */
    fun popToHome() {
        stack = listOf(Screen.Home)
    }
}
