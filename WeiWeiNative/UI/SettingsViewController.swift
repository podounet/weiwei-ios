import UIKit

/// 设置：账号信息、通知开关、清理缓存、关于、退出登录。
final class SettingsViewController: UIViewController {
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private let items: [(String, String)] = [
        ("通知提醒", "bell"),
        ("外观（深色模式）", "moon"),
        ("云端同步与迁移", "icloud"),
        ("清理缓存", "trash"),
        ("性能监控", "speedometer"),
        ("关于微维", "info.circle")
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "设置"
        view.backgroundColor = Theme.bg
        table.frame = view.bounds
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.dataSource = self
        table.delegate = self
        table.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        view.addSubview(table)

        let logout = UIButton(type: .system)
        logout.setTitle("退出登录", for: .normal)
        logout.setTitleColor(Theme.badge, for: .normal)
        logout.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .medium)
        logout.backgroundColor = Theme.card
        logout.layer.cornerRadius = 12
        logout.frame = CGRect(x: 20, y: view.bounds.height - 90, width: view.bounds.width - 40, height: 48)
        logout.autoresizingMask = [.flexibleWidth, .flexibleTopMargin]
        logout.addTarget(self, action: #selector(logoutTapped), for: .touchUpInside)
        view.addSubview(logout)
    }

    @objc private func logoutTapped() {
        let alert = UIAlertController(title: "退出登录", message: "确定要退出当前账号吗？", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "退出", style: .destructive) { _ in
            Task {
                await AppState.shared.api.logout()
                await MainActor.run {
                    AppState.shared.logout()
                    guard let window = self.view.window else { return }
                    let nav = UINavigationController(rootViewController: LoginViewController())
                    nav.setNavigationBarHidden(true, animated: false)
                    window.rootViewController = nav
                }
            }
        })
        present(alert, animated: true)
    }

    private func clearCache() {
        let alert = UIAlertController(title: "清理缓存", message: "将清理本地临时文件与图片缓存（不会删除聊天记录）", preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "清理", style: .destructive) { _ in
            let tmp = FileManager.default.temporaryDirectory
            if let files = try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) {
                files.forEach { try? FileManager.default.removeItem(at: $0) }
            }
            let done = UIAlertController(title: nil, message: "缓存已清理", preferredStyle: .alert)
            self.present(done, animated: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { done.dismiss(animated: true) }
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }
}

extension SettingsViewController: UITableViewDataSource, UITableViewDelegate {
    func numberOfSections(in tableView: UITableView) -> Int { 2 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? items.count : 1
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "通用" : "账号"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var config = cell.defaultContentConfiguration()
        if indexPath.section == 0 {
            let item = items[indexPath.row]
            config.text = item.0
            config.image = UIImage(systemName: item.1)
        } else {
            config.text = "当前账号"
            config.secondaryText = Session.shared.user?["phone"] as? String ?? ""
        }
        cell.contentConfiguration = config
        cell.accessoryType = indexPath.section == 0 ? .disclosureIndicator : .none
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 0 else { return }
        switch indexPath.row {
        case 0:
            // 通知提醒：跳到系统设置
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        case 1:
            let sheet = UIAlertController(title: "深色模式（当前：\(AppearanceManager.title)）",
                                          message: nil, preferredStyle: .actionSheet)
            let options: [(String, UIUserInterfaceStyle)] = [
                ("跟随系统", .unspecified), ("浅色", .light), ("深色", .dark)
            ]
            for (title, style) in options {
                sheet.addAction(UIAlertAction(title: title, style: .default) { _ in
                    AppearanceManager.apply(style, to: self.view.window)
                    self.table.reloadData()
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            if let pop = sheet.popoverPresentationController {
                pop.sourceView = view
                pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            }
            present(sheet, animated: true)
        case 2:
            let vc = CloudSyncViewController()
            vc.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(vc, animated: true)
        case 3:
            clearCache()
        case 4:
            let vc = PerfHUDViewController()
            vc.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(vc, animated: true)
        default:
            let alert = UIAlertController(title: "关于微维",
                                          message: "微维 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")\nhttps://www.wivcc.xyz",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default))
            present(alert, animated: true)
        }
    }
}
