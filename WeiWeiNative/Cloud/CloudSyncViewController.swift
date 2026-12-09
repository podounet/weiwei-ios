import UIKit
import CoreImage

/// 云端同步 / 迁移中心（iOS 端与 Android 对齐）
/// 包含：图片滤镜预设、视频歌单、迁移记录、命令模板、迁移包（导出/导入/二维码）
final class CloudSyncViewController: UIViewController {
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var history: [[String: Any]] = []
    private var statusLabel = UILabel()

    private let presetKey = "image_filter_presets"
    private let playlistKey = "video_playlists"
    private let historyKey = "migration_history"
    private let templatesKey = "rename_templates"

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "云端同步与迁移"
        view.backgroundColor = .systemGroupedBackground
        table.dataSource = self
        table.delegate = self
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        loadHistory()
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "刷新", style: .plain,
                                                           target: self, action: #selector(refreshTapped))
    }

    private let rows: [(String, String)] = [
        ("图片滤镜预设", "上传 / 同步 / 导出"),
        ("视频歌单", "上传 / 同步"),
        ("迁移记录", "上传 / 同步 / 导出 / 导入"),
        ("口令备注", "上传 / 同步"),
        ("备注模板", "上传 / 同步"),
        ("迁移包", "导出 / 导入 / 二维码"),
        ("迁移口令缓存", "本地加密缓存管理")
    ]

    @objc private func refreshTapped() {
        loadHistory()
        table.reloadData()
    }

    private func loadHistory() {
        history = (UserDefaults.standard.array(forKey: historyKey) as? [[String: Any]]) ?? []
    }

    private func defaults() -> UserDefaults { .standard }

    // MARK: - 预设

    private func presetActions() {
        let sheet = UIAlertController(title: "图片滤镜预设", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "上传到云端", style: .default) { _ in self.uploadPresets() })
        sheet.addAction(UIAlertAction(title: "从云端同步", style: .default) { _ in self.syncPresets() })
        sheet.addAction(UIAlertAction(title: "导出为文本", style: .default) { _ in self.exportPresets() })
        sheet.addAction(UIAlertAction(title: "导入文本", style: .default) { _ in self.importPresets() })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        presentSheet(sheet)
    }

    private func uploadPresets() {
        let list = (defaults().array(forKey: presetKey) as? [[String: Any]]) ?? []
        guard !list.isEmpty else { toast("还没有预设"); return }
        Task {
            do {
                _ = try await AppState.shared.api.presetsPut(list)
                await MainActor.run { self.toast("已上传 \(list.count) 个预设") }
            } catch {
                await MainActor.run { self.toast("上传失败：\(error.localizedDescription)") }
            }
        }
    }

    private func syncPresets() {
        Task {
            do {
                let resp = try await AppState.shared.api.presetsGet()
                let cloud = resp["presets"] as? [[String: Any]] ?? []
                var local = (self.defaults().array(forKey: self.presetKey) as? [[String: Any]]) ?? []
                var changed = 0
                for item in cloud {
                    let name = item["name"] as? String ?? ""
                    if name.isEmpty { continue }
                    let cloudTs = (item["ts"] as? NSNumber)?.int64Value ?? 0
                    if let i = local.firstIndex(where: { ($0["name"] as? String) == name }) {
                        let localTs = (local[i]["ts"] as? NSNumber)?.int64Value ?? 0
                        if cloudTs >= localTs { local[i] = item; changed += 1 }
                    } else {
                        local.append(item); changed += 1
                    }
                }
                self.defaults().set(local, forKey: self.presetKey)
                await MainActor.run { self.toast("已同步 \(changed) 个预设") }
            } catch {
                await MainActor.run { self.toast("同步失败：\(error.localizedDescription)") }
            }
        }
    }

    private func exportPresets() {
        let list = (defaults().array(forKey: presetKey) as? [[String: Any]]) ?? []
        guard let data = try? JSONSerialization.data(withJSONObject: list),
              let text = String(data: data, encoding: .utf8) else { return }
        shareText("微维图片滤镜预设：\(text)")
    }

    private func importPresets() {
        askText(title: "导入预设", hint: "粘贴预设 JSON（[ 开头）") { text in
            guard let data = text.data(using: .utf8),
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                self.toast("JSON 格式不正确"); return
            }
            var local = (self.defaults().array(forKey: self.presetKey) as? [[String: Any]]) ?? []
            var names = Set(local.compactMap { $0["name"] as? String })
            var added = 0
            for item in arr {
                var item = item
                let name = item["name"] as? String ?? "预设"
                if names.contains(name) { item["name"] = name + "-导入" }
                names.insert(item["name"] as? String ?? name)
                local.append(item); added += 1
            }
            self.defaults().set(local, forKey: self.presetKey)
            self.toast("已导入 \(added) 个预设")
        }
    }

    // MARK: - 歌单

    private func playlistActions() {
        let sheet = UIAlertController(title: "视频歌单", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "上传到云端", style: .default) { _ in self.uploadPlaylists() })
        sheet.addAction(UIAlertAction(title: "从云端同步", style: .default) { _ in self.syncPlaylists() })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        presentSheet(sheet)
    }

    private func localPlaylists() -> [String: [[String: Any]]] {
        (defaults().dictionary(forKey: playlistKey) as? [String: [[String: Any]]]) ?? [:]
    }

    private func uploadPlaylists() {
        let local = localPlaylists()
        guard !local.isEmpty else { toast("还没有歌单"); return }
        var lists: [[String: Any]] = []
        for (name, urls) in local {
            lists.append(["name": name, "urls": urls.compactMap { $0["url"] as? String },
                          "ts": (urls.first?["ts"] as? NSNumber)?.int64Value ?? 0])
        }
        Task {
            do {
                _ = try await AppState.shared.api.playlistsPut(lists)
                await MainActor.run { self.toast("已上传 \(lists.count) 个歌单") }
            } catch {
                await MainActor.run { self.toast("上传失败") }
            }
        }
    }

    private func syncPlaylists() {
        Task {
            do {
                let resp = try await AppState.shared.api.playlistsGet()
                let cloud = resp["lists"] as? [[String: Any]] ?? []
                var local = self.localPlaylists()
                var changed = 0
                for item in cloud {
                    let name = item["name"] as? String ?? ""
                    guard !name.isEmpty else { continue }
                    let urls = (item["urls"] as? [String] ?? []).map { ["url": $0, "ts": item["ts"] ?? 0] }
                    let cloudTs = (item["ts"] as? NSNumber)?.int64Value ?? 0
                    if let current = local[name], let first = current.first,
                       let localTs = first["ts"] as? NSNumber, localTs.int64Value > cloudTs {
                        continue
                    }
                    local[name] = urls
                    changed += 1
                }
                self.defaults().set(local, forKey: self.playlistKey)
                await MainActor.run { self.toast("已同步 \(changed) 个歌单") }
            } catch {
                await MainActor.run { self.toast("同步失败") }
            }
        }
    }

    // MARK: - 迁移记录

    private func historyActions() {
        let sheet = UIAlertController(title: "迁移记录（\(history.count) 条）", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "上传到云端（按条）", style: .default) { _ in self.uploadHistory() })
        sheet.addAction(UIAlertAction(title: "从云端同步", style: .default) { _ in self.syncHistory() })
        sheet.addAction(UIAlertAction(title: "导出记录", style: .default) { _ in self.exportHistory() })
        sheet.addAction(UIAlertAction(title: "导入记录", style: .default) { _ in self.importHistory() })
        sheet.addAction(UIAlertAction(title: "清空记录", style: .destructive) { _ in
            self.defaults().removeObject(forKey: self.historyKey)
            self.history = []
            self.table.reloadData()
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        presentSheet(sheet)
    }

    private func uploadHistory() {
        guard !history.isEmpty else { toast("没有可上传的迁移记录"); return }
        Task {
            do {
                for chunk in history.chunks(of: 3) {
                    _ = try await AppState.shared.api.migrationHistoryAppend(chunk)
                }
                await MainActor.run { self.toast("已上传 \(self.history.count) 条迁移记录") }
            } catch {
                await MainActor.run { self.toast("上传中断：\(error.localizedDescription)") }
            }
        }
    }

    private func syncHistory() {
        Task {
            do {
                let resp = try await AppState.shared.api.migrationHistoryGet()
                let cloud = resp["history"] as? [[String: Any]] ?? []
                var local = (self.defaults().array(forKey: self.historyKey) as? [[String: Any]]) ?? history
                var keys = Set(local.map { "\(($0["ts"] as? NSNumber)?.int64Value ?? 0)|\($0["type"] as? String ?? "")|\($0["code"] as? String ?? "")" })
                var added = 0
                for item in cloud {
                    let key = "\(item["ts"] as? NSNumber ?? 0)|\(item["type"] as? String ?? "")|\(item["code"] as? String ?? "")"
                    if !keys.contains(key) { local.append(item); keys.insert(key); added += 1 }
                }
                local.sort { (($0["ts"] as? NSNumber)?.int64Value ?? 0) > (($1["ts"] as? NSNumber)?.int64Value ?? 0) }
                let merged = Array(local.prefix(20))
                self.defaults().set(merged, forKey: self.historyKey)
                await MainActor.run {
                    self.history = merged
                    self.table.reloadData()
                    self.toast("已同步迁移记录，新增 \(added) 条")
                }
            } catch {
                await MainActor.run { self.toast("同步失败") }
            }
        }
    }

    private func exportHistory() {
        guard let data = try? JSONSerialization.data(withJSONObject: history),
              let text = String(data: data, encoding: .utf8) else { return }
        shareText("微维迁移记录：\(text)")
    }

    private func importHistory() {
        askText(title: "导入迁移记录", hint: "粘贴记录 JSON（[ 开头）") { text in
            guard let data = text.data(using: .utf8),
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                self.toast("JSON 格式不正确"); return
            }
            var local = self.history
            var keys = Set(local.map { "\(($0["ts"] as? NSNumber)?.int64Value ?? 0)|\($0["type"] as? String ?? "")|\($0["code"] as? String ?? "")" })
            var added = 0
            for item in arr {
                let key = "\(item["ts"] as? NSNumber ?? 0)|\(item["type"] as? String ?? "")|\(item["code"] as? String ?? "")"
                if keys.contains(key) { continue }
                keys.insert(key); local.insert(item, at: 0); added += 1
            }
            self.defaults().set(Array(local.prefix(20)), forKey: self.historyKey)
            self.loadHistory()
            self.table.reloadData()
            self.toast("已导入 \(added) 条记录")
        }
    }

    // MARK: - 口令备注

    private func pwdNameActions() {
        let sheet = UIAlertController(title: "口令备注（仅同步指纹与备注，不同步口令）", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "上传备注", style: .default) { _ in self.uploadPwdNames() })
        sheet.addAction(UIAlertAction(title: "同步备注", style: .default) { _ in self.syncPwdNames() })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        presentSheet(sheet)
    }

    private func localPwdNames() -> [[String: Any]] {
        (defaults().array(forKey: "pwd_name_cache") as? [[String: Any]]) ?? []
    }

    private func uploadPwdNames() {
        let names = localPwdNames()
        guard !names.isEmpty else { toast("还没有缓存口令备注"); return }
        Task {
            do {
                _ = try await AppState.shared.api.pwdNamesPut(names)
                await MainActor.run { self.toast("已上传 \(names.count) 条备注") }
            } catch {
                await MainActor.run { self.toast("上传失败") }
            }
        }
    }

    private func syncPwdNames() {
        Task {
            do {
                let resp = try await AppState.shared.api.pwdNamesGet()
                let cloud = resp["names"] as? [[String: Any]] ?? []
                var local = self.localPwdNames()
                var map: [String: Int] = [:]
                for (i, item) in local.enumerated() {
                    if let fp = item["fp"] as? String { map[fp] = i }
                }
                var applied = 0
                for item in cloud {
                    guard let fp = item["fp"] as? String else { continue }
                    if let i = map[fp] {
                        let localTs = (local[i]["ts"] as? NSNumber)?.int64Value ?? 0
                        let cloudTs = (item["ts"] as? NSNumber)?.int64Value ?? 0
                        if cloudTs >= localTs { local[i] = item; applied += 1 }
                    }
                }
                self.defaults().set(local, forKey: "pwd_name_cache")
                await MainActor.run { self.toast("已同步 \(applied) 条备注") }
            } catch {
                await MainActor.run { self.toast("同步失败") }
            }
        }
    }

    // MARK: - 模板

    private func templateActions() {
        let sheet = UIAlertController(title: "备注模板", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "上传模板", style: .default) { _ in self.uploadTemplates() })
        sheet.addAction(UIAlertAction(title: "同步模板", style: .default) { _ in self.syncTemplates() })
        sheet.addAction(UIAlertAction(title: "编辑模板列表", style: .default) { _ in self.editTemplates() })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        presentSheet(sheet)
    }

    private func localTemplates() -> [String] {
        (defaults().array(forKey: templatesKey) as? [String]) ?? []
    }

    private func uploadTemplates() {
        let list = localTemplates()
        guard !list.isEmpty else { toast("还没有模板"); return }
        Task {
            do {
                _ = try await AppState.shared.api.templatesPut(list)
                await MainActor.run { self.toast("已上传 \(list.count) 个模板") }
            } catch {
                await MainActor.run { self.toast("上传失败") }
            }
        }
    }

    private func syncTemplates() {
        Task {
            do {
                let resp = try await AppState.shared.api.templatesGet()
                let cloud = resp["templates"] as? [String] ?? []
                var local = self.localTemplates()
                var seen = Set(local)
                var added = 0
                for tpl in cloud where !tpl.isEmpty {
                    if seen.insert(tpl).inserted { local.append(tpl); added += 1 }
                }
                self.defaults().set(local, forKey: self.templatesKey)
                await MainActor.run { self.toast("已同步模板，新增 \(added) 个") }
            } catch {
                await MainActor.run { self.toast("同步失败") }
            }
        }
    }

    private func editTemplates() {
        let alert = UIAlertController(title: "模板列表", message: "每行一个模板；支持 {device} {date} {time} {index}",
                                      preferredStyle: .alert)
        alert.addTextField { tf in
            tf.text = self.localTemplates().joined(separator: "\n")
            tf.placeholder = "{device} {date} #{index}"
        }
        alert.addAction(UIAlertAction(title: "保存", style: .default) { _ in
            let text = alert.textFields?.first?.text ?? ""
            let list = text.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            self.defaults().set(list, forKey: self.templatesKey)
            self.toast("已保存 \(list.count) 个模板")
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    // MARK: - 迁移包

    private func bundleActions() {
        let sheet = UIAlertController(title: "迁移包（预设 + 歌单 + 迁移记录 + 模板）", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "导出迁移包（分享）", style: .default) { _ in self.exportBundle() })
        sheet.addAction(UIAlertAction(title: "生成迁移二维码", style: .default) { _ in self.makeQrBundle() })
        sheet.addAction(UIAlertAction(title: "导入迁移包（粘贴）", style: .default) { _ in self.importBundleDialog() })
        sheet.addAction(UIAlertAction(title: "从链接导入", style: .default) { _ in self.importBundleFromLink() })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        presentSheet(sheet)
    }

    private func buildBundle() -> [String: Any] {
        [
            "presets": (defaults().array(forKey: presetKey) as? [[String: Any]]) ?? [],
            "playlists": localPlaylists(),
            "history": history,
            "templates": localTemplates()
        ]
    }

    private func exportBundle() {
        guard let data = try? JSONSerialization.data(withJSONObject: buildBundle()),
              let text = String(data: data, encoding: .utf8) else { return }
        askPassword(title: "导出迁移包", message: "可设置口令加密（留空则不加密）") { password in
            if password.isEmpty {
                self.shareText("微维迁移包：\(text)")
                self.appendHistory(type: "导出迁移包", encrypted: false)
                return
            }
            self.confirmWeakPassword(password) {
                do {
                    let encrypted = try MigrationCrypto.encrypt(text, password: password)
                    self.shareText("微维迁移包：" + encrypted)
                    var item: [String: Any] = [
                        "type": "导出迁移包", "ts": Int(Date().timeIntervalSince1970 * 1000),
                        "presets": (self.defaults().array(forKey: self.presetKey) as? [[String: Any]])?.count ?? 0,
                        "playlists": self.localPlaylists().count,
                        "encrypted": true,
                        "pwd_fp": MigrationCrypto.fingerprint(password)
                    ]
                    var local = self.history
                    local.insert(item, at: 0)
                    self.history = Array(local.prefix(20))
                    self.defaults().set(self.history, forKey: self.historyKey)
                    self.table.reloadData()
                } catch {
                    self.toast("加密失败：\(error.localizedDescription)")
                }
            }
        }
    }

    private func makeQrBundle() {
        guard let data = try? JSONSerialization.data(withJSONObject: buildBundle()),
              let text = String(data: data, encoding: .utf8) else { return }
        askPassword(title: "生成迁移二维码", message: "可设置口令加密（留空则不加密）") { password in
            var payload = text
            var fingerprint = ""
            if !password.isEmpty {
                do {
                    payload = try MigrationCrypto.encrypt(text, password: password)
                    fingerprint = MigrationCrypto.fingerprint(password)
                } catch {
                    self.toast("加密失败")
                    return
                }
            }
            Task {
                do {
                    let r = try await AppState.shared.api.migrationUpload(payload)
                    let url = r["url"] as? String ?? ""
                    let code = r["code"] as? String ?? ""
                    await MainActor.run {
                        self.showQr(url: url, code: code)
                        var item: [String: Any] = [
                            "type": "生成二维码", "ts": Int(Date().timeIntervalSince1970 * 1000),
                            "presets": (self.defaults().array(forKey: self.presetKey) as? [[String: Any]])?.count ?? 0,
                            "playlists": self.localPlaylists().count,
                            "encrypted": !fingerprint.isEmpty,
                            "code": code
                        ]
                        if !fingerprint.isEmpty { item["pwd_fp"] = fingerprint }
                        var local = self.history
                        local.insert(item, at: 0)
                        self.history = Array(local.prefix(20))
                        self.defaults().set(self.history, forKey: self.historyKey)
                        self.table.reloadData()
                    }
                } catch {
                    await MainActor.run { self.toast("上传迁移包失败") }
                }
            }
        }
    }

    private func showQr(url: String, code: String) {
        guard let image = Self.makeQRImage(url) else { return }
        let vc = UIViewController()
        vc.view.backgroundColor = .systemBackground
        let iv = UIImageView(image: image)
        iv.contentMode = .scaleAspectFit
        iv.translatesAutoresizingMaskIntoConstraints = false
        let label = UILabel()
        label.text = "7 天内有效，其他设备可扫码导入\n短码：\(code)"
        label.numberOfLines = 0
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 12)
        label.translatesAutoresizingMaskIntoConstraints = false
        let copy = UIButton(type: .system)
        copy.setTitle("复制链接", for: .normal)
        copy.addAction(UIAction { _ in
            UIPasteboard.general.string = url
            self.toast("链接已复制")
        }, for: .touchUpInside)
        copy.translatesAutoresizingMaskIntoConstraints = false
        vc.view.addSubview(iv)
        vc.view.addSubview(label)
        vc.view.addSubview(copy)
        NSLayoutConstraint.activate([
            iv.topAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.topAnchor, constant: 30),
            iv.centerXAnchor.constraint(equalTo: vc.view.centerXAnchor),
            iv.widthAnchor.constraint(equalToConstant: 240),
            iv.heightAnchor.constraint(equalToConstant: 240),
            label.topAnchor.constraint(equalTo: iv.bottomAnchor, constant: 16),
            label.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor, constant: 20),
            label.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor, constant: -20),
            copy.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 16),
            copy.centerXAnchor.constraint(equalTo: vc.view.centerXAnchor)
        ])
        present(vc, animated: true)
    }

    static func makeQRImage(_ text: String) -> UIImage? {
        let data = Data(text.utf8)
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let cg = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    private func importBundleDialog() {
        askText(title: "导入迁移包", hint: "粘贴迁移包 JSON") { text in
            self.handleIncomingBundle(text, code: nil)
        }
    }

    private func importBundleFromLink() {
        askText(title: "从链接导入", hint: "粘贴迁移二维码链接") { text in
            guard let range = text.range(of: "/migration/bundle/") else {
                self.toast("链接格式不正确"); return
            }
            let code = String(text[range.upperBound...]).components(separatedBy: "?").first ?? ""
            Task {
                do {
                    let r = try await AppState.shared.api.migrationDownload(code: code)
                    let data = r["data"] as? String ?? ""
                    await MainActor.run { self.handleIncomingBundle(data, code: code) }
                } catch {
                    await MainActor.run { self.toast("下载迁移包失败或已过期") }
                }
            }
        }
    }

    /// 处理导入内容：明文直接导入；加密包弹口令输入（最多 5 次）
    private func handleIncomingBundle(_ text: String, code: String?, attempts: Int = 0) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let jsonStart = trimmed.firstIndex(of: "{").map { String(trimmed[$0...]) } ?? trimmed
        if !MigrationCrypto.isEncrypted(jsonStart) {
            applyBundle(jsonStart)
            if let code = code {
                Task { try? await AppState.shared.api.migrationDelete(code: code) }
            }
            return
        }
        if attempts >= 5 {
            toast("错误次数过多，已取消导入")
            return
        }
        askPassword(title: attempts == 0 ? "迁移包已加密" : "口令错误，请重试（剩余 \(5 - attempts) 次）",
                    message: "请输入迁移包口令", allowEmpty: false) { password in
            do {
                let plain = try MigrationCrypto.decrypt(jsonStart, password: password)
                self.applyBundle(plain)
                if let code = code {
                    Task { try? await AppState.shared.api.migrationDelete(code: code) }
                }
            } catch {
                self.handleIncomingBundle(text, code: code, attempts: attempts + 1)
            }
        }
    }

    // MARK: - 口令输入

    private func askPassword(title: String, message: String, allowEmpty: Bool = true,
                             completion: @escaping (String) -> Void) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addTextField { tf in
            tf.placeholder = "口令（至少 8 位，建议字母+数字）"
            tf.isSecureTextEntry = true
        }
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
            completion(alert.textFields?.first?.text ?? "")
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    private func confirmWeakPassword(_ password: String, onContinue: @escaping () -> Void) {
        var warning: String?
        if password.count < 8 {
            warning = "口令少于 8 位，容易被猜到"
        } else {
            let hasLetter = password.rangeOfCharacter(from: .letters) != nil
            let hasDigit = password.rangeOfCharacter(from: .decimalDigits) != nil
            if !hasLetter || !hasDigit { warning = "建议口令同时包含字母与数字" }
        }
        guard let message = warning else {
            onContinue()
            return
        }
        let alert = UIAlertController(title: "口令较弱", message: message + "。仍要继续吗？", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "继续", style: .default) { _ in onContinue() })
        alert.addAction(UIAlertAction(title: "修改", style: .cancel))
        present(alert, animated: true)
    }

    private func applyBundle(_ raw: String) {
        guard let start = raw.firstIndex(of: "{"),
              let data = String(raw[start...]).data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            toast("迁移包格式不正确"); return
        }
        var presets = (obj["presets"] as? [[String: Any]]) ?? []
        let playlists = (obj["playlists"] as? [String: [[String: Any]]]) ?? [:]
        let incomingHistory = (obj["history"] as? [[String: Any]]) ?? []
        let templates = (obj["templates"] as? [String]) ?? []
        let existing = (defaults().array(forKey: presetKey) as? [[String: Any]]) ?? []
        presets.append(contentsOf: existing)
        defaults().set(presets, forKey: presetKey)
        var localPlaylists = self.localPlaylists()
        localPlaylists.merge(playlists) { _, new in new }
        defaults().set(localPlaylists, forKey: playlistKey)
        var seen = Set(self.localTemplates())
        var localTemplates = self.localTemplates()
        for t in templates where seen.insert(t).inserted { localTemplates.append(t) }
        defaults().set(localTemplates, forKey: templatesKey)
        defaults().set(Array((incomingHistory + history).prefix(20)), forKey: historyKey)
        loadHistory()
        table.reloadData()
        toast("迁移包导入完成：预设 \(presets.count) 个、歌单 \(localPlaylists.count) 个、记录 \(history.count) 条")
    }

    private func appendHistory(type: String, encrypted: Bool, code: String? = nil) {
        var local = history
        var item: [String: Any] = [
            "type": type, "ts": Int(Date().timeIntervalSince1970 * 1000),
            "presets": (defaults().array(forKey: presetKey) as? [[String: Any]])?.count ?? 0,
            "playlists": localPlaylists().count, "encrypted": encrypted
        ]
        if let code = code { item["code"] = code }
        local.insert(item, at: 0)
        history = Array(local.prefix(20))
        defaults().set(history, forKey: historyKey)
        table.reloadData()
    }

    // MARK: - 口令缓存

    private func pwdCacheActions() {
        let names = localPwdNames()
        guard !names.isEmpty else { toast("没有缓存的口令备注"); return }
        let sheet = UIAlertController(title: "口令缓存（\(names.count) 条）", message: nil, preferredStyle: .actionSheet)
        for item in names {
            let label = (item["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "未命名"
            let fp = (item["fp"] as? String ?? "").prefix(10)
            sheet.addAction(UIAlertAction(title: "\(label) · \(fp)…", style: .destructive) { _ in
                var local = names
                local.removeAll { ($0["fp"] as? String) == (item["fp"] as? String) }
                self.defaults().set(local, forKey: "pwd_name_cache")
                self.toast("已删除该备注记录")
            })
        }
        sheet.addAction(UIAlertAction(title: "清空全部", style: .destructive) { _ in
            self.defaults().removeObject(forKey: "pwd_name_cache")
            self.toast("已清空")
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        presentSheet(sheet)
    }

    // MARK: - Helpers

    private func presentSheet(_ sheet: UIAlertController) {
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    private func askText(title: String, hint: String, completion: @escaping (String) -> Void) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = hint }
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
            completion(alert.textFields?.first?.text ?? "")
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    private func shareText(_ text: String) {
        let vc = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        present(vc, animated: true)
    }

    private func toast(_ text: String) {
        let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
        present(alert, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { alert.dismiss(animated: true) }
    }
}

extension CloudSyncViewController: UITableViewDataSource, UITableViewDelegate {
    func numberOfSections(in tableView: UITableView) -> Int { 2 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? rows.count : history.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "云同步" : "最近迁移记录"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        if indexPath.section == 0 {
            let row = rows[indexPath.row]
            cell.textLabel?.text = row.0
            cell.detailTextLabel?.text = row.1
            cell.accessoryType = .disclosureIndicator
        } else {
            let item = history[indexPath.row]
            let ts = (item["ts"] as? NSNumber)?.doubleValue ?? 0
            let date = Date(timeIntervalSince1970: ts / 1000)
            let fmt = DateFormatter()
            fmt.dateFormat = "MM-dd HH:mm"
            cell.textLabel?.text = "\(fmt.string(from: date))  \(item["type"] as? String ?? "迁移")"
            cell.detailTextLabel?.text = "预设 \(item["presets"] as? Int ?? 0) 个 · 歌单 \(item["playlists"] as? Int ?? 0) 个"
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 0 else { return }
        switch indexPath.row {
        case 0: presetActions()
        case 1: playlistActions()
        case 2: historyActions()
        case 3: pwdNameActions()
        case 4: templateActions()
        case 5: bundleActions()
        case 6: pwdCacheActions()
        default: break
        }
    }
}

private extension Array {
    func chunks(of size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
