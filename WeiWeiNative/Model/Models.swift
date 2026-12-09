import Foundation

struct Conv {
    var id: Int64 = 0
    var type: String = "direct"
    var name: String = ""
    var peerId: Int64 = 0
    var peerName: String = ""
    var peerOnline: Bool = false
    var lastText: String = ""
    var lastAt: Int64 = 0
    var unread: Int = 0

    static func make(_ json: [String: Any]) -> Conv {
        var c = Conv()
        c.id = (json["id"] as? NSNumber)?.int64Value ?? 0
        c.type = json["type"] as? String ?? "direct"
        c.name = json["name"] as? String ?? ""
        c.lastAt = (json["updatedAt"] as? NSNumber)?.int64Value ?? 0
        c.unread = (json["unread"] as? NSNumber)?.intValue ?? 0
        if let peer = json["peer"] as? [String: Any] {
            c.peerId = (peer["id"] as? NSNumber)?.int64Value ?? 0
            c.peerName = peer["nickname"] as? String ?? ""
            c.peerOnline = peer["online"] as? Bool ?? false
        }
        if c.name.isEmpty { c.name = c.peerName }
        if let last = json["lastMsg"] as? [String: Any] {
            c.lastText = preview(type: last["type"] as? String ?? "text", body: last["body"] as? String ?? "")
            if c.lastAt <= 0 { c.lastAt = (last["createdAt"] as? NSNumber)?.int64Value ?? 0 }
        }
        return c
    }

    static func preview(type: String, body: String) -> String {
        switch type {
        case "image": return body.isEmpty ? "[图片]" : "[图片]"
        case "voice": return "[语音]"
        case "video": return "[视频]"
        case "file": return "[文件]"
        case "location": return "[位置]"
        case "card": return "[名片]"
        case "redpacket": return "[红包]"
        case "transfer": return "[转账]"
        default: return body
        }
    }
}

struct Message {
    var id: Int64 = 0
    var convId: Int64 = 0
    var fromId: Int64 = 0
    var fromName: String = ""
    var type: String = "text"
    var body: String = ""
    var createdAt: Int64 = 0
    var mine: Bool = false
    var fileId: String = ""
    var fileUrl: String = ""
    var mime: String = ""
    var duration: Int = 0
    var seq: Int64 = 0
    var extraName: String = ""
    var extraSize: Int64 = 0
    var packetId: Int64 = 0

    static func make(_ json: [String: Any]) -> Message {
        var m = Message()
        m.id = (json["id"] as? NSNumber)?.int64Value ?? 0
        m.convId = (json["convId"] as? NSNumber)?.int64Value ?? 0
        m.fromId = (json["fromId"] as? NSNumber)?.int64Value ?? 0
        m.type = json["type"] as? String ?? "text"
        m.body = json["body"] as? String ?? ""
        m.createdAt = (json["createdAt"] as? NSNumber)?.int64Value ?? 0
        m.seq = (json["seq"] as? NSNumber)?.int64Value ?? 0
        m.fileUrl = json["fileUrl"] as? String ?? ""
        var extraObj: [String: Any] = [:]
        if let extraStr = json["extra"] as? String, let data = extraStr.data(using: .utf8),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            extraObj = obj
        } else if let obj = json["extra"] as? [String: Any] {
            extraObj = obj
        }
        m.fileId = extraObj["fileId"] as? String ?? ""
        m.mime = extraObj["mime"] as? String ?? ""
        m.duration = (extraObj["duration"] as? NSNumber)?.intValue ?? 0
        m.extraName = extraObj["name"] as? String ?? ""
        m.extraSize = (extraObj["size"] as? NSNumber)?.int64Value ?? 0
        m.packetId = (extraObj["packetId"] as? NSNumber)?.int64Value ?? 0
        if let from = json["from"] as? [String: Any] {
            m.fromName = from["nickname"] as? String ?? ""
        }
        return m
    }

    var display: String {
        if type == "text" || type == "system" { return body }
        return Conv.preview(type: type, body: body)
    }
}

struct Contact {
    var userId: Int64 = 0
    var name: String = ""
    var sub: String = ""
    var convId: Int64 = 0

    static func make(_ json: [String: Any]) -> Contact {
        var c = Contact()
        if let user = json["user"] as? [String: Any] {
            c.userId = (user["id"] as? NSNumber)?.int64Value ?? 0
            c.name = user["nickname"] as? String ?? ""
            c.sub = user["phone"] as? String ?? ""
        }
        let remark = json["remark"] as? String ?? ""
        if !remark.isEmpty { c.name = remark }
        c.convId = (json["convId"] as? NSNumber)?.int64Value ?? 0
        return c
    }
}
