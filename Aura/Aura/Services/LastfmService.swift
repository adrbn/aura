import Foundation

// MARK: - Normalized Last.fm models (only the fields we use)

struct LastfmTrack: Hashable { let name: String; let artist: String; let playcount: Int; let imageURL: String?; let durationSeconds: Int? }
struct LastfmArtist: Hashable { let name: String; let playcount: Int; let imageURL: String? }
struct LastfmAlbum: Hashable { let name: String; let artist: String; let playcount: Int; let imageURL: String? }
struct LastfmTag: Hashable { let name: String; let count: Int }

/// Everything needed to render a Wrapped from real Last.fm scrobble history.
struct LastfmWrapped {
    let topTracks: [LastfmTrack]
    let topArtists: [LastfmArtist]
    let topAlbums: [LastfmAlbum]
    let topTags: [LastfmTag]
    let allTimeScrobbles: Int?
    let scrobblingSinceYear: Int?
    /// True period-wide distinct counts from Last.fm's `@attr total` (not capped by
    /// the fetch limit), so the "Top Tracks/Artists" stat reflects reality.
    let totalTrackCount: Int?
    let totalArtistCount: Int?
}

enum LastfmError: LocalizedError {
    case notConfigured
    case http(Int)
    case api(Int, String)
    case decode
    /// From 1 December 2026 Last.fm only answers keys of Last.fm Pro subscribers.
    case proRequired

    var errorDescription: String? {
        switch self {
        case .notConfigured: return String(localized: "Add your Last.fm username and API key in Settings.")
        case .http(let c): return String(localized: "Last.fm request failed (HTTP \(c)).")
        case .api(_, let m): return m.isEmpty ? String(localized: "Last.fm rejected the request.") : m
        case .decode: return String(localized: "Couldn't read the Last.fm response.")
        case .proRequired: return String(localized: "Last.fm now needs a Pro plan to read your scrobbles.")
        }
    }
}

/// Read-only Last.fm API client. Uses the public `user.getTop*` / `user.getInfo`
/// methods (api_key + username only — no auth needed for public profile data).
final class LastfmService: @unchecked Sendable {
    static let shared = LastfmService()

    private let base = "https://ws.audioscrobbler.com/2.0/"
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    private init() {}

    var isConfigured: Bool { AppSettings.shared.scrobblesConfigured }

    /// Set once Last.fm has answered "Pro Required", so it isn't asked again on every
    /// Wrapped; cleared when a key is accepted.
    private static let proRequiredKey = "lastfm_pro_required"
    var proRequired: Bool {
        get { UserDefaults.standard.bool(forKey: Self.proRequiredKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.proRequiredKey) }
    }
    private var listenbrainzConfigured: Bool {
        !AppSettings.shared.listenbrainzUsername.trimmingCharacters(in: .whitespaces).isEmpty
    }
    /// Last.fm the user can still read, or ListenBrainz.
    var hasOnlineHistory: Bool { listenbrainzConfigured || (AppSettings.shared.lastfmConfigured && !proRequired) }
    var usesLastfm: Bool { AppSettings.shared.lastfmConfigured && !proRequired }

    private static func apiError(_ body: APIErrorBody) -> LastfmError {
        let message = body.message ?? ""
        if message.range(of: "pro required", options: .caseInsensitive) != nil { return .proRequired }
        return .api(body.error ?? 0, message)
    }

    /// Map a retrospective window to a Last.fm `period` value.
    static func period(for period: WrappedPeriod) -> String {
        switch period {
        case .year: return "12month"
        case .month: return "1month"
        }
    }

    // MARK: - Public: validate credentials

    struct ValidatedAccount { let username: String; let scrobbles: Int? }

