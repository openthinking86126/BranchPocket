package dev.branchpocket.android

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import dev.branchpocket.android.data.RepoGroup
import dev.branchpocket.android.ui.AssistantHost
import dev.branchpocket.android.ui.CommitDetailScreen
import dev.branchpocket.android.ui.DiffScreen
import dev.branchpocket.android.ui.GroupScreen
import dev.branchpocket.android.ui.HomeScreen
import dev.branchpocket.android.ui.PairingScreen
import dev.branchpocket.android.ui.RepositoryScreen
import dev.branchpocket.android.ui.Screen
import dev.branchpocket.android.ui.SettingsScreen
import dev.branchpocket.android.ui.theme.BranchPocketTheme

class MainActivity : ComponentActivity() {

    private val model: AppViewModel by viewModels()
    private var pendingRepositoryId by mutableStateOf<String?>(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        handleIntent(intent)
        setContent {
            BranchPocketTheme {
                Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
                    Box(Modifier.fillMaxSize()) {
                        BranchPocketNavigation(model)
                        AssistantHost(
                            assistant = model.assistant,
                            enabled = model.connection.isConfigured,
                        )
                    }
                }
            }

            LaunchedEffect(model.library.repositories, pendingRepositoryId) {
                val targetId = pendingRepositoryId ?: return@LaunchedEffect
                val repo = model.library.repositories.firstOrNull { it.id == targetId }
                if (repo != null) {
                    pendingRepositoryId = null
                    model.popToHome()
                    model.push(Screen.Repo(repo))
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    private fun handleIntent(intent: Intent?) {
        val uri: Uri = intent?.data ?: return
        if (uri.scheme != "branchpocket") return

        model.assistant.dismiss()
        pendingRepositoryId = null

        when (uri.host) {
            "attention" -> {
                model.popToHome()
                model.push(Screen.Group(RepoGroup.Attention))
            }
            "favorites" -> {
                model.popToHome()
                model.push(Screen.Group(RepoGroup.Favorites))
            }
            "repository" -> {
                val id = uri.pathSegments.firstOrNull() ?: return
                val repo = model.library.repositories.firstOrNull { it.id == id }
                if (repo != null) {
                    model.popToHome()
                    model.push(Screen.Repo(repo))
                } else {
                    pendingRepositoryId = id
                }
            }
        }
    }
}

/**
 * Deliberately not Jetpack Navigation: the graph is a five-screen stack and every entry needs the
 * live `Repository` object anyway, so a `List<Screen>` in the ViewModel is smaller and clearer.
 */
@Composable
private fun BranchPocketNavigation(model: AppViewModel) {
    BackHandler(enabled = model.stack.size > 1) { model.pop() }

    when (val screen = model.current) {
        Screen.Home -> HomeScreen(model)
        is Screen.Group -> GroupScreen(model, screen.group)
        is Screen.Repo -> RepositoryScreen(model, screen.repository)
        is Screen.Diff -> DiffScreen(model, screen.repository, screen.file, screen.commit, screen.aiEnabled)
        is Screen.CommitDetail -> CommitDetailScreen(model, screen.repository, screen.commit, screen.aiEnabled)
        Screen.Settings -> SettingsScreen(model)
        Screen.Pairing -> PairingScreen(model)
    }
}
