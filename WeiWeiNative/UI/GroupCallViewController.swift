import UIKit
import AVFoundation
import WebRTC

/// 群通话（SFU）：连接自托管 Pion SFU，发布本地音视频、接收多路远端画面（宫格）。
/// 信令：wss://im.wivcc.xyz:8443/ws?room=&uid=&exp=&token=&name=
/// 消息：{type: offer|answer|ice|roster}
final class GroupCallViewController: UIViewController, WsListener {

    private let convId: Int64
    private let titleText: String
    private let kind: String
    private let callId: Int64
    private let incoming: Bool
    private let callerId: Int64
    private var acceptButton: UIButton?

    private var factory: RTCPeerConnectionFactory!
    private var pc: RTCPeerConnection?
    private var audioTrack: RTCAudioTrack?
    private var videoTrack: RTCVideoTrack?
    private var capturer: RTCCameraVideoCapturer?
    private var beauty: CameraBeautyPipeline?
    private var denoise = true
    private var localView = RTCMTLVideoView()
    private var remoteViews: [Int64: RTCMTLVideoView] = [:]
    private var grid = UIStackView()
    private var socket: URLSessionWebSocketTask?
    private var rosterCount = 1
    private var muted = false
    private var cameraOn = true
    private var frontCamera = true
    private var started = false
    private var isHost = false
    private var approved = false
    private var micTimer: Timer?
    private var hostTimer: Timer?
    private var handledPending = Set<Int64>()
    private var rosterPeers: [[String: Any]] = []
    private var micButton: UIButton?
    private let statusLabel = makeLabel("正在加入大房间…", size: 13, color: Theme.sub)

    init(convId: Int64, title: String, kind: String,
         callId: Int64 = 0, incoming: Bool = false, callerId: Int64 = 0) {
        self.convId = convId
        self.titleText = title
        self.kind = kind
        self.callId = callId
        self.incoming = incoming
        self.callerId = callerId
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        buildUI()
        AppState.shared.ws.addListener(self)
        if incoming {
            showIncomingUI()
        } else {
            join()
        }
    }

    // MARK: - UI

    private func buildUI() {
        grid.axis = .vertical
        grid.distribution = .fillEqually
        grid.spacing = 6
        grid.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(grid)

        localView.translatesAutoresizingMaskIntoConstraints = false
        localView.videoContentMode = .scaleAspectFill
        localView.layer.cornerRadius = 8
        localView.layer.masksToBounds = true
        view.addSubview(localView)

        let top = UIView()
        top.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        top.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(top)
        let title = makeLabel(titleText, size: 16, color: .white, weight: .semibold)
        title.translatesAutoresizingMaskIntoConstraints = false
        top.addSubview(title)
        statusLabel.textColor = .white
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        top.addSubview(statusLabel)

        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark"), for: .normal)
        close.tintColor = .white
        close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        close.translatesAutoresizingMaskIntoConstraints = false
        top.addSubview(close)

        let controls = UIStackView()
        controls.axis = .horizontal
        controls.distribution = .fillEqually
        controls.spacing = 10
        controls.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controls)
        let mute = controlButton("静音", "mic.slash")
        mute.addTarget(self, action: #selector(muteTapped(_:)), for: .touchUpInside)
        let camera = controlButton("摄像头", "video.slash")
        camera.addTarget(self, action: #selector(cameraTapped(_:)), for: .touchUpInside)
        let flip = controlButton("翻转", "arrow.triangle.2.circlepath.camera")
        flip.addTarget(self, action: #selector(flipTapped), for: .touchUpInside)
        let mic = controlButton("连麦", "person.2.wave.2")
        mic.addTarget(self, action: #selector(micTapped), for: .touchUpInside)
        self.micButton = mic
        let beautyBtn = controlButton("美颜", "sparkles")
        beautyBtn.addTarget(self, action: #selector(beautyTapped(_:)), for: .touchUpInside)
        let denoiseBtn = controlButton("降噪", "waveform")
        denoiseBtn.addTarget(self, action: #selector(denoiseTapped(_:)), for: .touchUpInside)
        let hangup = controlButton("挂断", "phone.down.fill")
        hangup.backgroundColor = UIColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 1)
        hangup.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        [mute, camera, flip, mic, beautyBtn, denoiseBtn, hangup].forEach { controls.addArrangedSubview($0) }

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: safe.topAnchor, constant: 60),
            grid.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            grid.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            grid.bottomAnchor.constraint(equalTo: controls.topAnchor, constant: -12),
            localView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            localView.topAnchor.constraint(equalTo: safe.topAnchor, constant: 70),
            localView.widthAnchor.constraint(equalToConstant: 110),
            localView.heightAnchor.constraint(equalToConstant: 150),
            top.topAnchor.constraint(equalTo: view.topAnchor),
            top.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            top.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            top.heightAnchor.constraint(equalToConstant: 64),
            close.trailingAnchor.constraint(equalTo: top.trailingAnchor, constant: -12),
            close.centerYAnchor.constraint(equalTo: top.centerYAnchor),
            close.widthAnchor.constraint(equalToConstant: 32),
            title.leadingAnchor.constraint(equalTo: top.leadingAnchor, constant: 16),
            title.topAnchor.constraint(equalTo: top.topAnchor, constant: 10),
            statusLabel.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            statusLabel.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            controls.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            controls.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            controls.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -12),
            controls.heightAnchor.constraint(equalToConstant: 54)
        ])
    }

