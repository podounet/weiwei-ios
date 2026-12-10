import UIKit

// MARK: - 会话 Cell

final class ConvCell: UITableViewCell {
    static let reuseId = "ConvCell"

    private let avatar = UILabel()
    private let nameLabel = makeLabel("", size: 16, color: Theme.text, weight: .semibold)
    private let lastLabel = makeLabel("", size: 13, color: Theme.sub)
    private let timeLabel = makeLabel("", size: 11, color: Theme.sub)
    private let badge = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .default
        avatar.textAlignment = .center
        avatar.textColor = .white
        avatar.font = UIFont.systemFont(ofSize: 19, weight: .semibold)
        avatar.layer.cornerRadius = 24
        avatar.layer.masksToBounds = true
        avatar.translatesAutoresizingMaskIntoConstraints = false

        badge.backgroundColor = Theme.badge
        badge.textColor = .white
        badge.font = UIFont.systemFont(ofSize: 10, weight: .semibold)
        badge.textAlignment = .center
        badge.layer.cornerRadius = 9
        badge.layer.masksToBounds = true
        badge.isHidden = true
        badge.translatesAutoresizingMaskIntoConstraints = false

        let textStack = UIStackView(arrangedSubviews: [nameLabel, lastLabel])
        textStack.axis = .vertical
        textStack.spacing = 3
        textStack.translatesAutoresizingMaskIntoConstraints = false
        let rightStack = UIStackView(arrangedSubviews: [timeLabel, badge])
        rightStack.axis = .vertical
        rightStack.spacing = 4
        rightStack.alignment = .trailing
        rightStack.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(avatar)
        contentView.addSubview(textStack)
        contentView.addSubview(rightStack)
        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            avatar.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 48),
            avatar.heightAnchor.constraint(equalToConstant: 48),
            textStack.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 12),
            textStack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            textStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            textStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),
            rightStack.leadingAnchor.constraint(greaterThanOrEqualTo: textStack.trailingAnchor, constant: 8),
            rightStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            rightStack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            badge.widthAnchor.constraint(greaterThanOrEqualToConstant: 18),
            badge.heightAnchor.constraint(equalToConstant: 18)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func bind(_ conv: Conv) {
        avatar.text = UIUtil.initial(conv.name)
        avatar.backgroundColor = UIUtil.avatarColor(conv.id)
        nameLabel.text = conv.name
        lastLabel.text = conv.lastText
        timeLabel.text = UIUtil.timeText(conv.lastAt)
        if conv.unread > 0 {
            badge.isHidden = false
            badge.text = conv.unread > 99 ? "99+" : String(conv.unread)
        } else {
            badge.isHidden = true
            badge.text = nil
        }
    }
}

// MARK: - 联系人 Cell

final class ContactCell: UITableViewCell {
    static let reuseId = "ContactCell"
    private let avatar = UILabel()
    private let nameLabel = makeLabel("", size: 16, color: Theme.text)
    private let subLabel = makeLabel("", size: 12, color: Theme.sub)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        avatar.textAlignment = .center
        avatar.textColor = .white
        avatar.font = UIFont.systemFont(ofSize: 18, weight: .semibold)
        avatar.layer.cornerRadius = 23
        avatar.layer.masksToBounds = true
        avatar.translatesAutoresizingMaskIntoConstraints = false
        let stack = UIStackView(arrangedSubviews: [nameLabel, subLabel])
        stack.axis = .vertical
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(avatar)
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            avatar.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 46),
            avatar.heightAnchor.constraint(equalToConstant: 46),
            stack.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func bind(_ contact: Contact) {
        avatar.text = UIUtil.initial(contact.name)
        avatar.backgroundColor = UIUtil.avatarColor(contact.userId)
        nameLabel.text = contact.name
        subLabel.text = contact.sub
    }
}

// MARK: - 消息 Cell（气泡用不可编辑 UITextView，自动换行）

final class MessageCell: UITableViewCell {
    static let reuseId = "MessageCell"
    var onMediaTap: ((Message) -> Void)?
    var onVoiceTap: ((Message) -> Void)?
    var onVoiceLongPress: ((Message) -> Void)?
    var onPacketTap: ((Message) -> Void)?
    var readText: String = ""
    private var currentMessage: Message?
    private var waveTimer: Timer?
    private var waveFrames: [String] = []
    private var waveIndex = 0
    private let avatar = UILabel()
    private let bubble = UITextView()
    private let mediaView = UIImageView()
    private let playBadge = UIImageView()
    private let readStatus = makeLabel("", size: 10, color: Theme.sub)
    private var imageTask: URLSessionDataTask?
    private var imageURL: URL?

