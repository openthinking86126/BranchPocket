import Foundation
import Observation
import Security
import CryptoKit

enum Keychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "dev.branchpocket.connection",
        kSecAttrAccount as String: "access-key"
    ]

    static func read(account: String = "access-key") -> String {
        var request = query
        request[kSecAttrAccount as String] = account
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func save(_ token: String, account: String = "access-key") throws {
        var query = Self.query
        query[kSecAttrAccount as String] = account
        let attributes: [String: Any] = [
            kSecValueData as String: Data(token.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw APIError.message("无法保存访问密钥（\(status)）") }
    }
}

enum APIError: LocalizedError {
    case message(String)
    case conflict
    case badRequest
    case unpaired
    var errorDescription: String? {
        switch self {
        case .unpaired: return "这台 Mac 已解除与本机的配对，请重新配对"
        case .message(let message): return message
        case .conflict: return "分组已在另一台设备上修改"
        case .badRequest: return "请求参数错误"
        }
    }
}

/// The Mac this phone paired with: its address, this phone's own token, and the Mac's certificate pin.
@MainActor @Observable
final class Connection {
    var address = UserDefaults.standard.string(forKey: "serverAddress") ?? ""
    var token = Keychain.read()
    /// SHA-256 of the paired Mac's self-signed certificate, learned while pairing.
    var pin = UserDefaults.standard.string(forKey: "serverPin") ?? ""
    var localName = UserDefaults.standard.string(forKey: "serverName")
    /// Set when the Mac removed this phone; Home explains it and offers to pair again.
    var unpaired = false
    var revision = UUID()

    var isConfigured: Bool { !token.isEmpty && !pin.isEmpty }
    var deviceName: String { isConfigured ? localName ?? "Mac" : "BranchPocket" }

    func save(address: String, token: String, pin: String, name: String) throws {
        _ = try APIClient(address: address, token: token, pin: pin)
        try Keychain.save(token)
        self.address = address
        self.token = token
        self.pin = pin
        localName = name
        unpaired = false
        UserDefaults.standard.set(address, forKey: "serverAddress")
        UserDefaults.standard.set(pin, forKey: "serverPin")
        UserDefaults.standard.set(name, forKey: "serverName")
        revision = UUID()
    }

    /// The Mac rejected this phone's token (removed in its menu, or reinstalled): forget it.
    func forgetPairing(notice: Bool) {
        try? Keychain.save("")
        token = ""
        unpaired = notice
        revision = UUID()
    }

    func client() throws -> APIClient {
        guard isConfigured else { throw APIError.message("请先连接 Mac") }
        return try APIClient(address: address, token: token, pin: pin)
    }
}

struct APIClient {
    let baseURL: URL
    let token: String
    let pin: String   // SHA-256 of the Mac's self-signed certificate

    init(address: String, token: String, pin: String) throws {
        guard let url = URL(string: address), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/" else {
            throw APIError.message("Mac 地址无效，请重新配对")
        }
        guard !token.isEmpty else { throw APIError.message("请先连接 Mac") }
        baseURL = url
        self.token = token
        self.pin = pin
    }

    func get<T: Decodable>(_ path: String, query: [String: String] = [:], timeout: TimeInterval = 90) async throws -> T {
        #if DEBUG
        if baseURL.host == "fixture.invalid", pin == "fixture" {
            return try DemoRepository.response(path: path, query: query)
        }
        #endif
        var url = baseURL.appending(path: path)
        if !query.isEmpty {
            url.append(queryItems: query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) })
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        return try await send(request)
    }

    func put<T: Decodable>(_ path: String, _ body: some Encodable) async throws -> T {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = "PUT"
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try await send(request)
    }

    func post<T: Decodable>(_ path: String, _ body: some Encodable, timeout: TimeInterval = 60) async throws -> T {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try await send(request)
    }

    func operate(_ id: String, action: String, revision: String, path: String? = nil,
                 message: String? = nil) async throws -> OperationResult {
        try await post("v1/repositories/\(id)/operations", [
            "action": action, "revision": revision, "path": path, "message": message
        ].compactMapValues { $0 })
    }

    func branchOperation(_ id: String, request body: BranchOperationRequest) async throws -> OperationResult {
        try await post("v1/repositories/\(id)/operations", body)
    }

    private func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        var request = request
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let started = Date()
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.pinned(pin).data(for: request)
        } catch let error as URLError where error.code == .timedOut && request.url?.path.contains("/ai/") == true {
            throw APIError.message("AI 响应超时。若是执行操作，可能已部分完成，请刷新后检查")
        } catch let error as URLError where [.cannotFindHost, .cannotConnectToHost, .timedOut,
                                              .networkConnectionLost, .notConnectedToInternet].contains(error.code) {
            throw APIError.message("连不上 Mac。请确认手机和 Mac 在同一 Wi‑Fi，且 Mac 菜单栏的 BranchPocket 正在运行")
        }
        Perf.mark(String(format: "  http %.2fs", Date().timeIntervalSince(started)), once: false)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 { throw APIError.unpaired }
            if code == 400, request.httpMethod == "GET" { throw APIError.badRequest }
            if code == 403 || request.httpMethod == "POST" {
                let failure = try? JSONDecoder().decode(ServerFailure.self, from: data)
                throw APIError.message(failure?.error ?? "操作结果未知，请刷新后检查，勿重复提交")
            }
            switch code {
            case 409: throw APIError.conflict
            case 404: throw APIError.message("找不到该仓库或提交，可能已被移动，请下拉刷新")
            case 504: throw APIError.message("Git 操作超时，仓库可能过大")
            default: throw APIError.message("请求失败（\(code)），请检查 Mac 上的 BranchPocket")
            }
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(T.self, from: data)
    }
}