    /// Test a username + API key by making a real `user.getinfo` call with the GIVEN
    /// credentials (not the stored ones). Used by the Settings Save button so the user
    /// gets a concrete "Connected" / "rejected" answer instead of a silent field.
    func validate(username rawUser: String, apiKey: String) async throws -> ValidatedAccount {
        let user = rawUser.trimmingCharacters(in: .whitespaces)
        guard !user.isEmpty, !apiKey.isEmpty else { throw LastfmError.notConfigured }
        var comps = URLComponents(string: base)!
        comps.queryItems = [
            URLQueryItem(name: "method", value: "user.getinfo"),
            URLQueryItem(name: "user", value: user),
            URLQueryItem(name: "api_key", value: apiKey),
            URLQueryItem(name: "format", value: "json"),
        ]
        guard let url = comps.url else { throw LastfmError.notConfigured }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse else { throw LastfmError.http(0) }
        // Last.fm returns 200 for success and, for bad key/user, a 4xx with an error body.
        if let apiErr = try? JSONDecoder().decode(APIErrorBody.self, from: data), apiErr.error != nil {
            throw Self.apiError(apiErr)
        }
        guard http.statusCode == 200 else { throw LastfmError.http(http.statusCode) }
        guard let decoded = try? JSONDecoder().decode(UserInfoResponse.self, from: data),
              let name = decoded.user?.name, !name.isEmpty else {
            throw LastfmError.decode
        }
        proRequired = false
        return ValidatedAccount(username: name, scrobbles: decoded.user?.playcount?.value)
    }

    // MARK: - Public: build a full Wrapped

    func fetchWrapped(period: WrappedPeriod, limit: Int = 200) async throws -> LastfmWrapped {
        guard isConfigured else { throw LastfmError.notConfigured }
        guard usesLastfm else {
            if listenbrainzConfigured { return try await ListenBrainz.fetchWrapped(period: period) }
            throw LastfmError.proRequired
        }
        do { return try await fetchLastfmWrapped(period: period, limit: limit) }
        catch LastfmError.proRequired {
            proRequired = true
            if listenbrainzConfigured { return try await ListenBrainz.fetchWrapped(period: period) }
            throw LastfmError.proRequired
        }
    }

    private func fetchLastfmWrapped(period: WrappedPeriod, limit: Int) async throws -> LastfmWrapped {
        let p = Self.period(for: period)

        async let tracksT = topTracks(period: p, limit: limit)
        async let artistsT = topArtists(period: p, limit: limit)
        async let albumsT = topAlbums(period: p, limit: limit)
        let info = try? await userInfo()

        let tracks = try await tracksT
        let artists = try await artistsT
        let albums = try await albumsT
        // Genre breakdown derived from the top artists' tags (best-effort).
        let tags = await aggregateTags(from: Array(artists.items.prefix(6)))

        return LastfmWrapped(
            topTracks: tracks.items,
            topArtists: artists.items,
            topAlbums: albums.items,
            topTags: tags,
            allTimeScrobbles: info?.playcount,
            scrobblingSinceYear: info?.sinceYear,
            totalTrackCount: tracks.total,
            totalArtistCount: artists.total
        )
    }

    // MARK: - Endpoints

    func topTracks(period: String, limit: Int) async throws -> (items: [LastfmTrack], total: Int?) {
        let r: TopTracksResponse = try await get(method: "user.gettoptracks",
                                                 items: ["user": username, "period": period, "limit": "\(limit)"])
        let items = (r.toptracks?.track ?? []).map {
            LastfmTrack(name: $0.name, artist: $0.artist?.name ?? "Unknown Artist",
                        playcount: $0.playcount?.value ?? 0,
                        imageURL: bestImage($0.image),
                        durationSeconds: $0.duration?.value)
        }
        return (items, r.toptracks?.attr?.total?.value)
    }

    func topArtists(period: String, limit: Int) async throws -> (items: [LastfmArtist], total: Int?) {
        let r: TopArtistsResponse = try await get(method: "user.gettopartists",
                                                  items: ["user": username, "period": period, "limit": "\(limit)"])
        let items = (r.topartists?.artist ?? []).map {
            LastfmArtist(name: $0.name, playcount: $0.playcount?.value ?? 0, imageURL: bestImage($0.image))
        }
        return (items, r.topartists?.attr?.total?.value)
    }

