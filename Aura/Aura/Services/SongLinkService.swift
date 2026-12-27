import Foundation
import CryptoKit

/// Resolves streaming-platform links for a song, with caching so the links are
/// ready by the time the user opens the share sheet.
///
/// This used to resolve every platform in one call through the odesli.co
/// (song.link) API. That API now rejects unauthenticated callers with
/// `401 PUBLIC_API_ACCESS_DEPRECATED`, so we resolve what we can from the free,
/// key-less search APIs instead:
///   - iTunes Search → a real Apple Music link, plus the track id
///   - Deezer Search → a real Deezer link, plus the track id
///   - song.link/i/<id> (or /d/<id>) → a real universal link, built from either id
///
/// Spotify, YouTube Music and Yandex have no key-less lookup, so they keep a
/// search-URL fallback — a search that lands on the right song beats a dead link.
@Observable
final class SongLinkService {
    static let shared = SongLinkService()

    /// A resolved destination. `isSearch` marks the key-less fallbacks (Spotify,
    /// YouTube Music, Yandex) so the share sheet can label them honestly instead of
    /// passing a search page off as a direct link.
    struct PlatformLink {
        let url: String
        let isSearch: Bool
        /// A platform-native URI that opens its app straight to this destination.
        /// Universal links to *search* pages are unreliable — Spotify's app swallows
        /// `open.spotify.com/search/…` and lands on "recent searches" instead of the
        /// query. `nil` when the plain URL already behaves.
        var appURL: String? = nil
    }

    struct SongLinks {
        /// song.link universal URL. `nil` when neither catalogue matched, so the
        /// share sheet shows "Not available" instead of a bare, useless domain.
        let pageUrl: String?
        let spotify: PlatformLink?
        let appleMusic: PlatformLink?
        let youtubeMusic: PlatformLink?
        let deezer: PlatformLink?
        let yandex: PlatformLink?
    }

    private let session: URLSession

