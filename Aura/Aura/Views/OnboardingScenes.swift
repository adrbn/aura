import SwiftUI

/// The onboarding's headline: bold sans, with the words between asterisks in an italic
/// serif, like the site's "For the library *you* host." Translations keep the asterisks
/// around their own word.
struct OnboardingTitle: View {
    let key: String.LocalizationValue
    var size: CGFloat = 34
    var weight: Font.Weight = .bold

    var body: some View {
        var text = AttributedString(localized: key)
        // Last run first, so the hair space added after each one leaves the earlier ranges valid.
        let emphasized = text.runs.filter { $0.inlinePresentationIntent?.contains(.emphasized) == true }.map(\.range)
        for range in emphasized.reversed() {
            var word = AttributedString(String(text[range].characters))
            word.font = .system(size: size * 1.14, weight: .regular, design: .serif).italic()
            // The italic leans into the next word; a hair space gives it room.
            word.append(AttributedString("\u{200A}"))
            text.replaceSubrange(range, with: word)
        }
        return Text(text)
            .font(.system(size: size, weight: weight))
            .tracking(size > 24 ? -0.6 : 0)
            .lineSpacing(size > 24 ? -2 : 2)
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Columns of album covers tilted to the left, every other one drifting up while its
/// neighbours drift down. The covers are Deezer's album chart for wherever the phone is
/// (Deezer picks the country from the connection); without a network, plain colour tiles.
struct CoverWall: View {
    var active = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var gaveUp = false
    private var images: [UIImage] { CoverWallStore.shared.images }

    private let columns = 5
    private let perColumn = 7
    private let loop: Double = 26
    private let gap: CGFloat = 10
    private static let fallback: [Color] = [
        .init(red: 0.89, green: 0.28, blue: 0.24), .init(red: 0.18, green: 0.36, blue: 0.54),
        .init(red: 0.84, green: 0.64, blue: 0.23), .init(red: 0.42, green: 0.25, blue: 0.63),
        .init(red: 0.12, green: 0.48, blue: 0.36), .init(red: 0.76, green: 0.22, blue: 0.42),
        .init(red: 0.72, green: 0.34, blue: 0.16),
    ]

    var body: some View {
        GeometryReader { geo in
            let tile = (geo.size.width * 0.3).rounded()
            let columnHeight = CGFloat(perColumn) * (tile + gap)
            TimelineView(.animation(paused: reduceMotion || !active)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                HStack(alignment: .top, spacing: gap) {
                    ForEach(0..<columns, id: \.self) { column in
                        let phase = ((t + Double(column) * 4) / loop).truncatingRemainder(dividingBy: 1)
                        let y = column.isMultiple(of: 2) ? -phase * columnHeight : (phase - 1) * columnHeight
                        VStack(spacing: gap) {
                            // Twice the column, so the loop never shows its end.
                            ForEach(0..<perColumn * 2, id: \.self) { row in
                                cover(column * perColumn + row % perColumn, size: tile)
                            }
                        }
                        .offset(y: y)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .offset(y: -geo.size.height * 0.1)
                .rotationEffect(.degrees(-12))
                .rotation3DEffect(.degrees(14), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                .rotation3DEffect(.degrees(8), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            }
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0),
                                         .init(color: .black, location: 0.12),
                                         .init(color: .black, location: 0.42),
                                         .init(color: .clear, location: 0.7)],
                                 startPoint: .top, endPoint: .bottom))
        }
        // Nothing until the covers are in, then all of them at once: colour tiles swapping
        // to covers one by one read as a broken screen. Plain tiles only if Deezer never answers.
        .opacity(images.isEmpty && !gaveUp ? 0 : 1)
        .animation(.easeOut(duration: 0.6), value: images.isEmpty)
        .animation(.easeOut(duration: 0.6), value: gaveUp)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            await CoverWallStore.shared.load()
            if images.isEmpty { gaveUp = true }
        }
    }

    @ViewBuilder
    private func cover(_ index: Int, size: CGFloat) -> some View {
        Group {
            if images.isEmpty {
                Self.fallback[index % Self.fallback.count].opacity(0.55)
            } else {
                Image(uiImage: images[index % images.count]).resizable().scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .shadow(color: .black.opacity(0.5), radius: 12, y: 8)
    }

    private struct Chart: Decodable {
        struct Album: Decodable {
            struct Artist: Decodable { let name: String }
            let cover_medium: String?
            let artist: Artist?
        }
        let data: [Album]
    }

    /// The wall's tiles, each with its own cover.
    static let tiles = 35

    /// Deezer's album chart covers as image data, in chart order, skipping any that fail. One
    /// an artist, so an album and its deluxe edition aren't both up, and a few more than the
    /// wall holds: short of them, it would start again from the first.
    static func chartCoverData() async -> [Data] {
        guard await !DeezerWatch.shared.isGone(),
              let url = URL(string: "https://api.deezer.com/chart/0/albums?limit=60"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let chart = try? JSONDecoder().decode(Chart.self, from: data), !chart.data.isEmpty
        else { return Array(await loadData(AppleCatalog.chartCovers(tiles + 5)).prefix(tiles)) }
        var artists = Set<String>()
        let urls = chart.data
            .filter { album in album.artist.map { artists.insert($0.name).inserted } ?? true }
            .compactMap { $0.cover_medium.flatMap(URL.init(string:)) }
        return Array(await loadData(Array(urls.prefix(tiles + 5))).prefix(tiles))
    }

    static func loadImages(_ urls: [URL]) async -> [UIImage] {
        await loadData(urls).compactMap(UIImage.init(data:))
    }

    static func loadData(_ urls: [URL]) async -> [Data] {
        await withTaskGroup(of: (Int, Data?).self) { group in
            for (i, url) in urls.enumerated() {
                group.addTask {
                    guard let (data, _) = try? await URLSession.shared.data(from: url),
                          UIImage(data: data) != nil else { return (i, nil) }
                    return (i, data)
                }
            }
            var found: [(Int, Data)] = []
            for await (i, data) in group { if let data { found.append((i, data)) } }
            return found.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }
}

/// The welcome wall's covers, fetched while the splash is still up and kept on disk, so
/// the first screen never shows an empty wall. The disk copy shows at once on later
/// launches and the chart is refreshed behind it.
@MainActor @Observable
final class CoverWallStore {
    static let shared = CoverWallStore()
    private(set) var images: [UIImage] = []
    private var task: Task<Void, Never>?

    private static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("WelcomeCovers", isDirectory: true)

    /// Starts the fetch once; every caller waits for the same one.
    func load() async {
        if task == nil {
            task = Task {
                let cached = Self.readCache()
                if !cached.isEmpty { images = cached }
                let fresh = await CoverWall.chartCoverData()
                guard !fresh.isEmpty else { return }
                if images.isEmpty { images = fresh.compactMap(UIImage.init(data:)) }
                Self.writeCache(fresh)
            }
        }
        await task?.value
    }

    private static func readCache() -> [UIImage] {
        (0..<CoverWall.tiles).compactMap { i in
            (try? Data(contentsOf: folder.appendingPathComponent("\(i).jpg"))).flatMap(UIImage.init(data:))
        }
    }

    private static func writeCache(_ covers: [Data]) {
        // Emptied first: a shorter chart left the last covers of the one before, often the same albums.
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (i, data) in covers.enumerated() {
            try? data.write(to: folder.appendingPathComponent("\(i).jpg"))
        }
    }
}

/// Right after the server answers: the user's own covers come into focus from big blocks
/// while the album count climbs, then "Start Listening" saves the server and opens the app.
struct LibraryFoundView: View {
    let server: ServerConfig
    var onStart: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var covers: [UIImage] = []
    @State private var albumCount: Int?
    @State private var revealStart: Date?

    private let duration: Double = 2.4
    private let maxBlock: CGFloat = 48

    var body: some View {
        GeometryReader { geo in
            let wide = horizontalSizeClass == .regular || geo.size.width > geo.size.height * 1.2
            let gridSide = gridSide(for: geo.size, wide: wide)
            TimelineView(.animation(paused: revealStart == nil || reduceMotion)) { context in
                let p = progress(at: context.date)
                Group {
                    if wide {
                        HStack(alignment: .bottom, spacing: 32) {
                            grid(size: gridSide, progress: p)
                            VStack(alignment: .leading, spacing: 0) {
                                Spacer(minLength: 0)
                                countBlock(progress: p)
                                startButton
                                    .padding(.top, 32)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            grid(size: gridSide, progress: p)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Spacer(minLength: 16)
                            countBlock(progress: p)
                            startButton
                                .padding(.top, 32)
                                .padding(.bottom, 20)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: wide ? .bottomLeading : .topLeading)
            }
            .padding(.horizontal, 24)
            .padding(.top, wide ? 20 : 24)
            .padding(.bottom, wide ? 20 : 0)
        }
        .task { await load() }
    }

    /// The cover grid, pixelated until the reveal settles.
    private func grid(size: CGFloat, progress p: Double) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 5)
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(0..<25, id: \.self) { i in
                Group {
                    if i < covers.count {
                        Image(uiImage: covers[i]).resizable().scaledToFill()
                    } else {
                        Color.white.opacity(0.08)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .frame(width: size, height: size)
        .layerEffect(ShaderLibrary.auraPixellate(.float(block(p))),
                     maxSampleOffset: CGSize(width: maxBlock, height: maxBlock))
        .opacity(revealStart == nil ? 0 : 1)
        .overlay { if revealStart == nil { ProgressView().tint(.white) } }
        .accessibilityHidden(true)
    }

    /// The climbing album count, or a ready message when the count is not known yet.
    @ViewBuilder
    private func countBlock(progress p: Double) -> some View {
        if let albumCount {
            Text(verbatim: Int((Double(albumCount) * p).rounded()).formatted())
                .font(.system(size: 56, weight: .bold))
                .monospacedDigit()
                .tracking(-1)
                .foregroundStyle(.white)
            Text("albums found. Aura reads the rest in the background.")
                .font(.body)
                .foregroundStyle(.white.opacity(0.64))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        } else if revealStart != nil {
            OnboardingTitle(key: "Your library is ready.")
        }
    }

    private var startButton: some View {
        Button(action: onStart) {
            Text("Start Listening")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(Color.white)
                .foregroundStyle(.black)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    /// Caps the grid so the count and button stay on screen, including on a wide iPhone
    /// (landscape or the iPhone Duo's open screen) where the screen is short.
    private func gridSide(for size: CGSize, wide: Bool) -> CGFloat {
        let horizontal = size.width - 48
        if wide {
            // Leave room for the text column and keep the grid within the available height.
            return max(160, min(horizontal * 0.46, size.height - 44))
        }
        // Reserve space for the count, the text, the button and the paddings below the grid.
        let reserved: CGFloat = 260
        return max(160, min(horizontal, size.height - reserved))
    }

    private func progress(at date: Date) -> Double {
        guard let revealStart else { return 0 }
        if reduceMotion { return 1 }
        return min(1, date.timeIntervalSince(revealStart) / duration)
    }

    /// Big blocks that shrink fast, then settle into sharp covers.
    private func block(_ p: Double) -> CGFloat {
        1 + (maxBlock - 1) * CGFloat(pow(1 - p, 3))
    }

    private func load() async {
        let count = Task { try? await SubsonicClient.shared.getAlbumCount(server: server) }
        let images = Task { () -> [UIImage] in
            let albums = (try? await SubsonicClient.shared.getAlbumList2(server: server, type: "random", size: 25)) ?? []
            let urls = albums.compactMap { album in
                album.coverArt.flatMap { SubsonicClient.shared.coverArtURL(server: server, id: $0, size: 200) }
            }
            return await CoverWall.loadImages(urls)
        }
        // The reveal starts with the covers, or after 6 s without them: a slow server (the
        // public demo) left the screen on grey blocks. Late covers and count still come in.
        await withTaskGroup(of: Void.self) { group in
            group.addTask { _ = await images.value }
            group.addTask { try? await Task.sleep(for: .seconds(6)) }
            await group.next()
            group.cancelAll()
        }
        Task { covers = await images.value }
        revealStart = Date()
        albumCount = await count.value
    }

}