    func topAlbums(period: String, limit: Int) async throws -> (items: [LastfmAlbum], total: Int?) {
        let r: TopAlbumsResponse = try await get(method: "user.gettopalbums",
                                                 items: ["user": username, "period": period, "limit": "\(limit)"])
        let items = (r.topalbums?.album ?? []).map {
            LastfmAlbum(name: $0.name, artist: $0.artist?.name ?? "Unknown Artist",
                        playcount: $0.playcount?.value ?? 0, imageURL: bestImage($0.image))
        }
        return (items, r.topalbums?.attr?.total?.value)
    }

    struct UserInfo { let playcount: Int?; let sinceYear: Int? }

    func userInfo() async throws -> UserInfo {
        let r: UserInfoResponse = try await get(method: "user.getinfo", items: ["user": username])
        let year: Int?
        if let unix = r.user?.registered?.unixtime?.value {
            year = Calendar.current.component(.year, from: Date(timeIntervalSince1970: TimeInterval(unix)))
        } else {
            year = nil
        }
        return UserInfo(playcount: r.user?.playcount?.value, sinceYear: year)
    }

    /// Aggregate genre tags across the given artists, weighted by play count.
    /// Lookups run serially with a small delay to stay under Last.fm's rate limit.
    private func aggregateTags(from artists: [LastfmArtist]) async -> [LastfmTag] {
        var perArtist: [[(String, Int)]] = []
        for (index, artist) in artists.enumerated() {
            if index > 0 { try? await Task.sleep(for: .milliseconds(200)) }
            guard let tags = try? await topTags(artist: artist.name) else { continue }
            // Top 3 tags for this artist, weighted by the artist's own play count.
            perArtist.append(tags.prefix(3).map { ($0.name.capitalized, max(1, artist.playcount)) })
        }
        var totals: [String: Int] = [:]
        var order: [String] = []
        for list in perArtist {
            for (name, weight) in list {
                if totals[name] == nil { order.append(name) }
                totals[name, default: 0] += weight
            }
        }
        return order
            .sorted { (totals[$0] ?? 0) > (totals[$1] ?? 0) }
            .prefix(6)
            .map { LastfmTag(name: $0, count: totals[$0] ?? 0) }
    }

    private func topTags(artist: String) async throws -> [LastfmTag] {
        let r: TopTagsResponse = try await get(method: "artist.gettoptags",
                                               items: ["artist": artist, "autocorrect": "1"])
        return (r.toptags?.tag ?? []).map { LastfmTag(name: $0.name, count: $0.count?.value ?? 0) }
    }

    // MARK: - Networking

    private var username: String { AppSettings.shared.lastfmUsername.trimmingCharacters(in: .whitespaces) }

    private func get<T: Decodable>(method: String, items: [String: String]) async throws -> T {
        guard isConfigured, var comps = URLComponents(string: base) else { throw LastfmError.notConfigured }
        var q = [
            URLQueryItem(name: "method", value: method),
            URLQueryItem(name: "api_key", value: AppSettings.shared.lastfmApiKey),
            URLQueryItem(name: "format", value: "json")
        ]
        for (k, v) in items { q.append(URLQueryItem(name: k, value: v)) }
        comps.queryItems = q
        guard let url = comps.url else { throw LastfmError.notConfigured }

        let (data, resp) = try await session.data(from: url)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            // Last.fm returns its own error body even on non-2xx; surface it if present.
            if let apiErr = try? JSONDecoder().decode(APIErrorBody.self, from: data), apiErr.error != nil {
                throw Self.apiError(apiErr)
            }
            throw LastfmError.http(http.statusCode)
        }
        if let apiErr = try? JSONDecoder().decode(APIErrorBody.self, from: data), apiErr.error != nil {
            throw Self.apiError(apiErr)
        }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw LastfmError.decode }
    }

    private func bestImage(_ images: [Image]?) -> String? {
        guard let images else { return nil }
        let order = ["mega", "extralarge", "large", "medium", "small"]
        for size in order {
            if let match = images.first(where: { $0.size == size }), let t = match.text, !t.isEmpty {
                return t
            }
        }
        return images.last(where: { !($0.text ?? "").isEmpty })?.text
    }
}

