import Foundation
import AppKit
import Observation
import Security
import SystemConfiguration

struct PairedDevice: Decodable, Identifiable, Equatable {
    let id: String
    let name: String
    let pairedAt: String
    let writable: Bool
    var push: Bool?  // the phone turned notifications on
}

/// Runs the bundled Python Git service (server/branchpocket.py --control) and advertises it over Bonjour.
/// The service talks JSON lines: commands on its stdin, events on its stdout. Closing stdin stops it.
@MainActor @Observable
final class Service {
    enum State: Equatable { case idle, starting, running(port: Int), failed(String) }

    /// Started at launch, not when the menu first opens.
    static let shared: Service = { let service = Service(); service.start(); return service }()

    static let port = 8876

    private(set) var state = State.starting
    private(set) var devices: [PairedDevice] = []
    private(set) var code: (value: String, expires: Date)?
    private(set) var lastPaired: String?
    private(set) var roots: [String]
    /// DeepSeek key lives in the Keychain; the service only gets it in memory over stdin.
    private(set) var aiKeySet = !DeepSeekKey.read().isEmpty
    /// APNs key for notifications; the service decides when, this app sends them.
    private(set) var pushKeySet = APNsKey.isSet
    /// Last push result shown in the menu (an error, or that the test went out).
    private(set) var pushStatus: String?

    private let apns = APNs()
    private var process: Process?
    private var input: FileHandle?
    private var generation = 0
    private var buffer = Data()
    private var bonjour: NetService?
    private var advertisedHost = ""
    private var hostTimer: Timer?

    let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("BranchPocket", isDirectory: true)

    init() {
        roots = UserDefaults.standard.stringArray(forKey: "roots") ?? []
    }

    static let computerName = "BranchPocket Mac"
    /// Live Bonjour host name; it can change after wake, so it is re-checked while running.
    static var hostName: String {
        (SCDynamicStoreCopyLocalHostName(nil) as String?).map { $0 + ".local" } ?? ProcessInfo.processInfo.hostName
    }

    // MARK: Commands

