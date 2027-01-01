import Foundation
import CryptoKit

actor SubsonicClient {
    static let shared = SubsonicClient()

    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.httpMaximumConnectionsPerHost = 10
        self.session = URLSession(configuration: config, delegate: ServerTrust.Delegate.shared, delegateQueue: nil)
    }

    /// Query-value character set: urlQueryAllowed minus characters that are
    /// structural in query strings ("&=+"), ambiguous ("@"), or refused outright:
    /// Navidrome (Go) fails a whole request whose query holds a bare ";", so a title
    /// like "You and I, Pt. II (Full Version; 2017 Remaster)" could never be searched.
    static let queryValueAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "&=+@;")
        return set
    }()

    /// Shared Subsonic auth query string (salt + token). Nonisolated so URL
    /// helpers in ImageLoader can call it from nonisolated contexts.
    static func authQuery(for server: ServerConfig) -> String {
        if server.useAPIKey {
            let key = server.password.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? server.password
            return "apiKey=\(key)&v=1.16.1&c=\(Self.clientName)&f=json"
        }
        let salt = UUID().uuidString.prefix(8).lowercased()
        let data = Data("\(server.password)\(salt)".utf8)
        let hash = Insecure.MD5.hash(data: data)
        let token = hash.map { String(format: "%02hhx", $0) }.joined()
        let user = server.username.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? server.username
        let client = Self.clientName.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? Self.clientName
        return "u=\(user)&t=\(token)&s=\(salt)&v=1.16.1&c=\(client)&f=json"
    }

    /// The name the server records each request under. The Mac's is its own, so a queue
    /// one leaves is a queue the other picks up (`resumeQueueFromServer`).
    #if os(macOS)
    static let clientName = "Aura for Mac"
    #else
    static let clientName = "Aura"
    #endif

    private func buildURL(server: ServerConfig, endpoint: String, params: [String: String] = [:], musicFolderIds: [Int] = []) -> URL? {
        // A song imported from Files has no counterpart on the server: no request is made for
        // it, and the caller gets the same invalidURL it would for any id it can't send.
        if params.values.contains(where: Song.isLocalId) { return nil }
        var urlString = "\(server.baseURL)/rest/\(endpoint)?\(Self.authQuery(for: server))"
        for (key, value) in params {
            urlString += "&\(key)=\(value.addingPercentEncoding(withAllowedCharacters: Self.queryValueAllowed) ?? value)"
        }
        for id in musicFolderIds { urlString += "&musicFolderId=\(id)" }
        return URL(string: urlString)
    }

    /// `timeout` shortens the session's 30 s wait, for checks the app is waiting on.
    func ping(server: ServerConfig, timeout: TimeInterval? = nil) async throws -> Bool {
        guard let url = buildURL(server: server, endpoint: "ping") else {
            throw SubsonicClientError.invalidURL
        }
        var request = ServerHeaders.request(url, server: server)
        if let timeout { request.timeoutInterval = timeout }
        let (data, response) = try await session.data(for: request)
        // nginx turns away a missing or refused client certificate with a 400 page rather
        // than in the handshake: said the way Traefik and Caddy say it.
        if (response as? HTTPURLResponse)?.statusCode == 400 {
            let page = String(decoding: data, as: UTF8.self)
            if page.contains("No required SSL certificate") { throw URLError(.clientCertificateRequired) }
            if page.contains("SSL certificate error") { throw URLError(.clientCertificateRejected) }
        }
        // Anything but a Subsonic answer, typically a web page: a proxy's error page, an
        // http:// request sent to an https-only port, a dynamic-DNS forwarding page. The
        // decoder's own "isn't in the correct format" told the user nothing (issue 63).
        guard let response = try? JSONDecoder().decode(SubsonicResponse<EmptyContent>.self, from: data) else {
            throw SubsonicClientError.notMusicServer
        }
        AudioCacheManager.shared.note(server, type: response.subsonicResponse.type)
        return response.subsonicResponse.status == "ok"
    }

    /// The account an API key belongs to (OpenSubsonic `tokenInfo`).
    func tokenUsername(server: ServerConfig) async throws -> String {
        struct TokenInfo: Decodable { let username: String }
        guard let url = buildURL(server: server, endpoint: "tokenInfo") else {
            throw SubsonicClientError.invalidURL
        }
        let data = try await fetchData(from: url)
        return try decodeSubsonic(data: data, key: "tokenInfo", as: TokenInfo.self).username
    }

    /// The server with its account name taken from its API key, once the key is known good.
    func withKeyOwner(_ server: ServerConfig) async -> ServerConfig {
        guard server.useAPIKey, let name = try? await tokenUsername(server: server) else { return server }
        var named = server
        named.username = name
        return named
    }

    // MARK: Covers ahead of the rows

    /// Every list the server sends has its first covers fetched as it arrives, before any
    /// row asks: a row then finds its picture already there instead of loading it in view.
    /// Covers show any size already cached while their own loads, so one size each is
    /// enough. The first 40 only: past those the lists prefetch as they scroll.
    private static let warmCount = 40

    private func warm(songs: [Song]?) {
        guard let songs else { return }
        ArtworkCache.shared.prefetch(coverArtIds: songs.prefix(Self.warmCount).compactMap { $0.coverArt ?? $0.albumId }, pointSize: 50)
    }

    private func warm(albums: [Album]?) {
        guard let albums else { return }
        ArtworkCache.shared.prefetch(coverArtIds: albums.prefix(Self.warmCount).compactMap(\.coverArt), pointSize: 160)
    }

    private func warm(artists: [String?]?) {
        guard let artists else { return }
        ArtworkCache.shared.prefetch(coverArtIds: artists.prefix(Self.warmCount).compactMap { $0 }, pointSize: 120)
    }

    func getAlbumList2(server: ServerConfig, type: String, size: Int = 20, offset: Int = 0, musicFolderId: Int? = nil) async throws -> [Album] {
        let params = ["type": type, "size": String(size), "offset": String(offset)]
        let folders = musicFolderId.map { [$0] } ?? AppSettings.shared.musicFolderIds(for: server.id)
        guard let url = buildURL(server: server, endpoint: "getAlbumList2", params: params, musicFolderIds: folders) else {
            throw SubsonicClientError.invalidURL
        }

        let data = try await fetchData(from: url)
        let wrapper = try decodeSubsonic(data: data, key: "albumList2", as: AlbumList2.self)
        warm(albums: wrapper.album)
        return wrapper.album ?? []
    }

    func getAlbum(server: ServerConfig, id: String) async throws -> AlbumWithSongs {
        guard let url = buildURL(server: server, endpoint: "getAlbum", params: ["id": id]) else {
            throw SubsonicClientError.invalidURL
        }
        let data = try await fetchData(from: url)
        var wrapper = try decodeSubsonic(data: data, key: "album", as: AlbumWithSongs.self)
        // In disc and track order: the server sent GTA VI's disc 2 opener, whose date tag
        // holds only a year, after the whole album.
        if let songs = wrapper.song, songs.allSatisfy({ $0.track != nil }) {
            wrapper.song = songs.enumerated().sorted {
                ($0.element.discNumber ?? 1, $0.element.track ?? 0, $0.offset)
                    < ($1.element.discNumber ?? 1, $1.element.track ?? 0, $1.offset)
            }.map(\.element)
        }
        warm(songs: wrapper.song)
        return wrapper
    }

    func getArtists(server: ServerConfig, musicFolderId: Int? = nil) async throws -> [Artist] {
        let folders = musicFolderId.map { [$0] } ?? AppSettings.shared.musicFolderIds(for: server.id)
        guard let url = buildURL(server: server, endpoint: "getArtists", musicFolderIds: folders) else {
            throw SubsonicClientError.invalidURL
        }
        let data = try await fetchData(from: url)
        let wrapper = try decodeSubsonic(data: data, key: "artists", as: ArtistsContainer.self)
        return wrapper.index?.flatMap(\.artist) ?? []
    }

    func getArtist(server: ServerConfig, id: String) async throws -> ArtistWithAlbums {
        guard let url = buildURL(server: server, endpoint: "getArtist", params: ["id": id]) else {
            throw SubsonicClientError.invalidURL
        }
        let data = try await fetchData(from: url)
        let artist = try decodeSubsonic(data: data, key: "artist", as: ArtistWithAlbums.self)
        warm(albums: artist.album)
        return artist
    }

    func getPlaylists(server: ServerConfig) async throws -> [Playlist] {
        guard let url = buildURL(server: server, endpoint: "getPlaylists") else {
            throw SubsonicClientError.invalidURL
        }
        let data = try await fetchData(from: url)
        let wrapper = try decodeSubsonic(data: data, key: "playlists", as: PlaylistsContainer.self)
        let playlists = wrapper.playlist ?? []
        PlaylistOwners.remember(playlists.map { ($0.id, $0.owner) })
        return playlists
    }

    func getInternetRadioStations(server: ServerConfig) async throws -> [InternetRadioStation] {
        guard let url = buildURL(server: server, endpoint: "getInternetRadioStations") else {
            throw SubsonicClientError.invalidURL
        }
        let data = try await fetchData(from: url)
        let wrapper = try decodeSubsonic(data: data, key: "internetRadioStations", as: InternetRadioStationsContainer.self)
        return wrapper.internetRadioStation ?? []
    }

    func getPlaylist(server: ServerConfig, id: String) async throws -> PlaylistWithSongs {
        guard let url = buildURL(server: server, endpoint: "getPlaylist", params: ["id": id]) else {
            throw SubsonicClientError.invalidURL
        }
        let data = try await fetchData(from: url)
        let playlist = try decodeSubsonic(data: data, key: "playlist", as: PlaylistWithSongs.self)
        warm(songs: playlist.entry)
        PlaylistOwners.remember([(playlist.id, playlist.owner)])
        return playlist
    }

    @discardableResult
    func createPlaylist(server: ServerConfig, name: String, songIds: [String], playlistId: String? = nil) async throws -> Playlist {
        var params: [String: String] = [:]
        if let playlistId {
            params["playlistId"] = playlistId
        }
        params["name"] = name
        // Subsonic API expects multiple songId params
        guard var components = buildURL(server: server, endpoint: "createPlaylist", params: params).flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) else {
            throw SubsonicClientError.invalidURL
        }
        var items = components.queryItems ?? []
        for id in songIds where !Song.isLocalId(id) {
            items.append(URLQueryItem(name: "songId", value: id))
        }
        components.queryItems = items
        guard let url = components.url else { throw SubsonicClientError.invalidURL }
        let data = try await fetchData(from: url)
        return try decodeSubsonic(data: data, key: "playlist", as: Playlist.self)
    }

    /// A page made by the server itself where anyone can listen to this song, album or
    /// playlist, without an account. Throws when the server has sharing switched off.
    func createShare(server: ServerConfig, id: String) async throws -> URL {
        guard let url = buildURL(server: server, endpoint: "createShare", params: ["id": id]) else {
            throw SubsonicClientError.invalidURL
        }
        let data = try await fetchData(from: url)
        guard let link = try decodeSubsonic(data: data, key: "shares", as: Shares.self).share.first?.url,
              let shared = URL(string: Self.publicLink(link, server: server)) else {
            throw SubsonicClientError.decodingError
        }
        return shared
    }

    struct Shares: Decodable {
        struct Share: Decodable { let url: String }
        let share: [Share]
    }

    /// Asked at home, the server writes the link with the home address, which nobody outside
    /// can open: it goes out with the server's public one.
    static func publicLink(_ link: String, server: ServerConfig) -> String {
        func trimmed(_ address: String) -> String { String(address.reversed().drop { $0 == "/" }.reversed()) }
        guard let home = server.localURL.map(trimmed), !home.isEmpty, link.hasPrefix(home + "/") else { return link }
        return trimmed(server.url) + link.dropFirst(home.count)
    }

    func search3(server: ServerConfig, query: String, artistCount: Int = 5, albumCount: Int = 10, songCount: Int = 20, songOffset: Int = 0, musicFolderIds: [Int]? = nil) async throws -> SearchResult3 {
        var params: [String: String] = [
            "query": query,
            "artistCount": String(artistCount),
            "albumCount": String(albumCount),
            "songCount": String(songCount)
        ]
        if songOffset > 0 { params["songOffset"] = String(songOffset) }
        let folders = musicFolderIds ?? AppSettings.shared.musicFolderIds(for: server.id)
        guard let url = buildURL(server: server, endpoint: "search3", params: params, musicFolderIds: folders) else { throw SubsonicClientError.invalidURL }

        let data = try await fetchData(from: url)
        let result = try decodeSubsonic(data: data, key: "searchResult3", as: SearchResult3.self)
        // The first page only: reading a whole library page by page asked for 40 covers each.
        if songOffset == 0 {
            warm(albums: result.album); warm(songs: result.song); warm(artists: result.artist?.map(\.coverArt))
        }
        return result
    }

    func getRandomSongs(server: ServerConfig, size: Int = 20, musicFolderId: Int? = nil) async throws -> [Song] {
        let params = ["size": String(size)]
        let folders = musicFolderId.map { [$0] } ?? AppSettings.shared.musicFolderIds(for: server.id)
        guard let url = buildURL(server: server, endpoint: "getRandomSongs", params: params, musicFolderIds: folders) else {
            throw SubsonicClientError.invalidURL
        }

        let data = try await fetchData(from: url)
        let wrapper = try decodeSubsonic(data: data, key: "randomSongs", as: RandomSongsContainer.self)
        warm(songs: wrapper.song)
        return wrapper.song ?? []
    }

    func getStarred2(server: ServerConfig) async throws -> Starred2 {
        guard let url = buildURL(server: server, endpoint: "getStarred2", musicFolderIds: AppSettings.shared.musicFolderIds(for: server.id)) else {
            throw SubsonicClientError.invalidURL
        }
        let data = try await fetchData(from: url)
        let starred = try decodeSubsonic(data: data, key: "starred2", as: Starred2.self)
        warm(albums: starred.album); warm(songs: starred.song); warm(artists: starred.artist?.map(\.coverArt))
        return starred
    }

    func star(server: ServerConfig, id: String, type: StarType = .song) async throws {
        if type == .song { await MainActor.run { SongStars.shared.set(id, true) } }
        // No connection: kept for later without waiting half a minute for the request to fail.
        if type == .song, AppSettings.shared.offlineMode || !ServerManager.shared.hasNetwork {
            StarQueue.shared.enqueue(id, starred: true)
            return
        }
        var params: [String: String] = [:]
        switch type {
        case .song: params["id"] = id
        case .album: params["albumId"] = id
        case .artist: params["artistId"] = id
        }
        guard let url = buildURL(server: server, endpoint: "star", params: params) else {
            throw SubsonicClientError.invalidURL
        }
        do {
            _ = try await fetchData(from: url)
            if type == .song {
                StarQueue.shared.sent(id)
                // A new favorite downloads right away when Favorites are kept downloaded.
                if DownloadManager.shared.keptPlaylistIds.contains(DownloadManager.favoritesId) {
                    Task { await DownloadManager.shared.syncKeptPlaylists() }
                }
            }
        } catch where type == .song {
            // The server can't be reached: the song is a favourite here, and there once it's back.
            StarQueue.shared.enqueue(id, starred: true)
        }
    }

    func unstar(server: ServerConfig, id: String, type: StarType = .song) async throws {
        if type == .song { await MainActor.run { SongStars.shared.set(id, false) } }
        // No connection: kept for later without waiting half a minute for the request to fail.
        if type == .song, AppSettings.shared.offlineMode || !ServerManager.shared.hasNetwork {
            StarQueue.shared.enqueue(id, starred: false)
            await MainActor.run { NotificationCenter.default.post(name: .unstarred, object: id) }
            return
        }
        var params: [String: String] = [:]
        switch type {
        case .song: params["id"] = id
        case .album: params["albumId"] = id
        case .artist: params["artistId"] = id
        }
        guard let url = buildURL(server: server, endpoint: "unstar", params: params) else {
            throw SubsonicClientError.invalidURL
        }
        do {
            _ = try await fetchData(from: url)
            if type == .song { StarQueue.shared.sent(id) }
        } catch where type == .song {
            // The server can't be reached: the song is a favourite here, and there once it's back.
            StarQueue.shared.enqueue(id, starred: false)
        }
        // Whoever unstarred it, the lists of favourites on screen let it go.
        await MainActor.run { NotificationCenter.default.post(name: .unstarred, object: id) }
    }

    /// Saves the queue on the server, so another client can pick it up where Aura left it.
    /// `position` is in milliseconds.
    func savePlayQueue(server: ServerConfig, ids: [String], current: String, position: Int) async throws {
        // Songs imported from Files stay out of the server's copy of the queue: it can't hold
        // ids it doesn't know.
        let ids = ids.filter { !Song.isLocalId($0) }
        guard let first = ids.first else { return }
        // Another song stands in for a local one: from its start, not from this one's position.
        let position = Song.isLocalId(current) ? 0 : position
        let current = Song.isLocalId(current) ? first : current
        var urlString = "\(server.baseURL)/rest/savePlayQueue?\(Self.authQuery(for: server))"
        for id in ids {
            urlString += "&id=\(id.addingPercentEncoding(withAllowedCharacters: Self.queryValueAllowed) ?? id)"
        }
        urlString += "&current=\(current.addingPercentEncoding(withAllowedCharacters: Self.queryValueAllowed) ?? current)&position=\(position)"
        guard let url = URL(string: urlString) else { throw SubsonicClientError.invalidURL }
        _ = try await fetchData(from: url)
    }

    /// The queue saved on the server, by Aura or another client. `position` is in
    /// milliseconds, `changedBy` the saving client's name.
    struct PlayQueue: Decodable {
        let entry: [Song]?
        let current: String?
        let position: Int?
        let changed: String?
        let changedBy: String?
    }

    func getPlayQueue(server: ServerConfig) async throws -> PlayQueue {
        guard let url = buildURL(server: server, endpoint: "getPlayQueue") else {
            throw SubsonicClientError.invalidURL
        }
        let data = try await fetchData(from: url)
        return try decodeSubsonic(data: data, key: "playQueue", as: PlayQueue.self)
    }

    /// `rating` is 1–5, or 0 to clear it.
    func setRating(server: ServerConfig, id: String, rating: Int) async throws {
        guard let url = buildURL(server: server, endpoint: "setRating",
                                 params: ["id": id, "rating": String(rating)]) else {
            throw SubsonicClientError.invalidURL
        }
        _ = try await fetchData(from: url)
    }

    /// `submission: false` only says what's playing now (the server's Now Playing, passed on
    /// to ListenBrainz or Last.fm); true counts the listen.
    /// `time`, when the listen happened: an offline play sent later keeps its own moment.
    func scrobble(server: ServerConfig, id: String, submission: Bool = true, time: Date? = nil) async throws {
        // Returns rather than throws: a failed scrobble is queued to be sent again, forever.
        guard !Song.isLocalId(id) else { return }
        var params = ["id": id, "submission": submission ? "true" : "false"]
        if let time { params["time"] = String(Int64(time.timeIntervalSince1970 * 1000)) }
        guard let url = buildURL(server: server, endpoint: "scrobble", params: params) else {
            throw SubsonicClientError.invalidURL
        }
        _ = try await fetchData(from: url)
    }

    func getTopSongs(server: ServerConfig, artistName: String, count: Int = 50) async throws -> [Song] {
        guard let url = buildURL(server: server, endpoint: "getTopSongs", params: [
            "artist": artistName, "count": String(count)
        ]) else { throw SubsonicClientError.invalidURL }
        let data = try await fetchData(from: url)
        let wrapper = try decodeSubsonic(data: data, key: "topSongs", as: TopSongsContainer.self)
        warm(songs: wrapper.song)
        return wrapper.song ?? []
    }

    func getSimilarSongs2(server: ServerConfig, id: String, count: Int = 20) async throws -> [Song] {
        guard let url = buildURL(server: server, endpoint: "getSimilarSongs2", params: [
            "id": id, "count": String(count)
        ]) else { throw SubsonicClientError.invalidURL }
        let data = try await fetchData(from: url)
        let wrapper = try decodeSubsonic(data: data, key: "similarSongs2", as: SimilarSongsContainer.self)
        warm(songs: wrapper.song)
        return wrapper.song ?? []
    }

    func getArtistInfo2(server: ServerConfig, id: String, count: Int = 15, includeNotPresent: Bool = false) async throws -> ArtistInfo2Container {
        guard let url = buildURL(server: server, endpoint: "getArtistInfo2", params: [
            "id": id, "count": String(count),
            "includeNotPresent": includeNotPresent ? "true" : "false"
        ]) else { throw SubsonicClientError.invalidURL }
        let data = try await fetchData(from: url)
        let info = try decodeSubsonic(data: data, key: "artistInfo2", as: ArtistInfo2Container.self)
        warm(artists: info.similarArtist?.map(\.coverArt))
        return info
    }

    func getAlbumInfo2(server: ServerConfig, id: String) async throws -> AlbumInfo {
        guard let url = buildURL(server: server, endpoint: "getAlbumInfo2", params: ["id": id])
        else { throw SubsonicClientError.invalidURL }
        let data = try await fetchData(from: url)
        return try decodeSubsonic(data: data, key: "albumInfo", as: AlbumInfo.self)
    }

    func getGenres(server: ServerConfig) async throws -> [GenreEntry] {
        guard let url = buildURL(server: server, endpoint: "getGenres") else {
            throw SubsonicClientError.invalidURL
        }
        let data = try await fetchData(from: url)
        let wrapper = try decodeSubsonic(data: data, key: "genres", as: GenresContainer.self)
        return wrapper.genre ?? []
    }

    func getSongsByGenre(server: ServerConfig, genre: String, count: Int = 20, offset: Int = 0) async throws -> [Song] {
        guard let url = buildURL(server: server, endpoint: "getSongsByGenre", params: [
            "genre": genre, "count": String(count), "offset": String(offset)
        ], musicFolderIds: AppSettings.shared.musicFolderIds(for: server.id)) else { throw SubsonicClientError.invalidURL }
        let data = try await fetchData(from: url)
        struct Container: Decodable { let song: [Song]? }
        let wrapper = try decodeSubsonic(data: data, key: "songsByGenre", as: Container.self)
        warm(songs: wrapper.song)
        return wrapper.song ?? []
    }

    func getLyrics(server: ServerConfig, artist: String, title: String) async throws -> String {
        guard let url = buildURL(server: server, endpoint: "getLyrics", params: [
            "artist": artist, "title": title
        ]) else { throw SubsonicClientError.invalidURL }
        let data = try await fetchData(from: url)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = json["subsonic-response"] as? [String: Any] else {
            AppLogger.shared.log("[Lyrics] getLyrics: invalid response structure")
            return ""
        }
        // Check for API error
        if let error = body["error"] as? [String: Any], let msg = error["message"] as? String {
            AppLogger.shared.log("[Lyrics] getLyrics API error: \(msg)")
            return ""
        }
        guard let lyrics = body["lyrics"] as? [String: Any],
              let value = lyrics["value"] as? String else {
            AppLogger.shared.log("[Lyrics] getLyrics: no lyrics value in response")
            return ""
        }
        return value
    }

    /// `enhanced=true` asks for OpenSubsonic `songLyrics` **v2**: word/syllable cues and
    /// vocal agents alongside the plain lines. Servers that only implement v1 ignore the
    /// parameter and answer exactly as before, so this is safe to send unconditionally.
    func getLyricsBySongId(server: ServerConfig, id: String) async throws -> [StructuredLyrics] {
        guard let url = buildURL(server: server, endpoint: "getLyricsBySongId", params: [
            "id": id,
            "enhanced": "true"
        ]) else { throw SubsonicClientError.invalidURL }
        let data = try await fetchData(from: url)
        let wrapper = try decodeSubsonic(data: data, key: "lyricsList", as: LyricsListContainer.self)
        return wrapper.structuredLyrics ?? []
    }

    func getSong(server: ServerConfig, id: String) async throws -> Song {
        guard let url = buildURL(server: server, endpoint: "getSong", params: ["id": id]) else {
            throw SubsonicClientError.invalidURL
        }
        let data = try await fetchData(from: url)
        return try decodeSubsonic(data: data, key: "song", as: Song.self)
    }

    // MARK: - Scan & Stats

    func getScanStatus(server: ServerConfig) async throws -> ScanStatus {
        guard let url = buildURL(server: server, endpoint: "getScanStatus") else {
            throw SubsonicClientError.invalidURL
        }
        let data = try await fetchData(from: url)
        var status = try decodeSubsonic(data: data, key: "scanStatus", as: ScanStatus.self)
        let answer = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["subsonic-response"] as? [String: Any]
        status.version = answer?["serverVersion"] as? String
        return status
    }

    func startScan(server: ServerConfig) async throws -> ScanStatus {
        guard let url = buildURL(server: server, endpoint: "startScan") else {
            throw SubsonicClientError.invalidURL
        }
        let data = try await fetchData(from: url)
        return try decodeSubsonic(data: data, key: "scanStatus", as: ScanStatus.self)
    }

    /// Album count saved per server in UserDefaults, so Home doesn't page through every
    /// album on each load.
    private func loadPersistedAlbumCount(server: ServerConfig) -> (Int, Date)? {
        let ids = AppSettings.shared.musicFolderIds(for: server.id)
        let folderId = ids.isEmpty ? "-1" : ids.sorted().map(String.init).joined(separator: ",")
        let key = "albumCount_\(server.id)_\(folderId)"
        let count = UserDefaults.standard.integer(forKey: key)
        let ts = UserDefaults.standard.double(forKey: key + "_ts")
        guard count > 0, ts > 0 else { return nil }
        return (count, Date(timeIntervalSince1970: ts))
    }

    private func persistAlbumCount(_ count: Int, server: ServerConfig) {
        let ids = AppSettings.shared.musicFolderIds(for: server.id)
        let folderId = ids.isEmpty ? "-1" : ids.sorted().map(String.init).joined(separator: ",")
        let key = "albumCount_\(server.id)_\(folderId)"
        UserDefaults.standard.set(count, forKey: key)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: key + "_ts")
    }

    func getAlbumCount(server: ServerConfig) async throws -> Int {
        // The saved count, per server (an in-memory one wasn't, and showed the last
        // server's count after a switch).
        if let (count, date) = loadPersistedAlbumCount(server: server),
           Date().timeIntervalSince(date) < 21600 {
            return count
        }
        // Binary search: find the highest offset that still returns data.
        // Each call fetches size=1, so bandwidth is minimal.
        var low = 0
        var high = 200_000
        // Quick sanity probe at 100
        let probe = try await getAlbumList2(server: server, type: "alphabeticalByName", size: 1, offset: 100)
        if probe.isEmpty {
            // Fewer than 100 albums — just count directly
            let all = try await getAlbumList2(server: server, type: "alphabeticalByName", size: 500, offset: 0)
            persistAlbumCount(all.count, server: server)
            return all.count
        }
        // Binary search with ~17 iterations max (log2(200000))
        while high - low > 1 {
            try Task.checkCancellation()
            let mid = (low + high) / 2
            let check = try await getAlbumList2(server: server, type: "alphabeticalByName", size: 1, offset: mid)
            if check.isEmpty {
                high = mid
            } else {
                low = mid
            }
        }
        // low is the last offset that returned data → count = low + 1
        let total = low + 1
        persistAlbumCount(total, server: server)
        return total
    }

    /// A full scan rereads every file, not only the changed ones: Navidrome's `fullScan`
    /// on startScan. Without it this was the quick scan under another name.
    func startFullScan(server: ServerConfig) async throws {
        guard let url = URL(string: "\(server.baseURL)/rest/startScan?fullScan=true&\(Self.authQuery(for: server))") else {
            throw SubsonicClientError.invalidURL
        }
        _ = try await fetchData(from: url)
    }

    func getMusicFolders(server: ServerConfig) async throws -> [MusicFolder] {
        let data = try await fetchMusicFolders(server: server)
        let wrapper = try decodeSubsonic(data: data, key: "musicFolders", as: MusicFoldersContainer.self)
        return wrapper.musicFolder ?? []
    }

    private func fetchMusicFolders(server: ServerConfig) async throws -> Data {
        guard let url = buildURL(server: server, endpoint: "getMusicFolders") else {
            throw SubsonicClientError.invalidURL
        }
        return try await fetchData(from: url)
    }

    /// `kept` gets what was read last, when there is some, before the server is asked.
    func getLibraryFolderContents(server: ServerConfig, folder: LibraryFolder? = nil, selectedMusicFolderIds: [Int],
                                  kept: (@MainActor @Sendable (LibraryFolderContents) -> Void)? = nil) async throws -> LibraryFolderContents {
        guard let folder else {
            return try await getLibraryFolderRoots(server: server, selectedIDs: selectedMusicFolderIds)
        }
        switch folder.id {
        case .source(let id, usesSongPaths: true):
            return try await getLibraryFolderTree(server: server, sourceID: id, kept: kept)
        case .source(let id, usesSongPaths: false):
            guard let url = buildURL(server: server, endpoint: "getIndexes", musicFolderIds: [id]) else {
                throw SubsonicClientError.invalidURL
            }
            let data = try await fetchData(from: url)
            let indexes = try decodeSubsonic(data: data, key: "indexes", as: FolderIndexes.self)
            let directories = (indexes.shortcut ?? []) + (indexes.index?.flatMap(\.artist) ?? [])
            return folderContents(directories: directories, children: indexes.child ?? [])
        case .directory(let id):
            guard let url = buildURL(server: server, endpoint: "getMusicDirectory", params: ["id": id]) else {
                throw SubsonicClientError.invalidURL
            }
            let data = try await fetchData(from: url)
            let directory = try decodeSubsonic(data: data, key: "directory", as: FolderDirectory.self)
            return folderContents(children: directory.child ?? [])
        case .path(let id, _):
            guard let contents = folder.cachedContents else { throw SubsonicClientError.decodingError }
            // Opened while the library is still being read: it may hold more than it shows.
            guard let read = folderReads[folderKey(server, id)] else { return contents }
            await kept?(contents)
            return (try? await read.whole.value)?.folder(folder.id) ?? contents
        }
    }

    private func getLibraryFolderRoots(server: ServerConfig, selectedIDs: [Int]) async throws -> LibraryFolderContents {
        let data = try await fetchMusicFolders(server: server)
        let wrapper = try decodeSubsonic(data: data, key: "musicFolders", as: MusicFoldersContainer.self)
        let envelope = try? JSONDecoder().decode(SubsonicResponse<EmptyContent>.self, from: data)
        let usesSongPaths = envelope?.subsonicResponse.type?.lowercased() == "navidrome"
        let selected = Set(selectedIDs)
        let folders = (wrapper.musicFolder ?? [])
            .filter { selected.isEmpty || selected.contains($0.id) }
            .map { LibraryFolder(id: .source($0.id, usesSongPaths: usesSongPaths),
                                 name: $0.name ?? String(localized: "Music Folder")) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return LibraryFolderContents(folders: folders, songs: [])
    }

    /// A library's folders are drawn from every song it holds: what was read last is shown at
    /// once, and the songs are only read again when the server has scanned since.
    private var folderTree: (key: String, stamp: String?, contents: LibraryFolderContents)?
    private var folderReads: [String: (whole: Task<LibraryFolderContents, Error>, first: FirstFolders)] = [:]

    private func folderKey(_ server: ServerConfig, _ sourceID: Int) -> String {
        "folders|\(server.url)|\(server.username)|\(sourceID)"
    }

    private func getLibraryFolderTree(server: ServerConfig, sourceID: Int,
                                      kept show: (@MainActor @Sendable (LibraryFolderContents) -> Void)?) async throws -> LibraryFolderContents {
        let key = folderKey(server, sourceID)
        if folderTree?.key != key {
            let read = await Task.detached { () -> (stamp: String?, contents: LibraryFolderContents)? in
                guard let kept = KeptFolderSongs.read(from: LibraryIndex.file(for: key)),
                      let contents = try? LibraryFolderTree.contents(of: kept.songs, sourceID: sourceID) else { return nil }
                return (kept.stamp, contents)
            }.value
            if let read { folderTree = (key, read.stamp, read.contents) }
        }
        let kept = folderTree?.key == key ? folderTree : nil
        if let kept { await show?(kept.contents) }

        let status = try? await getScanStatus(server: server)
        // While it scans, what is kept stays: the next opening reads the result.
        if let kept, status?.scanning == true { return kept.contents }
        let stamp = status.flatMap { $0.scanning ? nil : "\($0.version ?? "")|\($0.lastScan ?? "")|\($0.count ?? 0)" }
        if let kept, let stamp, stamp == kept.stamp { return kept.contents }

        // Its own task: leaving the page before the end doesn't throw away what was read.
        let read = folderReads[key] ?? {
            let first = FirstFolders(sourceID: sourceID)
            return (Task { try await readFolderTree(server: server, sourceID: sourceID, key: key, stamp: stamp, first: first) }, first)
        }()
        folderReads[key] = read
        // Nothing kept: what comes is shown as it comes.
        if kept == nil, let show { await read.first.watched(by: show) }
        defer { folderReads[key] = nil }
        do {
            return try await read.whole.value
        } catch {
            if let kept { return kept.contents }
            throw error
        }
    }

    /// Where each file really is, from Navidrome's own API: its Subsonic one only says so with
    /// "Report Real Path" on for this player (#99). Nil elsewhere, or when signed in with an API key.
    /// Unsorted, they come in the order search3 sends the songs in, and meet them as both arrive.
    private func realPaths(server: ServerConfig, sourceID: Int, first: FirstFolders) async -> [String: String]? {
        guard let token = await PlaylistCovers.token(server: server) else { return nil }
        let session = self.session
        let songs = try? await LibraryIndex.pages(soFar: { await first.came($0) }) { offset -> [NavidromeSongPath] in
            guard let url = URL(string: "\(server.baseURL)/api/song?library_id=\(sourceID)&_start=\(offset)&_end=\(offset + LibraryIndex.pageSize)") else {
                throw SubsonicClientError.serverError
            }
            let request = PlaylistCovers.authorized(ServerHeaders.request(url), token: token)
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SubsonicClientError.serverError }
            return try JSONDecoder().decode([NavidromeSongPath].self, from: data)
        }
        guard let songs, !songs.isEmpty else { return nil }
        return Dictionary(songs.map { ($0.id, $0.full) }, uniquingKeysWith: { first, _ in first })
    }

    /// The lyrics written in these songs' files, from the same API: its Subsonic one only gives
    /// them a song at a time. Nil when the server can't be asked.
    func words(of ids: [String], server: ServerConfig, token: String) async -> [String: String]? {
        struct Found: Decodable { let id: String; let lyrics: String? }
        struct Lyrics: Decodable { struct Line: Decodable { let value: String }; let line: [Line]? }
        guard var parts = URLComponents(string: server.baseURL + "/api/song") else { return nil }
        parts.queryItems = ids.map { URLQueryItem(name: "id", value: $0) }
        guard let url = parts.url,
              let (data, response) = try? await session.data(for: PlaylistCovers.authorized(ServerHeaders.request(url), token: token)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let songs = try? JSONDecoder().decode([Found].self, from: data) else { return nil }
        return songs.reduce(into: [:]) { words, song in
            guard let lyrics = song.lyrics,
                  let first = try? JSONDecoder().decode([Lyrics].self, from: Data(lyrics.utf8)).first else { return }
            words[song.id] = (first.line ?? []).map(\.value).joined(separator: "\n")
        }
    }

    /// Every song with the path of its file. Apart from `readFolderTree`, so that the two lists it
    /// is made from are gone when the tree is built.
    private func folderSongs(server: ServerConfig, sourceID: Int, first: FirstFolders) async throws -> [Song] {
        let sample = try await search3(server: server, query: "", artistCount: 0, albumCount: 0,
                                       songCount: 1, musicFolderIds: [sourceID]).song ?? []
        // Both at once: one after the other, a large library took twice as long.
        async let real = LibraryFolderTree.hasRealPaths(sample) ? nil : realPaths(server: server, sourceID: sourceID, first: first)
        let found = try await LibraryIndex.pages(soFar: { await first.came($0) }) { offset in
            try await self.search3(server: server, query: "", artistCount: 0, albumCount: 0,
                                   songCount: LibraryIndex.pageSize, songOffset: offset, musicFolderIds: [sourceID]).song ?? []
        }
        guard let paths = await real else { return found }
        return found.compactMap { $0.placed(at: paths[$0.id]) }
    }

    private func readFolderTree(server: ServerConfig, sourceID: Int, key: String, stamp: String?,
                                first: FirstFolders) async throws -> LibraryFolderContents {
        let songs = try await folderSongs(server: server, sourceID: sourceID, first: first)
        let contents = try await Task.detached {
            let contents = try LibraryFolderTree.contents(of: songs, sourceID: sourceID)
            try? KeptFolderSongs.write(songs, stamp: stamp, to: LibraryIndex.file(for: key))
            return contents
        }.value
        folderTree = (key, stamp, contents)
        return contents
    }

    private func folderContents(directories: [IndexedFolder] = [], children: [Song]) -> LibraryFolderContents {
        let entries = directories + children.filter { $0.isDir == true }.map { IndexedFolder(id: $0.id, name: $0.title, created: $0.created) }
        var seen = Set<String>()
        let folders = entries.filter { seen.insert($0.id).inserted }
            .map { LibraryFolder(id: .directory($0.id), name: $0.name, added: $0.created) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let songs = children.filter { $0.isDir != true && seen.insert($0.id).inserted }
        return LibraryFolderContents(folders: folders, songs: songs)
    }

    private struct IndexedFolder: Decodable {
        let id: String
        let name: String
        var created: String? = nil
    }

    private struct FolderIndexes: Decodable {
        struct Index: Decodable {
            let artist: [IndexedFolder]

            private enum CodingKeys: CodingKey { case artist }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                do {
                    artist = try container.decodeIfPresent([IndexedFolder].self, forKey: .artist) ?? []
                } catch DecodingError.typeMismatch {
                    artist = [try container.decode(IndexedFolder.self, forKey: .artist)]
                }
            }
        }
        let shortcut: [IndexedFolder]?
        let index: [Index]?
        let child: [Song]?
    }

    private struct FolderDirectory: Decodable {
        let child: [Song]?
    }

    func updatePlaylist(server: ServerConfig, id: String, name: String? = nil, comment: String? = nil, isPublic: Bool? = nil) async throws {
        var params: [String: String] = ["playlistId": id]
        if let n = name { params["name"] = n }
        if let c = comment { params["comment"] = c }
        if let p = isPublic { params["public"] = p ? "true" : "false" }
        guard let url = buildURL(server: server, endpoint: "updatePlaylist", params: params) else {
            throw SubsonicClientError.invalidURL
        }
        _ = try await fetchData(from: url)
    }

    func addSongToPlaylist(server: ServerConfig, playlistId: String, songId: String) async throws {
        try await addSongsToPlaylist(server: server, playlistId: playlistId, songIds: [songId])
    }

    /// All in one request, so a retry never adds the first ones twice.
    func addSongsToPlaylist(server: ServerConfig, playlistId: String, songIds: [String]) async throws {
        guard var components = buildURL(server: server, endpoint: "updatePlaylist", params: ["playlistId": playlistId])
            .flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) else {
            throw SubsonicClientError.invalidURL
        }
        var items = components.queryItems ?? []
        items += songIds.filter { !Song.isLocalId($0) }.map { URLQueryItem(name: "songIdToAdd", value: $0) }
        components.queryItems = items
        guard let url = components.url else { throw SubsonicClientError.invalidURL }
        _ = try await fetchData(from: url)
    }

    func removeSongFromPlaylist(server: ServerConfig, playlistId: String, songIndex: Int) async throws {
        try await removeSongsFromPlaylist(server: server, playlistId: playlistId, songIndexes: [songIndex])
    }

    /// Indexes are positions in the playlist before any of them goes, all in one request.
    func removeSongsFromPlaylist(server: ServerConfig, playlistId: String, songIndexes: [Int]) async throws {
        guard var components = buildURL(server: server, endpoint: "updatePlaylist", params: ["playlistId": playlistId])
            .flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) else {
            throw SubsonicClientError.invalidURL
        }
        var items = components.queryItems ?? []
        items += songIndexes.map { URLQueryItem(name: "songIndexToRemove", value: String($0)) }
        components.queryItems = items
        guard let url = components.url else { throw SubsonicClientError.invalidURL }
        _ = try await fetchData(from: url)
    }

    func deletePlaylist(server: ServerConfig, id: String) async throws {
        guard let url = buildURL(server: server, endpoint: "deletePlaylist", params: ["id": id]) else {
            throw SubsonicClientError.invalidURL
        }
        _ = try await fetchData(from: url)
    }

    // MARK: - Helpers

    private func fetchData(from url: URL) async throws -> Data {
        let endpoint = url.path.components(separatedBy: "/rest/").last?.components(separatedBy: "?").first ?? url.path
        AppLogger.shared.log("🌐 API → \(endpoint)")
        do {
            let (data, response) = try await session.data(for: ServerHeaders.request(url))
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? -1
                AppLogger.shared.log("❌ API \(endpoint) HTTP \(code)")
                throw SubsonicClientError.serverError
            }
            AppLogger.shared.log("✅ API \(endpoint) → \(data.count) bytes")
            return data
        } catch let error as SubsonicClientError {
            throw error
        } catch {
            AppLogger.shared.log("❌ API \(endpoint) error: \(error.localizedDescription)")
            throw error
        }
    }

    private func decodeSubsonic<T: Decodable>(data: Data, key: String, as type: T.Type) throws -> T {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let responseBody = json["subsonic-response"] as? [String: Any] else {
            AppLogger.shared.log("❌ Decode \(key): invalid response structure")
            throw SubsonicClientError.decodingError
        }

        if let error = responseBody["error"] as? [String: Any],
           let message = error["message"] as? String {
            AppLogger.shared.log("❌ API error for \(key): \(message)")
            throw SubsonicClientError.apiError(message)
        }

        guard let content = responseBody[key] else {
            AppLogger.shared.log("❌ Decode \(key): key not found in response")
            throw SubsonicClientError.decodingError
        }

        let contentData = try JSONSerialization.data(withJSONObject: content)
        return try JSONDecoder().decode(T.self, from: contentData)
    }
}