// MARK: - Raw decodables

/// Accepts numbers that Last.fm sometimes returns as strings (playcount, etc.).
private struct LFInt: Decodable {
    let value: Int
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let i = try? c.decode(Int.self) { value = i }
        else if let s = try? c.decode(String.self), let i = Int(s) { value = i }
        else { value = 0 }
    }
}

private struct Image: Decodable {
    let text: String?
    let size: String?
    enum CodingKeys: String, CodingKey { case text = "#text"; case size }
}

private struct NamedRef: Decodable { let name: String }

private struct APIErrorBody: Decodable { let error: Int?; let message: String? }

/// The `@attr` block Last.fm attaches to paged lists — `total` is the true count of
/// distinct items in the period, independent of the page `limit` we requested.
private struct LastfmListAttr: Decodable { let total: LFInt? }

private struct TopTracksResponse: Decodable {
    struct Container: Decodable {
        let track: [Track]?
        let attr: LastfmListAttr?
        enum CodingKeys: String, CodingKey { case track; case attr = "@attr" }
    }
    struct Track: Decodable {
        let name: String
        let playcount: LFInt?
        let duration: LFInt?
        let artist: NamedRef?
        let image: [Image]?
    }
    let toptracks: Container?
}

private struct TopArtistsResponse: Decodable {
    struct Container: Decodable {
        let artist: [Artist]?
        let attr: LastfmListAttr?
        enum CodingKeys: String, CodingKey { case artist; case attr = "@attr" }
    }
    struct Artist: Decodable {
        let name: String
        let playcount: LFInt?
        let image: [Image]?
    }
    let topartists: Container?
}

private struct TopAlbumsResponse: Decodable {
    struct Container: Decodable {
        let album: [Album]?
        let attr: LastfmListAttr?
        enum CodingKeys: String, CodingKey { case album; case attr = "@attr" }
    }
    struct Album: Decodable {
        let name: String
        let playcount: LFInt?
        let artist: NamedRef?
        let image: [Image]?
    }
    let topalbums: Container?
}

private struct UserInfoResponse: Decodable {
    struct User: Decodable {
        let name: String?
        let playcount: LFInt?
        let registered: Registered?
    }
    struct Registered: Decodable { let unixtime: LFInt? }
    let user: User?
}

private struct TopTagsResponse: Decodable {
    struct Container: Decodable { let tag: [Tag]? }
    struct Tag: Decodable { let name: String; let count: LFInt? }
    let toptags: Container?
}

/// ListenBrainz's public stats, shaped as Last.fm's: no key, just the username.
enum ListenBrainz {
    private struct Stats: Decodable {
        struct Payload: Decodable {
            struct Item: Decodable {
                let track_name: String?
                let release_name: String?
                let artist_name: String
                let listen_count: Int
            }
            let recordings: [Item]?
            let artists: [Item]?
            let releases: [Item]?
            let total_recording_count: Int?
            let total_artist_count: Int?
        }
        let payload: Payload
    }

    private struct Count: Decodable {
        struct Payload: Decodable { let count: Int }
        let payload: Payload
    }

