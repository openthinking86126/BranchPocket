import Foundation

/// What the widgets show: written by the app after each refresh, read by the widget extension.
/// Widgets never talk to the Mac themselves; the app is the only one on the local network.
struct WidgetSnapshot: Codable {
    struct Item: Codable, Identifiable, Hashable {
        let id: String
        let name: String
        let branch: String?
        let changes: Int
        let ahead: Int
        let behind: Int
        let lastCommitDate: Date?
        let lastCommitSubject: String?
        let available: Bool
        let hasRemote: Bool
        let needsAttention: Bool
    }

    var date: Date
    var macName: String
    var paired: Bool
    /// Top-level repositories with a known state, most recently committed first.
    var items: [Item]
    var favorites: [String]

    static let unpaired = WidgetSnapshot(date: .now, macName: "Mac", paired: false, items: [], favorites: [])

    static let appGroup = Bundle.main.object(forInfoDictionaryKey: "SharedApplicationGroup") as? String ?? "group.dev.branchpocket.ios"
    private static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appending(path: "widget-snapshot.json")
    }

    static func load() -> WidgetSnapshot? {
        guard let url = Self.fileURL, let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }

    @discardableResult
    func save() -> Bool {
        guard let url = Self.fileURL else { return false }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(self) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    /// Uncommitted or unpushed work first, then the rest (no remote, unavailable); each newest first.
    var attention: [Item] {
        let all = items.filter(\.needsAttention)
        let pending: (Item) -> Bool = { $0.available && ($0.changes > 0 || $0.ahead > 0) }
        return all.filter(pending) + all.filter { !pending($0) }
    }
    var favoriteItems: [Item] {
        let byId = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return favorites.compactMap { byId[$0] }
    }

    /// Deep links handled by the app: branchpocket://repository/<id>, branchpocket://attention.
    static func url(for item: Item) -> URL {
        var components = URLComponents()
        components.scheme = "branchpocket"
        components.host = "repository"
        components.path = "/" + item.id
        return components.url ?? attentionURL
    }
    static let attentionURL = URL(string: "branchpocket://attention")!
    static let favoritesURL = URL(string: "branchpocket://favorites")!
}