    /// The session used in production. Kept as a factory so tests can build the
    /// service with a stubbed session and exercise the catalogue paths offline,
    /// while `shared` keeps exactly the behaviour it had.
    static func defaultSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        return URLSession(configuration: config)
    }

    /// The song's own Spotify id, when it can be found. Handed in so tests never reach Spotify.
    private let spotifyTrack: (_ title: String, _ artist: String) async -> String?

    init(session: URLSession = SongLinkService.defaultSession(),
         spotifyTrack: ((String, String) async -> String?)? = nil) {
        self.session = session
        self.spotifyTrack = spotifyTrack ?? { title, artist in
            #if APPSTORE_BUILD
            nil
            #else
            // The sideloaded build finds the song itself on Spotify, the way the web player does.
            await SpotifyWebSearch.shared.trackId(title: title, artist: artist)
            #endif
        }
    }

    /// Cache: songKey → SongLinks
    private(set) var cache: [String: SongLinks] = [:]
    private(set) var loadingKey: String?
    private var currentTask: Task<Void, Never>?

    // MARK: - API response shapes

    private struct ITunesSearchResponse: Decodable {
        let resultCount: Int
        let results: [ITunesTrack]
    }

    private struct ITunesTrack: Decodable {
        let trackId: Int?
        let trackViewUrl: String?
        let trackName: String?
        let artistName: String?
    }

    private struct DeezerSearchResponse: Decodable {
        let data: [DeezerTrack]?
    }

    private struct DeezerTrack: Decodable {
        let id: Int
        let title: String?
        let link: String?
        let artist: DeezerArtist?
    }

    private struct DeezerArtist: Decodable {
        let name: String?
    }

    /// A verified catalogue hit: the shareable URL plus the id used to build the
    /// song.link universal URL.
    private struct CatalogueMatch {
        let url: String
        let trackId: Int
    }

    // MARK: - Cache

    private func cacheKey(title: String, artist: String) -> String {
        "\(title.lowercased())|\(artist.lowercased())"
    }

    /// Pre-fetch links in the background. Call this when a song starts playing.
    func preloadLinks(title: String, artist: String) {
        let key = cacheKey(title: title, artist: artist)
        if cache[key] != nil || loadingKey == key { return }

        currentTask?.cancel()
        loadingKey = key
        currentTask = Task { [weak self] in
            let links = await self?.fetchLinksInternal(title: title, artist: artist)
            if !Task.isCancelled {
                await MainActor.run {
                    if let links {
                        self?.cache[key] = links
                    }
                    self?.loadingKey = nil
                }
            }
        }
    }

    /// Get cached links (instant) or fetch if not cached.
    func fetchLinks(title: String, artist: String) async -> SongLinks? {
        let key = cacheKey(title: title, artist: artist)
        if let cached = cache[key] { return cached }

        let links = await fetchLinksInternal(title: title, artist: artist)
        if let links {
            await MainActor.run { cache[key] = links }
        }
        return links
    }

    /// Clear old entries, keeping only the most recent.
    func trimCache(keeping title: String, artist: String) {
        let keepKey = cacheKey(title: title, artist: artist)
        if cache.count > 10 {
            let toRemove = cache.keys.filter { $0 != keepKey }.prefix(cache.count - 5)
            for k in toRemove { cache.removeValue(forKey: k) }
        }
    }

    // MARK: - Resolution

    private func fetchLinksInternal(title: String, artist: String) async -> SongLinks? {
        let country = Locale.current.region?.identifier ?? "US"

        // Both catalogue searches are independent and key-less — run them together.
        async let itunesSearch = searchITunes(title: title, artist: artist, country: country)
        async let deezerSearch = searchDeezer(title: title, artist: artist)
        let (itunes, deezer) = await (itunesSearch, deezerSearch)

        // The universal link is built from whichever track id we found; song.link's
        // own page then resolves the remaining platforms.
        let pageUrl: String?
        if let itunes {
            pageUrl = "https://song.link/i/\(itunes.trackId)"
        } else if let deezer {
            pageUrl = "https://song.link/d/\(deezer.trackId)"
        } else {
            pageUrl = nil
            AppLogger.shared.log("SongLink: no catalogue match for '\(title)' by '\(artist)' — search links only")
        }

        let spotifyId = await spotifyTrack(title, artist)
        return SongLinks(
            pageUrl: pageUrl,
            spotify: spotifyId.map {
                PlatformLink(url: "https://open.spotify.com/track/\($0)", isSearch: false, appURL: "spotify:track:\($0)")
            } ?? PlatformLink(
                url: SongQuery.spotifySearchUrl(title: title, artist: artist),
                isSearch: true,
                appURL: SongQuery.spotifyAppSearchUrl(title: title, artist: artist)
            ),
            appleMusic: itunes.map { PlatformLink(url: $0.url, isSearch: false) },
            youtubeMusic: PlatformLink(url: SongQuery.youtubeMusicSearchUrl(title: title, artist: artist), isSearch: true),
            deezer: deezer.map { PlatformLink(url: $0.url, isSearch: false) },
            yandex: PlatformLink(url: SongQuery.yandexSearchUrl(title: title, artist: artist), isSearch: true)
        )
    }

    // MARK: - iTunes catalogue

    private func searchITunes(title: String, artist: String, country: String) async -> CatalogueMatch? {
        // Search with the LEAD artist + cleaned title — the full multi-artist credit
        // string ("A • B • C") rarely matches Apple's catalogue.
        let searchQuery = "\(SongQuery.primaryArtist(artist)) \(SongQuery.cleanTitle(title))"
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: searchQuery),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "country", value: country),
            URLQueryItem(name: "limit", value: "10")
        ]
        guard let url = components.url else { return nil }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                AppLogger.shared.log("SongLink: iTunes HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
                return nil
            }

            let decoded = try JSONDecoder().decode(ITunesSearchResponse.self, from: data)
            // Only consider artist-matching results, then pick the closest title
            // (original over remix). An unverified first hit is worse than no link.
            let target = SongQuery.cleanTitle(title)
            // A score of 0 means the title does not correspond at all. Without this
            // filter `max` still returns something, and the sheet presents it as a
            // resolved link — the exact "real but wrong" outcome we must avoid.
            let scored = decoded.results
                .filter { SongQuery.artistMatches($0.artistName, query: artist) }
                .map { (track: $0, score: SongQuery.titleScore($0.trackName, target: target)) }
                .filter { $0.score > 0 }
            let best = scored.max { a, b in
                // Ties are routine (a single and its album share a title) and
                // `max` keeps the first, i.e. whatever order the API replied in.
                a.score != b.score
                    ? a.score < b.score
                    : (!SongQuery.isExactArtist(a.track.artistName, query: artist)
                       && SongQuery.isExactArtist(b.track.artistName, query: artist))
            }

            guard let track = best?.track, let trackId = track.trackId, let viewUrl = track.trackViewUrl else {
                AppLogger.shared.log("SongLink: no iTunes match for '\(searchQuery)'")
                return nil
            }

            AppLogger.shared.log("SongLink: iTunes match '\(track.trackName ?? "?")' by \(track.artistName ?? "?") (id \(trackId))")
            return CatalogueMatch(url: SongQuery.cleanStoreUrl(viewUrl), trackId: trackId)
        } catch {
            AppLogger.shared.log("SongLink: iTunes search failed: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Deezer catalogue

    private func searchDeezer(title: String, artist: String) async -> CatalogueMatch? {
        // Deezer's search API is free and key-less. Plain words, lead artist and cleaned
        // title: its structured artist:"…" track:"…" query returns nothing for songs it
        // has (Catching Flies' "Tides"). The checks below pick the right result.
        var components = URLComponents(string: "https://api.deezer.com/search")!
        components.queryItems = [
            URLQueryItem(name: "q", value: "\(SongQuery.primaryArtist(artist)) \(SongQuery.cleanTitle(title))"),
            URLQueryItem(name: "limit", value: "10")
        ]
        guard let url = components.url else { return nil }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                AppLogger.shared.log("SongLink: Deezer HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
                return nil
            }

            let decoded = try JSONDecoder().decode(DeezerSearchResponse.self, from: data)
            // Same verification as the iTunes path: a plain search returns loose matches,
            // and a wrong link is worse than a search link.
            let target = SongQuery.cleanTitle(title)
            let scored = (decoded.data ?? [])
                .filter { SongQuery.artistMatches($0.artist?.name, query: artist) }
                .map { (track: $0, score: SongQuery.titleScore($0.title, target: target)) }
                .filter { $0.score > 0 }
            let best = scored.max { a, b in
                a.score != b.score
                    ? a.score < b.score
                    : (!SongQuery.isExactArtist(a.track.artist?.name, query: artist)
                       && SongQuery.isExactArtist(b.track.artist?.name, query: artist))
            }

            guard let track = best?.track, let link = track.link else {
                AppLogger.shared.log("SongLink: no Deezer match for '\(title)' by '\(artist)'")
                return nil
            }

            AppLogger.shared.log("SongLink: Deezer match '\(track.title ?? "?")' by \(track.artist?.name ?? "?") (id \(track.id))")
            return CatalogueMatch(url: link, trackId: track.id)
        } catch {
            AppLogger.shared.log("SongLink: Deezer search failed: \(error.localizedDescription)")
            return nil
        }
    }
}

