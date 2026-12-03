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
            songs: songs, kind: .discoverDaily, coverArtists: coverArtists)
    }

    /// Previews carry no server artist, so the cover found nobody: no photo, no names under
    /// its title. Named by the catalogue instead — photos are looked up by name anyway.
    private var coverArtists: [ArtistRef] {
        var seen = Set<String>()
        return songs.compactMap { song in
            guard let name = song.artist, !name.isEmpty, seen.insert(name.lowercased()).inserted else { return nil }
            return ArtistRef(id: "deezer:\(name.lowercased())", name: name)
        }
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

    /// Two songs at most from any one artist, so the day has range.
    private static let perArtist = 2
    /// Of the 30, how many come from artists the server has nothing of: the discovery part.
    /// The rest are songs missing from the artists already listened to.
    private static let newShare = 20
    private static let historyKey = "discover_daily_history_v1"
    /// A song suggested once stays out for this long, so the days don't repeat.
    private static let historyDays: Double = 14

    /// Seeds are sampled from the artists listened to; each brings its own missing songs
    /// and one neighbour (Deezer's related artists) the library doesn't have yet.
    private static func build(server: ServerConfig) async -> [Song]? {
        let client = SubsonicClient.shared
        guard let frequent = try? await client.getAlbumList2(server: server, type: "frequent", size: 500) else {
            return nil
        }
        let starred = (try? await client.getStarred2(server: server))?.artist ?? []
        let picks = RadarRules.artists(frequent: frequent, starred: starred)
        guard !picks.isEmpty else { return [] }

        let known = Set((frequent.compactMap(\.artist) + starred.map(\.name)
                         + (LibraryIndex.shared.songs ?? []).compactMap(\.artist)).map(RadarRules.normalized))
        let history = loadHistory()
        let usable = { (hits: [DeezerHit]) in
            hits.filter { $0.preview?.isEmpty == false && history[String($0.id)] == nil }
        }

        var fresh: [DeezerHit] = []
        var missing: [DeezerHit] = []
        var seenArtists = Set<Int>()
        var answered = 0
        for artist in Array(picks.prefix(40)).shuffled().prefix(15) {
            guard case .found(let deezerId) = await RadarCatalog.artistId(for: artist.name) else { continue }
            if let top = await RadarCatalog.topTracks(artistId: deezerId, limit: 20) {
                answered += 1
                missing += usable(top).shuffled().prefix(perArtist * 2)
            }
            guard let related = await RadarCatalog.related(artistId: deezerId) else { continue }
            for other in related.shuffled()
            where !known.contains(RadarRules.normalized(other.name)) && seenArtists.insert(other.id).inserted {
                guard let top = await RadarCatalog.topTracks(artistId: String(other.id), limit: 10) else { continue }
                fresh += usable(top).shuffled().prefix(perArtist)
                break
            }
        }
        guard answered > 0 else { return nil }

        var picked: [Song] = []
        var byArtist: [Int: Int] = [:]
        var seenKeys = Set<String>()
        func take(_ hits: [DeezerHit], upTo limit: Int) async {
            for hit in hits.shuffled() where picked.count < limit {
                guard byArtist[hit.artist.id, default: 0] < perArtist else { continue }
                let key = RadarRules.normalized(hit.title) + "|" + RadarRules.normalized(hit.artist.name)
                guard seenKeys.insert(key).inserted else { continue }
                if await onServer(title: hit.title, artist: hit.artist.name, server: server) { continue }
                guard let song = previewSong(from: hit) else { continue }
                picked.append(song)
                byArtist[hit.artist.id, default: 0] += 1
            }
        }
        await take(fresh, upTo: newShare)
        await take(missing, upTo: songLimit)
        await take(fresh, upTo: songLimit) // Few songs missing: the new artists fill the day.
        saveHistory(history, adding: picked)
        return picked.shuffled()
    }

    /// Deezer track id → when it was suggested, the old ones dropped.
    private static func loadHistory() -> [String: Double] {
        let all = UserDefaults.standard.dictionary(forKey: historyKey) as? [String: Double] ?? [:]
        let cutoff = Date().timeIntervalSince1970 - historyDays * 86400
        return all.filter { $0.value > cutoff }
    }

    private static func saveHistory(_ history: [String: Double], adding songs: [Song]) {
        let now = Date().timeIntervalSince1970
        var updated = history
        for song in songs { updated[String(song.id.dropFirst("deezer-".count))] = now }
        UserDefaults.standard.set(updated, forKey: historyKey)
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
