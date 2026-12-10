import Foundation
import os.log

/// 性能埋点：os_signpost 可在 Instruments 中直接看到，同时记录最近耗时供 HUD 展示
enum PerfTracer {
    private static let log = OSLog(subsystem: "xyz.wivcc.weiwei", category: .pointsOfInterest)
    private static let lock = NSLock()

    private(set) static var lastChatLoadMs: Double = 0
    private(set) static var lastMomentsLoadMs: Double = 0
    private(set) static var lastImageDecodeMs: Double = 0

    static func begin(_ name: StaticString) {
        os_signpost(.begin, log: log, name: name)
    }

    static func end(_ name: StaticString) {
        os_signpost(.end, log: log, name: name)
    }

    static func recordChatLoad(_ ms: Double) {
        lock.lock(); lastChatLoadMs = ms; lock.unlock()
    }

    static func recordMomentsLoad(_ ms: Double) {
        lock.lock(); lastMomentsLoadMs = ms; lock.unlock()
    }

    static func recordImageDecode(_ ms: Double) {
        lock.lock(); lastImageDecodeMs = ms; lock.unlock()
    }
}

extension StaticString {
    static let chatLoad: StaticString = "ChatLoad"
    static let momentsLoad: StaticString = "MomentsLoad"
    static let imageDecode: StaticString = "ImageDecode"
}
