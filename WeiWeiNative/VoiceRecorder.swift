import AVFoundation
import UIKit

/// 原生语音录制：浮层 + 结束并发送 / 取消（对齐 Android 交互）。
final class VoiceRecorder: NSObject {
    private var recorder: AVAudioRecorder?
    private var fileURL: URL?
    private var startAt: Date?
    private var overlay: UIView?
    private var timer: Timer?
    private var seconds = 0
    private var barViews: [UIView] = []
    private var barTimer: Timer?
    private var bgObserver: NSObjectProtocol?

    var onFinish: ((URL, Int) -> Void)?
    var onCancel: (() -> Void)?

    var isRecording: Bool { recorder?.isRecording == true }

    func start(in host: UIViewController) {
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if !granted {
                    let alert = UIAlertController(title: "提示", message: "需要麦克风权限才能录音", preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "好", style: .default))
                    host.present(alert, animated: true)
                    return
                }
                self.begin(in: host)
            }
        }
    }

    private func begin(in host: UIViewController) {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
            let dir = FileManager.default.temporaryDirectory
            let url = dir.appendingPathComponent("voice_\(Int(Date().timeIntervalSince1970 * 1000)).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
            ]
            let rec = try AVAudioRecorder(url: url, settings: settings)
            rec.record()
            recorder = rec
            fileURL = url
            startAt = Date()
            seconds = 0
            showOverlay(in: host)
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.seconds += 1
            }
        } catch {
            let alert = UIAlertController(title: "录音失败", message: error.localizedDescription, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default))
            host.present(alert, animated: true)
        }
    }

    private func showOverlay(in host: UIViewController) {
        let overlay = UIView(frame: host.view.bounds)
        overlay.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        let panel = UIView()
        panel.backgroundColor = Theme.card
        panel.layer.cornerRadius = 16
        panel.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(panel)

        let icon = UIImageView(image: UIImage(systemName: "mic.fill"))
        icon.tintColor = Theme.brand
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false

        let label = makeLabel("录音中… 点击下方按钮结束", size: 14, color: Theme.text)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false

        let send = UIButton(type: .system)
        send.setTitle("结束并发送", for: .normal)
        send.setTitleColor(.white, for: .normal)
        send.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        send.backgroundColor = Theme.brand
        send.layer.cornerRadius = 20
        send.translatesAutoresizingMaskIntoConstraints = false
        send.addTarget(self, action: #selector(sendTapped), for: .touchUpInside)

        let cancel = UIButton(type: .system)
        cancel.setTitle("取消", for: .normal)
        cancel.setTitleColor(Theme.sub, for: .normal)
        cancel.titleLabel?.font = UIFont.systemFont(ofSize: 14)
        cancel.translatesAutoresizingMaskIntoConstraints = false
        cancel.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)

        panel.addSubview(icon)
        panel.addSubview(label)
        panel.addSubview(send)
        panel.addSubview(cancel)
        NSLayoutConstraint.activate([
            panel.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            panel.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
            panel.widthAnchor.constraint(equalToConstant: 280),
            icon.topAnchor.constraint(equalTo: panel.topAnchor, constant: 22),
            icon.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
            icon.widthAnchor.constraint(equalToConstant: 44),
            icon.heightAnchor.constraint(equalToConstant: 44),
            label.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 10),
            label.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -12),
            send.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 20),
            send.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -20),
            send.heightAnchor.constraint(equalToConstant: 42),
            cancel.topAnchor.constraint(equalTo: send.bottomAnchor, constant: 8),
            cancel.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
            cancel.heightAnchor.constraint(equalToConstant: 30),
            cancel.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -10)
        ])
        // 波形柱（对齐 Android 录音浮层）
        let bars = UIStackView()
        bars.axis = .horizontal
        bars.spacing = 4
        bars.alignment = .center
        bars.translatesAutoresizingMaskIntoConstraints = false
        barViews.removeAll()
        for _ in 0..<5 {
            let bar = UIView()
            bar.backgroundColor = Theme.brand
            bar.layer.cornerRadius = 2
            bar.translatesAutoresizingMaskIntoConstraints = false
            bar.widthAnchor.constraint(equalToConstant: 4).isActive = true
            bar.heightAnchor.constraint(equalToConstant: 14).isActive = true
            bars.addArrangedSubview(bar)
            barViews.append(bar)
        }
        panel.addSubview(bars)
        bars.centerXAnchor.constraint(equalTo: panel.centerXAnchor).isActive = true
        bars.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 10).isActive = true
        bars.heightAnchor.constraint(equalToConstant: 22).isActive = true
        send.topAnchor.constraint(equalTo: bars.bottomAnchor, constant: 14).isActive = true
        startBarAnimation()

        host.view.addSubview(overlay)
        self.overlay = overlay

        bgObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil, queue: .main) { [weak self] _ in
            self?.stop(send: false)
        }
    }

    private func startBarAnimation() {
        barTimer?.invalidate()
        barTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            for (index, bar) in self.barViews.enumerated() {
                let scale = CGFloat.random(in: 0.35...1.0) * (1.0 - CGFloat(index % 2) * 0.12)
                UIView.animate(withDuration: 0.16, delay: 0, options: [.curveEaseInOut]) {
                    bar.transform = CGAffineTransform(scaleX: 1, y: scale)
                }
            }
        }
    }

    @objc private func sendTapped() {
        stop(send: true)
    }

    @objc private func cancelTapped() {
        stop(send: false)
    }

    func stop(send: Bool) {
        timer?.invalidate()
        timer = nil
        barTimer?.invalidate()
        barTimer = nil
        if let observer = bgObserver {
            NotificationCenter.default.removeObserver(observer)
            bgObserver = nil
        }
        let duration = max(1, seconds)
        let url = fileURL
        recorder?.stop()
        recorder = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        overlay?.removeFromSuperview()
        overlay = nil
        barViews.removeAll()
        if send, let url = url {
            onFinish?(url, duration)
        } else {
            if let url = url { try? FileManager.default.removeItem(at: url) }
            onCancel?()
        }
    }
}
