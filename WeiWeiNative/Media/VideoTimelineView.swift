import UIKit
import AVFoundation

/// 视频时间轴：整条进度条铺满缩略帧，支持点击/拖动定位（带播放头）
final class VideoTimelineView: UIView {
    var onSeek: ((Double) -> Void)?
    var onScrub: ((Double) -> Void)?

    private let imageCount = 10
    private var frames: [UIImage?] = []
    private var duration: Double = 1
    private var progress: Double = 0
    private var generator: AVAssetImageGenerator?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 0, alpha: 0.6)
        layer.cornerRadius = 6
        layer.masksToBounds = true
        isUserInteractionEnabled = true
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        addGestureRecognizer(pan)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(url: URL, duration: Double) {
        self.duration = max(1, duration)
        frames = Array(repeating: nil, count: imageCount)
        setNeedsDisplay()
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 160, height: 160)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 1, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
        generator = gen
        var times: [NSValue] = []
        for i in 0..<imageCount {
            let t = self.duration * Double(i) / Double(imageCount)
            times.append(NSValue(time: CMTime(seconds: t, preferredTimescale: 600)))
        }
        gen.generateCGImagesAsynchronously(forTimes: times) { [weak self] _, cg, actualTime, result, _ in
            guard let self = self else { return }
            let i = max(0, min(self.imageCount - 1, Int(round(actualTime.seconds / self.duration * Double(self.imageCount)))))
            if result == .succeeded, let cg = cg {
                let image = UIImage(cgImage: cg)
                DispatchQueue.main.async {
                    if i < self.frames.count {
                        self.frames[i] = image
                        self.setNeedsDisplay()
                    }
                }
            }
        }
    }

    func setProgress(seconds: Double) {
        progress = max(0, min(1, seconds / duration))
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let cell = bounds.width / CGFloat(imageCount)
        for i in 0..<imageCount {
            let r = CGRect(x: CGFloat(i) * cell, y: 0, width: cell, height: bounds.height)
            if let image = frames[i] {
                let scale = max(r.width / image.size.width, r.height / image.size.height)
                let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                let drawRect = CGRect(x: r.midX - drawSize.width / 2, y: r.midY - drawSize.height / 2,
                                      width: drawSize.width, height: drawSize.height)
                ctx.saveGState()
                ctx.clip(to: r)
                image.draw(in: drawRect)
                ctx.restoreGState()
            } else {
                UIColor(white: 0.25, alpha: 1).setFill()
                ctx.fill(r.insetBy(dx: 0.5, dy: 0))
            }
            if i > 0 {
                UIColor(white: 1, alpha: 0.15).setFill()
                ctx.fill(CGRect(x: CGFloat(i) * cell, y: 0, width: 0.5, height: bounds.height))
            }
        }
        // 播放头
        let x = CGFloat(progress) * bounds.width
        UIColor.systemGreen.setFill()
        ctx.fill(CGRect(x: max(0, x - 1.5), y: 0, width: 3, height: bounds.height))
        UIColor.white.setFill()
        ctx.fillEllipse(in: CGRect(x: max(0, x - 5), y: -2, width: 10, height: 10))
    }

    private func time(at point: CGPoint) -> Double {
        let ratio = max(0, min(1, point.x / max(1, bounds.width)))
        return Double(ratio) * duration
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let t = time(at: g.location(in: self))
        setProgress(seconds: t)
        onSeek?(t)
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        let t = time(at: g.location(in: self))
        setProgress(seconds: t)
        switch g.state {
        case .began, .changed:
            onScrub?(t)
        case .ended, .cancelled:
            onSeek?(t)
        default:
            break
        }
    }
}
