import XCTest
@testable import BranchPocket

@MainActor
final class RepositoryLoadingTests: XCTestCase {
    private func connection(_ host: String = "first") -> Connection {
        let connection = Connection()
        connection.pin = "fixture"
        connection.address = "https://\(host).invalid"
        connection.token = "test-only"
        return connection
    }

    private func storage() -> UserDefaults {
        UserDefaults(suiteName: "RepositoryLoadingTests.\(UUID().uuidString)")!
    }

    private func repo(_ id: String, state: String? = "ready", age: Int = 1, changes: Int = 0) -> Repository {
        Repository(id: id, name: id, path: "/projects/\(id)", location: "projects/\(id)", root: "/projects",
                   available: true, branch: state == "pending" ? nil : "main", upstream: nil,
                   ahead: 0, behind: 0, changes: state == "pending" ? nil : changes,
                   lastCommitDate: state == "pending" ? nil : Date.now.addingTimeInterval(-Double(age) * 86_400),
                   lastCommitSubject: nil, source: state == "pending" ? nil : "github.com/test", parentId: nil,
                   summaryState: state)
    }

    private func eventually(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<200 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out", file: file, line: line)
    }

    func testOverviewAppearsBeforeSlowSummaryAndUnknownIsNotAttentionOrNoRemote() async {
        var continuation: CheckedContinuation<[Repository], Error>?
        let pending = repo("new", state: "pending")
        let library = Library(connection: connection(), storage: storage(), requestRepositories: { _, query in
            if query["view"] == "overview" { return [pending] }
            return try await withCheckedThrowingContinuation { continuation = $0 }
        }, requestGroups: { _ in .empty })
        await library.refresh()
        await eventually { continuation != nil }
        XCTAssertFalse(library.loading)
        XCTAssertTrue(library.summaryLoading)
        XCTAssertEqual(library.repositories.map(\.id), ["new"])
        XCTAssertEqual(library.repositories(in: .attention).count, 0)
        XCTAssertEqual(library.repositories(in: .source(nil)).count, 0)
        XCTAssertEqual(library.remainingSummaryCount, 1)
        continuation?.resume(returning: [repo("new", changes: 2)])
        await eventually { !library.summaryLoading }
        XCTAssertEqual(library.repositories(in: .attention).count, 1)
        XCTAssertEqual(library.remainingSummaryCount, 0)
    }

    func testHistoryPrioritizesFavoritesAndVisitsAndDefersOldReposUntilRequested() async {
        let connection = connection()
        let storage = storage()
        let old = repo("old", age: 300)
        let visited = repo("visited", age: 300)
        let favorite = repo("favorite", age: 300)
        let active = repo("active")
        let dirty = repo("dirty", age: 300, changes: 1)
        let items = [old, visited, active, favorite, dirty]
        let groups = GroupsDocument(revision: 0, favorites: [favorite.id], groups: [], sourceNames: [:])
        let seed = Library(connection: connection, storage: storage, requestRepositories: { _, _ in items },
                           requestGroups: { _ in groups })
        await seed.refresh()
        seed.didVisit(visited)
        var batches: [[String]] = []
        let pending = items.map { repo($0.id, state: "pending") }
        let library = Library(connection: connection, storage: storage, requestRepositories: { _, query in
            if query["view"] == "overview" { return pending }
            let ids = query["ids"]!.components(separatedBy: ",")
            batches.append(ids)
            return items.filter { ids.contains($0.id) }
        }, requestGroups: { _ in groups })
        await library.refresh()
        await eventually { !library.summaryLoading }
        XCTAssertEqual(batches, [["favorite", "visited", "dirty", "active"]])
        XCTAssertEqual(library.remainingSummaryCount, 1)
        XCTAssertEqual(library.repositories.first { $0.id == "old" }?.summaryState, "cached")
        library.prioritize(["old"])
        await eventually { !library.summaryLoading }
        XCTAssertEqual(batches.last, ["old"])
        XCTAssertEqual(library.remainingSummaryCount, 0)
    }

