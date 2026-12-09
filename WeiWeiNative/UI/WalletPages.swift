import UIKit

/// 转账：选择/输入好友 ID，输入金额与备注，调用 /api/wallet/transfer。
final class TransferViewController: UIViewController {
    private let input = UITextField()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "转账"
        view.backgroundColor = Theme.bg

        let card = UIView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 12
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)

        let userField = makeField("对方用户 ID")
        let amountField = makeField("金额（元）")
        amountField.keyboardType = .decimalPad
        let noteField = makeField("备注（可选）")
        let stack = UIStackView(arrangedSubviews: [userField, amountField, noteField])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        fields = [userField, amountField, noteField]

        let button = UIButton(type: .system)
        button.setTitle("确认转账", for: .normal)
        button.setTitleColor(.white, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        button.backgroundColor = Theme.green
        button.layer.cornerRadius = 22
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(confirmTapped), for: .touchUpInside)
        view.addSubview(button)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: safe.topAnchor, constant: 16),
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
            button.topAnchor.constraint(equalTo: card.bottomAnchor, constant: 18),
            button.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            button.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            button.heightAnchor.constraint(equalToConstant: 46)
        ])
    }

    private var fields: [UITextField] = []

    private func makeField(_ placeholder: String) -> UITextField {
        let field = UITextField()
        field.placeholder = placeholder
        field.backgroundColor = Theme.bg
        field.layer.cornerRadius = 10
        field.font = UIFont.systemFont(ofSize: 15)
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        field.leftViewMode = .always
        field.heightAnchor.constraint(equalToConstant: 44).isActive = true
        return field
    }

    @objc private func confirmTapped() {
        guard fields.count == 3 else { return }
        let uid = Int64(fields[0].text ?? "") ?? 0
        let amount = Double(fields[1].text ?? "") ?? 0
        let note = fields[2].text ?? ""
        let fen = Int64((amount * 100).rounded())
        guard uid > 0 else { toast("请输入对方用户 ID"); return }
        guard fen > 0 else { toast("请输入正确金额"); return }
        Task {
            do {
                _ = try await AppState.shared.api.transfer(toUserId: uid, amountFen: fen, note: note)
                await MainActor.run {
                    self.toast("转账成功")
                    self.navigationController?.popViewController(animated: true)
                }
            } catch {
                await MainActor.run { self.toast(error.localizedDescription) }
            }
        }
    }

    private func toast(_ text: String) {
        let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
        present(alert, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { alert.dismiss(animated: true) }
    }
}

/// 发红包：选择会话 → 金额/个数/祝福语 → /api/wallet/redpacket。
final class RedPacketViewController: UIViewController {
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var convs: [Conv] = []
    private var selected: Conv?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "发红包"
        view.backgroundColor = Theme.bg
        table.frame = view.bounds
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.dataSource = self
        table.delegate = self
        table.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        view.addSubview(table)
        loadConvs()
    }

    private func loadConvs() {
        Task {
            let list = ((try? await AppState.shared.api.convs()) ?? []).map { Conv.make($0) }
            await MainActor.run {
                self.convs = list
                self.table.reloadData()
            }
        }
    }

    private func configure() {
        let alert = UIAlertController(title: "发红包到「\(selected?.name ?? "")」", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "总金额（元）"; $0.keyboardType = .decimalPad }
        alert.addTextField { $0.placeholder = "红包个数"; $0.keyboardType = .numberPad }
        alert.addTextField { $0.placeholder = "祝福语（可选）" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "塞钱进红包", style: .default) { [weak self] _ in
            guard let self = self, let conv = self.selected else { return }
            let amount = Double(alert.textFields?[0].text ?? "") ?? 0
            let count = Int(alert.textFields?[1].text ?? "") ?? 1
            let greeting = alert.textFields?[2].text ?? ""
            let fen = Int64((amount * 100).rounded())
            guard fen > 0, count > 0 else { self.toast("金额或个数不正确"); return }
            Task {
                do {
                    _ = try await AppState.shared.api.createRedPacket(convId: conv.id, totalFen: fen, count: count, greeting: greeting)
                    await MainActor.run {
                        self.toast("红包已发出")
                        self.navigationController?.popViewController(animated: true)
                    }
                } catch {
                    await MainActor.run { self.toast(error.localizedDescription) }
                }
            }
        })
        present(alert, animated: true)
    }

    private func toast(_ text: String) {
        let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
        present(alert, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { alert.dismiss(animated: true) }
    }
}

extension RedPacketViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { convs.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var config = cell.defaultContentConfiguration()
        config.text = convs[indexPath.row].name
        config.secondaryText = convs[indexPath.row].type == "group" ? "群聊" : "单聊"
        cell.contentConfiguration = config
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        selected = convs[indexPath.row]
        configure()
    }
}

