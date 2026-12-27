import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import CoreText

// The editorial templates. Each is laid out for a side of `s` points, so the same cover is
// drawn crisp at 40 pt in a list and at 260 pt in a header. With no photo — while it loads,
// or on a server without artist pictures — each still draws a complete, typographic cover.

// MARK: - Fade

extension EnvironmentValues {
    /// Off for a cover drawn while Aura isn't on screen, for the watch or the car: a blur is
    /// work for the graphics chip, which iOS keeps from it then.
    @Entry var coverBlurs = true
}

/// Mixes, genres and radios: the artist's photo high in the square, its face kept clear of
/// the text, melting into a band of its own colour that carries the title. The photo softens
/// as it goes, and the band takes the most vivid colour of the part of the photo it covers,
/// so photo and band meet without a line. Without a photo, the band colour fills the square.
struct FadeCoverTemplate: View {
    let portrait: CoverPortrait?
    /// Drawn in place of `portrait.image` — the genre duotone — framed the same way.
    var image: UIImage? = nil
    let kicker: String
    let title: String
    /// Over the photo, the band's colour comes from the photo; this is used without one, and
    /// always when `image` replaces the photo.
    let field: UIColor
    var ink: Color = .white
    /// A kicker that is a sign rather than a word — Nonstop's ∞ — drawn this much larger.
    var kickerScale: CGFloat = 1
    let s: CGFloat
    @Environment(\.coverBlurs) private var blurs

    var body: some View {
        let box = CGSize(width: s, height: s)
        let frame = portrait.map { FadeCoverLayout.frame($0, box: s) }
        let band: UIColor = {
            guard image == nil, let portrait, let frame else { return field }
            return FadeCoverLayout.bandColor(portrait, frame: frame, box: s) ?? field
        }()
        let bandColor = Color(uiColor: band)
        ZStack(alignment: .topLeading) {
            bandColor
            if let portrait, let frame {
                let picture = image ?? portrait.image
                photo(picture, frame)
                    .mask(alignment: .top) {
                        // A photo too short for the square ends feathered, not cut.
                        LinearGradient(stops: [.init(color: .black, location: max(0, 1 - 0.14 / (frame.height / s))),
                                               .init(color: .clear, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(width: frame.width, height: frame.height)
                            .offset(x: frame.minX, y: frame.minY)
                            .frame(width: s, height: s, alignment: .topLeading)
                            .environment(\.layoutDirection, .leftToRight)
                    }
                // Softens on its way into the band.
                if blurs {
                    photo(picture, frame)
                        .blur(radius: s * 0.035)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0.36),
                                                     .init(color: .black, location: 0.72)],
                                             startPoint: .top, endPoint: .bottom))
                }
                LinearGradient(stops: FadeCoverLayout.eased(bandColor, from: 0.38, to: 0.9),
                               startPoint: .top, endPoint: .bottom)
                LinearGradient(stops: [.init(color: .black.opacity(0.28), location: 0),
                                       .init(color: .clear, location: 0.26)],
                               startPoint: .top, endPoint: .bottom)
            }
            PlayMark().fill(ink)
                .frame(width: s * 0.05, height: s * 0.058)
                .padding(s * 0.07)
            FadeCoverTitle(kicker: kicker, title: title, ink: ink, kickerScale: kickerScale, s: s)
                .frame(width: s, height: s, alignment: .bottomLeading)
        }
        .frame(width: box.width, height: box.height)
        .clipped()
    }

    private func photo(_ picture: UIImage, _ frame: CGRect) -> some View {
        Image(uiImage: picture)
            .resizable()
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
            .frame(width: s, height: s, alignment: .topLeading)
            .clipped()
            .environment(\.layoutDirection, .leftToRight)
    }
}

