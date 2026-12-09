import UIKit

private func pageTitleLabel(_ text: String, size: CGFloat = 16) -> UILabel {
    makeLabel(text, size: size, color: Theme.text, weight: .medium)
}

private func fmtTime(_ ms: Int64) -> String {
    guard ms > 0 else { return "" }
    let date = Date(timeIntervalSince1970: TimeInterval(ms) / 1000)
    let f = DateFormatter()
    f.dateFormat = Calendar.current.isDateInToday(date) ? "HH:mm" : "MM-dd HH:mm"
    return f.string(from: date)
}

private func emptyView(_ text: String) -> UIView {
    let label = makeLabel(text, size: 14, color: Theme.sub)
    label.textAlignment = .center
    label.frame = CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 80)
    return label
}

// MARK: - 收藏

final class FavoritesViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: .zero, style: .plain)
    private var items: [[String: Any]] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "收藏"
        view.backgroundColor = Theme.pageBg
        table.frame = view.bounds
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.dataSource = self
        table.delegate = self
        table.tableFooterView = UIView()
        table.backgroundColor = Theme.card
        view.addSubview(table)
        load()
    }

    private func load() {
        Task {
            do {
                let list = try await AppState.shared.api.favorites()
                await MainActor.run {
                    self.items = list
                    self.table.reloadData()
                    self.table.backgroundView = self.items.isEmpty ? emptyView("还没有收藏") : nil
                }
            } catch {
                await MainActor.run { self.toast(error.localizedDescription) }
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = items[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        let type = item["type"] as? String ?? "text"
        let body = item["body"] as? String ?? ""
        let from = item["from"] as? [String: Any]
        let who = from?["nickname"] as? String ?? "消息"
        cell.textLabel?.text = type == "voice" ? "[语音] \(body)" : body
        cell.textLabel?.numberOfLines = 2
        cell.detailTextLabel?.text = "\(who) · \(fmtTime((item["createdAt"] as? NSNumber)?.int64Value ?? 0))"
        cell.detailTextLabel?.textColor = Theme.sub
        return cell
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool { true }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle,
                   forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete else { return }
        let item = items[indexPath.row]
        let id = (item["id"] as? NSNumber)?.int64Value ?? 0
        Task {
            do {
                try await AppState.shared.api.deleteFavorite(id: id)
                await MainActor.run {
                    self.items.remove(at: indexPath.row)
                    self.table.deleteRows(at: [indexPath], with: .automatic)
                }
            } catch { await MainActor.run { self.toast("删除失败") } }
        }
    }

    private func toast(_ text: String) { self.showToast(text) }
}

// MARK: - 通话记录

final class CallRecordsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: .zero, style: .plain)
    private var items: [[String: Any]] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "通话记录"
        view.backgroundColor = Theme.pageBg
        table.frame = view.bounds
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.dataSource = self
        table.delegate = self
        table.tableFooterView = UIView()
        table.backgroundColor = Theme.card
        view.addSubview(table)
        load()
    }

    private func load() {
        Task {
            do {
                let list = try await AppState.shared.api.callRecords()
                await MainActor.run {
                    self.items = list
                    self.table.reloadData()
                    self.table.backgroundView = list.isEmpty ? emptyView("还没有通话记录") : nil
                }
            } catch { await MainActor.run { self.showToast(error.localizedDescription) } }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = items[indexPath.row]
        let peer = item["peer"] as? [String: Any]
        let name = peer?["nickname"] as? String ?? "用户"
        let video = (item["kind"] as? String) == "video"
        let out = (item["direction"] as? String) == "out"
        let status = item["status"] as? String ?? ""
        let dur = (item["durationSec"] as? NSNumber)?.intValue ?? 0
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = name
        var detail = (video ? "视频通话" : "语音通话") + (out ? " ↗" : " ↙")
        if dur > 0 { detail += " · \(dur)秒" }
        if status == "missed" { detail += " · 未接听" }
        cell.detailTextLabel?.text = detail + " · " + fmtTime((item["createdAt"] as? NSNumber)?.int64Value ?? 0)
        cell.detailTextLabel?.textColor = Theme.sub
        return cell
    }
}

