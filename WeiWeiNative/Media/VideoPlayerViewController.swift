import UIKit
import AVFoundation
import MediaPlayer
import Photos
import ImageIO
import UniformTypeIdentifiers

/// 视频播放器（iOS 端功能对齐 Android）：
/// 倍速/长按 2x、字幕、截图、GIF、可视化时间轴裁剪导出、音轨选择、播放列表连播、后台播放、进度与倍速记忆、音量亮度手势
final class VideoPlayerViewController: UIViewController {
    private var urls: [String]
    private var index: Int
    private let player = AVPlayer()
    private let playerLayer = AVPlayerLayer()
    private let overlay = UIView()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    private let titleLabel = UILabel()
    private let counterLabel = UILabel()
    private let progress = UISlider()
    private let previewImage = UIImageView()
    private let timeline = VideoTimelineView()
    private var maxWatched: Double = 0
    private var watchedCloudKey: String = ""
    private var isScrubbing = false
    private let playButton = UIButton(type: .system)
    private let speedButton = UIButton(type: .system)
    private let subtitleLabel = UILabel()
    private let hintLabel = UILabel()
    private let controls = UIStackView()
    private var controlsVisible = true
    private var hideTimer: Timer?

    private var speeds: [Float] = [1, 1.25, 1.5, 2, 0.75]
    private var speedIndex = 0
    private var subtitles: [(start: Double, end: Double, text: String)] = []
    private var subtitleTimer: Timer?
    private var longPressActive = false
    private var speedBeforeLongPress: Float = 1
    private var currentSpeed: Float = 1
    private var isSeeking = false
    private var autoNext = true
    private var backgroundPlay = false
    private var pendingResume: Double = -1
    private var resumedOnce = false
    private var verticalMode = 0 // 1 音量 2 亮度
    private var gestureStartY: CGFloat = 0
    private var gestureBaseVolume: Float = 0
    private var gestureBaseBrightness: CGFloat = 0.5

    private let defaults = UserDefaults.standard
    private var progressKey: String { "video_pos_\(abs(urls[safe: index]?.hashValue ?? 0))" }
    private var volumeKey = "video_volume"

    init(urls: [String], index: Int = 0, title: String = "视频") {
        self.urls = urls
        self.index = max(0, min(index, max(0, urls.count - 1)))
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        self.titleValue = title
    }

