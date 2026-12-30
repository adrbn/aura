import SwiftUI
import CryptoKit

/// Up to five more photos of an artist from TheAudioDB (its public key): the portrait
/// and the four fan-art shots. Only for an exact name match.
enum ArtistGallery {
    private struct Search: Decodable {
        let artists: [[String: String?]]?
    }

    /// TheAudioDB's entry for exactly this name, nil when it has none.
    static func entry(for name: String) async -> [String: String?]? {
        var parts = URLComponents(string: "https://www.theaudiodb.com/api/v1/json/123/search.php")!
        parts.queryItems = [URLQueryItem(name: "s", value: name)]
        guard let url = parts.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let artist = (try? JSONDecoder().decode(Search.self, from: data))?.artists?.first,
              artist["strArtist"]??.caseInsensitiveCompare(name) == .orderedSame else { return nil }
        return artist
    }

    static func images(for name: String) async -> [UIImage] {
        guard let artist = await entry(for: name) else { return [] }
        let urls = ["strArtistThumb", "strArtistFanart", "strArtistFanart2", "strArtistFanart3", "strArtistFanart4"]
            .compactMap { artist[$0] ?? nil }.compactMap(URL.init(string:))
        return await withTaskGroup(of: (Int, UIImage?).self) { group in
            for (i, url) in urls.enumerated() {
                group.addTask {
                    let key = "adb_" + SHA256.hash(data: Data(url.absoluteString.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
                    if let hit = ArtworkCache.shared.image(for: key) { return (i, hit) }
                    guard let (data, _) = try? await URLSession.shared.data(from: url),
                          let img = UIImage(data: data) else { return (i, nil) }
                    ArtworkCache.shared.store(img, for: key)
                    return (i, img)
                }
            }
            var out: [(Int, UIImage)] = []
            for await (i, img) in group { if let img { out.append((i, img)) } }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }
}

/// An artist's logo — the transparent word mark TheAudioDB keeps for Kodi — shown in place
/// of the name over their photo. Only for an exact name match, only a logo on a
/// transparent ground: a logo printed on a box would come out as a white block.
enum ArtistLogo {
    /// Names already looked up without a logo this session, so a page opens without asking again.
    private static let misses = NSCache<NSString, NSNumber>()
    private static let memory = NSCache<NSString, UIImage>()
    /// The logo's own PNG on disk: the artwork cache saves JPEG, which drops the
    /// transparency, and a mark drawn as a template then came back as a white block.
    private static var folder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ArtistLogos", isDirectory: true)
    }

    /// "5": white letters on their dark shadow kept as the letters. "4": two-tone marks kept as their dark letters. "3": logos kept trimmed of their empty border and of their glow; older ones are fetched again.
    private static func key(_ name: String) -> String {
        "adblogo5_" + SHA256.hash(data: Data(name.lowercased().utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
    }

    /// The logo already on this phone, without asking the network.
    static func cached(for name: String) -> UIImage? {
        guard !name.isEmpty else { return nil }
        let key = key(name)
        if let hit = memory.object(forKey: key as NSString) { return hit }
        guard let data = (try? Data(contentsOf: chosenFile(name))) ?? (try? Data(contentsOf: folder.appendingPathComponent(key + ".png"))),
              let hit = UIImage(data: data) else { return nil }
        memory.setObject(hit, forKey: key as NSString)
        return hit
    }

    static func image(for name: String) async -> UIImage? {
        guard !name.isEmpty else { return nil }
        if let hit = cached(for: name) { return hit }
        guard misses.object(forKey: name as NSString) == nil else { return nil }
        let key = key(name)
        let file = folder.appendingPathComponent(key + ".png")
        guard let link = await ArtistGallery.entry(for: name)?["strArtistLogo"] ?? nil,
              let url = URL(string: link),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let raw = UIImage(data: data), isClear(raw) else {
            misses.setObject(1, forKey: name as NSString)
            return nil
        }
        let logo = trimmed(withoutGlow(lettersOnly(raw)))
        memory.setObject(logo, forKey: key as NSString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? (logo.pngData() ?? data).write(to: file)
        return logo
    }

    // MARK: The listener's own logo

    /// Goes up each time a logo is chosen or removed, for the pages already showing one.
    static let versionKey = "artistLogoVersion"

    /// Kept out of the caches: nothing could bring back a logo the listener chose.
    private static func chosenFile(_ name: String) -> URL {
        URL.applicationSupportDirectory.appending(path: "ArtistLogos/\(key(name)).png")
    }

    static func isChosen(for name: String) -> Bool {
        FileManager.default.fileExists(atPath: chosenFile(name).path)
    }

    /// Keeps this picture as the artist's logo. False when no mark can be told from its
    /// background, as in a photo.
    static func choose(_ data: Data, for name: String) -> Bool {
        guard let raw = UIImage(data: data), let mark = mark(from: raw), let png = mark.pngData() else { return false }
        let file = chosenFile(name)
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try png.write(to: file, options: .atomic)
        } catch {
            AppLogger.shared.log("🖼️ Artist logo not saved: \(error.localizedDescription)")
            return false
        }
        memory.setObject(mark, forKey: key(name) as NSString)
        changed()
        return true
    }

    static func removeChosen(for name: String) {
        try? FileManager.default.removeItem(at: chosenFile(name))
        memory.removeObject(forKey: key(name) as NSString)
        changed()
    }

    private static func changed() {
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: versionKey) + 1, forKey: versionKey)
    }

    /// The mark in a picture the listener chose: as TheAudioDB's when it is see-through, cut
    /// out of its plain background otherwise.
    static func mark(from image: UIImage) -> UIImage? {
        if isClear(image) { return trimmed(withoutGlow(lettersOnly(image))) }
        guard let cut = cutOut(image), isClear(cut) else { return nil }
        return trimmed(cut)
    }

    /// What stands out from the lightness of the picture's border. Nil when the border isn't
    /// one plain colour.
    private static func cutOut(_ image: UIImage) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        // A logo is shown 300 points wide at most: a larger picture only takes longer.
        let scale = min(1, 1200 / Double(max(cg.width, cg.height)))
        let w = max(1, Int(Double(cg.width) * scale)), h = max(1, Int(Double(cg.height) * scale))
        var px = [UInt8](repeating: 0, count: w * h)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let border = px.indices.filter { $0 < w || $0 >= w * (h - 1) || $0 % w == 0 || $0 % w == w - 1 }
            .map { Double(px[$0]) / 255 }.sorted()
        let ground = border[border.count / 2]
        guard border.count(where: { abs($0 - ground) < 0.08 }) > border.count * 9 / 10 else { return nil }
        var out = [UInt8](repeating: 0, count: w * h * 4)
        for i in px.indices {
            let alpha = UInt8(min(max((abs(Double(px[i]) / 255 - ground) - 0.12) / 0.4, 0), 1) * 255)
            for c in 0..<4 { out[i * 4 + c] = alpha }
        }
        guard let made = CGContext(data: &out, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                   space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage() else { return nil }
        return UIImage(cgImage: made, scale: image.scale, orientation: .up)
    }

    /// The mark without the empty border TheAudioDB's 800 × 310 canvas puts around it:
    /// centred in that canvas it stood off the left edge and came out small.
    private static func trimmed(_ image: UIImage) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let w = cg.width, h = cg.height
        var alpha = [UInt8](repeating: 0, count: w * h)
        guard let ctx = CGContext(data: &alpha, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return image }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w where alpha[y * w + x] > 16 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY,
              let cut = cg.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
        else { return image }
        return UIImage(cgImage: cut, scale: image.scale, orientation: .up)
    }

    /// A two-tone mark, dark letters on a light badge (Orelsan's), keeps only its letters:
    /// drawn in one colour, the badge and the letters made one white block. Light letters over
    /// their own dark shadow or outline (Air's, the Beatles') keep the letters instead.
    static func lettersOnly(_ image: UIImage) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Premultiplied: a pixel's colour over its alpha is its own lightness.
        func lightness(_ i: Int) -> Double {
            let a = Double(px[i + 3])
            return (0.3 * Double(px[i]) + 0.59 * Double(px[i + 1]) + 0.11 * Double(px[i + 2])) / a
        }
        var solid = 0, dark = 0, light = 0
        for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] > 200 {
            solid += 1
            let l = lightness(i)
            if l < 0.35 { dark += 1 } else if l > 0.65 { light += 1 }
        }
        guard solid > 0, Double(dark) / Double(solid) > 0.15, Double(light) / Double(solid) > 0.15 else { return image }
        let keepsLight = light > dark && darkSurrounds(w: w, h: h, tone: { p in
            guard px[p * 4 + 3] > 200 else { return .clear }
            let l = lightness(p * 4)
            return l < 0.35 ? .dark : l > 0.65 ? .light : .mid
        })
        var out = px
        for i in stride(from: 0, to: px.count, by: 4) {
            let l = px[i + 3] == 0 ? 0 : lightness(i)
            let a = Double(px[i + 3]) / 255 * min(max((keepsLight ? l - 0.4 : 0.6 - l) / 0.3, 0), 1)
            let v = UInt8((a * 255).rounded())
            out[i] = v; out[i + 1] = v; out[i + 2] = v; out[i + 3] = v
        }
        guard let made = CGContext(data: &out, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                   space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        else { return image }
        return UIImage(cgImage: made, scale: image.scale, orientation: .up)
    }

