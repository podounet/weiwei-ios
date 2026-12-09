import Foundation

enum ApiError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

/// REST 客户端（URLSession + JSONSerialization，无第三方网络库）
final class Api {
    private let urlSession = URLSession(configuration: .default)

    func request(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> [String: Any] {
        guard let url = URL(string: path, relativeTo: AppConfig.baseURL) else {
            throw ApiError.message("请求地址错误")
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = Session.shared.token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body = body {
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await urlSession.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if code < 200 || code >= 300 {
            let message = (obj["error"] as? String) ?? "请求失败(\(code))"
            throw ApiError.message(message)
        }
        return obj
    }

    // MARK: - 账号

    func login(phone: String, password: String) async throws -> [String: Any] {
        try await request("POST", "/api/auth/login", body: ["phone": phone, "password": password])
    }

    func logout() async {
        _ = try? await request("POST", "/api/auth/logout")
    }

    // MARK: - 会话与消息

    func convs() async throws -> [[String: Any]] {
        let r = try await request("GET", "/api/convs")
        return r["convs"] as? [[String: Any]] ?? []
    }

    func messages(convId: Int64, limit: Int = 50) async throws -> [[String: Any]] {
        let r = try await request("GET", "/api/convs/\(convId)/messages?limit=\(limit)")
        return r["messages"] as? [[String: Any]] ?? []
    }

    func sendText(convId: Int64, body: String) async throws -> [String: Any] {
        let r = try await request("POST", "/api/convs/\(convId)/messages", body: ["type": "text", "body": body])
        return r["msg"] as? [String: Any] ?? [:]
    }

    func directConv(userId: Int64) async throws -> [String: Any] {
        let r = try await request("POST", "/api/convs/direct", body: ["userId": userId])
        return r["conv"] as? [String: Any] ?? [:]
    }

    func contacts() async throws -> [[String: Any]] {
        let r = try await request("GET", "/api/contacts")
        return r["contacts"] as? [[String: Any]] ?? []
    }

    // MARK: - 通话

    func iceServers() async throws -> [[String: Any]] {
        do {
            let r = try await request("GET", "/api/rtc/ice")
            return r["iceServers"] as? [[String: Any]] ?? []
        } catch {
            return []
        }
    }

    func createCall(toId: Int64, kind: String, convId: Int64) async throws -> Int64 {
        let r = try await request("POST", "/api/calls", body: [
            "toId": toId, "kind": kind, "convId": convId, "mode": "1v1"
        ])
        let call = r["call"] as? [String: Any]
        return (call?["id"] as? NSNumber)?.int64Value ?? 0
    }

    func endCall(callId: Int64, status: String, durationSec: Int) {
        guard callId > 0 else { return }
        Task {
            _ = try? await request("POST", "/api/calls/\(callId)/end", body: [
                "status": status, "durationSec": durationSec
            ])
        }
    }
}
