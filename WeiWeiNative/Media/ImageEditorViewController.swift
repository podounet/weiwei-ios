import UIKit
import Photos
import CoreImage

/// 图片编辑：裁剪 / 涂鸦 / 马赛克 / 文字贴纸（拖动·缩放·旋转）/ 滤镜 / 亮度对比度 / 撤销重做 / 预设（含云同步）
final class ImageEditorViewController: UIViewController {
    // MARK: - State

    private var sourceImage: UIImage
    private let canvas = EditorCanvasView()
    private var brightness: CGFloat = 0
    private var contrast: CGFloat = 1
    private var filterIndex = 0
    private var filterIntensity: CGFloat = 1
    private let filterNames = ["原图", "清新", "黑白", "复古", "暖色", "冷色"]
    private let filterKeys = ["", "CIPhotoEffectProcess", "CIPhotoEffectMono", "CIPhotoEffectTransfer",
                              "CIPhotoEffectInstant", "CIPhotoEffectFade"]

    var onFinish: ((UIImage) -> Void)?

    private let toolBar = UIScrollView()
    private var undoStack: [EditorSnapshot] = []
    private var redoStack: [EditorSnapshot] = []
    private let ciContext = CIContext()

    init(image: UIImage) {
        self.sourceImage = image
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        buildUI()
        canvas.setImage(sourceImage)
    }

    // MARK: - UI

    private func buildUI() {
        let top = UIStackView()
        top.axis = .horizontal
        top.distribution = .equalSpacing
        top.translatesAutoresizingMaskIntoConstraints = false

        let cancel = UIButton(type: .system)
        cancel.setTitle("取消", for: .normal)
        cancel.tintColor = .white
        cancel.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)

        let title = UILabel()
        title.text = "图片编辑"
        title.textColor = .white
        title.font = .systemFont(ofSize: 16, weight: .semibold)

        let save = UIButton(type: .system)
        save.setTitle("保存", for: .normal)
        save.tintColor = .white
        save.addTarget(self, action: #selector(saveTapped), for: .touchUpInside)

        top.addArrangedSubview(cancel)
        top.addArrangedSubview(title)
        top.addArrangedSubview(save)

        canvas.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(top)
        view.addSubview(canvas)

        toolBar.showsHorizontalScrollIndicator = false
        toolBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toolBar)
        let tools = UIStackView()
        tools.axis = .horizontal
        tools.spacing = 6
        tools.translatesAutoresizingMaskIntoConstraints = false
        toolBar.addSubview(tools)

