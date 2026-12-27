import Foundation

/// The real cover of an album the server has none for.
///
/// Files that arrive without artwork — a download whose picture sat beside it in a folder,
/// a rip that never had one — leave their album bare, and the server fills the gap with a
/// generic picture of its own. Rather than show that, or Aura's drawn stand-in, the album is
/// looked up in Deezer's public catalogue by its artist and title, and the catalogue's
/// cover is shown in its place. Only an album the server has no picture for is ever looked
/// up, and each once: what was found — or that nothing was — is kept, and a miss is asked
/// again after a week, in case the catalogue has it by then.
///
/// Nothing is written back to the server: the day the files get artwork of their own, the
/// cover's id changes with the album, and the server's picture takes over.
actor CoverFinder {
    static let shared = CoverFinder()

    struct Entry: Codable {
        /// The catalogue's largest cover, or nil when nothing matched.
        let url: String?
        let checked: Date
    }

    private var entries: [String: Entry]
    private var searches: [String: Task<String?, Error>] = [:]

    private static let retryAfter: TimeInterval = 7 * 24 * 3600
    private static let folder = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    private static let file = folder.appendingPathComponent("found_covers_v3.json")

    private init() {
        func read(_ file: URL) -> [String: Entry]? {
            try? JSONDecoder().decode([String: Entry].self, from: Data(contentsOf: file))
        }
        entries = read(Self.file) ?? Self.carriedOver(read(Self.folder.appendingPathComponent("found_covers_v2.json")) ?? [:])
    }

    /// The covers found before: v2 named them with their date, and its misses can't be told
    /// from a network that dropped.
    static func carriedOver(_ old: [String: Entry]) -> [String: Entry] {
        Dictionary(old.filter { $0.value.url != nil }.map { (undated($0.key), $0.value) },
                   uniquingKeysWith: { $0.checked > $1.checked ? $0 : $1 })
    }

    /// Navidrome's "al-<id>_<date>" without its date, which moves whenever the server reads
    /// the album again: the search started over each time.
    static func undated(_ coverArt: String) -> String {
        guard coverArt.hasPrefix("al-") || coverArt.hasPrefix("mf-"),
              let cut = coverArt.lastIndex(of: "_") else { return coverArt }
        return String(coverArt[..<cut])
    }

    /// Where the cover for `coverArt` can be downloaded, at about `pixels` wide.
    func coverURL(for coverArt: String, server: ServerConfig, pixels: Int) async -> URL? {
        guard let largest = await largestCover(for: coverArt, server: server) else { return nil }
        // The catalogue keeps each cover at fixed sizes, named in the address; the smaller
        // one is plenty for a list row.
        let address = pixels <= 500 ? largest.replacingOccurrences(of: "1000x1000", with: "500x500") : largest
        return URL(string: address)
    }

    private func largestCover(for coverArt: String, server: ServerConfig) async -> String? {
        let key = Self.undated(coverArt)
        if let entry = entries[key],
           entry.url != nil || Date().timeIntervalSince(entry.checked) < Self.retryAfter {
            return entry.url
        }
        if let running = searches[key] { return try? await running.value }
        let search = Task { try await Self.search(coverArt: coverArt, server: server) }
        searches[key] = search
        defer { searches[key] = nil }
        // A search the network cut short says nothing about the cover: it's asked again the
        // next time the cover is on screen.
        guard case .success(let found) = await search.result else { return nil }
        entries[key] = Entry(url: found, checked: Date())
        save()
        if let found {
            AppLogger.shared.log("🖼 Cover art id=\(coverArt): found in the catalogue — \(found)")
        }
        return found
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(entries).write(to: Self.file, options: .atomic)
        } catch {
            AppLogger.shared.log("❌ Couldn't keep the found covers: \(error.localizedDescription)")
        }
    }

    // MARK: Looking

    private static func search(coverArt: String, server: ServerConfig) async throws -> String? {
        guard let (artist, album) = try await subject(of: coverArt, server: server) else { return nil }
        // Fielded first, which finds the exact release; then loose, which forgives a title
        // the catalogue spells a little differently.
        var cut: Error?
        let queries = await DeezerWatch.shared.isGone() ? [] : ["artist:\"\(artist)\" album:\"\(album)\"", "\(artist) \(album)"]
        for query in queries {
            do {
                if let hit = try await albums(matching: query).first(where: { matches($0, artist: artist, album: album) }) {
                    return hit.cover_xl
                }
            } catch {
                cut = error
                await DeezerWatch.shared.failed()
            }
        }
        // Deezer files a joint release under its first artist alone; Apple's catalogue
        // credits every one of them, so the album's own artist can still be found there.
        if let cover = try await appleCover(artist: artist, album: album) { return cover }
        if let cut { throw cut }
        return nil
    }

    private struct AppleHit: Decodable {
        let collectionName: String
        let artistName: String
        let artworkUrl100: String?
    }

    private struct ApplePage: Decodable { let results: [AppleHit] }

    private static func appleCover(artist: String, album: String) async throws -> String? {
        var components = URLComponents(string: "https://itunes.apple.com/search")
        components?.queryItems = [URLQueryItem(name: "term", value: "\(artist) \(album)"),
                                  URLQueryItem(name: "entity", value: "album"),
                                  URLQueryItem(name: "limit", value: "10")]
        guard let url = components?.url else { return nil }
        let page: ApplePage = try await answer(from: url)
        let hit = page.results.first { hit in
            hit.artworkUrl100 != nil
                && (RadarRules.credits(hit.artistName, artist) || RadarRules.credits(artist, hit.artistName))
                && (RadarRules.sameTitle(hit.collectionName, album)
                    || RadarRules.sameTitle(unbracketed(hit.collectionName), unbracketed(album)))
        }
        // Same naming as Deezer's: 1000x1000 in the address, swapped for 500x500 in rows.
        return hit?.artworkUrl100?.replacingOccurrences(of: "100x100bb", with: "1000x1000bb")
    }

    /// The album a cover belongs to, as its artist and title. Navidrome names covers after
    /// what they belong to — "al-" an album, "mf-" a single file — with a date after an
    /// underscore; other servers use the album's id as it is.
    private static func subject(of coverArt: String, server: ServerConfig) async throws -> (String, String)? {
        let id = coverArt.components(separatedBy: "_").first ?? coverArt
        if id.hasPrefix("mf-"),
           let song = try await known({ try await SubsonicClient.shared.getSong(server: server, id: String(id.dropFirst(3))) }),
           let artist = song.artist {
            return (artist, song.album ?? song.title)
        }
        let albumId = id.hasPrefix("al-") ? String(id.dropFirst(3)) : id
        guard let album = try await known({ try await SubsonicClient.shared.getAlbum(server: server, id: albumId) }),
              let artist = album.artist
        else { return nil }
        return (artist, album.name)
    }

    private struct Hit: Decodable {
        struct Artist: Decodable { let name: String }
        let title: String
        let artist: Artist?
        let cover_xl: String?
    }

    /// What the server knows, nil when it knows nothing — and an error when it wasn't reached.
    private static func known<T>(_ ask: () async throws -> T) async throws -> T? {
        do { return try await ask() } catch SubsonicClientError.apiError { return nil }
    }

    /// A catalogue's answer. One that refuses (too many searches at once) throws like a
    /// network that's gone.
    private static func answer<T: Decodable>(from url: URL) async throws -> T {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private struct Page: Decodable { let data: [Hit] }

    private static func albums(matching query: String) async throws -> [Hit] {
        var components = URLComponents(string: "https://api.deezer.com/search/album")
        components?.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: "10")]
        guard let url = components?.url else { return [] }
        let page: Page = try await answer(from: url)
        return page.data
    }

    /// The same release: the same title, give or take a bracketed edition, by an artist the
    /// album credits. A near miss is worse than Aura's own stand-in, so both must agree.
    private static func matches(_ hit: Hit, artist: String, album: String) -> Bool {
        guard hit.cover_xl?.isEmpty == false, let name = hit.artist?.name else { return false }
        let sameArtist = RadarRules.credits(artist, name) || RadarRules.credits(name, artist)
        let sameTitle = RadarRules.sameTitle(hit.title, album)
            || RadarRules.sameTitle(unbracketed(hit.title), unbracketed(album))
        return sameArtist && sameTitle
    }

    private static func unbracketed(_ title: String) -> String {
        title.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
    }
}
