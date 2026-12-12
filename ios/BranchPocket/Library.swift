import SwiftUI
import CryptoKit
import WidgetKit

enum RepositoryGroup: Hashable {
    case favorites, attention, active, stale, all
    case folder(String)
    case source(String?)
    case otherSources
    case custom(String)
}

/// Repositories and groups for the whole app, loaded once and shared by every screen.
@MainActor @Observable
final class Library {
    let connection: Connection
    private(set) var repositories: [Repository] = [] {
        didSet { if !repositories.isEmpty { Perf.mark("content visible") } }
    }
    private(set) var groups = GroupsDocument.empty
    private(set) var loading = false
    private(set) var loadedRevision: UUID?
    var error: String?

    nonisolated static let activeDays = 30
    nonisolated static let staleDays = 180

    private(set) var summaryLoading = false
    private(set) var summaryError: String?
    @ObservationIgnored private var summaryTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var queue: [String] = []
    @ObservationIgnored private var inFlight: Set<String> = []
    @ObservationIgnored private var visits: [String: RepositoryVisit] = [:]
    @ObservationIgnored private let storage: UserDefaults
    @ObservationIgnored private let requestRepositories: (APIClient, [String: String]) async throws -> [Repository]
    @ObservationIgnored private let requestGroups: (APIClient) async throws -> GroupsDocument

    init(connection: Connection, storage: UserDefaults = .standard,
         requestRepositories: @escaping (APIClient, [String: String]) async throws -> [Repository] = {
             try await $0.get("v1/repositories", query: $1)
         }, requestGroups: @escaping (APIClient) async throws -> GroupsDocument = {
             try await $0.get("v1/groups")
         }) {
        self.connection = connection
        self.storage = storage
        self.requestRepositories = requestRepositories
        self.requestGroups = requestGroups
    }

