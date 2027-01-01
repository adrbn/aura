import SwiftUI
import os
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Spotify's page tint: the top of an album, playlist or mix page takes the artwork's colour
/// and fades into the canvas, so every page opens in its own light.
enum PageTint {
    private final class Box {
        let color: UIColor
        init(_ color: UIColor) { self.color = color }
    }

    private static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.countLimit = 64
        return cache
    }()

    static func cached(_ coverArt: String) -> UIColor? {
        cache.object(forKey: coverArt as NSString)?.color
    }

    /// The tint for a cover-art id, read from the smallest size of it the app keeps.
    static func load(_ coverArt: String) async -> UIColor? {
        if let hit = cached(coverArt) { return hit }
        let size = ArtworkCache.thumbSize
        guard let image = await ArtworkCache.shared.fetchImage(coverArt: coverArt, requestSize: size,
                                                              key: "\(coverArt)_\(size)") else { return nil }
        let color = await Task.detached(priority: .userInitiated) {
            FaceFraming.upright(image).map { tone(dominant(in: $0)) }
        }.value
        if let color { cache.setObject(Box(color), forKey: coverArt as NSString) }
        return color
    }

    /// Not an `NSCache`: iOS empties those when the app leaves the screen, and a page open then
    /// came back grey and without its cover, which waits for this colour.
    // ponytail: never trimmed, one small colour per cover opened since launch.
    private static let feet = OSAllocatedUnfairLock<[String: UIColor]>(initialState: [:])

    static func cachedFoot(_ coverArt: String, cacheToken: String? = nil) -> UIColor? {
        feet.withLock { $0[footKey(coverArt, cacheToken)] }
    }

    /// A mix cover photo's foot, kept under the mix's key: from the copy already in memory,
    /// the page opens on the photo's colour from the first frame.
    static func mixFoot(_ art: MixCoverArt, key: String) -> UIColor? {
        let cacheKey = "mix:\(key)"
        if let hit = feet.withLock({ $0[cacheKey] }) { return hit }
        guard let cg = (art.duotone ?? art.portrait.image).cgImage else { return nil }
        // Darkened for white type as an album's page is: a pale photo foot left the title,
        // the songs and the Play button white on near-white.
        let color = underWhite(pageColor(in: cg))
        feet.withLock { $0[cacheKey] = color }
        return color
    }

    /// A playlist's cover is kept under its `changed` token as well, so a new picture
    /// gets a new colour — and the copy the grid already holds is found.
    private static func footKey(_ coverArt: String, _ cacheToken: String?) -> String {
        cacheToken.map { "\(coverArt)_\($0)" } ?? coverArt
    }

    /// `foot` from a copy of the cover already in hand, at once, any size: the page opens in
    /// its colour on the first frame instead of after a fetch, cover and colour together.
    static func footNow(_ coverArt: String, cacheToken: String? = nil) -> UIColor? {
        if let hit = cachedFoot(coverArt, cacheToken: cacheToken) { return hit }
        guard let image = ArtworkCache.shared.cachedImageAnySize(forCoverArt: coverArt, cacheToken: cacheToken)
                ?? ArtworkCache.shared.cachedImage(forCoverArt: coverArt, atLeast: 0, cacheToken: cacheToken)?.image,
              let cg = FaceFraming.upright(image) else { return nil }
        let color = underWhite(pageColor(in: cg))
        feet.withLock { $0[footKey(coverArt, cacheToken)] = color }
        return color
    }

    /// The colour along the foot of a cover, as a page colour: what a cover opening the page
    /// edge to edge dissolves into, so the picture and the page meet without a seam.
    static func foot(_ coverArt: String, size: Int = ArtworkCache.thumbSize, cacheToken: String? = nil) async -> UIColor? {
        if let hit = cachedFoot(coverArt, cacheToken: cacheToken) { return hit }
        // The cover's own key: one download for the picture and its colour, not two.
        let key = cacheToken.map { "\(coverArt)_\($0)_\(size)" } ?? "\(coverArt)_\(size)"
        guard let image = await ArtworkCache.shared.fetchImage(coverArt: coverArt, requestSize: size,
                                                              key: key) else { return nil }
        let color = await Task.detached(priority: .userInitiated) {
            FaceFraming.upright(image).map { underWhite(pageColor(in: $0)) }
        }.value
        if let color { feet.withLock { $0[footKey(coverArt, cacheToken)] = color } }
        return color
    }

    /// The foot's colour when it has one. A white or grey foot under a colourful picture
    /// (a face on a white sleeve) gives the picture's own main colour instead: a grey page
    /// under a multicoloured cover reads as a wash, not as the cover. A dark foot stays: under
    /// a photo fading to black, the main colour (a face's skin) made a beige page the dark
    /// picture blurred into.
    static func pageColor(in cg: CGImage) -> UIColor {
        let foot = footColor(in: cg)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        foot.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        guard s < 0.15, b >= 0.45 else { return foot }
        let main = dominant(in: cg)
        return saturation(main) >= 0.25 ? main : foot
    }

    private static func saturation(_ color: UIColor) -> CGFloat {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return s
    }

    /// The average of a picture's bottom sixth.
    static func footColor(in cg: CGImage) -> UIColor {
        let n = 24, rows = 4
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .gray }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var sum: [CGFloat] = [0, 0, 0]
        for y in (n - rows)..<n { for x in 0..<n { for c in 0..<3 { sum[c] += CGFloat(px[(y * n + x) * 4 + c]) } } }
        let count = CGFloat(n * rows * 255)
        return UIColor(red: sum[0] / count, green: sum[1] / count, blue: sum[2] / count, alpha: 1)
    }

    /// `color` as bright as it can stay with white text on it at 4.5:1 or better: a pink stays
    /// a lively pink, a yellow goes down to ochre. Very dark colours are kept as they are.
    static func underWhite(_ color: UIColor) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let sat = s < 0.1 ? s : min(s, 0.9)
        // A colourless page goes to charcoal: mid grey under white type looked washed out.
        var bright = min(b, s < 0.1 ? 0.26 : 0.72)
        func luminance(_ v: CGFloat) -> CGFloat {
            var r: CGFloat = 0, g: CGFloat = 0, bl: CGFloat = 0, al: CGFloat = 0
            UIColor(hue: h, saturation: sat, brightness: v, alpha: 1).getRed(&r, green: &g, blue: &bl, alpha: &al)
            let lin = { (c: CGFloat) in c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(bl)
        }
        while bright > 0.08, luminance(bright) > 0.18 { bright -= 0.02 }
        return UIColor(hue: h, saturation: sat, brightness: max(bright, 0.07), alpha: 1)
    }

    /// `color` as a page tint: dark and still coloured behind white text; a pale wash in light
    /// mode. Greys stay grey rather than being pushed to an invented hue.
    static func tone(_ color: UIColor) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let neutral = s < 0.12
        let dark = UIColor(hue: h, saturation: neutral ? s : min(0.75, max(0.4, s)), brightness: 0.38, alpha: 1)
        let light = UIColor(hue: h, saturation: neutral ? s : 0.22, brightness: 0.96, alpha: 1)
        #if canImport(UIKit)
        return UIColor { $0.userInterfaceStyle == .dark ? dark : light }
        #else
        return NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
        #endif
    }

    /// The picture's most present colour: the hue carrying the most saturated, lit pixels,
    /// averaged over those pixels. A picture with almost no colour gives its plain average.
    static func dominant(in cg: CGImage) -> UIColor {
        let n = 24
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .gray }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var weights = [CGFloat](repeating: 0, count: 12)
        var sums = [[CGFloat]](repeating: [0, 0, 0], count: 12)
        var total: [CGFloat] = [0, 0, 0]
        for i in 0..<(n * n) {
            let rgb = (0..<3).map { CGFloat(px[i * 4 + $0]) / 255 }
            for c in 0..<3 { total[c] += rgb[c] }
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
            UIColor(red: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1).getHue(&h, saturation: &s, brightness: &v, alpha: &a)
            guard s > 0.2, v > 0.15 else { continue }
            let bin = min(11, Int(h * 12))
            weights[bin] += s * v
            for c in 0..<3 { sums[bin][c] += rgb[c] * s * v }
        }
        let count = CGFloat(n * n)
        guard let best = weights.indices.max(by: { weights[$0] < weights[$1] }),
              weights[best] > count * 0.03 else {
            return UIColor(red: total[0] / count, green: total[1] / count, blue: total[2] / count, alpha: 1)
        }
        let w = weights[best]
        return UIColor(red: sums[best][0] / w, green: sums[best][1] / w, blue: sums[best][2] / w, alpha: 1)
    }
}

/// The page canvas with a tint washed over its top, running up under the navigation bar.
struct TintedCanvas: View {
    let tint: UIColor?
    var height: CGFloat = 440

    var body: some View {
        ZStack(alignment: .top) {
            Color.themeBg
            if let tint {
                let color = Color(uiColor: tint)
                LinearGradient(stops: [.init(color: color, location: 0),
                                       .init(color: color.opacity(0.55), location: 0.45),
                                       .init(color: color.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: height)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.4), value: tint)
    }
}

/// `TintedCanvas` in the colour of a cover-art id.
struct ArtworkCanvas: View {
    let coverArt: String?
    var height: CGFloat = 440

    @State private var loaded: (key: String, color: UIColor)?

    var body: some View {
        let tint = coverArt.flatMap { key in loaded?.key == key ? loaded?.color : PageTint.cached(key) }
        TintedCanvas(tint: tint, height: height)
            .task(id: coverArt) {
                guard let coverArt, loaded?.key != coverArt,
                      let color = await PageTint.load(coverArt), !Task.isCancelled else { return }
                loaded = (coverArt, color)
            }
    }
}