    func start() {
        stop()
        if roots.isEmpty { state = .idle; devices = []; lastPaired = nil; return }
        generation += 1
        let run = generation
        state = .starting
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let config: [String: Any] = [
                "host": "0.0.0.0", "port": Self.port, "roots": roots, "max_depth": 6, "name": Self.computerName
            ]
            let configURL = directory.appendingPathComponent("config.json")
            try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys])
                .write(to: configURL, options: .atomic)
            guard let script = Bundle.main.url(forResource: "branchpocket", withExtension: "py") else {
                throw ServiceError("App 内缺少服务脚本，请重新安装 BranchPocket")
            }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            process.arguments = ["-I", script.path, "--config", configURL.path, "--control"]
            var environment = ProcessInfo.processInfo.environment
            // Apps start with a bare PATH; Git credential helpers (gh, git-lfs) usually live in Homebrew.
            environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            process.environment = environment
            let stdin = Pipe(), stdout = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = FileHandle.nullDevice
            stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                if data.isEmpty { handle.readabilityHandler = nil }  // EOF
                Task { @MainActor in self?.receive(data, run: run) }
            }
            process.terminationHandler = { [weak self] finished in
                Task { @MainActor in self?.terminated(finished.terminationStatus, run: run) }
            }
            try process.run()
            self.process = process
            input = stdin.fileHandleForWriting
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func stop() {
        generation += 1
        try? input?.close()  // The service exits on EOF.
        process?.terminate()
        process?.waitUntilExit()  // Free the port before a restart binds it again.
        process = nil
        input = nil
        buffer = Data()
        code = nil
        bonjour?.stop()
        bonjour = nil
        hostTimer?.invalidate()
    }

    func newCode() { lastPaired = nil; send(["cmd": "code"]) }
    func cancelCode() { code = nil; send(["cmd": "cancelCode"]) }
    func setWritable(_ enabled: Bool, for device: PairedDevice) {
        send(["cmd": "permission", "id": device.id, "enabled": enabled])
    }

    func remove(_ device: PairedDevice) { send(["cmd": "remove", "id": device.id]) }

    func setAIKey(_ key: String) {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        DeepSeekKey.save(key)
        aiKeySet = !DeepSeekKey.read().isEmpty  // reflects a failed Keychain write too
        sendAIKey()
    }

    private func sendAIKey() { send(["cmd": "ai", "key": DeepSeekKey.read()]) }

    func setAPNsKey(pem: String, keyID: String, teamID: String) throws {
        try APNsKey.save(pem: pem, keyID: keyID, teamID: teamID)
        apns.reset()
        pushKeySet = APNsKey.isSet
        pushStatus = nil
        send(["cmd": "push", "enabled": pushKeySet])
    }

    func clearAPNsKey() {
        APNsKey.clear()
        apns.reset()
        pushKeySet = false
        pushStatus = nil
        send(["cmd": "push", "enabled": false])
    }

    func testPush() {
        pushStatus = "正在发送测试通知…"
        send(["cmd": "testPush"])
    }

    func setRoots(_ roots: [String]) {
        self.roots = roots
        UserDefaults.standard.set(roots, forKey: "roots")
        start()
    }

    private func send(_ command: [String: Any]) {
        guard let input, let data = try? JSONSerialization.data(withJSONObject: command) else { return }
        try? input.write(contentsOf: data + Data("\n".utf8))
    }

    // MARK: Events

    private struct Event: Decodable {
        let type: String
        var requestID: String?
        var preview: String?
        var port: Int?
        var code: String?
        var expires: Double?
        var devices: [PairedDevice]?
        var name: String?
        var message: String?
        // type "push": what to send and to whom
        var targets: [PushTarget]?
        var title: String?
        var body: String?
        var url: String?
        var thread: String?
    }

    private func receive(_ data: Data, run: Int) {
        guard run == generation else { return }
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 10) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard let event = try? JSONDecoder().decode(Event.self, from: line) else { continue }
            switch event.type {
            case "review":
                if let request = event.requestID, let preview = event.preview {
                    review(request: request, preview: preview)
                }
            case "ready":
                state = .running(port: event.port ?? Self.port)
                advertise(port: event.port ?? Self.port)
                sendAIKey()
                send(["cmd": "push", "enabled": pushKeySet])
            case "devices": devices = event.devices ?? []
            case "push":
                guard pushKeySet, let targets = event.targets else { break }
                let test = event.thread == "test"
                Task {
                    let failure = await apns.send(to: targets, title: event.title ?? "BranchPocket", body: event.body ?? "",
                                                  url: event.url ?? "branchpocket://attention", thread: event.thread ?? "") {
                        [weak self] token in self?.send(["cmd": "dropPush", "token": token])
                    }
                    if failure != nil || test { pushStatus = failure ?? "测试通知已发出" }
                }
            case "code":
                if let value = event.code, let expires = event.expires {
                    code = (value, Date(timeIntervalSince1970: expires))
                }
            case "paired": code = nil; lastPaired = event.name
            case "codeEnded": code = nil
            case "error": state = .failed(Self.explain(event.message ?? "未知错误"))
            default: break
            }
        }
    }

    private func review(request: String, preview: String) {
        let alert = NSAlert()
        alert.messageText = "将以下内容发送给 DeepSeek？"
        alert.informativeText = "请检查对话、代码和提交记录。每次只授权一个请求，60 秒未确认会自动拒绝。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "仅发送本次")
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: 300))
        scroll.hasVerticalScroller = true
        let text = NSTextView(frame: scroll.contentView.bounds)
        text.isEditable = false
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        text.string = preview
        scroll.documentView = text
        alert.accessoryView = scroll
        NSApp.activate()
        let timeout = Timer(timeInterval: 60, repeats: false) { _ in
            Task { @MainActor in
                if NSApp.modalWindow === alert.window { NSApp.abortModal() }
            }
        }
        RunLoop.main.add(timeout, forMode: .common)
        let accepted = alert.runModal() == .alertSecondButtonReturn
        timeout.invalidate()
        send(["cmd": "review", "requestID": request, "approved": accepted])
    }

    private func terminated(_ status: Int32, run: Int) {
        guard run == generation else { return }
        process = nil
        bonjour?.stop()
        bonjour = nil
        if case .failed = state {} else { state = .failed("服务已退出（\(status)），正在重启…") }
        // Retry quietly: a port held by an old process or a missing Command Line Tools install
        // shows the reason in the menu until it is fixed.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, run == self.generation else { return }
            self.start()
        }
    }

    private static func explain(_ message: String) -> String {
        if message.contains("Address already in use") { return "端口 \(port) 被占用，请退出旧的 BranchPocket 服务" }
        if message.contains("openssl") || message.contains("FileNotFoundError") { return "无法创建证书：\(message)" }
        return message
    }

    // MARK: Bonjour

    /// The phone finds this Mac as `_branchpocket._tcp`; TXT carries the host and port to connect to.
    private func advertise(port: Int) {
        bonjour?.stop()
        let service = NetService(domain: "local.", type: "_branchpocket._tcp.", name: Self.computerName, port: Int32(port))
        advertisedHost = Self.hostName
        service.setTXTRecord(NetService.data(fromTXTRecord: ["host": Data(advertisedHost.utf8), "port": Data(String(port).utf8)]))
        service.publish()
        bonjour = service
        hostTimer?.invalidate()
        hostTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.bonjour != nil, Self.hostName != self.advertisedHost else { return }
                self.advertise(port: port)
            }
        }
    }
}

/// One secret string in this Mac's Keychain; saving "" deletes it.
struct KeychainSecret {
    let service: String
    let account: String

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    func read() -> String {
        var result: AnyObject?
        var search = query
        search[kSecReturnData as String] = true
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    func save(_ value: String) {
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty else { return }
        var item = query
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }
}

let DeepSeekKey = KeychainSecret(service: "dev.branchpocket.mac.ai", account: "deepseek-api-key")

struct ServiceError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
