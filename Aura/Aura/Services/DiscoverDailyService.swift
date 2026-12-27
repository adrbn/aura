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
        Task { await Wishlist.shared.settle() }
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
        guard let songs = await AppleCatalog.$patient.withValue(true, operation: { await Self.build(server: server) }) else { return }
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
        let wishlist = Wishlist.shared
        let usable = { (hits: [DeezerHit]) in
            hits.filter { hit in
                hit.preview?.isEmpty == false && history[String(hit.id)] == nil
                    && !wishlist.isDisliked(hit.artist.name) && !wishlist.songs.contains { $0.id == "deezer-\(hit.id)" }
            }
        }

        var fresh: [DeezerHit] = []
        var missing: [DeezerHit] = []
        var seenArtists = Set<String>()
        var answered = 0
        // The artists liked from a preview lead: a few of them each day, then the most played.
        var seeds: [String] = []
        for name in Array(wishlist.likedArtists.prefix(12)).shuffled().prefix(5) + Array(picks.prefix(40)).shuffled().map(\.name)
        where !seeds.contains(where: { RadarRules.normalized($0) == RadarRules.normalized(name) }) && !wishlist.isDisliked(name) {
            seeds.append(name)
        }
        for name in seeds.prefix(15) {
            guard case .found(let deezerId) = await RadarCatalog.artistId(for: name) else { continue }
            if let top = await RadarCatalog.topTracks(artistId: deezerId, limit: 20) {
                answered += 1
                missing += usable(top).shuffled().prefix(perArtist * 2)
            }
            let own = picks.first { RadarRules.normalized($0.name) == RadarRules.normalized(name) }?.id
            let related = await neighbours(deezerId: deezerId, serverId: own, server: server)
            for other in related.shuffled()
            where !known.contains(RadarRules.normalized(other.name)) && !wishlist.isDisliked(other.name)
                && seenArtists.insert(RadarRules.normalized(other.name)).inserted {
                var id = other.id
                if id == nil, case .found(let theirs) = await RadarCatalog.artistId(for: other.name) { id = theirs }
                guard let id, let top = await RadarCatalog.topTracks(artistId: id, limit: 10) else { continue }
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

    /// The artists close to one, with their catalogue number when it comes along: Deezer's
    /// word, or the server's own once Deezer no longer answers.
    private static func neighbours(deezerId: String, serverId: String?,
                                   server: ServerConfig) async -> [(name: String, id: String?)] {
        if let related = await RadarCatalog.related(artistId: deezerId) { return related.map { ($0.name, String($0.id)) } }
        guard AppleCatalog.isApple(deezerId), let serverId else { return [] }
        let info = try? await SubsonicClient.shared.getArtistInfo2(server: server, id: serverId, includeNotPresent: true)
        return (info?.similarArtist ?? []).map { ($0.name, nil) }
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
        let large = cover.map(RadarCatalog.enlarged)
        let year = Calendar.current.component(.year, from: Date())
        return Song(id: "deezer-\(hit.id)", title: hit.title, album: hit.album.title,
                    artist: hit.artist.name, albumId: nil, artistId: nil,
                    artists: nil, track: nil, year: year, genre: nil,
                    coverArt: large ?? cover, duration: DeezerTrack.previewLength, bitRate: nil, suffix: url.pathExtension,
                    contentType: RadarCatalog.previewType(url), isDir: false, starred: nil, size: nil, path: nil, playCount: nil,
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

// MARK: - Wishlist

/// The previews liked where nothing here can fetch them — the App Store build, or no slskd:
/// kept to get elsewhere, then starred and let go once the server has them, however they
/// came. The artists liked, and those turned down, steer the next Discover Daily.
@MainActor
@Observable
final class Wishlist {
    static let shared = Wishlist()

    private(set) var songs: [Song] = []
    /// Artists liked from a preview, most recent first: seeds of the next days.
    private(set) var likedArtists: [String] = []
    /// Artists turned down with Not for me, folded: left out of Discover Daily.
    private(set) var dislikedArtists: Set<String> = []

    private static let songsKey = "wishlist_songs_v1"
    private static let likedKey = "wishlist_liked_artists_v1"
    private static let dislikedKey = "wishlist_disliked_artists_v1"
    @ObservationIgnored private var lastSettled: Date?

    private init() {
        let defaults = UserDefaults.standard
        songs = defaults.data(forKey: Self.songsKey).flatMap { try? JSONDecoder().decode([Song].self, from: $0) } ?? []
        likedArtists = defaults.stringArray(forKey: Self.likedKey) ?? []
        dislikedArtists = Set(defaults.stringArray(forKey: Self.dislikedKey) ?? [])
    }

    func contains(_ song: Song) -> Bool { songs.contains { $0.id == song.id } }

    func isDisliked(_ artist: String) -> Bool { dislikedArtists.contains(RadarRules.normalized(artist)) }

    /// A liked preview. Its artist seeds Discover Daily; with `keep`, the song itself is kept
    /// to get, and asked of Lidarr when it's set up.
    func like(_ song: Song, keep: Bool) {
        if let artist = song.artist, !artist.isEmpty {
            let folded = RadarRules.normalized(artist)
            likedArtists = Array(([artist] + likedArtists.filter { RadarRules.normalized($0) != folded }).prefix(50))
            UserDefaults.standard.set(likedArtists, forKey: Self.likedKey)
            if dislikedArtists.remove(folded) != nil { saveDisliked() }
        }
        guard keep, !contains(song) else { return }
        songs.insert(song, at: 0)
        saveSongs()
        if Lidarr.isConfigured {
            Task {
                let sent = await Lidarr.request(song)
                ToastManager.shared.show(sent ? String(localized: "Sent to Lidarr") : String(localized: "Lidarr didn't take it"),
                                         icon: sent ? "arrow.down.circle.fill" : "exclamationmark.triangle")
            }
            return
        }
        ToastManager.shared.show(String(localized: "Added to your wishlist"), icon: "heart.fill")
    }

    func remove(_ song: Song) {
        songs.removeAll { $0.id == song.id }
        saveSongs()
    }

    /// Not for me: the artist stays out of Discover Daily from now on.
    func dislike(_ song: Song) {
        guard let artist = song.artist, !artist.isEmpty else { return }
        let folded = RadarRules.normalized(artist)
        dislikedArtists.insert(folded)
        saveDisliked()
        likedArtists.removeAll { RadarRules.normalized($0) == folded }
        UserDefaults.standard.set(likedArtists, forKey: Self.likedKey)
        remove(song)
    }

    /// Stars and lets go of the wished songs the server now has. Looked up at most every ten
    /// minutes: a search per song.
    func settle() async {
        guard !songs.isEmpty, !AppSettings.shared.offlineMode,
              let server = ServerManager.shared.currentServer else { return }
        if let lastSettled, Date().timeIntervalSince(lastSettled) < 600 { return }
        lastSettled = Date()
        for wished in songs {
            guard let artist = wished.artist,
                  let hits = try? await SubsonicClient.shared.search3(server: server, query: wished.title,
                                                                      artistCount: 0, albumCount: 0, songCount: 10),
                  let found = (hits.song ?? []).first(where: {
                      RadarRules.sameTitle($0.title, wished.title) && RadarRules.credits($0.artist, artist)
                  }) else { continue }
            if found.starred == nil { try? await SubsonicClient.shared.star(server: server, id: found.id) }
            remove(wished)
            ToastManager.shared.show(String(localized: "\(wished.title) is in your library"), icon: "heart.fill")
        }
    }

    private func saveSongs() {
        UserDefaults.standard.set(try? JSONEncoder().encode(songs), forKey: Self.songsKey)
    }

    private func saveDisliked() {
        UserDefaults.standard.set(Array(dislikedArtists), forKey: Self.dislikedKey)
    }

    /// Where a wished song can be had: its page on a store or a streaming service.
    enum Store: CaseIterable { case appleMusic, deezer, spotify }

    static func link(_ song: Song, in store: Store) async -> URL? {
        let artist = song.artist ?? ""
        switch store {
        case .deezer:
            let id = song.id.replacingOccurrences(of: "deezer-", with: "")
            guard !AppleCatalog.isApple(id) else {
                let words = (artist + " " + song.title).addingPercentEncoding(withAllowedCharacters: .alphanumerics)
                return URL(string: "https://www.deezer.com/search/" + (words ?? ""))
            }
            return URL(string: "https://www.deezer.com/track/" + id)
        case .spotify:
            return URL(string: SongQuery.spotifySearchUrl(title: song.title, artist: artist))
        case .appleMusic:
            if let found = await SongLinkService.shared.fetchLinks(title: song.title, artist: artist)?.appleMusic?.url {
                return URL(string: found)
            }
            var search = URLComponents(string: "https://music.apple.com/search")
            search?.queryItems = [URLQueryItem(name: "term", value: "\(artist) \(song.title)")]
            return search?.url
        }
    }
}

// MARK: - Lidarr

/// Lidarr, for those who run it: a liked preview's album is looked up, added monitored and
/// searched for. Its address lives in the defaults, its API key in the Keychain.
enum Lidarr {
    static let addressKey = "lidarr_address"
    static let keychainAccount = "lidarr_api_key"

    static var address: String { UserDefaults.standard.string(forKey: addressKey) ?? "" }
    static var apiKey: String { KeychainHelper.loadPassword(for: keychainAccount) ?? "" }
    static var isConfigured: Bool { !address.isEmpty && !apiKey.isEmpty }

    /// Whether Lidarr took the song's album: already there, it's monitored and searched; new,
    /// it's added under the first root folder with that folder's profiles.
    static func request(_ song: Song) async -> Bool {
        guard isConfigured, let album = song.album, let artist = song.artist,
              let found = await call("album/lookup?term=" + encoded("\(artist) \(album)")) as? [[String: Any]],
              var pick = found.first(where: { RadarRules.sameTitle($0["title"] as? String ?? "", album) }) ?? found.first
        else { return false }
        if let id = pick["id"] as? Int, id > 0 {
            _ = await call("album/monitor", method: "PUT", body: ["albumIds": [id], "monitored": true])
            return await call("command", method: "POST", body: ["name": "AlbumSearch", "albumIds": [id]]) != nil
        }
        guard let folder = (await call("rootfolder") as? [[String: Any]])?.first,
              let path = folder["path"] as? String else { return false }
        var quality = folder["defaultQualityProfileId"] as? Int ?? 0
        if quality == 0 { quality = await firstId("qualityprofile") ?? 1 }
        var metadata = folder["defaultMetadataProfileId"] as? Int ?? 0
        if metadata == 0 { metadata = await firstId("metadataprofile") ?? 1 }
        var owner = pick["artist"] as? [String: Any] ?? [:]
        owner["qualityProfileId"] = quality
        owner["metadataProfileId"] = metadata
        owner["rootFolderPath"] = path
        owner["monitored"] = true
        owner["monitorNewItems"] = "none"
        // Named, or a new artist's first scan stops watching every album, this one included.
        owner["addOptions"] = ["monitor": "none", "albumsToMonitor": [pick["foreignAlbumId"] as? String ?? ""],
                               "searchForMissingAlbums": false]
        pick["artist"] = owner
        pick["monitored"] = true
        pick["addOptions"] = ["searchForNewAlbum": true]
        return await call("album", method: "POST", body: pick) != nil
    }

    /// Lidarr answers at all, with this key: for the settings' check.
    static func check() async -> Bool { await call("system/status") != nil }

    private static func firstId(_ path: String) async -> Int? {
        (await call(path) as? [[String: Any]])?.first?["id"] as? Int
    }

    private static func encoded(_ text: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    private static func call(_ path: String, method: String = "GET", body: Any? = nil) async -> Any? {
        var base = address.trimmingCharacters(in: .whitespaces)
        if !base.hasPrefix("http") { base = "http://" + base }
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base + "/api/v1/" + path) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = method
        request.setValue(apiKey, forHTTPHeaderField: "X-Api-Key")
        if let body {
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else { return nil }
        return data.isEmpty ? [String: Any]() : try? JSONSerialization.jsonObject(with: data)
    }
}