    private func controlButton(_ title: String, _ icon: String) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.setTitleColor(.white, for: .normal)
        b.titleLabel?.font = UIFont.systemFont(ofSize: 13)
        b.setImage(UIImage(systemName: icon), for: .normal)
        b.tintColor = .white
        b.backgroundColor = UIColor.white.withAlphaComponent(0.18)
        b.layer.cornerRadius = 12
        return b
    }

    private func showIncomingUI() {
        statusLabel.text = "群通话邀请"
        let accept = UIButton(type: .system)
        accept.setTitle("接听", for: .normal)
        accept.setTitleColor(.white, for: .normal)
        accept.titleLabel?.font = UIFont.systemFont(ofSize: 18, weight: .bold)
        accept.backgroundColor = Theme.green
        accept.layer.cornerRadius = 28
        accept.frame = CGRect(x: view.bounds.midX - 70, y: view.bounds.midY - 28, width: 140, height: 56)
        accept.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
        accept.addTarget(self, action: #selector(acceptTapped), for: .touchUpInside)
        view.addSubview(accept)
        acceptButton = accept
    }

    @objc private func acceptTapped() {
        acceptButton?.removeFromSuperview()
        AppState.shared.ws.send([
            "op": "call:accept", "to": callerId, "callId": callId
        ])
        join()
    }

    // MARK: - 加入

    private func join() {
        Task {
            do {
                if let detail = try? await AppState.shared.api.groupDetail(convId: convId) {
                    var owner: Int64 = 0
                    if let conv = detail["conv"] as? [String: Any] {
                        owner = (conv["ownerId"] as? NSNumber)?.int64Value ?? 0
                    } else if let conv = detail["group"] as? [String: Any] {
                        owner = (conv["ownerId"] as? NSNumber)?.int64Value ?? 0
                    } else {
                        owner = (detail["ownerId"] as? NSNumber)?.int64Value ?? 0
                    }
                    self.isHost = owner == Session.shared.uid
                }
                let token = try await AppState.shared.api.sfuToken(convId: convId)
                setupWebRTC()
                connectSocket(token)
            } catch {
                await MainActor.run {
                    self.statusLabel.text = "加入失败：\(error.localizedDescription)"
                    self.showError("加入大房间失败：\(error.localizedDescription)")
                }
            }
        }
    }

    private func setupWebRTC() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth])
        try? session.setActive(true)
        RTCInitializeSSL()
        let encoder = RTCDefaultVideoEncoderFactory()
        let decoder = RTCDefaultVideoDecoderFactory()
        factory = RTCPeerConnectionFactory(encoderFactory: encoder, decoderFactory: decoder)

        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        config.continualGatheringPolicy = .gatherContinually
        config.iceServers = []
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        pc = factory.peerConnection(with: config, constraints: constraints, delegate: self)

        let audioSource = factory.audioSource(with: constraints)
        audioTrack = factory.audioTrack(with: audioSource, trackId: "audio0")
        let videoSource = factory.videoSource()
        beauty = CameraBeautyPipeline(source: videoSource)
        videoTrack = factory.videoTrack(with: videoSource, trackId: "video0")
        if let audioTrack = audioTrack { pc?.add(audioTrack, streamIds: ["local"]) }
        if kind == "video", let videoTrack = videoTrack { pc?.add(videoTrack, streamIds: ["local"]) }

        capturer = RTCCameraVideoCapturer(delegate: beauty ?? videoSource)
        startCapture()
        if isHost {
            approved = true
        } else {
            audioTrack?.isEnabled = false
            videoTrack?.isEnabled = false
            requestMic()
        }
        if kind == "video", let renderer = videoTrack {
            renderer.add(localView)
        }
    }

    private func startCapture() {
        guard let capturer = capturer else { return }
        let devices = RTCCameraVideoCapturer.captureDevices()
        guard let device = devices.first(where: { $0.position == (frontCamera ? .front : .back) }) ?? devices.first,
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
            URLQueryItem(name: "name", value: Session.shared.user?["nickname"] as? String ?? "成员")
        ]
        let task = URLSession.shared.webSocketTask(with: comps.url!)
        socket = task
        task.resume()
        receiveLoop(task)
        sendOffer()
        if isHost { startHostPoll() }
    }

    private func receiveLoop(_ task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure:
                DispatchQueue.main.async { self.statusLabel.text = "连接已断开" }
            case .success(let message):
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

    private func sendOffer() {
        guard let pc = pc else { return }
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        pc.offer(for: constraints) { [weak self] offer, _ in
            guard let self = self, let offer = offer else { return }
            pc.setLocalDescription(offer) { _ in
                self.sendSignal(["type": "offer", "sdp": ["type": "offer", "sdp": offer.sdp]])
            }
        }
    }

    private func handleSignal(_ obj: [String: Any]) {
        let type = obj["type"] as? String ?? ""
        switch type {
        case "answer":
            guard let sdp = obj["sdp"] as? [String: Any], let raw = sdp["sdp"] as? String else { return }
            let desc = RTCSessionDescription(type: .answer, sdp: raw)
            pc?.setRemoteDescription(desc) { _ in }
        case "offer":
            guard let sdp = obj["sdp"] as? [String: Any], let raw = sdp["sdp"] as? String else { return }
            let desc = RTCSessionDescription(type: .offer, sdp: raw)
            pc?.setRemoteDescription(desc) { [weak self] error in
                guard error == nil, let self = self, let pc = self.pc else { return }
                let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
                pc.answer(for: constraints) { answer, _ in
                    guard let answer = answer else { return }
                    pc.setLocalDescription(answer) { _ in
                        self.sendSignal(["type": "answer", "sdp": ["type": "answer", "sdp": answer.sdp]])
                    }
                }
            }
        case "ice":
            guard let c = obj["candidate"] as? [String: Any] else { return }
            let candidate = RTCIceCandidate(
                sdp: c["candidate"] as? String ?? "",
                sdpMLineIndex: Int32((c["sdpMLineIndex"] as? NSNumber)?.intValue ?? 0),
                sdpMid: c["sdpMid"] as? String)
            pc?.add(candidate)
        case "roster":
            let peers = obj["peers"] as? [[String: Any]] ?? []
            rosterCount = max(1, peers.count)
            rosterPeers = peers
            statusLabel.text = "大房间 · \(rosterCount) 人"
        default:
            break
        }
    }

    // MARK: - 远端画面

    private func attachVideo(_ track: RTCVideoTrack, uid: Int64) {
        guard uid > 0 else { return }
        if let view = remoteViews[uid] {
            track.add(view)
            return
        }
        let view = RTCMTLVideoView()
        view.videoContentMode = .scaleAspectFill
        view.layer.cornerRadius = 8
        view.layer.masksToBounds = true
        remoteViews[uid] = view
        track.add(view)
        grid.addArrangedSubview(view)
        let count = remoteViews.count
        grid.axis = (count == 1) ? .vertical : .vertical
        // 简单布局：每行最多两路
        if grid.arrangedSubviews.count > 2 {
            // 收紧：大于 2 路时使用固定高度网格（保持简单）
        }
    }

    // MARK: - 操作

    @objc private func micTapped() {
        if isHost {
            presentKickPanel()
        } else {
            requestMic()
        }
    }

    private func requestMic() {
        Task {
            do {
                let r = try await AppState.shared.api.convMicRequest(convId: convId)
                let status = r["status"] as? String ?? "pending"
                await MainActor.run {
                    if status == "approved" {
                        self.enablePublishing(true)
                    } else {
                        self.statusLabel.text = "已申请连麦，等待群主同意…"
                        self.micButton?.setTitle("待审批", for: .normal)
                    }
                }
                startMicPoll()
            } catch {
                await MainActor.run { self.statusLabel.text = error.localizedDescription }
            }
        }
    }

    private func enablePublishing(_ on: Bool) {
        approved = on
        audioTrack?.isEnabled = on
        videoTrack?.isEnabled = on && cameraOn
        micButton?.setTitle(on ? "连麦中" : "申请连麦", for: .normal)
        if on { statusLabel.text = "已上麦" }
    }

    private func startMicPoll() {
        micTimer?.invalidate()
        micTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self = self, !self.isHost else { return }
            Task {
                guard let r = try? await AppState.shared.api.convMicStatus(convId: self.convId) else { return }
                let kicked = (r["kickedUntil"] as? NSNumber)?.int64Value ?? 0
                await MainActor.run {
                    if kicked > Int64(Date().timeIntervalSince1970 * 1000) {
                        self.enablePublishing(false)
                        self.micTimer?.invalidate()
                        self.statusLabel.text = "已被移出连麦"
                        self.micButton?.setTitle("已被移出", for: .normal)
                    } else if (r["status"] as? String) == "approved" && !self.approved {
                        self.enablePublishing(true)
                    }
                }
            }
        }
    }

    private func startHostPoll() {
        hostTimer?.invalidate()
        hostTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            guard let self = self, self.isHost else { return }
            Task {
                let list = (try? await AppState.shared.api.convMicPending(convId: self.convId)) ?? []
                for item in list {
                    let uid = (item["uid"] as? NSNumber)?.int64Value ?? 0
                    guard uid > 0 else { continue }
                    if self.handledPending.contains(uid) { continue }
                    self.handledPending.insert(uid)
                    await MainActor.run { self.showPending(uid: uid, name: item["name"] as? String ?? "成员") }
                }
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
            try? await AppState.shared.api.convMicDecide(convId: convId, userId: uid, approve: approve)
            await MainActor.run { self.handledPending.remove(uid) }
        }
    }

    private func presentKickPanel() {
        let publishing = rosterPeers.filter {
            (($0["publishing"] as? Bool) ?? false) &&
            (($0["uid"] as? NSNumber)?.int64Value ?? 0) != Session.shared.uid
        }
        let sheet = UIAlertController(title: "连麦管理", message: nil, preferredStyle: .actionSheet)
        if publishing.isEmpty {
            sheet.addAction(UIAlertAction(title: "当前没有其他连麦成员", style: .default))
        }
        for peer in publishing {
            let uid = (peer["uid"] as? NSNumber)?.int64Value ?? 0
            let name = peer["name"] as? String ?? "成员"
            sheet.addAction(UIAlertAction(title: "踢下麦：\(name)", style: .destructive) { [weak self] _ in
                Task { try? await AppState.shared.api.convMicKick(convId: self?.convId ?? 0, userId: uid) }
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
        applyAudioMode()
        sender.setTitle(denoise ? "降噪开" : "降噪关", for: .normal)
    }

    private func applyAudioMode() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: denoise ? .voiceChat : .videoChat,
                                 options: [.defaultToSpeaker, .allowBluetooth])
        try? session.setActive(true)
    }

    @objc private func muteTapped(_ sender: UIButton) {
        muted.toggle()
        audioTrack?.isEnabled = !muted
        sender.setTitle(muted ? "取消静音" : "静音", for: .normal)
    }

    @objc private func cameraTapped(_ sender: UIButton) {
        cameraOn.toggle()
        videoTrack?.isEnabled = cameraOn
        sender.setTitle(cameraOn ? "摄像头" : "开摄像头", for: .normal)
    }

    @objc private func flipTapped() {
        frontCamera.toggle()
        capturer?.stopCapture()
        startCapture()
    }

    @objc private func closeTapped() {
        pc?.close()
        pc = nil
        capturer?.stopCapture()
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        if kind == "video" {
            videoTrack?.remove(localView)
        }
        dismiss(animated: true)
    }

    private func showError(_ text: String) {
        let alert = UIAlertController(title: "提示", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }

    func onWsEvent(_ event: [String: Any]) {
        guard (event["op"] as? String) == "call:mic" else { return }
        let action = event["action"] as? String ?? ""
        let cid = (event["convId"] as? NSNumber)?.int64Value ?? 0
        guard cid == convId else { return }
        DispatchQueue.main.async {
            if action == "kick" {
                self.enablePublishing(false)
                self.micTimer?.invalidate()
                self.micButton?.setTitle("已被移出", for: .normal)
                self.showError("你已被群主移出连麦")
            } else if action == "approved" {
                self.enablePublishing(true)
            }
        }
    }

    deinit {
        AppState.shared.ws.removeListener(self)
        capturer?.stopCapture()
    }
}

extension GroupCallViewController: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
        let uid = Int64(stream.streamId) ?? 0
        for track in stream.videoTracks {
            attachVideo(track, uid: uid)
        }
    }
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        sendSignal([
            "type": "ice",
            "candidate": [
                "candidate": candidate.sdp,
                "sdpMid": candidate.sdpMid ?? "",
                "sdpMLineIndex": candidate.sdpMLineIndex
            ]
        ])
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}

}
