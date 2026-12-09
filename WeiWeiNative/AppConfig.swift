import Foundation

/// 微维 iOS 原生客户端配置
enum AppConfig {
    static let baseURL = URL(string: "https://im.wivcc.xyz")!
    static let wsURL = URL(string: "wss://im.wivcc.xyz/ws")!
    static let allowedHost = "im.wivcc.xyz"
    static let appName = "微维"
}
