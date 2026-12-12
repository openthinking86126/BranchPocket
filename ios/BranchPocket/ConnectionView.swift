import SwiftUI

/// Settings: the paired Mac, pairing another one, and privacy.
struct ConnectionView: View {
    let connection: Connection
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                if connection.isConfigured {
                    LabeledContent {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    } label: {
                        Label {
                            VStack(alignment: .leading) {
                                Text(connection.localName ?? "Mac")
                                Text(URL(string: connection.address)?.host() ?? "").font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: "desktopcomputer") }
                    }
                }
                NavigationLink(connection.isConfigured ? "配对其他 Mac" : "连接 Mac") {
                    PairingView(connection: connection)
                }
                if connection.isConfigured {
                    Button("在本机忘记这台 Mac", role: .destructive) { connection.forgetPairing(notice: false) }
                }
            } header: { Text("Mac") } footer: {
                Text("在 Mac 上安装并打开 BranchPocket，输入菜单栏里的 6 位配对码。手机和 Mac 需要连同一个 Wi‑Fi。")
            }
            if connection.isConfigured { NotificationSection() }
            Section("关于") {
                LabeledContent("版本", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                Text("新设备默认只读。在 Mac 上开启写入后刷新仓库。远程 Git 操作会连接配置的远端，使用 AI 需在 Mac 上确认发给 DeepSeek 的内容。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("连接设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
    }
}