    static func fetchWrapped(period: WrappedPeriod) async throws -> LastfmWrapped {
        let user = AppSettings.shared.listenbrainzUsername.trimmingCharacters(in: .whitespaces)
        guard !user.isEmpty else { throw LastfmError.notConfigured }
        // The period still running, or the one just ended once it is over (a January
        // Wrapped of last year, a first-week look back at last month).
        let ended = !period.contains(Date())
        let range: String
        switch period {
        case .year: range = ended ? "year" : "this_year"
        case .month: range = ended ? "month" : "this_month"
        }
        async let tracks = stats(user, "recordings", range)
        async let artists = stats(user, "artists", range)
        async let albums = stats(user, "releases", range)
        let total = try? await get(user, "listen-count", stats: false, as: Count.self)?.payload.count
        let t = try await tracks, a = try await artists, r = try await albums
        return LastfmWrapped(
            topTracks: (t?.recordings ?? []).map {
                LastfmTrack(name: $0.track_name ?? "", artist: $0.artist_name, playcount: $0.listen_count,
                            imageURL: nil, durationSeconds: nil)
            },
            topArtists: (a?.artists ?? []).map { LastfmArtist(name: $0.artist_name, playcount: $0.listen_count, imageURL: nil) },
            topAlbums: (r?.releases ?? []).map {
                LastfmAlbum(name: $0.release_name ?? "", artist: $0.artist_name, playcount: $0.listen_count, imageURL: nil)
            },
            topTags: [],
            allTimeScrobbles: total,
            scrobblingSinceYear: nil,
            totalTrackCount: t?.total_recording_count,
            totalArtistCount: a?.total_artist_count
        )
    }

    // MARK: Listens

    private struct Listens: Decodable {
        struct Payload: Decodable {
            struct Listen: Decodable {
                struct Meta: Decodable {
                    struct Info: Decodable { let duration_ms: Int?; let duration: Int? }
                    let artist_name: String
                    let track_name: String
                    let release_name: String?
                    let additional_info: Info?
                }
                let listened_at: Int
                let track_metadata: Meta
            }
            let listens: [Listen]
            let oldest_listen_ts: Int?
        }
        let payload: Payload
    }

    private static var user: String { AppSettings.shared.listenbrainzUsername.trimmingCharacters(in: .whitespaces) }

    /// ListenBrainz, not Last.fm, is where the online Wrapped comes from.
    static var isSource: Bool { !LastfmService.shared.usesLastfm && !user.isEmpty }

    enum Check: Equatable { case listens(Int), missing, offline }

    /// What an account holds, for Settings to say as the name is typed.
    static func check(_ user: String) async -> Check {
        struct Count: Decodable {
            struct Payload: Decodable { let count: Int }
            let payload: Payload
        }
        do {
            return .listens(try await get(user, "listen-count", stats: false, as: Count.self)?.payload.count ?? 0)
        } catch LastfmError.http(let code) where code == 404 {
            return .missing
        } catch {
            return .offline
        }
    }

    /// The first year with listens, kept from the last fetch: how far back a Wrapped can go.
    static var oldestYear: Int? {
        let year = UserDefaults.standard.integer(forKey: "lb_oldest_year")
        return year > 0 ? year : nil
    }

    private static func cacheURL(_ period: WrappedPeriod) -> URL {
        let name = "lb-\(user.lowercased())-\(period.title)".replacingOccurrences(of: "/", with: "-")
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(name + ".json")
    }

    /// The listens the last fetch kept for this period, to open on at once.
    static func cachedPlays(for period: WrappedPeriod) -> [PlayHistory.PlayRecord]? {
        guard !user.isEmpty, let data = try? Data(contentsOf: cacheURL(period)) else { return nil }
        return try? JSONDecoder().decode([PlayHistory.PlayRecord].self, from: data)
    }

