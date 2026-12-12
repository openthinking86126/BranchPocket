import AppIntents
import WidgetKit

struct RepositoryEntity: AppEntity {
    let id: String
    let name: String

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "仓库"
    static let defaultQuery = RepositoryQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ item: WidgetSnapshot.Item) { id = item.id; name = item.name }
}

/// Choices come from the app's last snapshot: favorites first, then the rest by recent commits.
struct RepositoryQuery: EntityStringQuery {
    private var all: [WidgetSnapshot.Item] {
        guard let snapshot = WidgetSnapshot.load() else { return [] }
        let favorites = snapshot.favoriteItems
        let ids = Set(favorites.map(\.id))
        return favorites + snapshot.items.filter { !ids.contains($0.id) }
    }

    func entities(for identifiers: [String]) async throws -> [RepositoryEntity] {
        let wanted = Set(identifiers)
        return all.filter { wanted.contains($0.id) }.map(RepositoryEntity.init)
    }

    func entities(matching string: String) async throws -> [RepositoryEntity] {
        all.filter { $0.name.localizedCaseInsensitiveContains(string) }.map(RepositoryEntity.init)
    }

    func suggestedEntities() async throws -> [RepositoryEntity] { all.prefix(50).map(RepositoryEntity.init) }

    func defaultResult() async -> RepositoryEntity? { all.first.map(RepositoryEntity.init) }
}

struct SelectRepositoryIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "选择仓库"
    static let description = IntentDescription("小组件显示哪个仓库。")

    @Parameter(title: "仓库")
    var repository: RepositoryEntity?
}

struct RepositoryProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: .sample, repositoryId: "a")
    }

    func snapshot(for configuration: SelectRepositoryIntent, in context: Context) async -> SnapshotEntry {
        guard let snapshot = WidgetSnapshot.load() else { return placeholder(in: context) }
        return SnapshotEntry(date: .now, snapshot: snapshot, repositoryId: configuration.repository?.id ?? snapshot.favoriteItems.first?.id ?? snapshot.items.first?.id)
    }

    func timeline(for configuration: SelectRepositoryIntent, in context: Context) async -> Timeline<SnapshotEntry> {
        let snapshot = WidgetSnapshot.load()
        let id = configuration.repository?.id ?? snapshot?.favoriteItems.first?.id ?? snapshot?.items.first?.id
        return snapshotTimeline { SnapshotEntry(date: $0, snapshot: snapshot, repositoryId: id) }
    }
}