/// VIP 会员：黄金/铂金/钻石，可按月购买。
final class VipViewController: UIViewController {
    private let prices: [Int: Int] = [1: 10, 2: 30, 3: 60]
    private let names: [Int: String] = [1: "黄金会员", 2: "铂金会员", 3: "钻石会员"]
    private let expires = makeLabel("", size: 13, color: Theme.sub)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "VIP 会员"
        view.backgroundColor = Theme.bg

        let header = UIView()
        header.backgroundColor = Theme.green
        header.layer.cornerRadius = 14
        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)
        let titleLabel = makeLabel("微维 VIP", size: 20, color: .white, weight: .bold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(titleLabel)
        expires.textColor = UIColor.white.withAlphaComponent(0.9)
        expires.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(expires)

        var cards: [UIView] = []
        for level in 1...3 {
            let card = UIView()
            card.backgroundColor = Theme.card
            card.layer.cornerRadius = 12
            card.translatesAutoresizingMaskIntoConstraints = false
            let name = makeLabel(names[level] ?? "VIP", size: 16, color: Theme.text, weight: .semibold)
            let price = makeLabel("\(prices[level] ?? 0) 元/月", size: 14, color: Theme.sub)
            let buy = UIButton(type: .system)
            buy.setTitle("购买", for: .normal)
            buy.setTitleColor(.white, for: .normal)
            buy.backgroundColor = Theme.green
            buy.layer.cornerRadius = 15
            buy.tag = level
            buy.addTarget(self, action: #selector(buyTapped(_:)), for: .touchUpInside)
            [name, price, buy].forEach {
                $0.translatesAutoresizingMaskIntoConstraints = false
                card.addSubview($0)
            }
            NSLayoutConstraint.activate([
                name.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
                name.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
                price.leadingAnchor.constraint(equalTo: name.leadingAnchor),
                price.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 4),
                price.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
                buy.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
                buy.centerYAnchor.constraint(equalTo: card.centerYAnchor),
                buy.widthAnchor.constraint(equalToConstant: 72),
                buy.heightAnchor.constraint(equalToConstant: 30)
            ])
            cards.append(card)
        }
        let stack = UIStackView(arrangedSubviews: cards)
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: safe.topAnchor, constant: 14),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            header.heightAnchor.constraint(equalToConstant: 100),
            titleLabel.topAnchor.constraint(equalTo: header.topAnchor, constant: 22),
            titleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 18),
            expires.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            expires.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6),
            stack.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14)
        ])
        loadStatus()
    }

    private func loadStatus() {
        Task {
            if let w = try? await AppState.shared.api.wallet() {
                let level = (w["vipLevel"] as? NSNumber)?.intValue ?? 0
                let expire = (w["vipExpire"] as? NSNumber)?.int64Value ?? 0
                await MainActor.run {
                    self.expires.text = level > 0
                        ? "当前：\(self.names[level] ?? "VIP")，有效期至 \(UIUtil.timeText(expire))"
                        : "当前未开通会员"
                }
            }
        }
    }

    @objc private func buyTapped(_ sender: UIButton) {
        let level = sender.tag
        let alert = UIAlertController(title: "购买\(names[level] ?? "VIP")", message: "选择时长", preferredStyle: .actionSheet)
        for months in [1, 3, 12] {
            let price = (prices[level] ?? 0) * months
            alert.addAction(UIAlertAction(title: "\(months) 个月（\(price) 元）", style: .default) { [weak self] _ in
                self?.buy(level: level, months: months)
            })
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = sender
            pop.sourceRect = sender.bounds
        }
        present(alert, animated: true)
    }

    private func buy(level: Int, months: Int) {
        Task {
            do {
                _ = try await AppState.shared.api.buyVip(level: level, months: months)
                await MainActor.run {
                    self.loadStatus()
                    let done = UIAlertController(title: nil, message: "购买成功", preferredStyle: .alert)
                    self.present(done, animated: true)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { done.dismiss(animated: true) }
                }
            } catch {
                await MainActor.run {
                    let alert = UIAlertController(title: nil, message: error.localizedDescription, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "好", style: .default))
                    self.present(alert, animated: true)
                }
            }
        }
    }
}

/// 邀请返佣：邀请码、邀请链接、已邀请人数、累计返佣与邀请明细。
final class InviteViewController: UIViewController {
    private let codeLabel = makeLabel("加载中…", size: 18, color: Theme.green, weight: .bold)
    private let countLabel = makeLabel("", size: 14, color: Theme.text)
    private let rebateLabel = makeLabel("", size: 14, color: Theme.text)
    private let invitedLabel = makeLabel("", size: 13, color: Theme.sub)
    private var shareURL = "https://www.wivcc.xyz"
    private var shareText = "邀请你加入微维"

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "邀请返佣"
        view.backgroundColor = Theme.bg

