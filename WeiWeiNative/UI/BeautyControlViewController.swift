import UIKit
import WebRTC

/// 美颜强度面板：0（弱）~1（强），实时生效。
final class BeautyControlViewController: UIViewController {
    private let slider = UISlider()
    private let valueLabel = makeLabel("50%", size: 13, color: Theme.sub)
    private let onChange: (Float) -> Void
    private var value: Float

    init(intensity: Float, onChange: @escaping (Float) -> Void) {
        self.value = intensity
        self.onChange = onChange
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .pageSheet
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.card
        let title = makeLabel("美颜强度", size: 17, color: Theme.text, weight: .semibold)
        title.textAlignment = .center
        title.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(title)

        slider.minimumValue = 0.05
        slider.maximumValue = 1.0
        slider.value = value
        slider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        slider.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(slider)

        valueLabel.text = "\(Int(value * 100))%"
        valueLabel.textAlignment = .center
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(valueLabel)

        let weakLabel = makeLabel("自然", size: 12, color: Theme.sub)
        let strongLabel = makeLabel("高强", size: 12, color: Theme.sub)
        weakLabel.translatesAutoresizingMaskIntoConstraints = false
        strongLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(weakLabel)
        view.addSubview(strongLabel)

        let close = UIButton(type: .system)
        close.setTitle("完成", for: .normal)
        close.setTitleColor(.white, for: .normal)
        close.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        close.backgroundColor = Theme.green
        close.layer.cornerRadius = 20
        close.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)
        close.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(close)

        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: view.topAnchor, constant: 24),
            title.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            title.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            valueLabel.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 8),
            valueLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            slider.topAnchor.constraint(equalTo: valueLabel.bottomAnchor, constant: 12),
            slider.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
            slider.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28),
            weakLabel.topAnchor.constraint(equalTo: slider.bottomAnchor, constant: 2),
            weakLabel.leadingAnchor.constraint(equalTo: slider.leadingAnchor),
            strongLabel.topAnchor.constraint(equalTo: slider.bottomAnchor, constant: 2),
            strongLabel.trailingAnchor.constraint(equalTo: slider.trailingAnchor),
            close.topAnchor.constraint(equalTo: slider.bottomAnchor, constant: 40),
            close.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            close.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            close.heightAnchor.constraint(equalToConstant: 44)
        ])
    }

    @objc private func sliderChanged() {
        value = slider.value
        valueLabel.text = "\(Int(value * 100))%"
        onChange(value)
    }

    @objc private func doneTapped() {
        dismiss(animated: true)
    }
}
