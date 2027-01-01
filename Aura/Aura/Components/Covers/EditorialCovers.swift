import os
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// MARK: - Artists of a song list

enum CoverArtists {
    /// The artists of `songs`, most frequent first, ties in order of appearance.
    static func ranked(_ songs: [Song]) -> [ArtistRef] {
        var counts: [String: Int] = [:]
        var order: [ArtistRef] = []
        for song in songs {
            guard let ref = lead(of: song) else { continue }
            if counts[ref.id] == nil { order.append(ref) }
            counts[ref.id, default: 0] += 1
        }
        return order.enumerated()
            .sorted { a, b in
                let (ca, cb) = (counts[a.element.id] ?? 0, counts[b.element.id] ?? 0)
                return ca != cb ? ca > cb : a.offset < b.offset
            }
            .map(\.element)
    }

    /// Mixes shown side by side, each led by an artist none of the ones before it leads. Led
    /// by whoever plays most, the radar and an evening mix both went to the same face. The
    /// artists already leading move to the back rather than out, so a mix made only of them
    /// keeps a cover — and the strip under its title still names them.
    static func distinctLeads(_ mixes: [Mix]) -> [Mix] {
        var leading = Set<String>()
        return mixes.map { mix in
            let order = mix.coverArtists ?? ranked(mix.songs)
            let reordered = order.filter { !leading.contains($0.id) } + order.filter { leading.contains($0.id) }
            if let lead = reordered.first { leading.insert(lead.id) }
            guard reordered.map(\.id) != order.map(\.id) else { return mix }
            return Mix(id: mix.id, title: mix.title, subtitle: mix.subtitle, songs: mix.songs,
                       kind: mix.kind, templateSeed: mix.templateSeed, coverArtists: reordered)
        }
    }

    /// The song's main artist. `artists` credits each name on its own; `artist` runs every
    /// name together, so it only stands in when the server predates the credits.
    static func lead(of song: Song) -> ArtistRef? {
        if let first = song.artists?.first, !first.id.isEmpty { return first }
        guard let id = song.artistId, !id.isEmpty else { return nil }
        return ArtistRef(id: id, name: song.artist ?? "")
    }
}

// MARK: - Mix

/// What a mix's cover shows, worked out from the mix alone.
struct MixCoverSpec {
    enum Template {
        case mix(kicker: String, title: String)
        case genre(words: [String])
        case year(period: String)
    }

    let template: Template
    /// Most-played first; the first with a photo leads the cover.
    let artists: [ArtistRef]
    let seed: String
    /// The lead artist's album cover, for when the catalogue has no photo of anyone.
    let fallbackCoverArt: String?

    /// Artists tried for the photo before settling for an album cover.
    private static let photoCandidates = 3

    init(_ mix: Mix) {
        seed = mix.id
        artists = mix.coverArtists ?? CoverArtists.ranked(mix.songs)
        let leadId = artists.first?.id
        fallbackCoverArt = (mix.songs.first { CoverArtists.lead(of: $0)?.id == leadId } ?? mix.songs.first)?
            .displayCoverArt
        let key = mix.templateSeed ?? ""
        switch mix.kind ?? .generic {
        case .genre:
            let words = (mix.templateSeed ?? mix.title)
                .split(whereSeparator: { $0 == " " || $0 == "/" })
                .prefix(3).map(String.init)
            template = .genre(words: words.isEmpty ? [mix.title] : words)
        case .timeOfDay:
            template = .mix(kicker: String(localized: "Mix"), title: Self.daypart(key))
        case .mood:
            template = .mix(kicker: String(localized: "Mix"), title: Self.mood(key))
        case .discovery:
            template = .mix(kicker: String(localized: "For You"), title: String(localized: "Discoveries"))
        case .discoverDaily:
            template = .mix(kicker: String(localized: "For You"), title: String(localized: "Discover Daily"))
        case .radar:
            template = .mix(kicker: String(localized: "New Releases"), title: String(localized: "Radar"))
        case .retrospective:
            // Like Nonstop and Radar: the lead artist's photo, "Wrapped" over the year.
            template = .mix(kicker: String(localized: "Wrapped"), title: mix.templateSeed ?? mix.title)
        case .generic:
            // Nonstop isn't a mix: its infinity stands alone where the label would be.
            template = .mix(kicker: mix.id == "aura.nonstop" ? "" : String(localized: "Mix"), title: mix.title)
        }
    }