    func testSwitchComputerDiscardsLateSummaryAndDoesNotReuseHistory() async {
        let connection = connection()
        var continuation: CheckedContinuation<[Repository], Error>?
        let pending = repo("old", state: "pending")
        let next = repo("next", state: nil)
        let library = Library(connection: connection, storage: storage(), requestRepositories: { client, query in
            if client.baseURL.host == "second.invalid" { return [next] }
            if query["view"] == "overview" { return [pending] }
            return try await withCheckedThrowingContinuation { continuation = $0 }
        }, requestGroups: { _ in .empty })
        await library.refresh()
        await eventually { continuation != nil }
        connection.address = "https://second.invalid"
        connection.revision = UUID()
        await library.refresh()
        continuation?.resume(returning: [repo("old")])
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(library.repositories.map(\.id), ["next"])
        XCTAssertFalse(library.summaryLoading)
    }

    func testRepeatedRefreshDiscardsPreviousBatchEvenOnSameComputer() async {
        var previous: CheckedContinuation<[Repository], Error>?
        var overviews = 0
        let pending = repo("same", state: "pending")
        let latest = repo("same", changes: 3)
        let library = Library(connection: connection(), storage: storage(), requestRepositories: { _, query in
            if query["view"] == "overview" {
                overviews += 1
                return [overviews == 1 ? pending : latest]
            }
            // Only the first run's batch hangs; the second run may start its own batch at once.
            if previous == nil { return try await withCheckedThrowingContinuation { previous = $0 } }
            return [latest]
        }, requestGroups: { _ in .empty })
        await library.refresh()
        await eventually { previous != nil }
        await library.refresh()
        previous?.resume(returning: [repo("same", changes: 0)])
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(library.repositories.first?.changes, 3)
        XCTAssertFalse(library.summaryLoading)
    }

    func testNavigatingAwayDoesNotCancelGroupsAfterOverviewAppears() async {
        var continuation: CheckedContinuation<GroupsDocument, Error>?
        let item = repo("favorite", state: nil)
        let library = Library(connection: connection(), storage: storage(), requestRepositories: { _, _ in [item] },
                              requestGroups: { _ in try await withCheckedThrowingContinuation { continuation = $0 } })
        let caller = Task { await library.refresh() }
        await eventually { library.repositories.count == 1 && continuation != nil }
        caller.cancel()
        continuation?.resume(returning: GroupsDocument(revision: 0, favorites: [item.id], groups: [], sourceNames: [:]))
        await caller.value
        XCTAssertEqual(library.groups.favorites, [item.id])
    }

    func testBatchFailureKeepsOverviewAndRetryCompletes() async {
        var fail = true
        let pending = repo("retry", state: "pending")
        let ready = repo("retry")
        let library = Library(connection: connection(), storage: storage(), requestRepositories: { _, query in
            if query["view"] == "overview" { return [pending] }
            if fail { throw URLError(.notConnectedToInternet) }
            return [ready]
        }, requestGroups: { _ in .empty })
        await library.refresh()
        await eventually { !library.summaryLoading }
        XCTAssertNotNil(library.summaryError)
        XCTAssertEqual(library.repositories.map(\.id), ["retry"])
        fail = false
        library.refreshRemaining()
        await eventually { !library.summaryLoading }
        XCTAssertNil(library.summaryError)
        XCTAssertEqual(library.remainingSummaryCount, 0)
    }

    func testLegacyResponseDoesNotStartBatches() async {
        var requests = 0
        let complete = repo("legacy", state: nil)
        let library = Library(connection: connection(), storage: storage(), requestRepositories: { _, _ in
            requests += 1
            return [complete]
        }, requestGroups: { _ in .empty })
        await library.refresh()
        XCTAssertEqual(requests, 1)
        XCTAssertFalse(library.summaryLoading)
        XCTAssertEqual(library.remainingSummaryCount, 0)
    }

    func testVisibleRowsJumpAheadOfQueuedBatchesWhileParallelBatchesRun() async {
        let items = (0..<60).map { repo(String(format: "%02d", $0), state: "pending") }
        var waiting: [CheckedContinuation<Void, Never>] = []
        var batches: [[String]] = []
        let library = Library(connection: connection(), storage: storage(), requestRepositories: { _, query in
            if query["view"] == "overview" { return items }
            let ids = query["ids"]!.components(separatedBy: ",")
            batches.append(ids)
            if batches.count <= Library.summaryConcurrency { await withCheckedContinuation { waiting.append($0) } }
            return ids.map { self.repo($0) }
        }, requestGroups: { _ in .empty })
        await library.refresh()
        await eventually { waiting.count == Library.summaryConcurrency }
        XCTAssertEqual(batches.map(\.count), [8, 8, 8])  // Important repositories come back first.
        library.prioritize(["59", "59"])
        waiting.forEach { $0.resume() }
        await eventually { !library.summaryLoading }
        XCTAssertEqual(batches[3].first, "59")
        XCTAssertTrue(batches.dropFirst(3).allSatisfy { $0.count <= 32 })
        XCTAssertEqual(Set(batches.flatMap { $0 }).count, 60)
        XCTAssertEqual(batches.flatMap { $0 }.count, 60)
        XCTAssertEqual(library.remainingSummaryCount, 0)
    }

