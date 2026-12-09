import UIKit

/// 钱包：余额、充值、提现、订单与流水。
final class WalletViewController: UIViewController {
    private let balanceLabel = makeLabel("0.00", size: 34, color: .white, weight: .bold)
    private let vipLabel = makeLabel("普通用户", size: 13, color: UIColor.white.withAlphaComponent(0.85))
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var txs: [[String: Any]] = []
    private var orders: [[String: Any]] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "钱包"
        view.backgroundColor = Theme.bg
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "订单", style: .plain,
                                                            target: self, action: #selector(showOrders))

        let card = UIView()
        card.backgroundColor = Theme.green
        card.layer.cornerRadius = 16
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)
        balanceLabel.translatesAutoresizingMaskIntoConstraints = false
        vipLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(balanceLabel)
        card.addSubview(vipLabel)

        let recharge = UIButton(type: .system)
        recharge.setTitle("充值", for: .normal)
        recharge.setTitleColor(Theme.green, for: .normal)
        recharge.backgroundColor = .white
        recharge.layer.cornerRadius = 18
        recharge.addTarget(self, action: #selector(rechargeTapped), for: .touchUpInside)
        recharge.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(recharge)

        let withdraw = UIButton(type: .system)
        withdraw.setTitle("提现", for: .normal)
        withdraw.setTitleColor(Theme.green, for: .normal)
        withdraw.backgroundColor = .white
        withdraw.layer.cornerRadius = 18
        withdraw.addTarget(self, action: #selector(withdrawTapped), for: .touchUpInside)
        withdraw.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(withdraw)

        let actions = UIStackView()
        actions.axis = .horizontal
        actions.distribution = .fillEqually
        actions.spacing = 8
        actions.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(actions)
        let entries: [(String, Selector)] = [
            ("转账", #selector(openTransfer)),
            ("发红包", #selector(openRedPacket)),
            ("VIP", #selector(openVip)),
            ("邀请返佣", #selector(openInvite))
        ]
        for entry in entries {
            let button = UIButton(type: .system)
            button.setTitle(entry.0, for: .normal)
            button.setTitleColor(Theme.text, for: .normal)
            button.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .medium)
            button.backgroundColor = Theme.card
            button.layer.cornerRadius = 10
            button.addTarget(self, action: entry.1, for: .touchUpInside)
            actions.addArrangedSubview(button)
        }

        table.translatesAutoresizingMaskIntoConstraints = false
        table.backgroundColor = Theme.bg
        table.dataSource = self
        table.delegate = self
        table.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        view.addSubview(table)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: safe.topAnchor, constant: 12),
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            card.heightAnchor.constraint(equalToConstant: 150),
            balanceLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            balanceLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 24),
            vipLabel.leadingAnchor.constraint(equalTo: balanceLabel.leadingAnchor),
            vipLabel.topAnchor.constraint(equalTo: balanceLabel.bottomAnchor, constant: 2),
            recharge.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            recharge.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
            recharge.widthAnchor.constraint(equalToConstant: 88),
            recharge.heightAnchor.constraint(equalToConstant: 36),
            withdraw.leadingAnchor.constraint(equalTo: recharge.trailingAnchor, constant: 10),
            withdraw.centerYAnchor.constraint(equalTo: recharge.centerYAnchor),
            withdraw.widthAnchor.constraint(equalToConstant: 88),
            withdraw.heightAnchor.constraint(equalToConstant: 36),
            actions.topAnchor.constraint(equalTo: card.bottomAnchor, constant: 10),
            actions.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            actions.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            actions.heightAnchor.constraint(equalToConstant: 44),
            table.topAnchor.constraint(equalTo: actions.bottomAnchor, constant: 8),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: safe.bottomAnchor)
        ])
        load()
    }

    private func load() {
        Task {
            do {
                let w = try await AppState.shared.api.wallet()
                let txsRaw = w["txs"] as? [[String: Any]] ?? []
                let ordersRaw = w["orders"] as? [[String: Any]] ?? []
                await MainActor.run {
                    let fen = (w["balanceFen"] as? NSNumber)?.int64Value ?? 0
                    self.balanceLabel.text = String(format: "%.2f", Double(fen) / 100.0)
                    let vip = (w["vipLevel"] as? NSNumber)?.intValue ?? 0
                    self.vipLabel.text = vip > 0 ? "VIP \(vip)" : "普通用户"
                    self.txs = txsRaw
                    self.orders = ordersRaw
                    self.table.reloadData()
                }
            } catch { }
        }
    }

    @objc private func openTransfer() {
        navigationController?.pushViewController(TransferViewController(), animated: true)
    }

    @objc private func openRedPacket() {
        navigationController?.pushViewController(RedPacketViewController(), animated: true)
    }

    @objc private func openVip() {
        navigationController?.pushViewController(VipViewController(), animated: true)
    }

    @objc private func openInvite() {
        navigationController?.pushViewController(InviteViewController(), animated: true)
    }

    @objc private func rechargeTapped() {
        promptAmount(title: "充值金额（元）") { fen in
            Task {
                do {
                    _ = try await AppState.shared.api.recharge(amountFen: fen)
                    await MainActor.run { self.toast("充值订单已创建，请等待确认") }
                } catch {
                    await MainActor.run { self.toast(error.localizedDescription) }
                }
            }
        }
    }

    @objc private func withdrawTapped() {
        let alert = UIAlertController(title: "提现", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "金额（元）"; $0.keyboardType = .decimalPad }
        alert.addTextField { $0.placeholder = "收款地址（可选）" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "提交", style: .default) { [weak self] _ in
            let amount = Double(alert.textFields?.first?.text ?? "") ?? 0
            let address = alert.textFields?.last?.text ?? ""
            let fen = Int64((amount * 100).rounded())
            guard fen > 0 else { return }
            Task {
                do {
                    _ = try await AppState.shared.api.withdraw(amountFen: fen, address: address)
                    await MainActor.run { self?.toast("提现申请已提交") }
                } catch {
                    await MainActor.run { self?.toast(error.localizedDescription) }
                }
            }
        })
        present(alert, animated: true)
    }

    @objc private func showOrders() {
        Task {
            let list = (try? await AppState.shared.api.orders()) ?? []
            await MainActor.run {
                let text = list.isEmpty ? "暂无订单" : list.map { o -> String in
                    let amount = (o["amountFen"] as? NSNumber)?.int64Value ?? 0
                    let status = o["status"] as? String ?? ""
                    return String(format: "%.2f 元 · %@", Double(amount) / 100.0, status)
                }.joined(separator: "\n")
                let alert = UIAlertController(title: "我的订单", message: text, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "好", style: .default))
                self.present(alert, animated: true)
            }
        }
    }

    private func promptAmount(title: String, completion: @escaping (Int64) -> Void) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "如 10.00"; $0.keyboardType = .decimalPad }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
            let amount = Double(alert.textFields?.first?.text ?? "") ?? 0
            let fen = Int64((amount * 100).rounded())
            if fen > 0 { completion(fen) }
        })
        present(alert, animated: true)
    }

    private func toast(_ text: String) {
        let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
        present(alert, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { alert.dismiss(animated: true) }
    }
}

extension WalletViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        max(1, txs.count)
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { "钱包流水" }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var config = cell.defaultContentConfiguration()
        if txs.isEmpty {
            config.text = "暂无流水"
            config.secondaryText = nil
        } else {
            let tx = txs[indexPath.row]
            let delta = (tx["deltaFen"] as? NSNumber)?.int64Value ?? 0
            config.text = tx["title"] as? String ?? (tx["kind"] as? String ?? "流水")
            config.secondaryText = String(format: "%@%.2f 元", delta >= 0 ? "+" : "", Double(delta) / 100.0)
        }
        cell.contentConfiguration = config
        return cell
    }
}