/// The kicker over the title, bottom-left. The title is as big as it can be on one line,
/// down to 17 % of the side; past that, two lines at 20 %. Each line sits on its letters'
/// ink, so its left and right margins are the same to the eye.
struct FadeCoverTitle: View {
    let kicker: String
    let title: String
    let ink: Color
    var kickerScale: CGFloat = 1
    let s: CGFloat

    private static let largest: CGFloat = 0.23
    private static let smallest: CGFloat = 0.17
    private static let wrapped: CGFloat = 0.20
    private static let tracking: CGFloat = -0.03
    /// Line pitch of a two-line title, as a share of the size.
    private static let pitch: CGFloat = 0.9

    /// The last line's baseline, up from the bottom edge, as a share of the side.
    private static let baseline: CGFloat = 0.09
    /// Between the kicker's lowest ink and the title's highest — an i's dot or an accent
    /// included, not just the capitals.
    private static let gap: CGFloat = 0.024

    var body: some View {
        let margin = s * 0.07
        let column = s - 2 * margin
        let (lines, size) = Self.layout(title, column: column, s: s)
        let kickerSize = s * 0.06 * kickerScale
        // A sign drawn larger is drawn heavy too, or its stroke goes thin beside the title.
        let kickerHeavy = kickerScale > 1
        // Every line is placed by its baseline, worked out from the letters' own ink, so the
        // spacing is what the eye sees rather than what the fonts' line boxes leave.
        let last = s * (1 - Self.baseline)
        let baselines = lines.indices.map { last - CGFloat(lines.count - 1 - $0) * size * Self.pitch }
        let inks = lines.map { FadeCoverLayout.ink($0, size: size, tracking: size * Self.tracking) }
        let titleTop = (baselines.first ?? last) - max(FadeCoverLayout.capHeight(size), inks.first?.maxY ?? 0)
        let kickerInk = FadeCoverLayout.ink(kicker, size: kickerSize, tracking: 0, heavy: kickerHeavy)
        let kickerBaseline = titleTop - s * Self.gap - max(0, -kickerInk.minY)
        ZStack {
            if !kicker.isEmpty {
                Text(verbatim: kicker)
                    .font(.system(size: kickerSize, weight: kickerHeavy ? .heavy : .bold))
                    .foregroundStyle(ink.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: column, alignment: .leading)
                    .onBaseline(x: margin - kickerInk.minX, y: kickerBaseline, in: s)
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                Text(verbatim: line)
                    .font(.system(size: size, weight: .heavy))
                    .tracking(size * Self.tracking)
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .fixedSize()
                    .onBaseline(x: margin - inks[i].minX, y: baselines[i], in: s)
            }
        }
        .frame(width: s, height: s, alignment: .topLeading)
        .shadow(color: .black.opacity(0.35), radius: s * 0.025, y: s * 0.003)
    }

    /// The lines and their size, for `column` points of ink.
    static func layout(_ title: String, column: CGFloat, s: CGFloat) -> ([String], CGFloat) {
        func width(_ text: String, _ size: CGFloat) -> CGFloat {
            FadeCoverLayout.ink(text, size: size, tracking: size * tracking).width
        }
        let big = s * largest
        let one = min(big, big * column / max(1, width(title, big)))
        let words = title.split(separator: " ").map(String.init)
        guard one < s * smallest, words.count > 1 else { return ([title], one) }
        // The break that leaves the two lines closest in length.
        let size = s * wrapped
        let split = (1..<words.count).min { a, b in
            func longest(_ i: Int) -> CGFloat {
                max(width(words[..<i].joined(separator: " "), size), width(words[i...].joined(separator: " "), size))
            }
            return longest(a) < longest(b)
        } ?? 1
        let lines = [words[..<split].joined(separator: " "), words[split...].joined(separator: " ")]
        let widest = lines.map { width($0, size) }.max() ?? 1
        return (lines, min(size, size * column / max(1, widest)))
    }
}

