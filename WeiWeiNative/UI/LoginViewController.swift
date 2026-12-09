import UIKit

/// 原生登录页
final class LoginViewController: UIViewController {
    private let phoneField = UITextField()
    private let passwordField = UITextField()
    private let loginButton = UIButton(type: .system)
    private let errorLabel = makeLabel("", size: 13, color: Theme.badge)
    private let spinner = UIActivityIndicatorView(style: .medium)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        setupUI()
    }

    private func setupUI() {
        let logo = UIImageView(image: UIImage(named: "Logo"))
        logo.contentMode = .scaleAspectFit
        logo.layer.cornerRadius = 18
        logo.layer.masksToBounds = true
        logo.translatesAutoresizingMaskIntoConstraints = false
        logo.widthAnchor.constraint(equalToConstant: 76).isActive = true
        logo.heightAnchor.constraint(equalToConstant: 76).isActive = true

        let title = makeLabel("微维", size: 28, color: Theme.text, weight: .bold)
        title.textAlignment = .center
        let subtitle = makeLabel("原生即时通讯", size: 13, color: Theme.sub)
        subtitle.textAlignment = .center

        phoneField.placeholder = "手机号"
        phoneField.keyboardType = .phonePad
        phoneField.backgroundColor = .white
        phoneField.layer.cornerRadius = 22
        phoneField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 16, height: 1))
        phoneField.leftViewMode = .always
        phoneField.translatesAutoresizingMaskIntoConstraints = false
        phoneField.heightAnchor.constraint(equalToConstant: 52).isActive = true

        passwordField.placeholder = "密码"
        passwordField.isSecureTextEntry = true
        passwordField.backgroundColor = .white
        passwordField.layer.cornerRadius = 22
        passwordField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 16, height: 1))
        passwordField.leftViewMode = .always
        passwordField.translatesAutoresizingMaskIntoConstraints = false
        passwordField.heightAnchor.constraint(equalToConstant: 52).isActive = true

        loginButton.setTitle("登录", for: .normal)
        loginButton.setTitleColor(.white, for: .normal)
        loginButton.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        loginButton.backgroundColor = Theme.brand
        loginButton.layer.cornerRadius = 24
        loginButton.translatesAutoresizingMaskIntoConstraints = false
        loginButton.heightAnchor.constraint(equalToConstant: 48).isActive = true
        loginButton.addTarget(self, action: #selector(doLogin), for: .touchUpInside)

        errorLabel.textAlignment = .center
        errorLabel.numberOfLines = 0
        spinner.hidesWhenStopped = true

        let stack = UIStackView(arrangedSubviews: [logo, title, subtitle, phoneField, passwordField, loginButton, errorLabel, spinner])
        stack.axis = .vertical
        stack.spacing = 12
        stack.alignment = .fill
        stack.setCustomSpacing(10, after: title)
        stack.setCustomSpacing(26, after: subtitle)
        stack.setCustomSpacing(16, after: phoneField)
        stack.setCustomSpacing(20, after: passwordField)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        stack.centerXAnchor.constraint(equalTo: view.centerXAnchor).isActive = true
        stack.centerYAnchor.constraint(equalTo: view.centerYAnchor).isActive = true
        stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28).isActive = true
        stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28).isActive = true
    }

    @objc private func doLogin() {
        let phone = (phoneField.text ?? "").trimmingCharacters(in: .whitespaces)
        let password = passwordField.text ?? ""
        guard phone.count == 11, phone.allSatisfy({ $0.isNumber }) else {
            showError("请输入 11 位手机号")
            return
        }
        guard password.count >= 8 else {
            showError("密码至少 8 位")
            return
        }
        hideError()
        setBusy(true)
        Task {
            do {
                let r = try await AppState.shared.api.login(phone: phone, password: password)
                guard let token = r["token"] as? String, let user = r["user"] as? [String: Any] else {
                    await MainActor.run { self.setBusy(false); self.showError("登录响应异常") }
                    return
                }
                Session.shared.token = token
                Session.shared.user = user
                AppState.shared.afterLogin()
                await MainActor.run {
                    self.setBusy(false)
                    self.switchToMain()
                }
            } catch {
                await MainActor.run {
                    self.setBusy(false)
                    self.showError(error.localizedDescription)
                }
            }
        }
    }

    private func switchToMain() {
        guard let window = view.window else { return }
        let nav = UINavigationController(rootViewController: MainViewController())
        nav.setNavigationBarHidden(true, animated: false)
        window.rootViewController = nav
        UIView.transition(with: window, duration: 0.25, options: .transitionCrossDissolve, animations: nil)
    }

    private func setBusy(_ busy: Bool) {
        loginButton.isEnabled = !busy
        loginButton.alpha = busy ? 0.6 : 1
        busy ? spinner.startAnimating() : spinner.stopAnimating()
    }

    private func showError(_ text: String) {
        errorLabel.text = text
    }

    private func hideError() {
        errorLabel.text = ""
    }
}
