import CryptoKit
import Network
import SwiftUI
import UIKit

/// Finds BranchPocket Macs on the Wi‑Fi (the Mac app advertises `_branchpocket._tcp`, TXT carries host / port).
@MainActor @Observable
final class MacDiscovery {
    struct Mac: Identifiable, Hashable {
        let name: String
        let host: String
        let port: Int
        var id: String { "\(host):\(port)" }
    }

    private(set) var macs: [Mac] = []
    private var browser: NWBrowser?

    func start() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_branchpocket._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let found: [Mac] = results.compactMap { result in
                guard case let .service(name, _, _, _) = result.endpoint,
                      case let .bonjour(txt) = result.metadata,
                      let host = txt["host"], let port = txt["port"].flatMap(Int.init) else { return nil }
                return Mac(name: name, host: host, port: port)
            }
            // One Mac shows up once per network interface.
            Task { @MainActor in self?.macs = Set(found).sorted { $0.name < $1.name } }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }
}

/// Trades the 6-digit code shown on the Mac for this phone's own token, and remembers the
/// certificate it saw so every later request trusts exactly that Mac (no CA to install).
enum Pairing {
    private struct Reply: Decodable { let token: String; let name: String }
    private struct Failure: Decodable { let error: String }

    static func pair(address: String, code: String) async throws -> (token: String, name: String, pin: String) {
        guard let url = URL(string: address)?.appending(path: "v1/pair"),
              url.scheme == "https", url.host != nil, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil, url.path == "/v1/pair" else { throw APIError.message("地址无效") }
        let trust = CaptureTrust()
        let session = URLSession(configuration: .ephemeral, delegate: trust, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["code": code, "name": "iOS"])
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw APIError.message(error.code == .timedOut || error.code == .cannotConnectToHost
                ? "连不上这台 Mac，请确认手机和 Mac 在同一 Wi‑Fi，且 Mac 上的 BranchPocket 正在运行"
                : "连接失败：\(error.localizedDescription)")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let reply = try? JSONDecoder().decode(Reply.self, from: data),
              let pin = trust.fingerprint else {
            let failure = try? JSONDecoder().decode(Failure.self, from: data)
            throw APIError.message(failure?.error ?? (status == 404 ? "Mac 上的 BranchPocket 版本过旧，请更新" : "配对失败（\(status)）"))
        }
        return (reply.token, reply.name, pin)
    }
}

/// Accepts the Mac's self-signed certificate for the pairing request only and records its SHA-256.
// Trust on first use. Someone actively intercepting the Wi‑Fi during the 5-minute window
// could pose as the Mac; a PAKE (e.g. SPAKE2 over the code) closes that if BranchPocket leaves the home network.
private final class CaptureTrust: NoRedirects, @unchecked Sendable {
    private(set) var fingerprint: String?

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge)
        async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else {
            return (.cancelAuthenticationChallenge, nil)
        }
        fingerprint = SHA256.hash(data: SecCertificateCopyData(leaf) as Data).map { String(format: "%02x", $0) }.joined()
        return (.useCredential, URLCredential(trust: trust))
    }
}

struct PairingView: View {
    let connection: Connection
    @Environment(\.dismiss) private var dismiss
    @State private var discovery = MacDiscovery()
    @State private var selected: MacDiscovery.Mac?
    @State private var manualHost = ""

    var body: some View {
        Group {
            if let selected {
                CodeEntry(mac: selected, connection: connection) { dismiss() }
            } else {
                chooser
            }
        }
        .navigationTitle(selected == nil ? "连接 Mac" : "输入配对码")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if selected != nil {
                ToolbarItem(placement: .cancellationAction) { Button("返回") { selected = nil } }
            }
        }
        .onAppear { discovery.start() }
        .onDisappear { discovery.stop() }
    }

    private var chooser: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    ConnectIllustration()
                    Text("在 Mac 上打开 BranchPocket").font(.title3.weight(.bold)).fontDesign(.rounded)
                    Text("手机和 Mac 连同一个 Wi‑Fi，下面就会出现你的 Mac。选中后输入 Mac 菜单栏显示的配对码。")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .listRowBackground(Color.clear)
            }
            Section {
                ForEach(discovery.macs) { mac in
                    Button { selected = mac } label: {
                        HStack {
                            Image(systemName: "desktopcomputer").foregroundStyle(Brand.indigo)
                            VStack(alignment: .leading) {
                                Text(mac.name).foregroundStyle(.primary)
                                Text(mac.host).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if connection.address == "https://\(mac.host):\(mac.port)", !connection.token.isEmpty {
                                Text("已配对").font(.caption).foregroundStyle(.green)
                            }
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                    .accessibilityIdentifier("discovered-mac")
                }
                if discovery.macs.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在查找附近的 Mac…").foregroundStyle(.secondary)
                    }
                }
            } header: { Text("附近的 Mac") } footer: {
                Text("找不到？确认 Mac 菜单栏有 BranchPocket 图标，并在“设置 → 隐私与安全性 → 本地网络”中允许 BranchPocket。")
            }
            Section("手动输入") {
                HStack {
                    TextField("Mac 名称，例如 my-mac.local", text: $manualHost)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    Button("下一步") {
                        let parts = manualHost.trimmingCharacters(in: .whitespaces).split(separator: ":")
                        guard let host = parts.first else { return }
                        let port = parts.count > 1 ? Int(parts[1]) ?? 8876 : 8876
                        selected = .init(name: String(host), host: String(host), port: port)
                    }
                    .disabled(manualHost.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

private struct CodeEntry: View {
    let mac: MacDiscovery.Mac
    let connection: Connection
    let done: () -> Void
    @State private var code = ""
    @State private var failure: String?
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 6) {
                Image(systemName: "desktopcomputer").font(.largeTitle).foregroundStyle(Brand.indigo)
                Text(mac.name).font(.title3.weight(.semibold))
                Text("在 Mac 菜单栏点 BranchPocket 图标 › 配对新设备").font(.subheadline).foregroundStyle(.secondary)
            }
            ZStack {
                // The real input; the boxes only draw it.
                TextField("", text: $code)
                    .keyboardType(.numberPad).textContentType(.oneTimeCode)
                    .focused($focused).opacity(0.02)
                    .accessibilityIdentifier("pairing-code")
                    .onChange(of: code) { _, value in
                        let digits = String(value.filter(\.isNumber).prefix(6))
                        if digits != value { code = digits }
                        if digits.count == 6 { submit(digits) }
                    }
                HStack(spacing: 8) {
                    ForEach(0..<6, id: \.self) { index in
                        let digit = index < code.count ? String(Array(code)[index]) : ""
                        Text(digit)
                            .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                            .frame(width: 44, height: 56)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10)
                                .stroke(index == code.count && focused ? Brand.indigo : .clear, lineWidth: 2))
                    }
                }
                .allowsHitTesting(false)
            }
            .onTapGesture { focused = true }
            if busy {
                ProgressView("正在配对…")
            } else if let failure {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
            } else {
                Text("配对码 5 分钟内有效，只能使用一次").font(.footnote).foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(Color(.systemGroupedBackground))
        .disabled(busy)
        .onAppear { focused = true }
    }

    private func submit(_ digits: String) {
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                let address = "https://\(mac.host):\(mac.port)"
                let result = try await Pairing.pair(address: address, code: digits)
                try connection.save(address: address, token: result.token, pin: result.pin, name: result.name)
                done()
            } catch {
                failure = error.localizedDescription
                code = ""
                focused = true
            }
        }
    }
}
