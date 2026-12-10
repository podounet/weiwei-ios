import Foundation

/// 启动预热：登录后后台拉取会话/联系人，主界面先用内存缓存秒开，再静默刷新
enum PrefetchStore {
    private(set) static var convs: [Conv] = []
    private(set) static var contacts: [Contact] = []
    private static var warmed = false
    private static var running = false

    static func warmUpIfNeeded() {
        guard Session.shared.isLoggedIn, !warmed, !running else { return }
        running = true
        Task {
            let convList = try? await AppState.shared.api.convs()
            let contactList = try? await AppState.shared.api.contacts()
            if let convList = convList {
                let list = convList.map { Conv.make($0) }
                await MainActor.run {
                    convs = list
                    warmed = true
                    running = false
                }
            }
            if let contactList = contactList {
                let list = contactList.map { Contact.make($0) }
                await MainActor.run { contacts = list }
            }
            await MainActor.run { warmed = true; running = false }
        }
    }

    static func update(convs list: [Conv]) { convs = list }
    static func update(contacts list: [Contact]) { contacts = list }

    static func reset() {
        convs = []
        contacts = []
        warmed = false
        running = false
    }
}
