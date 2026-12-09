import UIKit
import Photos

/// 多图浏览：左右滑动切换、双指缩放、旋转、双击放大、长按菜单（保存/分享/设为壁纸/编辑）
final class ImageGalleryViewController: UIViewController {
    private let urls: [String]
    private var index: Int
    private let scroll = UIScrollView()
    private let pageLabel = UILabel()
    private var pages: [ZoomImagePageView] = []
    private var loadedImages: [Int: UIImage] = [:]
    private let cachedir = FileManager.default.temporaryDirectory.appendingPathComponent("img_cache", isDirectory: true)

    init(urls: [String], index: Int = 0) {
        self.urls = urls
        self.index = max(0, min(index, max(0, urls.count - 1)))
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        try? FileManager.default.createDirectory(at: cachedir, withIntermediateDirectories: true)

        scroll.frame = view.bounds
        scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scroll.isPagingEnabled = true
        scroll.showsHorizontalScrollIndicator = false
        scroll.delegate = self
        scroll.contentSize = CGSize(width: view.bounds.width * CGFloat(urls.count), height: view.bounds.height)
        view.addSubview(scroll)

        for (i, url) in urls.enumerated() {
            let page = ZoomImagePageView(frame: CGRect(x: view.bounds.width * CGFloat(i), y: 0,
                                                       width: view.bounds.width, height: view.bounds.height))
            page.autoresizingMask = [.flexibleHeight]
            page.onLongPress = { [weak self] image in self?.showMenu(image: image, index: i) }
            scroll.addSubview(page)
            pages.append(page)
            if i == index { page.load(urlString: url, cacheDir: cachedir) { [weak self] img in
                self?.loadedImages[i] = img
            } }
        }
        scroll.setContentOffset(CGPoint(x: view.bounds.width * CGFloat(index), y: 0), animated: false)

        pageLabel.textColor = .white
        pageLabel.font = .systemFont(ofSize: 14, weight: .medium)
        pageLabel.textAlignment = .center
        pageLabel.frame = CGRect(x: 0, y: view.bounds.height - 60, width: view.bounds.width, height: 24)
        pageLabel.autoresizingMask = [.flexibleWidth, .flexibleTopMargin]
        pageLabel.text = "\(index + 1) / \(urls.count)"
        view.addSubview(pageLabel)

        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark"), for: .normal)
        close.tintColor = .white
        close.frame = CGRect(x: 12, y: 50, width: 44, height: 44)
        close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        view.addSubview(close)
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    private func ensureLoaded(_ i: Int, then: @escaping (UIImage?) -> Void) {
        if let img = loadedImages[i] { then(img); return }
        let page = pages[i]
        page.load(urlString: urls[i], cacheDir: cachedir) { [weak self] img in
            if let img = img { self?.loadedImages[i] = img }
            then(img)
        }
    }

    private func showMenu(image: UIImage?, index: Int) {
        guard let image = image else { return }
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "保存到相册", style: .default) { _ in self.save(image) })
        sheet.addAction(UIAlertAction(title: "分享", style: .default) { _ in self.share(image) })
        sheet.addAction(UIAlertAction(title: "设为壁纸（存为图片）", style: .default) { _ in
            self.save(image, albumName: "壁纸")
        })
        sheet.addAction(UIAlertAction(title: "编辑", style: .default) { _ in
            let editor = ImageEditorViewController(image: image)
            editor.modalPresentationStyle = .fullScreen
            editor.onFinish = { [weak self] edited in
                self?.loadedImages[index] = edited
                self?.pages[index].setImage(edited)
            }
            self.present(editor, animated: true)
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    private func save(_ image: UIImage, albumName: String = "微维") {
        PHPhotoLibrary.requestAuthorization { status in
            guard status == .authorized || status == .limited else { return }
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            } completionHandler: { ok, _ in
                DispatchQueue.main.async {
                    let alert = UIAlertController(title: ok ? "已保存" : "保存失败",
                                                  message: ok ? "图片已保存到相册（\(albumName)）" : nil,
                                                  preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "好", style: .default))
                    self.present(alert, animated: true)
                }
            }
        }
    }

