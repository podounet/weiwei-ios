import UIKit
import AVFoundation

/// 朋友圈：时间线、文字/图片/视频/位置发布、点赞、评论、删除动态与评论。
final class MomentsViewController: UIViewController {
    private let table = UITableView(frame: .zero, style: .plain)
    private var items: [[String: Any]] = []
    private let refresh = UIRefreshControl()
    private var lastId: Int64 = 0
    private let emptyLabel = makeLabel("朋友圈还是空的，点右上角发表第一条动态", size: 14, color: Theme.sub)
    private var pendingText = ""

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "朋友圈"
        view.backgroundColor = Theme.bg
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "发表", style: .plain,
                                                            target: self, action: #selector(publishTapped))
        table.frame = view.bounds
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.dataSource = self
        table.delegate = self
        table.register(MomentCell.self, forCellReuseIdentifier: MomentCell.reuseId)
        let skeleton = SkeletonView(frame: CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 500))
        table.backgroundView = skeleton
        table.refreshControl = refresh
        refresh.addTarget(self, action: #selector(loadFirst), for: .valueChanged)
        view.addSubview(table)

        emptyLabel.textAlignment = .center
        emptyLabel.frame = CGRect(x: 20, y: 160, width: view.bounds.width - 40, height: 40)
        emptyLabel.autoresizingMask = [.flexibleWidth]
        view.addSubview(emptyLabel)
        loadFirst()
    }

    @objc private func loadFirst() {
        lastId = 0
        load()
    }

    private func load() {
        let start = CFAbsoluteTimeGetCurrent()
        PerfTracer.begin("MomentsLoad")
        Task {
            do {
                let list = try await AppState.shared.api.moments(before: lastId, limit: 20)
                await MainActor.run {
                    if self.lastId == 0 { self.items = list } else { self.items.append(contentsOf: list) }
                    self.lastId = (list.last?["id"] as? NSNumber)?.int64Value ?? 0
                    self.refresh.endRefreshing()
                    self.emptyLabel.isHidden = !self.items.isEmpty
                    if self.lastId == 0 { self.table.backgroundView = nil }
                    self.table.reloadData()
                }
            } catch {
                await MainActor.run { self.refresh.endRefreshing() }
            }
        }
    }

    // MARK: - 发布

    @objc private func publishTapped() {
        let alert = UIAlertController(title: "发表动态", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "这一刻的想法…（可留空）" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "仅文字", style: .default) { [weak self] _ in
            self?.pendingText = alert.textFields?.first?.text ?? ""
            self?.publish(text: alert.textFields?.first?.text ?? "", fileIds: [])
        })
        alert.addAction(UIAlertAction(title: "选图", style: .default) { [weak self] _ in
            self?.pendingText = alert.textFields?.first?.text ?? ""
            self?.pickImage()
        })
        alert.addAction(UIAlertAction(title: "选视频", style: .default) { [weak self] _ in
            self?.pendingText = alert.textFields?.first?.text ?? ""
            self?.pickVideo()
        })
        alert.addAction(UIAlertAction(title: "加位置", style: .default) { [weak self] _ in
            let text = alert.textFields?.first?.text ?? ""
            self?.pickLocation(text: text)
        })
        present(alert, animated: true)
    }

    private func pickImage() {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.delegate = self
        present(picker, animated: true)
    }

    private func pickVideo() {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.mediaTypes = ["public.movie"]
        picker.videoQuality = .typeMedium
        picker.delegate = self
        present(picker, animated: true)
    }

    private func pickLocation(text: String) {
        let alert = UIAlertController(title: "添加位置", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "地点名称，如：上海外滩" }
        alert.addTextField { $0.placeholder = "纬度（可选）"; $0.keyboardType = .decimalPad }
        alert.addTextField { $0.placeholder = "经度（可选）"; $0.keyboardType = .decimalPad }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "发布", style: .default) { [weak self] _ in
            let poi = alert.textFields?[0].text ?? ""
            let lat = Double(alert.textFields?[1].text ?? "")
            let lng = Double(alert.textFields?[2].text ?? "")
            self?.publish(text: text, fileIds: [], videoFileId: nil, lat: lat, lng: lng, poi: poi)
        })
        present(alert, animated: true)
    }

    private func publish(text: String, fileIds: [String], videoFileId: String? = nil,
                         lat: Double? = nil, lng: Double? = nil, poi: String? = nil) {
        Task {
            do {
                _ = try await AppState.shared.api.createMomentAdvanced(
                    text: text, fileIds: fileIds, videoFileId: videoFileId,
                    lat: lat, lng: lng, poi: poi)
                await MainActor.run { self.loadFirst() }
            } catch {
                await MainActor.run { self.showError("发布失败：\(error.localizedDescription)") }
            }
        }
    }

    // MARK: - 删除

    private func confirmDelete(momentId: Int64) {
        let alert = UIAlertController(title: "删除动态", message: "确定删除这条朋友圈吗？", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            Task {
                do {
                    try await AppState.shared.api.deleteMoment(id: momentId)
                    await MainActor.run { self?.loadFirst() }
                } catch {
                    await MainActor.run { self?.showError(error.localizedDescription) }
                }
            }
        })
        present(alert, animated: true)
    }

    private func commentMenu(momentId: Int64, comments: [[String: Any]]) {
        let sheet = UIAlertController(title: "评论", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "写评论", style: .default) { [weak self] _ in
            self?.comment(id: momentId)
        })
        let mine = comments.filter { ($0["user"] as? [String: Any]).flatMap { ($0["id"] as? NSNumber)?.int64Value } == Session.shared.uid }
        if !mine.isEmpty {
            let delete = UIAlertAction(title: "删除我的评论", style: .destructive) { [weak self] _ in
                let list = UIAlertController(title: "选择要删除的评论", message: nil, preferredStyle: .actionSheet)
                for c in mine {
                    let text = c["text"] as? String ?? ""
                    let cid = (c["id"] as? NSNumber)?.int64Value ?? 0
                    list.addAction(UIAlertAction(title: text, style: .destructive) { [weak self] _ in
                        Task {
                            do {
                                try await AppState.shared.api.deleteMomentComment(momentId: momentId, commentId: cid)
                                await MainActor.run { self?.loadFirst() }
                            } catch {
                                await MainActor.run { self?.showError(error.localizedDescription) }
                            }
                        }
                    })
                }
                list.addAction(UIAlertAction(title: "取消", style: .cancel))
                self?.present(list, animated: true)
            }
            sheet.addAction(delete)
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    private func comment(id: Int64) {
        let alert = UIAlertController(title: "评论", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "写评论…" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "发送", style: .default) { [weak self] _ in
            let text = alert.textFields?.first?.text ?? ""
            guard !text.isEmpty else { return }
            Task {
                do {
                    _ = try await AppState.shared.api.commentMoment(id: id, text: text)
                    await MainActor.run { self?.loadFirst() }
                } catch {
                    await MainActor.run { self?.showError(error.localizedDescription) }
                }
            }
        })
        present(alert, animated: true)
    }

    private func showError(_ text: String) {
        let alert = UIAlertController(title: "提示", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}

extension MomentsViewController: UITableViewDataSource, UITableViewDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: MomentCell.reuseId, for: indexPath) as! MomentCell
        cell.bind(items[indexPath.row])
        cell.onAction = { [weak self] action, id, comments, ownerId in
            guard let self = self else { return }
            if action == "like" {
                Task {
                    do {
                        _ = try await AppState.shared.api.likeMoment(id: id)
                        await MainActor.run { self.loadFirst() }
                    } catch { await MainActor.run { self.showError(error.localizedDescription) } }
                }
            } else if action == "comment" {
                self.comment(id: id)
            } else if action == "delete" {
                self.confirmDelete(momentId: id)
            } else if action == "commentMenu" {
                self.commentMenu(momentId: id, comments: comments)
            }
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didEndDisplaying cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        (cell as? MomentCell)?.stopVideo()
    }

    func imagePickerController(_ picker: UIImagePickerController,
                              didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true)
        if let mediaType = info[.mediaType] as? String, mediaType == "public.movie",
           let url = info[.mediaURL] as? URL {
            uploadVideo(url)
            return
        }
        guard let image = info[.originalImage] as? UIImage,
              let data = image.jpegData(compressionQuality: 0.8) else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("moment_\(Int(Date().timeIntervalSince1970)).jpg")
        try? data.write(to: url)
        Task {
            do {
                let up = try await AppState.shared.api.upload(fileURL: url, mime: "image/jpeg")
                let fileId = (up["file"] as? [String: Any])?["id"] as? String ?? ""
                await MainActor.run {
                    self.publish(text: self.pendingText, fileIds: fileId.isEmpty ? [] : [fileId])
                }
            } catch {
                await MainActor.run { self.showError(error.localizedDescription) }
            }
        }
    }

    private func uploadVideo(_ url: URL) {
        convertToMP4(url) { [weak self] output in
            guard let self = self else { return }
            guard let output = output else {
                self.showError("视频转码失败")
                return
            }
            Task {
                do {
                    let up = try await AppState.shared.api.upload(fileURL: output, mime: "video/mp4")
                    let fileId = (up["file"] as? [String: Any])?["id"] as? String ?? ""
                    await MainActor.run {
                        self.publish(text: self.pendingText, fileIds: [], videoFileId: fileId)
                    }
                } catch {
                    await MainActor.run { self.showError("视频上传失败：\(error.localizedDescription)") }
                }
            }
        }
    }

    private func convertToMP4(_ input: URL, completion: @escaping (URL?) -> Void) {
        let asset = AVAsset(url: input)
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("moment_video_\(Int(Date().timeIntervalSince1970)).mp4")
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality) else {
            completion(nil); return
        }
        exporter.outputURL = output
        exporter.outputFileType = .mp4
        exporter.exportAsynchronously {
            DispatchQueue.main.async {
                completion(exporter.status == .completed ? output : nil)
            }
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { picker.dismiss(animated: true) }
}