    private enum Tone { case clear, dark, mid, light }

    /// Whether the dark of a two-tone mark lies around the light: it makes a fair part of the
    /// mark's rim, and most of it joins up with that rim. Dark letters inside a badge don't.
    private static func darkSurrounds(w: Int, h: Int, tone: (Int) -> Tone) -> Bool {
        let tones = (0..<(w * h)).map(tone)
        func neighbours(_ p: Int) -> [Int] {
            let x = p % w
            return [p - w, p + w, x > 0 ? p - 1 : -1, x < w - 1 ? p + 1 : -1].filter { $0 >= 0 && $0 < w * h }
        }
        // Three pixels in, past the hairline many marks are cut out with.
        var rim = tones.map { $0 == .clear }
        var edge = rim.indices.filter { rim[$0] }
        for _ in 0..<3 {
            edge = edge.flatMap(neighbours).filter { p in
                guard !rim[p] else { return false }
                rim[p] = true
                return true
            }
        }
        var queue = tones.indices.filter { rim[$0] && tones[$0] == .dark }
        let lightRim = tones.indices.count { rim[$0] && tones[$0] == .light }
        guard Double(queue.count) > 0.15 * Double(queue.count + lightRim) else { return false }
        var seen = Set(queue)
        while let p = queue.popLast() {
            for n in neighbours(p) where tones[n] == .dark && seen.insert(n).inserted { queue.append(n) }
        }
        return Double(seen.count) > 0.5 * Double(tones.count { $0 == .dark })
    }

