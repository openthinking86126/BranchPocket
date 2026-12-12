#if DEBUG
import Foundation

/// Deterministic UI-test data: no real credentials, network requests or repository writes.
@MainActor
enum RepositoryLoadingFixture {
    static func makeLibraryIfRequested() -> Library? {
        if ProcessInfo.processInfo.arguments.contains("--design-fixture") { return designLibrary() }
        guard ProcessInfo.processInfo.arguments.contains("--repository-loading-fixture") else { return nil }
        let connection = Connection()
        connection.pin = "fixture"
        connection.localName = "Demo Mac"
        connection.address = "https://fixture.invalid"
        connection.token = "ui-test-only"
        let items = [repository("favorite-repo", age: 2, state: "cached"),
                     repository("new-repo", age: 1, state: "pending"),
                     repository("archive-repo", age: 300, state: "cached")]
        let groups = GroupsDocument(revision: 0, favorites: ["favorite-repo"], groups: [], sourceNames: [:])
        return Library(connection: connection,
                       storage: UserDefaults(suiteName: "RepositoryLoadingFixture.\(UUID().uuidString)")!,
                       requestRepositories: { _, query in
            if query["view"] == "overview" { return items }
            try await Task.sleep(for: .seconds(4))
            let ids = (query["ids"] ?? "").components(separatedBy: ",")
            return items.filter { ids.contains($0.id) }.map { item in
                repository(item.id, age: item.id == "archive-repo" ? 300 : 1, state: "ready")
            }
        }, requestGroups: { _ in groups })
    }

    /// Realistic-looking data for screenshots of the home screen.
    private static func designLibrary() -> Library {
        let connection = Connection()
        connection.pin = "fixture"
        connection.localName = "Demo Mac"
        connection.address = "https://fixture.invalid"
        connection.token = "ui-test-only"
        // name, root, days since commit, changes, ahead, source
        let rows: [(String, String, Int, Int, Int, String?)] = [
            ("PaperGarden", "Projects", 0, 2, 0, "github.com/example"), ("BranchPocket", "Projects", 1, 3, 1, "github.com/example"),
            ("timeline", "Projects", 2, 0, 2, "github.com/example"), ("blog", "Projects", 5, 0, 0, "github.com/example"),
            ("dotfiles", "Projects", 9, 0, 0, "github.com/example"), ("atlas-home", "Studio", 3, 12, 0, "git.example.org/demo"),
            ("atlas-admin", "Studio", 14, 0, 0, "git.example.org/demo"), ("atlas-api", "Studio", 21, 0, 0, "git.example.org/demo"),
            ("scratch", "Projects", 40, 2, 0, nil), ("swift-collections", "Libraries", 60, 0, 0, "github.com/apple"),
            ("swift-nio", "Libraries", 90, 0, 0, "github.com/apple"), ("vapor", "Libraries", 200, 0, 0, "github.com/vapor"),
            ("old-prototype", "Projects", 400, 0, 0, nil), ("Alamofire", "Libraries", 300, 0, 0, "github.com/Alamofire"),
        ]
        let items = rows.map { row in
            Repository(id: row.0, name: row.0, path: "~/\(row.1)/\(row.0)", location: "\(row.1)/\(row.0)",
                       root: "~/\(row.1)", available: true, branch: row.0 == "PaperGarden" ? "feature/button" : "main",
                       upstream: "origin/main", ahead: row.4, behind: 0, changes: row.3,
                       lastCommitDate: Date.now.addingTimeInterval(-Double(row.2) * 86_400 - 3_600),
                       lastCommitSubject: nil, source: row.5, parentId: nil, summaryState: "ready")
        }
        let groups = GroupsDocument(revision: 0, favorites: ["BranchPocket", "PaperGarden", "atlas-home"],
                                    groups: [CustomGroup(id: "g1", name: "家里的小工具", repositories: ["PaperGarden", "timeline"])],
                                    sourceNames: [:])
        return Library(connection: connection,
                       storage: UserDefaults(suiteName: "DesignFixture.\(UUID().uuidString)")!,
                       requestRepositories: { _, _ in items }, requestGroups: { _ in groups })
    }

    private static func repository(_ id: String, age: Int, state: String) -> Repository {
        Repository(id: id, name: id, path: "/projects/\(id)", location: "projects/\(id)", root: "/projects",
                   available: true, branch: state == "pending" ? nil : "main", upstream: nil,
                   ahead: 0, behind: 0, changes: state == "pending" ? nil : 0,
                   lastCommitDate: state == "pending" ? nil : Date.now.addingTimeInterval(-Double(age) * 86_400),
                   lastCommitSubject: nil, source: state == "pending" ? nil : "github.com/example", parentId: nil,
                   summaryState: state)
    }
}
#endif

#if DEBUG
/// Read-only UI test fixture. Only served for the reserved .invalid host in Debug.
enum DemoRepository {
    static func response<T: Decodable>(path: String, query: [String: String]) throws -> T {
        let payload: [String: Any]
        if path == "v1/repositories/PaperGarden" {
            payload = [
                "branch": "feature/button", "upstream": "origin/main", "ahead": 0, "behind": 0,
                "commits": [], "branches": [], "writable": false, "branchOperations": false,
                "files": [
                    ["path": "Views/LoginView.swift", "kind": "unstaged", "status": "M", "additions": 2, "deletions": 1],
                    ["path": "Styles/ButtonStyle.swift", "kind": "unstaged", "status": "M", "additions": 1, "deletions": 1]
                ]
            ]
        } else if path == "v1/repositories/PaperGarden/diff" {
            let login = query["path"] == "Views/LoginView.swift"
            payload = ["diff": login ? """
            @@ -18,6 +18,7 @@
             struct LoginView: View {
                 var body: some View {
                     Button("登录") {
            -            signIn()
            +            guard isValid else { return }
            +            signIn(email)
                     }
                 }
            """ : "@@ -9 +9 @@\n-    .padding(8)\n+    .padding(12)\n"]
        } else { throw APIError.message("演示仅提供 PaperGarden 的文件改动") }
        return try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: payload))
    }
}
#endif
