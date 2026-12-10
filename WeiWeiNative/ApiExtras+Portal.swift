import Foundation

// MARK: - Portal / 全局搜索 / 扫码加群

extension Api {
    /// 游戏、在线视频等 H5 Portal 内容
    func portal(type: String) async throws -> [[String: Any]] {
        let r = try await request("GET", "/api/portal?type=\(type.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? type)")
        return r["items"] as? [[String: Any]] ?? []
    }

    /// 全局搜索：contacts / groups / messages
    func globalSearch(_ q: String) async throws -> [String: Any] {
        try await request("GET", "/api/search?q=\(q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q)")
    }

    /// 扫码加入群聊
    func joinGroup(cid: Int64, token: String) async throws -> [String: Any] {
        try await request("POST", "/api/join/group", body: ["cid": cid, "t": token])
    }

    /// 观看进度（换机保留）
    func mediaProgress() async throws -> [String: Double] {
        let r = try await request("GET", "/api/media/progress")
        guard let items = r["items"] as? [String: Any] else { return [:] }
        var out: [String: Double] = [:]
        for (k, v) in items {
            if let n = v as? NSNumber { out[k] = n.doubleValue }
        }
        return out
    }

    func setMediaProgress(key: String, seconds: Double) async throws {
        _ = try await request("PUT", "/api/media/progress", body: ["items": [key: seconds]])
    }

    /// 群二维码（返回 url / token 等）
    func groupQr(convId: Int64) async throws -> [String: Any] {
        try await request("GET", "/api/qr/group/\(convId)")
    }
}
