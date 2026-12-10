import UIKit
import QuartzCore
import Darwin

/// 轻量性能监控：FPS（CADisplayLink）+ 内存占用，设置页可打开 HUD
final class PerfMonitor {
    static let shared = PerfMonitor()

    private var displayLink: CADisplayLink?
    private var frames = 0
    private var lastTick: CFTimeInterval = 0
    private(set) var fps: Double = 0
    private(set) var memoryMB: Double = 0
    private var listeners: [() -> Void] = []

    private init() {}

    func start() {
        guard displayLink == nil else { return }
        lastTick = CACurrentMediaTime()
        frames = 0
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func tick() {
        frames += 1
        let now = CACurrentMediaTime()
        let elapsed = now - lastTick
        if elapsed >= 1.0 {
            fps = Double(frames) / elapsed
            frames = 0
            lastTick = now
            memoryMB = Self.memoryUsageMB()
            listeners.forEach { $0() }
        }
    }

    func addListener(_ listener: @escaping () -> Void) {
        listeners.append(listener)
    }

    static func memoryUsageMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer -> kern_return_t in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPointer in
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), intPointer, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.resident_size) / 1024.0 / 1024.0
    }
}

/// 性能 HUD 页面：实时显示 FPS、内存、缓存统计
final class PerfHUDViewController: UIViewController {
    private let fpsLabel = UILabel()
    private let memLabel = UILabel()
    private let cacheLabel = UILabel()
    private let loadLabel = UILabel()
    private let tipLabel = UILabel()
    private let bar = UIView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "性能监控"
        view.backgroundColor = Theme.pageBg

        let card = UIView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 14
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)

        let stack = UIStackView(arrangedSubviews: [fpsLabel, memLabel, cacheLabel, loadLabel, tipLabel])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        bar.backgroundColor = Theme.brand
        bar.layer.cornerRadius = 3
        bar.layer.anchorPoint = CGPoint(x: 0, y: 0.5)
        bar.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(bar)

        for label in [fpsLabel, memLabel, cacheLabel, loadLabel] {
            label.font = UIFont.monospacedDigitSystemFont(ofSize: 20, weight: .semibold)
            label.textColor = Theme.text
            label.text = "—"
        }
        tipLabel.font = UIFont.systemFont(ofSize: 12)
        tipLabel.textColor = Theme.sub
        tipLabel.numberOfLines = 0
        loadLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .regular)
        loadLabel.textColor = Theme.sub
        tipLabel.text = "说明：\n• FPS 低于 50 时关注图片解码与列表重建\n• 内存持续上涨时检查图片缓存与大图\n• 真机可用 Xcode Instruments（Time Profiler / Allocations）进一步定位"

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -18),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -18),
            bar.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            bar.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: 4),
            bar.heightAnchor.constraint(equalToConstant: 6),
            bar.widthAnchor.constraint(equalToConstant: 40)
        ])

        PerfMonitor.shared.addListener { [weak self] in self?.refresh() }
        PerfMonitor.shared.start()
        refresh()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        PerfMonitor.shared.stop()
    }

    private func refresh() {
        let fps = PerfMonitor.shared.fps
        fpsLabel.text = String(format: "FPS：%.1f", fps)
        memLabel.text = String(format: "内存：%.1f MB", PerfMonitor.shared.memoryMB)
        cacheLabel.text = "缓存：图片内存/磁盘 + 视频缩略图已启用"
        loadLabel.text = String(format: "聊天加载：%.0f ms · 朋友圈：%.0f ms",
                                PerfTracer.lastChatLoadMs, PerfTracer.lastMomentsLoadMs)
        fpsLabel.textColor = fps > 0 && fps < 50 ? Theme.badge : Theme.text
        let scale = max(0.05, min(1.0, fps / 60.0))
        UIView.animate(withDuration: 0.2) {
            self.bar.transform = CGAffineTransform(scaleX: CGFloat(scale), y: 1)
        }
    }
}
