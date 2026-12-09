import UIKit

/// 主界面：消息 / 通讯录 / 我（原生三 Tab）
final class MainViewController: UIViewController, WsListener {
    private let header = makeLabel("消息", size: 18, color: Theme.text, weight: .bold)
    private let convTable = UITableView(frame: .zero, style: .plain)
    private let contactTable = UITableView(frame: .zero, style: .plain)
    private let profileView = UIView()
    private let tabBar = UIStackView()
    private let messageTab = UIButton(type: .system)
    private let contactsTab = UIButton(type: .system)
    private let discoverTab = UIButton(type: .system)
    private let discoverView = UIView()
    private let meTab = UIButton(type: .system)

    private var convs: [Conv] = []
    private var contacts: [Contact] = []
    private var currentTab = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.card
        buildUI()
        AppState.shared.ws.addListener(self)
        AppState.shared.afterLogin()
        loadConvs()
        loadContacts()
        updateProfile()
    }

    private func buildUI() {
        header.translatesAutoresizingMaskIntoConstraints = false
        convTable.translatesAutoresizingMaskIntoConstraints = false
        contactTable.translatesAutoresizingMaskIntoConstraints = false
        profileView.translatesAutoresizingMaskIntoConstraints = false
        discoverView.translatesAutoresizingMaskIntoConstraints = false
        tabBar.translatesAutoresizingMaskIntoConstraints = false

        convTable.dataSource = self
        convTable.delegate = self
        convTable.register(ConvCell.self, forCellReuseIdentifier: ConvCell.reuseId)
        convTable.rowHeight = 72
        convTable.separatorInset = UIEdgeInsets(top: 0, left: 74, bottom: 0, right: 0)

        contactTable.dataSource = self
        contactTable.delegate = self
        contactTable.register(ContactCell.self, forCellReuseIdentifier: ContactCell.reuseId)
        contactTable.rowHeight = 66
        contactTable.isHidden = true
        discoverView.backgroundColor = Theme.bg
        discoverView.isHidden = true
        buildDiscover()

        profileView.backgroundColor = Theme.card
        profileView.isHidden = true

        tabBar.axis = .horizontal
        tabBar.distribution = .fillEqually
        tabBar.backgroundColor = Theme.card
        for (index, button) in [messageTab, contactsTab, discoverTab, meTab].enumerated() {
            button.tag = index
            button.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .medium)
            button.addTarget(self, action: #selector(tabTapped(_:)), for: .touchUpInside)
            tabBar.addArrangedSubview(button)
        }
        messageTab.setTitle("消息", for: .normal)
        contactsTab.setTitle("通讯录", for: .normal)
        discoverTab.setTitle("发现", for: .normal)
        meTab.setTitle("我", for: .normal)

        let borderTop = UIView()
        borderTop.backgroundColor = Theme.line
        borderTop.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(header)
        view.addSubview(convTable)
        view.addSubview(contactTable)
        view.addSubview(discoverView)
        view.addSubview(profileView)
        view.addSubview(borderTop)
        view.addSubview(tabBar)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: safe.topAnchor, constant: 14),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            header.heightAnchor.constraint(equalToConstant: 30),
            convTable.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            convTable.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            convTable.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            convTable.bottomAnchor.constraint(equalTo: borderTop.topAnchor),
            contactTable.topAnchor.constraint(equalTo: convTable.topAnchor),
            contactTable.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contactTable.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contactTable.bottomAnchor.constraint(equalTo: convTable.bottomAnchor),
            discoverView.topAnchor.constraint(equalTo: convTable.topAnchor),
            discoverView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            discoverView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            discoverView.bottomAnchor.constraint(equalTo: convTable.bottomAnchor),
            profileView.topAnchor.constraint(equalTo: convTable.topAnchor),
            profileView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            profileView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            profileView.bottomAnchor.constraint(equalTo: convTable.bottomAnchor),
            borderTop.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            borderTop.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            borderTop.heightAnchor.constraint(equalToConstant: 0.5),
            borderTop.bottomAnchor.constraint(equalTo: tabBar.topAnchor),
            tabBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tabBar.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            tabBar.heightAnchor.constraint(equalToConstant: 52)
        ])
        buildProfile()
        selectTab(0)
    }

    private func buildProfile() {
        let avatar = makeAvatar(Session.shared.user?["nickname"] as? String ?? "", id: Session.shared.uid, size: 84)
        let name = makeLabel(Session.shared.user?["nickname"] as? String ?? "", size: 20, color: Theme.text, weight: .bold)
        let phone = makeLabel(Session.shared.user?["phone"] as? String ?? "", size: 14, color: Theme.sub)
        let logout = UIButton(type: .system)
        logout.setTitle("退出登录", for: .normal)
        logout.setTitleColor(Theme.text, for: .normal)
        logout.titleLabel?.font = UIFont.systemFont(ofSize: 15)
        logout.backgroundColor = Theme.bg
        logout.layer.cornerRadius = 12
        logout.addTarget(self, action: #selector(logoutTapped), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [avatar, name, phone, logout])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.setCustomSpacing(26, after: phone)
        stack.translatesAutoresizingMaskIntoConstraints = false
        profileView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: profileView.topAnchor, constant: 36),
            stack.centerXAnchor.constraint(equalTo: profileView.centerXAnchor),
            stack.leadingAnchor.constraint(equalTo: profileView.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: profileView.trailingAnchor, constant: -28),
            logout.widthAnchor.constraint(equalTo: stack.widthAnchor),
            logout.heightAnchor.constraint(equalToConstant: 46)
        ])
        avatar.tag = 9001
        name.tag = 9002
        phone.tag = 9003
    }

    private func updateProfile() {
        guard let user = Session.shared.user else { return }
        let name = user["nickname"] as? String ?? ""
        if let avatar = profileView.viewWithTag(9001) as? UILabel {
            avatar.text = UIUtil.initial(name)
            avatar.backgroundColor = UIUtil.avatarColor(Session.shared.uid)
        }
        (profileView.viewWithTag(9002) as? UILabel)?.text = name
        (profileView.viewWithTag(9003) as? UILabel)?.text = user["phone"] as? String ?? ""
    }

    @objc private func tabTapped(_ sender: UIButton) {
        selectTab(sender.tag)
    }

    private func selectTab(_ index: Int) {
        currentTab = index
        convTable.isHidden = index != 0
        contactTable.isHidden = index != 1
        discoverView.isHidden = index != 2
        profileView.isHidden = index != 3
        header.text = ["消息", "通讯录", "发现", "我"][index]
        for (i, button) in [messageTab, contactsTab, discoverTab, meTab].enumerated() {
            button.setTitleColor(i == index ? Theme.brand : Theme.sub, for: .normal)
        }
        if index == 0 { loadConvs() }
        if index == 1 { loadContacts() }
        if index == 3 { updateProfile() }
    }

    private func buildDiscover() {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 1
        stack.translatesAutoresizingMaskIntoConstraints = false
        discoverView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: discoverView.topAnchor),
            stack.leadingAnchor.constraint(equalTo: discoverView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: discoverView.trailingAnchor)
        ])
        let entries: [(String, String, Selector)] = [
            ("朋友圈", "photo.on.rectangle", #selector(openMoments)),
            ("钱包", "yensign.circle", #selector(openWallet)),
            ("设置", "gearshape", #selector(openSettings)),
            ("微维直播", "video.badge.waveform", #selector(openLive))
        ]
        for entry in entries {
            let row = UIButton(type: .system)
            row.backgroundColor = Theme.card
            row.contentHorizontalAlignment = .left
            row.setTitle("   " + entry.0, for: .normal)
            row.setTitleColor(Theme.text, for: .normal)
            row.setImage(UIImage(systemName: entry.1), for: .normal)
            row.tintColor = Theme.green
            row.titleLabel?.font = UIFont.systemFont(ofSize: 16)
            row.addTarget(self, action: entry.2, for: .touchUpInside)
            row.heightAnchor.constraint(equalToConstant: 54).isActive = true
            stack.addArrangedSubview(row)
        }
    }

    @objc private func openMoments() {
        navigationController?.pushViewController(MomentsViewController(), animated: true)
    }

    @objc private func openWallet() {
        navigationController?.pushViewController(WalletViewController(), animated: true)
    }

    @objc private func openSettings() {
        navigationController?.pushViewController(SettingsViewController(), animated: true)
    }

    @objc private func openLive() {
        navigationController?.pushViewController(LiveListViewController(), animated: true)
    }

    private func loadConvs() {
        Task {
            do {
                let raw = try await AppState.shared.api.convs()
                let list = raw.map { Conv.make($0) }
                await MainActor.run {
                    self.convs = list
                    self.convTable.reloadData()
                }
            } catch { }
        }
    }

    private func loadContacts() {
        Task {
            do {
                let raw = try await AppState.shared.api.contacts()
                let list = raw.map { Contact.make($0) }
                await MainActor.run {
                    self.contacts = list
                    self.contactTable.reloadData()
                }
            } catch { }
        }
    }

    private func openChat(convId: Int64, title: String, peerId: Int64) {
        let chat = ChatViewController(convId: convId, title: title, peerId: peerId)
        navigationController?.pushViewController(chat, animated: true)
    }

    @objc private func logoutTapped() {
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
    }

    func onWsEvent(_ event: [String: Any]) {
        guard currentTab == 0 else { return }
        if (event["op"] as? String) == "msg" {
            loadConvs()
        }
    }

    deinit {
        AppState.shared.ws.removeListener(self)
    }
}

extension MainViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        tableView === convTable ? convs.count : contacts.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if tableView === convTable {
            let cell = tableView.dequeueReusableCell(withIdentifier: ConvCell.reuseId, for: indexPath) as! ConvCell
            cell.bind(convs[indexPath.row])
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: ContactCell.reuseId, for: indexPath) as! ContactCell
        cell.bind(contacts[indexPath.row])
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if tableView === convTable {
            let conv = convs[indexPath.row]
            openChat(convId: conv.id, title: conv.name, peerId: conv.peerId)
            return
        }
        let contact = contacts[indexPath.row]
        Task {
            do {
                let raw = try await AppState.shared.api.directConv(userId: contact.userId)
                let conv = Conv.make(raw)
                await MainActor.run {
                    self.openChat(convId: conv.id, title: conv.name.isEmpty ? contact.name : conv.name, peerId: contact.userId)
                }
            } catch {
                await MainActor.run {
                    let alert = UIAlertController(title: "提示", message: error.localizedDescription, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "好", style: .default))
                    self.present(alert, animated: true)
                }
            }
        }
    }
}