enum StarType {
    case song, album, artist
}

enum SubsonicClientError: LocalizedError {
    case invalidURL
    case serverError
    case decodingError
    case apiError(String)
    case notMusicServer

    var errorDescription: String? {
        switch self {
        case .invalidURL: return String(localized: "Invalid server URL")
        case .serverError: return String(localized: "Server returned an error")
        case .decodingError: return String(localized: "Failed to decode response")
        case .apiError(let msg): return msg
        case .notMusicServer:
            return String(localized: "The server answered, but not as a music server. Check the address and port, and whether it only accepts https://.")
        }
    }
}

struct EmptyContent: Decodable {}

// MARK: - Media URLs

/// The URLs for a song's audio and a cover's image. They lived at the bottom of
/// `ImageLoader.swift`, which is why looking for where a stream URL is built led to the
/// image cache; they are API calls, and belong with the rest of the client.
extension SubsonicClient {
    nonisolated func coverArtURL(server: ServerConfig, id: String, size: Int = 300) -> URL? {
        // A song from outside the server — a release's preview — names its cover by address.
        if id.hasPrefix("https://") { return URL(string: RadarCatalog.fitted(id, size: size)) }
        // An imported song's cover is only ever the one saved from its file.
        if Song.isLocalId(id) { return nil }
        let urlString = "\(server.baseURL)/rest/getCoverArt?\(SubsonicClient.authQuery(for: server))&id=\(id)&size=\(size)"
        return URL(string: urlString)
    }

