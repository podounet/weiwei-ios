import UIKit
import SafariServices

/// 主界面（对齐 Android）：微信 / 通讯录 / 发现 / 我，四个底部 Tab
final class MainViewController: UIViewController, WsListener {
    private let header = makeLabel("微信", size: 20, color: Theme.text, weight: .bold)
    private let headerBar = UIView()
    private let convTable = UITableView(frame: .zero, style: .plain)
    private let contactTable = UITableView(frame: .zero, style: .plain)
    private let discoverScroll = UIScrollView()
    private let discoverStack = UIStackView()
    private let meScroll = UIScrollView()
    private let meStack = UIStackView()
    private let tabBar = UIStackView()
    private let messageTab = UIButton(type: .system)
    private let contactsTab = UIButton(type: .system)
    private let discoverTab = UIButton(type: .system)
    private let meTab = UIButton(type: .system)

    private var convs: [Conv] = []
    private var contacts: [Contact] = []
    private var currentTab = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.pageBg
        buildUI()
        AppState.shared.ws.addListener(self)
        AppState.shared.afterLogin()
        loadConvs()
        loadContacts()
    }

    // MARK: - UI

    private func buildUI() {
        // 顶部标题栏（白底 54）
        headerBar.backgroundColor = Theme.header
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        header.translatesAutoresizingMaskIntoConstraints = false
        let headerLine = UIView()
        headerLine.backgroundColor = Theme.line
        headerLine.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(header)
        headerBar.addSubview(headerLine)

        let searchBtn = iconButton("magnifyingglass", action: #selector(searchTapped))
        let addBtn = iconButton("plus", action: #selector(addTapped))
        headerBar.addSubview(searchBtn)
        headerBar.addSubview(addBtn)
        view.addSubview(headerBar)

        // 会话列表
        convTable.backgroundColor = Theme.card
        convTable.translatesAutoresizingMaskIntoConstraints = false
        convTable.dataSource = self
        convTable.delegate = self
        convTable.register(ConvCell.self, forCellReuseIdentifier: ConvCell.reuseId)
        convTable.rowHeight = 72
        convTable.separatorInset = UIEdgeInsets(top: 0, left: 74, bottom: 0, right: 0)
        convTable.tableFooterView = UIView()
        let convSkeleton = SkeletonView(frame: .zero)
        convSkeleton.translatesAutoresizingMaskIntoConstraints = true
        convSkeleton.frame = CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 432)
        convTable.backgroundView = convSkeleton
        view.addSubview(convTable)

        // 通讯录
        contactTable.backgroundColor = Theme.card
        contactTable.translatesAutoresizingMaskIntoConstraints = false
        contactTable.dataSource = self
        contactTable.delegate = self
        contactTable.register(ContactCell.self, forCellReuseIdentifier: ContactCell.reuseId)
        contactTable.rowHeight = 66
        contactTable.tableFooterView = UIView()
        let contactSkeleton = SkeletonView(frame: .zero)
        contactSkeleton.frame = CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 396)
        contactTable.backgroundView = contactSkeleton
        contactTable.isHidden = true
        view.addSubview(contactTable)

        // 发现
        discoverScroll.backgroundColor = Theme.pageBg
        discoverScroll.translatesAutoresizingMaskIntoConstraints = false
        discoverScroll.isHidden = true
        discoverStack.axis = .vertical
        discoverStack.spacing = 0
        discoverStack.translatesAutoresizingMaskIntoConstraints = false
        discoverScroll.addSubview(discoverStack)
        view.addSubview(discoverScroll)
        buildDiscover()

        // 我
        meScroll.backgroundColor = Theme.pageBg
        meScroll.translatesAutoresizingMaskIntoConstraints = false
        meScroll.isHidden = true
        meStack.axis = .vertical
        meStack.spacing = 0
        meStack.translatesAutoresizingMaskIntoConstraints = false
        meScroll.addSubview(meStack)
        view.addSubview(meScroll)
        buildMe()

        // 底部 Tab
        tabBar.axis = .horizontal
        tabBar.distribution = .fillEqually
        tabBar.backgroundColor = Theme.card
        tabBar.translatesAutoresizingMaskIntoConstraints = false
        let tabs: [(UIButton, String, String)] = [
            (messageTab, "微信", "message.fill"),
            (contactsTab, "通讯录", "person.2.fill"),
            (discoverTab, "发现", "safari.fill"),
            (meTab, "我", "person.crop.circle.fill")
        ]
        for (index, item) in tabs.enumerated() {
            let button = item.0
            button.tag = index
            button.setTitle(item.1, for: .normal)
            button.setImage(UIImage(systemName: item.2), for: .normal)
            button.titleLabel?.font = UIFont.systemFont(ofSize: 10, weight: .medium)
            button.tintColor = Theme.sub
            button.setTitleColor(Theme.sub, for: .normal)
            button.addTarget(self, action: #selector(tabTapped(_:)), for: .touchUpInside)
            if #available(iOS 15.0, *) {
                var config = UIButton.Configuration.plain()
                config.imagePlacement = .top
                config.imagePadding = 2
                config.title = item.1
                config.baseForegroundColor = Theme.sub
                config.background.backgroundColor = .clear
                button.configuration = config
                button.titleLabel?.font = UIFont.systemFont(ofSize: 10, weight: .medium)
            }
            tabBar.addArrangedSubview(button)
        }
        let tabLine = UIView()
        tabLine.backgroundColor = Theme.line
        tabLine.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tabBar)
        view.addSubview(tabLine)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            headerBar.topAnchor.constraint(equalTo: safe.topAnchor),
            headerBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: 54),
            header.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: 16),
            header.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            addBtn.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -6),
            addBtn.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            addBtn.widthAnchor.constraint(equalToConstant: 42),
            addBtn.heightAnchor.constraint(equalToConstant: 42),
            searchBtn.trailingAnchor.constraint(equalTo: addBtn.leadingAnchor, constant: -4),
            searchBtn.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            searchBtn.widthAnchor.constraint(equalToConstant: 42),
            searchBtn.heightAnchor.constraint(equalToConstant: 42),
            headerLine.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor),
            headerLine.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor),
            headerLine.bottomAnchor.constraint(equalTo: headerBar.bottomAnchor),
            headerLine.heightAnchor.constraint(equalToConstant: 0.5),

            convTable.topAnchor.constraint(equalTo: headerBar.bottomAnchor),
            convTable.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            convTable.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            convTable.bottomAnchor.constraint(equalTo: tabLine.topAnchor),
            contactTable.topAnchor.constraint(equalTo: convTable.topAnchor),
            contactTable.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contactTable.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contactTable.bottomAnchor.constraint(equalTo: convTable.bottomAnchor),
            discoverScroll.topAnchor.constraint(equalTo: convTable.topAnchor),
            discoverScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            discoverScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            discoverScroll.bottomAnchor.constraint(equalTo: convTable.bottomAnchor),
            discoverStack.topAnchor.constraint(equalTo: discoverScroll.contentLayoutGuide.topAnchor),
            discoverStack.leadingAnchor.constraint(equalTo: discoverScroll.contentLayoutGuide.leadingAnchor),
            discoverStack.trailingAnchor.constraint(equalTo: discoverScroll.contentLayoutGuide.trailingAnchor),
            discoverStack.bottomAnchor.constraint(equalTo: discoverScroll.contentLayoutGuide.bottomAnchor),
            discoverStack.widthAnchor.constraint(equalTo: discoverScroll.frameLayoutGuide.widthAnchor),
            meScroll.topAnchor.constraint(equalTo: convTable.topAnchor),
            meScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            meScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            meScroll.bottomAnchor.constraint(equalTo: convTable.bottomAnchor),
            meStack.topAnchor.constraint(equalTo: meScroll.contentLayoutGuide.topAnchor),
            meStack.leadingAnchor.constraint(equalTo: meScroll.contentLayoutGuide.leadingAnchor),
            meStack.trailingAnchor.constraint(equalTo: meScroll.contentLayoutGuide.trailingAnchor),
            meStack.bottomAnchor.constraint(equalTo: meScroll.contentLayoutGuide.bottomAnchor),
            meStack.widthAnchor.constraint(equalTo: meScroll.frameLayoutGuide.widthAnchor),
            tabLine.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tabLine.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tabLine.heightAnchor.constraint(equalToConstant: 0.5),
            tabLine.bottomAnchor.constraint(equalTo: tabBar.topAnchor),
            tabBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tabBar.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            tabBar.heightAnchor.constraint(equalToConstant: 52)
        ])
        selectTab(0)
    }

    private func iconButton(_ symbol: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: symbol), for: .normal)
        button.tintColor = Theme.text
        button.addTarget(self, action: action, for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }

    @objc private func tabTapped(_ sender: UIButton) { selectTab(sender.tag) }

    private func selectTab(_ index: Int) {
        currentTab = index
        convTable.isHidden = index != 0
        contactTable.isHidden = index != 1
        discoverScroll.isHidden = index != 2
        meScroll.isHidden = index != 3
        header.text = index == 0 ? "微信" : index == 1 ? "通讯录" : index == 2 ? "发现" : ""
        headerBar.isHidden = index == 3
        let buttons = [messageTab, contactsTab, discoverTab, meTab]
        let titles = ["微信", "通讯录", "发现", "我"]
        let symbols = ["message.fill", "person.2.fill", "safari.fill", "person.crop.circle.fill"]
        for (i, button) in buttons.enumerated() {
            let color = i == index ? Theme.brand : Theme.sub
            if #available(iOS 15.0, *), button.configuration != nil {
                var config = button.configuration!
                config.title = titles[i]
                config.image = UIImage(systemName: symbols[i])
                config.baseForegroundColor = color
                button.configuration = config
            } else {
                button.setTitle(titles[i], for: .normal)
                button.setImage(UIImage(systemName: symbols[i]), for: .normal)
                button.setTitleColor(color, for: .normal)
                button.tintColor = color
            }
        }
        if index == 0 { loadConvs() }
        if index == 1 { loadContacts() }
        if index == 3 { rebuildMeHeader() }
    }

    // MARK: - 发现

    private func buildDiscover() {
        discoverStack.addArrangedSubview(discoverHero())
        discoverStack.addArrangedSubview(discoverRow("朋友圈", "photo.on.rectangle", #selector(openMoments)))
        discoverStack.addArrangedSubview(discoverRow("游戏", "gamecontroller.fill", #selector(openGame)))
        discoverStack.addArrangedSubview(discoverRow("在线视频", "play.rectangle.fill", #selector(openVideoPortal)))
        discoverStack.addArrangedSubview(discoverRow("微维直播", "video.badge.waveform", #selector(openLive)))
        discoverStack.addArrangedSubview(discoverRow("公告", "megaphone.fill", #selector(openAnnouncements)))
        let footer = UIView()
        footer.heightAnchor.constraint(equalToConstant: 20).isActive = true
        discoverStack.addArrangedSubview(footer)
    }

    private func discoverHero() -> UIView {
        let card = UIView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.layer.cornerRadius = 18
        card.layer.masksToBounds = true
        let gradient = CAGradientLayer()
        gradient.colors = [Theme.brand.cgColor, Theme.brandDark.cgColor]
        gradient.startPoint = CGPoint(x: 0, y: 0)
        gradient.endPoint = CGPoint(x: 1, y: 1)
        gradient.frame = CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width - 24, height: 128)
        card.layer.insertSublayer(gradient, at: 0)
        card.layer.setValue(gradient, forKey: "gradient")

        let title = makeLabel("发现", size: 22, color: .white, weight: .bold)
        let sub = makeLabel("游戏 · 在线视频 · 微维直播 · 朋友圈", size: 12, color: UIColor(white: 1, alpha: 0.85))
        title.translatesAutoresizingMaskIntoConstraints = false
        sub.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(title)
        card.addSubview(sub)

        let chips = UIStackView()
        chips.axis = .horizontal
        chips.spacing = 8
        chips.translatesAutoresizingMaskIntoConstraints = false
        for (name, action) in [("游戏", #selector(openGame)),
                               ("在线视频", #selector(openVideoPortal)),
                               ("微维直播", #selector(openLive))] {
            let chip = UIButton(type: .system)
            chip.setTitle(name, for: .normal)
            chip.setTitleColor(.white, for: .normal)
            chip.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .medium)
            chip.backgroundColor = UIColor(white: 1, alpha: 0.22)
            chip.layer.cornerRadius = 14
            chip.contentEdgeInsets = UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
            chip.addTarget(self, action: action, for: .touchUpInside)
            chips.addArrangedSubview(chip)
        }
        card.addSubview(chips)

        // 用容器包裹，保证外边距
        let wrap = UIView()
        wrap.translatesAutoresizingMaskIntoConstraints = false
        card.translatesAutoresizingMaskIntoConstraints = false
        wrap.addSubview(card)
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: wrap.topAnchor, constant: 12),
            card.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 12),
            card.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -12),
            card.bottomAnchor.constraint(equalTo: wrap.bottomAnchor, constant: -8),
            card.heightAnchor.constraint(equalToConstant: 128),
            title.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            title.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            sub.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 4),
            sub.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            chips.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            chips.topAnchor.constraint(equalTo: sub.bottomAnchor, constant: 12),
            chips.heightAnchor.constraint(equalToConstant: 28)
        ])
        wrap.layoutIfNeeded()
        gradient.frame = card.bounds
        card.layer.setValue(gradient, forKey: "gradient")
        return wrap
    }

    private func discoverRow(_ title: String, _ symbol: String, _ action: Selector) -> UIView {
        let wrap = UIView()
        wrap.translatesAutoresizingMaskIntoConstraints = false
        let row = UIButton(type: .system)
        row.backgroundColor = Theme.card
        row.contentHorizontalAlignment = .left
        row.translatesAutoresizingMaskIntoConstraints = false
        row.setTitle("  " + title, for: .normal)
        row.setTitleColor(Theme.text, for: .normal)
        row.setImage(UIImage(systemName: symbol), for: .normal)
        row.tintColor = Theme.brand
        row.titleLabel?.font = UIFont.systemFont(ofSize: 16)
        row.addTarget(self, action: action, for: .touchUpInside)
        wrap.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: wrap.topAnchor, constant: 6),
            row.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -12),
            row.bottomAnchor.constraint(equalTo: wrap.bottomAnchor, constant: -6),
            row.heightAnchor.constraint(equalToConstant: 52)
        ])
        row.layer.cornerRadius = 12
        row.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        return wrap
    }

    // MARK: - 我

    private func buildMe() {
        meStack.addArrangedSubview(UIView())
        rebuildMeHeader()
        let meRows: [(String, String, Selector)] = [
            ("服务", "creditcard.fill", #selector(openWallet)),
            ("收藏", "bookmark.fill", #selector(openFavorites)),
            ("朋友圈", "photo.on.rectangle", #selector(openMoments)),
            ("通话记录", "phone.arrow.up.right.fill", #selector(openCallRecords)),
            ("消息中心", "bell.fill", #selector(openNotifications)),
            ("@我的", "at", #selector(openMentions)),
            ("公告", "megaphone.fill", #selector(openAnnouncements)),
            ("设置", "gearshape.fill", #selector(openSettings))
        ]
        for (title, icon, action) in meRows {
            meStack.addArrangedSubview(meRow(title, icon, action))
        }
        let logoutWrap = UIView()
        logoutWrap.translatesAutoresizingMaskIntoConstraints = false
        let logout = UIButton(type: .system)
        logout.setTitle("退出登录", for: .normal)
        logout.setTitleColor(Theme.badge, for: .normal)
        logout.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .medium)
        logout.backgroundColor = Theme.card
        logout.layer.cornerRadius = 12
        logout.translatesAutoresizingMaskIntoConstraints = false
        logout.addTarget(self, action: #selector(logoutTapped), for: .touchUpInside)
        logoutWrap.addSubview(logout)
        NSLayoutConstraint.activate([
            logout.topAnchor.constraint(equalTo: logoutWrap.topAnchor, constant: 20),
            logout.leadingAnchor.constraint(equalTo: logoutWrap.leadingAnchor, constant: 16),
            logout.trailingAnchor.constraint(equalTo: logoutWrap.trailingAnchor, constant: -16),
            logout.heightAnchor.constraint(equalToConstant: 48),
            logout.bottomAnchor.constraint(equalTo: logoutWrap.bottomAnchor, constant: -24)
        ])
        meStack.addArrangedSubview(logoutWrap)
        let footer = UIView()
        footer.heightAnchor.constraint(equalToConstant: 12).isActive = true
        meStack.addArrangedSubview(footer)
    }

    private func rebuildMeHeader() {
        if let old = meStack.arrangedSubviews.first(where: { $0.tag == 9100 }) {
            old.removeFromSuperview()
        }
        let card = UIView()
        card.tag = 9100
        card.backgroundColor = Theme.card
        card.translatesAutoresizingMaskIntoConstraints = false
        let user = Session.shared.user
        let avatar = makeAvatar(user?["nickname"] as? String ?? "", id: Session.shared.uid, size: 64)
        let name = makeLabel(user?["nickname"] as? String ?? "用户", size: 20, color: Theme.text, weight: .bold)
        let phone = makeLabel(user?["phone"] as? String ?? "", size: 13, color: Theme.sub)
        let idLabel = makeLabel("微维号：\(Session.shared.uid)", size: 12, color: Theme.sub)
        for v in [avatar, name, phone, idLabel] { card.addSubview(v) }
        name.translatesAutoresizingMaskIntoConstraints = false
        phone.translatesAutoresizingMaskIntoConstraints = false
        idLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: 132),
            avatar.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            avatar.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            name.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 14),
            name.topAnchor.constraint(equalTo: avatar.topAnchor, constant: 4),
            phone.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            phone.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 6),
            idLabel.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            idLabel.topAnchor.constraint(equalTo: phone.bottomAnchor, constant: 4)
        ])
        meStack.insertArrangedSubview(card, at: 1)
    }

    private func meRow(_ title: String, _ icon: String, _ action: Selector) -> UIView {
        let wrap = UIView()
        wrap.translatesAutoresizingMaskIntoConstraints = false
        let row = UIButton(type: .system)
        row.backgroundColor = Theme.card
        row.contentHorizontalAlignment = .left
        row.translatesAutoresizingMaskIntoConstraints = false
        row.setTitle("  " + title, for: .normal)
        row.setTitleColor(Theme.text, for: .normal)
        row.setImage(UIImage(systemName: icon), for: .normal)
        row.tintColor = Theme.brand
        row.titleLabel?.font = UIFont.systemFont(ofSize: 16)
        row.contentEdgeInsets = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        row.addTarget(self, action: action, for: .touchUpInside)
        wrap.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: wrap.topAnchor, constant: 2),
            row.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -12),
            row.bottomAnchor.constraint(equalTo: wrap.bottomAnchor, constant: -2),
            row.heightAnchor.constraint(equalToConstant: 52)
        ])
        row.layer.cornerRadius = 12
        return wrap
    }

    // MARK: - Actions

    @objc private func searchTapped() {
        navigationController?.pushViewController(GlobalSearchViewController(), animated: true)
    }

    @objc private func addTapped() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "发起群聊", style: .default) { _ in self.navigationController?.pushViewController(CreateGroupViewController(), animated: true) })
        sheet.addAction(UIAlertAction(title: "添加朋友", style: .default) { _ in self.navigationController?.pushViewController(AddFriendViewController(), animated: true) })
        sheet.addAction(UIAlertAction(title: "扫一扫", style: .default) { _ in self.openScanner() })
        sheet.addAction(UIAlertAction(title: "消息中心", style: .default) { _ in self.openNotifications() })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    @objc private func openMoments() { navigationController?.pushViewController(MomentsViewController(), animated: true) }
    @objc private func openWallet() { navigationController?.pushViewController(WalletViewController(), animated: true) }
    @objc private func openSettings() { navigationController?.pushViewController(SettingsViewController(), animated: true) }
    @objc private func openLive() { navigationController?.pushViewController(LiveListViewController(), animated: true) }
    @objc private func openGame() { navigationController?.pushViewController(PortalViewController(type: "game", title: "游戏"), animated: true) }
    @objc private func openVideoPortal() { navigationController?.pushViewController(PortalViewController(type: "video", title: "在线视频"), animated: true) }
    @objc private func openFavorites() { navigationController?.pushViewController(FavoritesViewController(), animated: true) }
    @objc private func openCallRecords() { navigationController?.pushViewController(CallRecordsViewController(), animated: true) }
    @objc private func openNotifications() { navigationController?.pushViewController(NotificationsViewController(), animated: true) }
    @objc private func openMentions() { navigationController?.pushViewController(MentionsViewController(), animated: true) }
    @objc private func openAnnouncements() { navigationController?.pushViewController(AnnouncementsViewController(), animated: true) }

    private func openScanner() {
        let vc = QRScannerViewController()
        vc.onResult = { [weak self] text in
            self?.handleScanText(text)
        }
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
    }

    private func handleScanText(_ text: String) {
        // 群二维码：.../join/<cid>?t=<token>
        if let joinRange = text.range(of: "/join/") {
            let rest = text[joinRange.upperBound...]
            let cidText = rest.prefix { $0.isNumber }
            var token = ""
            if let tRange = text.range(of: "?t=") {
                token = String(text[tRange.upperBound...].prefix { $0 != "&" })
            }
            if let cid = Int64(cidText) {
                Task {
                    do {
                        let r = try await AppState.shared.api.joinGroup(cid: cid, token: token)
                        let convId = (r["convId"] as? NSNumber)?.int64Value ?? cid
                        let name = r["name"] as? String ?? "群聊"
                        await MainActor.run {
                            self.showToast("已加入群聊")
                            self.navigationController?.pushViewController(
                                ChatViewController(convId: convId, title: name, peerId: 0), animated: true)
                            self.loadConvs()
                        }
                    } catch { await MainActor.run { self.showToast("加入群聊失败：\(error.localizedDescription)") } }
                }
                return
            }
        }
        // 好友二维码：.../add/<uid>
        if let addRange = text.range(of: "/add/") {
            let uidText = text[addRange.upperBound...].prefix { $0.isNumber }
            if let uid = Int64(uidText) {
                let add = AddFriendViewController()
                add.prefillUserId = uid
                navigationController?.pushViewController(add, animated: true)
                return
            }
        }
        // 纯数字视为用户 ID
        if let uid = Int64(text.trimmingCharacters(in: .whitespacesAndNewlines)), uid > 0 {
            let add = AddFriendViewController()
            add.prefillUserId = uid
            navigationController?.pushViewController(add, animated: true)
            return
        }
        // 其他：如果是网页链接就打开
        if let url = URL(string: text), url.scheme == "http" || url.scheme == "https" {
            let safari = SFSafariViewController(url: url)
            present(safari, animated: true)
            return
        }
        showToast("未识别的二维码内容：\(text)")
    }

    private func toast(_ text: String) {
        let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
        present(alert, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { alert.dismiss(animated: true) }
    }

    // MARK: - 数据

    private func loadConvs() {
        if convs.isEmpty, !PrefetchStore.convs.isEmpty {
            convs = PrefetchStore.convs
            convTable.backgroundView = nil
            convTable.reloadData()
        }
        Task {
            do {
                let raw = try await AppState.shared.api.convs()
                let list = raw.map { Conv.make($0) }
                await MainActor.run {
                    self.convs = list
                    PrefetchStore.update(convs: list)
                    self.convTable.backgroundView = nil
                    self.convTable.reloadData()
                }
            } catch { }
        }
    }

    private func loadContacts() {
        if contacts.isEmpty, !PrefetchStore.contacts.isEmpty {
            contacts = PrefetchStore.contacts
            contactTable.backgroundView = nil
            contactTable.reloadData()
        }
        Task {
            do {
                let raw = try await AppState.shared.api.contacts()
                let list = raw.map { Contact.make($0) }
                await MainActor.run {
                    self.contacts = list
                    PrefetchStore.update(contacts: list)
                    self.contactTable.backgroundView = nil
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

    func onWsEvent(_ event: [String: Any]) {
        guard currentTab == 0 else { return }
        if (event["op"] as? String) == "msg" { loadConvs() }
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
                await MainActor.run { self.toast(error.localizedDescription) }
            }
        }
    }
}