// MARK: - A pasted link, back to a title and an artist

/// What a link from another service plays: a title and an artist to search for. Deezer and
/// Apple Music through their key-less lookups, YouTube through oEmbed, anything else
/// (Spotify, SoundCloud, song.link…) from the page's own og: tags.
enum PastedLink {
    struct Track: Equatable { let title: String; let artist: String }

    /// The link a whole query is, if it is one.
    static func url(in query: String) -> URL? {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.contains(" "), text.hasPrefix("http"),
              let url = URL(string: text), url.host != nil else { return nil }
        return url
    }

    static func identify(_ url: URL) async -> Track? {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        // Short links (link.deezer.com, spotify.link…) land on the real page first.
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return nil }
        let final = response.url ?? url
        let host = final.host ?? ""
        if host.hasSuffix("deezer.com"), let id = id(after: "track", in: final) {
            let track = await json("https://api.deezer.com/track/\(id)") { obj in
                (obj["title"] as? String, (obj["artist"] as? [String: Any])?["name"] as? String)
            }
            // Without an answer, the page's own title is read below.
            if let track { return track }
        }
        if host.hasSuffix("music.apple.com") {
            let comps = URLComponents(url: final, resolvingAgainstBaseURL: false)
            if let id = comps?.queryItems?.first(where: { $0.name == "i" })?.value ?? (final.path.contains("/song/") && Int(final.lastPathComponent) != nil ? final.lastPathComponent : nil) {
                return await json("https://itunes.apple.com/lookup?id=\(id)") { obj in
                    let first = (obj["results"] as? [[String: Any]])?.first
                    return (first?["trackName"] as? String, first?["artistName"] as? String)
                }
            }
        }
        if host.contains("youtube.com") || host.contains("youtu.be"),
           let encoded = url.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) {
            return await json("https://www.youtube.com/oembed?format=json&url=\(encoded)") { obj in
                let artist = (obj["author_name"] as? String)?.replacingOccurrences(of: " - Topic", with: "") ?? ""
                var title = obj["title"] as? String ?? ""
                if title.hasPrefix(artist + " - ") { title.removeFirst(artist.count + 3) }
                // "(Official Video) [4K]" and the like are the video's, not the song's.
                title = title.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
                return (title.trimmingCharacters(in: .whitespaces), artist)
            }
        }
        guard let html = String(data: data, encoding: .utf8),
              let title = meta("og:title", in: html), !title.isEmpty else { return nil }
        // Spotify: "Artist · Album · Song · 1987".
        let artist = meta("og:description", in: html)?.components(separatedBy: " · ").first ?? ""
        return Track(title: title, artist: artist.count < 80 ? artist : "")
    }

    /// The path component after `marker` ("/track/123" → "123").
    private static func id(after marker: String, in url: URL) -> String? {
        let parts = url.pathComponents
        guard let i = parts.lastIndex(of: marker), i + 1 < parts.count else { return nil }
        return parts[i + 1]
    }

    private static func json(_ address: String, _ read: ([String: Any]) -> (String?, String?)) async -> Track? {
        guard let url = URL(string: address),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let (title, artist) = read(obj)
        guard let title, !title.isEmpty else { return nil }
        return Track(title: title, artist: artist ?? "")
    }

    private static func meta(_ property: String, in html: String) -> String? {
        guard let start = html.range(of: "property=\"\(property)\" content=\""),
              let end = html[start.upperBound...].firstIndex(of: "\"") else { return nil }
        return String(html[start.upperBound..<end])
            .replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
    }
}

