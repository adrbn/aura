import Testing
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import UIKit
@testable import Aura

/// The video the Lock Screen plays for an animated cover. The system drops one of the wrong
/// shape without a word, so the shape and the length are what these hold.
@Suite("Animated cover video")
struct CoverLoopTests {

    /// A square animated image: red, then green, then blue, a quarter of a second each.
    private func animation(side: Int = 200) throws -> Data {
        let data = NSMutableData()
        let output = try #require(CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, 3, nil))
        for color in [UIColor.red, .green, .blue] {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image {
                color.setFill()
                $0.fill(CGRect(x: 0, y: 0, width: side, height: side))
            }
            let delay = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: 0.25]] as CFDictionary
            CGImageDestinationAddImage(output, try #require(image.cgImage), delay)
        }
        #expect(CGImageDestinationFinalize(output))
        return data as Data
    }

    @Test("it keeps the length and takes the shape asked for", arguments: [true, false])
    func writesALoop(isTall: Bool) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: file) }
        let data = try animation()
        #expect(await CoverLoop.write(data, isTall: isTall, to: file))

        let asset = AVURLAsset(url: file)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let size = try await track.load(.naturalSize)
        #expect(size.width / size.height == (isTall ? 0.75 : 1))
        #expect(size.height == 200)
        #expect(abs(try await asset.load(.duration).seconds - 0.75) < 0.05)

        let preview = try #require(CoverLoop.firstFrame(of: data, isTall: isTall))
        #expect(preview.size == size)
    }

    @Test("what isn't an image makes no video")
    func refusesOtherData() async {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        #expect(await CoverLoop.write(Data("not an image".utf8), isTall: true, to: file) == false)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    /// Two frames, orange then blue, 64 pixels wide.
    private let animatedWebP = "UklGRv4AAABXRUJQVlA4WAoAAAACAAAAPwAAPwAAQU5JTQYAAAAAAAAAAABBTk1GZgAAAAAAAAAAAD8AAD8AAGQAAAJWUDggTgAAALAEAJ0BKkAAQAA+bTaZSSQjIqEiCACADYlpAHYA/AD8AAQouCC8mG4ZCfjseAAA/uZp3//taA4NV/p2f//W/5jhz8JD9CHPznz8iAAAAEFOTUZkAAAAAAAAAAAAPwAAPwAAZAAAAFZQOCBMAAAAFAQAnQEqQABAAD5tMpJJAiAAANiWkAdgD8APwABF26MoMI7TqPyat2AA/uns///2lkIV1/0Gv//r0OF2V+MB/EhdGf8EQ/W3toQAAA=="

    @Test("a cover that moves is shown by its first frame, in its own colours")
    func stillKeepsItsColours() throws {
        let data = try #require(Data(base64Encoded: animatedWebP))
        let still = try #require(ArtworkCache.stillFrame(ofAnimated: data, size: 32))
        #expect(still.size == CGSize(width: 32, height: 32))
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        context?.draw(try #require(still.cgImage), in: CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(pixel[0] > 200 && pixel[2] < 60)
    }

    @Test("a still cover isn't taken for one that moves")
    func stillsAreLeftAlone() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { $0.fill(CGRect(x: 0, y: 0, width: 8, height: 8)) }
        #expect(ArtworkCache.stillFrame(ofAnimated: try #require(image.pngData()), size: 300) == nil)
    }
}
