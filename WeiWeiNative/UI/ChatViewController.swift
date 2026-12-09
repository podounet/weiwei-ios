import UIKit
import AVFoundation

/// 聊天页：历史消息 + WS 实时消息 + 文字发送 + 发起语音/视频通话
final class ChatViewController: UIViewController, WsListener {
    private let convId: Int64
    private let peerId: Int64
    private let titleText: String

    private let table = UITableView(frame: .zero, style: .plain)
    private let input = UITextField()
    private let sendButton = UIButton(type: .system)

    private var messages: [Message] = []
    private var voicePlayer: AVAudioPlayer?
    private weak var waveCell: MessageCell?
    private let voice = VoiceRecorder()
    private weak var recordButton: UIButton?

    init(convId: Int64, title: String, peerId: Int64) {
        self.convId = convId
        self.titleText = title
        self.peerId = peerId
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        buildUI()
        voice.onFinish = { [weak self] url, duration in
            self?.sendVoice(url: url, duration: duration)
        }
        AppState.shared.ws.addListener(self)
        loadMessages()
    }

    private func buildUI() {
        let topBar = UIView()
        topBar.backgroundColor = Theme.card
        topBar.translatesAutoresizingMaskIntoConstraints = false

        let back = UIButton(type: .system)
        back.setImage(UIImage(systemName: "chevron.left"), for: .normal)
        back.tintColor = Theme.text
        back.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        back.translatesAutoresizingMaskIntoConstraints = false

        let title = makeLabel(titleText, size: 17, color: Theme.text, weight: .semibold)
        title.translatesAutoresizingMaskIntoConstraints = false
        let audio = UIButton(type: .system)
        audio.setImage(UIImage(systemName: "phone"), for: .normal)
        audio.tintColor = Theme.text
        audio.addTarget(self, action: #selector(audioCallTapped), for: .touchUpInside)
        audio.translatesAutoresizingMaskIntoConstraints = false
        let video = UIButton(type: .system)
        video.setImage(UIImage(systemName: "video"), for: .normal)
        video.tintColor = Theme.text
        video.addTarget(self, action: #selector(videoCallTapped), for: .touchUpInside)
        video.translatesAutoresizingMaskIntoConstraints = false
        audio.isHidden = peerId <= 0 && convId <= 0
        video.isHidden = peerId <= 0 && convId <= 0

        topBar.addSubview(back)
        topBar.addSubview(title)
        topBar.addSubview(audio)
        topBar.addSubview(video)
        view.addSubview(topBar)

        table.translatesAutoresizingMaskIntoConstraints = false
        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.dataSource = self
        table.register(MessageCell.self, forCellReuseIdentifier: MessageCell.reuseId)
        table.estimatedRowHeight = 56
        table.rowHeight = UITableView.automaticDimension
        view.addSubview(table)

        let inputBar = UIView()
        inputBar.backgroundColor = Theme.card
        inputBar.translatesAutoresizingMaskIntoConstraints = false
        input.translatesAutoresizingMaskIntoConstraints = false
        input.placeholder = "输入消息…"
        input.backgroundColor = Theme.bg
        input.layer.cornerRadius = 20
        input.font = UIFont.systemFont(ofSize: 16)
        input.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 14, height: 1))
        input.leftViewMode = .always
        sendButton.translatesAutoresizingMaskIntoConstraints = false
        sendButton.setTitle("发送", for: .normal)
        sendButton.setTitleColor(.white, for: .normal)
        sendButton.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        sendButton.backgroundColor = Theme.brand
        sendButton.layer.cornerRadius = 20
        sendButton.addTarget(self, action: #selector(sendTapped), for: .touchUpInside)

        let moreButton = UIButton(type: .system)
        moreButton.setImage(UIImage(systemName: "plus.circle"), for: .normal)
        moreButton.tintColor = Theme.text
        moreButton.addTarget(self, action: #selector(moreTapped), for: .touchUpInside)
        moreButton.translatesAutoresizingMaskIntoConstraints = false

        let recordButton = UIButton(type: .system)
        recordButton.setImage(UIImage(systemName: "mic"), for: .normal)
        recordButton.tintColor = Theme.text
        recordButton.addTarget(self, action: #selector(recordTapped), for: .touchUpInside)
        recordButton.translatesAutoresizingMaskIntoConstraints = false
        self.recordButton = recordButton
        inputBar.addSubview(moreButton)
        inputBar.addSubview(recordButton)
        inputBar.addSubview(input)
        inputBar.addSubview(sendButton)
        view.addSubview(inputBar)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: safe.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 52),
            back.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 8),
            back.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            back.widthAnchor.constraint(equalToConstant: 36),
            title.leadingAnchor.constraint(equalTo: back.trailingAnchor, constant: 6),
            title.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            title.trailingAnchor.constraint(lessThanOrEqualTo: audio.leadingAnchor, constant: -8),
            video.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -14),
            video.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            video.widthAnchor.constraint(equalToConstant: 36),
            audio.trailingAnchor.constraint(equalTo: video.leadingAnchor, constant: -10),
            audio.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            audio.widthAnchor.constraint(equalToConstant: 36),
            table.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: inputBar.topAnchor),
            inputBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            inputBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            inputBar.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            inputBar.heightAnchor.constraint(equalToConstant: 56),
            moreButton.leadingAnchor.constraint(equalTo: inputBar.leadingAnchor, constant: 8),
            moreButton.centerYAnchor.constraint(equalTo: inputBar.centerYAnchor),
            moreButton.widthAnchor.constraint(equalToConstant: 30),
            moreButton.heightAnchor.constraint(equalToConstant: 40),
            recordButton.leadingAnchor.constraint(equalTo: moreButton.trailingAnchor, constant: 4),
            recordButton.centerYAnchor.constraint(equalTo: inputBar.centerYAnchor),
            recordButton.widthAnchor.constraint(equalToConstant: 36),
            recordButton.heightAnchor.constraint(equalToConstant: 40),
            input.leadingAnchor.constraint(equalTo: recordButton.trailingAnchor, constant: 6),
            input.centerYAnchor.constraint(equalTo: inputBar.centerYAnchor),
            input.heightAnchor.constraint(equalToConstant: 40),
            sendButton.leadingAnchor.constraint(equalTo: input.trailingAnchor, constant: 8),
            sendButton.trailingAnchor.constraint(equalTo: inputBar.trailingAnchor, constant: -10),
            sendButton.centerYAnchor.constraint(equalTo: inputBar.centerYAnchor),
            sendButton.widthAnchor.constraint(equalToConstant: 64),
            sendButton.heightAnchor.constraint(equalToConstant: 40)
        ])
    }

    private func loadMessages() {
        Task {
            do {
                let raw = try await AppState.shared.api.messages(convId: convId, limit: 50)
                let uid = Session.shared.uid
                var list = raw.map { Message.make($0) }
                for i in list.indices { list[i].mine = list[i].fromId == uid }
                await MainActor.run {
                    self.messages = list
                    self.table.reloadData()
                    self.scrollToBottom()
                }
            } catch {
                await MainActor.run { self.showError(error.localizedDescription) }
            }
        }
    }

    @objc private func sendTapped() {
        guard let text = input.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
        input.text = ""
        Task {
            do {
                let raw = try await AppState.shared.api.sendText(convId: convId, body: text)
                var message = Message.make(raw)
                message.mine = true
                await MainActor.run {
                    self.messages.append(message)
                    self.table.reloadData()
                    self.scrollToBottom()
                }
            } catch {
                await MainActor.run {
                    self.input.text = text
                    self.showError(error.localizedDescription)
                }
            }
        }
    }

    @objc private func backTapped() {
        navigationController?.popViewController(animated: true)
    }

    @objc private func audioCallTapped() { startCall("audio") }
    @objc private func videoCallTapped() { startCall("video") }

    private func startCall(_ kind: String) {
        if peerId <= 0 && convId > 0 {
            Task {
                do {
                    let detail = try await AppState.shared.api.groupDetail(convId: convId)
                    let members = detail["members"] as? [[String: Any]] ?? []
                    var targets: [(Int64, String)] = []
                    for item in members {
                        let user = item["user"] as? [String: Any] ?? item
                        let uid = (user["id"] as? NSNumber)?.int64Value ?? 0
                        if uid <= 0 || uid == Session.shared.uid { continue }
                        targets.append((uid, user["nickname"] as? String ?? "成员"))
                    }
                    guard let first = targets.first else {
                        await MainActor.run { self.showError("群里没有其他成员") }
                        return
                    }
                    let callId = try await AppState.shared.api.createGroupCall(toId: first.0, kind: kind, convId: self.convId)
                    for (uid, _) in targets {
                        AppState.shared.ws.send([
                            "op": "call:invite", "to": uid, "callId": callId,
                            "kind": kind, "convId": self.convId, "mode": "group", "sfu": true
                        ])
                    }
                    await MainActor.run {
                        let vc = GroupCallViewController(convId: self.convId, title: self.titleText,
                                                         kind: kind, callId: callId)
                        vc.modalPresentationStyle = .fullScreen
                        self.present(vc, animated: true)
                    }
                } catch {
                    await MainActor.run {
                        let vc = GroupCallViewController(convId: self.convId, title: self.titleText, kind: kind)
                        vc.modalPresentationStyle = .fullScreen
                        self.present(vc, animated: true)
                    }
                }
            }
            return
        }
        guard peerId > 0 else { return }
        let call = CallViewController()
        call.incoming = false
        call.peerId = peerId
        call.peerName = titleText
        call.kind = kind
        call.convId = convId
        call.modalPresentationStyle = .fullScreen
        AppState.shared.callCenter.activeCall = call
        present(call, animated: true)
    }

    private func scrollToBottom() {
        guard !messages.isEmpty else { return }
        table.scrollToRow(at: IndexPath(row: messages.count - 1, section: 0), at: .bottom, animated: false)
    }

    private func showError(_ text: String) {
        let alert = UIAlertController(title: "提示", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }

    func onWsEvent(_ event: [String: Any]) {
        guard (event["op"] as? String) == "msg", let raw = event["msg"] as? [String: Any] else { return }
        var message = Message.make(raw)
        guard message.convId == convId else { return }
        message.mine = message.fromId == Session.shared.uid
        messages.append(message)
        table.reloadData()
        scrollToBottom()
    }

    private func playVoice(_ message: Message) {
        guard !message.fileUrl.isEmpty, let url = URL(string: message.fileUrl, relativeTo: AppConfig.baseURL) else {
            showError("语音地址无效")
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            voicePlayer?.stop()
            waveCell?.stopVoiceWave()
            waveCell = table.cellForRow(at: IndexPath(row: messages.firstIndex(where: { $0.id == message.id }) ?? 0, section: 0)) as? MessageCell
            waveCell?.startVoiceWave(duration: message.duration)
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            voicePlayer = player
            player.prepareToPlay()
            player.play()
        } catch {
            showError("播放失败：\(error.localizedDescription)")
        }
    }

    private func showVoiceMenu(_ message: Message) {
        let sheet = UIAlertController(title: "语音消息", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "播放", style: .default) { [weak self] _ in
            self?.playVoice(message)
        })
        sheet.addAction(UIAlertAction(title: "转文字", style: .default) { [weak self] _ in
            self?.transcribe(message)
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    private func transcribe(_ message: Message) {
        guard !message.fileId.isEmpty else {
            showError("语音文件不存在")
            return
        }
        let tip = UIAlertController(title: "语音转文字", message: "正在识别…", preferredStyle: .alert)
        present(tip, animated: true)
        Task {
            do {
                let r = try await AppState.shared.api.asr(fileId: message.fileId)
                let text = (r["text"] as? String) ?? "未识别到内容"
                await MainActor.run {
                    tip.dismiss(animated: true) {
                        let box = UIAlertController(title: "语音转文字", message: text, preferredStyle: .alert)
                        box.addAction(UIAlertAction(title: "复制", style: .default) { _ in
                            UIPasteboard.general.string = text
                        })
                        box.addAction(UIAlertAction(title: "关闭", style: .cancel))
                        self.present(box, animated: true)
                    }
                }
            } catch {
                await MainActor.run {
                    tip.dismiss(animated: true) { self.showError("识别失败：\(error.localizedDescription)") }
                }
            }
        }
    }

    @objc private func moreTapped() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "发送图片", style: .default) { [weak self] _ in
            self?.pickMedia(image: true)
        })
        sheet.addAction(UIAlertAction(title: "发送视频", style: .default) { [weak self] _ in
            self?.pickMedia(image: false)
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    private func pickMedia(image: Bool) {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        if !image { picker.mediaTypes = ["public.movie"]; picker.videoQuality = .typeMedium }
        picker.delegate = self
        present(picker, animated: true)
    }

    private func sendImageMedia(_ image: UIImage) {
        guard let data = image.jpegData(compressionQuality: 0.85) else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("chat_\(Int(Date().timeIntervalSince1970)).jpg")
        try? data.write(to: url)
        Task {
            do {
                let up = try await AppState.shared.api.upload(fileURL: url, mime: "image/jpeg")
                guard let file = up["file"] as? [String: Any] else { return }
                _ = try await AppState.shared.api.sendImage(
                    convId: convId, fileId: file["id"] as? String ?? "",
                    name: file["name"] as? String ?? "image.jpg",
                    size: (file["size"] as? NSNumber)?.int64Value ?? 0,
                    mime: file["mime"] as? String ?? "image/jpeg")
                await MainActor.run { self.loadMessages() }
            } catch {
                await MainActor.run { self.showError("图片发送失败：\(error.localizedDescription)") }
            }
        }
    }

    private func sendVideoMedia(_ url: URL) {
        Task {
            do {
                let mp4 = await self.convertMP4(url)
                let target = mp4 ?? url
                let up = try await AppState.shared.api.upload(fileURL: target, mime: "video/mp4")
                guard let file = up["file"] as? [String: Any] else { return }
                _ = try await AppState.shared.api.sendVideo(
                    convId: convId, fileId: file["id"] as? String ?? "",
                    name: file["name"] as? String ?? "video.mp4",
                    size: (file["size"] as? NSNumber)?.int64Value ?? 0,
                    mime: file["mime"] as? String ?? "video/mp4", duration: 0)
                await MainActor.run { self.loadMessages() }
            } catch {
                await MainActor.run { self.showError("视频发送失败：\(error.localizedDescription)") }
            }
        }
    }

    private func convertMP4(_ input: URL) async -> URL? {
        await withCheckedContinuation { cont in
            let asset = AVAsset(url: input)
            guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality) else {
                cont.resume(returning: nil); return
            }
            let out = FileManager.default.temporaryDirectory
                .appendingPathComponent("chat_video_\(Int(Date().timeIntervalSince1970)).mp4")
            exporter.outputURL = out
            exporter.outputFileType = .mp4
            exporter.exportAsynchronously { cont.resume(returning: exporter.status == .completed ? out : nil) }
        }
    }

    private func openMedia(_ message: Message) {
        if message.type == "video" {
            let videos = messages.filter { $0.type == "video" && !$0.fileUrl.isEmpty }
            let urls = videos.map { $0.fileUrl }
            let idx = videos.firstIndex(where: { $0.id == message.id }) ?? 0
            let vc = VideoPlayerViewController(urls: urls, index: idx, title: titleText)
            present(vc, animated: true)
        } else {
            let images = messages.filter { ($0.type == "image" || $0.type == "sticker") && !$0.fileUrl.isEmpty }
            let urls = images.map { $0.fileUrl }
            let idx = images.firstIndex(where: { $0.id == message.id }) ?? 0
            let vc = ImageGalleryViewController(urls: urls.isEmpty ? [message.fileUrl] : urls,
                                                index: urls.isEmpty ? 0 : idx)
            present(vc, animated: true)
        }
    }

    @objc private func dismissPreview() {
        presentedViewController?.dismiss(animated: true)
    }

    @objc private func recordTapped() {
        if voice.isRecording {
            voice.stop(send: true)
        } else {
            voice.start(in: self)
        }
    }

    private func sendVoice(url: URL, duration: Int) {
        Task {
            do {
                let up = try await AppState.shared.api.upload(fileURL: url, mime: "audio/mp4")
                guard let file = up["file"] as? [String: Any] else { return }
                let fileId = file["id"] as? String ?? ""
                let name = file["name"] as? String ?? url.lastPathComponent
                let size = (file["size"] as? NSNumber)?.int64Value ?? 0
                let mime = file["mime"] as? String ?? "audio/mp4"
                _ = try await AppState.shared.api.sendVoice(convId: convId, fileId: fileId,
                                                            name: name, size: size, mime: mime,
                                                            duration: duration)
                try? FileManager.default.removeItem(at: url)
                loadMessages()
            } catch {
                showError("语音发送失败：\(error.localizedDescription)")
            }
        }
    }

    deinit {
        AppState.shared.ws.removeListener(self)
    }
}

extension ChatViewController: UITableViewDataSource {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        messages.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: MessageCell.reuseId, for: indexPath) as! MessageCell
        let message = messages[indexPath.row]
        cell.onMediaTap = { [weak self] msg in self?.openMedia(msg) }
        cell.onVoiceTap = { [weak self] msg in self?.playVoice(msg) }
        cell.onVoiceLongPress = { [weak self] msg in self?.showVoiceMenu(msg) }
        let showsAvatar = indexPath.row == 0 || messages[indexPath.row - 1].fromId != message.fromId
        cell.bind(message, showsAvatar: showsAvatar)
        return cell
    }
}

extension ChatViewController: AVAudioPlayerDelegate {
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        waveCell?.stopVoiceWave()
    }
}

extension ChatViewController: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    func imagePickerController(_ picker: UIImagePickerController,
                              didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true)
        if let mediaType = info[.mediaType] as? String, mediaType == "public.movie",
           let url = info[.mediaURL] as? URL {
            sendVideoMedia(url)
            return
        }
        if let image = info[.originalImage] as? UIImage {
            sendImageMedia(image)
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { picker.dismiss(animated: true) }
}