    /// The mark without the soft glow many logos carry for a dark page. Drawn in one colour, the
    /// glow turned white with the letters and made them thick and blurred; only the solid
    /// pixels are kept, their edges smoothed. A logo that is all soft is left as it is.
    private static func withoutGlow(_ image: UIImage) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var before = 0, after = 0
        var out = px
        for i in stride(from: 0, to: px.count, by: 4) {
            let a = Double(px[i + 3]) / 255
            let t = min(max((a - 0.7) / 0.25, 0), 1)
            let kept = UInt8((t * t * (3 - 2 * t) * 255).rounded())
            before += Int(px[i + 3]); after += Int(kept)
            // White, premultiplied: the logo is drawn as a template, so only the alpha counts.
            out[i] = kept; out[i + 1] = kept; out[i + 2] = kept; out[i + 3] = kept
        }
        guard before > 0, Double(after) / Double(before) > 0.4,
              let made = CGContext(data: &out, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                   space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        else { return image }
        return UIImage(cgImage: made, scale: image.scale, orientation: .up)
    }

    /// Whether most of the logo is see-through, as a word mark on nothing is.
    private static func isClear(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage else { return false }
        let w = 48, h = 24
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let solid = stride(from: 3, to: px.count, by: 4).filter { px[$0] > 128 }.count
        return Double(solid) / Double(w * h) < 0.6
    }
}

#if os(macOS)
extension NSImage {
    /// UIKit's spelling, for the logo kept on disk.
    func pngData() -> Data? {
        guard let cg = cgImage else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }
}
#endif