    private var historyKey: String {
        let scope = "local|\(connection.address)|\(connection.token)"
        return "repositoryHistory." + SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    var remainingSummaryCount: Int { repositories.filter { !$0.summaryIsFresh }.count }
    var updatedSummaryCount: Int { repositories.count - remainingSummaryCount }
    /// True while the list is the last saved snapshot and the computer has not answered yet.
    var showingSnapshot: Bool { contentRevision == connection.revision && loadedRevision != connection.revision }

    /// Parallel summary requests; round trips, not Git, dominate on Wi‑Fi.
    nonisolated static let summaryConcurrency = 3
    nonisolated static let firstBatchSize = 8
    @ObservationIgnored private var maxBatchSize = 32
    @ObservationIgnored private var batchesStarted = 0
    /// The revision whose repositories are on screen, from the server or from the saved snapshot.
    @ObservationIgnored private var contentRevision: UUID?
    /// When the Mac last answered for the repositories on screen; old for a saved snapshot.
    @ObservationIgnored private var contentDate: Date?

    func refresh() async {
        // Loading belongs to the shared library: navigating away from Home must
        // not cancel its groups request after the overview is already visible.
        refreshTask?.cancel()
        let task = Task { await refreshContents() }
        refreshTask = task
        await task.value
    }

    private func refreshContents() async {
        guard !Task.isCancelled else { return }
        summaryTask?.cancel()
        summaryTask = nil
        queue = []
        inFlight = []
        batchesStarted = 0
        summaryLoading = false
        summaryError = nil
        generation = UUID()
        let run = generation
        let revision = connection.revision
        let history = storage.data(forKey: historyKey).flatMap { try? JSONDecoder().decode(RepositoryHistory.self, from: $0) }
        visits = history?.visits ?? [:]
        if contentRevision == revision {
            // Everything on screen came from an earlier run: refresh it again, keep showing it meanwhile.
            repositories = repositories.map { $0.hasSummary ? $0.carryingSummary(from: $0) : $0 }
        }
        if loadedRevision != revision {
            repositories = []
            groups = .empty
            loadedRevision = nil
            contentRevision = nil
            error = nil
        }
        guard connection.isConfigured else { loading = false; publishWidgetSnapshot(); return }
        if contentRevision != revision, let history, !history.repositories.isEmpty {
            // Instant start: show the last snapshot now, clearly marked as old, and start
            // refreshing the important repositories before the overview round trip returns.
            repositories = history.repositories.map { $0.hasSummary ? $0.carryingSummary(from: $0) : $0 }
            groups = history.groups ?? .empty
            contentRevision = revision
            contentDate = history.savedAt ?? .distantPast  // saved before dates were recorded
            publishWidgetSnapshot()
            Perf.mark("snapshot \(repositories.count) repos")
        }
        loading = true
        defer { if isCurrent(run, revision) { loading = false } }
        do {
            let client = try connection.client()
            async let groupResult = requestGroups(client)
            async let overviewResult = requestRepositories(client, ["view": "overview"])
            // Overview and groups go out first; with a snapshot the important summaries follow at once.
            if contentRevision == revision { enqueue(automaticRefreshOrder(), first: false) }
            let overview = try await overviewResult
            guard isCurrent(run, revision), !Task.isCancelled else { return }
            Perf.mark("overview \(overview.count) repos")
            let current = Dictionary(repositories.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
            let saved = Dictionary((history?.repositories ?? []).filter(\.hasSummary).map { ($0.id, $0) },
                                   uniquingKeysWith: { _, new in new })
            repositories = overview.map { item in
                guard !item.hasSummary else { return item }
                if let now = current[item.id], now.path == item.path, now.hasSummary {
                    return now.summaryIsFresh ? now : item.carryingSummary(from: now)
                }
                if let old = saved[item.id], old.path == item.path { return item.carryingSummary(from: old) }
                return item
            }
            // Show navigable folders immediately; groups and Git state are separate work.
            loadedRevision = revision
            contentRevision = revision
            loading = false
            error = nil
            do {
                let loadedGroups = try await groupResult
                guard isCurrent(run, revision), !Task.isCancelled else { return }
                groups = loadedGroups
                Perf.mark("groups")
            } catch {
                guard isCurrent(run, revision), !Task.isCancelled else { return }
                self.error = "分组读取失败：" + error.localizedDescription
            }
            persistHistory()
            enqueue(automaticRefreshOrder(), first: false)
        } catch is CancellationError {
        } catch let failure as URLError where failure.code == .cancelled {
        } catch APIError.unpaired {
            guard isCurrent(run, revision) else { return }
            connection.forgetPairing(notice: true)
        } catch {
            guard isCurrent(run, revision) else { return }
            // Keep a snapshot on screen: it is labelled as old and details are always live.
            if contentRevision != revision { repositories = [] }
            self.error = error.localizedDescription
        }
    }

    private func automaticRefreshOrder() -> [String] {
        repositories.filter { shouldRefreshAutomatically($0) }.sorted { priority($0) < priority($1) }.map(\.id)
    }

    private func isCurrent(_ run: UUID, _ revision: UUID) -> Bool {
        generation == run && connection.revision == revision
    }

    private func isFrequentlyVisited(_ repository: Repository) -> Bool {
        guard let visit = visits[repository.id] else { return false }
        let days = Date.now.timeIntervalSince(visit.date) / 86_400
        return days <= 30 || (visit.count >= 3 && days <= 90)
    }

    private func shouldRefreshAutomatically(_ repository: Repository) -> Bool {
        if groups.favorites.contains(repository.id) || isFrequentlyVisited(repository) { return true }
        if repository.needsAttention { return true }
        guard let date = repository.lastCommitDate else { return true }
        return Date.now.timeIntervalSince(date) <= Double(Self.staleDays) * 86_400
    }

    private func priority(_ repository: Repository) -> (Int, Int, Double, String) {
        let rank: Int
        if groups.favorites.contains(repository.id) { rank = 0 }
        else if isFrequentlyVisited(repository) { rank = 1 }
        else if repository.needsAttention { rank = 2 }
        else if let date = repository.lastCommitDate, Date.now.timeIntervalSince(date) <= Double(Self.activeDays) * 86_400 { rank = 3 }
        else if !repository.hasSummary { rank = 4 }
        else { rank = 5 }
        return (rank, -(visits[repository.id]?.count ?? 0), -(repository.lastCommitDate?.timeIntervalSince1970 ?? 0), repository.path)
    }

    func prioritize(_ ids: [String]) { enqueue(ids, first: true) }

    func refreshRemaining() {
        summaryError = nil
        enqueue(repositories.filter { !$0.summaryIsFresh }.sorted { priority($0) < priority($1) }.map(\.id), first: false)
    }

    func didVisit(_ repository: Repository) {
        guard contentRevision == connection.revision else { return }
        visits[repository.id] = RepositoryVisit(date: .now, count: (visits[repository.id]?.count ?? 0) + 1)
        persistHistory()
        prioritize([repository.id])
    }

    private func enqueue(_ ids: [String], first: Bool) {
        guard contentRevision == connection.revision else { return }
        let pending = Set(repositories.filter { !$0.summaryIsFresh }.map(\.id)).subtracting(inFlight)
        var seen = Set<String>()
        let additions = ids.filter { pending.contains($0) && seen.insert($0).inserted }
        if first {
            queue.removeAll { seen.contains($0) }
            queue.insert(contentsOf: additions, at: 0)
        } else {
            let existing = Set(queue)
            queue.append(contentsOf: additions.filter { !existing.contains($0) })
        }
        guard summaryTask == nil, !queue.isEmpty else { return }
        let run = generation
        let revision = connection.revision
        summaryLoading = true
        summaryTask = Task { [weak self] in await self?.loadSummaries(run: run, revision: revision) }
    }

    private func loadSummaries(run: UUID, revision: UUID) async {
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<Self.summaryConcurrency {
                group.addTask { [weak self] in await self?.summaryWorker(run: run, revision: revision) }
            }
        }
        guard isCurrent(run, revision) else { return }
        summaryTask = nil
        summaryLoading = false
        inFlight = []
        // Work prioritized while the last worker was finishing.
        if summaryError == nil, !queue.isEmpty { enqueue([], first: false) }
    }

    private func summaryWorker(run: UUID, revision: UUID) async {
        while isCurrent(run, revision), !Task.isCancelled, summaryError == nil, !queue.isEmpty {
            // Small first batches bring the most important repositories back quickly;
            // larger ones then cut the number of relayed round trips.
            let size = batchesStarted < Self.summaryConcurrency ? Self.firstBatchSize : maxBatchSize
            batchesStarted += 1
            let batch = Array(queue.prefix(size))
            queue.removeFirst(batch.count)
            inFlight.formUnion(batch)
            do {
                let items = try await requestRepositories(connection.client(), ["view": "summary", "ids": batch.joined(separator: ",")])
                guard isCurrent(run, revision), !Task.isCancelled else { return }
                let updated = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
                let requested = Set(batch)
                repositories = repositories.compactMap { item in
                    if let replacement = updated[item.id] { return replacement }
                    return requested.contains(item.id) ? nil : item // Deleted since discovery.
                }
                inFlight.subtract(batch)
                persistHistory()
                markProgress()
            } catch is CancellationError { return
            } catch let failure as URLError where failure.code == .cancelled { return
            } catch APIError.badRequest where batch.count > Self.firstBatchSize {
                // Older computers accept at most 8 ids per request.
                guard isCurrent(run, revision) else { return }
                maxBatchSize = Self.firstBatchSize
                inFlight.subtract(batch)
                queue.insert(contentsOf: batch, at: 0)
            } catch {
                guard isCurrent(run, revision) else { return }
                inFlight.subtract(batch)
                summaryError = "部分仓库状态更新失败：" + error.localizedDescription
                queue = []
                return
            }
        }
    }

    private func markProgress() {
        let favorites = Set(groups.favorites)
        if !favorites.isEmpty, repositories.filter({ favorites.contains($0.id) }).allSatisfy(\.summaryIsFresh) {
            Perf.mark("favorites fresh (\(favorites.count))")
        }
        Perf.mark("fresh \(updatedSummaryCount)/\(repositories.count)", once: false)
    }

    private func persistHistory() {
        let ids = Set(repositories.map(\.id))
        let live = loadedRevision == connection.revision
        if live { contentDate = .now }
        let history = RepositoryHistory(repositories: Array(repositories.prefix(2000)),
                                        visits: visits.filter { ids.contains($0.key) },
                                        groups: live ? groups : nil, savedAt: contentDate)
        if let data = try? JSONEncoder().encode(history) { storage.set(data, forKey: historyKey) }
        publishWidgetSnapshot()
    }

    /// Widgets read this copy; tests and fixtures use their own storage and must not touch it.
    private func publishWidgetSnapshot() {
        guard storage == .standard else { return }
        let snapshot: WidgetSnapshot
        if connection.isConfigured {
            guard contentRevision == connection.revision, let contentDate else { return }
            let favorites = Set(groups.favorites)
            let items = repositories
                .filter { $0.hasSummary && ($0.parentId == nil || favorites.contains($0.id)) }
                .sorted { ($0.lastCommitDate ?? .distantPast) > ($1.lastCommitDate ?? .distantPast) }
                .map { repository in
                    WidgetSnapshot.Item(id: repository.id, name: repository.name, branch: repository.branch,
                                        changes: repository.changes ?? 0, ahead: repository.ahead ?? 0,
                                        behind: repository.behind ?? 0, lastCommitDate: repository.lastCommitDate,
                                        lastCommitSubject: repository.lastCommitSubject, available: repository.available,
                                        hasRemote: repository.source != nil,
                                        needsAttention: repository.parentId == nil && repository.needsAttention)
                }
            snapshot = WidgetSnapshot(date: contentDate, macName: connection.deviceName, paired: true,
                                      items: items, favorites: groups.favorites)
        } else {
            snapshot = .unpaired
        }
        if snapshot.save() { WidgetCenter.shared.reloadAllTimelines() }
    }

    /// Applies `change` optimistically, then saves. If another phone saved first, re-applies the
    /// same change to the latest document instead of overwriting it.
    func updateGroups(_ change: (inout GroupsDocument) -> Void) async {
        let revision = connection.revision
        let previous = groups
        change(&groups)
        do {
            let client = try connection.client()
            do {
                let saved: GroupsDocument = try await client.put("v1/groups", groups)
                guard connection.revision == revision else { return }
                groups = saved
            } catch APIError.conflict {
                var latest: GroupsDocument = try await client.get("v1/groups")
                guard connection.revision == revision else { return }
                change(&latest)
                let saved: GroupsDocument = try await client.put("v1/groups", latest)
                guard connection.revision == revision else { return }
                groups = saved
            }
        } catch {
            guard connection.revision == revision else { return }
            groups = previous
            self.error = "分组未保存：\(error.localizedDescription)"
        }
    }

    // MARK: Derived

    /// Top-level repositories with uncommitted or unpushed work, most recent first: the home screen's focus.
    var pendingWork: [Repository] {
        topLevel.filter(\.hasPendingWork)
            .sorted { ($0.lastCommitDate ?? .distantPast) > ($1.lastCommitDate ?? .distantPast) }
    }

    /// Nested repositories (submodules, vendored components) fold under their parent.
    var topLevel: [Repository] { repositories.filter { $0.parentId == nil } }

    func children(of repository: Repository) -> [Repository] {
        repositories.filter { $0.parentId == repository.id }
    }

    func repositories(in group: RepositoryGroup) -> [Repository] {
        switch group {
        case .favorites:
            let ids = Set(groups.favorites)
            return repositories.filter { ids.contains($0.id) }
        case .custom(let id):
            let ids = Set(groups.groups.first { $0.id == id }?.repositories ?? [])
            return repositories.filter { ids.contains($0.id) }
        default:
            return topLevel.filter { matches($0, group) }
        }
    }

    private func matches(_ repository: Repository, _ group: RepositoryGroup) -> Bool {
        let age = repository.lastCommitDate.map { Date.now.timeIntervalSince($0) / 86_400 }
        switch group {
        case .attention:
            return repository.needsAttention
        case .active: return age.map { $0 <= Double(Self.activeDays) } ?? false
        case .stale: return age.map { $0 > Double(Self.staleDays) } ?? false
        case .all: return true
        case .folder(let root): return repository.root == root
        case .source(let source): return repository.hasSummary && repository.source == source
        case .otherSources:
            return repository.source.map { (sourceCounts[$0] ?? 0) < Self.minimumSourceSize } ?? false
        case .favorites, .custom: return false
        }
    }

    /// Root folders configured on the Mac, in name order.
    var folders: [String] {
        Set(topLevel.map(\.root)).sorted {
            ($0 as NSString).lastPathComponent.localizedStandardCompare(($1 as NSString).lastPathComponent) == .orderedAscending
        }
    }

    /// One-off clones of third-party projects would each get their own row; fold them together.
    nonisolated static let minimumSourceSize = 2

    private var sourceCounts: [String?: Int] { Dictionary(grouping: topLevel.filter(\.hasSummary), by: \.source).mapValues(\.count) }

    /// Sources with at least `minimumSourceSize` repositories, largest first; "no remote" last.
    var sources: [String?] {
        let counts = sourceCounts
        return counts.keys.filter { $0 == nil || counts[$0]! >= Self.minimumSourceSize }.sorted { a, b in
            if (a == nil) != (b == nil) { return b == nil }
            return (counts[a] ?? 0, sourceName(b)) > (counts[b] ?? 0, sourceName(a))
        }
    }

    func sourceName(_ source: String?) -> String {
        guard let source else { return "无远程" }
        if let alias = groups.sourceNames[source] { return alias }
        let parts = source.split(separator: "/", maxSplits: 1).map(String.init)
        let host = parts[0]
        let owner = parts.count > 1 ? parts[1] : ""
        let hostName = ["github.com": "GitHub", "gitee.com": "Gitee", "gitlab.com": "GitLab",
                        "codeup.aliyun.com": "阿里云 Codeup", "bitbucket.org": "Bitbucket"][host] ?? host
        // Codeup owners are opaque organisation ids; showing them adds noise, not meaning.
        let opaque = owner.count > 16 && owner.allSatisfy(\.isHexDigit)
        return owner.isEmpty || opaque ? hostName : "\(owner) · \(hostName)"
    }

    func title(_ group: RepositoryGroup) -> String {
        switch group {
        case .favorites: return "常用"
        case .attention: return "需要处理"
        case .active: return "最近活跃"
        case .stale: return "长期未动"
        case .all: return "全部仓库"
        case .folder(let root): return (root as NSString).lastPathComponent
        case .source(let source): return sourceName(source)
        case .otherSources: return "其他来源"
        case .custom(let id): return groups.groups.first { $0.id == id }?.name ?? "分组"
        }
    }

    func isFavorite(_ repository: Repository) -> Bool { groups.favorites.contains(repository.id) }

    func toggleFavorite(_ repository: Repository) async {
        let id = repository.id
        await updateGroups { document in
            if let index = document.favorites.firstIndex(of: id) { document.favorites.remove(at: index) }
            else { document.favorites.append(id) }
        }
        if groups.favorites.contains(id) { prioritize([id]) }
    }

    func toggle(_ repository: Repository, in groupId: String) async {
        let id = repository.id
        await updateGroups { document in
            guard let index = document.groups.firstIndex(where: { $0.id == groupId }) else { return }
            if let member = document.groups[index].repositories.firstIndex(of: id) {
                document.groups[index].repositories.remove(at: member)
            } else {
                document.groups[index].repositories.append(id)
            }
        }
    }
}

extension RepositoryGroup {
    var icon: String {
        switch self {
        case .favorites: return "star.fill"
        case .attention: return "exclamationmark.triangle.fill"
        case .active: return "clock.fill"
        case .stale: return "moon.zzz.fill"
        case .all: return "tray.full.fill"
        case .folder: return "laptopcomputer"
        case .source(let source): return source == nil ? "icloud.slash" : "network"
        case .otherSources: return "ellipsis.circle.fill"
        case .custom: return "folder.fill"
        }
    }

    var color: Color {
        switch self {
        case .favorites: return .yellow
        case .attention: return .orange
        case .active: return .green
        case .stale: return .gray
        case .all, .custom: return .blue
        case .folder(let root): return Brand.color(for: (root as NSString).lastPathComponent)
        case .source(let source): return source == nil ? .gray : .indigo
        case .otherSources: return .gray
        }
    }

    var emptyMessage: String {
        switch self {
        case .favorites: return "长按仓库，选择“加入常用”。"
        case .attention: return "所有仓库都已提交、已推送，并且有远程备份。"
        case .active: return "最近 \(Library.activeDays) 天没有新的提交。"
        case .stale: return "没有超过半年未提交的仓库。"
        case .custom: return "长按仓库，选择“添加到分组…”。"
        default: return "没有仓库。"
        }
    }
}

private struct RepositoryVisit: Codable {
    let date: Date
    let count: Int
}

private struct RepositoryHistory: Codable {
    let repositories: [Repository]   // whole list; entries without a summary stay "pending"
    let visits: [String: RepositoryVisit]
    var groups: GroupsDocument? = nil
    var savedAt: Date? = nil
}
