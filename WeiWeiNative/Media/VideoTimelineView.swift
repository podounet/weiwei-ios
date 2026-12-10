import UIKit
import AVFoundation

/// 视频时间轴：整条铺满缩略帧
/// 帧数按时长自适应（6–16），优先使用服务端预生成的 sprite（CDN 加速），
/// 失败时本地生成；底部叠加「已缓存」缓冲条与「已看」进度条
final class VideoTimelineView: UIView {
    var onSeek: ((Double) -> Void)?
    var onScrub: ((Double) -> Void)?

    private var frameCount = 10
    private var frames: [UIImage?] = []
    private var duration: Double = 1
    private var progress: Double = 0
    private var watched: Double = 0
    private var bufferedRanges: [(Double, Double)] = []
    private let dir: URL

    override init(frame: CGRect) {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        dir = base.appendingPathComponent("timeline_thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        super.init(frame: frame)
        backgroundColor = UIColor(white: 0, alpha: 0.7)
        layer.cornerRadius = 6
        layer.masksToBounds = true
        isUserInteractionEnabled = true
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(panned(_:))))
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - 配置

    func configure(url: URL, duration: Double, watchedSeconds: Double = 0) {
        self.duration = max(1, duration)
        self.watched = max(0, min(1, watchedSeconds / self.duration))
        frameCount = max(6, min(16, Int((self.duration / 20.0).rounded())))
        frames = Array(repeating: nil, count: frameCount)
        setNeedsDisplay()

        let hash = Self.hashString(url.absoluteString)
        let folder = dir.appendingPathComponent(hash, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifest = folder.appendingPathComponent("manifest.json")

        // 1) 本地 sprite 命中
        let spriteFile = folder.appendingPathComponent("sprite.jpg")
        if Self.manifestMatches(manifest, count: frameCount, duration: self.duration),
           let data = try? Data(contentsOf: spriteFile), let sprite = UIImage(data: data) {
            applySprite(sprite)
            return
        }

        // 2) 本地逐帧命中
        if Self.manifestMatches(manifest, count: frameCount, duration: self.duration) {
            var loaded: [UIImage?] = []
            var hit = true
            for i in 0..<frameCount {
                let file = folder.appendingPathComponent("\(i).jpg")
                if let data = try? Data(contentsOf: file), let image = UIImage(data: data) {
                    loaded.append(image)
                } else {
                    hit = false
                    break
                }
            }
            if hit, loaded.count == frameCount {
                frames = loaded
                setNeedsDisplay()
                return
            }
        }

        // 3) 服务端 sprite（CDN 加速）→ 4) 本地生成兜底
        let count = frameCount
        let total = self.duration
        Task { [weak self] in
            guard let self = self else { return }
            var serverOK = false
            if let r = try? await AppState.shared.api.mediaTimeline(url: url.absoluteString, count: count),
               let path = r["sprite"] as? String,
               let spriteURL = URL(string: path, relativeTo: AppConfig.baseURL) {
                let (data, _) = (try? await URLSession.shared.data(from: spriteURL)) ?? (nil, nil)
                if let data = data, let sprite = UIImage(data: data) {
                    try? data.write(to: spriteFile)
                    Self.writeManifest(manifest, count: count, duration: total)
                    await MainActor.run {
                        self.applySprite(sprite)
                        Self.pruneIfNeeded()
                    }
                    serverOK = true
                }
            }
            if !serverOK {
                self.generateLocally(url: url, folder: folder, manifest: manifest,
                                     count: count, duration: total)
            }
        }
        Self.pruneIfNeededAsync()
    }

    private func generateLocally(url: URL, folder: URL, manifest: URL, count: Int, duration: Double) {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 160, height: 160)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 1, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
        var times: [NSValue] = []
        for i in 0..<count {
            let t = duration * Double(i) / Double(count) + duration / Double(count) / 2
            times.append(NSValue(time: CMTime(seconds: min(duration - 0.1, t), preferredTimescale: 600)))
        }
        gen.generateCGImagesAsynchronously(forTimes: times) { [weak self] _, cg, actualTime, result, _ in
            guard let self = self else { return }
            let i = max(0, min(count - 1, Int((actualTime.seconds / duration) * Double(count))))
            guard result == .succeeded, let cg = cg else { return }
            let image = UIImage(cgImage: cg)
            if let data = image.jpegData(compressionQuality: 0.75) {
                try? data.write(to: folder.appendingPathComponent("\(i).jpg"))
            }
            DispatchQueue.main.async {
                if i < self.frames.count {
                    self.frames[i] = image
                    self.setNeedsDisplay()
                }
            }
        }
        Self.writeManifest(manifest, count: count, duration: duration)
    }