// MARK: - 消息中心

final class NotificationsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: .zero, style: .plain)
    private var items: [[String: Any]] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "消息中心"
        view.backgroundColor = Theme.pageBg
        table.frame = view.bounds
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.dataSource = self
        table.delegate = self
        table.tableFooterView = UIView()
        table.backgroundColor = Theme.card
        view.addSubview(table)
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "全部已读", style: .plain,
                                                            target: self, action: #selector(readAll))
        load()
    }

    private func load() {
        Task {
            do {
                let list = try await AppState.shared.api.notifications()
                await MainActor.run {
                    self.items = list
                    self.table.reloadData()
                    self.table.backgroundView = list.isEmpty ? emptyView("没有新消息") : nil
                }
            } catch { await MainActor.run { self.showToast(error.localizedDescription) } }
        }
    }

    @objc private func readAll() {
        Task {
            do {
                try await AppState.shared.api.markNotificationsRead(all: true)
                await MainActor.run { self.load() }
            } catch { await MainActor.run { self.showToast("操作失败") } }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = items[indexPath.row]
        let kind = item["kind"] as? String ?? ""
        let from = item["from"] as? [String: Any]
        let who = from?["nickname"] as? String ?? ""
        let text = item["text"] as? String ?? ""
        let unread = !((item["read"] as? Bool) ?? false)
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = (unread ? "🔴 " : "") + (who.isEmpty ? kind : who)
        cell.textLabel?.font = UIFont.systemFont(ofSize: 15, weight: unread ? .semibold : .regular)
        cell.detailTextLabel?.text = text + " · " + fmtTime((item["createdAt"] as? NSNumber)?.int64Value ?? 0)
        cell.detailTextLabel?.numberOfLines = 2
        cell.detailTextLabel?.textColor = Theme.sub
        return cell
    }
}

// MARK: - 公告

final class AnnouncementsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: .zero, style: .plain)
    private var items: [[String: Any]] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "公告"
        view.backgroundColor = Theme.pageBg
        table.frame = view.bounds
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.dataSource = self
        table.delegate = self
        table.tableFooterView = UIView()
        table.backgroundColor = Theme.card
        view.addSubview(table)
        load()
    }

    private func load() {
        Task {
            do {
                let list = try await AppState.shared.api.announcements()
                await MainActor.run {
                    self.items = list
                    self.table.reloadData()
                    self.table.backgroundView = list.isEmpty ? emptyView("暂无公告") : nil
                }
            } catch { await MainActor.run { self.showToast(error.localizedDescription) } }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = items[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = item["title"] as? String ?? "公告"
        cell.textLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        let body = (item["text"] as? String) ?? (item["body"] as? String) ?? ""
        cell.detailTextLabel?.text = body + "\n" + fmtTime((item["createdAt"] as? NSNumber)?.int64Value ?? 0)
        cell.detailTextLabel?.numberOfLines = 3
        cell.detailTextLabel?.textColor = Theme.sub
        return cell
    }
}

// MARK: - @我的

final class MentionsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: .zero, style: .plain)
    private var items: [[String: Any]] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "@我的"
        view.backgroundColor = Theme.pageBg
        table.frame = view.bounds
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.dataSource = self
        table.delegate = self
        table.tableFooterView = UIView()
        table.backgroundColor = Theme.card
        view.addSubview(table)
        load()
    }

    private func load() {
        Task {
            do {
                let list = try await AppState.shared.api.mentions()
                await MainActor.run {
                    self.items = list
                    self.table.reloadData()
                    self.table.backgroundView = list.isEmpty ? emptyView("还没有人 @ 你") : nil
                }
            } catch { await MainActor.run { self.showToast(error.localizedDescription) } }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = items[indexPath.row]
        let from = item["from"] as? [String: Any]
        let who = from?["nickname"] as? String ?? "有人"
        let conv = item["convName"] as? String ?? "群聊"
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = "\(who) 在「\(conv)」@了你"
        cell.detailTextLabel?.text = (item["body"] as? String ?? "") + " · "
            + fmtTime((item["createdAt"] as? NSNumber)?.int64Value ?? 0)
        cell.detailTextLabel?.numberOfLines = 2
        cell.detailTextLabel?.textColor = Theme.sub
        return cell
    }
}

