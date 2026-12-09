import Foundation
import UIKit

/// Api 扩展：媒体上传、朋友圈、钱包、群通话 / SFU。
extension Api {

    // MARK: - 上传

    /// multipart 上传文件，返回 {file:{id,name,size,mime}, url}
    func upload(fileURL: URL, mime: String, fieldName: String = "file") async throws -> [String: Any] {
        guard let url = URL(string: "/api/upload", relativeTo: AppConfig.baseURL) else {
            throw ApiError.message("上传地址错误")
        }
        let boundary = "----weiwei\(Int(Date().timeIntervalSince1970 * 1000))"
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 150
        if let token = Session.shared.token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let data = try Data(contentsOf: fileURL)
        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"\(fieldName)\"; filename=\"\(fileURL.lastPathComponent)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(mime)\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body
        let (respData, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let obj = (try? JSONSerialization.jsonObject(with: respData)) as? [String: Any] ?? [:]
        if code < 200 || code >= 300 {
            throw ApiError.message((obj["error"] as? String) ?? "上传失败(\(code))")
        }
        return obj
    }

    // MARK: - 消息

    /// 发送任意类型消息；extra 会序列化为 JSON 字符串放进 extra 字段。
    func sendMessage(convId: Int64, type: String, body: String, extra: [String: Any]? = nil) async throws -> [String: Any] {
        var payload: [String: Any] = ["type": type, "body": body]
        if let extra = extra, let data = try? JSONSerialization.data(withJSONObject: extra),
           let json = String(data: data, encoding: .utf8) {
            payload["extra"] = json
        }
        let r = try await request("POST", "/api/convs/\(convId)/messages", body: payload)
        return r["msg"] as? [String: Any] ?? [:]
    }

    func sendVoice(convId: Int64, fileId: String, name: String, size: Int64, mime: String, duration: Int) async throws -> [String: Any] {
        try await sendMessage(convId: convId, type: "voice", body: "", extra: [
            "fileId": fileId, "name": name, "size": size, "mime": mime, "duration": duration
        ])
    }

    func sendVideo(convId: Int64, fileId: String, name: String, size: Int64, mime: String, duration: Int) async throws -> [String: Any] {
        try await sendMessage(convId: convId, type: "video", body: "", extra: [
            "fileId": fileId, "name": name, "size": size, "mime": mime, "duration": duration
        ])
    }

    func sendImage(convId: Int64, fileId: String, name: String, size: Int64, mime: String) async throws -> [String: Any] {
        try await sendMessage(convId: convId, type: "image", body: "", extra: [
            "fileId": fileId, "name": name, "size": size, "mime": mime
        ])
    }

    // MARK: - 朋友圈

    func moments(before: Int64 = 0, limit: Int = 20) async throws -> [[String: Any]] {
        let path = "/api/moments?before=\(before)&limit=\(limit)"
        let r = try await request("GET", path)
        return r["moments"] as? [[String: Any]] ?? []
    }

    func createMoment(text: String, fileIds: [String]) async throws -> [String: Any] {
        let r = try await request("POST", "/api/moments", body: ["text": text, "fileIds": fileIds])
        return r["moment"] as? [String: Any] ?? [:]
    }

    func createMomentAdvanced(text: String, fileIds: [String], videoFileId: String?,
                              lat: Double?, lng: Double?, poi: String?) async throws -> [String: Any] {
        var body: [String: Any] = ["text": text, "fileIds": fileIds]
        if let videoFileId = videoFileId, !videoFileId.isEmpty { body["videoFileId"] = videoFileId }
        if let lat = lat, let lng = lng { body["lat"] = lat; body["lng"] = lng }
        if let poi = poi, !poi.isEmpty { body["poi"] = poi }
        let r = try await request("POST", "/api/moments", body: body)
        return r["moment"] as? [String: Any] ?? [:]
    }

    func deleteMoment(id: Int64) async throws {
        _ = try await request("DELETE", "/api/moments/\(id)")
    }

    func deleteMomentComment(momentId: Int64, commentId: Int64) async throws {
        _ = try await request("DELETE", "/api/moments/\(momentId)/comments/\(commentId)")
    }

    func likeMoment(id: Int64) async throws -> [String: Any] {
        try await request("POST", "/api/moments/\(id)/like")
    }

    func commentMoment(id: Int64, text: String) async throws -> [String: Any] {
        let r = try await request("POST", "/api/moments/\(id)/comments", body: ["text": text])
        return r["comment"] as? [String: Any] ?? [:]
    }

    // MARK: - 钱包

    func wallet() async throws -> [String: Any] { try await request("GET", "/api/wallet") }

    // MARK: - 直播

    func lives() async throws -> [[String: Any]] {
        let r = try await request("GET", "/api/live")
        return r["lives"] as? [[String: Any]] ?? []
    }

    func liveStart(title: String) async throws -> [String: Any] {
        try await request("POST", "/api/live/start", body: ["title": title])
    }

    func liveStop(id: Int64) async {
        _ = try? await request("POST", "/api/live/\(id)/stop")
    }

    func liveToken(id: Int64) async throws -> [String: Any] {
        try await request("POST", "/api/live/\(id)/token")
    }

    func liveDanmaku(id: Int64, since: Int64) async throws -> [String: Any] {
        try await request("GET", "/api/live/\(id)/danmaku?since=\(since)")
    }

    func liveSendDanmaku(id: Int64, text: String) async throws {
        _ = try await request("POST", "/api/live/\(id)/danmaku", body: ["text": text])
    }

    func liveLike(id: Int64) async throws -> [String: Any] {
        try await request("POST", "/api/live/\(id)/like")
    }

    func liveMicRequest(id: Int64) async throws -> [String: Any] {
        try await request("POST", "/api/live/\(id)/mic/request")
    }

    func liveMicStatus(id: Int64) async throws -> [String: Any] {
        try await request("GET", "/api/live/\(id)/mic/status")
    }

    func liveMicPending(id: Int64) async throws -> [[String: Any]] {
        let r = try await request("GET", "/api/live/\(id)/mic/pending")
        return r["pending"] as? [[String: Any]] ?? []
    }

    func liveMicDecide(id: Int64, userId: Int64, approve: Bool) async throws {
        _ = try await request("POST", "/api/live/\(id)/mic/decide", body: [
            "userId": userId, "action": approve ? "approve" : "reject"
        ])
    }

    func liveMicKick(id: Int64, userId: Int64) async throws {
        _ = try await request("POST", "/api/live/\(id)/mic/kick", body: ["userId": userId])
    }

    func inviteMe() async throws -> [String: Any] { try await request("GET", "/api/invite") }

    func asr(fileId: String) async throws -> [String: Any] {
        try await request("POST", "/api/asr", body: ["fileId": fileId])
    }

    func recharge(amountFen: Int64) async throws -> [String: Any] {
        try await request("POST", "/api/wallet/recharge", body: ["amountFen": amountFen])
    }

    func transfer(toUserId: Int64, amountFen: Int64, note: String) async throws -> [String: Any] {
        try await request("POST", "/api/wallet/transfer", body: [
            "toUserId": toUserId, "amountFen": amountFen, "note": note
        ])
    }

    func createRedPacket(convId: Int64, totalFen: Int64, count: Int, greeting: String) async throws -> [String: Any] {
        try await request("POST", "/api/wallet/redpacket", body: [
            "convId": convId, "totalFen": totalFen, "count": count,
            "greeting": greeting.isEmpty ? "恭喜发财，大吉大利" : greeting
        ])
    }

    func buyVip(level: Int, months: Int) async throws -> [String: Any] {
        try await request("POST", "/api/wallet/vip", body: ["level": level, "months": months])
    }

    func withdraw(amountFen: Int64, address: String) async throws -> [String: Any] {
        try await request("POST", "/api/wallet/withdraw", body: ["amountFen": amountFen, "address": address])
    }

    func withdraws() async throws -> [[String: Any]] {
        let r = try await request("GET", "/api/withdraws")
        return r["withdraws"] as? [[String: Any]] ?? []
    }

    func orders() async throws -> [[String: Any]] {
        let r = try await request("GET", "/api/orders")
        return r["orders"] as? [[String: Any]] ?? []
    }

    // MARK: - 群 / 通话 / SFU

    func groupDetail(convId: Int64) async throws -> [String: Any] {
        try await request("GET", "/api/groups/\(convId)")
    }

    func sfuToken(convId: Int64) async throws -> [String: Any] {
        try await request("POST", "/api/sfu/token", body: ["convId": convId])
    }

    func convMicRequest(convId: Int64) async throws -> [String: Any] {
        try await request("POST", "/api/convs/\(convId)/mic/request")
    }

    func convMicStatus(convId: Int64) async throws -> [String: Any] {
        try await request("GET", "/api/convs/\(convId)/mic/status")
    }

    func convMicPending(convId: Int64) async throws -> [[String: Any]] {
        let r = try await request("GET", "/api/convs/\(convId)/mic/pending")
        return r["pending"] as? [[String: Any]] ?? []
    }

    func convMicDecide(convId: Int64, userId: Int64, approve: Bool) async throws {
        _ = try await request("POST", "/api/convs/\(convId)/mic/decide", body: [
            "userId": userId, "action": approve ? "approve" : "reject"
        ])
    }

    func convMicKick(convId: Int64, userId: Int64) async throws {
        _ = try await request("POST", "/api/convs/\(convId)/mic/kick", body: ["userId": userId])
    }

    func createGroupCall(toId: Int64, kind: String, convId: Int64) async throws -> Int64 {
        let r = try await request("POST", "/api/calls", body: [
            "toId": toId, "kind": kind, "convId": convId, "mode": "group"
        ])
        let call = r["call"] as? [String: Any]
        return (call?["id"] as? NSNumber)?.int64Value ?? 0
    }
}
