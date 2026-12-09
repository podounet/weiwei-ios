import Foundation

/// 登录态（Keychain 简化版：UserDefaults 存 token + 用户 JSON）
final class Session {
    static let shared = Session()
    private let defaults = UserDefaults.standard

    var token: String? {
        get { defaults.string(forKey: "ww_token") }
        set { defaults.set(newValue, forKey: "ww_token") }
    }

    var user: [String: Any]? {
        get {
            guard let data = defaults.data(forKey: "ww_user"),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            return obj
        }
        set {
            if let value = newValue, let data = try? JSONSerialization.data(withJSONObject: value) {
                defaults.set(data, forKey: "ww_user")
            } else {
                defaults.removeObject(forKey: "ww_user")
            }
        }
    }

    var uid: Int64 { (user?["id"] as? NSNumber)?.int64Value ?? 0 }
    var isLoggedIn: Bool { token != nil && !(token ?? "").isEmpty && uid > 0 }

    func clear() {
        defaults.removeObject(forKey: "ww_token")
        defaults.removeObject(forKey: "ww_user")
    }
}
