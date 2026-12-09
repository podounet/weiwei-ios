import UIKit
import WebKit
import Photos

/// H5 -> 原生桥。H5 侧调用：
/// window.webkit.messageHandlers.weiwei.postMessage({action:'share', title:'', text:'', url:''})
/// action 支持：share / saveImage / openURL / copyText / haptic / clearToken
final class WebBridge: NSObject, WKScriptMessageHandler {
    private weak var coordinator: WebShellView.Coordinator?

    init(coordinator: WebShellView.Coordinator) {
        self.coordinator = coordinator
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }
        switch action {
        case "share":
            share(body)
        case "saveImage":
            saveImage(body)
        case "openURL":
            if let raw = body["url"] as? String, let url = URL(string: raw) {
                UIApplication.shared.open(url)
            }
        case "copyText":
            if let text = body["text"] as? String {
                UIPasteboard.general.string = text
            }
        case "haptic":
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case "clearToken":
            TokenStore.clear()
        default:
            break
        }
    }

    private func share(_ body: [String: Any]) {
        let text = body["text"] as? String ?? ""
        var items: [Any] = []
        if !text.isEmpty { items.append(text) }
        if let raw = body["url"] as? String, let url = URL(string: raw) {
            items.append(url)
        }
        if let raw = body["image"] as? String, let image = decodeImage(raw) {
            items.append(image)
        }
        guard !items.isEmpty else { return }
        DispatchQueue.main.async {
            guard let vc = Self.topViewController() else { return }
            let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = vc.view
            sheet.popoverPresentationController?.sourceRect = CGRect(
                x: vc.view.bounds.midX, y: vc.view.bounds.midY, width: 1, height: 1)
            vc.present(sheet, animated: true)
        }
    }

    private func saveImage(_ body: [String: Any]) {
        guard let raw = body["image"] as? String, let image = decodeImage(raw) else { return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else { return }
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            })
        }
    }

    private func decodeImage(_ raw: String) -> UIImage? {
        let base64: String
        if raw.hasPrefix("data:"), let comma = raw.firstIndex(of: ",") {
            base64 = String(raw[raw.index(after: comma)...])
        } else {
            base64 = raw
        }
        guard let data = Data(base64Encoded: base64) else { return nil }
        return UIImage(data: data)
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }
        var vc = window?.rootViewController
        while let presented = vc?.presentedViewController { vc = presented }
        return vc
    }
}