// MARK: - 添加朋友

final class AddFriendViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    var prefillUserId: Int64 = 0
    private let idField = UITextField()
    private let messageField = UITextField()
    private let table = UITableView(frame: .zero, style: .plain)
    private var requests: [[String: Any]] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "添加朋友"
        view.backgroundColor = Theme.pageBg

        let form = UIStackView()
        form.axis = .vertical
        form.spacing = 8
        form.translatesAutoresizingMaskIntoConstraints = false
        idField.placeholder = "对方用户 ID（数字）"
        messageField.placeholder = "验证消息（可选）"
        for field in [idField, messageField] {
            field.backgroundColor = Theme.card
            field.layer.cornerRadius = 8
            field.font = UIFont.systemFont(ofSize: 15)
            field.heightAnchor.constraint(equalToConstant: 44).isActive = true
            field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 1))
            field.leftViewMode = .always
            form.addArrangedSubview(field)
        }
        idField.keyboardType = .numberPad
        if prefillUserId > 0 { idField.text = String(prefillUserId) }
        let add = UIButton(type: .system)
        add.setTitle("加为好友", for: .normal)
        add.setTitleColor(.white, for: .normal)
        add.backgroundColor = Theme.brand
        add.layer.cornerRadius = 8
        add.heightAnchor.constraint(equalToConstant: 44).isActive = true
        add.addTarget(self, action: #selector(addTapped), for: .touchUpInside)
        form.addArrangedSubview(add)
        view.addSubview(form)

        table.translatesAutoresizingMaskIntoConstraints = false
        table.dataSource = self
        table.delegate = self
        table.tableFooterView = UIView()
        table.backgroundColor = .clear
        view.addSubview(table)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            form.topAnchor.constraint(equalTo: safe.topAnchor, constant: 16),
            form.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            form.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            table.topAnchor.constraint(equalTo: form.bottomAnchor, constant: 12),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        loadRequests()
    }

    private func loadRequests() {
        Task {
            do {
                let list = try await AppState.shared.api.friendRequests()
                await MainActor.run { self.requests = list; self.table.reloadData() }
            } catch { }
        }
    }

    @objc private func addTapped() {
        guard let uid = Int64(idField.text?.trimmingCharacters(in: .whitespaces) ?? "") , uid > 0 else {
            showToast("请输入正确的用户 ID")
            return
        }
        let message = messageField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "你好"
        Task {
            do {
                try await AppState.shared.api.addFriend(userId: uid, message: message)
                await MainActor.run {
                    self.showToast("好友申请已发送")
                    self.idField.text = ""
                    self.messageField.text = ""
                    self.loadRequests()
                }
            } catch { await MainActor.run { self.showToast(error.localizedDescription) } }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { requests.count }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        requests.isEmpty ? nil : "好友申请"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = requests[indexPath.row]
        let from = item["from"] as? [String: Any]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = from?["nickname"] as? String ?? "用户"
        cell.detailTextLabel?.text = item["message"] as? String ?? ""
        cell.detailTextLabel?.textColor = Theme.sub
        let accept = UIButton(type: .system)
        accept.setTitle("接受", for: .normal)
        accept.setTitleColor(Theme.brand, for: .normal)
        accept.frame = CGRect(x: 0, y: 0, width: 60, height: 32)
        accept.tag = indexPath.row
        accept.addTarget(self, action: #selector(acceptTapped(_:)), for: .touchUpInside)
        cell.accessoryView = accept
        return cell
    }

    @objc private func acceptTapped(_ sender: UIButton) {
        guard sender.tag < requests.count else { return }
        let id = (requests[sender.tag]["id"] as? NSNumber)?.int64Value ?? 0
        Task {
            do {
                try await AppState.shared.api.acceptFriendRequest(id: id)
                await MainActor.run { self.showToast("已添加"); self.loadRequests() }
            } catch { await MainActor.run { self.showToast("操作失败") } }
        }
    }
}

// MARK: - 发起群聊

final class CreateGroupViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let nameField = UITextField()
    private let table = UITableView(frame: .zero, style: .plain)
    private var contacts: [Contact] = []
    private var selected = Set<Int64>()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "发起群聊"
        view.backgroundColor = Theme.pageBg

        nameField.placeholder = "群聊名称"
        nameField.backgroundColor = Theme.card
        nameField.layer.cornerRadius = 8
        nameField.font = UIFont.systemFont(ofSize: 15)
        nameField.heightAnchor.constraint(equalToConstant: 44).isActive = true
        nameField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 1))
        nameField.leftViewMode = .always
        nameField.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(nameField)

        let create = UIButton(type: .system)
        create.setTitle("创建群聊", for: .normal)
        create.setTitleColor(.white, for: .normal)
        create.backgroundColor = Theme.brand
        create.layer.cornerRadius = 8
        create.translatesAutoresizingMaskIntoConstraints = false
        create.addTarget(self, action: #selector(createTapped), for: .touchUpInside)
        view.addSubview(create)

        table.translatesAutoresizingMaskIntoConstraints = false
        table.dataSource = self
        table.delegate = self
        table.tableFooterView = UIView()
        table.backgroundColor = Theme.card
        view.addSubview(table)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            nameField.topAnchor.constraint(equalTo: safe.topAnchor, constant: 12),
            nameField.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            nameField.trailingAnchor.constraint(equalTo: create.leadingAnchor, constant: -8),
            create.centerYAnchor.constraint(equalTo: nameField.centerYAnchor),
            create.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            create.widthAnchor.constraint(equalToConstant: 88),
            create.heightAnchor.constraint(equalToConstant: 44),
            table.topAnchor.constraint(equalTo: nameField.bottomAnchor, constant: 12),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        load()
    }

    private func load() {
        Task {
            do {
                let raw = try await AppState.shared.api.contacts()
                await MainActor.run { self.contacts = raw.map { Contact.make($0) }; self.table.reloadData() }
            } catch { }
        }
    }

    @objc private func createTapped() {
        let name = nameField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !selected.isEmpty else { showToast("请至少选择一个成员"); return }
        let groupName = name.isEmpty ? "群聊" : name
        Task {
            do {
                let raw = try await AppState.shared.api.createGroup(name: groupName, memberIds: Array(selected))
                let conv = Conv.make(raw["conv"] as? [String: Any] ?? raw)
                await MainActor.run {
                    self.showToast("群聊已创建")
                    let chat = ChatViewController(convId: conv.id, title: conv.name, peerId: 0)
                    self.navigationController?.pushViewController(chat, animated: true)
                }
            } catch { await MainActor.run { self.showToast("创建失败：\(error.localizedDescription)") } }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { contacts.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let contact = contacts[indexPath.row]
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.textLabel?.text = contact.name
        cell.imageView?.image = UIImage(systemName: "person.crop.square.fill")
        cell.imageView?.tintColor = UIUtil.avatarColor(contact.userId)
        cell.accessoryType = selected.contains(contact.userId) ? .checkmark : .none
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let uid = contacts[indexPath.row].userId
        if selected.contains(uid) { selected.remove(uid) } else { selected.insert(uid) }
        tableView.reloadRows(at: [indexPath], with: .none)
    }
}

// MARK: - 通用 toast

extension UIViewController {
    func showToast(_ text: String) {
        let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
        present(alert, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { alert.dismiss(animated: true) }
    }
}
