import UIKit

/// 原生直播列表：进行中的直播 + 我要开播。
final class LiveListViewController: UIViewController {
    private let table = UITableView(frame: .zero, style: .plain)
    private var items: [[String: Any]] = []
    private let emptyLabel = makeLabel("当前没有直播，点右上角「我要开播」开始第一场", size: 14, color: Theme.sub)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "微维直播"
        view.backgroundColor = Theme.bg
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "我要开播", style: .plain,
                                                            target: self, action: #selector(startTapped))
        table.frame = view.bounds
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.backgroundColor = .clear
        table.register(LiveListCell.self, forCellReuseIdentifier: LiveListCell.reuseId)
        table.dataSource = self
        table.delegate = self
        let skeleton = SkeletonView(frame: CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 420))
        table.backgroundView = skeleton
        view.addSubview(table)
        emptyLabel.textAlignment = .center
        emptyLabel.frame = CGRect(x: 20, y: 160, width: view.bounds.width - 40, height: 40)
        view.addSubview(emptyLabel)
        load()
    }

    private func load() {
        Task {
            let list = (try? await AppState.shared.api.lives()) ?? []
            await MainActor.run {
                self.items = list
                self.emptyLabel.isHidden = !list.isEmpty
                self.table.backgroundView = nil
                self.table.reloadData()
            }
        }
    }

    @objc private func startTapped() {
        let alert = UIAlertController(title: "开始直播", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "直播标题" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "开始", style: .default) { [weak self] _ in
            let title = alert.textFields?.first?.text ?? "我的微维直播"
            Task {
                do {
                    let live = try await AppState.shared.api.liveStart(title: title)
                    let id = (live["id"] as? NSNumber)?.int64Value ?? 0
                    await MainActor.run { self?.openRoom(id: id, title: title, owner: true) }
                } catch {
                    await MainActor.run {
                        let box = UIAlertController(title: nil, message: error.localizedDescription, preferredStyle: .alert)
                        box.addAction(UIAlertAction(title: "好", style: .default))
                        self?.present(box, animated: true)
                    }
                }
            }
        })
        present(alert, animated: true)
    }

    private func openRoom(id: Int64, title: String, owner: Bool) {
        let room = LiveRoomViewController(liveId: id, title: title, owner: owner)
        room.modalPresentationStyle = .fullScreen
        present(room, animated: true)
    }
}

extension LiveListViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: LiveListCell.reuseId, for: indexPath) as! LiveListCell
        cell.bind(items[indexPath.row])
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = items[indexPath.row]
        let id = (item["id"] as? NSNumber)?.int64Value ?? 0
        openRoom(id: id, title: item["title"] as? String ?? "直播", owner: false)
    }
}

final class LiveListCell: UITableViewCell {
    static let reuseId = "LiveListCell"
    private let cover = UIImageView()
    private let titleLabel = makeLabel("", size: 16, color: Theme.text, weight: .semibold)
    private let subLabel = makeLabel("", size: 12, color: Theme.sub)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = Theme.card
        cover.backgroundColor = UIColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1)
        cover.layer.cornerRadius = 8
        cover.layer.masksToBounds = true
        cover.contentMode = .scaleAspectFill
        cover.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        subLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(cover)
        contentView.addSubview(titleLabel)
        contentView.addSubview(subLabel)
        NSLayoutConstraint.activate([
            cover.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            cover.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            cover.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
            cover.widthAnchor.constraint(equalToConstant: 104),
            cover.heightAnchor.constraint(equalToConstant: 64),
            titleLabel.leadingAnchor.constraint(equalTo: cover.trailingAnchor, constant: 10),
            titleLabel.topAnchor.constraint(equalTo: cover.topAnchor, constant: 4),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            subLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func bind(_ item: [String: Any]) {
        titleLabel.text = "🔴 " + (item["title"] as? String ?? "直播")
        let owner = (item["owner"] as? [String: Any])?["nickname"] as? String ?? "主播"
        let at = (item["createdAt"] as? NSNumber)?.int64Value ?? 0
        subLabel.text = owner + " · " + UIUtil.timeText(at)
        cover.image = nil
        if let raw = item["coverUrl"] as? String, let url = URL(string: raw, relativeTo: AppConfig.baseURL) {
            URLSession.shared.dataTask(with: url) { data, _, _ in
                guard let data = data, let img = UIImage(data: data) else { return }
                DispatchQueue.main.async { self.cover.image = img }
            }.resume()
        }
    }
}