    func testSnapshotAppearsAndImportantSummaryStartsBeforeOverviewReturns() async {
        let connection = connection()
        let storage = storage()
        let favorite = repo("favorite", age: 300)
        let old = repo("old", age: 300)
        let groups = GroupsDocument(revision: 3, favorites: [favorite.id], groups: [], sourceNames: [:])
        let seed = Library(connection: connection, storage: storage, requestRepositories: { _, _ in [favorite, old] },
                           requestGroups: { _ in groups })
        await seed.refresh()

        var overview: CheckedContinuation<[Repository], Error>?
        var summaries: [[String]] = []
        let library = Library(connection: connection, storage: storage, requestRepositories: { _, query in
            if query["view"] == "overview" { return try await withCheckedThrowingContinuation { overview = $0 } }
            let ids = query["ids"]!.components(separatedBy: ",")
            summaries.append(ids)
            return [self.repo("favorite", changes: 4)].filter { ids.contains($0.id) }
        }, requestGroups: { _ in groups })
        let loading = Task { await library.refresh() }
        await eventually { overview != nil && library.repositories.first { $0.id == "favorite" }?.changes == 4 }
        XCTAssertTrue(library.showingSnapshot)
        XCTAssertEqual(library.groups.favorites, ["favorite"])
        XCTAssertEqual(summaries, [["favorite"]])
        XCTAssertEqual(library.repositories.first { $0.id == "old" }?.summaryState, "cached")
        overview?.resume(returning: [repo("favorite", state: "pending"), repo("old", state: "pending")])
        await loading.value
        await eventually { !library.summaryLoading }
        XCTAssertFalse(library.showingSnapshot)
        // The summary fetched before the overview is kept, not requested again.
        XCTAssertEqual(summaries, [["favorite"]])
        XCTAssertEqual(library.repositories.first { $0.id == "favorite" }?.summaryState, "ready")
    }

    func testOfflineStartKeepsSnapshotWithError() async {
        let connection = connection()
        let storage = storage()
        let seed = Library(connection: connection, storage: storage, requestRepositories: { _, _ in [self.repo("kept")] },
                           requestGroups: { _ in .empty })
        await seed.refresh()
        let library = Library(connection: connection, storage: storage, requestRepositories: { _, _ in
            throw URLError(.notConnectedToInternet)
        }, requestGroups: { _ in .empty })
        await library.refresh()
        XCTAssertEqual(library.repositories.map(\.id), ["kept"])
        XCTAssertEqual(library.repositories.first?.summaryState, "cached")
        XCTAssertNotNil(library.error)
    }

    func testOlderServerRejectingLargeBatchFallsBackToEight() async {
        let items = (0..<40).map { repo(String(format: "%02d", $0), state: "pending") }
        var accepted: [[String]] = []
        let library = Library(connection: connection(), storage: storage(), requestRepositories: { _, query in
            if query["view"] == "overview" { return items }
            let ids = query["ids"]!.components(separatedBy: ",")
            if ids.count > 8 { throw APIError.badRequest }
            accepted.append(ids)
            return ids.map { self.repo($0) }
        }, requestGroups: { _ in .empty })
        await library.refresh()
        await eventually { !library.summaryLoading }
        XCTAssertNil(library.summaryError)
        XCTAssertEqual(library.remainingSummaryCount, 0)
        XCTAssertEqual(accepted.flatMap { $0 }.count, 40)
    }

    func testPullToRefreshFetchesSummariesAgain() async {
        var requested = 0
        let library = Library(connection: connection(), storage: storage(), requestRepositories: { _, query in
            if query["view"] == "overview" { return [self.repo("again", state: "pending")] }
            requested += 1
            return [self.repo("again", changes: requested)]
        }, requestGroups: { _ in .empty })
        await library.refresh()
        await eventually { !library.summaryLoading && requested == 1 }
        await library.refresh()
        await eventually { !library.summaryLoading && requested == 2 }
        XCTAssertEqual(library.repositories.first?.changes, 2)
    }
}
