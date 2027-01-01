import SwiftUI
import Testing
import UIKit
@testable import Aura

/// At half height iOS shrinks a sheet to 96 %. The player's colours must still reach its edges.
@MainActor
struct CoverSheetTests {
    @Test func theCoverFillsAShrunkenSheet() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = try #require(scene.windows.first)
        let root = try #require(window.rootViewController)

        let size = CGSize(width: 402, height: 400)
        let green = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image {
            UIColor.green.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }
        let host = UIHostingController(rootView: ScrollView { Text("row").frame(maxWidth: .infinity) }.coverSheet(green, .plain))
        host.view.backgroundColor = .clear
        let sheet = UIView(frame: CGRect(origin: .zero, size: size))
        sheet.backgroundColor = .red
        root.view.addSubview(sheet)
        root.addChild(host)
        host.view.frame = sheet.bounds
        sheet.addSubview(host.view)
        host.didMove(toParent: root)
        sheet.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
        sheet.center = CGPoint(x: window.bounds.midX, y: window.bounds.maxY - 8 - size.height * 0.48)
        defer {
            host.willMove(toParent: nil)
            sheet.removeFromSuperview()
            host.removeFromParent()
        }
        try await Task.sleep(for: .seconds(1))

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let shot = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        func pixel(_ x: CGFloat, _ y: CGFloat) throws -> (red: Int, green: Int) {
            let one = try #require(shot.cgImage?.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
            var rgba = [UInt8](repeating: 0, count: 4)
            CGContext(data: &rgba, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return (Int(rgba[0]), Int(rgba[1]))
        }
        let edge = sheet.frame.insetBy(dx: 4, dy: 4)
        for (x, y) in [(edge.midX, edge.midY), (edge.maxX, edge.midY), (edge.midX, edge.maxY)] {
            let colour = try pixel(x, y)
            #expect(colour.green > colour.red, "bare at \(x), \(y)")
        }
        // The blur stays inside: it must not tint the page behind.
        let above = try pixel(edge.midX, edge.minY - 12)
        #expect(above.green < above.red + 30, "spills over the page: \(above)")
    }
}
