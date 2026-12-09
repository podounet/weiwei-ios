import Foundation
import WebRTC
import CoreImage
import CoreVideo

/// 原生美颜：拦截摄像头帧，磨皮（高斯模糊半透明混合）+ 轻微提亮/饱和度，再送 WebRTC。
/// 默认开启；可在通话/直播页面实时开关。
final class CameraBeautyPipeline: NSObject, RTCVideoCapturerDelegate {
    weak var source: RTCVideoSource?
    var enabled = true
    /// 美颜强度：0.05（自然）~ 1.0（高强）
    var intensity: Float = 0.5

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let queue = DispatchQueue(label: "weiwei.beauty", qos: .userInitiated)

    init(source: RTCVideoSource) {
        self.source = source
        super.init()
    }

    func capturer(_ capturer: RTCVideoCapturer, didCapture frame: RTCVideoFrame) {
        guard enabled, let buffer = frame.buffer as? RTCCVPixelBuffer else {
            source?.capturer(capturer, didCapture: frame)
            return
        }
        let pixel = buffer.pixelBuffer
        let rotation = frame.rotation
        let timestamp = frame.timeStampNs
        queue.async { [weak self] in
            guard let self = self else { return }
            guard let output = self.process(pixel) else {
                self.source?.capturer(capturer, didCapture: frame)
                return
            }
            let outBuffer = RTCCVPixelBuffer(pixelBuffer: output)
            let outFrame = RTCVideoFrame(buffer: outBuffer, rotation: rotation, timeStampNs: timestamp)
            self.source?.capturer(capturer, didCapture: outFrame)
        }
    }

    private func process(_ pixel: CVPixelBuffer) -> CVPixelBuffer? {
        let width = CVPixelBufferGetWidth(pixel)
        let height = CVPixelBufferGetHeight(pixel)
        guard width > 0, height > 0 else { return nil }
        var image = CIImage(cvPixelBuffer: pixel)
        // 磨皮：模糊后降低透明度再叠加到原图
        let clamped = min(1.0, max(0.05, intensity))
        let radius = 0.8 + clamped * 3.4
        let alpha = 0.10 + clamped * 0.50
        let blurred = image.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
        let translucent = blurred.applyingFilter("CIColorMatrix", parameters: [
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(alpha))
        ])
        image = translucent.applyingFilter("CISourceOverCompositing", parameters: [
            kCIInputBackgroundImageKey: image
        ])
        // 提亮 + 轻微饱和度
        image = image.applyingFilter("CIColorControls", parameters: [
            kCIInputBrightnessKey: 0.01 + clamped * 0.05,
            kCIInputSaturationKey: 1.0 + clamped * 0.10
        ])
        var out: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height,
                                         kCVPixelFormatType_32BGRA,
                                         attrs as CFDictionary, &out)
        guard status == kCVReturnSuccess, let buffer = out else { return nil }
        ciContext.render(image, to: buffer)
        return buffer
    }
}