/// 朋友圈卡片
final class MomentCell: UITableViewCell {
    static let reuseId = "MomentCell"
    var onAction: ((String, Int64, [[String: Any]], Int64) -> Void)?
    private var momentId: Int64 = 0
    private var ownerId: Int64 = 0
    private var comments: [[String: Any]] = []
    private let avatar = UILabel()
    private let nameLabel = makeLabel("", size: 15, color: Theme.text, weight: .semibold)
    private let bodyLabel = makeLabel("", size: 15, color: Theme.text)
    private let imageStack = UIStackView()
    private var imageHeight: NSLayoutConstraint!
    private let videoView = UIView()
    private var videoHeight: NSLayoutConstraint!
    private var player: AVPlayer?
    private let locationLabel = makeLabel("", size: 12, color: Theme.sub)
    private let likeButton = UIButton(type: .system)
    private let timeLabel = makeLabel("", size: 12, color: Theme.sub)
    private let commentLabel = makeLabel("", size: 13, color: Theme.sub)
    private let card = UIView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 12
        card.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(card)
        card.pinEdges(to: contentView, insets: UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10))

        avatar.textAlignment = .center
        avatar.textColor = .white
        avatar.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        avatar.layer.cornerRadius = 20
        avatar.layer.masksToBounds = true
        avatar.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(avatar)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(nameLabel)
        bodyLabel.numberOfLines = 0
        bodyLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(bodyLabel)

        imageStack.axis = .horizontal
        imageStack.spacing = 6
        imageStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(imageStack)
        imageHeight = imageStack.heightAnchor.constraint(equalToConstant: 0)
        imageHeight.isActive = true

        videoView.backgroundColor = .black
        videoView.layer.cornerRadius = 8
        videoView.layer.masksToBounds = true
        videoView.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(videoView)
        videoHeight = videoView.heightAnchor.constraint(equalToConstant: 0)
        videoHeight.isActive = true

        locationLabel.numberOfLines = 1
        locationLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(locationLabel)

        likeButton.setTitle("赞", for: .normal)
        likeButton.setImage(UIImage(systemName: "hand.thumbsup"), for: .normal)
        likeButton.tintColor = Theme.sub
        likeButton.titleLabel?.font = UIFont.systemFont(ofSize: 12)
        likeButton.addTarget(self, action: #selector(likeTapped), for: .touchUpInside)
        likeButton.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(likeButton)
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(timeLabel)

        commentLabel.numberOfLines = 0
        commentLabel.isUserInteractionEnabled = true
        commentLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(commentLabel)
        commentLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(commentTapped)))
        commentLabel.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(commentMenuTapped)))

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(cardLongPressed))
        card.addGestureRecognizer(longPress)

        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            avatar.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            avatar.widthAnchor.constraint(equalToConstant: 40),
            avatar.heightAnchor.constraint(equalToConstant: 40),
            nameLabel.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 10),
            nameLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            nameLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            bodyLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            bodyLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            bodyLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 6),
            imageStack.leadingAnchor.constraint(equalTo: bodyLabel.leadingAnchor),
            imageStack.topAnchor.constraint(equalTo: bodyLabel.bottomAnchor, constant: 6),
            videoView.leadingAnchor.constraint(equalTo: bodyLabel.leadingAnchor),
            videoView.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            videoView.topAnchor.constraint(equalTo: imageStack.bottomAnchor, constant: 6),
            locationLabel.leadingAnchor.constraint(equalTo: bodyLabel.leadingAnchor),
            locationLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            locationLabel.topAnchor.constraint(equalTo: videoView.bottomAnchor, constant: 2),
            likeButton.leadingAnchor.constraint(equalTo: bodyLabel.leadingAnchor),
            likeButton.topAnchor.constraint(equalTo: locationLabel.bottomAnchor, constant: 4),
            timeLabel.centerYAnchor.constraint(equalTo: likeButton.centerYAnchor),
            timeLabel.leadingAnchor.constraint(equalTo: likeButton.trailingAnchor, constant: 10),
            commentLabel.leadingAnchor.constraint(equalTo: bodyLabel.leadingAnchor),
            commentLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            commentLabel.topAnchor.constraint(equalTo: likeButton.bottomAnchor, constant: 4),
            commentLabel.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        videoView.layer.sublayers?.forEach { layer in
            if layer is AVPlayerLayer { layer.frame = videoView.bounds }
        }
    }

    func bind(_ m: [String: Any]) {
        momentId = (m["id"] as? NSNumber)?.int64Value ?? 0
        let user = m["user"] as? [String: Any] ?? [:]
        ownerId = (user["id"] as? NSNumber)?.int64Value ?? 0
        let name = user["nickname"] as? String ?? "用户"
        avatar.text = UIUtil.initial(name)
        avatar.backgroundColor = UIUtil.avatarColor(ownerId)
        nameLabel.text = name
        bodyLabel.text = m["text"] as? String ?? ""
        timeLabel.text = UIUtil.timeText((m["createdAt"] as? NSNumber)?.int64Value ?? 0)

        imageStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let images = m["images"] as? [String] ?? []
        for raw in images.prefix(3) {
            let imageView = UIImageView()
            imageView.backgroundColor = Theme.bg
            imageView.layer.cornerRadius = 8
            imageView.layer.masksToBounds = true
            imageView.contentMode = .scaleAspectFill
            imageView.translatesAutoresizingMaskIntoConstraints = false
            imageView.widthAnchor.constraint(equalToConstant: 86).isActive = true
            imageView.heightAnchor.constraint(equalToConstant: 86).isActive = true
            if let url = URL(string: raw, relativeTo: AppConfig.baseURL) {
                if let cached = ImageLoader.shared.cached(url) {
                    imageView.image = cached
                } else {
                    ImageLoader.shared.load(url) { [weak imageView] img in
                        imageView?.image = img
                    }
                }
            }
            imageStack.addArrangedSubview(imageView)
        }
        imageHeight.constant = images.isEmpty ? 0 : 86

        videoView.subviews.forEach { $0.removeFromSuperview() }
        player?.pause()
        player = nil
        if let videoUrl = m["videoUrl"] as? String, let url = URL(string: videoUrl, relativeTo: AppConfig.baseURL) {
            videoHeight.constant = 180
            let player = AVPlayer(url: url)
            self.player = player
            let layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspect
            videoView.layer.addSublayer(layer)
            layer.frame = videoView.bounds
            videoView.tag = 77
            let play = UIButton(type: .system)
            play.setImage(UIImage(systemName: "play.circle.fill"), for: .normal)
            play.tintColor = .white
            play.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
            play.center = CGPoint(x: videoView.bounds.midX, y: videoView.bounds.midY)
            play.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
            play.addTarget(self, action: #selector(toggleVideo), for: .touchUpInside)
            videoView.addSubview(play)
            player.play()
        } else {
            videoHeight.constant = 0
        }

        let poi = m["poi"] as? String ?? ""
        let lat = (m["lat"] as? NSNumber)?.doubleValue
        let lng = (m["lng"] as? NSNumber)?.doubleValue
        if !poi.isEmpty || (lat != nil && lng != nil) {
            var text = "📍 " + (poi.isEmpty ? "位置" : poi)
            if let lat = lat, let lng = lng { text += String(format: "（%.4f, %.4f）", lat, lng) }
            locationLabel.text = text
        } else {
            locationLabel.text = ""
        }

        let likes = (m["likes"] as? [Any])?.count ?? 0
        likeButton.setTitle(likes > 0 ? "赞 \(likes)" : "赞", for: .normal)

        comments = m["comments"] as? [[String: Any]] ?? []
        let lines = comments.prefix(4).map { c -> String in
            let u = (c["user"] as? [String: Any])?["nickname"] as? String ?? "用户"
            return "\(u)：\(c["text"] as? String ?? "")"
        }
        commentLabel.text = lines.joined(separator: "\n")
    }

    @objc private func likeTapped() { onAction?("like", momentId, comments, ownerId) }
    @objc private func commentTapped() { onAction?("comment", momentId, comments, ownerId) }
    @objc private func commentMenuTapped() { onAction?("commentMenu", momentId, comments, ownerId) }

    @objc private func cardLongPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, ownerId == Session.shared.uid else { return }
        onAction?("delete", momentId, comments, ownerId)
    }

    @objc private func toggleVideo() {
        guard let player = player else { return }
        if player.rate > 0 {
            player.pause()
        } else {
            player.play()
        }
    }

    func stopVideo() {
        player?.pause()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        stopVideo()
        player = nil
    }
}
