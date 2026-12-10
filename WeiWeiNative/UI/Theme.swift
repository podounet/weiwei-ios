import UIKit

enum Theme {
    // 颜色（自动适配深色模式，与 Android colors.xml 对应）
    static let brand = UIColor(red: 0.027, green: 0.757, blue: 0.376, alpha: 1)      // #07C160
    static let brandDark = UIColor(red: 0.024, green: 0.678, blue: 0.337, alpha: 1)  // #06AD56
    static let green = brand
    static let pageBg = dynamic(light: UIColor(red: 0.949, green: 0.953, blue: 0.961, alpha: 1),
                                dark: UIColor.black)
    static let bg = pageBg
    static let card = dynamic(light: .white, dark: UIColor(red: 0.110, green: 0.110, blue: 0.118, alpha: 1))
    static let header = card
    static let chatBg = dynamic(light: UIColor(red: 0.929, green: 0.929, blue: 0.929, alpha: 1),
                                dark: UIColor(red: 0.067, green: 0.067, blue: 0.067, alpha: 1))
    static let text = dynamic(light: UIColor(red: 0.098, green: 0.098, blue: 0.098, alpha: 1),
                              dark: UIColor(red: 0.929, green: 0.929, blue: 0.929, alpha: 1))
    static let sub = dynamic(light: UIColor(red: 0.533, green: 0.533, blue: 0.533, alpha: 1),
                             dark: UIColor(red: 0.557, green: 0.557, blue: 0.576, alpha: 1))
    static let line = dynamic(light: UIColor(red: 0.914, green: 0.914, blue: 0.914, alpha: 1),
                              dark: UIColor(red: 0.173, green: 0.173, blue: 0.180, alpha: 1))
    static let bubbleSelf = dynamic(light: UIColor(red: 0.584, green: 0.925, blue: 0.412, alpha: 1),
                                    dark: UIColor(red: 0.180, green: 0.490, blue: 0.212, alpha: 1))
    static let bubbleOther = dynamic(light: .white,
                                     dark: UIColor(red: 0.173, green: 0.173, blue: 0.180, alpha: 1))
    static let badge = UIColor(red: 0.980, green: 0.318, blue: 0.318, alpha: 1)      // #FA5151

    private static func dynamic(light: UIColor, dark: UIColor) -> UIColor {
        UIColor { trait in trait.userInterfaceStyle == .dark ? dark : light }
    }
}

enum UIUtil {
    static func avatarColor(_ id: Int64) -> UIColor {
        let colors: [UIColor] = [
            UIColor(red: 0.298, green: 0.553, blue: 1, alpha: 1),
            UIColor(red: 0.894, green: 0.353, blue: 0.541, alpha: 1),
            UIColor(red: 0.486, green: 0.361, blue: 0.988, alpha: 1),
            UIColor(red: 0.086, green: 0.627, blue: 0.522, alpha: 1),
            UIColor(red: 0.953, green: 0.612, blue: 0.071, alpha: 1),
            UIColor(red: 0.18, green: 0.525, blue: 0.871, alpha: 1)
        ]
        return colors[Int(abs(id) % Int64(colors.count))]
    }

    static func initial(_ name: String) -> String {
        guard let first = name.first else { return "?" }
        return String(first)
    }

    static func timeText(_ ms: Int64) -> String {
        guard ms > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(ms) / 1000)
        let formatter = DateFormatter()
        formatter.dateFormat = Calendar.current.isDateInToday(date) ? "HH:mm" : "MM-dd"
        return formatter.string(from: date)
    }

    static func clock(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    /// 仿 Android dp：按 375 宽度基准做等比缩放
    static func dp(_ value: CGFloat) -> CGFloat {
        let width = UIScreen.main.bounds.width
        let scale = min(max(width / 375.0, 0.85), 1.4)
        return (value * scale).rounded()
    }
}

extension UIView {
    func pinEdges(to other: UIView, insets: UIEdgeInsets = .zero) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: other.topAnchor, constant: insets.top),
            leadingAnchor.constraint(equalTo: other.leadingAnchor, constant: insets.left),
            trailingAnchor.constraint(equalTo: other.trailingAnchor, constant: -insets.right),
            bottomAnchor.constraint(equalTo: other.bottomAnchor, constant: -insets.bottom)
        ])
    }
}

func makeLabel(_ text: String, size: CGFloat = 15, color: UIColor = Theme.text, weight: UIFont.Weight = .regular) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = UIFont.systemFont(ofSize: size, weight: weight)
    label.textColor = color
    return label
}

func makeAvatar(_ name: String, id: Int64, size: CGFloat = 46) -> UILabel {
    let label = makeLabel(UIUtil.initial(name), size: size * 0.4, color: .white, weight: .semibold)
    label.textAlignment = .center
    label.backgroundColor = UIUtil.avatarColor(id)
    label.layer.cornerRadius = size * 0.18
    label.layer.masksToBounds = true
    label.translatesAutoresizingMaskIntoConstraints = false
    label.widthAnchor.constraint(equalToConstant: size).isActive = true
    label.heightAnchor.constraint(equalToConstant: size).isActive = true
    return label
}

// MARK: - 外观模式（跟随系统 / 浅色 / 深色）

enum AppearanceManager {
    static let key = "app_appearance" // 0 跟随系统 1 浅色 2 深色

    static var current: UIUserInterfaceStyle {
        switch UserDefaults.standard.integer(forKey: key) {
        case 1: return .light
        case 2: return .dark
        default: return .unspecified
        }
    }

    static var title: String {
        switch UserDefaults.standard.integer(forKey: key) {
        case 1: return "浅色"
        case 2: return "深色"
        default: return "跟随系统"
        }
    }

    static func apply(_ style: UIUserInterfaceStyle, to window: UIWindow?) {
        let value: Int
        switch style {
        case .light: value = 1
        case .dark: value = 2
        default: value = 0
        }
        UserDefaults.standard.set(value, forKey: key)
        window?.overrideUserInterfaceStyle = style
    }
}