    private func applySprite(_ sprite: UIImage) {
        guard let cg = sprite.cgImage, cg.width >= frameCount else { return }
        let cellWidth = cg.width / frameCount
        var images: [UIImage?] = []
        for i in 0..<frameCount {
            let rect = CGRect(x: i * cellWidth, y: 0, width: cellWidth, height: cg.height)
            if let cropped = cg.cropping(to: rect) {
                images.append(UIImage(cgImage: cropped))
            } else {
                images.append(nil)
            }
        }
        frames = images
        setNeedsDisplay()
    }

    // MARK: - 状态

    func setProgress(seconds: Double) {
        progress = max(0, min(1, seconds / duration))
        setNeedsDisplay()
    }

    func setWatched(seconds: Double) {
        watched = max(watched, max(0, min(1, seconds / duration)))
        setNeedsDisplay()
    }

    func setBuffered(ranges: [(Double, Double)]) {
        bufferedRanges = ranges
        setNeedsDisplay()
    }

    // MARK: - 绘制

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let cell = bounds.width / CGFloat(frameCount)
        for i in 0..<frameCount {
            let r = CGRect(x: CGFloat(i) * cell, y: 0, width: cell, height: bounds.height)
            if i < frames.count, let image = frames[i] {
                let scale = max(r.width / image.size.width, r.height / image.size.height)
                let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                let drawRect = CGRect(x: r.midX - drawSize.width / 2, y: r.midY - drawSize.height / 2,
                                      width: drawSize.width, height: drawSize.height)
                ctx.saveGState()
                ctx.clip(to: r)
                image.draw(in: drawRect)
                ctx.restoreGState()
            } else {
                UIColor(white: 0.28, alpha: 1).setFill()
                ctx.fill(r)
            }
        }
        for (start, end) in bufferedRanges where duration > 0 {
            let x1 = bounds.width * CGFloat(max(0, start) / duration)
            let x2 = bounds.width * CGFloat(min(duration, end) / duration)
            UIColor(white: 1, alpha: 0.35).setFill()
            ctx.fill(CGRect(x: x1, y: bounds.height - 6, width: max(0, x2 - x1), height: 3))
        }
        UIColor.systemGreen.withAlphaComponent(0.85).setFill()
        ctx.fill(CGRect(x: 0, y: bounds.height - 3, width: bounds.width * CGFloat(watched), height: 3))

        let x = CGFloat(progress) * bounds.width
        UIColor.systemGreen.setFill()
        ctx.fill(CGRect(x: max(0, x - 1.5), y: 0, width: 3, height: bounds.height))
        UIColor.white.setFill()
        ctx.fillEllipse(in: CGRect(x: max(0, x - 5), y: -2, width: 10, height: 10))
    }

    // MARK: - 交互

    private func time(at point: CGPoint) -> Double {
        let ratio = max(0, min(1, point.x / max(1, bounds.width)))
        return Double(ratio) * duration
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let t = time(at: g.location(in: self))
        setProgress(seconds: t)
        watched = max(watched, t / duration)
        onSeek?(t)
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        let t = time(at: g.location(in: self))
        setProgress(seconds: t)
        switch g.state {
        case .began, .changed:
            onScrub?(t)
        case .ended, .cancelled:
            watched = max(watched, t / duration)
            onSeek?(t)
        default:
            break
        }
    }

    // MARK: - 缓存

    private static func manifestMatches(_ url: URL, count: Int, duration: Double) -> Bool {
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let c = obj["count"] as? Int,
              let d = obj["duration"] as? Double else { return false }
        return c == count && abs(d - duration) < 1.0
    }

    private static func writeManifest(_ url: URL, count: Int, duration: Double) {
        let obj: [String: Any] = ["count": count, "duration": duration]
        if let data = try? JSONSerialization.data(withJSONObject: obj) {
            try? data.write(to: url)
        }
    }

    private static var prunedThisLaunch = false

    static func pruneIfNeeded(maxVideos: Int = 50, maxBytes: Int64 = 200 * 1024 * 1024) {
        guard !prunedThisLaunch else { return }
        prunedThisLaunch = true
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let root = base.appendingPathComponent("timeline_thumbs", isDirectory: true)
        guard let folders = try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])
        else { return }
        var entries: [(URL, Date, Int64)] = []
        for folder in folders {
            let date = (try? folder.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? Date.distantPast
            var size: Int64 = 0
            if let files = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) {
                for f in files {
                    size += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
                }
            }
            entries.append((folder, date, size))
        }
        entries.sort { $0.1 > $1.1 }
        var total: Int64 = 0
        for (index, entry) in entries.enumerated() {
            total += entry.2
            if index >= maxVideos || total > maxBytes {
                try? FileManager.default.removeItem(at: entry.0)
            }
        }
    }

    private static func pruneIfNeededAsync() {
        DispatchQueue.global(qos: .utility).async { pruneIfNeeded() }
    }

    private static func hashString(_ text: String) -> String {
        var hash: UInt64 = 1469598103934665603
        for byte in text.utf8 {
            hash = (hash ^ UInt64(byte)) &* 1099511628211
        }
        return String(hash, radix: 16)
    }
}
