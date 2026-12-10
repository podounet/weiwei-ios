import Foundation

struct WatchedProgress {
    let seconds: Double
    let updatedAt: Double
}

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

    /// 观看进度（带时间戳，按时间戳优先合并，换机保留）
    func mediaProgress() async throws -> [String: WatchedProgress] {
        let r = try await request("GET", "/api/media/progress")
        guard let items = r["items"] as? [String: Any] else { return [:] }
        var out: [String: WatchedProgress] = [:]
        for (k, v) in items {
            if let dict = v as? [String: Any], let s = dict["seconds"] as? NSNumber {
                let ts = (dict["updatedAt"] as? NSNumber)?.doubleValue ?? 0
                out[k] = WatchedProgress(seconds: s.doubleValue, updatedAt: ts)
            } else if let n = v as? NSNumber {
                out[k] = WatchedProgress(seconds: n.doubleValue, updatedAt: 0)
            }
        }
        return out
    }

    func setMediaProgress(key: String, seconds: Double, updatedAt: Double = Date().timeIntervalSince1970 * 1000) async throws {
        _ = try await request("PUT", "/api/media/progress",
                              body: ["items": [key: ["seconds": seconds, "updatedAt": updatedAt]]])
    }

    /// 服务端预生成的时间轴 sprite（CDN 缓存）
    func mediaTimeline(url: String, count: Int) async throws -> [String: Any] {
        let encoded = url.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? url
        return try await request("GET", "/api/media/timeline?url=\(encoded)&count=\(count)")
    }

    /// 群二维码（返回 url / token 等）
    func groupQr(convId: Int64) async throws -> [String: Any] {
        try await request("GET", "/api/qr/group/\(convId)")
    }
}
