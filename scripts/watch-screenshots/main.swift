import AppKit
import SwiftUI

// Draws the watch app's pages side by side, at a 46 mm watch's size, into one PNG — or, given
// a folder (a path ending in "/"), each page alone and unframed, as App Store screenshots.
// Everything shown is made up: the song, its words, the queue — unless WATCH_SCENE points at a
// JSON file of real songs (see `Scene`), which the README's pictures use.

let screen = CGSize(width: 208, height: 248)
let output = CommandLine.arguments.dropFirst().first ?? "aura-watch.png"
let root = CommandLine.arguments.dropFirst(2).first ?? "."

@MainActor
func cover() -> NSImage {
    // WATCH_COVER=<image> draws the pages around a real cover (with WATCH_TITLE / WATCH_ARTIST).
    if let scene, let image = NSImage(contentsOfFile: sceneFile(scene.playing.cover)) { return image }
    if let path = ProcessInfo.processInfo.environment["WATCH_COVER"], let image = NSImage(contentsOfFile: path) {
        return image
    }
    let art = ZStack {
        LinearGradient(colors: [Color(red: 0.05, green: 0.35, blue: 0.45), Color(red: 0.55, green: 0.1, blue: 0.4)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
        Circle().fill(Color(red: 1, green: 0.55, blue: 0.2).opacity(0.85)).frame(width: 90).offset(x: 30, y: -20)
        Text("NH").font(.system(size: 44, weight: .black)).foregroundStyle(.white.opacity(0.9))
            .offset(x: -40, y: 50)
    }
    .frame(width: 200, height: 200)
    let renderer = ImageRenderer(content: art)
    renderer.scale = 1
    return renderer.nsImage ?? NSImage()
}

/// A made-up cover: two colours and a sun, and initials.
@MainActor
func sampleCover(_ top: Color, _ bottom: Color, _ sun: Color, _ mark: String) -> NSImage {
    let art = ZStack {
        LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing)
        Circle().fill(sun.opacity(0.85)).frame(width: 60).offset(x: 20, y: -18)
        Text(mark).font(.system(size: 34, weight: .black)).foregroundStyle(.white.opacity(0.9))
            .offset(x: -22, y: 30)
    }
    .frame(width: 120, height: 120)
    let renderer = ImageRenderer(content: art)
    renderer.scale = 1
    return renderer.nsImage ?? NSImage()
}

func item(_ kind: WatchItem.Kind, _ id: String, _ title: String, _ subtitle: String, _ cover: String? = nil) -> WatchItem {
    WatchItem(kind: kind, id: id, title: title, subtitle: subtitle, coverArt: cover)
}

/// Real songs for the pages: the one playing (cover, synced lyrics as an .lrc file, the second
/// it is at), the queue and the Made For You shelf. Paths are relative to the JSON file.
struct Scene: Decodable {
    struct Song: Decodable { let title: String; let artist: String; let cover: String }
    struct Mix: Decodable { let title: String; let subtitle: String; let cover: String }
    let playing: Song
    let lyrics: String
    let position: Double
    let duration: Double
    let upNext: [Song]
    let mixes: [Mix]
}

let scenePath = ProcessInfo.processInfo.environment["WATCH_SCENE"]
let scene = scenePath.map { try! JSONDecoder().decode(Scene.self, from: Data(contentsOf: URL(fileURLWithPath: $0))) }
func sceneFile(_ name: String) -> String { URL(fileURLWithPath: scenePath!).deletingLastPathComponent().appendingPathComponent(name).path }

/// "[mm:ss.xx] words" lines.
func lrc(_ path: String) -> [WatchNowPlaying.Line] {
    (try! String(contentsOfFile: path, encoding: .utf8)).split(separator: "\n").compactMap { row in
        guard row.hasPrefix("["), let close = row.firstIndex(of: "]") else { return nil }
        let stamp = row[row.index(after: row.startIndex)..<close].split(separator: ":")
        guard stamp.count == 2, let m = Double(stamp[0]), let sec = Double(stamp[1]) else { return nil }
        return .init(time: m * 60 + sec, text: row[row.index(after: close)...].trimmingCharacters(in: .whitespaces))
    }
}

let lateNight = item(.mix, "m2", "Late Night", "Slow songs for after midnight", "c2")

let madeUpShelf = WatchShelf(
    mixes: [
        item(.mix, "radar", "Radar", "New releases from your artists", "c1"),
        lateNight,
        item(.mix, "m3", "Electronic Mix", "Neon Harbour, Mira Vale and more", "c3"),
        item(.mix, "m4", "Focus", "Instrumental, steady, quiet", "c4"),
    ],
    playlists: [
        item(.favorites, "favorites", "Favorites", "Your starred songs"),
        item(.playlist, "p1", "Road Trip", "42 songs", "c5"),
        item(.playlist, "p2", "Sunday Morning", "18 songs", "c6"),
    ])

let shelf = scene.map { scene in
    WatchShelf(mixes: scene.mixes.enumerated().map { item(.mix, "real\($0.offset)", $0.element.title, $0.element.subtitle, "rm\($0.offset)") },
               playlists: [item(.favorites, "favorites", "Favorites", "Your starred songs"),
                           item(.playlist, "p1", "Road Trip", "64 songs"),
                           item(.playlist, "p2", "Sunday Morning", "31 songs"),
                           item(.playlist, "p3", "Running", "48 songs")])
} ?? madeUpShelf

let lateNightSongs = WatchListing(songs: [
    item(.song, "s1", "Midnight Signals", "Neon Harbour", "c"),
    item(.song, "s2", "Low Tide (Extended Mix)", "Mira Vale", "c2"),
    item(.song, "s3", "Coastline", "The Quiet Hours", "c4"),
    item(.song, "s4", "Glasshouse", "Ada Lune", "c6"),
])

let neon = WatchSearchResults(
    songs: [
        item(.song, "s1", "Midnight Signals", "Neon Harbour", "c"),
        item(.song, "s5", "Neon Rain", "Ada Lune", "c3"),
    ],
    albums: [item(.album, "a1", "Harbour Lights", "Neon Harbour", "c5")],
    artists: [item(.artist, "r1", "Neon Harbour", "Artist", "c")])

let madeUpLyrics: [WatchNowPlaying.Line] = [
    .init(time: 12, text: "Streetlights hum a quiet tune"),
    .init(time: 17, text: "Every window holds a moon"),
    .init(time: 22, text: "I keep your signal on repeat"),
    .init(time: 27, text: "Static dancing under my feet"),
    .init(time: 33, text: "Midnight signals, calling low"),
    .init(time: 38, text: "Tell me where the night can go"),
    .init(time: 44, text: ""),
    .init(time: 48, text: "Harbour lights are fading out"),
]

let madeUpNext: [WatchNowPlaying.Upcoming] = [
    .init(songId: "1", title: "Paper Lanterns", artist: "Neon Harbour", slot: 0, isQueued: true),
    .init(songId: "2", title: "Low Tide (Extended Mix)", artist: "Mira Vale", slot: 5, isQueued: false),
    .init(songId: "3", title: "Coastline", artist: "The Quiet Hours", slot: 6, isQueued: false),
    .init(songId: "4", title: "Glasshouse", artist: "Ada Lune", slot: 7, isQueued: false),
]

let lyrics = scene.map { lrc(sceneFile($0.lyrics)) } ?? madeUpLyrics
let upNext = scene.map { scene in
    scene.upNext.enumerated().map { WatchNowPlaying.Upcoming(songId: "u\($0.offset)", title: $0.element.title,
                                                           artist: $0.element.artist, slot: $0.offset, isQueued: $0.offset == 0) }
} ?? madeUpNext

let playing = WatchNowPlaying(
    songId: "0", title: scene?.playing.title ?? ProcessInfo.processInfo.environment["WATCH_TITLE"] ?? "Midnight Signals",
    artist: scene?.playing.artist ?? ProcessInfo.processInfo.environment["WATCH_ARTIST"] ?? "Neon Harbour",
    albumId: "a1", albumTitle: "Harbour Lights", artistId: "r1", sourceName: scene?.mixes.dropFirst().first?.title ?? lateNight.title,
    source: scene == nil ? lateNight : shelf.mixes[1], artworkId: "c",
    isPlaying: true, position: scene?.position ?? 23, positionDate: Date(), duration: scene?.duration ?? 214,
    isFavorite: true, canFavorite: true, lyrics: lyrics, upNext: upNext,
    accent: [0.98, 0.26, 0.4], karaoke: true, shuffled: true, repeats: "all", sleepAtSongEnd: false)

/// Where the clock sits: to the right, or in the middle when the trailing corner holds a button.
enum Clock { case trailing, center }

/// A watch face with Aura in its round and its wide place.
struct FaceScreen: View {
    let label: String
    let face: WatchFace?

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 0) {
                HStack(alignment: .top) {
                    FaceRound(face: face).frame(width: 46, height: 46)
                        .background(Circle().fill(.white.opacity(0.14)))
                    Spacer()
                    Text("10:09").font(compact(52, .medium)).foregroundStyle(.white)
                }
                Spacer()
                FaceCard(face: face)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 26)
            .frame(width: screen.width, height: screen.height)
            .background(.black)
            .clipShape(RoundedRectangle(cornerRadius: 42, style: .continuous))
            .padding(9)
            .background(RoundedRectangle(cornerRadius: 51, style: .continuous).fill(Color(white: 0.07)))
            .overlay(RoundedRectangle(cornerRadius: 51, style: .continuous).stroke(Color(white: 0.2), lineWidth: 1))
            Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(Color(white: 0.6))
        }
    }
}