        let card = UIView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 14
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)

        let title = makeLabel("邀请好友加入微维", size: 18, color: Theme.text, weight: .bold)
        codeLabel.numberOfLines = 1
        countLabel.text = "已邀请：0 人"
        rebateLabel.text = "累计返佣：¥0.00"
        invitedLabel.numberOfLines = 0
        let rules = makeLabel("""
        返佣规则
        · 好友通过你的邀请码/链接注册，即成为你的被邀请人；
        · 被邀请人充值或购买 VIP 时，你获得 10% 返佣；
        · 返佣直接计入钱包余额，可在「钱包 → 流水」查看。
        """, size: 13, color: Theme.sub)
        rules.numberOfLines = 0
        let copy = UIButton(type: .system)
        copy.setTitle("复制邀请链接", for: .normal)
        copy.setTitleColor(.white, for: .normal)
        copy.backgroundColor = Theme.green
        copy.layer.cornerRadius = 20
        copy.addTarget(self, action: #selector(copyTapped), for: .touchUpInside)
        let share = UIButton(type: .system)
        share.setTitle("分享给好友", for: .normal)
        share.setTitleColor(Theme.green, for: .normal)
        share.backgroundColor = Theme.bg
        share.layer.cornerRadius = 20
        share.addTarget(self, action: #selector(shareTapped), for: .touchUpInside)

        [title, codeLabel, countLabel, rebateLabel, invitedLabel, rules, copy, share].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview($0)
        }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: safe.topAnchor, constant: 16),
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            title.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            title.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            codeLabel.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 10),
            codeLabel.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            codeLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            countLabel.topAnchor.constraint(equalTo: codeLabel.bottomAnchor, constant: 8),
            countLabel.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            rebateLabel.centerYAnchor.constraint(equalTo: countLabel.centerYAnchor),
            rebateLabel.leadingAnchor.constraint(equalTo: countLabel.trailingAnchor, constant: 16),
            invitedLabel.topAnchor.constraint(equalTo: countLabel.bottomAnchor, constant: 6),
            invitedLabel.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            invitedLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            rules.topAnchor.constraint(equalTo: invitedLabel.bottomAnchor, constant: 14),
            rules.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            rules.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            copy.topAnchor.constraint(equalTo: rules.bottomAnchor, constant: 16),
            copy.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            copy.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            copy.heightAnchor.constraint(equalToConstant: 42),
            share.topAnchor.constraint(equalTo: copy.bottomAnchor, constant: 10),
            share.leadingAnchor.constraint(equalTo: copy.leadingAnchor),
            share.trailingAnchor.constraint(equalTo: copy.trailingAnchor),
            share.heightAnchor.constraint(equalToConstant: 42),
            share.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16)
        ])
        load()
    }

    private func load() {
        Task {
            do {
                let d = try await AppState.shared.api.inviteMe()
                let code = d["code"] as? String ?? ""
                let url = d["url"] as? String ?? shareURL
                let count = (d["invitedCount"] as? NSNumber)?.intValue ?? 0
                let rebate = (d["rebateFen"] as? NSNumber)?.int64Value ?? 0
                let rate = (d["rate"] as? NSNumber)?.intValue ?? 10
                let invited = d["invited"] as? [[String: Any]] ?? []
                await MainActor.run {
                    self.codeLabel.text = "我的邀请码：\(code)"
                    self.countLabel.text = "已邀请：\(count) 人 · 返佣比例 \(rate)%"
                    self.rebateLabel.text = String(format: "累计返佣：¥%.2f", Double(rebate) / 100.0)
                    self.shareURL = url
                    self.shareText = "邀请你加入微维，注册时填邀请码 \(code)：\(url)"
                    if invited.isEmpty {
                        self.invitedLabel.text = "还没有被邀请人，把链接分享给好友吧"
                    } else {
                        let lines = invited.prefix(10).map { item -> String in
                            let name = item["nickname"] as? String ?? "用户"
                            let at = (item["createdAt"] as? NSNumber)?.int64Value ?? 0
                            return "\(name) · \(UIUtil.timeText(at))"
                        }
                        self.invitedLabel.text = "邀请明细：" + lines.joined(separator: "，")
                    }
                }
            } catch {
                await MainActor.run {
                    self.codeLabel.text = "邀请信息加载失败"
                    self.countLabel.text = error.localizedDescription
                }
            }
        }
    }

    @objc private func copyTapped() {
        UIPasteboard.general.string = shareText
        let alert = UIAlertController(title: nil, message: "邀请链接已复制", preferredStyle: .alert)
        present(alert, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { alert.dismiss(animated: true) }
    }

    @objc private func shareTapped() {
        let sheet = UIActivityViewController(activityItems: [shareText], applicationActivities: nil)
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }
}
