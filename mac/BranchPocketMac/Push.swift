import CryptoKit
import Foundation

/// The APNs auth key (.p8) from developer.apple.com → Keys. The key itself sits in the Keychain;
/// Key ID and Team ID are not secret.
enum APNsKey {
    static let secret = KeychainSecret(service: "dev.branchpocket.mac.apns", account: "auth-key-p8")
    static var keyID: String { UserDefaults.standard.string(forKey: "apnsKeyID") ?? "" }
    static var teamID: String { UserDefaults.standard.string(forKey: "apnsTeamID") ?? "" }
    static var isSet: Bool { !keyID.isEmpty && !teamID.isEmpty && !secret.read().isEmpty }

    static func save(pem: String, keyID: String, teamID: String) throws {
        _ = try P256.Signing.PrivateKey(pemRepresentation: pem)  // reject anything that is not an APNs key
        guard keyID.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil,
              teamID.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil else {
            throw ServiceError("Key ID 和 Team ID 都是 10 位大写字母或数字")
        }
        secret.save(pem)
        UserDefaults.standard.set(keyID, forKey: "apnsKeyID")
        UserDefaults.standard.set(teamID, forKey: "apnsTeamID")
    }

    static func clear() {
        secret.save("")
        UserDefaults.standard.removeObject(forKey: "apnsKeyID")
        UserDefaults.standard.removeObject(forKey: "apnsTeamID")
    }
}

struct PushTarget: Decodable, Equatable {
    let token: String
    let environment: String  // sandbox (development-signed builds) or production
}

/// Sends alert notifications straight to Apple's push service (HTTP/2, token auth).
@MainActor
final class APNs {
    static let topic = Bundle.main.object(forInfoDictionaryKey: "PushTopic") as? String ?? "dev.branchpocket.ios"
    private var jwt: (value: String, made: Date)?

    /// → nil when every phone got it, else a message for the menu. `dead` gets tokens APNs no longer accepts.
    func send(to targets: [PushTarget], title: String, body: String, url: String, thread: String,
              dead: (String) -> Void) async -> String? {
        let payload: [String: Any] = [
            "aps": ["alert": ["title": title, "body": body], "sound": "default", "thread-id": thread],
            "url": url
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return "通知内容无效" }
        var failure: String?
        for target in targets {
            let host = target.environment == "production" ? "api.push.apple.com" : "api.sandbox.push.apple.com"
            guard let endpoint = URL(string: "https://\(host)/3/device/\(target.token)") else { continue }
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.httpBody = data
            request.timeoutInterval = 20
            request.setValue(Self.topic, forHTTPHeaderField: "apns-topic")
            request.setValue("alert", forHTTPHeaderField: "apns-push-type")
            request.setValue("10", forHTTPHeaderField: "apns-priority")
            request.setValue(String(thread.prefix(64)), forHTTPHeaderField: "apns-collapse-id")  // newer replaces older
            do {
                request.setValue("bearer " + (try token()), forHTTPHeaderField: "authorization")
                let (body, response) = try await URLSession.shared.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 200 { continue }
                let reason = (try? JSONDecoder().decode([String: String].self, from: body))?["reason"] ?? "HTTP \(status)"
                if status == 410 || ["BadDeviceToken", "Unregistered", "DeviceTokenNotForTopic"].contains(reason) {
                    dead(target.token)  // app deleted, or a build from another environment
                } else {
                    if reason == "InvalidProviderToken" || reason == "ExpiredProviderToken" { jwt = nil }
                    failure = "APNs 拒绝：\(reason)" + (reason == "InvalidProviderToken" ? "（检查 Key ID / Team ID）" : "")
                }
            } catch {
                failure = "推送发送失败：\(error.localizedDescription)"
            }
        }
        return failure
    }

    /// ES256 provider token; Apple wants it reused for 20–60 minutes, not made per request.
    private func token() throws -> String {
        if let jwt, Date().timeIntervalSince(jwt.made) < 50 * 60 { return jwt.value }
        let key = try P256.Signing.PrivateKey(pemRepresentation: APNsKey.secret.read())
        func base64URL(_ data: Data) -> String {
            data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        }
        let header = try JSONSerialization.data(withJSONObject: ["alg": "ES256", "kid": APNsKey.keyID])
        let claims = try JSONSerialization.data(withJSONObject: ["iss": APNsKey.teamID, "iat": Int(Date().timeIntervalSince1970)])
        let input = base64URL(header) + "." + base64URL(claims)
        let value = input + "." + base64URL(try key.signature(for: Data(input.utf8)).rawRepresentation)
        jwt = (value, Date())
        return value
    }

    func reset() { jwt = nil }
}
