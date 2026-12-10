import UIKit

/// 列表/朋友圈骨架屏（灰色占位 + 呼吸动画），减少首屏白屏
final class SkeletonView: UIView {
    private var bars: [UIView] = []
    private var animating = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        build()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func build() {
        for _ in 0..<6 {
            let row = UIView()
            row.translatesAutoresizingMaskIntoConstraints = false

            let avatar = UIView()
            avatar.backgroundColor = Theme.line
            avatar.layer.cornerRadius = 12
            avatar.translatesAutoresizingMaskIntoConstraints = false

            let title = UIView()
            title.backgroundColor = Theme.line
            title.layer.cornerRadius = 4
            title.translatesAutoresizingMaskIntoConstraints = false

            let subtitle = UIView()
            subtitle.backgroundColor = Theme.line
            subtitle.layer.cornerRadius = 4
            subtitle.translatesAutoresizingMaskIntoConstraints = false

            row.addSubview(avatar)
            row.addSubview(title)
            row.addSubview(subtitle)
            addSubview(row)
            bars.append(contentsOf: [avatar, title, subtitle])

            NSLayoutConstraint.activate([
                row.leadingAnchor.constraint(equalTo: leadingAnchor),
                row.trailingAnchor.constraint(equalTo: trailingAnchor),
                row.heightAnchor.constraint(equalToConstant: 72),
                avatar.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
                avatar.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                avatar.widthAnchor.constraint(equalToConstant: 48),
                avatar.heightAnchor.constraint(equalToConstant: 48),
                title.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 12),
                title.topAnchor.constraint(equalTo: row.topAnchor, constant: 20),
                title.widthAnchor.constraint(equalTo: row.widthAnchor, multiplier: 0.42),
                title.heightAnchor.constraint(equalToConstant: 14),
                subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
                subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 8),
                subtitle.widthAnchor.constraint(equalTo: row.widthAnchor, multiplier: 0.6),
                subtitle.heightAnchor.constraint(equalToConstant: 11)
            ])
        }
    }

    func startAnimating() {
        guard !animating else { return }
        animating = true
        for bar in bars {
            let anim = CABasicAnimation(keyPath: "opacity")
            anim.fromValue = 0.45
            anim.toValue = 1.0
            anim.duration = 0.8
            anim.autoreverses = true
            anim.repeatCount = .infinity
            bar.layer.add(anim, forKey: "skeleton")
        }
    }

    func stopAnimating() {
        animating = false
        bars.forEach { $0.layer.removeAllAnimations() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { startAnimating() } else { stopAnimating() }
    }
}