private extension View {
    /// Puts a line of text with its baseline at `y` and its origin at `x`, in an `s` square:
    /// the frame aligns the baseline, not the line box, to its top.
    func onBaseline(x: CGFloat, y: CGFloat, in s: CGFloat) -> some View {
        alignmentGuide(.top) { $0[.firstTextBaseline] }
            .frame(width: s, height: s, alignment: .topLeading)
            .offset(x: x, y: y)
    }
}

enum FadeCoverLayout {
    /// Where the face goes, as a share of the side, and how tall it is drawn.
    private static let faceCentre = CGPoint(x: 0.5, y: 0.29)
    private static let faceHeight: CGFloat = 0.26
    private static let maxZoom: CGFloat = 1.8

    /// The photo's rectangle in a square of side `box`: filling it, enlarged until the face
    /// is `faceHeight` tall, the face centred on `faceCentre` as far as the edges allow. Only
    /// the bottom may open — the band covers it.
    static func frame(_ p: CoverPortrait, box: CGFloat) -> CGRect {
        let px = p.image.size
        let fill = box / max(1, min(px.width, px.height))
        let base = CGSize(width: px.width * fill, height: px.height * fill)
        let f = p.face ?? CGRect(x: 0.4, y: 0.25, width: 0.2, height: 0.2)
        let zoom = min(maxZoom, max(1, faceHeight / max(0.01, f.height * base.height / box)))
        let size = CGSize(width: base.width * zoom, height: base.height * zoom)
        let x = min(0, max(box - size.width, faceCentre.x * box - f.midX * size.width))
        let y = min(0, faceCentre.y * box - f.midY * size.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    private final class Box {
        let color: UIColor
        init(_ color: UIColor) { self.color = color }
    }

    private static let colors: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.countLimit = 64
        return cache
    }()

    /// The most vivid colour of the photo where it meets the band (55–78 % down the square),
    /// darkened for white type as a page is. The framing scales with the side, so one
    /// colour per photo serves every size.
    static func bandColor(_ p: CoverPortrait, frame: CGRect, box: CGFloat) -> UIColor? {
        let key = "\(p.artistId)|\(Int(p.image.size.width))x\(Int(p.image.size.height))" as NSString
        if let hit = colors.object(forKey: key) { return hit.color }
        guard let cg = FaceFraming.upright(p.image) else { return nil }
        let n = 48
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let k = CGFloat(n) / box
        // Bitmap rows run top-down; CoreGraphics' y runs bottom-up.
        ctx.draw(cg, in: CGRect(x: frame.minX * k, y: CGFloat(n) - frame.maxY * k,
                                width: frame.width * k, height: frame.height * k))
        let photoBottom = min(1, frame.maxY / box)
        let to = min(0.78, photoBottom), from = min(0.55, max(0, to - 0.2))
        let rows = Int(from * CGFloat(n))..<max(Int(from * CGFloat(n)) + 1, Int(to * CGFloat(n)))
        let color = PageTint.underWhite(vivid(px, n: n, rows: rows))
        colors.setObject(Box(color), forKey: key)
        return color
    }

    /// As `PageTint.dominant`, weighted by saturation squared: a red jacket beats the skin
    /// beside it, and a blue sea isn't averaged with a face into grey.
    private static func vivid(_ px: [UInt8], n: Int, rows: Range<Int>) -> UIColor {
        var weights = [CGFloat](repeating: 0, count: 12)
        var sums = [[CGFloat]](repeating: [0, 0, 0], count: 12)
        var total: [CGFloat] = [0, 0, 0]
        var count: CGFloat = 0
        for y in rows where y < n {
            for x in 0..<n {
                let i = (y * n + x) * 4
                let rgb = (0..<3).map { CGFloat(px[i + $0]) / 255 }
                for c in 0..<3 { total[c] += rgb[c] }
                count += 1
                let hi = rgb.max() ?? 0, lo = rgb.min() ?? 0
                let sat = hi > 0 ? (hi - lo) / hi : 0
                guard sat > 0.2, hi > 0.15 else { continue }
                var hue: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                UIColor(red: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1).getHue(&hue, saturation: &s, brightness: &b, alpha: &a)
                let bin = min(11, Int(hue * 12))
                let w = sat * sat * hi
                weights[bin] += w
                for c in 0..<3 { sums[bin][c] += rgb[c] * w }
            }
        }
        let n = max(1, count)
        guard let best = weights.indices.max(by: { weights[$0] < weights[$1] }), weights[best] > n * 0.01 else {
            return UIColor(red: total[0] / n, green: total[1] / n, blue: total[2] / n, alpha: 1)
        }
        let w = weights[best]
        return UIColor(red: sums[best][0] / w, green: sums[best][1] / w, blue: sums[best][2] / w, alpha: 1)
    }

    /// Transparent at `from`, solid at `to` (shares of the height), on a smoothstep: a straight
    /// ramp showed where it began as a line across the photo.
    static func eased(_ color: Color, from: CGFloat, to: CGFloat) -> [Gradient.Stop] {
        (0...12).map { i in
            let t = CGFloat(i) / 12
            return .init(color: color.opacity(t * t * (3 - 2 * t)), location: from + (to - from) * t)
        }
    }

    /// The system font, heavy for titles, bold for kickers.
    private static func font(_ size: CGFloat, heavy: Bool = true) -> CTFont {
        #if canImport(UIKit)
        UIFont.systemFont(ofSize: size, weight: heavy ? .heavy : .bold) as CTFont
        #else
        NSFont.systemFont(ofSize: size, weight: heavy ? .heavy : .bold) as CTFont
        #endif
    }

    static func capHeight(_ size: CGFloat) -> CGFloat { CTFontGetCapHeight(font(size)) }

    /// The letters' ink, from the text origin: `minX` is how far the first letter starts in.
    static func ink(_ text: String, size: CGFloat, tracking: CGFloat, heavy: Bool = true) -> CGRect {
        let attributed = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font(size, heavy: heavy),
            NSAttributedString.Key(kCTKernAttributeName as String): tracking,
        ])
        return CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(attributed), .useGlyphPathBounds)
    }
}

