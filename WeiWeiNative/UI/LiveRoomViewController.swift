import UIKit
import WebRTC
import AVFoundation

/// 原生直播间：SFU 推流/拉流 + 弹幕 + 点赞（主播可开播，观众只拉流）。
final class LiveRoomViewController: UIViewController {

    private let liveId: Int64
    private let titleText: String
    private let owner: Bool

    private var factory: RTCPeerConnectionFactory!
    private var pc: RTCPeerConnection?
    private var audioTrack: RTCAudioTrack?
    private var videoTrack: RTCVideoTrack?
    private var capturer: RTCCameraVideoCapturer?
    private var beauty: CameraBeautyPipeline?
    private var denoise = true
    private var socket: URLSessionWebSocketTask?

    private let remoteView = RTCMTLVideoView()
    private let localView = RTCMTLVideoView()
    private let statusLabel = makeLabel("正在连接直播…", size: 12, color: .white)
    private let danmakuView = UITextView()
    private let input = UITextField()
    private let likeButton = UIButton(type: .system)
    private let beautyBtn = UIButton(type: .system)
    private let denoiseBtn = UIButton(type: .system)
    private var danmakuTimer: Timer?
    private var liveMicTimer: Timer?
    private var micApproved = false
    private var handledPending = Set<Int64>()
    private var rosterPeers: [[String: Any]] = []
    private var micButton: UIButton?
    private var lastDanmakuId: Int64 = 0

    init(liveId: Int64, title: String, owner: Bool) {
        self.liveId = liveId
        self.titleText = title
        self.owner = owner
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        buildUI()
        join()
    }

