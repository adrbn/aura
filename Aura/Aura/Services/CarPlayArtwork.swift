#if os(iOS)
import CarPlay
import SwiftUI

/// The car's pictures: the server's covers from the phone's own cache, the Home's editorial
/// mix covers drawn as the phone draws them, and a glyph on a tile where there is no cover.
@MainActor
enum CarPlayArtwork {
    /// A server cover at the phone's thumbnail size, the list's rows being smaller still.
    static func cover(_ coverArt: String?) async -> UIImage? {
        guard let coverArt, !coverArt.isEmpty else { return nil }
        let size = ArtworkCache.thumbSize
        return await ArtworkCache.shared.fetchImage(coverArt: coverArt, requestSize: size,
                                                    key: "\(coverArt)_\(size)")
    }

    /// A mix's cover as the Home shows it. Without `photo`, only what's already cached: the
    /// typographic cover is complete on its own, so the shelf never waits on a portrait.
    static func mixCover(_ mix: Mix, photo: Bool, scale: CGFloat) async -> UIImage {
        let spec = MixCoverSpec(mix)
        let art = photo ? await MixCoverArt.load(spec) : MixCoverArt.cached(spec)
        let box: CGSize
        if #available(iOS 26.0, *) {
            box = CPListImageRowItemRowElement.maximumImageSize
        } else {
            box = CPListImageRowItem.maximumImageSize
        }
        return draw(spec, art, side: min(box.width, box.height), scale: scale) ?? glyph("music.note.list")
    }

    /// Drawn by the processor into a picture of its own. `uiImage` goes through the graphics
    /// chip, which iOS keeps from an app that isn't on screen, as when the watch asks: covers
    /// came out black, or as the one drawn just before. The blur is left out there too.
    static func draw(_ spec: MixCoverSpec, _ art: MixCoverArt?, side: CGFloat, scale: CGFloat) -> UIImage? {
        let onScreen = UIApplication.shared.applicationState != .background
        let renderer = ImageRenderer(content: EditorialMixCover.template(spec, art, size: side)
            .frame(width: side, height: side)
            .clipped()
            .environment(\.coverBlurs, onScreen))
        let pixels = Int(side * scale)
        var picture: CGImage?
        renderer.render(rasterizationScale: scale) { _, draw in
            guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            context.scaleBy(x: scale, y: scale)
            draw(context)
            picture = context.makeImage()
        }
        guard let picture else { return nil }
        let image = UIImage(cgImage: picture, scale: scale, orientation: .up)
        guard isBlack(image) else { return image }
        AppLogger.shared.log("🎨 A mix's cover came out black", level: .warning)
        return nil
    }

    /// Cropped to a square of `side` pixels, without the GPU.
    static func square(_ image: UIImage, side: CGFloat) -> UIImage? {
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let fill = side / min(image.size.width, image.size.height)
        let size = CGSize(width: image.size.width * fill, height: image.size.height * fill)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2,
                                  width: size.width, height: size.height))
        }
    }

    /// Not one lit pixel, sampled over a 16 by 16 copy.
    static func isBlack(_ image: UIImage) -> Bool {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let picture = image.cgImage,
              let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        return !stride(from: 0, to: pixels.count, by: 4).contains { pixels[$0] > 4 || pixels[$0 + 1] > 4 || pixels[$0 + 2] > 4 }
    }

    /// A glyph centred on a tinted tile, for a row whose item has no picture of its own —
    /// the favourites' heart in the accent, as on the phone.
    static func glyph(_ symbol: String, tint: UIColor = .white) -> UIImage {
        let side: CGFloat = 60
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            tint.withAlphaComponent(0.22).setFill()
            UIBezierPath(rect: CGRect(x: 0, y: 0, width: side, height: side)).fill()
            let configuration = UIImage.SymbolConfiguration(pointSize: side * 0.4, weight: .semibold)
            guard let image = UIImage(systemName: symbol, withConfiguration: configuration)?
                .withTintColor(tint, renderingMode: .alwaysOriginal) else { return }
            image.draw(at: CGPoint(x: (side - image.size.width) / 2, y: (side - image.size.height) / 2))
        }
    }

    /// A bare symbol that stays legible in both of the car's appearances. The car draws a
    /// template image as it comes — black, lost on the dark list — so each look gets its own.
    static func symbol(_ name: String) -> UIImage {
        guard let base = UIImage(systemName: name) else { return glyph(name) }
        let asset = UIImageAsset()
        asset.register(base.withTintColor(.black, renderingMode: .alwaysOriginal),
                       with: UITraitCollection(userInterfaceStyle: .light))
        asset.register(base.withTintColor(.white, renderingMode: .alwaysOriginal),
                       with: UITraitCollection(userInterfaceStyle: .dark))
        return asset.image(with: UITraitCollection(userInterfaceStyle: .dark))
    }

    static var accent: UIColor {
        // Drawn into dark artwork: Mono is white there.
        UIColor(AppSettings.shared.activeTheme.accentColor).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
    }
}
#endif