    /// Formats AVFoundation can't play, which only reach the phone converted by the server.
    nonisolated static let unplayableSuffixes: Set<String> = ["ogg", "opus", "wma", "ape", "wv", "tta", "mpc", "dsf", "dff"]

    nonisolated func streamURL(server: ServerConfig, id: String, maxBitRate: Int? = nil, songSuffix: String? = nil, songContentType: String? = nil) -> URL? {
        // An imported song plays from its file or not at all.
        if Song.isLocalId(id) { return nil }
        var urlString = "\(server.baseURL)/rest/stream?\(SubsonicClient.authQuery(for: server))&id=\(id)"

        let suffix = songSuffix?.lowercased() ?? ""
        let contentType = songContentType?.lowercased() ?? ""
        let quality = AppSettings.shared.effectiveStreamingQuality

        let lossySuffixes: Set<String> = ["mp3", "m4a", "aac", "mp4", "m4b", "opus", "ogg"]
        let lossyContentTypes = ["audio/mpeg", "audio/mp3", "audio/mp4", "audio/x-m4a", "audio/aac", "audio/opus", "audio/ogg"]

        var isLossy = false
        if !suffix.isEmpty {
            isLossy = lossySuffixes.contains(suffix)
        } else if !contentType.isEmpty {
            isLossy = lossyContentTypes.contains { contentType.contains($0) }
        }

        AppLogger.shared.log("🎚 streamURL id=\(id) suffix=\(suffix.isEmpty ? "n/a" : suffix) isLossy=\(isLossy) quality=\(quality.rawValue)")

        if Self.unplayableSuffixes.contains(suffix) {
            // iOS can't decode the file at all, so the server converts it at every quality,
            // Lossless included — sent raw, a WMA or an APE was a song that never started.
            let br = quality.bitRate ?? 320
            urlString += "&format=\(TranscodeFormat.current.rawValue)&maxBitRate=\(br)&estimateContentLength=true"
        } else if isLossy {
            // mp3, m4a, aac — never downsample
        } else {
            // Lossless file (FLAC, ALAC, etc.)
            if quality == .lossless {
                // Stream original — format=raw avoids server's default OGG transcoding
                urlString += "&format=raw"
            } else {
                // Transcode at the selected quality, to MP3 or AAC
                let br = quality.bitRate ?? 320
                urlString += "&format=\(TranscodeFormat.current.rawValue)&maxBitRate=\(br)&estimateContentLength=true"
            }
        }

        return URL(string: urlString)
    }

