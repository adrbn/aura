import Testing
import UIKit
@testable import Aura

/// Vision's text reader, run on photos without a face, waits for a Swift task of its own. Read
/// on Swift's shared threads, as many photos as there are cores froze the whole app for good:
/// on a two-core Apple TV no request left any more and "Connecting…" never ended.
struct CoverPortraitTests {
    @Test func readingManyPhotosLeavesTheAppRunning() async {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 600)).image { context in
            for row in 0..<12 {
                UIColor(hue: CGFloat(row) / 12, saturation: 0.7, brightness: 0.8, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: row * 50, width: 600, height: 50))
            }
        }
        let count = ProcessInfo.processInfo.activeProcessorCount * 4
        let read = await withTaskGroup(of: Bool.self) { group in
            for index in 0..<count {
                group.addTask {
                    await CoverPortraits.read(key: "test-photo-\(index)", subject: false) { photo } != nil
                }
            }
            return await group.reduce(0) { $0 + ($1 ? 1 : 0) }
        }
        #expect(read == count)
    }
}