// MARK: - Year

/// The period set huge, the artist cut out and standing in front of its lower half.
struct YearCoverTemplate: View {
    let portrait: CoverPortrait?
    let period: String
    let kicker: String
    let s: CGFloat

    static let colors: [Color] = [0xFF6B2C, 0xC2185B, 0x311B92].map { Color(uiColor: CoverPalette.ui($0)) }

    var body: some View {
        let g = CoverGrid(s: s)
        let text = period.uppercased()
        let size = CoverMetrics.fit(text, CoverFont.title, width: g.column, maxCap: s * 0.42)
        let cap = CoverMetrics(CoverFont.title, size).cap
        let top = g.margin + CoverLockup.height(s) + s * 0.035
        let box = CGSize(width: s, height: s)
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: Self.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            CapText(text: text, font: CoverFont.title, size: size, color: .white)
                .padding(.leading, g.margin).padding(.top, top)
            if let portrait, let subject = portrait.subject {
                // The top of the head lands a little past the middle of the figures.
                let headTarget = (top + cap * 0.62) / s
                // Face-to-head distance is a share of the photo; the target is a share of the
                // box, and the photo is drawn taller than the box once scaled to fill it.
                let px = portrait.image.size
                let drawnHeight = px.height * max(s / max(1, px.width), s / max(1, px.height))
                let faceToHeadTop = ((portrait.face?.midY ?? 0.4) - portrait.headTop) * drawnHeight / s
                FramedPortrait(image: subject,
                               framing: CoverFraming(portrait, box: box,
                                                     target: CGPoint(x: 0.5, y: headTarget + faceToHeadTop),
                                                     maxTopGap: 0.5),
                               box: box)
            }
            CoverLockup(label: kicker, s: s, mark: .white).padding(g.margin)
        }
        .frame(width: s, height: s)
        .clipped()
    }
}
