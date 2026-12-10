import UIKit
import SafariServices

/// 游戏 / 在线视频 Portal：从 /api/portal?type= 拉取条目，点击内嵌浏览器打开
final class PortalViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let type: String
    private let pageTitle: String
    private let table = UITableView(frame: .zero, style: .plain)
    private var items: [[String: Any]] = []

    init(type: String, title: String) {
        self.type = type
        self.pageTitle = title
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = pageTitle
        view.backgroundColor = Theme.pageBg
        table.frame = view.bounds
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.dataSource = self
        table.delegate = self
        table.tableFooterView = UIView()
        table.backgroundColor = Theme.card
        table.rowHeight = 68
        view.addSubview(table)
        load()
    }

    private func load() {
        Task {
            do {
                let list = try await AppState.shared.api.portal(type: type)
                await MainActor.run {
                    self.items = list
                    self.table.reloadData()
                    if list.isEmpty {
                        let label = makeLabel("暂无内容", size: 14, color: Theme.sub)
                        label.textAlignment = .center
                        label.frame = CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 80)
                        self.table.backgroundView = label
                    }
                }
            } catch {
                await MainActor.run { self.showToast(error.localizedDescription) }
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = items[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        let url = item["url"] as? String ?? ""
        cell.textLabel?.text = item["title"] as? String ?? "内容"
        cell.textLabel?.font = UIFont.systemFont(ofSize: 16, weight: .medium)
        cell.detailTextLabel?.text = item["desc"] as? String ?? hostOf(url)
        cell.detailTextLabel?.textColor = Theme.sub
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = items[indexPath.row]
        guard let raw = item["url"] as? String, let url = URL(string: raw) else {
            showToast("无效链接")
            return
        }
        if url.scheme == "http" || url.scheme == "https" {
            let safari = SFSafariViewController(url: url)
            present(safari, animated: true)
        } else {
            UIApplication.shared.open(url)
        }
    }

    private func hostOf(_ url: String) -> String {
        guard let u = URL(string: url), let host = u.host else { return url }
        return host
    }
}

/// 全局搜索：联系人 / 群聊 / 消息
final class GlobalSearchViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate {
    private let searchBar = UISearchBar()
    private let table = UITableView(frame: .zero, style: .plain)
    private struct Row {
        let kind: Int // 0 联系人 1 群聊 2 消息
        let title: String
        let subtitle: String
        let id: Int64
    }
    private var rows: [Row] = []
    private var searchTask: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "搜索"
        view.backgroundColor = Theme.pageBg
        searchBar.placeholder = "搜索联系人 / 群聊 / 消息"
        searchBar.delegate = self
        searchBar.searchBarStyle = .minimal
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchBar)

        table.translatesAutoresizingMaskIntoConstraints = false
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 60
        table.tableFooterView = UIView()
        table.backgroundColor = Theme.card
        view.addSubview(table)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            searchBar.topAnchor.constraint(equalTo: safe.topAnchor),
            searchBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            searchBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.topAnchor.constraint(equalTo: searchBar.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        searchTask?.cancel()
        guard !q.isEmpty else {
            rows = []
            table.reloadData()
            return
        }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            if Task.isCancelled { return }
            do {
                let r = try await AppState.shared.api.globalSearch(q)
                var list: [Row] = []
                for item in (r["contacts"] as? [[String: Any]] ?? []) {
                    let nickname = item["nickname"] as? String ?? "用户"
                    let remark = item["remark"] as? String ?? ""
                    list.append(Row(kind: 0, title: nickname,
                                    subtitle: remark.isEmpty ? "联系人" : "备注：\(remark)",
                                    id: (item["id"] as? NSNumber)?.int64Value ?? 0))
                }
                for item in (r["groups"] as? [[String: Any]] ?? []) {
                    list.append(Row(kind: 1, title: item["name"] as? String ?? "群聊",
                                    subtitle: "群聊",
                                    id: (item["id"] as? NSNumber)?.int64Value ?? 0))
                }
                for item in (r["messages"] as? [[String: Any]] ?? []) {
                    list.append(Row(kind: 2, title: item["body"] as? String ?? "",
                                    subtitle: "聊天记录",
                                    id: (item["convId"] as? NSNumber)?.int64Value ?? 0))
                }
                await MainActor.run {
                    self.rows = list
                    self.table.reloadData()
                    if list.isEmpty {
                        let label = makeLabel("没有找到结果", size: 14, color: Theme.sub)
                        label.textAlignment = .center
                        label.frame = CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 80)
                        self.table.backgroundView = label
                    } else {
                        self.table.backgroundView = nil
                    }
                }
            } catch {
                await MainActor.run { self.showToast(error.localizedDescription) }
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = rows[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        let icon: String
        switch row.kind {
        case 0: icon = "person.crop.circle.fill"
        case 1: icon = "person.3.fill"
        default: icon = "text.bubble.fill"
        }
        cell.imageView?.image = UIImage(systemName: icon)
        cell.imageView?.tintColor = Theme.brand
        cell.textLabel?.text = row.title
        cell.detailTextLabel?.text = row.subtitle
        cell.detailTextLabel?.textColor = Theme.sub
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let row = rows[indexPath.row]
        if row.kind == 0 {
            Task {
                do {
                    let raw = try await AppState.shared.api.directConv(userId: row.id)
                    let conv = Conv.make(raw)
                    await MainActor.run {
                        self.navigationController?.pushViewController(
                            ChatViewController(convId: conv.id, title: conv.name, peerId: row.id),
                            animated: true)
                    }
                } catch { await MainActor.run { self.showToast("打开会话失败") } }
            }
        } else if row.kind == 1 {
            navigationController?.pushViewController(
                ChatViewController(convId: row.id, title: row.title, peerId: 0), animated: true)
        } else {
            navigationController?.pushViewController(
                ChatViewController(convId: row.id, title: "聊天记录", peerId: 0), animated: true)
        }
    }
}