    nonisolated func downloadURL(server: ServerConfig, id: String) -> URL? {
        if Song.isLocalId(id) { return nil }
        let urlString = "\(server.baseURL)/rest/download?\(SubsonicClient.authQuery(for: server))&id=\(id)&format=raw"
        return URL(string: urlString)
    }
}

/// Each playlist's author as last heard from the server, kept on the phone: a playlist page
/// opens from a saved copy that has none, and the name came in seconds later.
enum PlaylistOwners {
    private static let key = "aura_playlist_owners"

    static func owner(of id: String) -> String? {
        (UserDefaults.standard.dictionary(forKey: key) as? [String: String])?[id]
    }

    static func remember(_ owners: [(String, String?)]) {
        var all = (UserDefaults.standard.dictionary(forKey: key) as? [String: String]) ?? [:]
        let before = all
        for case let (id, owner?) in owners { all[id] = owner }
        if all != before { UserDefaults.standard.set(all, forKey: key) }
    }
}

extension Notification.Name {
    /// Posted on the main actor with the id of a song, album or artist that is no longer a
    /// favourite.
    static let unstarred = Notification.Name("unstarred")
    /// Posted on the main actor when a playlist's picture is set or removed: the lists keyed
    /// on its old `changed` token kept drawing the old one.
    static let playlistCoverChanged = Notification.Name("playlistCoverChanged")
}
