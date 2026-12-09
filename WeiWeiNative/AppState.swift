import UIKit

/// 全局状态：Api / WS / 通话中心 / 顶层控制器
final class AppState {
    static let shared = AppState()

    let api = Api()
    let ws = WsClient.shared
    let callCenter = CallCenter()
    weak var window: UIWindow?

    private init() {}

    func afterLogin() {
        if Session.shared.isLoggedIn && !ws.isConnected {
            ws.connect()
        }
    }

    func logout() {
        ws.disconnect()
        Session.shared.clear()
    }

    func topViewController() -> UIViewController? {
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        if let nav = top as? UINavigationController { return nav.visibleViewController }
        return top
    }
}

/// 通话中心：接管来电、把通话信令转给当前通话页
final class CallCenter: NSObject, WsListener {
    weak var activeCall: CallViewController?
    weak var activeGroup: GroupCallViewController?

    func onWsEvent(_ event: [String: Any]) {
        let op = event["op"] as? String ?? ""
        if op == "call:invite" {
            DispatchQueue.main.async {
                if self.activeCall != nil { return }
                guard let top = AppState.shared.topViewController() else { return }
                let from = event["from"] as? [String: Any]
                if (event["mode"] as? String) == "group" || (event["sfu"] as? Bool) == true {
                    let convId = (event["convId"] as? NSNumber)?.int64Value ?? 0
                    let g = GroupCallViewController(
                        convId: convId,
                        title: event["groupName"] as? String ?? "群通话",
                        kind: event["kind"] as? String ?? "audio",
                        callId: (event["callId"] as? NSNumber)?.int64Value ?? 0,
                        incoming: true,
                        callerId: (from?["id"] as? NSNumber)?.int64Value ?? (event["from"] as? NSNumber)?.int64Value ?? 0)
                    g.modalPresentationStyle = .fullScreen
                    self.activeGroup = g
                    top.present(g, animated: true)
                    return
                }
                let call = CallViewController()
                call.incoming = true
                call.callId = (event["callId"] as? NSNumber)?.int64Value ?? 0
                call.peerId = (from?["id"] as? NSNumber)?.int64Value ?? (event["from"] as? NSNumber)?.int64Value ?? 0
                call.peerName = from?["nickname"] as? String ?? "对方"
                call.kind = event["kind"] as? String ?? "audio"
                call.convId = (event["convId"] as? NSNumber)?.int64Value ?? 0
                call.modalPresentationStyle = .fullScreen
                self.activeCall = call
                top.present(call, animated: true)
            }
            return
        }
        if let g = activeGroup, (event["op"] as? String)?.hasPrefix("call:") == true {
            // 群通话 SFU 信令走独立 WSS，主 WS 事件仅用于接听/挂断提示
        }
        if let call = activeCall {
            call.onWsEvent(event)
        }
    }
}