    private var titleValue: String = "视频"
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        buildUI()
        configureSession()
        loadCurrent()
        addGestures()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        playerLayer.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        saveProgress()
        if urls.indices.contains(index) {
            let key = "video_watched_" + String(abs(urls[index].hashValue))
            let now = Date().timeIntervalSince1970 * 1000
            defaults.set(maxWatched, forKey: key)
            defaults.set(now, forKey: "video_watched_ts_" + String(abs(urls[index].hashValue)))
            if maxWatched > 0 {
                Task {
                    try? await AppState.shared.api.setMediaProgress(key: key, seconds: maxWatched, updatedAt: now)
                }
            }
        }
        if !backgroundPlay {
            player.pause()
        }
        subtitleTimer?.invalidate()
    }

    deinit {
        if let t = timeObserver { player.removeTimeObserver(t) }
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
    }

    // MARK: - UI

    private func buildUI() {
        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspect
        view.layer.addSublayer(playerLayer)

        overlay.backgroundColor = .clear
        overlay.frame = view.bounds
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(overlay)

        subtitleLabel.textColor = .white
        subtitleLabel.font = .systemFont(ofSize: 15, weight: .medium)
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 3
        subtitleLabel.backgroundColor = UIColor(white: 0, alpha: 0.45)
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(subtitleLabel)

        hintLabel.textColor = .white
        hintLabel.font = .systemFont(ofSize: 14, weight: .medium)
        hintLabel.textAlignment = .center
        hintLabel.backgroundColor = UIColor(white: 0, alpha: 0.55)
        hintLabel.layer.cornerRadius = 10
        hintLabel.clipsToBounds = true
        hintLabel.isHidden = true
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(hintLabel)

        // 顶部栏
        let topBar = UIView()
        topBar.translatesAutoresizingMaskIntoConstraints = false
        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "chevron.down"), for: .normal)
        close.tintColor = .white
        close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        close.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = titleValue
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        counterLabel.textColor = UIColor(white: 1, alpha: 0.8)
        counterLabel.font = .systemFont(ofSize: 12)
        counterLabel.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(close)
        topBar.addSubview(titleLabel)
        topBar.addSubview(counterLabel)
        view.addSubview(topBar)

        // 控制条
        controls.axis = .horizontal
        controls.spacing = 8
        controls.translatesAutoresizingMaskIntoConstraints = false
        speedButton.setTitle("1.0x", for: .normal)
        speedButton.tintColor = .white
        speedButton.addTarget(self, action: #selector(speedTapped), for: .touchUpInside)
        addControl("字幕", #selector(subtitleTapped))
        addControl("截图", #selector(screenshotTapped))
        addControl("GIF", #selector(gifTapped))
        addControl("裁剪", #selector(trimTapped))
        addControl("音轨", #selector(trackTapped))
        let prev = UIButton(type: .system)
        prev.setTitle("上一个", for: .normal)
        prev.tintColor = .white
        prev.addTarget(self, action: #selector(prevTapped), for: .touchUpInside)
        let next = UIButton(type: .system)
        next.setTitle("下一个", for: .normal)
        next.tintColor = .white
        next.addTarget(self, action: #selector(nextTapped), for: .touchUpInside)
        let auto = UIButton(type: .system)
        auto.setTitle("连播开", for: .normal)
        auto.tintColor = .white
        auto.addTarget(self, action: #selector(autoTapped(_:)), for: .touchUpInside)
        let bg = UIButton(type: .system)
        bg.setTitle("后台关", for: .normal)
        bg.tintColor = .white
        bg.addTarget(self, action: #selector(backgroundTapped(_:)), for: .touchUpInside)
        controls.addArrangedSubview(speedButton)
        for case let b as UIButton in controls.arrangedSubviews where b !== speedButton {
            _ = b
        }
        controls.addArrangedSubview(prev)
        controls.addArrangedSubview(next)
        controls.addArrangedSubview(auto)
        controls.addArrangedSubview(bg)
        let controlScroll = UIScrollView()
        controlScroll.showsHorizontalScrollIndicator = false
        controlScroll.translatesAutoresizingMaskIntoConstraints = false
        controlScroll.addSubview(controls)
        view.addSubview(controlScroll)

        // 进度条与播放按钮
        let bottom = UIView()
        bottom.translatesAutoresizingMaskIntoConstraints = false
        progress.translatesAutoresizingMaskIntoConstraints = false
        progress.minimumTrackTintColor = .white
        progress.addTarget(self, action: #selector(seekChanged(_:)), for: .valueChanged)
        progress.addTarget(self, action: #selector(seekEnded(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        progress.addTarget(self, action: #selector(scrubBegan), for: .touchDown)
        playButton.setImage(UIImage(systemName: "pause.fill"), for: .normal)
        playButton.tintColor = .white
        playButton.addTarget(self, action: #selector(playTapped), for: .touchUpInside)
        playButton.translatesAutoresizingMaskIntoConstraints = false
        bottom.addSubview(progress)
        bottom.addSubview(playButton)

        previewImage.contentMode = .scaleAspectFit
        previewImage.backgroundColor = .black
        previewImage.layer.cornerRadius = 6
        previewImage.layer.masksToBounds = true
        previewImage.layer.borderWidth = 1
        previewImage.layer.borderColor = UIColor(white: 1, alpha: 0.4).cgColor
        previewImage.isHidden = true
        previewImage.isUserInteractionEnabled = false
        previewImage.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(previewImage)

        timeline.translatesAutoresizingMaskIntoConstraints = false
        timeline.onSeek = { [weak self] seconds in
            guard let self = self else { return }
            self.player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
            self.previewImage.isHidden = true
        }
        timeline.onScrub = { [weak self] seconds in
            guard let self = self, self.urls.indices.contains(self.index),
                  let url = URL(string: self.urls[self.index], relativeTo: AppConfig.baseURL) else { return }
            self.previewImage.isHidden = false
            ThumbnailCache.shared.frame(for: url, seconds: seconds) { [weak self] image in
                guard let self = self, !self.previewImage.isHidden else { return }
                if let image = image { self.previewImage.image = image }
            }
        }
        view.addSubview(timeline)
        view.addSubview(bottom)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: safe.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 48),
            close.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 10),
            close.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            close.widthAnchor.constraint(equalToConstant: 40),
            titleLabel.leadingAnchor.constraint(equalTo: close.trailingAnchor, constant: 6),
            titleLabel.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: counterLabel.leadingAnchor, constant: -6),
            counterLabel.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -14),
            counterLabel.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            controlScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controlScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            controlScroll.bottomAnchor.constraint(equalTo: timeline.topAnchor, constant: -6),
            controlScroll.heightAnchor.constraint(equalToConstant: 40),
            controls.leadingAnchor.constraint(equalTo: controlScroll.contentLayoutGuide.leadingAnchor, constant: 12),
            controls.trailingAnchor.constraint(equalTo: controlScroll.contentLayoutGuide.trailingAnchor, constant: -12),
            controls.centerYAnchor.constraint(equalTo: controlScroll.centerYAnchor),
            controls.heightAnchor.constraint(equalToConstant: 36),
            timeline.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            timeline.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            timeline.bottomAnchor.constraint(equalTo: bottom.topAnchor, constant: -6),
            timeline.heightAnchor.constraint(equalToConstant: 34),
            previewImage.bottomAnchor.constraint(equalTo: timeline.topAnchor, constant: -6),
            bottom.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottom.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottom.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -8),
            bottom.heightAnchor.constraint(equalToConstant: 46),
            playButton.leadingAnchor.constraint(equalTo: bottom.leadingAnchor, constant: 12),
            playButton.centerYAnchor.constraint(equalTo: bottom.centerYAnchor),
            playButton.widthAnchor.constraint(equalToConstant: 36),
            progress.leadingAnchor.constraint(equalTo: playButton.trailingAnchor, constant: 10),
            progress.trailingAnchor.constraint(equalTo: bottom.trailingAnchor, constant: -14),
            progress.centerYAnchor.constraint(equalTo: bottom.centerYAnchor),
            previewImage.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            previewImage.widthAnchor.constraint(equalToConstant: 180),
            previewImage.heightAnchor.constraint(equalToConstant: 101),
            subtitleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            subtitleLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            subtitleLabel.bottomAnchor.constraint(equalTo: controlScroll.topAnchor, constant: -10),
            hintLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            hintLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            hintLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 120),
            hintLabel.heightAnchor.constraint(equalToConstant: 34)
        ])
        // 轨道按钮也加入滚动条
        _ = (speedButton, prev, next, auto, bg)
    }

    private func addControl(_ title: String, _ action: Selector) {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.tintColor = .white
        b.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        b.addTarget(self, action: action, for: .touchUpInside)
        controls.addArrangedSubview(b)
    }

    private func configureSession() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    // MARK: - Loading

    private func loadCurrent() {
        guard urls.indices.contains(index) else { return }
        let raw = urls[index]
        guard let url = URL(string: raw, relativeTo: AppConfig.baseURL) else { return }
        titleLabel.text = "\(titleValue)  \(index + 1)/\(urls.count)"
        counterLabel.text = "\(index + 1)/\(urls.count)"

        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        pendingResume = defaults.double(forKey: progressKey)
        resumedOnce = false

        let savedSpeed = defaults.float(forKey: "video_speed")
        let speed: Float = savedSpeed > 0 ? savedSpeed : 1
        currentSpeed = speed
        speedButton.setTitle(String(format: "%.2gx", speed), for: .normal)
        if let i = speeds.firstIndex(where: { abs($0 - speed) < 0.01 }) { speedIndex = i }

        if let endObserver = endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                             object: item, queue: .main) { [weak self] _ in
            self?.itemDidEnd()
        }

        if timeObserver == nil {
            timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
                                                          queue: .main) { [weak self] time in
                self?.tick(time: time)
            }
        }
        player.playImmediately(atRate: currentSpeed)
        updatePlayButton()
        if let url = URL(string: raw, relativeTo: AppConfig.baseURL) {
            let total = item.duration.seconds
            let watchedKey = "video_watched_" + String(abs(raw.hashValue))
            watchedCloudKey = watchedKey
            let localTsKey = "video_watched_ts_" + String(abs(raw.hashValue))
            let localTs = defaults.double(forKey: localTsKey)
            maxWatched = defaults.double(forKey: watchedKey)
            timeline.configure(url: url, duration: total.isFinite && total > 0 ? total : 1,
                               watchedSeconds: maxWatched)
            Task { [weak self] in
                guard let self = self else { return }
                guard let cloud = try? await AppState.shared.api.mediaProgress(),
                      let entry = cloud[watchedKey] else { return }
                // 时间戳优先：云端更新则采用云端；否则保留本机
                if entry.updatedAt > localTs && entry.seconds != self.maxWatched {
                    self.maxWatched = entry.seconds
                    self.defaults.set(entry.seconds, forKey: watchedKey)
                    self.defaults.set(entry.updatedAt, forKey: localTsKey)
                    self.timeline.setWatched(seconds: entry.seconds)
                } else if entry.updatedAt == localTs && entry.seconds > self.maxWatched {
                    self.maxWatched = entry.seconds
                    self.defaults.set(entry.seconds, forKey: watchedKey)
                    self.timeline.setWatched(seconds: entry.seconds)
                }
            }
        }
        scheduleHide()
    }

    private func itemDidEnd() {
        defaults.removeObject(forKey: progressKey)
        guard autoNext, index + 1 < urls.count else { return }
        index += 1
        loadCurrent()
    }

    private func tick(time: CMTime) {
        guard let item = player.currentItem else { return }
        let total = item.duration.seconds
        guard total.isFinite, total > 0 else { return }
        let current = time.seconds
        if !isSeeking {
            progress.maximumValue = Float(total)
            progress.value = Float(current)
        }
        timeline.setProgress(seconds: current)
        if let ranges = item.loadedTimeRanges as? [NSValue], !ranges.isEmpty {
            let list: [(Double, Double)] = ranges.map {
                let r = $0.timeRangeValue
                let s = r.start.seconds
                return (s, s + r.duration.seconds)
            }
            timeline.setBuffered(ranges: list)
        }
        if player.rate > 0, current > maxWatched {
            maxWatched = current
            timeline.setWatched(seconds: maxWatched)
        }
        if !resumedOnce, pendingResume > 3, pendingResume < total - 3 {
            resumedOnce = true
            player.seek(to: CMTime(seconds: pendingResume, preferredTimescale: 600))
            flash("已回到上次播放位置 \(Int(pendingResume)) 秒")
        } else if !resumedOnce, current > 0 {
            resumedOnce = true
        }
        if player.rate > 0, current > 1, current < total - 3 {
            defaults.set(current, forKey: progressKey)
        }
        updateSubtitle(at: current)
    }

    private func saveProgress() {
        guard let item = player.currentItem else { return }
        let total = item.duration.seconds
        let current = player.currentTime().seconds
        if total.isFinite, total > 0, current < total - 3 {
            defaults.set(current, forKey: progressKey)
        }
    }

    // MARK: - Controls

    @objc private func playTapped() {
        if player.rate > 0 {
            player.pause()
        } else {
            player.play()
        }
        updatePlayButton()
        scheduleHide()
    }

    private func updatePlayButton() {
        playButton.setImage(UIImage(systemName: player.rate > 0 ? "pause.fill" : "play.fill"), for: .normal)
    }

    @objc private func scrubBegan() {
        isScrubbing = true
        previewImage.isHidden = false
    }

    @objc private func seekChanged(_ s: UISlider) {
        isSeeking = true
        let seconds = Double(s.value)
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        if isScrubbing, urls.indices.contains(index),
           let url = URL(string: urls[index], relativeTo: AppConfig.baseURL) {
            ThumbnailCache.shared.frame(for: url, seconds: seconds) { [weak self] image in
                guard let self = self, self.isScrubbing else { return }
                if let image = image { self.previewImage.image = image }
            }
        }
    }

    @objc private func seekEnded(_ s: UISlider) {
        isSeeking = false
        isScrubbing = false
        previewImage.isHidden = true
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    @objc private func speedTapped() {
        speedIndex = (speedIndex + 1) % speeds.count
        let speed = speeds[speedIndex]
        currentSpeed = speed
        if player.rate > 0 {
            player.playImmediately(atRate: speed)
        }
        speedButton.setTitle(String(format: "%.2gx", speed), for: .normal)
        defaults.set(speed, forKey: "video_speed")
    }

    @objc private func autoTapped(_ b: UIButton) {
        autoNext.toggle()
        b.setTitle(autoNext ? "连播开" : "连播关", for: .normal)
    }

    @objc private func backgroundTapped(_ b: UIButton) {
        backgroundPlay.toggle()
        b.setTitle(backgroundPlay ? "后台开" : "后台关", for: .normal)
        flash(backgroundPlay ? "已开启后台播放" : "已关闭后台播放")
    }

    @objc private func prevTapped() {
        guard index > 0 else { return }
        index -= 1
        loadCurrent()
    }

    @objc private func nextTapped() {
        guard index + 1 < urls.count else { flash("已经是最后一个"); return }
        index += 1
        loadCurrent()
    }

    private func scheduleHide() {
        hideTimer?.invalidate()
        setControls(visible: true)
        hideTimer = Timer.scheduledTimer(withTimeInterval: 3.5, repeats: false) { [weak self] _ in
            self?.setControls(visible: false)
        }
    }

    private func setControls(visible: Bool) {
        controlsVisible = visible
        UIView.animate(withDuration: 0.2) {
            self.controls.alpha = visible ? 1 : 0
            self.progress.superview?.alpha = visible ? 1 : 0
            self.playButton.alpha = visible ? 1 : 0
            self.titleLabel.superview?.alpha = visible ? 1 : 0
        }
    }

    private func flash(_ text: String) {
        hintLabel.text = text
        hintLabel.isHidden = false
        hintLabel.alpha = 1
        UIView.animate(withDuration: 0.3, delay: 1.0, options: .curveEaseOut) {
            self.hintLabel.alpha = 0
        } completion: { _ in self.hintLabel.isHidden = true }
    }

    // MARK: - Gestures

    private func addGestures() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(toggleControls))
        overlay.addGestureRecognizer(tap)

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
        longPress.minimumPressDuration = 0.4
        overlay.addGestureRecognizer(longPress)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        overlay.addGestureRecognizer(pan)
    }

    @objc private func toggleControls() {
        setControls(visible: !controlsVisible)
        if controlsVisible { scheduleHide() }
    }

    @objc private func longPressed(_ g: UILongPressGestureRecognizer) {
        switch g.state {
        case .began:
            speedBeforeLongPress = currentSpeed
            player.playImmediately(atRate: 2)
            longPressActive = true
            flash("长按 2x 倍速")
        case .ended, .cancelled, .failed:
            if longPressActive {
                player.playImmediately(atRate: speedBeforeLongPress)
                longPressActive = false
            }
        default: break
        }
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        let location = g.location(in: overlay)
        switch g.state {
        case .began:
            gestureStartY = location.y
            gestureBaseVolume = AVAudioSession.sharedInstance().outputVolume
            gestureBaseBrightness = UIScreen.main.brightness
            verticalMode = 0
        case .changed:
            let translation = g.translation(in: overlay)
            if verticalMode == 0, abs(translation.y) > 20, abs(translation.y) > abs(translation.x) {
                verticalMode = location.x > overlay.bounds.width * 0.65 ? 1 : 2
            }
            if verticalMode == 1 {
                let delta = Float(-translation.y / (overlay.bounds.height * 0.6))
                let target = max(0, min(1, gestureBaseVolume + delta))
                setSystemVolume(target)
                flash("音量 \(Int(target * 100))%")
                g.setTranslation(.zero, in: overlay)
            } else if verticalMode == 2 {
                let delta = -translation.y / (overlay.bounds.height * 0.6)
                let target = max(0.05, min(1, gestureBaseBrightness + delta))
                UIScreen.main.brightness = target
                flash("亮度 \(Int(target * 100))%")
                g.setTranslation(.zero, in: overlay)
            } else if abs(translation.x) > 30, let item = player.currentItem {
                let total = item.duration.seconds
                let delta = Double(translation.x / overlay.bounds.width) * 60
                let target = max(0, min(total - 1, player.currentTime().seconds + delta))
                player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                flash("快进到 \(Int(target))s")
                g.setTranslation(.zero, in: overlay)
            }
        case .ended:
            verticalMode = 0
        default:
            break
        }
    }

    private func setSystemVolume(_ volume: Float) {
        let audioSession = AVAudioSession.sharedInstance()
        let mpVolume = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
        view.addSubview(mpVolume)
        for sub in mpVolume.subviews where sub is UISlider {
            (sub as! UISlider).value = volume
        }
        defaults.set(volume, forKey: volumeKey)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { mpVolume.removeFromSuperview() }
        _ = audioSession
    }

    // MARK: - Subtitles

    @objc private func subtitleTapped() {
        if !subtitles.isEmpty {
            let sheet = UIAlertController(title: "字幕", message: "已加载 \(subtitles.count) 条", preferredStyle: .actionSheet)
            sheet.addAction(UIAlertAction(title: "清除字幕", style: .destructive) { _ in
                self.subtitles.removeAll()
                self.subtitleLabel.text = nil
            })
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(sheet, animated: true)
            return
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.plainText, .text])
        picker.delegate = self
        picker.allowsMultipleSelection = false
        present(picker, animated: true)
    }

    private func parseSubtitles(_ text: String) {
        var list: [(Double, Double, String)] = []
        let lines = text.components(separatedBy: .newlines)
        var i = 0
        func parseTime(_ raw: String) -> Double? {
            let parts = raw.replacingOccurrences(of: ",", with: ".")
                .components(separatedBy: ":")
            guard parts.count >= 3 else { return nil }
            let h = Double(parts[0].trimmingCharacters(in: .whitespaces)) ?? 0
            let m = Double(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0
            let s = Double(parts[2].trimmingCharacters(in: .whitespaces).components(separatedBy: " ").first ?? "0") ?? 0
            return h * 3600 + m * 60 + s
        }
        while i < lines.count {
            let line = lines[i].trimmingCharacters(in: .whitespaces)
            if line.contains("-->") {
                let comps = line.components(separatedBy: "-->")
                if comps.count == 2, let start = parseTime(comps[0]), let end = parseTime(comps[1]) {
                    var textLines: [String] = []
                    i += 1
                    while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                        textLines.append(lines[i].trimmingCharacters(in: .whitespaces))
                        i += 1
                    }
                    list.append((start, end, textLines.joined(separator: "\n")))
                    continue
                }
            }
            i += 1
        }
        subtitles = list
        flash(list.isEmpty ? "字幕解析失败" : "已加载 \(list.count) 条字幕")
    }

    private func updateSubtitle(at second: Double) {
        guard !subtitles.isEmpty else { return }
        let hit = subtitles.first { second >= $0.0 && second <= $0.1 }
        let text = hit?.2
        if subtitleLabel.text != text { subtitleLabel.text = text }
    }

    // MARK: - Screenshot / GIF

    @objc private func screenshotTapped() {
        guard let item = player.currentItem else { return }
        let generator = AVAssetImageGenerator(asset: item.asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let time = player.currentTime()
        generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: time)]) { _, cg, _, result, _ in
            guard result == .succeeded, let cg = cg else { return }
            let image = UIImage(cgImage: cg)
            self.saveToPhotos(image)
        }
    }

    @objc private func gifTapped() {
        guard let item = player.currentItem else { return }
        let start = player.currentTime().seconds
        let asset = item.asset
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 360, height: 360)
        flash("正在录制 GIF…")
        DispatchQueue.global().async {
            var frames: [CGImage] = []
            for i in 0..<15 {
                let t = CMTime(seconds: start + Double(i) * 0.2, preferredTimescale: 600)
                if let cg = try? generator.copyCGImage(at: t, actualTime: nil) {
                    frames.append(cg)
                }
            }
            guard !frames.isEmpty else {
                DispatchQueue.main.async { self.flash("GIF 录制失败") }
                return
            }
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("weiwei_\(Int(Date().timeIntervalSince1970)).gif")
            guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString,
                                                              frames.count, nil) else { return }
            let fileProps: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
            ]
            CGImageDestinationSetProperties(dest, fileProps as CFDictionary)
            let frameProps: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.2]
            ]
            for cg in frames {
                CGImageDestinationAddImage(dest, cg, frameProps as CFDictionary)
            }
            if CGImageDestinationFinalize(dest) {
                self.saveFileToPhotos(url, type: .photo)
            } else {
                DispatchQueue.main.async { self.flash("GIF 保存失败") }
            }
        }
    }

    // MARK: - Trim

    @objc private func trimTapped() {
        guard let item = player.currentItem else { return }
        _ = item
        let vc = VideoTrimViewController(url: urls[index], assetURLBase: AppConfig.baseURL)
        vc.onExported = { [weak self] in self?.flash("裁剪视频已保存到相册") }
        present(vc, animated: true)
    }

    // MARK: - Tracks

    @objc private func trackTapped() {
        guard let item = player.currentItem else { return }
        let asset = item.asset
        var groups: [AVMediaSelectionGroup] = []
        if let g = asset.mediaSelectionGroup(forMediaCharacteristic: .audible) { groups.append(g) }
        if let g = asset.mediaSelectionGroup(forMediaCharacteristic: .legible) { groups.append(g) }
        guard !groups.isEmpty else { flash("该视频没有可选音轨/字幕轨"); return }
        let sheet = UIAlertController(title: "选择音轨 / 字幕轨", message: nil, preferredStyle: .actionSheet)
        for group in groups {
            let options = group.options
            guard let current = item.currentMediaSelection.selectedMediaOption(in: group) else { continue }
            for option in options {
                let title = option.displayName + (option == current ? "（当前）" : "")
                sheet.addAction(UIAlertAction(title: title, style: .default) { _ in
                    item.select(option, in: group)
                })
            }
        }
        sheet.addAction(UIAlertAction(title: "关闭", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    // MARK: - Save helpers

    private func saveToPhotos(_ image: UIImage) {
        PHPhotoLibrary.requestAuthorization { status in
            guard status == .authorized || status == .limited else { return }
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            } completionHandler: { ok, _ in
                DispatchQueue.main.async { self.flash(ok ? "截图已保存到相册" : "保存失败") }
            }
        }
    }

    private func saveFileToPhotos(_ url: URL, type: PHAssetResourceType) {
        PHPhotoLibrary.requestAuthorization { status in
            guard status == .authorized || status == .limited else { return }
            PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: type, fileURL: url, options: nil)
            } completionHandler: { ok, _ in
                DispatchQueue.main.async { self.flash(ok ? "GIF 已保存到相册" : "GIF 保存失败") }
            }
        }
    }
}

