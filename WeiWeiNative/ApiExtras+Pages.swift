import Foundation

// MARK: - 收藏 / 通话记录 / 消息中心 / 公告 / @我的 / 好友 / 群聊 / 已读回执

extension Api {
    // 收藏
    func favorites() async throws -> [[String: Any]] {
        let r = try await request("GET", "/api/favorites")
        return r["favorites"] as? [[String: Any]] ?? []
    }
    func addFavorite(msgId: Int64) async throws {
        _ = try await request("POST", "/api/favorites", body: ["msgId": msgId])
    }
    func deleteFavorite(id: Int64) async throws {
        _ = try await request("DELETE", "/api/favorites/\(id)")
    }

    // 通话记录
    func callRecords() async throws -> [[String: Any]] {
        let r = try await request("GET", "/api/calls")
        return r["calls"] as? [[String: Any]] ?? []
    }

    // 消息中心
    func notifications() async throws -> [[String: Any]] {
        let r = try await request("GET", "/api/notifications")
        return r["notifications"] as? [[String: Any]] ?? []
    }
    func markNotificationsRead(all: Bool, ids: [Int64] = []) async throws {
        var body: [String: Any] = ["all": all]
        if !ids.isEmpty { body["ids"] = ids }
        _ = try await request("POST", "/api/notifications/read", body: body)
    }

    // 公告 / @我的
    func announcements() async throws -> [[String: Any]] {
        let r = try await request("GET", "/api/announcements")
        return r["announcements"] as? [[String: Any]] ?? []
    }
    func mentions() async throws -> [[String: Any]] {
        let r = try await request("GET", "/api/mentions")
        return r["mentions"] as? [[String: Any]] ?? []
    }

    // 好友
    func friendRequests() async throws -> [[String: Any]] {
        let r = try await request("GET", "/api/friend/requests")
        return r["requests"] as? [[String: Any]] ?? []
    }
    func acceptFriendRequest(id: Int64) async throws {
        _ = try await request("POST", "/api/friend/requests/\(id)/accept")
    }
    func addFriend(userId: Int64, message: String) async throws {
        _ = try await request("POST", "/api/friends", body: ["userId": userId, "message": message])
    }

    // 群聊
    func createGroup(name: String, memberIds: [Int64]) async throws -> [String: Any] {
        try await request("POST", "/api/convs/group", body: ["name": name, "memberIds": memberIds])
    }

    // 已读回执
    func convReads(convId: Int64) async throws -> [[String: Any]] {
        let r = try await request("GET", "/api/convs/\(convId)/reads")
        return r["reads"] as? [[String: Any]] ?? []
    }
    func markRead(convId: Int64) async throws {
        _ = try await request("POST", "/api/convs/\(convId)/read")
    }

    // 红包
    func redPacket(id: Int64) async throws -> [String: Any] {
        try await request("GET", "/api/redpackets/\(id)")
    }
    func grabRedPacket(id: Int64) async throws -> [String: Any] {
        try await request("POST", "/api/redpackets/\(id)/grab")
    }
}
