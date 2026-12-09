import UIKit
import WebRTC
import AVFoundation

/// 原生 WebRTC 1v1 语音/视频通话页。
/// - 主叫：REST 建单 → WS call:invite → 等 accept → offer/answer
/// - 被叫：WS call:invite 唤起 → 接听 → call:accept → 等 offer → answer
/// - 前后摄像头切换（RTCCameraVideoCapturer.switchCamera，通话不断）
/// - 画面切换（我的摄像头 / 对方画面 大小窗互换）
final class CallViewController: UIViewController {

    // 由 CallCenter / ChatViewController 填充
    var incoming = false
    var callId: Int64 = 0
    var peerId: Int64 = 0
    var peerName = "对方"
    var kind = "audio"
    var convId: Int64 = 0

    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        let encoder = RTCDefaultVideoEncoderFactory()
        let decoder = RTCDefaultVideoDecoderFactory()
        return RTCPeerConnectionFactory(encoderFactory: encoder, decoderFactory: decoder)
    }()

    private var peerConnection: RTCPeerConnection?
    private var videoCapturer: RTCCameraVideoCapturer?
    private var localVideoTrack: RTCVideoTrack?
    private var remoteVideoTrack: RTCVideoTrack?
    private var audioTrack: RTCAudioTrack?
    private var pendingCandidates: [RTCIceCandidate] = []

    private let remoteView = RTCMTLVideoView(frame: .zero)
    private let localView = RTCMTLVideoView(frame: .zero)
    private let nameLabel = makeLabel("", size: 24, color: .white, weight: .bold)
    private let statusLabel = makeLabel("正在连接…", size: 14, color: UIColor(white: 0.75, alpha: 1))
    private let timerLabel = makeLabel("", size: 14, color: UIColor(white: 0.75, alpha: 1))
    private let muteButton = UIButton(type: .system)
    private let flipButton = UIButton(type: .system)
    private let cameraButton = UIButton(type: .system)
    private let swapButton = UIButton(type: .system)
    private let hangupButton = UIButton(type: .system)
    private let acceptButton = UIButton(type: .system)
    private let rejectButton = UIButton(type: .system)
    private let incomingRow = UIStackView()
    private let actionRow = UIStackView()

    private var accepted = false
    private var connected = false
    private var finished = false
    private var isFront = true
    private var muted = false
    private var cameraOn = true
    private var swapped = false
    private var startedAt: TimeInterval = 0
    private var timer: Timer?
    private var missedWork: DispatchWorkItem?

    private var isVideo: Bool { kind == "video" }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.055, green: 0.067, blue: 0.086, alpha: 1)
        nameLabel.text = peerName
        buildUI()
        configureAudioSession()
        AppState.shared.callCenter.activeCall = self
        if incoming {
            showIncomingUI()
        } else {
            startOutgoing()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutVideoViews()
    }

    deinit {
        timer?.invalidate()
        if AppState.shared.callCenter.activeCall === self {
            AppState.shared.callCenter.activeCall = nil
        }
    }

    // MARK: - UI

    private func buildUI() {
        remoteView.backgroundColor = UIColor(white: 0.08, alpha: 1)
        remoteView.videoContentMode = .scaleAspectFill
        view.addSubview(remoteView)

        localView.backgroundColor = .black
        localView.videoContentMode = .scaleAspectFill
        localView.layer.cornerRadius = 12
        localView.layer.masksToBounds = true
        localView.isHidden = !isVideo
        view.addSubview(localView)

        nameLabel.textAlignment = .center
        statusLabel.textAlignment = .center
        timerLabel.textAlignment = .center
        timerLabel.isHidden = true
        let info = UIStackView(arrangedSubviews: [nameLabel, statusLabel, timerLabel])
        info.axis = .vertical
        info.spacing = 6
        info.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(info)
        NSLayoutConstraint.activate([
            info.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 56),
            info.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            info.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24)
        ])

        configure(button: muteButton, icon: "mic", background: UIColor(white: 0.16, alpha: 1), size: 52)
        muteButton.addTarget(self, action: #selector(toggleMute), for: .touchUpInside)
        configure(button: flipButton, icon: "arrow.triangle.2.circlepath.camera", background: UIColor(white: 0.16, alpha: 1), size: 52)
        flipButton.addTarget(self, action: #selector(switchCamera), for: .touchUpInside)
        configure(button: cameraButton, icon: "video", background: UIColor(white: 0.16, alpha: 1), size: 52)
        cameraButton.addTarget(self, action: #selector(toggleCamera), for: .touchUpInside)
        configure(button: swapButton, icon: "arrow.left.arrow.right", background: UIColor(white: 0.16, alpha: 1), size: 52)
        swapButton.addTarget(self, action: #selector(toggleSwap), for: .touchUpInside)
        configure(button: hangupButton, icon: "phone.down.fill", background: UIColor(red: 0.9, green: 0.28, blue: 0.3, alpha: 1), size: 52)
        hangupButton.addTarget(self, action: #selector(hangupTapped), for: .touchUpInside)

        if !isVideo {
            flipButton.isHidden = true
            cameraButton.isHidden = true
            swapButton.isHidden = true
        }
        actionRow.addArrangedSubview(muteButton)
        actionRow.addArrangedSubview(flipButton)
        actionRow.addArrangedSubview(cameraButton)
        actionRow.addArrangedSubview(swapButton)
        actionRow.addArrangedSubview(hangupButton)
        actionRow.axis = .horizontal
        actionRow.spacing = 18
        actionRow.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(actionRow)
        NSLayoutConstraint.activate([
            actionRow.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            actionRow.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -28)
        ])

        configure(button: rejectButton, icon: "phone.down.fill", background: UIColor(red: 0.9, green: 0.28, blue: 0.3, alpha: 1), size: 64)
        rejectButton.addTarget(self, action: #selector(rejectTapped), for: .touchUpInside)
        configure(button: acceptButton, icon: "phone.fill", background: UIColor(red: 0.17, green: 0.75, blue: 0.42, alpha: 1), size: 64)
        acceptButton.addTarget(self, action: #selector(acceptTapped), for: .touchUpInside)
        incomingRow.addArrangedSubview(rejectButton)
        incomingRow.addArrangedSubview(acceptButton)
        incomingRow.axis = .horizontal
        incomingRow.spacing = 48
        incomingRow.translatesAutoresizingMaskIntoConstraints = false
        incomingRow.isHidden = true
        view.addSubview(incomingRow)
        NSLayoutConstraint.activate([
            incomingRow.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            incomingRow.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -56)
        ])
    }

    private func configure(button: UIButton, icon: String, background: UIColor, size: CGFloat) {
        button.translatesAutoresizingMaskIntoConstraints = false
        button.backgroundColor = background
        button.tintColor = .white
        button.setImage(UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)), for: .normal)
        button.layer.cornerRadius = size / 2
        button.widthAnchor.constraint(equalToConstant: size).isActive = true
        button.heightAnchor.constraint(equalToConstant: size).isActive = true
    }

    private func layoutVideoViews() {
        guard !isVideo else {
            let bounds = view.bounds
            let pipWidth: CGFloat = 110
            let pipHeight: CGFloat = 150
            let margin: CGFloat = 14
            let top = view.safeAreaInsets.top + 12
            if swapped {
                localView.frame = view.bounds
                remoteView.frame = CGRect(x: bounds.width - pipWidth - margin, y: top, width: pipWidth, height: pipHeight)
                localView.layer.cornerRadius = 0
                remoteView.layer.cornerRadius = 12
                remoteView.layer.masksToBounds = true
            } else {
                remoteView.frame = view.bounds
                localView.frame = CGRect(x: bounds.width - pipWidth - margin, y: top, width: pipWidth, height: pipHeight)
                remoteView.layer.cornerRadius = 0
                localView.layer.cornerRadius = 12
            }
            return
        }
        remoteView.frame = .zero
        localView.frame = .zero
    }

    private func showIncomingUI() {
        statusLabel.text = isVideo ? "邀请你视频通话" : "邀请你语音通话"
        actionRow.isHidden = true
        incomingRow.isHidden = false
        missedWork = DispatchWorkItem { [weak self] in
            guard let self = self, !self.finished, !self.accepted else { return }
            self.sendSignal("call:reject", extra: nil)
            self.finish(notifyPeer: false, message: "来电已超时")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 45, execute: missedWork!)
    }

    private func startOutgoing() {
        statusLabel.text = "等待对方接听…"
        incomingRow.isHidden = true
        actionRow.isHidden = false
        Task {
            do {
                let id = try await AppState.shared.api.createCall(toId: peerId, kind: kind, convId: convId)
                await MainActor.run {
                    guard !self.finished else { return }
                    self.callId = id
                    if id <= 0 {
                        self.finish(notifyPeer: false, message: "发起通话失败")
                        return
                    }
                    self.sendSignal("call:invite", extra: nil)
                    self.scheduleMissed()
                }
            } catch {
                await MainActor.run { self.finish(notifyPeer: false, message: error.localizedDescription) }
            }
        }
    }

    private func scheduleMissed() {
        missedWork = DispatchWorkItem { [weak self] in
            guard let self = self, !self.finished, !self.accepted else { return }
            self.finish(notifyPeer: true, message: "对方暂时没有接听")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 45, execute: missedWork!)
    }

    // MARK: - 信令

    private func sendSignal(_ op: String, extra: [String: Any]?) {
        var payload: [String: Any] = ["op": op, "to": peerId, "callId": callId]
        if op == "call:invite" {
            payload["kind"] = kind
            payload["convId"] = convId
            payload["mode"] = "1v1"
        }
        if let extra = extra {
            for (key, value) in extra { payload[key] = value }
        }
        AppState.shared.ws.send(payload)
    }

    func onWsEvent(_ event: [String: Any]) {
        guard !finished else { return }
        if let id = (event["callId"] as? NSNumber)?.int64Value, id > 0, callId > 0, id != callId { return }
        let op = event["op"] as? String ?? ""
        switch op {
        case "call:accept":
            if !incoming && !accepted {
                accepted = true
                missedWork?.cancel()
                statusLabel.text = "正在连接…"
                ensureEngine { self.createOffer() }
            }
        case "call:offer":
            accepted = true
            missedWork?.cancel()
            statusLabel.text = "正在连接…"
            ensureEngine { self.applyRemoteOffer(event["sdp"] as? [String: Any]) }
        case "call:answer":
            applyRemoteAnswer(event["sdp"] as? [String: Any])
        case "call:ice":
            if let candidate = event["candidate"] as? [String: Any] {
                addIceCandidate(candidate)
            }
        case "call:reject":
            finish(notifyPeer: false, message: "对方拒绝接听")
        case "call:hangup":
            finish(notifyPeer: false, message: "对方已挂断")
        default:
            break
        }
    }

    // MARK: - 引擎

    private func ensureEngine(_ completion: @escaping () -> Void) {
        if peerConnection != nil {
            completion()
            return
        }
        statusLabel.text = "正在连接…"
        Task {
            let servers = (try? await AppState.shared.api.iceServers()) ?? []
            await MainActor.run {
                self.buildPeerConnection(servers: servers)
                completion()
            }
        }
    }

    private func buildPeerConnection(servers: [[String: Any]]) {
        guard peerConnection == nil else { return }
        let config = RTCConfiguration()
        var iceServers: [RTCIceServer] = []
        for server in servers {
            let username = server["username"] as? String
            let credential = server["credential"] as? String
            var urls: [String] = []
            if let list = server["urls"] as? [String] {
                urls = list
            } else if let single = server["urls"] as? String {
                urls = [single]
            }
            if !urls.isEmpty {
                iceServers.append(RTCIceServer(urlStrings: urls, username: username, credential: credential))
            }
        }
        config.iceServers = iceServers
        config.sdpSemantics = .unifiedPlan
        config.continualGatheringPolicy = .gatherContinually
        let constraints = RTCMediaConstraints(
            mandatoryConstraints: nil,
            optionalConstraints: ["DtlsSrtpKeyAgreement": kRTCMediaConstraintsValueTrue])
        let pc = CallViewController.factory.peerConnection(with: config, constraints: constraints, delegate: self)
        peerConnection = pc

        // 音频
        let audioSource = CallViewController.factory.audioSource(
            with: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil))
        let audio = CallViewController.factory.audioTrack(with: audioSource, trackId: "audio0")
        audioTrack = audio
        pc?.add(audio, streamIds: ["stream0"])

        guard isVideo else { return }
        // 视频
        let videoSource = CallViewController.factory.videoSource()
        let capturer = RTCCameraVideoCapturer(delegate: videoSource)
        videoCapturer = capturer
        let video = CallViewController.factory.videoTrack(with: videoSource, trackId: "video0")
        localVideoTrack = video
        pc?.add(video, streamIds: ["stream0"])
        video.add(localView)
        localView.transform = CGAffineTransform(scaleX: -1, y: 1)
        startCapture(front: true)
        remoteVideoTrack = pc?.transceivers.first { $0.mediaType == .video }?.receiver.track as? RTCVideoTrack
        if let remote = remoteVideoTrack {
            remote.add(remoteView)
        }
    }

    private func startCapture(front: Bool) {
        guard let capturer = videoCapturer else { return }
        let devices = RTCCameraVideoCapturer.captureDevices()
        guard let device = devices.first(where: { $0.position == (front ? .front : .back) }) ?? devices.first else {
            statusLabel.text = "未检测到摄像头"
            return
        }
        isFront = front
        let formats = RTCCameraVideoCapturer.supportedFormats(for: device)
            .sorted { CMVideoFormatDescriptionGetDimensions($0.formatDescription).width < CMVideoFormatDescriptionGetDimensions($1.formatDescription).width }
        guard let format = formats.last(where: { CMVideoFormatDescriptionGetDimensions($0.formatDescription).width <= 1280 }) ?? formats.last,
              let fps = format.videoSupportedFrameRateRanges.map({ $0.maxFrameRate }).max() else { return }
        capturer.startCapture(with: device, format: format, fps: Int(min(30, fps)))
        localView.transform = front ? CGAffineTransform(scaleX: -1, y: 1) : .identity
    }

    private func createOffer() {
        guard let pc = peerConnection else { return }
        let constraints = RTCMediaConstraints(
            mandatoryConstraints: [
                kRTCMediaConstraintsOfferToReceiveAudio: kRTCMediaConstraintsValueTrue,
                kRTCMediaConstraintsOfferToReceiveVideo: isVideo ? kRTCMediaConstraintsValueTrue : kRTCMediaConstraintsValueFalse
            ],
            optionalConstraints: nil)
        pc.offer(for: constraints) { [weak self] sdp, _ in
            guard let self = self, let sdp = sdp else { return }
            pc.setLocalDescription(sdp) { _ in
                DispatchQueue.main.async { self.sendSdp(op: "call:offer", type: "offer", sdp: sdp.sdp) }
            }
        }
    }

    private func applyRemoteOffer(_ sdpObj: [String: Any]?) {
        guard let pc = peerConnection, let dict = sdpObj, let sdpString = dict["sdp"] as? String else { return }
        let sdp = RTCSessionDescription(type: .offer, sdp: sdpString)
        pc.setRemoteDescription(sdp) { [weak self] error in
            guard let self = self else { return }
            if error != nil {
                DispatchQueue.main.async { self.finish(notifyPeer: false, message: "接听失败") }
                return
            }
            self.flushPendingCandidates()
            let constraints = RTCMediaConstraints(
                mandatoryConstraints: [
                    kRTCMediaConstraintsOfferToReceiveAudio: kRTCMediaConstraintsValueTrue,
                    kRTCMediaConstraintsOfferToReceiveVideo: self.isVideo ? kRTCMediaConstraintsValueTrue : kRTCMediaConstraintsValueFalse
                ],
                optionalConstraints: nil)
            pc.answer(for: constraints) { answer, _ in
                guard let answer = answer else { return }
                pc.setLocalDescription(answer) { _ in
                    DispatchQueue.main.async { self.sendSdp(op: "call:answer", type: "answer", sdp: answer.sdp) }
                }
            }
        }
    }

    private func applyRemoteAnswer(_ sdpObj: [String: Any]?) {
        guard let pc = peerConnection, let dict = sdpObj, let sdpString = dict["sdp"] as? String else { return }
        let sdp = RTCSessionDescription(type: .answer, sdp: sdpString)
        pc.setRemoteDescription(sdp) { [weak self] _ in
            self?.flushPendingCandidates()
        }
    }

    private func sendSdp(op: String, type: String, sdp: String) {
        sendSignal(op, extra: ["sdp": ["type": type, "sdp": sdp]])
    }

    private func addIceCandidate(_ dict: [String: Any]) {
        let candidate = RTCIceCandidate(
            sdp: dict["candidate"] as? String ?? "",
            sdpMLineIndex: (dict["sdpMLineIndex"] as? NSNumber)?.int32Value ?? 0,
            sdpMid: dict["sdpMid"] as? String)
        if let pc = peerConnection {
            pc.add(candidate, completionHandler: { _ in })
        } else {
            pendingCandidates.append(candidate)
        }
    }

    private func flushPendingCandidates() {
        guard let pc = peerConnection else { return }
        for candidate in pendingCandidates {
            pc.add(candidate, completionHandler: { _ in })
        }
        pendingCandidates.removeAll()
    }

    // MARK: - 控制

    @objc private func toggleMute() {
        muted.toggle()
        audioTrack?.isEnabled = !muted
        muteButton.backgroundColor = muted ? Theme.brand : UIColor(white: 0.16, alpha: 1)
        statusLabel.text = muted ? "已静音" : (connected ? "通话中" : statusLabel.text)
    }

    @objc private func toggleCamera() {
        guard isVideo else { return }
        cameraOn.toggle()
        localVideoTrack?.isEnabled = cameraOn
        cameraButton.backgroundColor = cameraOn ? UIColor(white: 0.16, alpha: 1) : Theme.brand
        cameraButton.setImage(UIImage(systemName: cameraOn ? "video" : "video.slash",
                                     withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)), for: .normal)
    }

    @objc private func switchCamera() {
        guard isVideo, let capturer = videoCapturer else { return }
        isFront.toggle()
        localView.transform = isFront ? CGAffineTransform(scaleX: -1, y: 1) : .identity
        // 用重新绑定采集设备的方式切换前后摄像头，兼容不同 WebRTC 版本
        capturer.stopCapture(completionHandler: nil)
        startCapture(front: isFront)
        statusLabel.text = isFront ? "已切换前置摄像头" : "已切换后置摄像头"
    }

    @objc private func toggleSwap() {
        guard isVideo else { return }
        swapped.toggle()
        layoutVideoViews()
        statusLabel.text = swapped ? "大画面：我的摄像头" : "大画面：对方画面"
    }

    @objc private func hangupTapped() {
        finish(notifyPeer: true, message: nil)
    }

    @objc private func rejectTapped() {
        sendSignal("call:reject", extra: nil)
        finish(notifyPeer: false, message: nil)
    }

    @objc private func acceptTapped() {
        guard !accepted else { return }
        accepted = true
        missedWork?.cancel()
        incomingRow.isHidden = true
        actionRow.isHidden = false
        statusLabel.text = "正在连接…"
        ensureEngine { self.sendSignal("call:accept", extra: nil) }
    }

    private func finish(notifyPeer: Bool, message: String?) {
        guard !finished else { return }
        finished = true
        missedWork?.cancel()
        timer?.invalidate()
        if notifyPeer { sendSignal("call:hangup", extra: nil) }
        if callId > 0 {
            let duration = startedAt > 0 ? Int(Date().timeIntervalSince1970 - startedAt) : 0
            AppState.shared.api.endCall(callId: callId, status: startedAt > 0 ? "answered" : "canceled", durationSec: duration)
        }
        peerConnection?.close()
        peerConnection = nil
        videoCapturer?.stopCapture(completionHandler: nil)
        videoCapturer = nil
        localVideoTrack = nil
        remoteVideoTrack = nil
        audioTrack = nil
        if AppState.shared.callCenter.activeCall === self {
            AppState.shared.callCenter.activeCall = nil
        }
        dismiss(animated: true) {
            if let message = message {
                let alert = UIAlertController(title: "提示", message: message, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "好", style: .default))
                AppState.shared.topViewController()?.present(alert, animated: true)
            }
        }
    }

    private func configureAudioSession() {
        let session = RTCAudioSession.sharedInstance()
        session.lockForConfiguration()
        do {
            try session.setCategory(.playAndRecord)
            try session.setMode(.voiceChat)
            try session.overrideOutputAudioPort(isVideo ? .speaker : .none)
            try session.setActive(true)
        } catch {
            print("audio session error: \(error)")
        }
        session.unlockForConfiguration()
    }

    private func startTimer() {
        startedAt = Date().timeIntervalSince1970
        timerLabel.isHidden = false
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self = self, self.startedAt > 0 else { return }
            self.timerLabel.text = UIUtil.clock(Int(Date().timeIntervalSince1970 - self.startedAt))
        }
    }
}

// MARK: - RTCPeerConnectionDelegate

extension CallViewController: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}

    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        switch newState {
        case .connected, .completed:
            DispatchQueue.main.async {
                guard !self.finished else { return }
                self.connected = true
                self.statusLabel.text = "通话中"
                if self.startedAt == 0 { self.startTimer() }
            }
        case .failed:
            DispatchQueue.main.async { self.statusLabel.text = "连接失败，请重试" }
        default:
            break
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        let extra: [String: Any] = ["candidate": [
            "candidate": candidate.sdp,
            "sdpMid": candidate.sdpMid ?? "",
            "sdpMLineIndex": candidate.sdpMLineIndex
        ]]
        DispatchQueue.main.async { self.sendSignal("call:ice", extra: extra) }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd rtpReceiver: RTCRtpReceiver, streams: [RTCMediaStream]) {
        guard let track = rtpReceiver.track as? RTCVideoTrack else { return }
        remoteVideoTrack = track
        DispatchQueue.main.async {
            track.add(self.remoteView)
        }
    }
}