/// One watch face-on, drawn as the system frames an app: the navigation container's backdrop
/// under everything, the page, the clock. A pushed page has no back button: a swipe from the edge goes back.
@MainActor
struct WatchScreen<Page: View>: View {
    let label: String
    let model: WatchModel
    var clock = Clock.trailing
    var dimmed = false
    /// The library button in the top leading corner, as Now Playing shows it.
    var library = false
    /// Search in the top trailing corner, as the library shows it.
    var search = false
    /// A page that takes the whole display itself, as Now Playing does: the clock's band
    /// is not taken off it.
    var edgeToEdge = false
    /// Which of the player's four pages this is: the system's dots, drawn at the foot.
    var dot: Int?
    @ViewBuilder let content: Page

    var body: some View {
        VStack(spacing: 14) {
            face
            .clipShape(RoundedRectangle(cornerRadius: 42, style: .continuous))
            .padding(9)
            .background(RoundedRectangle(cornerRadius: 51, style: .continuous).fill(Color(white: 0.07)))
            .overlay(RoundedRectangle(cornerRadius: 51, style: .continuous).stroke(Color(white: 0.2), lineWidth: 1))
            Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(Color(white: 0.6))
        }
    }

    /// The screen alone, edge to edge, as the watch itself would capture it.
    var face: some View {
            ZStack(alignment: .top) {
                Color.black
                Backdrop()
                content
                    // The clock's band; the foot has none, content runs to the edge.
                    .safeAreaPadding(.top, edgeToEdge ? 0 : search ? 62 : 40)
                    .frame(width: screen.width, height: screen.height)
                Text("10:09")
                    .font(compact(17, .medium))
                    .foregroundStyle(.white.opacity(dimmed ? 0.7 : 1))
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, alignment: clock == .center || search ? .center : .trailing)
                    .padding(.top, 15)
                if clock == .center {
                    // The volume, a top trailing toolbar item, beside the clock.
                    CompanionVolume(tint: model.accent, isFocused: true)
                        .frame(width: 40, height: 40)
                        .opacity(dimmed ? 0.5 : 1)
                        .padding(.trailing, 14.5)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.top, 15.5)
                }
                if library {
                    Image(systemName: "music.note.square.stack.fill")
                        .font(compact(14, .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .harnessGlass(in: Circle())
                        .opacity(dimmed ? 0.5 : 1)
                        .padding(.leading, 14.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 18)
                }
                if let dot {
                    HStack(spacing: 5) {
                        ForEach(0..<4, id: \.self) { Circle().fill(.white.opacity($0 == dot ? 1 : 0.32)).frame(width: 6, height: 6) }
                    }
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 9)
                }
                if search {
                    Image(systemName: "magnifyingglass")
                        .font(compact(15, .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .harnessGlass(in: Circle())
                        .padding(.trailing, 14.5)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.top, 18)
                }
            }
            .environment(model)
            .environment(\.isLuminanceReduced, dimmed)
            .frame(width: screen.width, height: screen.height)
    }
}

