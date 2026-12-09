import SwiftUI
import WebKit
import UIKit

/// 微维 iOS 原生壳：加载 im.wivcc.xyz，注入登录态，提供相机/麦克风、分享、保存图片与外部打开能力。
struct WebShellView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.websiteDataStore = .default()
        if #available(iOS 14.0, *) {
            config.defaultWebpagePreferences.preferredContentMode = .mobile
        }

        // JS -> 原生桥
        let handler = WebBridge(coordinator: context.coordinator)
        config.userContentController.add(handler, name: "weiwei")

        // 首帧注入登录态，避免 H5 先跳登录页
        let token = TokenStore.load()
        let escaped = token.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        let bootstrap = """
        (function(){
          window.__WEIWEI_TOKEN__ = '\(escaped)';
          try { if ('\(escaped)'.length) localStorage.setItem('imchat_token', '\(escaped)'); } catch(e) {}
          window.__WEIWEI_NATIVE__ = true;
        })();
        """
        config.userContentController.addUserScript(
            WKUserScript(source: bootstrap, injectionTime: .atDocumentStart, forMainFrameOnly: true))

        let web = WKWebView(frame: .zero, configuration: config)
        web.allowsBackForwardNavigationGestures = true
        web.scrollView.keyboardDismissMode = .interactive
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator

        context.coordinator.webView = web
        context.coordinator.handler = handler

        // 下拉刷新
        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.pullToRefresh(_:)), for: .valueChanged)
        web.scrollView.refreshControl = refresh

        // 打开首页（附带 token 作为兜底，App 内登录立即生效）
        var comps = URLComponents(string: "https://im.wivcc.xyz/")!
        if !token.isEmpty {
            comps.queryItems = [URLQueryItem(name: "im_token", value: token)]
        }
        web.load(URLRequest(url: comps.url!))
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    // MARK: - Coordinator

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        weak var webView: WKWebView?
        var handler: WebBridge?

        @objc func pullToRefresh(_ control: UIRefreshControl) {
            webView?.reload()
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            controlRefresh(webView)
            // 把 H5 当前的 token 同步回原生，供下次启动注入
            webView.evaluateJavaScript("localStorage.getItem('imchat_token')") { value, _ in
                if let token = value as? String, !token.isEmpty {
                    TokenStore.save(token)
                }
            }
        }

        private func controlRefresh(_ webView: WKWebView) {
            webView.scrollView.refreshControl?.endRefreshing()
        }

        // 外部链接用系统浏览器打开；站内继续 WebView
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow); return
            }
            let host = url.host?.lowercased() ?? ""
            let internalHosts = ["im.wivcc.xyz", "www.wivcc.xyz", "wivcc.xyz"]
            if url.scheme == "http" || url.scheme == "https" {
                if url.scheme == "http" || !internalHosts.contains(host) {
                    UIApplication.shared.open(url)
                    decisionHandler(.cancel); return
                }
            } else {
                UIApplication.shared.open(url)
                decisionHandler(.cancel); return
            }
            decisionHandler(.allow)
        }

        // 相机/麦克风权限（iOS 15+）
        @available(iOS 15.0, *)
        func webView(_ webView: WKWebView,
                     requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                     initiatedByFrame frame: WKFrameInfo,
                     type: WKMediaCaptureType,
                     decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            decisionHandler(.grant)
        }

        // 新窗口（target=_blank）在当前 WebView 打开
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
        }

        // 文件下载：交给系统分享
        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if !navigationResponse.canShowMimeType,
               let url = navigationResponse.response.url {
                UIApplication.shared.open(url)
                decisionHandler(.cancel); return
            }
            decisionHandler(.allow)
        }
    }
}

/// 登录态存储（演示用 UserDefaults；上架建议换 Keychain）。
enum TokenStore {
    private static let key = "imchat_token"

    static func load() -> String {
        UserDefaults.standard.string(forKey: key) ?? ""
    }

    static func save(_ token: String) {
        UserDefaults.standard.set(token, forKey: key)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}