extension VideoPlayerViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        if let text = try? String(contentsOf: url, encoding: .utf8) {
            parseSubtitles(text)
        } else {
            flash("读取字幕文件失败")
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - 可视化时间轴裁剪

final class VideoTrimViewController: UIViewController {
    private let urlString: String
    private let baseURL: URL
    private let asset: AVAsset
    private let range = TrimRangeView()
    private let label = UILabel()
    private let previewButton = UIButton(type: .system)
    private let player = AVPlayer()
    private var previewTimer: Timer?
    private var duration: Double = 0
    var onExported: (() -> Void)?

    init(url: String, assetURLBase: URL) {
        self.urlString = url
        self.baseURL = assetURLBase
        self.asset = AVURLAsset(url: URL(string: url, relativeTo: assetURLBase)!)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let close = UIButton(type: .system)
        close.setTitle("取消", for: .normal)
        close.tintColor = .white
        close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        let title = UILabel()
        title.text = "裁剪视频"
        title.textColor = .white
        title.font = .systemFont(ofSize: 16, weight: .semibold)
        let export = UIButton(type: .system)
        export.setTitle("导出", for: .normal)
        export.tintColor = .white
        export.addTarget(self, action: #selector(exportTapped), for: .touchUpInside)
        let top = UIStackView(arrangedSubviews: [close, title, export])
        top.axis = .horizontal
        top.distribution = .equalSpacing
        top.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(top)

        range.translatesAutoresizingMaskIntoConstraints = false
        range.onChanged = { [weak self] in self?.updateLabel() }
        view.addSubview(range)

        label.textColor = .white
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)

        previewButton.setTitle("预览选段", for: .normal)
        previewButton.tintColor = .white
        previewButton.addTarget(self, action: #selector(previewTapped), for: .touchUpInside)
        previewButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(previewButton)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: safe.topAnchor),
            top.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            top.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            top.heightAnchor.constraint(equalToConstant: 48),
            range.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 80),
            range.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            range.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            range.heightAnchor.constraint(equalToConstant: 90),
            label.topAnchor.constraint(equalTo: range.bottomAnchor, constant: 12),
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            previewButton.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 16),
            previewButton.centerXAnchor.constraint(equalTo: view.centerXAnchor)
        ])

        Task {
            if let d = try? await asset.load(.duration) {
                await MainActor.run {
                    self.duration = d.seconds.isFinite ? d.seconds : 0
                    self.range.duration = self.duration
                    self.range.setRange(start: 0, end: min(self.duration, 10))
                    self.updateLabel()
                }
            }
        }
    }

    private func updateLabel() {
        label.text = String(format: "%.1fs ~ %.1fs（共 %.1fs）", range.start, range.end, duration)
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    @objc private func previewTapped() {
        previewTimer?.invalidate()
        let item = AVPlayerItem(asset: asset)
        player.replaceCurrentItem(with: item)
        player.seek(to: CMTime(seconds: range.start, preferredTimescale: 600))
        player.play()
        previewTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] timer in
            guard let self = self else { timer.invalidate(); return }
            if self.player.currentTime().seconds >= self.range.end {
                self.player.pause()
                timer.invalidate()
            }
        }
    }

    @objc private func exportTapped() {
        Task {
            do {
                let mp4 = await self.exportRange(start: range.start, end: range.end)
                await MainActor.run {
                    if let mp4 = mp4 {
                        self.saveVideo(mp4)
                    } else {
                        self.previewButton.setTitle("导出失败", for: .normal)
                    }
                }
            }
        }
    }

    private func exportRange(start: Double, end: Double) async -> URL? {
        await withCheckedContinuation { cont in
            guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
                cont.resume(returning: nil); return
            }
            let out = FileManager.default.temporaryDirectory
                .appendingPathComponent("trim_\(Int(Date().timeIntervalSince1970)).mp4")
            session.outputURL = out
            session.outputFileType = .mp4
            session.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                            end: CMTime(seconds: end, preferredTimescale: 600))
            session.exportAsynchronously {
                cont.resume(returning: session.status == .completed ? out : nil)
            }
        }
    }

    private func saveVideo(_ url: URL) {
        PHPhotoLibrary.requestAuthorization { status in
            guard status == .authorized || status == .limited else { return }
            PHPhotoLibrary.shared().performChanges {
                let req = PHAssetCreationRequest.forAsset()
                req.addResource(with: .video, fileURL: url, options: nil)
            } completionHandler: { ok, _ in
                DispatchQueue.main.async {
                    if ok {
                        self.onExported?()
                        self.previewButton.setTitle("已保存到相册", for: .normal)
                    }
                }
            }
        }
    }
}