    /// Every listen from a year before the period to its end, oldest first, as this phone
    /// logs its own: matched to the library by title and artist for the id, the length and
    /// the release year. Fetched whole every time, since an import still running fills in
    /// old years after the fact, and kept on disk for the next opening.
    static func fetchPlays(for period: WrappedPeriod) async throws -> [PlayHistory.PlayRecord] {
        let user = user
        guard !user.isEmpty else { throw LastfmError.notConfigured }
        let cal = Calendar.current
        let start = period.start()
        let from = Int((cal.date(byAdding: .year, value: -1, to: start) ?? start).timeIntervalSince1970)
        let isYear = if case .year = period { true } else { false }
        let end = cal.date(byAdding: isYear ? .year : .month, value: 1, to: start) ?? Date()
        var maxTs = Int(min(end, Date().addingTimeInterval(60)).timeIntervalSince1970)
        var listens: [Listens.Payload.Listen] = []
        var pages = 0
        while pages < 300 {
            let page: Listens.Payload?
            do {
                page = try await get(user, "listens?count=1000&max_ts=\(maxTs)", stats: false, as: Listens.self)?.payload
            } catch LastfmError.http(429) {
                // Thirty calls every ten seconds: wait the window out and ask again.
                try await Task.sleep(for: .seconds(10))
                continue
            }
            pages += 1
            guard let page else { break }
            if let oldest = page.oldest_listen_ts, oldest > 0 {
                UserDefaults.standard.set(cal.component(.year, from: Date(timeIntervalSince1970: TimeInterval(oldest))),
                                          forKey: "lb_oldest_year")
            }
            listens += page.listens
            guard let last = page.listens.last, last.listened_at > from else { break }
            maxTs = last.listened_at
        }
        func key(_ title: String, _ artist: String) -> String {
            "\(title.lowercased())|\(ListeningStats.lead(artist).lowercased())"
                .replacingOccurrences(of: "’", with: "'")
        }
        // "Levels" scrobbled, "Levels (Radio Edit)" in the library: without the brackets
        // and dashed tails the two meet, and the slide shows its cover and plays it.
        func bare(_ title: String) -> String {
            var t = title.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
            if let dash = t.range(of: " - ") { t = String(t[..<dash.lowerBound]) }
            return t.trimmingCharacters(in: .whitespaces)
        }
        let versions = ["instrumental", "remix", "live", "acoustic", "karaoke", "acapella", "a cappella", " vs"]
        var library: [String: Song] = [:]
        var loose: [String: Song] = [:]
        for song in await LibraryIndex.shared.songs ?? [] {
            let artist = song.artist ?? ""
            if library[key(song.title, artist)] == nil { library[key(song.title, artist)] = song }
            // The plain cut first: an instrumental or a remix only when nothing else has the name.
            let other = versions.contains { song.title.lowercased().contains($0) }
            let k = key(bare(song.title), artist)
            if let held = loose[k], !versions.contains(where: { held.title.lowercased().contains($0) }) || other { continue }
            loose[k] = song
        }
        let plays = listens.filter { $0.listened_at >= from }.reversed().map { listen -> PlayHistory.PlayRecord in
            let meta = listen.track_metadata
            let id = key(meta.track_name, meta.artist_name)
            let song = library[id] ?? loose[key(bare(meta.track_name), meta.artist_name)]
            // ponytail: 3½ minutes for a song neither the listen nor the library times; a
            // MusicBrainz length lookup if the minutes ever need to be exact.
            let seconds = meta.additional_info?.duration_ms.map { $0 / 1000 } ?? meta.additional_info?.duration
                ?? song?.duration ?? 210
            return PlayHistory.PlayRecord(songId: song?.id ?? "lb:" + id, title: meta.track_name, artist: meta.artist_name,
                                          album: meta.release_name ?? song?.album, genre: song?.genre,
                                          coverArt: song?.coverArt, durationSeconds: seconds,
                                          playedAt: Date(timeIntervalSince1970: TimeInterval(listen.listened_at)),
                                          serverId: nil)
        }
        try? JSONEncoder().encode(Array(plays)).write(to: cacheURL(period))
        return Array(plays)
    }

    private static func stats(_ user: String, _ kind: String, _ range: String) async throws -> Stats.Payload? {
        try await get(user, "\(kind)?range=\(range)&count=100", stats: true, as: Stats.self)?.payload
    }

    /// Nil when ListenBrainz has nothing yet for the period (it answers 204).
    private static func get<T: Decodable>(_ user: String, _ path: String, stats: Bool, as: T.Type) async throws -> T? {
        let name = user.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? user
        let base = stats ? "https://api.listenbrainz.org/1/stats/user/\(name)/" : "https://api.listenbrainz.org/1/user/\(name)/"
        guard let url = URL(string: base + path) else { throw LastfmError.decode }
        let (data, response) = try await URLSession.shared.data(from: url)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 204 { return nil }
        guard code == 200 else { throw LastfmError.http(code) }
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw LastfmError.decode }
    }
}
