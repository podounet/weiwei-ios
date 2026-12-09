import Foundation

// MARK: - 云同步与迁移相关 API（与 Android 端接口保持一致）

extension Api {
    // 图片滤镜预设
    func presetsGet() async throws -> [String: Any] { try await request("GET", "/api/presets") }
    func presetsPut(_ presets: [[String: Any]]) async throws -> [String: Any] {
        try await request("PUT", "/api/presets", body: ["presets": presets])
    }

    // 视频歌单
    func playlistsGet() async throws -> [String: Any] { try await request("GET", "/api/playlists") }
    func playlistsPut(_ lists: [[String: Any]]) async throws -> [String: Any] {
        try await request("PUT", "/api/playlists", body: ["lists": lists])
    }

    // 迁移包
    func migrationUpload(_ data: String) async throws -> [String: Any] {
        try await request("POST", "/api/migration/bundle", body: ["data": data])
    }
    func migrationDownload(code: String) async throws -> [String: Any] {
        try await request("GET", "/api/migration/bundle/\(code)")
    }
    func migrationDelete(code: String) async throws -> [String: Any] {
        try await request("DELETE", "/api/migration/bundle/\(code)")
    }

    // 迁移记录云备份
    func migrationHistoryGet() async throws -> [String: Any] {
        try await request("GET", "/api/migration/history")
    }
    func migrationHistoryPut(_ history: [[String: Any]]) async throws -> [String: Any] {
        try await request("PUT", "/api/migration/history", body: ["history": history])
    }
    func migrationHistoryAppend(_ items: [[String: Any]]) async throws -> [String: Any] {
        try await request("POST", "/api/migration/history/append", body: ["items": items])
    }

    // 口令备注（只同步指纹 + 备注）
    func pwdNamesGet() async throws -> [String: Any] {
        try await request("GET", "/api/migration/pwdnames")
    }
    func pwdNamesPut(_ names: [[String: Any]]) async throws -> [String: Any] {
        try await request("PUT", "/api/migration/pwdnames", body: ["names": names])
    }

    // 备注模板
    func templatesGet() async throws -> [String: Any] {
        try await request("GET", "/api/migration/templates")
    }
    func templatesPut(_ templates: [String]) async throws -> [String: Any] {
        try await request("PUT", "/api/migration/templates", body: ["templates": templates])
    }
}