    var candidates: [ArtistRef] { Array(artists.prefix(Self.photoCandidates)) }

    /// The colour the cover is built on, for the page around it.
    func accent(_ art: MixCoverArt?) -> UIColor {
        switch template {
        case .mix: return art?.portrait.band ?? CoverPalette.hashed(seed)
        case .genre: return CoverPalette.duotone(for: seed).light
        case .year: return CoverPalette.ui(0xC2185B)
        }
    }

    var needsSubject: Bool {
        if case .year = template { return true }
        return false
    }

    /// Changes whenever the cover would: another template or another lead artist.
    var taskKey: String { "\(seed)|\(candidates.map(\.id).joined(separator: ","))" }

    private static func daypart(_ key: String) -> String {
        switch key {
        case "morning": return String(localized: "Morning")
        case "afternoon": return String(localized: "Afternoon")
        case "evening": return String(localized: "Evening")
        default: return String(localized: "Late Night")
        }
    }

    private static func mood(_ key: String) -> String {
        switch key {
        case "chill": return String(localized: "Chill")
        case "focus": return String(localized: "Focus")
        case "feel_good": return String(localized: "Feel Good")
        default: return String(localized: "Energy")
        }
    }
}

/// A photo read for a mix cover, with the genre treatment already applied when needed.
struct MixCoverArt {
    let portrait: CoverPortrait
    let duotone: UIImage?

    private final class Box: @unchecked Sendable {
        let art: MixCoverArt
        init(_ art: MixCoverArt) { self.art = art }
    }

    private static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.countLimit = 48
        return cache
    }()

    static func cached(_ spec: MixCoverSpec) -> MixCoverArt? {
        cache.object(forKey: spec.taskKey as NSString)?.art
    }

    static func load(_ spec: MixCoverSpec) async -> MixCoverArt? {
        if let hit = cached(spec) { return hit }
        var found = await CoverPortraits.first(of: spec.candidates, subject: spec.needsSubject)
        if found == nil, !Task.isCancelled, let coverArt = spec.fallbackCoverArt {
            found = await CoverPortraits.album(coverArt, subject: spec.needsSubject)
        }
        guard let portrait = found else {
            if !Task.isCancelled {
                AppLogger.shared.log("🎨 No photo for \(spec.seed): \(spec.candidates.map(\.name).joined(separator: ", "))",
                                     level: .warning)
            }
            return nil
        }
        var art = MixCoverArt(portrait: portrait, duotone: nil)
        if case .genre = spec.template {
            let pair = CoverPalette.duotone(for: spec.seed)
            art = await Task.detached(priority: .userInitiated) {
                MixCoverArt(portrait: portrait,
                            duotone: CoverImaging.duotone(portrait.image, dark: pair.dark, light: pair.light))
            }.value
        }
        cache.setObject(Box(art), forKey: spec.taskKey as NSString)
        return art
    }
}

/// The photo of a playlist saved from a mix or a radio. Its picture on the server is that mix's
/// cover, words drawn in; on the playlist's page, over the same name in large type, they said
/// it twice. Whose photo it is was never written down, so it is recognised: the artist whose
/// photo, framed as the cover frames it, is the top of the picture. A picture chosen by hand
/// looks like nobody's photo, and stays.
extension MixCoverArt {
    /// By playlist: the picture it was recognised on, the artist's id and name.
    private static let savedKey = "saved_mix_artists_v1"
    private static let noMatch = OSAllocatedUnfairLock(initialState: Set<String>())
    /// Artists tried: the one leading a mix may have been moved up past those leading others.
    private static let savedCandidates = 12