    private var selfTrailing: NSLayoutConstraint!
    private var selfLeadingMin: NSLayoutConstraint!
    private var otherLeading: NSLayoutConstraint!
    private var otherTrailingMax: NSLayoutConstraint!

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        avatar.textAlignment = .center
        avatar.textColor = .white
        avatar.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        avatar.layer.cornerRadius = 18
        avatar.layer.masksToBounds = true
        avatar.translatesAutoresizingMaskIntoConstraints = false

        bubble.isEditable = false
        bubble.isScrollEnabled = false
        bubble.isSelectable = true
        bubble.backgroundColor = Theme.bubbleOther
        bubble.textContainerInset = UIEdgeInsets(top: 8, left: 11, bottom: 8, right: 11)
        bubble.font = UIFont.systemFont(ofSize: 16)
        bubble.textColor = Theme.text
        bubble.layer.cornerRadius = 10
        bubble.layer.masksToBounds = true
        bubble.translatesAutoresizingMaskIntoConstraints = false

        let tap = UITapGestureRecognizer(target: self, action: #selector(bubbleTapped))
        bubble.addGestureRecognizer(tap)
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(bubbleLongPressed(_:)))
        bubble.addGestureRecognizer(longPress)
        mediaView.backgroundColor = Theme.bg
        mediaView.layer.cornerRadius = 10
        mediaView.layer.masksToBounds = true
        mediaView.contentMode = .scaleAspectFill
        mediaView.isUserInteractionEnabled = true
        mediaView.isHidden = true
        mediaView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(mediaView)
        playBadge.image = UIImage(systemName: "play.circle.fill")
        playBadge.tintColor = .white
        playBadge.isHidden = true
        playBadge.translatesAutoresizingMaskIntoConstraints = false
        mediaView.addSubview(playBadge)
        NSLayoutConstraint.activate([
            mediaView.leadingAnchor.constraint(equalTo: bubble.leadingAnchor),
            mediaView.topAnchor.constraint(equalTo: bubble.topAnchor),
            mediaView.widthAnchor.constraint(equalToConstant: 168),
            mediaView.heightAnchor.constraint(equalToConstant: 126),
            playBadge.centerXAnchor.constraint(equalTo: mediaView.centerXAnchor),
            playBadge.centerYAnchor.constraint(equalTo: mediaView.centerYAnchor),
            playBadge.widthAnchor.constraint(equalToConstant: 44),
            playBadge.heightAnchor.constraint(equalToConstant: 44)
        ])
        mediaView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(mediaTapped)))
        contentView.addSubview(avatar)
        contentView.addSubview(bubble)
        selfTrailing = bubble.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14)
        selfLeadingMin = bubble.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 70)
        otherLeading = bubble.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 8)
        otherTrailingMax = bubble.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -70)
        NSLayoutConstraint.activate([
            avatar.widthAnchor.constraint(equalToConstant: 36),
            avatar.heightAnchor.constraint(equalToConstant: 36),
            avatar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            avatar.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            bubble.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            readStatus.topAnchor.constraint(equalTo: bubble.bottomAnchor, constant: 1),
            readStatus.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 2),
            readStatus.heightAnchor.constraint(equalToConstant: 12),
            readStatus.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -2)
        ])
        readStatus.isHidden = true
        contentView.addSubview(readStatus)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func startVoiceWave(duration: Int) {
        stopVoiceWave()
        let seconds = max(1, duration)
        waveFrames = ["🔊 ▁▃▅", "🔊 ▃▅▃", "🔊 ▅▃▁"]
        waveIndex = 0
        waveTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.waveIndex = (self.waveIndex + 1) % self.waveFrames.count
            self.bubble.text = "\(self.waveFrames[self.waveIndex]) \(seconds)″"
        }
        bubble.text = "🔊 ▁▃▅ \(seconds)″"
    }

    func stopVoiceWave() {
        waveTimer?.invalidate()
        waveTimer = nil
        if let message = currentMessage, message.type == "voice" {
            let seconds = message.duration > 0 ? message.duration : 1
            bubble.text = "🔊 \(seconds)″"
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        stopVoiceWave()
        imageTask?.cancel()
        imageTask = nil
        imageURL = nil
        mediaView.image = nil
    }

    /// 只更新已读回执文字，避免整表 reload
    func updateReadText(_ text: String, mine: Bool) {
        if mine, !text.isEmpty {
            readStatus.text = text
            readStatus.isHidden = false
        } else {
            readStatus.isHidden = true
        }
    }

    @objc private func mediaTapped() {
        guard let message = currentMessage else { return }
        onMediaTap?(message)
    }

    @objc private func bubbleTapped() {
        guard let message = currentMessage else { return }
        if message.type == "voice" {
            onVoiceTap?(message)
        } else if message.type == "redpacket" || message.type == "transfer" {
            onPacketTap?(message)
        }
    }

    @objc private func bubbleLongPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let message = currentMessage else { return }
        if message.type == "voice" { onVoiceLongPress?(message) }
    }

    func bind(_ message: Message, showsAvatar: Bool) {
        currentMessage = message
        mediaView.isHidden = true
        playBadge.isHidden = true
        bubble.isHidden = false
        if message.type == "image" || message.type == "video" {
            bubble.isHidden = true
            mediaView.isHidden = false
            playBadge.isHidden = message.type != "video"
            mediaView.image = nil
            if let url = URL(string: message.fileUrl, relativeTo: AppConfig.baseURL) {
                imageURL = url
                if message.type == "video" {
                    if let cached = ThumbnailCache.shared.cached(for: url) {
                        mediaView.image = cached
                    } else {
                        ThumbnailCache.shared.load(for: url) { [weak self] image in
                            guard let self = self, self.imageURL == url else { return }
                            if let image = image { self.mediaView.image = image }
                        }
                    }
                } else if let cached = ImageLoader.shared.cached(url) {
                    mediaView.image = cached
                } else {
                    imageTask = ImageLoader.shared.load(url) { [weak self] image in
                        guard let self = self, self.imageURL == url else { return }
                        if let image = image { self.mediaView.image = image }
                    }
                }
            }
            return
        }
        bubble.textColor = Theme.text
        if message.type == "voice" {
            let seconds = message.duration > 0 ? message.duration : 1
            bubble.text = "🔊 \(seconds)″"
            bubble.backgroundColor = message.mine ? Theme.bubbleSelf : Theme.bubbleOther
        } else if message.type == "file" {
            let name = message.extraName.isEmpty ? (message.body.isEmpty ? "文件" : message.body) : message.extraName
            let sizeText: String
            if message.extraSize > 0 {
                sizeText = ByteCountFormatter.string(fromByteCount: message.extraSize, countStyle: .file)
            } else {
                sizeText = ""
            }
            bubble.text = "📄 \(name)" + (sizeText.isEmpty ? "" : "\n\(sizeText)")
            bubble.backgroundColor = message.mine ? Theme.bubbleSelf : Theme.bubbleOther
        } else if message.type == "redpacket" {
            bubble.text = "🧧 " + (message.body.isEmpty ? "恭喜发财，大吉大利" : message.body)
            bubble.backgroundColor = UIColor(red: 0.86, green: 0.24, blue: 0.20, alpha: 1)
            bubble.textColor = .white
        } else if message.type == "transfer" {
            bubble.text = "💸 " + (message.body.isEmpty ? "转账" : message.body)
            bubble.backgroundColor = UIColor(red: 0.98, green: 0.62, blue: 0.10, alpha: 1)
            bubble.textColor = .white
        } else if message.type == "image" {
            bubble.text = "[图片]"
            bubble.backgroundColor = message.mine ? Theme.bubbleSelf : Theme.bubbleOther
        } else if message.type == "video" {
            bubble.text = "[视频]"
            bubble.backgroundColor = message.mine ? Theme.bubbleSelf : Theme.bubbleOther
        } else {
            bubble.text = message.display
            bubble.backgroundColor = message.mine ? Theme.bubbleSelf : Theme.bubbleOther
        }
        // 已读回执（仅自己消息）
        if message.mine, !readText.isEmpty {
            readStatus.text = readText
            readStatus.isHidden = false
            readStatus.textAlignment = .right
        } else {
            readStatus.isHidden = true
        }
        NSLayoutConstraint.deactivate([selfTrailing, selfLeadingMin, otherLeading, otherTrailingMax])
        if message.mine {
            avatar.isHidden = true
            NSLayoutConstraint.activate([selfTrailing, selfLeadingMin])
        } else {
            avatar.isHidden = !showsAvatar
            avatar.text = UIUtil.initial(message.fromName)
            avatar.backgroundColor = UIUtil.avatarColor(message.fromId)
            NSLayoutConstraint.activate([otherLeading, otherTrailingMax])
        }
    }
}
