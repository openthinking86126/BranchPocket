import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@main
struct BranchPocketMacApp: App {
    @State private var service = Service.shared

    var body: some Scene {
        MenuBarExtra {
            MenuView().environment(service)
        } label: {
            Image(systemName: "point.3.connected.trianglepath.dotted")
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuView: View {
    @Environment(Service.self) private var service
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 14) {
            header
            PairingCard()
            Divider()
            section("已配对的设备") {
                if !service.devices.isEmpty {
                    Text("新设备默认只读。开启写入也允许提交和推送。").font(.caption).foregroundStyle(.secondary)
                }
                if service.devices.isEmpty {
                    Text("还没有设备。点上方“配对新设备”，在手机 BranchPocket 里输入配对码。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(service.devices) { device in
                    row(device.name, systemImage: "iphone",
                        detail: Self.date(device.pairedAt).map { $0 + (device.push == true ? " · 已开通知" : "") }) {
                        service.remove(device)
                    }
                    Toggle("允许写入仓库和分组", isOn: Binding(
                        get: { device.writable },
                        set: { service.setWritable($0, for: device) }
                    ))
                    .font(.caption)
                    .accessibilityLabel("允许 " + device.name + " 写入")
                    .disabled({ if case .running = service.state { return false }; return true }())
                }
            }
            section("共享的代码文件夹") {
                if service.roots.isEmpty {
                    Text("添加一个放代码的文件夹，手机才能看到其中的 Git 仓库。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(service.roots, id: \.self) { root in
                    row((root as NSString).abbreviatingWithTildeInPath, systemImage: "folder", detail: nil) {
                        service.setRoots(service.roots.filter { $0 != root })
                    }
                }
                Button("添加文件夹…", systemImage: "plus") { addFolder() }
                    .buttonStyle(.borderless)
            }
            section("AI 助手（DeepSeek）") { AIKeyRow() }
            section("推送通知") { PushKeyRow() }
            Divider()
            Toggle("登录时自动启动", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, enabled in
                    do {
                        if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    } catch {
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                }
            Text("版本 \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Text("仅在可信局域网开启共享").font(.caption2).foregroundStyle(.tertiary)
                Spacer()
                Button("退出") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }
        .padding(16)
        .frame(width: 360)
        }
        .frame(width: 360, height: 560)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.title2).foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(LinearGradient(colors: [Color(red: 0.38, green: 0.36, blue: 0.93),
                                                    Color(red: 0.60, green: 0.40, blue: 0.96)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text("BranchPocket").font(.headline)
                switch service.state {
                case .idle:
                    Label("请选择共享文件夹", systemImage: "folder.badge.plus").font(.caption)
                case .starting:
                    Label("正在启动…", systemImage: "circle.dotted").font(.caption).foregroundStyle(.secondary)
                case .running:
                    Label("运行中 · \(Service.computerName)", systemImage: "circle.fill")
                        .font(.caption).foregroundStyle(.green)
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    private func row(_ title: String, systemImage: String, detail: String?, remove: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: systemImage).foregroundStyle(.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1).truncationMode(.middle)
                if let detail { Text(detail).font(.caption2).foregroundStyle(.tertiary) }
            }
            Spacer()
            Button(action: remove) { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless).help("移除")
        }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "共享"
        panel.message = "仅选择可信目录。确认后将通过本机网络接口共享其中的仓库，供所有已配对设备访问。"
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        let added = panel.urls.map(\.path).filter { !service.roots.contains($0) }
        if !added.isEmpty { service.setRoots(service.roots + added) }
    }

    private static func date(_ iso: String) -> String? {
        guard let date = ISO8601DateFormatter().date(from: iso) else { return nil }
        return "配对于 " + date.formatted(date: .abbreviated, time: .shortened)
    }
}

struct PairingCard: View {
    @Environment(Service.self) private var service

    var body: some View {
        Group {
            if let code = service.code {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = Int(code.expires.timeIntervalSince(context.date))
                    VStack(spacing: 8) {
                        Text("在手机 BranchPocket 里输入").font(.caption).foregroundStyle(.secondary)
                        Text(code.value.prefix(3) + " " + code.value.suffix(3))
                            .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                            .textSelection(.enabled)
                            .opacity(left > 0 ? 1 : 0.3)
                        HStack {
                            Text(left > 0 ? "\(left / 60):\(String(format: "%02d", left % 60)) 后失效" : "配对码已过期")
                                .font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            if left > 0 {
                                Button("取消") { service.cancelCode() }.buttonStyle(.borderless)
                            } else {
                                Button("重新生成") { service.newCode() }.buttonStyle(.borderless)
                            }
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if let name = service.lastPaired {
                        Label("“\(name)”已配对", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                    Button {
                        service.newCode()
                    } label: {
                        Label("配对新设备", systemImage: "iphone.badge.plus").frame(maxWidth: .infinity)
                    }
                    .controlSize(.large).buttonStyle(.borderedProminent)
                    .disabled({ if case .running = service.state { return false }; return true }())
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct AIKeyRow: View {
    @Environment(Service.self) private var service
    @State private var key = ""
    @State private var editing = false

    var body: some View {
        if service.aiKeySet && !editing {
            HStack {
                Label("已设置 API Key，手机上可使用 AI", systemImage: "checkmark.seal.fill")
                    .font(.caption).foregroundStyle(.green)
                Spacer()
                Button("更换") { editing = true }.buttonStyle(.borderless)
                Button("清除") { service.setAIKey("") }.buttonStyle(.borderless)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    SecureField("DeepSeek API Key", text: $key).textFieldStyle(.roundedBorder)
                    Button("保存") {
                        service.setAIKey(key)
                        key = ""
                        editing = false
                    }
                    .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                    if editing { Button("取消") { key = ""; editing = false }.buttonStyle(.borderless) }
                }
                Text("密钥保存在钥匙串。每次向 DeepSeek 发送数据前，需在这台 Mac 上确认。")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }
}

/// The APNs key that lets this Mac notify paired phones when a repository has new changes.
struct PushKeyRow: View {
    @Environment(Service.self) private var service
    @State private var pem: String?
    @State private var keyID = ""
    @State private var teamID = APNsKey.teamID
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if service.pushKeySet {
                HStack {
                    Label("已设置 APNs 密钥（\(APNsKey.keyID)）", systemImage: "bell.badge.fill")
                        .font(.caption).foregroundStyle(.green)
                    Spacer()
                    Button("测试") { service.testPush() }.buttonStyle(.borderless)
                        .disabled(!service.devices.contains { $0.push == true })
                        .help("手机在 BranchPocket「连接设置」里打开通知后可测试")
                    Button("清除") { service.clearAPNsKey() }.buttonStyle(.borderless)
                }
                if let status = service.pushStatus {
                    Text(status).font(.caption2).foregroundStyle(.secondary)
                }
            } else if pem != nil {
                HStack {
                    TextField("Key ID", text: $keyID).textFieldStyle(.roundedBorder)
                    TextField("Team ID", text: $teamID).textFieldStyle(.roundedBorder)
                }
                HStack {
                    Button("保存") { save() }
                    Button("取消") { pem = nil; error = nil }.buttonStyle(.borderless)
                }
            } else {
                Button("导入 APNs 密钥（.p8）…", systemImage: "key") { choose() }.buttonStyle(.borderless)
                Text("在 developer.apple.com → Keys 新建一个勾选 Apple Push Notifications service 的密钥并下载。仓库有新改动并停下 1 分钟后，这台 Mac 会通知已开通知的手机。密钥保存在本机钥匙串。")
                    .font(.caption2).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
            }
            if let error {
                Text(error).font(.caption2).foregroundStyle(.orange)
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "p8") ?? .data]
        panel.message = "选择从 Apple Developer 下载的 AuthKey_XXXXXXXXXX.p8"
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        pem = text
        // Apple names the file AuthKey_<Key ID>.p8.
        let name = url.deletingPathExtension().lastPathComponent
        keyID = name.hasPrefix("AuthKey_") ? String(name.dropFirst(8)) : ""
        error = nil
    }

    private func save() {
        guard let pem else { return }
        do {
            try service.setAPNsKey(pem: pem, keyID: keyID.trimmingCharacters(in: .whitespaces),
                                   teamID: teamID.trimmingCharacters(in: .whitespaces))
            self.pem = nil
            error = nil
        } catch let failure as ServiceError {
            error = failure.errorDescription
        } catch {
            self.error = "不是有效的 APNs 密钥文件"
        }
    }
}
