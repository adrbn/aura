import Foundation

/// A daily set of 30s previews of songs you don't have on the server, picked from what you
/// listen to. Cached per server and refreshed once a day, like the Radar playlist.
struct DiscoverDaily: Codable {
    let serverId: UUID
    let songs: [Song]
    let generated: Date

    var mix: Mix {
        Mix(id: "discover_daily", title: String(localized: "Discover Daily"),
            subtitle: String(localized: "30 songs picked for you today"),
            songs: songs, kind: .discoverDaily)
    }

    static var emptyMix: Mix {
        Mix(id: "discover_daily", title: String(localized: "Discover Daily"),
            subtitle: String(localized: "30 songs picked for you today"),
            songs: [], kind: .discoverDaily)
    }
}

@MainActor
@Observable
final class DiscoverDailyService {
    static let shared = DiscoverDailyService()

    private(set) var daily: DiscoverDaily?
    private var refreshTask: Task<Void, Never>?

    private static let age: TimeInterval = 20 * 3600
    private static let songLimit = 30

    private init() {
        daily = ServerManager.shared.currentServer.flatMap { DiscoverDailyStore.load(for: $0.id) }
    }

    var current: DiscoverDaily? {
        // Rides on the radar's switch: both send listened artists' names to Deezer.
        guard AppSettings.shared.radarEnabled, let daily,
              daily.serverId == ServerManager.shared.currentServer?.id else { return nil }
        return daily
    }

    func refreshIfNeeded(force: Bool = false) async {
        if let refreshTask { await refreshTask.value }
        guard refreshTask == nil, !AppSettings.shared.offlineMode, AppSettings.shared.radarEnabled,
              let server = ServerManager.shared.currentServer else { return }
        if daily?.serverId != server.id { daily = DiscoverDailyStore.load(for: server.id) }
        let stale = force || daily.map { Date().timeIntervalSince($0.generated) > Self.age } ?? true
        guard stale else { return }

        let task = Task {
            await refresh(server: server)
            refreshTask = nil
        }
        refreshTask = task
        await task.value
    }

    private func refresh(server: ServerConfig) async {
        guard let songs = await Self.build(server: server) else { return }
        let built = DiscoverDaily(serverId: server.id, songs: songs, generated: Date())
        DiscoverDailyStore.save(built)
        AppLogger.shared.log("🎯 Discover Daily: \(songs.count) preview songs")
        if ServerManager.shared.currentServer?.id == server.id { daily = built }
    }

    /// Picks preview songs from artists you listen to, skipping anything already on the server.
    private static func build(server: ServerConfig) async -> [Song]? {
        let client = SubsonicClient.shared
        guard let frequent = try? await client.getAlbumList2(server: server, type: "frequent", size: 500) else {
            return nil
        }
        let starred = (try? await client.getStarred2(server: server))?.artist ?? []
        let picks = RadarRules.artists(frequent: frequent, starred: starred)
        guard !picks.isEmpty else { return [] }

        var candidates: [DeezerHit] = []
        var seenTrackIds = Set<Int>()
        var answered = 0

        // Sample artists across listening taste so the playlist isn't one-artist-heavy.
        let sampled = Array(picks.prefix(40)).shuffled()
        for artist in sampled {
            if candidates.count >= 120 { break }
            let deezerId: String
            switch await RadarCatalog.artistId(for: artist.name) {
            case .found(let id): deezerId = id
            case .none: continue
            case .failed: continue
            }
            guard let tracks = await RadarCatalog.topTracks(artistId: deezerId, limit: 20) else { continue }
            answered += 1
            for hit in tracks where seenTrackIds.insert(hit.id).inserted {
                guard hit.preview?.isEmpty == false else { continue }
                candidates.append(hit)
            }
        }
        guard answered > 0 else { return nil }
        candidates.shuffle()

        var picked: [Song] = []
        var seenSongKeys = Set<String>()
        for hit in candidates {
            if picked.count >= songLimit { break }
            let key = RadarRules.normalized(hit.title) + "|" + RadarRules.normalized(hit.artist.name)
            guard seenSongKeys.insert(key).inserted else { continue }
            if await onServer(title: hit.title, artist: hit.artist.name, server: server) { continue }
            guard let song = previewSong(from: hit) else { continue }
            picked.append(song)
        }

        return picked
    }

    private static func onServer(title: String, artist: String, server: ServerConfig) async -> Bool {
        guard let hits = try? await SubsonicClient.shared.search3(server: server, query: title,
                                                                  artistCount: 0, albumCount: 0, songCount: 10) else {
            // Can't verify; be conservative and don't suggest it as missing.
            return true
        }
        return (hits.song ?? []).contains { song in
            RadarRules.sameTitle(song.title, title) && RadarRules.credits(song.artist, artist)
        }
    }

    private static func previewSong(from hit: DeezerHit) -> Song? {
        guard let preview = hit.preview, !preview.isEmpty,
              let url = URL(string: preview), url.scheme == "https" else { return nil }
        let cover = hit.album.cover_medium
        let large = cover?.replacingOccurrences(of: "/250x250-", with: "/1000x1000-")
        let year = Calendar.current.component(.year, from: Date())
        return Song(id: "deezer-\(hit.id)", title: hit.title, album: hit.album.title,
                    artist: hit.artist.name, albumId: nil, artistId: nil,
                    artists: nil, track: nil, year: year, genre: nil,
                    coverArt: large ?? cover, duration: DeezerTrack.previewLength, bitRate: nil, suffix: "mp3",
                    contentType: "audio/mpeg", isDir: false, starred: nil, size: nil, path: nil, playCount: nil,
                    mediaType: "song", explicit: nil, created: nil, replayGain: nil,
                    preview: url.absoluteString)
    }
}

enum DiscoverDailyStore {
    private static func key(_ serverId: UUID) -> String { "discover_daily_v1_\(serverId.uuidString)" }

    static func load(for serverId: UUID) -> DiscoverDaily? {
        guard let data = UserDefaults.standard.data(forKey: key(serverId)) else { return nil }
        return try? JSONDecoder().decode(DiscoverDaily.self, from: data)
    }

    static func save(_ daily: DiscoverDaily) {
        guard let data = try? JSONEncoder().encode(daily) else { return }
        UserDefaults.standard.set(data, forKey: key(daily.serverId))
    }
}