    private static func kept(_ playlistId: String) -> [String]? {
        (UserDefaults.standard.dictionary(forKey: savedKey) as? [String: [String]])?[playlistId]
    }

    private static func keep(_ entry: [String]?, for playlistId: String) {
        var all = UserDefaults.standard.dictionary(forKey: savedKey) as? [String: [String]] ?? [:]
        all[playlistId] = entry
        UserDefaults.standard.set(all, forKey: savedKey)
    }

    /// Recognised before, on this very picture: the page waits for the photo.
    static func isSavedKnown(_ playlistId: String, coverArt: String) -> Bool {
        kept(playlistId)?.first == coverArt
    }

    static func savedNow(_ playlistId: String, coverArt: String?) -> MixCoverArt? {
        coverArt.flatMap { cache.object(forKey: "saved:\(playlistId):\($0)" as NSString)?.art }
    }

    /// Its picture was replaced or removed.
    static func forgetSaved(_ playlistId: String) {
        noMatch.withLock { $0.removeAll() }
        guard let entry = kept(playlistId) else { return }
        if let cover = entry.first { cache.removeObject(forKey: "saved:\(playlistId):\(cover)" as NSString) }
        keep(nil, for: playlistId)
    }

    /// "Energy Mix · Dec 29" in any language, with a comma for those saved before the dot, "Radio · …", "Mix: …", Nonstop.
    static func isSavedName(_ name: String) -> Bool {
        if AudioPlayer.radioSeed(name) != nil || name.hasPrefix("Mix: ") || name == AudioPlayer.nonstopName { return true }
        guard let mark = name.range(of: " · ", options: .backwards) ?? name.range(of: ", ", options: .backwards) else { return false }
        let date = name[mark.upperBound...]
        return date.count <= 16 && date.contains(where: \.isNumber) && date.contains(where: \.isLetter)
    }

    static func saved(_ playlistId: String, name: String, coverArt: String, songs: [Song]) async -> MixCoverArt? {
        if let hit = savedNow(playlistId, coverArt: coverArt) { return hit }
        let before = kept(playlistId)
        let known = before.flatMap { $0.count == 3 ? ArtistRef(id: $0[1], name: $0[2]) : nil }
        var portrait: CoverPortrait?
        if let known, before?.first == coverArt {
            portrait = await CoverPortraits.load(known, subject: false)
        } else {
            guard known != nil || isSavedName(name), !noMatch.withLock({ $0.contains(coverArt) }),
                  let cover = await ArtworkCache.shared.fetchImage(
                    coverArt: coverArt, requestSize: ArtworkCache.thumbSize,
                    key: "\(coverArt)_\(ArtworkCache.thumbSize)") else { return nil }
            // A radio is led by its first song's artist.
            var seen = Set<String>()
            let artists = ([known, songs.first.flatMap(CoverArtists.lead(of:))].compactMap { $0 }
                           + CoverArtists.ranked(songs).prefix(savedCandidates)).filter { seen.insert($0.id).inserted }
            // Just saved: its photo is still in memory.
            let ready = artists.filter { CoverPortraits.cached($0.id, subject: false) != nil }
            var compared = false
            for artist in ready + artists.filter({ a in !ready.contains { $0.id == a.id } }) {
                guard !Task.isCancelled else { return nil }
                guard let photo = await CoverPortraits.load(artist, subject: false) else { continue }
                compared = true
                // Measured on real covers: 0.96 and more for the right photo, under 0.8 for others.
                guard likeness(photo, cover) > 0.9 else { continue }
                portrait = photo
                keep([coverArt, artist.id, artist.name], for: playlistId)
                break
            }
            if portrait == nil, compared, !Task.isCancelled { noMatch.withLock { _ = $0.insert(coverArt) } }
        }
        guard let portrait else { return nil }
        // A genre mix wears its two colours on its own page too.
        let genre = songs.lazy.flatMap(\.genreNames).first { name.hasPrefix(String(localized: "\($0) Mix") + ", ") }
        let pair = genre.map { CoverPalette.duotone(for: "genre_\($0.lowercased())") }
        let art = MixCoverArt(portrait: portrait, duotone: pair.flatMap {
            CoverImaging.duotone(portrait.image, dark: $0.dark, light: $0.light)
        })
        cache.setObject(Box(art), forKey: "saved:\(playlistId):\(coverArt)" as NSString)
        return art
    }