        let specs: [(String, Selector)] = [
            ("裁剪", #selector(cropTapped)),
            ("涂鸦", #selector(drawTapped)),
            ("马赛克", #selector(mosaicTapped)),
            ("文字", #selector(textTapped)),
            ("滤镜", #selector(filterTapped)),
            ("调节", #selector(adjustTapped)),
            ("撤销", #selector(undoTapped)),
            ("重做", #selector(redoTapped)),
            ("预设", #selector(presetsTapped))
        ]
        for (name, action) in specs {
            let b = UIButton(type: .system)
            b.setTitle(name, for: .normal)
            b.tintColor = .white
            b.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
            b.contentEdgeInsets = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
            b.layer.cornerRadius = 16
            b.backgroundColor = UIColor(white: 1, alpha: 0.12)
            b.addTarget(self, action: action, for: .touchUpInside)
            tools.addArrangedSubview(b)
        }

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: safe.topAnchor, constant: 4),
            top.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            top.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            top.heightAnchor.constraint(equalToConstant: 44),
            canvas.topAnchor.constraint(equalTo: top.bottomAnchor),
            canvas.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: toolBar.topAnchor),
            toolBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            toolBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            toolBar.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            toolBar.heightAnchor.constraint(equalToConstant: 64),
            tools.leadingAnchor.constraint(equalTo: toolBar.contentLayoutGuide.leadingAnchor, constant: 12),
            tools.trailingAnchor.constraint(equalTo: toolBar.contentLayoutGuide.trailingAnchor, constant: -12),
            tools.centerYAnchor.constraint(equalTo: toolBar.centerYAnchor),
            tools.heightAnchor.constraint(equalToConstant: 40)
        ])
    }

    // MARK: - Snapshot / undo

    private func snapshot() {
        undoStack.append(canvas.snapshot())
        redoStack.removeAll()
        if undoStack.count > 20 { undoStack.removeFirst() }
    }

    @objc private func undoTapped() {
        guard let last = undoStack.popLast() else { return }
        redoStack.append(canvas.snapshot())
        canvas.restore(last)
        applyFilterToCanvas()
    }

    @objc private func redoTapped() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(canvas.snapshot())
        canvas.restore(next)
        applyFilterToCanvas()
    }

    // MARK: - Tools

    @objc private func cancelTapped() { dismiss(animated: true) }

    @objc private func cropTapped() {
        canvas.toggleCrop()
    }

    @objc private func drawTapped() {
        canvas.mode = canvas.mode == .draw ? .none : .draw
    }

    @objc private func mosaicTapped() {
        canvas.mode = canvas.mode == .mosaic ? .none : .mosaic
    }

    @objc private func textTapped() {
        let alert = UIAlertController(title: "添加文字", message: nil, preferredStyle: .alert)
        alert.addTextField { tf in tf.placeholder = "输入文字" }
        alert.addAction(UIAlertAction(title: "添加", style: .default) { _ in
            let text = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !text.isEmpty else { return }
            self.snapshot()
            self.canvas.addText(text, color: .white)
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    @objc private func filterTapped() {
        filterIndex = (filterIndex + 1) % filterNames.count
        applyFilterToCanvas()
        flash("滤镜：\(filterNames[filterIndex])")
    }

    @objc private func adjustTapped() {
        let panel = AdjustPanelViewController(brightness: brightness, contrast: contrast,
                                              intensity: filterIntensity)
        panel.onChange = { [weak self] b, c, i in
            guard let self = self else { return }
            self.brightness = b
            self.contrast = c
            self.filterIntensity = i
            self.applyFilterToCanvas()
        }
        panel.onReset = { [weak self] in
            guard let self = self else { return }
            self.brightness = 0
            self.contrast = 1
            self.filterIntensity = 1
            self.applyFilterToCanvas()
        }
        panel.modalPresentationStyle = .pageSheet
        if let sheet = panel.sheetPresentationController {
            sheet.detents = [.medium()]
        }
        present(panel, animated: true)
    }

    @objc private func brightnessChanged(_ s: UISlider) {
        brightness = CGFloat(s.value)
        applyFilterToCanvas()
    }

    @objc private func contrastChanged(_ s: UISlider) {
        contrast = CGFloat(s.value)
        applyFilterToCanvas()
    }

    @objc private func intensityChanged(_ s: UISlider) {
        filterIntensity = CGFloat(s.value)
        applyFilterToCanvas()
    }

    private func applyFilterToCanvas() {
        let filtered = Self.applyFilters(sourceImage, preset: filterKeys[filterIndex],
                                         intensity: filterIntensity, brightness: brightness,
                                         contrast: contrast, context: ciContext)
        canvas.setDisplayImage(filtered)
    }

    private func flash(_ text: String) {
        let label = UILabel()
        label.text = text
        label.textColor = .white
        label.backgroundColor = UIColor(white: 0, alpha: 0.6)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textAlignment = .center
        label.layer.cornerRadius = 12
        label.clipsToBounds = true
        label.frame = CGRect(x: 0, y: 0, width: 160, height: 30)
        label.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        view.addSubview(label)
        UIView.animate(withDuration: 0.2, animations: { label.alpha = 1 }) { _ in
            UIView.animate(withDuration: 0.5, delay: 1.0, animations: { label.alpha = 0 },
                           completion: { _ in label.removeFromSuperview() })
        }
    }

    // MARK: - Presets

    private func presetStore() -> UserDefaults { .standard }

    private func loadPresets() -> [[String: Any]] {
        (presetStore().array(forKey: "image_filter_presets") as? [[String: Any]]) ?? []
    }

    private func savePresets(_ list: [[String: Any]]) {
        presetStore().set(list, forKey: "image_filter_presets")
    }

    @objc private func presetsTapped() {
        let sheet = UIAlertController(title: "滤镜预设", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "保存当前为预设", style: .default) { _ in self.savePresetDialog() })
        sheet.addAction(UIAlertAction(title: "应用预设", style: .default) { _ in self.applyPresetDialog() })
        sheet.addAction(UIAlertAction(title: "删除预设", style: .destructive) { _ in self.deletePresetDialog() })
        sheet.addAction(UIAlertAction(title: "上传到云端", style: .default) { _ in self.uploadPresets() })
        sheet.addAction(UIAlertAction(title: "从云端同步", style: .default) { _ in self.syncPresets() })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    private func savePresetDialog() {
        let alert = UIAlertController(title: "保存预设", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "预设名称" }
        alert.addAction(UIAlertAction(title: "保存", style: .default) { _ in
            let name = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty else { return }
            var list = self.loadPresets()
            let item: [String: Any] = ["name": name, "filter": self.filterIndex,
                                       "intensity": Double(self.filterIntensity),
                                       "brightness": Double(self.brightness),
                                       "contrast": Double(self.contrast),
                                       "ts": Int(Date().timeIntervalSince1970 * 1000)]
            if let i = list.firstIndex(where: { ($0["name"] as? String) == name }) { list[i] = item } else { list.append(item) }
            self.savePresets(list)
            self.flash("预设已保存")
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    private func applyPresetDialog() {
        let list = loadPresets()
        guard !list.isEmpty else { flash("还没有预设"); return }
        let sheet = UIAlertController(title: "应用预设", message: nil, preferredStyle: .actionSheet)
        for item in list {
            let name = item["name"] as? String ?? "预设"
            sheet.addAction(UIAlertAction(title: name, style: .default) { _ in
                self.filterIndex = item["filter"] as? Int ?? 0
                self.filterIntensity = CGFloat(item["intensity"] as? Double ?? 1)
                self.brightness = CGFloat(item["brightness"] as? Double ?? 0)
                self.contrast = CGFloat(item["contrast"] as? Double ?? 1)
                self.applyFilterToCanvas()
                self.flash("已应用：\(name)")
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    private func deletePresetDialog() {
        let list = loadPresets()
        guard !list.isEmpty else { flash("还没有预设"); return }
        let sheet = UIAlertController(title: "删除预设", message: nil, preferredStyle: .actionSheet)
        for item in list {
            let name = item["name"] as? String ?? "预设"
            sheet.addAction(UIAlertAction(title: name, style: .destructive) { _ in
                self.savePresets(self.loadPresets().filter { ($0["name"] as? String) != name })
                self.flash("已删除：\(name)")
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    private func uploadPresets() {
        let list = loadPresets()
        guard !list.isEmpty else { flash("没有可上传的预设"); return }
        Task {
            do {
                _ = try await AppState.shared.api.presetsPut(list)
                await MainActor.run { self.flash("已上传 \(list.count) 个预设") }
            } catch {
                await MainActor.run { self.flash("上传失败") }
            }
        }
    }

    private func syncPresets() {
        Task {
            do {
                let resp = try await AppState.shared.api.presetsGet()
                let cloud = resp["presets"] as? [[String: Any]] ?? []
                var local = self.loadPresets()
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
                let merged = local
                self.savePresets(merged)
                await MainActor.run { self.flash("已同步 \(changed) 个预设") }
            } catch {
                await MainActor.run { self.flash("同步失败") }
            }
        }
    }

    // MARK: - Save

    @objc private func saveTapped() {
        let filtered = Self.applyFilters(sourceImage, preset: filterKeys[filterIndex],
                                         intensity: filterIntensity, brightness: brightness,
                                         contrast: contrast, context: ciContext)
        let cropped = canvas.croppedImage(from: filtered) ?? filtered
        let final = canvas.renderOverlays(on: cropped)
        PHPhotoLibrary.requestAuthorization { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { self.flash("需要相册权限才能保存") }
                return
            }
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: final)
            } completionHandler: { ok, _ in
                DispatchQueue.main.async {
                    if ok {
                        self.onFinish?(final)
                        self.flash("已保存到相册")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.dismiss(animated: true) }
                    } else {
                        self.flash("保存失败")
                    }
                }
            }
        }
    }

    // MARK: - Filters

    static func applyFilters(_ image: UIImage, preset: String, intensity: CGFloat,
                             brightness: CGFloat, contrast: CGFloat, context: CIContext) -> UIImage {
        guard let cg = image.cgImage else { return image }
        var ci = CIImage(cgImage: cg)
        let controls = CIFilter(name: "CIColorControls")
        controls?.setValue(ci, forKey: kCIInputImageKey)
        controls?.setValue(brightness * 0.6, forKey: kCIInputBrightnessKey)
        controls?.setValue(contrast, forKey: kCIInputContrastKey)
        if let out = controls?.outputImage { ci = out }
        if !preset.isEmpty, let filter = CIFilter(name: preset) {
            filter.setValue(ci, forKey: kCIInputImageKey)
            if let out = filter.outputImage { ci = out }
        }
        if intensity < 0.999 {
            // 用 alpha 缩放的滤镜结果叠加在原图之上实现强度混合
            let alpha = CIFilter(name: "CIColorMatrix")
            alpha?.setValue(ci, forKey: kCIInputImageKey)
            alpha?.setValue(CIVector(x: 1, y: 0, z: 0, w: 0), forKey: "inputRVector")
            alpha?.setValue(CIVector(x: 0, y: 1, z: 0, w: 0), forKey: "inputGVector")
            alpha?.setValue(CIVector(x: 0, y: 0, z: 1, w: 0), forKey: "inputBVector")
            alpha?.setValue(CIVector(x: 0, y: 0, z: 0, w: intensity), forKey: "inputAVector")
            if let tinted = alpha?.outputImage {
                let composited = CIFilter(name: "CISourceOverCompositing")
                composited?.setValue(tinted, forKey: kCIInputImageKey)
                composited?.setValue(CIImage(cgImage: cg), forKey: kCIInputBackgroundImageKey)
                if let out = composited?.outputImage { ci = out }
            }
        }
        guard let result = context.createCGImage(ci, from: CIImage(cgImage: cg).extent) else { return image }
        return UIImage(cgImage: result, scale: image.scale, orientation: image.imageOrientation)
    }
}

// MARK: - Snapshot

struct EditorSnapshot {
    let paths: [UIBezierPath]
    let mosaicRects: [CGRect]
    let texts: [EditorTextItem]
    let cropRect: CGRect?
}

struct EditorTextItem {
    var text: String
    var center: CGPoint   // 相对画布（view 坐标）
    var color: UIColor
    var scale: CGFloat
    var rotation: CGFloat
    var fontIndex: Int
}

// MARK: - Canvas

final class EditorCanvasView: UIView {
    enum Mode { case none, draw, mosaic, crop }

    var mode: Mode = .none { didSet { setNeedsDisplay(); updateCropUI() } }
    var onChanged: (() -> Void)?

    private var baseImage: UIImage?
    private var displayImage: UIImage?
    private var paths: [UIBezierPath] = []
    private var mosaicRects: [CGRect] = []
    private var texts: [EditorTextItem] = []
    private var currentPath: UIBezierPath?
    private var currentColor: UIColor = .systemRed
    private var cropRect: CGRect?
    private var dragStart: CGPoint?
    private var draggingTextIndex: Int?
    private var lastPoint: CGPoint = .zero
    private var pinchStartScale: CGFloat = 1
    private var rotateStartAngle: CGFloat = 0

    private var imageRect: CGRect {
        guard let img = displayImage ?? baseImage, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / img.size.width, bounds.height / img.size.height)
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        return CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isMultipleTouchEnabled = true
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        pinch.delegate = self
        addGestureRecognizer(pinch)
        let rotate = UIRotationGestureRecognizer(target: self, action: #selector(rotated(_:)))
        rotate.delegate = self
        addGestureRecognizer(rotate)
    }

    required init?(coder: NSCoder) { fatalError() }

    func setImage(_ image: UIImage) {
        baseImage = image
        displayImage = image
        cropRect = nil
        setNeedsDisplay()
    }

    func setDisplayImage(_ image: UIImage) {
        displayImage = image
        setNeedsDisplay()
    }

    func toggleCrop() {
        if mode == .crop {
            mode = .none
        } else {
            mode = .crop
            cropRect = imageRect.insetBy(dx: imageRect.width * 0.08, dy: imageRect.height * 0.08)
        }
        setNeedsDisplay()
    }

    func addText(_ text: String, color: UIColor) {
        let item = EditorTextItem(text: text, center: CGPoint(x: bounds.midX, y: bounds.midY),
                                  color: color, scale: 1, rotation: 0, fontIndex: 0)
        texts.append(item)
        mode = .none
        setNeedsDisplay()
    }

    func snapshot() -> EditorSnapshot {
        EditorSnapshot(paths: paths, mosaicRects: mosaicRects, texts: texts, cropRect: cropRect)
    }

    func restore(_ s: EditorSnapshot) {
        paths = s.paths
        mosaicRects = s.mosaicRects
        texts = s.texts
        cropRect = s.cropRect
        setNeedsDisplay()
    }

    private func updateCropUI() {}

    // MARK: - Draw

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        (displayImage ?? baseImage)?.draw(in: imageRect)
        // 马赛克
        for r in mosaicRects {
            ctx.setFillColor((displayImage ?? baseImage)?.averageColor(in: r).cgColor ?? UIColor.gray.cgColor)
            ctx.fill(r)
        }
        // 涂鸦
        for p in paths {
            currentColor.setStroke()
            p.lineWidth = 6
            p.stroke()
        }
        if let p = currentPath {
            currentColor.setStroke()
            p.lineWidth = 6
            p.stroke()
        }
        // 文字
        for item in texts {
            drawText(item, in: ctx)
        }
        // 裁剪框
        if mode == .crop, let r = cropRect {
            ctx.setFillColor(UIColor.black.withAlphaComponent(0.5).cgColor)
            if r.minY > bounds.minY {
                ctx.fill(CGRect(x: 0, y: 0, width: bounds.width, height: r.minY))
            }
            if r.maxY < bounds.maxY {
                ctx.fill(CGRect(x: 0, y: r.maxY, width: bounds.width, height: bounds.maxY - r.maxY))
            }
            if r.minX > bounds.minX {
                ctx.fill(CGRect(x: 0, y: r.minY, width: r.minX, height: r.height))
            }
            if r.maxX < bounds.maxX {
                ctx.fill(CGRect(x: r.maxX, y: r.minY, width: bounds.maxX - r.maxX, height: r.height))
            }
            ctx.setStrokeColor(UIColor.systemGreen.cgColor)
            ctx.setLineWidth(2)
            ctx.stroke(r)
            ctx.setFillColor(UIColor.systemGreen.cgColor)
            for p in [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                      CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)] {
                ctx.fillEllipse(in: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16))
            }
        }
    }

    private func drawText(_ item: EditorTextItem, in ctx: CGContext) {
        let font = fontFor(item.fontIndex, size: 36)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: item.color,
            .strokeColor: UIColor.white, .strokeWidth: -2.0
        ]
        let str = NSAttributedString(string: item.text, attributes: attrs)
        let size = str.size()
        ctx.saveGState()
        ctx.translateBy(x: item.center.x, y: item.center.y)
        ctx.rotate(by: item.rotation)
        ctx.scaleBy(x: item.scale, y: item.scale)
        str.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2))
        ctx.restoreGState()
    }

    private func fontFor(_ index: Int, size: CGFloat) -> UIFont {
        switch index {
        case 1: return .boldSystemFont(ofSize: size)
        case 2: return UIFont(name: "Georgia", size: size) ?? .systemFont(ofSize: size)
        case 3: return UIFont.monospacedSystemFont(ofSize: size, weight: .regular)
        default: return .systemFont(ofSize: size)
        }
    }

    // MARK: - Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let point = touches.first?.location(in: self) else { return }
        lastPoint = point
        switch mode {
        case .draw:
            let path = UIBezierPath()
            path.move(to: point)
            currentPath = path
        case .mosaic:
            addMosaic(at: point)
        case .crop:
            if let r = cropRect {
                dragStart = point
                _ = r
            }
        case .none:
            if let idx = textIndex(at: point) {
                draggingTextIndex = idx
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let point = touches.first?.location(in: self) else { return }
        switch mode {
        case .draw:
            currentPath?.addLine(to: point)
            setNeedsDisplay()
        case .mosaic:
            addMosaic(at: point)
        case .crop:
            if let start = dragStart, var r = cropRect {
                let dx = point.x - start.x
                let dy = point.y - start.y
                r.origin.x += dx
                r.origin.y += dy
                let ir = imageRect
                r.origin.x = max(ir.minX, min(r.origin.x, ir.maxX - r.width))
                r.origin.y = max(ir.minY, min(r.origin.y, ir.maxY - r.height))
                cropRect = r
                dragStart = point
                setNeedsDisplay()
            }
        case .none:
            if let idx = draggingTextIndex, idx < texts.count {
                texts[idx].center.x += point.x - lastPoint.x
                texts[idx].center.y += point.y - lastPoint.y
                lastPoint = point
                setNeedsDisplay()
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if mode == .draw, let p = currentPath {
            paths.append(p)
            currentPath = nil
            setNeedsDisplay()
        }
        draggingTextIndex = nil
        dragStart = nil
        onChanged?()
    }

    private func textIndex(at point: CGPoint) -> Int? {
        for (i, item) in texts.enumerated().reversed() {
            let rect = CGRect(x: item.center.x - 80, y: item.center.y - 30, width: 160, height: 60)
            if rect.contains(point) { return i }
        }
        return nil
    }

    private func addMosaic(at point: CGPoint) {
        guard imageRect.contains(point) else { return }
        let block = CGRect(x: point.x - 8, y: point.y - 8, width: 16, height: 16)
        mosaicRects.append(block)
        if mosaicRects.count > 500 { mosaicRects.removeFirst(mosaicRects.count - 500) }
        setNeedsDisplay()
    }

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        guard mode == .none, let idx = draggingTextIndex, idx < texts.count else { return }
        if g.state == .changed {
            texts[idx].scale = max(0.3, min(4, texts[idx].scale * g.scale))
            g.scale = 1
            setNeedsDisplay()
        }
    }

    @objc private func rotated(_ g: UIRotationGestureRecognizer) {
        guard mode == .none, let idx = draggingTextIndex, idx < texts.count else { return }
        if g.state == .changed || g.state == .began {
            texts[idx].rotation += g.rotation
            g.rotation = 0
            setNeedsDisplay()
        }
    }

    // MARK: - Export

    func croppedImage(from image: UIImage) -> UIImage? {
        guard mode == .crop, let r = cropRect else { return nil }
        let ir = imageRect
        guard ir.width > 0, ir.height > 0 else { return nil }
        let scale = image.size.width / ir.width
        let crop = CGRect(x: (r.minX - ir.minX) * scale, y: (r.minY - ir.minY) * scale,
                          width: r.width * scale, height: r.height * scale)
        guard let cg = image.cgImage?.cropping(to: crop) else { return image }
        return UIImage(cgImage: cg, scale: image.scale, orientation: image.imageOrientation)
    }

    func renderOverlays(on image: UIImage) -> UIImage {
        let ir = imageRect
        let crop = mode == .crop ? (cropRect ?? ir) : ir
        let baseScale = image.size.width / max(1, crop.width)
        let renderer = UIGraphicsImageRenderer(size: image.size)
        return renderer.image { ctx in
            image.draw(at: .zero)
            // 马赛克
            for r in mosaicRects {
                let mapped = CGRect(x: (r.minX - crop.minX) * baseScale,
                                    y: (r.minY - crop.minY) * baseScale,
                                    width: r.width * baseScale, height: r.height * baseScale)
                image.averageColor(in: r).setFill()
                ctx.fill(mapped)
            }
            // 涂鸦
            for p in paths {
                let mapped = UIBezierPath(cgPath: p.cgPath)
                var t = CGAffineTransform(translationX: -crop.minX, y: -crop.minY)
                t = t.scaledBy(x: baseScale, y: baseScale)
                mapped.apply(t)
                currentColor.setStroke()
                mapped.lineWidth = 6 * baseScale / max(1, UIScreen.main.scale / 3)
                mapped.stroke()
            }
            // 文字
            for item in texts {
                let font = fontFor(item.fontIndex, size: 36 * baseScale / UIScreen.main.scale * 2)
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font, .foregroundColor: item.color,
                    .strokeColor: UIColor.white, .strokeWidth: -2.0
                ]
                let str = NSAttributedString(string: item.text, attributes: attrs)
                let size = str.size()
                let cx = (item.center.x - crop.minX) * baseScale
                let cy = (item.center.y - crop.minY) * baseScale
                ctx.cgContext.saveGState()
                ctx.cgContext.translateBy(x: cx, y: cy)
                ctx.cgContext.rotate(by: item.rotation)
                ctx.cgContext.scaleBy(x: item.scale, y: item.scale)
                str.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2))
                ctx.cgContext.restoreGState()
            }
        }
    }
}

extension EditorCanvasView: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

extension UIImage {
    func averageColor(in rect: CGRect) -> UIColor {
        guard let cg = cgImage, let provider = cg.dataProvider?.data,
              let ptr = CFDataGetBytePtr(provider) else { return .gray }
        let scaleX = CGFloat(cg.width) / max(1, boundsScaledWidth)
        let scaleY = CGFloat(cg.height) / max(1, boundsScaledHeight)
        let x = max(0, min(cg.width - 1, Int(rect.midX * scaleX)))
        let y = max(0, min(cg.height - 1, Int(rect.midY * scaleY)))
        let bpp = cg.bitsPerPixel / 8
        let offset = y * cg.bytesPerRow + x * bpp
        let length = CFDataGetLength(provider)
        guard offset + 2 < length else { return .gray }
        let r = CGFloat(ptr[offset]) / 255
        let g = CGFloat(ptr[offset + 1]) / 255
        let b = CGFloat(ptr[offset + 2]) / 255
        return UIColor(red: r, green: g, blue: b, alpha: 1)
    }

    private var boundsScaledWidth: CGFloat { size.width * scale }
    private var boundsScaledHeight: CGFloat { size.height * scale }
}


// MARK: - 亮度 / 对比度 / 滤镜强度面板

final class AdjustPanelViewController: UIViewController {
    var onChange: ((CGFloat, CGFloat, CGFloat) -> Void)?
    var onReset: (() -> Void)?

    private let brightnessValue: CGFloat
    private let contrastValue: CGFloat
    private let intensityValue: CGFloat
    private let bLabel = UILabel()
    private let cLabel = UILabel()
    private let iLabel = UILabel()

    init(brightness: CGFloat, contrast: CGFloat, intensity: CGFloat) {
        self.brightnessValue = brightness
        self.contrastValue = contrast
        self.intensityValue = intensity
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let title = UILabel()
        title.text = "亮度 / 对比度 / 滤镜强度"
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        title.translatesAutoresizingMaskIntoConstraints = false

        let bSlider = makeSlider(min: -1, max: 1, value: Float(brightnessValue), action: #selector(bChanged(_:)))
        let cSlider = makeSlider(min: 0.5, max: 2, value: Float(contrastValue), action: #selector(cChanged(_:)))
        let iSlider = makeSlider(min: 0, max: 1, value: Float(intensityValue), action: #selector(iChanged(_:)))
        bLabel.text = "亮度"
        cLabel.text = "对比度"
        iLabel.text = "滤镜强度"
        for l in [bLabel, cLabel, iLabel] {
            l.font = .systemFont(ofSize: 13)
            l.translatesAutoresizingMaskIntoConstraints = false
        }
        let reset = UIButton(type: .system)
        reset.setTitle("重置", for: .normal)
        reset.addTarget(self, action: #selector(resetTapped), for: .touchUpInside)
        reset.translatesAutoresizingMaskIntoConstraints = false
        let done = UIButton(type: .system)
        done.setTitle("完成", for: .normal)
        done.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)
        done.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView(arrangedSubviews: [title, bLabel, bSlider, cLabel, cSlider, iLabel, iSlider])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        view.addSubview(reset)
        view.addSubview(done)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            reset.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            reset.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            done.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            done.centerYAnchor.constraint(equalTo: reset.centerYAnchor)
        ])
    }

    private func makeSlider(min: Float, max: Float, value: Float, action: Selector) -> UISlider {
        let slider = UISlider()
        slider.minimumValue = min
        slider.maximumValue = max
        slider.value = value
        slider.addTarget(self, action: action, for: .valueChanged)
        return slider
    }

    private var b: CGFloat = 0
    private var c: CGFloat = 1
    private var i: CGFloat = 1

    @objc private func bChanged(_ s: UISlider) { b = CGFloat(s.value); emit() }
    @objc private func cChanged(_ s: UISlider) { c = CGFloat(s.value); emit() }
    @objc private func iChanged(_ s: UISlider) { i = CGFloat(s.value); emit() }

    private func emit() {
        onChange?(b, c, i)
    }

    @objc private func resetTapped() {
        b = 0
        c = 1
        i = 1
        onReset?()
        dismiss(animated: true)
    }

    @objc private func doneTapped() { dismiss(animated: true) }
}