/// 双滑块时间轴
final class TrimRangeView: UIView {
    var duration: Double = 0
    var start: Double = 0
    var end: Double = 10
    var onChanged: (() -> Void)?

    private var dragging = 0 // 1 start, 2 end
    private let track = UIView()
    private let selection = UIView()
    private let startHandle = UIView()
    private let endHandle = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        track.backgroundColor = UIColor(white: 1, alpha: 0.2)
        selection.backgroundColor = UIColor.systemGreen.withAlphaComponent(0.35)
        startHandle.backgroundColor = .systemGreen
        endHandle.backgroundColor = .systemGreen
        for h in [startHandle, endHandle] { h.layer.cornerRadius = 4 }
        addSubview(track)
        addSubview(selection)
        addSubview(startHandle)
        addSubview(endHandle)
    }

    required init?(coder: NSCoder) { fatalError() }

    func setRange(start: Double, end: Double) {
        self.start = max(0, start)
        self.end = max(self.start + 0.2, end)
        setNeedsLayout()
        onChanged?()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        track.frame = CGRect(x: 12, y: bounds.midY - 4, width: bounds.width - 24, height: 8)
        startHandle.frame = CGRect(x: xFor(start) - 6, y: bounds.midY - 18, width: 12, height: 36)
        endHandle.frame = CGRect(x: xFor(end) - 6, y: bounds.midY - 18, width: 12, height: 36)
        selection.frame = CGRect(x: xFor(start), y: bounds.midY - 4,
                                 width: max(0, xFor(end) - xFor(start)), height: 8)
    }

    private func xFor(_ t: Double) -> CGFloat {
        guard duration > 0 else { return track.frame.minX }
        return track.frame.minX + CGFloat(t / duration) * track.frame.width
    }

    private func timeFor(_ x: CGFloat) -> Double {
        guard track.frame.width > 0 else { return 0 }
        let ratio = max(0, min(1, (x - track.frame.minX) / track.frame.width))
        return Double(ratio) * duration
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let p = touches.first?.location(in: self) else { return }
        if abs(p.x - xFor(start)) < 36 { dragging = 1 }
        else if abs(p.x - xFor(end)) < 36 { dragging = 2 }
        else { dragging = 0 }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let p = touches.first?.location(in: self) else { return }
        let t = timeFor(p.x)
        if dragging == 1 {
            start = max(0, min(t, end - 0.2))
            setNeedsLayout()
            onChanged?()
        } else if dragging == 2 {
            end = max(start + 0.2, min(t, duration))
            setNeedsLayout()
            onChanged?()
        }
    }
}