    private func buildUI() {
        remoteView.videoContentMode = .scaleAspectFit
        remoteView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(remoteView)

        localView.videoContentMode = .scaleAspectFill
        localView.layer.cornerRadius = 6
        localView.layer.masksToBounds = true
        localView.translatesAutoresizingMaskIntoConstraints = false
        localView.isHidden = !owner
        view.addSubview(localView)

        let top = UIView()
        top.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        top.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(top)
        let title = makeLabel(titleText, size: 15, color: .white, weight: .semibold)
        title.translatesAutoresizingMaskIntoConstraints = false
        top.addSubview(title)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        top.addSubview(statusLabel)
        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark"), for: .normal)
        close.tintColor = .white
        close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        close.translatesAutoresizingMaskIntoConstraints = false
        top.addSubview(close)

        danmakuView.backgroundColor = .clear
        danmakuView.isEditable = false
        danmakuView.isScrollEnabled = true
        danmakuView.textColor = .white
        danmakuView.font = UIFont.systemFont(ofSize: 13)
        danmakuView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(danmakuView)

        input.backgroundColor = UIColor.white.withAlphaComponent(0.15)
        input.textColor = .white
        input.attributedPlaceholder = NSAttributedString(string: "说点什么…",
            attributes: [.foregroundColor: UIColor.white.withAlphaComponent(0.6)])
        input.layer.cornerRadius = 18
        input.font = UIFont.systemFont(ofSize: 14)
        input.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        input.leftViewMode = .always
        input.translatesAutoresizingMaskIntoConstraints = false
        input.returnKeyType = .send
        input.delegate = self
        view.addSubview(input)

        let send = UIButton(type: .system)
        send.setImage(UIImage(systemName: "paperplane.fill"), for: .normal)
        send.tintColor = Theme.green
        send.addTarget(self, action: #selector(sendDanmaku), for: .touchUpInside)
        send.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(send)

        let mic = UIButton(type: .system)
        mic.setTitle("连麦", for: .normal)
        mic.setTitleColor(.white, for: .normal)
        mic.titleLabel?.font = UIFont.systemFont(ofSize: 12)
        mic.backgroundColor = UIColor.white.withAlphaComponent(0.2)
        mic.layer.cornerRadius = 15
        mic.addTarget(self, action: #selector(liveMicTapped), for: .touchUpInside)
        mic.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(mic)
        self.micButton = mic
        view.addConstraints([
            mic.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            mic.bottomAnchor.constraint(equalTo: likeButton.topAnchor, constant: -8),
            mic.widthAnchor.constraint(equalToConstant: 64),
            mic.heightAnchor.constraint(equalToConstant: 30)
        ])
        likeButton.setImage(UIImage(systemName: "heart.fill"), for: .normal)
        likeButton.tintColor = Theme.badge
        likeButton.addTarget(self, action: #selector(likeTapped), for: .touchUpInside)

        for (btn, title, action) in [
            (beautyBtn, "美颜", #selector(beautyTapped(_:))),
            (denoiseBtn, denoise ? "降噪开" : "降噪关", #selector(denoiseTapped(_:)))
        ] {
            btn.setTitle(title, for: .normal)
            btn.setTitleColor(.white, for: .normal)
            btn.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .medium)
            btn.backgroundColor = UIColor(white: 0, alpha: 0.35)
            btn.layer.cornerRadius = 14
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.addTarget(self, action: action, for: .touchUpInside)
            view.addSubview(btn)
        }
        likeButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(likeButton)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            remoteView.topAnchor.constraint(equalTo: view.topAnchor),
            remoteView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            remoteView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            remoteView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            top.topAnchor.constraint(equalTo: view.topAnchor),
            top.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            top.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            top.heightAnchor.constraint(equalToConstant: 64),
            title.leadingAnchor.constraint(equalTo: top.leadingAnchor, constant: 14),
            title.topAnchor.constraint(equalTo: top.topAnchor, constant: 10),
            statusLabel.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            statusLabel.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            close.trailingAnchor.constraint(equalTo: top.trailingAnchor, constant: -12),
            close.centerYAnchor.constraint(equalTo: top.centerYAnchor),
            close.widthAnchor.constraint(equalToConstant: 30),
            localView.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 8),
            localView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            localView.widthAnchor.constraint(equalToConstant: 96),
            localView.heightAnchor.constraint(equalToConstant: 128),
            danmakuView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            danmakuView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -80),
            danmakuView.bottomAnchor.constraint(equalTo: input.topAnchor, constant: -8),
            danmakuView.heightAnchor.constraint(equalToConstant: 120),
            input.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            input.trailingAnchor.constraint(equalTo: send.leadingAnchor, constant: -8),
            input.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -8),
            input.heightAnchor.constraint(equalToConstant: 38),
            send.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            send.centerYAnchor.constraint(equalTo: input.centerYAnchor),
            send.widthAnchor.constraint(equalToConstant: 34),
            send.heightAnchor.constraint(equalToConstant: 34),
            beautyBtn.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            beautyBtn.bottomAnchor.constraint(equalTo: likeButton.topAnchor, constant: -6),
            beautyBtn.widthAnchor.constraint(equalToConstant: 56),
            beautyBtn.heightAnchor.constraint(equalToConstant: 28),
            denoiseBtn.trailingAnchor.constraint(equalTo: beautyBtn.trailingAnchor),
            denoiseBtn.bottomAnchor.constraint(equalTo: beautyBtn.topAnchor, constant: -6),
            denoiseBtn.widthAnchor.constraint(equalToConstant: 56),
            denoiseBtn.heightAnchor.constraint(equalToConstant: 28),
            likeButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            likeButton.bottomAnchor.constraint(equalTo: input.topAnchor, constant: -6),
            likeButton.widthAnchor.constraint(equalToConstant: 40),
            likeButton.heightAnchor.constraint(equalToConstant: 40)
        ])
    }

    // MARK: - 连接

    private func join() {
        Task {
            do {
                let token = try await AppState.shared.api.liveToken(id: liveId)
                await MainActor.run { self.setupWebRTC() }
                await MainActor.run { self.connectSocket(token) }
                await MainActor.run { self.startDanmaku() }
                await MainActor.run { self.startLiveMicFlow() }
            } catch {
                await MainActor.run { self.statusLabel.text = "连接失败：\(error.localizedDescription)" }
            }
        }
    }

    private func setupWebRTC() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .videoChat, options: [.defaultToSpeaker, .allowBluetooth])
        try? session.setActive(true)
        RTCInitializeSSL()
        factory = RTCPeerConnectionFactory(encoderFactory: RTCDefaultVideoEncoderFactory(),
                                           decoderFactory: RTCDefaultVideoDecoderFactory())
        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        config.continualGatheringPolicy = .gatherContinually
        pc = factory.peerConnection(with: config,
                                    constraints: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil),
                                    delegate: self)
        if owner {
            let audioSource = factory.audioSource(with: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil))
            audioTrack = factory.audioTrack(with: audioSource, trackId: "live-audio")
            let videoSource = factory.videoSource()
            beauty = CameraBeautyPipeline(source: videoSource)
            videoTrack = factory.videoTrack(with: videoSource, trackId: "live-video")
            if let a = audioTrack { pc?.add(a, streamIds: ["live"]) }
            if let v = videoTrack {
                pc?.add(v, streamIds: ["live"])
                v.add(localView)
            }
            capturer = RTCCameraVideoCapturer(delegate: beauty ?? videoSource)
            startCapture()
        } else {
            pc?.addTransceiver(of: .video)
            pc?.addTransceiver(of: .audio)
        }
    }

    private func startCapture() {
        guard let capturer = capturer else { return }
        let devices = RTCCameraVideoCapturer.captureDevices()
        guard let device = devices.first(where: { $0.position == .front }) ?? devices.first,
              let format = RTCCameraVideoCapturer.supportedFormats(for: device).last else { return }
        let fps = format.videoSupportedFrameRateRanges.first?.maxFrameRate ?? 15
        capturer.startCapture(with: device, format: format, fps: Int(min(24, fps)))
    }

    private func connectSocket(_ token: [String: Any]) {
        var comps = URLComponents(string: "wss://im.wivcc.xyz:8443/ws")!
        comps.queryItems = [
            URLQueryItem(name: "room", value: token["room"] as? String ?? ""),
            URLQueryItem(name: "uid", value: "\(Session.shared.uid)"),
            URLQueryItem(name: "exp", value: "\((token["exp"] as? NSNumber)?.int64Value ?? 0)"),
            URLQueryItem(name: "token", value: token["token"] as? String ?? ""),
            URLQueryItem(name: "name", value: Session.shared.user?["nickname"] as? String ?? "观众")
        ]
        let task = URLSession.shared.webSocketTask(with: comps.url!)
        socket = task
        task.resume()
        receiveLoop(task)
        pc?.offer(for: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)) { [weak self] offer, _ in
            guard let self = self, let offer = offer, let pc = self.pc else { return }
            pc.setLocalDescription(offer) { _ in
                self.sendSignal(["type": "offer", "sdp": ["type": "offer", "sdp": offer.sdp]])
            }
        }
    }

    private func receiveLoop(_ task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self = self else { return }
            if case .success(let message) = result {
                switch message {
                case .string(let text):
                    if let data = text.data(using: .utf8),
                       let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                        DispatchQueue.main.async { self.handleSignal(obj) }
                    }
                case .data(let data):
                    if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                        DispatchQueue.main.async { self.handleSignal(obj) }
                    }
                @unknown default:
                    break
                }
                self.receiveLoop(task)
            }
        }
    }

    private func sendSignal(_ payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return }
        socket?.send(.string(text)) { _ in }
    }

    private func handleSignal(_ obj: [String: Any]) {
        switch obj["type"] as? String ?? "" {
        case "answer":
            guard let sdp = obj["sdp"] as? [String: Any], let raw = sdp["sdp"] as? String else { return }
            pc?.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: raw)) { _ in }
        case "offer":
            guard let sdp = obj["sdp"] as? [String: Any], let raw = sdp["sdp"] as? String else { return }
            pc?.setRemoteDescription(RTCSessionDescription(type: .offer, sdp: raw)) { [weak self] err in
                guard err == nil, let self = self, let pc = self.pc else { return }
                pc.answer(for: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)) { answer, _ in
                    guard let answer = answer else { return }
                    pc.setLocalDescription(answer) { _ in
                        self.sendSignal(["type": "answer", "sdp": ["type": "answer", "sdp": answer.sdp]])
                    }
                }
            }
        case "ice":
            guard let c = obj["candidate"] as? [String: Any] else { return }
            pc?.add(RTCIceCandidate(sdp: c["candidate"] as? String ?? "",
                                    sdpMLineIndex: Int32((c["sdpMLineIndex"] as? NSNumber)?.intValue ?? 0),
                                    sdpMid: c["sdpMid"] as? String))
        case "roster":
            let peers = obj["peers"] as? [[String: Any]] ?? []
            rosterPeers = peers
            statusLabel.text = "直播中 · \(max(1, peers.count)) 人"
        default:
            break
        }
    }

    // MARK: - 弹幕

    private func startDanmaku() {
        pollDanmaku()
        danmakuTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.pollDanmaku()
        }
    }

    private func pollDanmaku() {
        Task {
            do {
                let r = try await AppState.shared.api.liveDanmaku(id: liveId, since: lastDanmakuId)
                let list = r["danmaku"] as? [[String: Any]] ?? []
                await MainActor.run {
                    for item in list {
                        let id = (item["id"] as? NSNumber)?.int64Value ?? 0
                        self.lastDanmakuId = max(self.lastDanmakuId, id)
                        let name = item["name"] as? String ?? "观众"
                        let text = item["text"] as? String ?? ""
                        self.danmakuView.text += "\(name)：\(text)\n"
                    }
                    if !list.isEmpty {
                        self.danmakuView.scrollRangeToVisible(NSRange(location: self.danmakuView.text.count, length: 0))
                    }
                    if let likes = r["likes"] as? NSNumber {
                        self.likeButton.setTitle(" \(likes.intValue)", for: .normal)
                        self.likeButton.setTitleColor(.white, for: .normal)
                    }
                }
            } catch { }
        }
    }

    private func startLiveMicFlow() {
        if owner {
            liveMicTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
                self?.pollPending()
            }
        } else {
            requestLiveMic()
        }
    }

    @objc private func liveMicTapped() {
        if owner {
            presentKickPanel()
        } else {
            requestLiveMic()
        }
    }

    private func requestLiveMic() {
        Task {
            do {
                let r = try await AppState.shared.api.liveMicRequest(id: liveId)
                let status = r["status"] as? String ?? "pending"
                if status == "approved" {
                    await MainActor.run { self.enableLivePublish(true) }
                } else {
                    await MainActor.run {
                        self.statusLabel.text = "已申请连麦，等待主播同意…"
                        self.micButton?.setTitle("待审批", for: .normal)
                    }
                }
                await MainActor.run { startLiveMicPoll() }
            } catch {
                await MainActor.run { self.statusLabel.text = error.localizedDescription }
            }
        }
    }

    private func startLiveMicPoll() {
        liveMicTimer?.invalidate()
        liveMicTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self = self, !self.owner else { return }
            Task {
                guard let r = try? await AppState.shared.api.liveMicStatus(id: self.liveId) else { return }
                let kicked = (r["kickedUntil"] as? NSNumber)?.int64Value ?? 0
                await MainActor.run {
                    if kicked > Int64(Date().timeIntervalSince1970 * 1000) {
                        self.enableLivePublish(false)
                        self.liveMicTimer?.invalidate()
                        self.micButton?.setTitle("已被移出", for: .normal)
                        self.statusLabel.text = "已被主播移出连麦"
                    } else if (r["status"] as? String) == "approved" && !self.micApproved {
                        self.enableLivePublish(true)
                    }
                }
            }
        }
    }

    private func enableLivePublish(_ on: Bool) {
        guard let pc = pc else { return }
        if on {
            guard !micApproved else { return }
            micApproved = true
            let audioSource = factory.audioSource(with: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil))
            audioTrack = factory.audioTrack(with: audioSource, trackId: "mic-audio")
            let videoSource = factory.videoSource()
            beauty = CameraBeautyPipeline(source: videoSource)
            videoTrack = factory.videoTrack(with: videoSource, trackId: "mic-video")
            if let a = audioTrack { pc.add(a, streamIds: ["mic"]) }
            if let v = videoTrack {
                pc.add(v, streamIds: ["mic"])
                v.add(localView)
            }
            capturer = RTCCameraVideoCapturer(delegate: beauty ?? videoSource)
            startCapture()
            localView.isHidden = false
            offerRenegotiate()
            micButton?.setTitle("连麦中", for: .normal)
            statusLabel.text = "已上麦"
        } else {
            micApproved = false
            for sender in pc.senders {
                if let track = sender.track, track.kind == "audio" || track.kind == "video" {
                    pc.removeTrack(sender)
                }
            }
            capturer?.stopCapture()
            localView.isHidden = true
            offerRenegotiate()
        }
    }

    private func offerRenegotiate() {
        guard let pc = pc else { return }
        pc.offer(for: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)) { [weak self] offer, _ in
            guard let self = self, let offer = offer else { return }
            pc.setLocalDescription(offer) { _ in
                self.sendSignal(["type": "offer", "sdp": ["type": "offer", "sdp": offer.sdp]])
            }
        }
    }

    private func pollPending() {
        Task {
            let list = (try? await AppState.shared.api.liveMicPending(id: liveId)) ?? []
            for item in list {
                let uid = (item["uid"] as? NSNumber)?.int64Value ?? 0
                guard uid > 0, !handledPending.contains(uid) else { continue }
                handledPending.insert(uid)
                await MainActor.run { self.showPending(uid: uid, name: item["name"] as? String ?? "观众") }
            }
        }
    }

    private func showPending(uid: Int64, name: String) {
        let alert = UIAlertController(title: "连麦申请", message: "\(name) 申请连麦", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "拒绝", style: .destructive) { [weak self] _ in
            self?.decide(uid: uid, approve: false)
        })
        alert.addAction(UIAlertAction(title: "同意", style: .default) { [weak self] _ in
            self?.decide(uid: uid, approve: true)
        })
        present(alert, animated: true)
    }

    private func decide(uid: Int64, approve: Bool) {
        Task {
            try? await AppState.shared.api.liveMicDecide(id: liveId, userId: uid, approve: approve)
            await MainActor.run { self.handledPending.remove(uid) }
        }
    }

    private func presentKickPanel() {
        let publishing = rosterPeers.filter {
            (($0["publishing"] as? Bool) ?? false) && (($0["uid"] as? NSNumber)?.int64Value ?? 0) != Session.shared.uid
        }
        let sheet = UIAlertController(title: "连麦管理", message: nil, preferredStyle: .actionSheet)
        if publishing.isEmpty {
            sheet.addAction(UIAlertAction(title: "当前没有其他连麦观众", style: .default))
        }
        for peer in publishing {
            let uid = (peer["uid"] as? NSNumber)?.int64Value ?? 0
            let name = peer["name"] as? String ?? "观众"
            sheet.addAction(UIAlertAction(title: "踢下麦：\(name)", style: .destructive) { [weak self] _ in
                Task { try? await AppState.shared.api.liveMicKick(id: self?.liveId ?? 0, userId: uid) }
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    @objc private func beautyTapped(_ sender: UIButton) {
        guard let beauty = beauty else { return }
        let vc = BeautyControlViewController(intensity: beauty.intensity) { value in
            beauty.intensity = value
            beauty.enabled = value > 0.05
            sender.setTitle("美颜 \(Int(value * 100))%", for: .normal)
        }
        if let sheet = vc.sheetPresentationController {
            sheet.detents = [.medium()]
        }
        present(vc, animated: true)
    }

    @objc private func denoiseTapped(_ sender: UIButton) {
        denoise.toggle()
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: denoise ? .voiceChat : .videoChat,
                                 options: [.defaultToSpeaker, .allowBluetooth])
        try? session.setActive(true)
        sender.setTitle(denoise ? "降噪开" : "降噪关", for: .normal)
    }

    @objc private func sendDanmaku() {
        let text = (input.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        input.text = ""
        Task {
            try? await AppState.shared.api.liveSendDanmaku(id: liveId, text: text)
        }
    }

    @objc private func likeTapped() {
        Task {
            if let r = try? await AppState.shared.api.liveLike(id: liveId),
               let likes = r["likes"] as? NSNumber {
                await MainActor.run {
                    likeButton.setTitle(" \(likes.intValue)", for: .normal)
                    likeButton.setTitleColor(.white, for: .normal)
                }
            }
        }
    }

    @objc private func closeTapped() {
        danmakuTimer?.invalidate()
        liveMicTimer?.invalidate()
        pc?.close()
        pc = nil
        capturer?.stopCapture()
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        if owner { Task { await AppState.shared.api.liveStop(id: liveId) } }
        dismiss(animated: true)
    }

    deinit {
        danmakuTimer?.invalidate()
        capturer?.stopCapture()
    }
}

extension LiveRoomViewController: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        sendSignal(["type": "ice", "candidate": [
            "candidate": candidate.sdp,
            "sdpMid": candidate.sdpMid ?? "",
            "sdpMLineIndex": candidate.sdpMLineIndex
        ]])
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
        for track in stream.videoTracks {
            track.add(remoteView)
        }
    }
}

extension LiveRoomViewController: UITextFieldDelegate {
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        sendDanmaku()
        return true
    }
}
