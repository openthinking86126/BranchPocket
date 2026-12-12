import XCTest
@testable import BranchPocket

final class GitOperationAvailabilityTests: XCTestCase {
    private func state(kind: String? = nil, upstream: String? = "origin/main", ahead: Int = 0,
                       behind: Int = 0, revision: String? = "snapshot") -> GitOperationAvailability {
        let files = kind.map { [FileChange(path: "file.txt", oldPath: nil, kind: $0, status: "M", additions: 1, deletions: 0)] } ?? []
        return GitOperationAvailability(detail: RepositoryDetail(revision: revision, branch: "main",
            upstream: upstream, ahead: ahead, behind: behind, files: files, commits: [], branches: []))
    }

    func testLocalCommitDoesNotRequireRemote() {
        XCTAssertNil(state(kind: "staged", upstream: nil).reason(for: "commit"))
        XCTAssertNotNil(state(kind: "unstaged").reason(for: "commit"))
        XCTAssertNotNil(state(kind: "conflict").reason(for: "commit"))
        XCTAssertEqual(state(kind: "staged").stagedCount, 1)
    }

    func testSyncGuardsMatchWorkflow() {
        XCTAssertNil(state(kind: "unstaged", upstream: nil).reason(for: "fetch"))
        XCTAssertNotNil(state(upstream: nil).reason(for: "push"))
        XCTAssertNotNil(state(kind: "untracked").reason(for: "pull"))
        XCTAssertNotNil(state(ahead: 1, behind: 1).reason(for: "pull"))
        XCTAssertNotNil(state(behind: 1).reason(for: "push"))
        XCTAssertNil(state(behind: 1).reason(for: "pull"))
        XCTAssertNil(state(kind: "unstaged", ahead: 1).reason(for: "push"))
        XCTAssertNotNil(state(revision: nil).reason(for: "fetch"))
    }

    func testNextActionFollowsWorkflowOrder() {
        func next(_ kinds: [String], upstream: String? = "origin/main", ahead: Int = 0, behind: Int = 0,
                  remotes: [String]? = ["origin"]) -> GitOperationAvailability.NextAction? {
            let files = kinds.enumerated().map { FileChange(path: "f\($0.offset)", oldPath: nil, kind: $0.element,
                                                            status: "M", additions: 1, deletions: 0) }
            return GitOperationAvailability(detail: RepositoryDetail(revision: "r", branch: "main", upstream: upstream,
                ahead: ahead, behind: behind, files: files, commits: [], branches: [], remotes: remotes,
                branchOperations: true)).nextAction
        }
        XCTAssertEqual(next(["staged", "conflict"]), .resolveConflicts)
        XCTAssertEqual(next(["staged", "staged", "unstaged"], ahead: 3), .commit(2))
        XCTAssertEqual(next(["untracked"]), .organize)
        XCTAssertEqual(next([], upstream: nil), .publish)
        XCTAssertNil(next([], upstream: nil, remotes: []))
        XCTAssertEqual(next([], ahead: 1, behind: 2), .pull(2))
        XCTAssertEqual(next([], ahead: 4), .push(4))
        XCTAssertNil(next([]))
    }
}
