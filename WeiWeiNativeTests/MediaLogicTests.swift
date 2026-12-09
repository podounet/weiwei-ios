import XCTest
import UIKit
import CoreImage
@testable import WeiWeiNative

/// 图片滤镜与媒体基础逻辑测试（不依赖网络）
final class MediaLogicTests: XCTestCase {
    private func makeImage(size: CGSize = CGSize(width: 32, height: 24),
                           color: UIColor = .red) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { ctx in
            color.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    func testApplyFiltersKeepsSize() {
        let image = makeImage()
        let out = ImageEditorViewController.applyFilters(image, preset: "CIPhotoEffectMono",
                                                         intensity: 0.5, brightness: 0.1,
                                                         contrast: 1.1, context: CIContext())
        XCTAssertEqual(out.size.width, image.size.width, accuracy: 0.5)
        XCTAssertEqual(out.size.height, image.size.height, accuracy: 0.5)
    }

    func testApplyFiltersZeroIntensityReturnsOriginalSize() {
        let image = makeImage(size: CGSize(width: 10, height: 10))
        let out = ImageEditorViewController.applyFilters(image, preset: "CIPhotoEffectMono",
                                                         intensity: 0, brightness: 0,
                                                         contrast: 1, context: CIContext())
        XCTAssertEqual(out.size.width, 10, accuracy: 0.5)
        XCTAssertEqual(out.size.height, 10, accuracy: 0.5)
    }

    func testQrImageGeneratorProducesImage() {
        let image = CloudSyncViewController.makeQRImage("https://im.wivcc.xyz/api/migration/bundle/m12345678")
        XCTAssertNotNil(image)
        XCTAssertGreaterThan(image?.size.width ?? 0, 100)
    }

    func testAverageColorExtension() {
        let image = makeImage(size: CGSize(width: 20, height: 20), color: .blue)
        let color = image.averageColor(in: CGRect(x: 5, y: 5, width: 10, height: 10))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        XCTAssertGreaterThan(b, 0.5)
    }
}
