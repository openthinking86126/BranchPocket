import SwiftUI

@main
struct BranchPocketApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var push
    @State private var library: Library
    @State private var assistant: Assistant

    init() {
        let library: Library = {
            #if DEBUG
            if let fixture = RepositoryLoadingFixture.makeLibraryIfRequested() { return fixture }
            #endif
            Perf.mark("launch")
            return Library(connection: Connection())
        }()
        _library = State(initialValue: library)
        _assistant = State(initialValue: Assistant(library: library))
    }

    @State private var path = NavigationPath()
    /// A widget's repository that is not loaded yet (cold start); opened once it appears.
    @State private var pendingRepository: String?

    var body: some Scene {
        WindowGroup {
            NavigationStack(path: $path) { HomeView() }
                // Its own window, above every sheet, like a system assistant.
                // Must sit inside .environment(...) so it can read the assistant.
                .background { AssistantWindowInstaller(enabled: library.connection.isConfigured) }
                .environment(library)
                .environment(assistant)
                .tint(Brand.indigo)
                .onOpenURL(perform: open)
                .onChange(of: library.repositories) { openPendingRepository() }
                // A tapped notification, including one that launched the app.
                .task(id: push.openURL) {
                    guard let url = push.openURL else { return }
                    push.openURL = nil
                    open(url)
                }
                // Paired with a Mac (again): it needs this phone's push token.
                .onChange(of: library.connection.revision) {
                    if AppDelegate.enabled && library.connection.isConfigured {
                        UIApplication.shared.registerForRemoteNotifications()
                    }
                }
        }
    }

    /// Links from the widgets and notifications: branchpocket://attention, branchpocket://favorites, branchpocket://repository/<id>.
    private func open(_ url: URL) {
        guard url.scheme == "branchpocket" else { return }
        pendingRepository = nil
        assistant.dismiss()
        path = NavigationPath()
        switch url.host() {
        case "attention": path.append(RepositoryGroup.attention)
        case "favorites": path.append(RepositoryGroup.favorites)
        case "repository":
            pendingRepository = url.pathComponents.dropFirst().first
            openPendingRepository()
        default: break
        }
    }

    private func openPendingRepository() {
        guard let id = pendingRepository, let repository = library.repositories.first(where: { $0.id == id }) else { return }
        pendingRepository = nil
        path.append(repository)
    }
}
