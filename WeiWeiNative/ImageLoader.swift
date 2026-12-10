import UIKit
import ImageIO

/// 轻量图片内存缓存 + 并发去重，避免聊天/朋友圈重复下载与闪烁
final class ImageLoader {
    static let shared = ImageLoader()

    private let cache = NSCache<NSURL, UIImage>()
    private let session: URLSession
    private let queue = DispatchQueue(label: "xyz.wivcc.weiwei.image", attributes: .concurrent)
    private var tasks: [NSURL: URLSessionDataTask] = [:]
    private let lock = NSLock()

    private init() {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024,
                                   diskCapacity: 256 * 1024 * 1024,
                                   diskPath: "image_cache")
        config.requestCachePolicy = .returnCacheDataElseLoad
        session = URLSession(configuration: config)
        cache.countLimit = 200
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    func cached(_ url: URL) -> UIImage? {
        cache.object(forKey: url as NSURL)
    }

    @discardableResult
    func load(_ url: URL, completion: @escaping (UIImage?) -> Void) -> URLSessionDataTask? {
        if let image = cache.object(forKey: url as NSURL) {
            completion(image)
            return nil
        }
        lock.lock()
        if let running = tasks[url as NSURL] {
            lock.unlock()
            // 已在进行中：轻量轮询等待缓存
            queue.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                DispatchQueue.main.async {
                    completion(self?.cache.object(forKey: url as NSURL))
                }
            }
            return running
        }
        let task = session.dataTask(with: url) { [weak self] data, response, _ in
            guard let self = self else { return }
            self.lock.lock()
            self.tasks.removeValue(forKey: url as NSURL)
            self.lock.unlock()
            let decodeStart = CFAbsoluteTimeGetCurrent()
            guard let data = data, let image = ImageLoader.decode(data) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            PerfTracer.recordImageDecode((CFAbsoluteTimeGetCurrent() - decodeStart) * 1000)
            let cost = Int(data.count)
            self.cache.setObject(image, forKey: url as NSURL, cost: cost)
            if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            DispatchQueue.main.async { completion(image) }
        }
        lock.lock()
        tasks[url as NSURL] = task
        lock.unlock()
        task.resume()
        return task
    }

    func cancel(_ url: URL) {
        lock.lock()
        let task = tasks.removeValue(forKey: url as NSURL)
        lock.unlock()
        task?.cancel()
    }

    func preload(_ urls: [URL]) {
        queue.async { [weak self] in
            for url in urls.prefix(20) {
                self?.load(url) { _ in }
            }
        }
    }

    /// 用 ImageIO 下采样，控制大图内存（最大边 1600px）
    static func decode(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return UIImage(data: data)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600
        ]
        if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return UIImage(cgImage: cg)
        }
        return UIImage(data: data)
    }

    func clear() {
        cache.removeAllObjects()
        lock.lock()
        tasks.values.forEach { $0.cancel() }
        tasks.removeAll()
        lock.unlock()
    }
}