    private func share(_ image: UIImage) {
        let vc = UIActivityViewController(activityItems: [image], applicationActivities: nil)
        present(vc, animated: true)
    }
}

extension ImageGalleryViewController: UIScrollViewDelegate {
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard view.bounds.width > 0 else { return }
        let page = Int(round(scrollView.contentOffset.x / view.bounds.width))
        index = max(0, min(page, urls.count - 1))
        pageLabel.text = "\(index + 1) / \(urls.count)"
        // 预加载相邻页
        for i in [index - 1, index + 1] where i >= 0 && i < urls.count {
            ensureLoaded(i) { _ in }
        }
    }
}

/// 单页可缩放图片
final class ZoomImagePageView: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private let zoom = UIScrollView()
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    var onLongPress: ((UIImage?) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        zoom.frame = bounds
        zoom.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        zoom.minimumZoomScale = 1
        zoom.maximumZoomScale = 4
        zoom.delegate = self
        zoom.showsVerticalScrollIndicator = false
        zoom.showsHorizontalScrollIndicator = false
        addSubview(zoom)

        imageView.contentMode = .scaleAspectFit
        imageView.frame = zoom.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        imageView.isUserInteractionEnabled = true
        zoom.addSubview(imageView)

        spinner.color = .white
        spinner.center = CGPoint(x: bounds.midX, y: bounds.midY)
        spinner.autoresizingMask = [.flexibleTopMargin, .flexibleBottomMargin, .flexibleLeftMargin, .flexibleRightMargin]
        spinner.startAnimating()
        addSubview(spinner)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
        doubleTap.numberOfTapsRequired = 2
        imageView.addGestureRecognizer(doubleTap)

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(longPressed))
        longPress.minimumPressDuration = 0.45
        longPress.delegate = self
        imageView.addGestureRecognizer(longPress)

        let rotate = UIRotationGestureRecognizer(target: self, action: #selector(rotated(_:)))
        rotate.delegate = self
        imageView.addGestureRecognizer(rotate)

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        pinch.delegate = self
        imageView.addGestureRecognizer(pinch)
    }

    required init?(coder: NSCoder) { fatalError() }

    func setImage(_ image: UIImage) {
        imageView.image = image
        spinner.stopAnimating()
    }

    func load(urlString: String, cacheDir: URL, completion: @escaping (UIImage?) -> Void) {
        let name = String(urlString.hashValue) + ".img"
        let local = cacheDir.appendingPathComponent(name)
        if let img = UIImage(contentsOfFile: local.path) {
            setImage(img)
            completion(img)
            return
        }
        guard let url = URL(string: urlString, relativeTo: AppConfig.baseURL) else {
            spinner.stopAnimating(); completion(nil); return
        }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data = data, let img = UIImage(data: data) else {
                DispatchQueue.main.async { self.spinner.stopAnimating(); completion(nil) }
                return
            }
            try? data.write(to: local)
            DispatchQueue.main.async {
                self.setImage(img)
                completion(img)
            }
        }.resume()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    @objc private func doubleTapped() {
        if zoom.zoomScale > 1 {
            zoom.setZoomScale(1, animated: true)
        } else {
            let point = imageView.center
            let size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
            zoom.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                                 width: size.width, height: size.height), animated: true)
        }
    }

    @objc private func longPressed(_ g: UILongPressGestureRecognizer) {
        if g.state == .began { onLongPress?(imageView.image) }
    }

    @objc private func rotated(_ g: UIRotationGestureRecognizer) {
        guard let target = g.view else { return }
        if g.state == .changed {
            target.transform = target.transform.rotated(by: g.rotation)
            g.rotation = 0
        }
    }

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        guard let target = g.view else { return }
        if g.state == .changed {
            target.transform = target.transform.scaledBy(x: g.scale, y: g.scale)
            g.scale = 1
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}