    /// How much the cover's photo is this one, 1 for the same: light and dark compared where
    /// the cover is the bare photo, under the play mark and above the fade into the words.
    static func likeness(_ portrait: CoverPortrait, _ cover: UIImage) -> Double {
        let side = 64
        func greys(_ image: UIImage, in frame: CGRect) -> [Double] {
            guard let cg = image.cgImage,
                  let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
            context.interpolationQuality = .high
            // Core Graphics counts from the bottom; the first row in memory is the top one.
            context.draw(cg, in: CGRect(x: frame.minX, y: CGFloat(side) - frame.maxY,
                                        width: frame.width, height: frame.height))
            guard let data = context.data else { return [] }
            let rows = Int(Double(side) * 0.16)..<Int(Double(side) * 0.36)
            return (rows.lowerBound * side..<rows.upperBound * side).map {
                Double(data.load(fromByteOffset: $0, as: UInt8.self))
            }
        }
        let box = CGFloat(side)
        let a = greys(portrait.image, in: FadeCoverLayout.frame(portrait, box: box))
        let b = greys(cover, in: CGRect(x: 0, y: 0, width: box, height: box))
        guard !a.isEmpty, a.count == b.count else { return 0 }
        let (ma, mb) = (a.reduce(0, +) / Double(a.count), b.reduce(0, +) / Double(b.count))
        var (ab, aa, bb) = (0.0, 0.0, 0.0)
        for (x, y) in zip(a, b) {
            ab += (x - ma) * (y - mb)
            aa += (x - ma) * (x - ma)
            bb += (y - mb) * (y - mb)
        }
        return aa > 0 && bb > 0 ? ab / (aa * bb).squareRoot() : 0
    }
}

/// A mix's cover in the editorial system: the most-played artist's photo, framed on the face,
/// under the mix's type treatment. Draws a complete typographic cover until — or unless —
/// a photo arrives.
struct EditorialMixCover: View {
    let mix: Mix
    var size: CGFloat = 160
    var cornerRadius: CGFloat = 12

    /// Tagged with the spec it was loaded for, so a regenerated mix never shows the old one.
    @State private var loaded: (key: String, art: MixCoverArt)?
    /// The spec whose first try at a photo is over: past it, last launch's cover gives way.
    @State private var tried: String?

    var body: some View { editorial }