#if !APPSTORE_BUILD

/// Spotify's own search, as its web player runs it, for the sideloaded build only: an
/// anonymous web-player token (the TOTP secret is read from the player's script), a client
/// token, then the player's persisted search query. Not Spotify's public API, which needs
/// a key, so it may break when Spotify changes its player; the share sheet then falls back
/// to opening a search in the Spotify app.
actor SpotifyWebSearch {
    static let shared = SpotifyWebSearch()

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"]
        return URLSession(configuration: config)
    }()
    private var access: (token: String, clientToken: String, version: String, expires: Date)?
    private var found: [String: String] = [:]
    /// The player's search query, when its script doesn't name a newer one.
    private static let searchHash = "db61238974d27839a136c9dc02bfdbe3fab7635f21cf85976ebff9a1ee281345"
    private var hash = searchHash

    /// The Spotify track id of this song, or nil.
    func trackId(title: String, artist: String) async -> String? {
        let key = "\(title)|\(artist)"
        if let id = found[key] { return id }
        do {
            let id = try await search(title: title, artist: artist)
            if let id { found[key] = id }
            return id
        } catch {
            AppLogger.shared.log("Spotify web search failed: \(error.localizedDescription)")
            access = nil
            return nil
        }
    }

    private func search(title: String, artist: String) async throws -> String? {
        let auth = try await credentials()
        let wantedTitle = SongQuery.cleanTitle(title).lowercased()
        let lead = SongQuery.primaryArtist(artist).lowercased()
        let variables: [String: Any] = [
            "searchTerm": "\(SongQuery.cleanTitle(title)) \(SongQuery.primaryArtist(artist))",
            "offset": 0, "limit": 10, "numberOfTopResults": 5,
            "includeAudiobooks": false, "includeArtistHasConcertsField": false,
            "includePreReleases": false, "includeAlbumPreReleases": false,
            "includeAuthors": false, "includeEpisodeContentRatingsV2": false,
            "isPrefix": NSNull(), "sectionFilters": ["GENERIC"]
        ]
        let body: [String: Any] = [
            "variables": variables, "operationName": "searchDesktop",
            "extensions": ["persistedQuery": ["version": 1, "sha256Hash": hash]]
        ]
        var request = URLRequest(url: URL(string: "https://api-partner.spotify.com/pathfinder/v2/query")!)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("Bearer \(auth.token)", forHTTPHeaderField: "Authorization")
        request.setValue(auth.clientToken, forHTTPHeaderField: "client-token")
        request.setValue("WebPlayer", forHTTPHeaderField: "app-platform")
        request.setValue(auth.version, forHTTPHeaderField: "spotify-app-version")
        request.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        let (data, _) = try await session.data(for: request)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let items = ((((json?["data"] as? [String: Any])?["searchV2"] as? [String: Any])?["tracksV2"] as? [String: Any])?["items"] as? [[String: Any]]) ?? []
        let tracks: [(id: String, name: String, artists: [String])] = items.compactMap { item in
            guard let d = (item["item"] as? [String: Any])?["data"] as? [String: Any],
                  let uri = d["uri"] as? String, let name = d["name"] as? String else { return nil }
            let artists = (((d["artists"] as? [String: Any])?["items"] as? [[String: Any]]) ?? [])
                .compactMap { ($0["profile"] as? [String: Any])?["name"] as? String }.map { $0.lowercased() }
            return (String(uri.split(separator: ":").last ?? ""), name, artists)
        }
        // The same song by the same artist: the title as it is, then any version of it.
        let byArtist = tracks.filter { $0.artists.contains(where: { $0 == lead || $0.contains(lead) || lead.contains($0) }) }
        let exact = byArtist.first { SongQuery.cleanTitle($0.name).lowercased() == wantedTitle }
        let close = byArtist.first { SongQuery.cleanTitle($0.name).lowercased().hasPrefix(wantedTitle) }
        return (exact ?? close)?.id
    }

    // MARK: Tokens

    private func credentials() async throws -> (token: String, clientToken: String, version: String, expires: Date) {
        if let access, access.expires > Date().addingTimeInterval(60) { return access }
        let home = try await text("https://open.spotify.com/")
        guard let scriptURL = home.firstMatch(of: /https:\/\/open\.spotifycdn\.com\/cdn\/build\/web-player\/web-player\.[0-9a-f]+\.js/) else {
            throw URLError(.cannotParseResponse)
        }
        let script = try await text(String(scriptURL.0))
        // The newest of the secrets the script carries.
        let secrets = script.matches(of: /secret\s*:\s*["']([^"']+)["']\s*,?\s*version\s*:\s*(\d+)/)
            .compactMap { m -> (String, Int)? in Int(m.2).map { (String(m.1), $0) } }
        guard let (secret, version) = secrets.max(by: { $0.1 < $1.1 }) else { throw URLError(.cannotParseResponse) }
        if let named = script.firstMatch(of: /"searchDesktop",\s*"query",\s*"([0-9a-f]{64})"/) { hash = String(named.1) }
        let key = Data(secret.enumerated().map { i, c in String(Int(c.asciiValue ?? 0) ^ (i % 33 + 9)) }.joined().utf8)
        let code = Self.totp(key: key, at: Date())
        var components = URLComponents(string: "https://open.spotify.com/api/token")!
        components.queryItems = [
            URLQueryItem(name: "reason", value: "init"), URLQueryItem(name: "productType", value: "web-player"),
            URLQueryItem(name: "totp", value: code), URLQueryItem(name: "totpServer", value: code),
            URLQueryItem(name: "totpVer", value: String(version))
        ]
        let (tokenData, _) = try await session.data(from: components.url!)
        guard let token = try JSONSerialization.jsonObject(with: tokenData) as? [String: Any],
              let accessToken = token["accessToken"] as? String, let clientId = token["clientId"] as? String else {
            throw URLError(.userAuthenticationRequired)
        }
        let expiresMs = token["accessTokenExpirationTimestampMs"] as? Double ?? (Date().timeIntervalSince1970 + 1800) * 1000
        let clientVersion = home.firstMatch(of: /"clientVersion":"([^"]+)"/).map { String($0.1) } ?? "1.2.70.0"
        var request = URLRequest(url: URL(string: "https://clienttoken.spotify.com/v1/clienttoken")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["client_data": [
            "client_version": clientVersion, "client_id": clientId,
            "js_sdk_data": ["device_brand": "Apple", "device_model": "unknown", "os": "macos", "os_version": "10.15.7",
                            "device_id": UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
                            "device_type": "computer"]
        ]])
        let (clientData, _) = try await session.data(for: request)
        guard let granted = (try JSONSerialization.jsonObject(with: clientData) as? [String: Any])?["granted_token"] as? [String: Any],
              let clientToken = granted["token"] as? String else { throw URLError(.userAuthenticationRequired) }
        let fresh = (accessToken, clientToken, clientVersion, Date(timeIntervalSince1970: expiresMs / 1000))
        access = fresh
        return fresh
    }

    private func text(_ url: String) async throws -> String {
        let (data, _) = try await session.data(from: URL(string: url)!)
        return String(decoding: data, as: UTF8.self)
    }

    /// RFC 6238, SHA-1, six digits, thirty seconds.
    private static func totp(key: Data, at date: Date) -> String {
        var counter = UInt64(date.timeIntervalSince1970 / 30).bigEndian
        let message = Data(bytes: &counter, count: 8)
        let mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: SymmetricKey(data: key)))
        let offset = Int(mac[mac.count - 1] & 0x0f)
        let value = (UInt32(mac[offset]) & 0x7f) << 24 | UInt32(mac[offset + 1]) << 16 | UInt32(mac[offset + 2]) << 8 | UInt32(mac[offset + 3])
        return String(format: "%06d", value % 1_000_000)
    }
}
#endif
