import Foundation

protocol WsListener: AnyObject {
    func onWsEvent(_ event: [String: Any])
}

/// 原生 WebSocket 客户端（URLSessionWebSocketTask，自动重连 + 心跳）
final class WsClient {
    static let shared = WsClient()

    private let queue = DispatchQueue(label: "ws.queue")
    private var task: URLSessionWebSocketTask?
    private var session: URLSession?
    private var running = false
    private var connected = false
    private var retryWork: DispatchWorkItem?
    private var pingTimer: DispatchSourceTimer?
    private let listeners = NSHashTable<AnyObject>.weakObjects()

    private init() {}

    func addListener(_ listener: WsListener) {
        queue.sync { listeners.add(listener) }
    }

    func removeListener(_ listener: WsListener) {
        queue.sync { listeners.remove(listener) }
    }

    var isConnected: Bool { queue.sync { connected } }

    func connect() {
        queue.sync {
            guard !running else { return }
            guard let token = Session.shared.token, !token.isEmpty else { return }
            running = true
            openLocked(token: token)
        }
    }

    func disconnect() {
        queue.sync {
            running = false
            retryWork?.cancel()
            pingTimer?.cancel()
            pingTimer = nil
            task?.cancel(with: .goingAway, reason: nil)
            task = nil
            connected = false
        }
    }

    func send(_ payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return }
        queue.async {
            guard let task = self.task, self.connected else { return }
            task.send(.string(text)) { _ in }
        }
    }

    // MARK: - 私有

    private func openLocked(token: String) {
        var comps = URLComponents(url: AppConfig.wsURL, resolvingAgainstBaseURL: false)
        comps?.queryItems = [URLQueryItem(name: "token", value: token)]
        guard let url = comps?.url else { return }
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = true
        let session = URLSession(configuration: config)
        let task = session.webSocketTask(with: url)
        self.session = session
        self.task = task
        connected = true
        task.resume()
        startPing()
        receiveLoop(task)
    }

    private func receiveLoop(_ task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure:
                self.handleDisconnect()
            case .success(let message):
                switch message {
                case .string(let text):
                    if let data = text.data(using: .utf8),
                       let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                        self.dispatch(obj)
                    }
                case .data(let data):
                    if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                        self.dispatch(obj)
                    }
                @unknown default:
                    break
                }
                self.receiveLoop(task)
            }
        }
    }

    private func dispatch(_ event: [String: Any]) {
        DispatchQueue.main.async {
            for obj in self.listeners.allObjects {
                (obj as? WsListener)?.onWsEvent(event)
            }
        }
    }

    private func startPing() {
        pingTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 25, repeating: 25)
        timer.setEventHandler { [weak self] in
            self?.task?.sendPing { error in
                if error != nil { self?.handleDisconnect() }
            }
        }
        timer.resume()
        pingTimer = timer
    }

    private func handleDisconnect() {
        queue.async {
            guard self.running else { return }
            self.connected = false
            self.pingTimer?.cancel()
            self.pingTimer = nil
            self.task?.cancel(with: .abnormalClosure, reason: nil)
            self.task = nil
            self.retryWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.queue.async {
                    guard self.running, let token = Session.shared.token, !token.isEmpty else { return }
                    self.openLocked(token: token)
                }
            }
            self.retryWork = work
            self.queue.asyncAfter(deadline: .now() + 3, execute: work)
        }
    }
}