    private var editorial: some View {
        let spec = MixCoverSpec(mix)
        let art = loaded?.key == spec.taskKey ? loaded?.art : MixCoverArt.cached(spec)
        // Last launch's cover for this mix while today's photo comes; without one, the
        // cover drawn without its photo, as before.
        let nonstop = mix.id == "aura.nonstop"
        #if os(tvOS)
        // Always the copy, once there is one. Drawn live, a cover is two photos, a blur and two
        // masks, worked out again on every frame by the system's own drawing: a row of them came
        // out in pieces on an Apple TV, then nothing on it answered any more (#73).
        let last = MixCoverSnapshots.image(mix.id, key: spec.taskKey)
        #else
        let last = art == nil && tried != spec.taskKey ? MixCoverSnapshots.image(mix.id, key: spec.taskKey) : nil
        #endif
        let waiting = last != nil
        return ZStack {
            if let last {
                Image(uiImage: last).resizable()
            } else if nonstop {
                NonstopCover(s: size, portrait: art?.portrait, radius: cornerRadius)
            } else {
                cover(spec, art)
            }
        }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            // No fade from last launch's copy to the same cover drawn live: crossing two
            // identical pictures dims the whole shelf for a moment.
            .animation(.easeOut(duration: 0.3), value: art?.portrait.artistId)
            .task(id: "\(spec.taskKey)#\(ArtworkRetry.shared.generation)") {
                guard loaded?.key != spec.taskKey else { return }
                // A photo that didn't come is asked again a little later: Deezer turns calls
                // away for a few seconds once its quota is reached, and a cover left flat
                // stayed flat until the app was reopened.
                for pause in [0, 8, 30] {
                    if pause > 0 { try? await Task.sleep(for: .seconds(pause)) }
                    guard !Task.isCancelled else { return }
                    if let result = await MixCoverArt.load(spec), !Task.isCancelled {
                        loaded = (spec.taskKey, result)
                        // Nonstop's too: without it, each launch showed it bare for a few seconds.
                        if nonstop {
                            MixCoverSnapshots.save(NonstopCover(s: size, portrait: result.portrait, radius: 0),
                                                   size: size, id: mix.id, key: spec.taskKey)
                        } else {
                            MixCoverSnapshots.save(Self.template(spec, result, size: size), size: size, id: mix.id,
                                                   key: spec.taskKey)
                        }
                        return
                    }
                    if !Task.isCancelled { tried = spec.taskKey }
                }
            }
            .accessibilityHidden(true)
    }

    private func cover(_ spec: MixCoverSpec, _ art: MixCoverArt?) -> some View {
        Self.template(spec, art, size: size)
    }

    @ViewBuilder
    static func template(_ spec: MixCoverSpec, _ art: MixCoverArt?, size: CGFloat) -> some View {
        switch spec.template {
        case .mix(let kicker, let title):
            FadeCoverTemplate(portrait: art?.portrait, kicker: kicker, title: title,
                              field: art?.portrait.band ?? CoverPalette.hashed(spec.seed), s: size)
        case .genre(let words):
            let pair = CoverPalette.duotone(for: spec.seed)
            FadeCoverTemplate(portrait: art?.portrait, image: art?.duotone, kicker: String(localized: "Mix"),
                              title: words.joined(separator: " "), field: pair.dark,
                              ink: Color(uiColor: pair.light), s: size)
        case .year(let period):
            YearCoverTemplate(portrait: art?.portrait, period: period,
                              kicker: String(localized: "Wrapped"), s: size)
        }
    }

    /// The mix's cover as a JPEG, photo in, for a playlist saved from it.
    @MainActor
    static func jpeg(of mix: Mix) async -> Data? {
        let spec = MixCoverSpec(mix)
        let art = await MixCoverArt.load(spec)
        return CoverRendering.jpeg(template(spec, art, size: CoverRendering.side))
    }
}

/// Nonstop's cover: frosted glass in the app's accent colour over its lead artist's photo,
/// a large infinity sign and the name bottom-left, where the mixes carry theirs.
struct NonstopCover: View {
    let s: CGFloat
    var portrait: CoverPortrait?
    var radius: CGFloat = 12

    /// The mixes' own template, with no colour of its own: the photo in black and white,
    /// faded into the page's grey, ∞ over the title.
    var body: some View {
        FadeCoverTemplate(portrait: portrait, image: portrait.flatMap { CoverImaging.gray($0.image) },
                          kicker: "∞", title: "Nonstop", field: UIColor(white: 0.07, alpha: 1),
                          kickerScale: 2.5, s: s)
            .frame(width: s, height: s)
            .clipped()
    }
}