extension URLSession {
    private static let pinnedLock = NSLock()
    nonisolated(unsafe) private static var pinnedSessions: [String: URLSession] = [:]

    /// Session that trusts exactly one self-signed certificate, identified by its SHA-256.
    static func pinned(_ fingerprint: String) -> URLSession {
        pinnedLock.lock()
        defer { pinnedLock.unlock() }
        if let session = pinnedSessions[fingerprint] { return session }
        let session = URLSession(configuration: .ephemeral, delegate: PinnedTrust(fingerprint: fingerprint), delegateQueue: nil)
        pinnedSessions[fingerprint] = session
        return session
    }
}

final class PinnedTrust: NoRedirects, @unchecked Sendable {
    let fingerprint: String
    init(fingerprint: String) { self.fingerprint = fingerprint }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge)
        async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else {
            return (.cancelAuthenticationChallenge, nil)
        }
        let digest = SHA256.hash(data: SecCertificateCopyData(leaf) as Data).map { String(format: "%02x", $0) }.joined()
        return digest == fingerprint ? (.useCredential, URLCredential(trust: trust)) : (.cancelAuthenticationChallenge, nil)
    }
}

class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct Health: Decodable {
    let status: String
    let version: Int
}

struct Repository: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let path: String
    let location: String
    let root: String        // configured root folder on the Mac, e.g. "/Users/me/Projects"
    let available: Bool
    let branch: String?
    let upstream: String?
    let ahead: Int?
    let behind: Int?
    let changes: Int?
    let lastCommitDate: Date?
    let lastCommitSubject: String?
    let source: String?     // "github.com/example"; nil when there is no usable remote
    let parentId: String?   // enclosing repository for submodules and vendored repos
    var summaryState: String? = nil // nil = complete response from an older server

    var hasSummary: Bool { summaryState != "pending" }
    var summaryIsFresh: Bool { summaryState == nil || summaryState == "ready" }

    func carryingSummary(from previous: Repository) -> Repository {
        Repository(id: id, name: name, path: path, location: location, root: root,
                   available: previous.available, branch: previous.branch, upstream: previous.upstream,
                   ahead: previous.ahead, behind: previous.behind, changes: previous.changes,
                   lastCommitDate: previous.lastCommitDate, lastCommitSubject: previous.lastCommitSubject,
                   source: previous.source, parentId: parentId, summaryState: "cached")
    }

    /// "Projects/iOS" for "Projects/iOS/BranchPocket": the name is already shown on its own line.
    var parentLocation: String { (location as NSString).deletingLastPathComponent }
    var isDirty: Bool { (changes ?? 0) > 0 }
    /// Work waiting for the user right now: uncommitted changes or commits not yet pushed.
    var hasPendingWork: Bool { hasSummary && available && (isDirty || (ahead ?? 0) > 0) }
    var needsAttention: Bool { hasSummary && (!available || isDirty || (ahead ?? 0) > 0 || source == nil) }
}

struct OperationResult: Decodable { let message: String }
private struct ServerFailure: Decodable { let error: String }

struct RepositoryDetail: Decodable {
    let revision: String?
    let branch: String?
    let upstream: String?
    let ahead: Int
    let behind: Int
    let files: [FileChange]
    let commits: [Commit]
    let branches: [Branch]
    var remotes: [String]? = nil
    var branchOperations: Bool? = nil
    var writable: Bool? = nil
    var ai: Bool? = nil
}

struct FileChange: Decodable, Identifiable, Hashable {
    let path: String
    let oldPath: String?
    let kind: String      // staged, unstaged, untracked, conflict, commit
    let status: String    // Git status letter: M A D R C T U ?
    let additions: Int?
    let deletions: Int?

    var id: String { kind + "\u{0}" + path }
    var fileName: String { (path as NSString).lastPathComponent }
    var directory: String { (path as NSString).deletingLastPathComponent }
}

struct Commit: Decodable, Identifiable, Hashable {
    let hash: String
    let shortHash: String
    let author: String
    let date: Date?
    let subject: String
    var id: String { hash }
}

struct CommitDetail: Decodable {
    let hash: String
    let author: String
    let date: Date?
    let message: String
    let files: [FileChange]
}

struct Branch: Decodable, Identifiable {
    let name: String
    let current: Bool
    let remote: Bool
    let upstream: String?
    let track: String?    // e.g. "ahead 1, behind 2" or "gone"
    let date: Date?
    var id: String { (remote ? "remote/" : "local/") + name }
}

struct DiffResponse: Decodable {
    let diff: String
}

/// Stored on the Mac so every phone sees the same groups; `revision` guards concurrent edits.
struct GroupsDocument: Codable, Equatable {
    var revision: Int
    var favorites: [String]
    var groups: [CustomGroup]
    var sourceNames: [String: String]

    static let empty = GroupsDocument(revision: 0, favorites: [], groups: [], sourceNames: [:])
}

struct CustomGroup: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var repositories: [String]
}
