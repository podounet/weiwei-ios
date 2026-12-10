import UIKit
import AVFoundation

/// 视频封面缩略图生成 + 内存/磁盘缓存
final class ThumbnailCache {
    static let shared = ThumbnailCache()

    private let cache = NSCache<NSString, UIImage>()
    private let dir: URL
    private let lock = NSLock()
    private var running: [String: Bool] = [:]

    private init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        dir = base.appendingPathComponent("video_thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        cache.countLimit = 120
        cache.totalCostLimit = 24 * 1024 * 1024
    }

    private func key(for url: URL) -> String {
        var hash: UInt64 = 1469598103934665603
        for byte in url.absoluteString.utf8 {
            hash = (hash ^ UInt64(byte)) &* 1099511628211
        }
        return String(hash, radix: 16)
    }

    private func diskPath(_ key: String) -> URL {
        dir.appendingPathComponent(key + ".jpg")
    }

    func cached(for url: URL) -> UIImage? {
        let k = key(for: url)
        if let img = cache.object(forKey: k as NSString) { return img }
        if let data = try? Data(contentsOf: diskPath(k)), let img = UIImage(data: data) {
            cache.setObject(img, forKey: k as NSString, cost: data.count)
            return img
        }
        return nil
    }

    /// 生成/读取缩略图（异步回调主线程）
    func load(for url: URL, completion: @escaping (UIImage?) -> Void) {
        if let img = cached(for: url) {
            completion(img)
            return
        }
        let k = key(for: url)
        lock.lock()
        if running[k] == true {
            lock.unlock()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                completion(self?.cache.object(forKey: k as NSString))
            }
            return
        }
        running[k] = true
        lock.unlock()

        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 600, height: 600)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        let time = CMTime(seconds: 0.1, preferredTimescale: 600)
        generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: time)]) { [weak self] _, cg, _, result, _ in
            guard let self = self else { return }
            self.lock.lock()
            self.running.removeValue(forKey: k)
            self.lock.unlock()
            guard result == .succeeded, let cg = cg else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let image = UIImage(cgImage: cg)
            if let data = image.jpegData(compressionQuality: 0.8) {
                try? data.write(to: self.diskPath(k))
                self.cache.setObject(image, forKey: k as NSString, cost: data.count)
            } else {
                self.cache.setObject(image, forKey: k as NSString)
            }
            DispatchQueue.main.async { completion(image) }
        }
    }

    private let frameCache = NSCache<NSString, UIImage>()

    /// 进度条拖动预览帧（按秒缓存，最多 60 张）
    func frame(for url: URL, seconds: Double, completion: @escaping (UIImage?) -> Void) {
        let bucket = Int(seconds.rounded())
        let k = key(for: url) + "#\(bucket)"
        if let img = frameCache.object(forKey: k as NSString) {
            completion(img)
            return
        }
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 320, height: 320)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 1.0, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 1.0, preferredTimescale: 600)
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: time)]) { [weak self] _, cg, _, result, _ in
            guard result == .succeeded, let cg = cg else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let image = UIImage(cgImage: cg)
            self?.frameCache.setObject(image, forKey: k as NSString)
            DispatchQueue.main.async { completion(image) }
        }
    }

    func clear() {
        frameCache.removeAllObjects()
        cache.removeAllObjects()
        if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            files.forEach { try? FileManager.default.removeItem(at: $0) }
        }
    }
}