/// Paused, so the ring and the bar are drawn from a number rather than a clock.
func watchFace(_ state: WatchNowPlaying, _ cover: NSImage) -> WatchFace {
    let now = Date()
    return WatchFace(songId: "a", title: state.title, artist: state.artist, isPlaying: false,
                     start: now.addingTimeInterval(-90), end: now.addingTimeInterval(130), at: now,
                     cover: cover.tiffRepresentation)
}

@MainActor
func writePNG(_ view: some View, to path: String) {
    let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
    renderer.scale = 2
    guard let image = renderer.cgImage else { fatalError("Nothing rendered") }
    let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    try! png!.write(to: URL(fileURLWithPath: path))
    print(path)
}

MainActor.assumeIsolated {
    registerVavin(root: root)
    let art = cover()
    // What the phone measures for this cover: a mid-dark one, lightly veiled.
    let tone = WatchTone(veil: 0.3, vibrant: nil)
    let live = WatchModel(state: playing, artwork: art, tone: tone)
    var pausedState = playing
    pausedState.isPlaying = false
    let paused = WatchModel(state: pausedState, artwork: art, tone: tone)
    let idle = WatchModel(state: WatchNowPlaying(accent: playing.accent), artwork: nil)
    live.shelf = shelf
    live.shelf?.resume = shelf.mixes.first.map { WatchResume(item: $0, songId: "s2", songTitle: "Low Tide (Extended Mix)") }
    live.listings[lateNight] = lateNightSongs
    // A scene fills the mix page and the Resume card with its own songs.
    let mixPage = scene == nil ? lateNight : shelf.mixes[1]
    if let scene {
        live.listings[mixPage] = WatchListing(songs: scene.upNext.enumerated().map { item(.song, "n\($0.offset)", $0.element.title, $0.element.artist, "rn\($0.offset)") })
        live.shelf?.resume = WatchResume(item: mixPage, songId: "n0", songTitle: scene.upNext[0].title)
    }
    // One album on the watch, one still arriving.
    let kept = WatchModel(state: playing, artwork: art, tone: tone)
    kept.offline = [WatchOffline.Collection(item: lateNight, songs: lateNightSongs.songs),
                    WatchOffline.Collection(item: item(.playlist, "k2", "Road Trip", "", "c5"),
                                            songs: neon.songs + lateNightSongs.songs)]
    kept.offlineFiles = Dictionary(uniqueKeysWithValues: lateNightSongs.songs.map { ($0.id, $0.id) })
    var before = playing
    before.position = 0
    before.isPlaying = false
    let waiting = WatchModel(state: before, artwork: art, tone: tone)
    live.searches["neon"] = neon
    live.covers = [
        "c": art,
        "c1": sampleCover(.orange, .red, .yellow, "R"),
        "c2": sampleCover(Color(red: 0.1, green: 0.1, blue: 0.35), .purple, .white, "LN"),
        "c3": sampleCover(.teal, .blue, .pink, "E"),
        "c4": sampleCover(.gray, .black, .mint, "F"),
        "c5": sampleCover(.yellow, .orange, .white, "RT"),
        "c6": sampleCover(.pink, .indigo, .orange, "SM"),
    ]
    kept.covers = live.covers
    for (i, mix) in (scene?.mixes ?? []).enumerated() { live.covers["rm\(i)"] = NSImage(contentsOfFile: sceneFile(mix.cover)) }
    for (i, song) in (scene?.upNext ?? []).enumerated() where !song.cover.isEmpty { live.covers["rn\(i)"] = NSImage(contentsOfFile: sceneFile(song.cover)) }
    if output.hasSuffix("/") {
        // 416 × 496: what App Store Connect takes for a 46 mm watch.
        writePNG(WatchScreen(label: "", model: live, clock: .center, library: true, edgeToEdge: true, dot: 1) { PlayerPage(state: playing) }.face, to: output + "1-now-playing.png")
        writePNG(WatchScreen(label: "", model: live, edgeToEdge: true, dot: 2) { LyricsMode(state: playing, isCurrent: true) }.face, to: output + "2-lyrics.png")
        writePNG(WatchScreen(label: "", model: live, edgeToEdge: true, dot: 3) { UpNextPage {} }.face, to: output + "3-up-next.png")
        writePNG(WatchScreen(label: "", model: live, search: true) { LibraryPage() }.face, to: output + "4-library.png")
        writePNG(WatchScreen(label: "", model: live) { ItemPage(item: mixPage) }.face, to: output + "5-mix.png")
        return
    }
    let devices = [
        WatchDevice(kind: .phone, name: "iPhone", symbol: "iphone", isPlaying: true),
        WatchDevice(kind: .aura, name: "MacBook Pro", symbol: "macbook", isPlaying: false),
        WatchDevice(kind: .cast, name: "Kitchen", symbol: "hifispeaker.fill", isPlaying: false),
    ]
    let coming = WatchModel(state: playing, artwork: art, tone: tone)
    coming.awaited = playing.song
    let sheet = VStack(alignment: .leading, spacing: 28) {
        HStack(alignment: .top, spacing: 28) {
            WatchScreen(label: "Now Playing", model: live, clock: .center, library: true, edgeToEdge: true, dot: 1) { PlayerPage(state: playing) }
            WatchScreen(label: "Swipe right: switches", model: live, edgeToEdge: true, dot: 0) { SwitchesPage(state: playing) }
            WatchScreen(label: "Swipe left: lyrics", model: live, edgeToEdge: true, dot: 2) { LyricsMode(state: playing, isCurrent: true) }
        }
        HStack(alignment: .top, spacing: 28) {
            WatchScreen(label: "Swipe left again: Up Next", model: live, edgeToEdge: true, dot: 3) { UpNextPage {} }
            WatchScreen(label: "Play on", model: live) { DevicesPage(devices: devices) }
            WatchScreen(label: "Add to Playlist", model: live) { PlaylistsPage(item: playing.song!) }
        }
        HStack(alignment: .top, spacing: 28) {
            WatchScreen(label: "Paused", model: paused, clock: .center, library: true, edgeToEdge: true, dot: 1) { PlayerPage(state: paused.state!) }
            WatchScreen(label: "Always On", model: live, clock: .center, dimmed: true, library: true, edgeToEdge: true, dot: 1) { PlayerPage(state: playing) }
            WatchScreen(label: "Nothing playing", model: idle, library: true) { NowPlayingPage() }
            WatchScreen(label: "Nothing playing, white accent", model: WatchModel(state: WatchNowPlaying(), artwork: nil), library: true) { NowPlayingPage() }
        }
        HStack(alignment: .top, spacing: 28) {
            WatchScreen(label: "Library", model: live, search: true) { LibraryPage() }
            WatchScreen(label: "Search", model: live, search: true) { SearchPage(query: "neon") }
            WatchScreen(label: "A mix", model: live) { ItemPage(item: lateNight) }
        }
        HStack(alignment: .top, spacing: 28) {
            WatchScreen(label: "Options (long press)", model: live) { OptionsPage(item: lateNightSongs.songs[1]) }
            WatchScreen(label: "Options (song playing)", model: live) { OptionsPage(item: playing.song!) }
            WatchScreen(label: "Options (a mix)", model: live) { OptionsPage(item: lateNight) }
        }
        HStack(alignment: .top, spacing: 28) {
            WatchScreen(label: "Cover (tap the small one)", model: live, edgeToEdge: true) { CoverPage() }
            WatchScreen(label: "Sleep Timer", model: live) { SleepPage() }
            WatchScreen(label: "On This Watch", model: kept, search: true) { LibraryPage() }
        }
        HStack(alignment: .top, spacing: 28) {
            WatchScreen(label: "Lyrics, before the first word", model: waiting, edgeToEdge: true, dot: 2) { LyricsMode(state: before, isCurrent: true) }
            FaceScreen(label: "Watch face", face: watchFace(playing, art))
            FaceScreen(label: "Watch face, nothing playing", face: nil)
        }
        HStack(alignment: .top, spacing: 28) {
            WatchScreen(label: "Play on, the song being sent", model: coming) {
                DevicesPage(devices: devices)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottom) { Notice(text: "On its way: \(playing.title)") }
            }
        }
    }
    .padding(32)
    .background(Color(red: 0.11, green: 0.11, blue: 0.12))
    .environment(\.colorScheme, .dark)

    writePNG(sheet, to: output)
}
