import SwiftUI
import UserNotifications

/// Notifications come from the paired Mac: its service notices changes that settled and sends them
/// through APNs. The phone only hands its APNs token to the Mac and opens what was tapped.
@MainActor @Observable
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// A tapped notification's branchpocket:// link, waiting for the scene to open it.
    var openURL: URL?
    /// Shown under the switch in settings: the Mac's answer or what went wrong.
    var status: String?

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "notificationsEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "notificationsEnabled") }
    }

    /// Development-signed builds (Xcode) get sandbox tokens; App Store builds carry no profile.
    static let environment: String = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let profile = try? String(contentsOf: url, encoding: .isoLatin1),
              let key = profile.range(of: "<key>aps-environment</key>") else { return "production" }
        return profile[key.upperBound...].prefix(80).contains("production") ? "production" : "sandbox"
    }()

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        if Self.enabled { application.registerForRemoteNotifications() }  // tokens can change; re-send each launch
        return true
    }

    func setEnabled(_ on: Bool) async {
        if on {
            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else {
                status = "请在系统「设置 → 通知 → BranchPocket」里允许通知"
                return
            }
            Self.enabled = true
            status = "正在向 Mac 登记…"
            UIApplication.shared.registerForRemoteNotifications()
        } else if Self.enabled {
            Self.enabled = false
            status = nil
            await upload("")
        }
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        Task { await upload(token) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        status = "无法注册推送：\(error.localizedDescription)"
    }

    /// Token "" tells the Mac to stop notifying this phone.
    private func upload(_ token: String) async {
        struct Reply: Decodable { let configured: Bool }
        do {
            let reply: Reply = try await Connection().client().post("v1/push", ["token": token, "environment": Self.environment])
            guard Self.enabled else { return }
            status = reply.configured ? "已开启：仓库有新改动时 Mac 会通知你"
                : "已登记。Mac 还没导入 APNs 密钥，请在 Mac 菜单栏的 BranchPocket 里设置"
        } catch {
            guard Self.enabled else { return }
            status = error.localizedDescription == "Not found" ? "Mac 上的 BranchPocket 需要更新后才能发通知" : error.localizedDescription
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let link = response.notification.request.content.userInfo["url"] as? String,
              let url = URL(string: link), url.scheme == "branchpocket" else { return }
        await MainActor.run { openURL = url }
    }
}

struct NotificationSection: View {
    @Environment(AppDelegate.self) private var push
    @State private var enabled = AppDelegate.enabled

    var body: some View {
        Section {
            Toggle("仓库有新改动时通知我", isOn: $enabled)
                .onChange(of: enabled) { _, on in
                    Task {
                        await push.setEnabled(on)
                        enabled = AppDelegate.enabled  // stays off if permission was denied
                    }
                }
        } header: { Text("通知") } footer: {
            Text(push.status ?? "AI 或你在 Mac 上改完代码、停下约 1 分钟后，Mac 会通知这台手机，出门在外也能收到。需要先在 Mac 菜单栏的 BranchPocket 里导入 APNs 密钥。")
        }
    }
}
