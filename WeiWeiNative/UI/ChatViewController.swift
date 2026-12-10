import UIKit
import AVFoundation
import UniformTypeIdentifiers

/// 聊天页：历史消息 + WS 实时消息 + 文字发送 + 发起语音/视频通话
final class ChatViewController: UIViewController, WsListener {
    private let convId: Int64
    private let peerId: Int64
    private let titleText: String

    private let table = UITableView(frame: .zero, style: .plain)
    private let input = UITextField()
    private let sendButton = UIButton(type: .system)

    private var messages: [Message] = []
    private var convReads: [[String: Any]] = []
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
        view.backgroundColor = Theme.chatBg
        buildUI()
        voice.onFinish = { [weak self] url, duration in
            self?.sendVoice(url: url, duration: duration)
        }
        AppState.shared.ws.addListener(self)
        loadMessages()
    }

    private func buildUI() {
        view.backgroundColor = Theme.chatBg

        // 顶部栏（对齐 Android：返回 / 标题 / 未读 / 搜索 / 语音通话 / 视频通话）
        let topBar = UIView()
        topBar.backgroundColor = Theme.header
        topBar.translatesAutoresizingMaskIntoConstraints = false

        let back = UIButton(type: .system)
        back.setImage(UIImage(systemName: "chevron.left"), for: .normal)
        back.tintColor = Theme.text
        back.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        back.translatesAutoresizingMaskIntoConstraints = false

        let title = makeLabel(titleText, size: 17, color: Theme.text, weight: .bold)
        title.translatesAutoresizingMaskIntoConstraints = false

        let readStatus = makeLabel("未读", size: 11, color: Theme.sub)
        readStatus.translatesAutoresizingMaskIntoConstraints = false
        readStatus.isHidden = peerId <= 0

        let search = iconButton("magnifyingglass", #selector(searchChatTapped))
        let audio = iconButton("phone", #selector(audioCallTapped))
        let video = iconButton("video", #selector(videoCallTapped))
        topBar.addSubview(back)
        topBar.addSubview(title)
        topBar.addSubview(readStatus)
        topBar.addSubview(search)
        topBar.addSubview(audio)
        topBar.addSubview(video)
        view.addSubview(topBar)

        let topLine = UIView()
        topLine.backgroundColor = Theme.line
        topLine.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topLine)

        table.translatesAutoresizingMaskIntoConstraints = false
        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.dataSource = self
        table.register(MessageCell.self, forCellReuseIdentifier: MessageCell.reuseId)
        table.estimatedRowHeight = 56
        table.rowHeight = UITableView.automaticDimension
        table.contentInset = UIEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        view.addSubview(table)

        // 底部输入栏（对齐 Android：图片 / 文件 / 日程 / 更多 / 语音 / 输入框 / 发送）
        let inputBar = UIView()
        inputBar.backgroundColor = Theme.header
        inputBar.translatesAutoresizingMaskIntoConstraints = false

        let imageBtn = toolButton("photo", #selector(imageTapped))
        let fileBtn = toolButton("folder", #selector(fileTapped))
        let calendarBtn = toolButton("calendar", #selector(calendarTapped))
        let moreButton = toolButton("plus.circle", #selector(moreTapped))
        let recordButton = toolButton("mic", #selector(recordTapped))
        self.recordButton = recordButton

        input.translatesAutoresizingMaskIntoConstraints = false
        input.placeholder = "输入消息…"
        input.backgroundColor = Theme.pageBg
        input.layer.cornerRadius = 19
        input.font = UIFont.systemFont(ofSize: 16)
        input.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 14, height: 1))
        input.leftViewMode = .always

        sendButton.translatesAutoresizingMaskIntoConstraints = false
        sendButton.setImage(UIImage(systemName: "paperplane.fill"), for: .normal)
        sendButton.tintColor = .white
        sendButton.backgroundColor = Theme.brand
        sendButton.layer.cornerRadius = 19
        sendButton.addTarget(self, action: #selector(sendTapped), for: .touchUpInside)

        for button in [imageBtn, fileBtn, calendarBtn, moreButton, recordButton] {
            inputBar.addSubview(button)
        }
        inputBar.addSubview(input)
        inputBar.addSubview(sendButton)
        view.addSubview(inputBar)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: safe.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 56),
            back.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 4),
            back.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            back.widthAnchor.constraint(equalToConstant: 40),
            back.heightAnchor.constraint(equalToConstant: 44),
            title.leadingAnchor.constraint(equalTo: back.trailingAnchor, constant: 4),
            title.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            readStatus.leadingAnchor.constraint(equalTo: title.trailingAnchor, constant: 8),
            readStatus.centerYAnchor.constraint(equalTo: topBar.centerYAnchor, constant: 2),
            title.trailingAnchor.constraint(lessThanOrEqualTo: readStatus.leadingAnchor, constant: -4),
            video.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -4),
            video.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            video.widthAnchor.constraint(equalToConstant: 40),
            audio.trailingAnchor.constraint(equalTo: video.leadingAnchor, constant: -2),
            audio.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            audio.widthAnchor.constraint(equalToConstant: 40),
            search.trailingAnchor.constraint(equalTo: audio.leadingAnchor, constant: -2),
            search.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            search.widthAnchor.constraint(equalToConstant: 40),
            search.leadingAnchor.constraint(greaterThanOrEqualTo: readStatus.trailingAnchor, constant: 2),
            topLine.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            topLine.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topLine.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topLine.heightAnchor.constraint(equalToConstant: 0.5),
            table.topAnchor.constraint(equalTo: topLine.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: inputBar.topAnchor),
            inputBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            inputBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            inputBar.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            inputBar.heightAnchor.constraint(equalToConstant: 54),
            imageBtn.leadingAnchor.constraint(equalTo: inputBar.leadingAnchor, constant: 6),
            imageBtn.centerYAnchor.constraint(equalTo: inputBar.centerYAnchor),
            imageBtn.widthAnchor.constraint(equalToConstant: 30),
            imageBtn.heightAnchor.constraint(equalToConstant: 40),
            fileBtn.leadingAnchor.constraint(equalTo: imageBtn.trailingAnchor, constant: 2),
            fileBtn.centerYAnchor.constraint(equalTo: inputBar.centerYAnchor),
            fileBtn.widthAnchor.constraint(equalToConstant: 30),
            fileBtn.heightAnchor.constraint(equalToConstant: 40),
            calendarBtn.leadingAnchor.constraint(equalTo: fileBtn.trailingAnchor, constant: 2),
            calendarBtn.centerYAnchor.constraint(equalTo: inputBar.centerYAnchor),
            calendarBtn.widthAnchor.constraint(equalToConstant: 30),
            calendarBtn.heightAnchor.constraint(equalToConstant: 40),
            moreButton.leadingAnchor.constraint(equalTo: calendarBtn.trailingAnchor, constant: 2),
            moreButton.centerYAnchor.constraint(equalTo: inputBar.centerYAnchor),
            moreButton.widthAnchor.constraint(equalToConstant: 30),
            moreButton.heightAnchor.constraint(equalToConstant: 40),
            recordButton.leadingAnchor.constraint(equalTo: moreButton.trailingAnchor, constant: 2),
            recordButton.centerYAnchor.constraint(equalTo: inputBar.centerYAnchor),
            recordButton.widthAnchor.constraint(equalToConstant: 30),
            recordButton.heightAnchor.constraint(equalToConstant: 40),
            input.leadingAnchor.constraint(equalTo: recordButton.trailingAnchor, constant: 4),
            input.centerYAnchor.constraint(equalTo: inputBar.centerYAnchor),
            input.heightAnchor.constraint(equalToConstant: 38),
            sendButton.leadingAnchor.constraint(equalTo: input.trailingAnchor, constant: 6),
            sendButton.trailingAnchor.constraint(equalTo: inputBar.trailingAnchor, constant: -8),
            sendButton.centerYAnchor.constraint(equalTo: inputBar.centerYAnchor),
            sendButton.widthAnchor.constraint(equalToConstant: 38),
            sendButton.heightAnchor.constraint(equalToConstant: 38)
        ])
    }

    private func iconButton(_ symbol: String, _ action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: symbol), for: .normal)
        button.tintColor = Theme.text
        button.addTarget(self, action: action, for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }

    private func toolButton(_ symbol: String, _ action: Selector) -> UIButton {
        let button = iconButton(symbol, action)
        button.tintColor = Theme.text
        return button
    }

    @objc private func imageTapped() {
        pickMedia(image: true)
    }

    @objc private func fileTapped() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data, .item], asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        present(picker, animated: true)
    }

    @objc private func calendarTapped() {
        let alert = UIAlertController(title: "发送日程", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "日程内容，如：周五 15:00 评审" }
        alert.addAction(UIAlertAction(title: "发送", style: .default) { _ in
            let text = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !text.isEmpty else { return }
            let body = "📅 " + text
            Task {
                do {
                    _ = try await AppState.shared.api.sendText(convId: self.convId, body: body)
                    await MainActor.run { self.loadMessages() }
                } catch {
                    await MainActor.run { self.showError("日程发送失败：\(error.localizedDescription)") }
                }
            }
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    @objc private func searchChatTapped() {
        let alert = UIAlertController(title: "搜索聊天记录", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "输入关键词" }
        alert.addAction(UIAlertAction(title: "搜索", style: .default) { _ in
            let keyword = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !keyword.isEmpty else { return }
            if let index = self.messages.firstIndex(where: { $0.body.contains(keyword) }) {
                self.table.scrollToRow(at: IndexPath(row: index, section: 0), at: .middle, animated: true)
            } else {
                self.showError("没有找到包含「\(keyword)」的消息")
            }
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    private func sendFileMessage(url: URL, name: String) {
        Task {
            do {
                let mime = "application/octet-stream"
                let up = try await AppState.shared.api.upload(fileURL: url, mime: mime)
                guard let file = up["file"] as? [String: Any] else { return }
                let fileId = file["id"] as? String ?? ""
                let size = (file["size"] as? NSNumber)?.int64Value ?? 0
                let extra: [String: Any] = [
                    "fileId": fileId, "name": name, "size": size, "mime": mime
                ]
                _ = try await AppState.shared.api.sendMessage(convId: convId, type: "file",
                                                              body: name, extra: extra)
                await MainActor.run { self.loadMessages() }
            } catch {
                await MainActor.run { self.showError("文件发送失败：\(error.localizedDescription)") }
            }
        }
    }

    private func loadMessages() {
        let start = CFAbsoluteTimeGetCurrent()
        PerfTracer.begin("ChatLoad")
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
                    self.loadReads()
                    Task { try? await AppState.shared.api.markRead(convId: self.convId) }
                    PerfTracer.end("ChatLoad")
                    PerfTracer.recordChatLoad((CFAbsoluteTimeGetCurrent() - start) * 1000)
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
        let previousCount = messages.count
        messages.append(message)
        if previousCount > 0, table.numberOfRows(inSection: 0) == previousCount {
            table.insertRows(at: [IndexPath(row: previousCount - 1, section: 0)], with: .none)
        } else {
            table.reloadData()
        }
        scrollToBottom()
        loadReads()
    }

    private func loadReads() {
        Task {
            do {
                let reads = try await AppState.shared.api.convReads(convId: convId)
                await MainActor.run {
                    self.convReads = reads
                    for cell in self.table.visibleCells {
                        guard let msgCell = cell as? MessageCell,
                              let indexPath = self.table.indexPath(for: cell),
                              indexPath.row < self.messages.count else { continue }
                        let message = self.messages[indexPath.row]
                        msgCell.updateReadText(self.readText(for: message), mine: message.mine)
                    }
                }
            } catch { }
        }
    }

    private func readText(for message: Message) -> String {
        guard message.mine else { return "" }
        let count = convReads.filter { item in
            ((item["lastReadSeq"] as? NSNumber)?.int64Value ?? -1) >= message.seq
        }.count
        let total = convReads.count
        if total > 1 {
            return count > 0 ? "已读 \(count)/\(total)" : "未读"
        }
        return count > 0 ? "已读" : "未读"
    }

    private func openPacket(_ message: Message) {
        guard message.packetId > 0 else {
            showError("红包信息缺失")
            return
        }
        let pid = message.packetId
        Task {
            do {
                let r = try await AppState.shared.api.redPacket(id: pid)
                let info = (r["packet"] as? [String: Any]) ?? r
                await MainActor.run {
                    let greeting = info["greeting"] as? String ?? "恭喜发财"
                    let grabbed = (info["grabbed"] as? Bool) ?? false
                    let amount = (info["amountFen"] as? NSNumber)?.int64Value ?? 0
                    let title = grabbed ? String(format: "已领取 %.2f USDT", Double(amount) / 100.0) : greeting
                    let alert = UIAlertController(title: "🧧 红包", message: title, preferredStyle: .alert)
                    if !grabbed {
                        alert.addAction(UIAlertAction(title: "开红包", style: .default) { _ in
                            Task {
                                do {
                                    let g = try await AppState.shared.api.grabRedPacket(id: pid)
                                    let fen = (g["amountFen"] as? NSNumber)?.int64Value ?? 0
                                    await MainActor.run {
                                        self.showError(String(format: "领取成功：%.2f USDT", Double(fen) / 100.0))
                                        self.loadMessages()
                                    }
                                } catch { await MainActor.run { self.showError("领取失败") } }
                            }
                        })
                    }
                    alert.addAction(UIAlertAction(title: "关闭", style: .cancel))
                    self.present(alert, animated: true)
                }
            } catch {
                await MainActor.run { self.showError("红包已过期或不存在") }
            }
        }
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
        sheet.addAction(UIAlertAction(title: "群二维码", style: .default) { [weak self] _ in
            self?.showGroupQr()
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    private func showGroupQr() {
        guard convId > 0 else { return }
        Task {
            do {
                let r = try await AppState.shared.api.groupQr(convId: convId)
                var text = r["url"] as? String ?? ""
                if text.isEmpty, let token = r["token"] as? String {
                    text = "https://www.wivcc.xyz/join/\(convId)?t=\(token)"
                }
                await MainActor.run {
                    guard !text.isEmpty else { self.showError("群二维码生成失败"); return }
                    let alert = UIAlertController(title: "群二维码", message: text, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "复制链接", style: .default) { _ in
                        UIPasteboard.general.string = text
                        self.showError("群链接已复制")
                    })
                    alert.addAction(UIAlertAction(title: "关闭", style: .cancel))
                    self.present(alert, animated: true)
                }
            } catch {
                await MainActor.run { self.showError("群二维码生成失败：\(error.localizedDescription)") }
            }
        }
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
        cell.onPacketTap = { [weak self] msg in self?.openPacket(msg) }
        cell.readText = readText(for: message)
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


extension ChatViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent.isEmpty ? "文件" : url.lastPathComponent
        if let data = try? Data(contentsOf: url) {
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("chat_file_\(Int(Date().timeIntervalSince1970))_\(name)")
            try? data.write(to: tmp)
            sendFileMessage(url: tmp, name: name)
        }
    }
}