/// Each mix's cover as last drawn, kept on disk: shown at launch while the photos load again.
/// Kept only for the same artists and the same build of the app: a copy drawn by an earlier
/// build showed its old layout for as long as the photos took — offline, until the server
/// came back.
@MainActor
enum MixCoverSnapshots {
    private static let folder = URL.cachesDirectory.appendingPathComponent("MixCovers", isDirectory: true)
    private static let memory = NSCache<NSString, UIImage>()
    private static var saved: Set<String> = []
    private static var swept = false

    /// Changes with every build installed: the executable's date.
    private static let build: String = {
        let date = Bundle.main.executableURL
            .flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date }
        return String(Int(date?.timeIntervalSince1970 ?? 0))
    }()

    private static func name(_ id: String, _ key: String) -> String {
        "\(id.replacingOccurrences(of: "/", with: "_"))-\(GeneratedCoverView.stableHash(key))-\(build).jpg"
    }

    static func image(_ id: String, key: String) -> UIImage? {
        let file = name(id, key)
        if let hit = memory.object(forKey: file as NSString) { return hit }
        guard let image = UIImage(contentsOfFile: folder.appendingPathComponent(file).path) else { return nil }
        memory.setObject(image, forKey: file as NSString)
        return image
    }

    /// Once per mix per launch: the cover changes at most when the mixes are made again.
    static func save(_ cover: some View, size: CGFloat, id: String, key: String) {
        let file = name(id, key)
        guard saved.insert(file).inserted else { return }
        let renderer = ImageRenderer(content: cover.frame(width: size, height: size))
        #if os(tvOS)
        // Sharp on a mix's page too, where the same copy is shown half as large again.
        renderer.scale = PlatformScreen.scale * 1.6
        #else
        renderer.scale = 2
        #endif
        renderer.isOpaque = true
        guard let image = renderer.uiImage, let data = image.auraJPEGData(quality: 0.85) else { return }
        memory.setObject(image, forKey: file as NSString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        sweep(keeping: id)
        try? data.write(to: folder.appendingPathComponent(file), options: .atomic)
    }

    /// Drops this mix's older copies, and once a launch every copy from another build.
    private static func sweep(keeping id: String) {
        let prefix = id.replacingOccurrences(of: "/", with: "_") + "-"
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where (!swept && !file.hasSuffix("-\(build).jpg")) || file.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
        swept = true
        // The folder an earlier build kept its copies in.
        try? FileManager.default.removeItem(at: URL.cachesDirectory.appendingPathComponent("MixCovers2"))
    }
}

// MARK: - Radio

/// What a radio's cover shows, worked out from its songs alone.
struct RadioCoverSpec {
    let seed: ArtistRef?
    let name: String
    let seedCoverArt: String?

    init(songs: [Song], fallbackName: String) {
        seed = songs.first.flatMap(CoverArtists.lead(of:))
        name = seed?.name.isEmpty == false ? seed?.name ?? fallbackName : fallbackName
        seedCoverArt = songs.first?.displayCoverArt
    }

    var seedKey: String { seed?.id ?? "" }

    /// The seed's photo, else the seed song's album cover.
    func lead() async -> CoverPortrait? {
        guard let seed else { return nil }
        if let portrait = await CoverPortraits.load(seed, subject: false) { return portrait }
        guard !Task.isCancelled, let seedCoverArt else { return nil }
        return await CoverPortraits.album(seedCoverArt, subject: false)
    }

    func template(lead: CoverPortrait?, size: CGFloat) -> FadeCoverTemplate {
        FadeCoverTemplate(portrait: lead, kicker: String(localized: "Radio"), title: name,
                          field: lead?.band ?? CoverPalette.hashed(name), s: size)
    }

    /// The cover as a JPEG, photo in, for a playlist saved from the radio.
    @MainActor
    func jpeg() async -> Data? {
        CoverRendering.jpeg(template(lead: await lead(), size: CoverRendering.side))
    }
}
