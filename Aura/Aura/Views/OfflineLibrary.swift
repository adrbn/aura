import SwiftUI

// MARK: - What this iPhone holds

/// Everything playable without the server — downloads first, then whatever the stream cache
/// still holds — shaped the way the online tabs show a library: albums, artists, genres,
/// favourites, playlists and mixes, each reduced to the songs that are really here.
@MainActor @Observable
final class OfflineLibrary {
    static let shared = OfflineLibrary()

    /// Songs the stream cache still holds. Re-read on every appearance: `getCachedSongs` only
    /// returns entries whose file is still on disk, so evicted songs drop out.
    private(set) var cachedSongs: [Song] = []

    func refresh() {
        cachedSongs = AudioCacheManager.shared.getCachedSongs()
    }

    /// Downloads first, newest first, then the cache — no song twice.
    var songs: [Song] {
        let downloads = DownloadManager.shared.downloadedSongs
            .sorted { $0.downloadDate > $1.downloadDate }
            .map(\.song)
        var seen = Set<String>()
        return (downloads + cachedSongs).filter { seen.insert($0.id).inserted }
    }

    /// A-Z, as the Songs list shows them.
    var songsByTitle: [Song] {
        songs.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    var albums: [OfflineAlbum] { OfflineAlbum.group(songs) }
    var artists: [OfflineArtist] { OfflineArtist.group(songs, portraits: portraits) }
    /// Every artist's own photo id, from the saved library.
    var portraits: [String: String] {
        Dictionary((LibraryIndex.shared.artists ?? []).compactMap { artist in artist.coverArt.map { (artist.id, $0) } },
                   uniquingKeysWith: { a, _ in a })
    }
    var favourites: [Song] { songs.filter { $0.starred != nil } }

    /// Albums in the order their songs arrived, newest first.
    var recentAlbums: [OfflineAlbum] {
        let byName = Dictionary(uniqueKeysWithValues: albums.map { ($0.id, $0) })
        var seen = Set<String>()
        return songs.compactMap { song in
            let key = OfflineAlbum.key(of: song)
            guard seen.insert(key).inserted else { return nil }
            return byName[key]
        }
    }

    /// How often each song here was played, and when last, from this iPhone's own log.
    var plays: [String: (count: Int, last: Date)] {
        PlayHistory.shared.allPlays(serverId: ServerManager.shared.currentServer?.id.uuidString)
            .reduce(into: [:]) { out, play in
                let known = out[play.songId]
                out[play.songId] = ((known?.count ?? 0) + 1, max(known?.last ?? .distantPast, play.playedAt))
            }
    }

    var genres: [(name: String, songs: [Song])] {
        Dictionary(grouping: songs.flatMap { song in song.genreNames.map { (name: $0, song: song) } }, by: \.name)
            .map { (name: $0.key, songs: $0.value.map(\.song)) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Snapshotted playlists with at least one song here, reduced to those songs.
    var playlists: [(snapshot: OfflinePlaylistSnapshot, available: [Song])] {
        let here = Set(songs.map(\.id))
        let plays = PlayHistory.shared.allPlays(serverId: ServerManager.shared.currentServer?.id.uuidString)
        return Self.byLastPlay(OfflinePlaylistsStore.shared.playlists, plays: plays).compactMap { snapshot in
            let available = snapshot.songs.filter { here.contains($0.id) }
            return available.isEmpty ? nil : (snapshot, available)
        }
    }

    /// The playlist played last comes first, as online; those never played here follow, the
    /// last edited first. They came in the server's order, A to Z.
    nonisolated static func byLastPlay(_ playlists: [OfflinePlaylistSnapshot], plays: [PlayHistory.PlayRecord]) -> [OfflinePlaylistSnapshot] {
        var last: [String: Date] = [:]
        // The log runs oldest to newest: the last one written wins.
        for play in plays { if case .playlist(let id, _) = play.source { last[id] = play.playedAt } }
        return playlists.sorted {
            let (a, b) = (last[$0.id] ?? .distantPast, last[$1.id] ?? .distantPast)
            return a == b ? ($0.changed ?? "") > ($1.changed ?? "") : a > b
        }
    }

    /// Nonstop, from the songs here: the liked ones lead it. Nil with nothing to play.
    var nonstop: Mix? {
        let songs = songs
        let liked = songs.filter(\.isStarred)
        return songs.isEmpty ? nil : Mix(id: "aura.nonstop", title: AudioPlayer.nonstopName, subtitle: "",
                                         songs: liked.isEmpty ? songs : liked)
    }

    /// Made For You, as far as it can be played here: a mix needs a few of its songs on this
    /// iPhone to be worth a cover on the shelf.
    var mixes: [Mix] {
        let here = Set(songs.map(\.id))
        return MixGenerator.shared.mixes.compactMap { mix in
            let available = mix.songs.filter { here.contains($0.id) }
            guard available.count >= Self.mixMinimum else { return nil }
            return Mix(id: mix.id, title: mix.title, subtitle: mix.subtitle, songs: available,
                       kind: mix.kind, templateSeed: mix.templateSeed, coverArtists: mix.coverArtists)
        }
    }

    private static let mixMinimum = 3

    func album(_ id: String) -> OfflineAlbum? { albums.first { $0.id == id } }
    func artist(_ id: String) -> OfflineArtist? { artists.first { $0.id == id } }
    func playlist(_ id: String) -> (snapshot: OfflinePlaylistSnapshot, available: [Song])? {
        playlists.first { $0.snapshot.id == id }
    }
    func mix(_ id: String) -> Mix? { mixes.first { $0.id == id } }

    func songs(of list: OfflineSongList) -> [Song] {
        switch list {
        // The downloads, newest first: the page sorts them from there.
        case .all: return songs
        case .imported:
            return DownloadManager.shared.importedSongs
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .favourites: return favourites
        // Shuffled by the ids' hashes: a new order each launch, a steady one while the
        // page is open (a fresh shuffle per redraw would reorder it under the finger).
        case .random: return songs.sorted { $0.id.hashValue < $1.id.hashValue }
        case .genre(let name): return songs.filter { $0.genreNames.contains(name) }
        case .history, .frequent:
            // This iPhone's own play log, reduced to the songs it holds.
            let here = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let plays = PlayHistory.shared.allPlays(serverId: ServerManager.shared.currentServer?.id.uuidString)
            if list == .history {
                var seen = Set<String>()
                return plays.sorted { $0.playedAt > $1.playedAt }.compactMap { play in
                    guard let song = here[play.songId], seen.insert(play.songId).inserted else { return nil }
                    return song
                }
            }
            var counts: [String: Int] = [:]
            for play in plays where here[play.songId] != nil { counts[play.songId, default: 0] += 1 }
            return counts.sorted { $0.value > $1.value }.prefix(100).compactMap { here[$0.key] }
        }
    }
}

// MARK: - Where a tap goes

/// A song list the Library and Home open offline.
enum OfflineSongList: Hashable {
    case all, favourites, random, history, frequent, imported
    case genre(String)

    var title: String {
        switch self {
        case .all: return String(localized: "Songs")
        case .favourites: return String(localized: "Favorite Songs")
        case .random: return String(localized: "Random")
        case .history: return String(localized: "Listening History")
        case .frequent: return String(localized: "Frequently Played")
        case .imported: return String(localized: "On This iPhone")
        case .genre(let name): return name
        }
    }

    var source: PlaybackSource {
        switch self {
        case .all, .random, .history, .frequent, .imported: return .songs
        case .favourites: return .favorites
        case .genre(let name): return .genre(name: name)
        }
    }
}

#if os(iOS)
/// Every page an offline tab can push, by id — the pages look their content up in
/// `OfflineLibrary`, so they follow a download added or removed while they're open.
enum OfflineRoute: Hashable {
    case album(String)
    case artist(String)
    case playlist(String)
    case mix(String)
    case songs(OfflineSongList)
    case albums
    /// Home's Recently Downloaded, whole.
    case recentAlbums
    case artists
    case genres
    case downloads
    case podcasts
    case stats
}

extension View {
    /// The offline pages, for any offline tab's navigation stack.
    func offlineDestinations() -> some View {
        auraSettledNavigationDestination(for: OfflineRoute.self) { route in
            OfflineRouteView(route: route)
        }
    }
}

struct OfflineRouteView: View {
    let route: OfflineRoute
    @State private var library = OfflineLibrary.shared

    var body: some View {
        switch route {
        case .album(let id):
            if let album = library.album(id) { OfflineAlbumDetailView(album: album) } else { gone }
        case .artist(let id):
            if let artist = library.artist(id) { OfflineArtistDetailView(artist: artist) } else { gone }
        case .playlist(let id):
            if let item = library.playlist(id) {
                OfflinePlaylistDetailView(snapshot: item.snapshot, availableSongs: item.available)
            } else { gone }
        case .mix(let id):
            if let mix = library.mix(id) { MixDetailView(mix: mix) } else { gone }
        case .songs(let list):
            if list == .imported {
                OfflineSongsPage()
            } else {
                // The online page, on the songs held here: same sorts, same rail.
                SongsListView(Text(verbatim: list.title), fetchType: .offline(list))
            }
        case .albums:
            OfflineAlbumsPage()
        case .recentAlbums:
            OfflineAlbumsPage(recent: true)
        case .artists:
            OfflineArtistsPage()
        case .genres:
            OfflineGenresPage()
        case .downloads:
            DownloadManagerView()
        case .podcasts:
            // Subscriptions and downloaded episodes live on the phone.
            PodcastsView()
        case .stats:
            // From this iPhone's own log, which needs no server.
            WrappedView(statsMode: true)
        }
    }

    private var gone: some View {
        ContentUnavailableView("Not on This iPhone", systemImage: "arrow.down.circle",
                               description: Text("Its songs were removed from this iPhone."))
    }
}

#endif

// MARK: - Offline, said quietly

/// Why the app is offline and the way back, as one quiet line under a tab's title — in
/// place of the server's stats on Home. The card it replaces was the loudest thing on the
/// page, for a state the tab bar and the content already make plain.
struct OfflineStatusLine: View {
    @Environment(ServerManager.self) private var serverManager
    @Environment(\.appAccentColor) private var accentColor
    @State private var isRetrying = false
    @State private var importing = false

    private var text: String {
        // No server at all: not a fault to explain, the library is this iPhone's.
        if !serverManager.hasServer { return String(localized: "Music on this iPhone") }
        if !serverManager.hasNetwork { return String(localized: "Offline, no internet connection") }
        if !serverManager.isConnected {
            guard let lastSeen = serverManager.lastSeen else { return String(localized: "Offline, server unreachable") }
            let seen = lastSeen.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
            return String(localized: "Server unreachable, seen \(seen)")
        }
        return String(localized: "Offline, server reachable")
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: !serverManager.hasServer ? "iphone" : serverManager.hasNetwork ? "icloud.slash" : "wifi.slash")
            Text(text)
            Spacer(minLength: 8)
            if !serverManager.hasServer {
                #if os(iOS)
                action("Import from Files") { importing = true }
                #endif
            } else if serverManager.isConnected {
                action("Go Online") { serverManager.goBackOnline() }
            } else if serverManager.hasNetwork {
                action(isRetrying ? nil : "Retry") {
                    guard !isRetrying else { return }
                    isRetrying = true
                    Task {
                        await serverManager.settleModeOnOpen()
                        isRetrying = false
                    }
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.tertiary)
        .padding(.horizontal, 16)
        #if os(iOS)
        .musicFileImporter(isPresented: $importing)
        #endif
    }

    /// A small tinted capsule; a spinner while it runs.
    private func action(_ title: LocalizedStringKey?, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Group {
                if let title {
                    Text(title).font(.caption.weight(.semibold))
                } else {
                    ProgressView().controlSize(.mini)
                }
            }
            .foregroundStyle(accentColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(accentColor.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
