import Foundation
import CryptoKit

/// The whole library held on the phone — every song, album and artist — so a search is
/// answered here as fast as it is typed, typos and operators included (`LocalSearch`),
/// instead of one trip to the server per keystroke. Built once per server, kept on disk,
/// and rebuilt in the background when the server's last scan changes.
@MainActor
final class LibraryIndex {
    static let shared = LibraryIndex()

    private struct Stored: Codable {
        var stamp: String
        var songs: [Song]
        var albums: [Album]
        var artists: [Artist]
    }

    /// The library, with what search needs worked out once.
    private struct Corpus: Sendable {
        let key: String
        let songs: [Song], albums: [Album], artists: [Artist]
        let songDocs: [LocalSearch.Doc], albumDocs: [LocalSearch.Doc], artistDocs: [LocalSearch.Doc]
        let vocabulary: LocalSearch.Vocabulary
        /// Song id → its place in `songs`, for lookups by id.
        let songIndex: [String: Int]
        /// Most used first, for the operator suggestions.
        let genres: [String], years: [Int]
        /// Artist names lowercased, to tell "Mumford & Sons" from two artists.
        let artistNames: Set<String>
        /// Artist id → the name it sorts by, for albums by artist.
        let artistSortKeys: [String: String]

        init(key: String, _ stored: Stored) {
            self.key = key
            songs = stored.songs; albums = stored.albums; artists = stored.artists
            songDocs = songs.map {
                LocalSearch.Doc(title: $0.title, artist: $0.artist, album: $0.album, genre: $0.genreNames.joined(separator: " "),
                                year: $0.year, popularity: $0.playCount ?? 0)
            }
            albumDocs = albums.map {
                LocalSearch.Doc(artist: $0.artist, album: $0.name, genre: $0.genreNames.joined(separator: " "), year: $0.year,
                                popularity: $0.playCount ?? 0)
            }
            artistDocs = artists.map { LocalSearch.Doc(artist: $0.name, popularity: $0.albumCount ?? 0) }
            artistNames = Set(artists.map { $0.name.lowercased() })
            artistSortKeys = Dictionary(artists.map { ($0.id, $0.sortKey) }, uniquingKeysWith: { a, _ in a })
            vocabulary = LocalSearch.Vocabulary(songDocs + albumDocs + artistDocs)
            songIndex = Dictionary(songs.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
            var genreCounts: [String: Int] = [:]
            for song in songs { for g in song.genreNames { genreCounts[g, default: 0] += 1 } }
            genres = genreCounts.sorted { $0.value > $1.value }.map(\.key)
            years = Set(songs.compactMap(\.year)).filter { $0 > 0 }.sorted(by: >)
        }
    }

    struct Found: Sendable {
        var songs: [Song], albums: [Album], artists: [Artist]
        /// The query with its typos fixed, when any were.
        var corrected: String?
    }

    private var corpus: Corpus?

    /// The library's first read, while it runs: songs read so far out of the server's count.
    struct Building: Equatable { var loaded: Int; var total: Int }
    private(set) var building: Building? {
        didSet { NotificationCenter.default.post(name: .libraryIndexBuilding, object: nil) }
    }
    private var refreshTask: Task<Void, Never>?
    nonisolated static let pageSize = 500
    /// Changed when a saved index lacks something the app now reads: it's then rebuilt at once.
    private static let format = "genres"
    /// The whole library is tens of megabytes: fetched again at most this often, however
    /// often the server scans. What came in since is still found — see `search`.
    private static let rebuildEvery: TimeInterval = 6 * 3600

    private init() {}

    /// Whether a library read earlier is saved on the phone for the server in use.
    var hasSaved: Bool {
        guard let key = currentKey else { return false }
        return FileManager.default.fileExists(atPath: Self.file(for: key).path)
    }

    /// Whether search can be answered on the phone for the server in use.
    var isReady: Bool { corpus != nil && corpus?.key == currentKey }

    private var currentKey: String? {
        guard let server = ServerManager.shared.currentServer else { return nil }
        let folders = AppSettings.shared.selectedMusicFolderIds.map(String.init).joined(separator: ",")
        return "\(server.url)|\(server.username)|\(folders)"
    }

    nonisolated static func file(for key: String) -> URL {
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined().prefix(24)
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LibraryIndex", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(name).json")
    }

    // MARK: Lookups

    /// What a page can draw at once from the phone, before the server answers: no skeleton
    /// for what is already here. The server's answer then replaces it. nil when the index
    /// isn't built for this server.
    private var ready: Corpus? { isReady ? corpus : nil }

    /// An album's songs in disc and track order.
    func album(_ id: String) -> (album: AlbumWithSongs, isStarred: Bool)? {
        guard let corpus = ready, let album = corpus.albums.first(where: { $0.id == id }) else { return nil }
        let songs = corpus.songs.filter { $0.albumId == id }
            .sorted { ($0.discNumber ?? 1, $0.track ?? 0) < ($1.discNumber ?? 1, $1.track ?? 0) }
        guard !songs.isEmpty else { return nil }
        return (AlbumWithSongs(id: album.id, name: album.name, artist: album.artist, artistId: album.artistId,
                               coverArt: album.coverArt, songCount: album.songCount, duration: album.duration,
                               year: album.year, genre: album.genre, song: songs, artists: album.artists),
                album.starred != nil)
    }

    /// An artist with their albums, newest first, and their songs, most played first.
    func artist(_ id: String) -> (artist: ArtistWithAlbums, albums: [Album], songs: [Song], isStarred: Bool)? {
        guard let corpus = ready, let artist = corpus.artists.first(where: { $0.id == id }) else { return nil }
        let albums = corpus.albums.filter { $0.artistId == id }.sorted { ($0.year ?? 0) > ($1.year ?? 0) }
        let songs = corpus.songs.filter { $0.artistId == id }.sorted { ($0.playCount ?? 0) > ($1.playCount ?? 0) }
        return (ArtistWithAlbums(id: artist.id, name: artist.name, coverArt: artist.coverArt,
                                 albumCount: artist.albumCount, artistImageUrl: artist.artistImageUrl, album: albums),
                albums, songs, artist.starred != nil)
    }

    var artists: [Artist]? { ready?.artists }
    var artistNames: Set<String>? { ready?.artistNames }
    var artistSortKeys: [String: String] { ready?.artistSortKeys ?? [:] }
    var songs: [Song]? { ready?.songs }

    /// Every song, once the saved library is read in: for a request that starts Aura in the
    /// background, before any page asked for it. Empty when nothing was ever saved.
    func loadedSongs() async -> [Song] {
        guard !isReady, hasSaved else { return songs ?? [] }
        refreshIfNeeded()
        for _ in 0..<50 where !isReady { try? await Task.sleep(for: .milliseconds(100)) }
        return songs ?? []
    }

    /// The songs with these ids that the phone holds, keyed by id.
    func songs(ids: [String]) -> [String: Song] {
        guard let corpus = ready else { return [:] }
        var found: [String: Song] = [:]
        for id in ids { if let i = corpus.songIndex[id] { found[id] = corpus.songs[i] } }
        return found
    }

    /// Every album in one of the server's list orders.
    func albums(sortedBy type: String) -> [Album]? {
        ready.map { Self.sorted($0.albums, by: type, artists: $0.artistSortKeys) }
    }

    /// The albums held on the phone, unsorted, to sort away from the screen.
    var allAlbums: [Album]? { ready?.albums }

    /// On names folded once: twenty thousand albums compared by locale held the Albums
    /// page for a second on every sort chip.
    nonisolated static func sorted(_ albums: [Album], by type: String, artists: [String: String] = [:]) -> [Album] {
        let byName: () -> [Album] = {
            albums.map { (SongQuery.fold($0.sortKey), $0) }.sorted { $0.0 < $1.0 }.map(\.1)
        }
        switch type {
        case "alphabeticalByArtist":
            return albums.map { (SongQuery.fold($0.artistSortKey(artists)), SongQuery.fold($0.sortKey), $0) }
                .sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }.map(\.2)
        case "newest": return albums.sorted { ($0.created ?? "") > ($1.created ?? "") }
        case "frequent": return albums.filter { ($0.playCount ?? 0) > 0 }.sorted { ($0.playCount ?? 0) > ($1.playCount ?? 0) }
        case "recent": return albums.filter { $0.played != nil }.sorted { ($0.played ?? "") > ($1.played ?? "") }
        case "random": return albums.shuffled()
        default: return byName()
        }
    }

    /// The genres with their song and album counts, as the server lists them.
    var genres: [GenreEntry]? {
        guard let corpus = ready else { return nil }
        var songs: [String: Int] = [:], albums: [String: Int] = [:]
        for song in corpus.songs { for g in song.genreNames { songs[g, default: 0] += 1 } }
        for album in corpus.albums { for g in album.genreNames { albums[g, default: 0] += 1 } }
        return songs.map { GenreEntry(songCount: $0.value, albumCount: albums[$0.key] ?? 0, value: $0.key) }
    }

    /// Library songs close to these ones: their artists weigh three times their genres.
    /// Drawn at random from the best matches, so a refresh offers others.
    func related(to songs: [Song], excluding: Set<String>, count: Int) -> [Song] {
        guard let corpus, corpus.key == currentKey, !songs.isEmpty else { return [] }
        var artists: [String: Int] = [:], genres: [String: Int] = [:]
        for song in songs {
            if let a = song.artist { artists[a, default: 0] += 1 }
            for g in song.genreNames { genres[g, default: 0] += 1 }
        }
        let scored = corpus.songs.compactMap { song -> (Song, Int)? in
            guard !excluding.contains(song.id) else { return nil }
            let score = 3 * (song.artist.flatMap { artists[$0] } ?? 0) + song.genreNames.reduce(0) { $0 + (genres[$1] ?? 0) }
            return score > 0 ? (song, score) : nil
        }
        return Array(scored.sorted { $0.1 > $1.1 }.prefix(count * 4).map(\.0).shuffled().prefix(count))
    }

    func songs(genre: String) -> [Song]? {
        // An index saved before the songs' genre lists knows their first genre only (#79):
        // the server answers until it's rebuilt.
        guard let songs = ready?.songs, songs.contains(where: { $0.genres != nil }) else { return nil }
        return songs.filter { $0.genreNames.contains(genre) }
    }

    // MARK: Building

    /// Loads the saved index, then rebuilds it if the server has scanned since. Runs once
    /// at a time; safe to call whenever search is opened.
    func refreshIfNeeded() {
        guard refreshTask == nil, let key = currentKey, let server = ServerManager.shared.currentServer else { return }
        refreshTask = Task {
            defer {
                refreshTask = nil
                // Another server or other folders were chosen meanwhile.
                if Task.isCancelled || currentKey != key { refreshIfNeeded() }
            }
            let file = Self.file(for: key)
            // Read at the priority of a page waiting for it: Songs opens on this.
            let saved: Stored? = await Task.detached(priority: .userInitiated) {
                guard let data = try? Data(contentsOf: file) else { return nil }
                return try? JSONDecoder().decode(Stored.self, from: data)
            }.value
            if let saved, corpus?.key != key {
                corpus = await Task.detached(priority: .userInitiated) { Corpus(key: key, saved) }.value
            }

            guard let status = try? await SubsonicClient.shared.getScanStatus(server: server), !status.scanning,
                  // ponytail: past this the index outweighs what a phone should hold in memory;
                  // such a library keeps searching on the server.
                  (status.count ?? 0) <= 150_000 else { return }
            // With the server's version: an update can change every song's id (`SongNumbers`).
            let made = "\(Self.format)|\(status.version ?? "")|"
            let stamp = "\(made)\(status.lastScan ?? "")|\(status.count ?? -1)"
            guard saved?.stamp != stamp else { return }
            let sameFormat = saved?.stamp.hasPrefix(made) == true
            // A rescan alone waits out the interval (Navidrome rescans on a timer), but a new
            // song count rebuilds now: songs added to the server were missing from Songs
            // until the index's next rebuild, hours later (#60).
            let sameCount = saved?.stamp.split(separator: "|").last == "\(status.count ?? -1)"
            if saved != nil, sameFormat, sameCount, let built = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
               Date().timeIntervalSince(built) < Self.rebuildEvery { return }
            // The first read of a library is shown on Home, so the slow first minutes read
            // as the price of the instant pages that follow rather than as a slow app.
            let first = saved == nil
            if first { building = Building(loaded: 0, total: status.count ?? 0) }
            defer { if first { building = nil } }
            guard let built = await Self.download(server: server, progress: { loaded in
                if first { self.building?.loaded = loaded }
            }) else { return }
            // Before the new index is written: stopped midway, the next reading starts over from
            // the old one. What this device keeps doesn't say which server it came from, and two
            // servers can give one album the same id: only the index is followed then.
            let kept = (saved?.songs ?? []) + (ServerManager.shared.servers.count == 1 ? SongNumbers.kept : [])
            SongNumbers.apply(await Task.detached(priority: .utility) { SongNumbers.moved(kept, to: built.songs) }.value)
            let stored = Stored(stamp: stamp, songs: built.songs, albums: built.albums, artists: built.artists)
            corpus = await Task.detached(priority: .utility) {
                if let data = try? JSONEncoder().encode(stored) { try? data.write(to: file, options: .atomic) }
                return Corpus(key: key, stored)
            }.value
            AppLogger.shared.log("🔎 Library index: \(stored.songs.count) songs, \(stored.albums.count) albums, \(stored.artists.count) artists")
        }
    }

    /// Other folders were chosen. A reading under way asks for the new ones from here on, so
    /// it is dropped rather than kept as the old ones' index.
    func foldersChanged() {
        refreshTask?.cancel()
        refreshIfNeeded()
    }

    /// Refreshes, and waits for it: the downloads are then under the ids the server uses now.
    func settled() async {
        refreshIfNeeded()
        await refreshTask?.value
    }

    /// Every song, album and artist, several pages at a time. nil when the server won't list
    /// them (an empty search lists every song on Navidrome; not every server does).
    private static func download(server: ServerConfig, progress: @escaping @MainActor (Int) -> Void) async -> (songs: [Song], albums: [Album], artists: [Artist])? {
        let client = SubsonicClient.shared
        do {
            async let artists = client.getArtists(server: server)
            let songs = try await pages(progress: progress) { offset in
                try await client.search3(server: server, query: "", artistCount: 0, albumCount: 0,
                                         songCount: pageSize, songOffset: offset).song ?? []
            }
            guard !songs.isEmpty else { return nil }
            let albums = try await pages { offset in
                try await client.getAlbumList2(server: server, type: "alphabeticalByName", size: pageSize, offset: offset)
            }
            return (songs, albums, try await artists)
        } catch {
            AppLogger.shared.log("🔎 Library index not built: \(error.localizedDescription)")
            return nil
        }
    }

    /// Fetches pages four at a time until one comes back short. `soFar` gets all that came, four
    /// pages after four.
    static func pages<T: Identifiable & Sendable>(progress: (@MainActor (Int) -> Void)? = nil,
                                           soFar: (@Sendable ([T]) async -> Void)? = nil,
                                           _ fetch: @escaping @Sendable (Int) async throws -> [T]) async throws -> [T] {
        var all: [T] = []
        var offset = 0
        while true {
            let batch = 4
            let results = try await withThrowingTaskGroup(of: (Int, [T]).self) { group in
                for i in 0..<batch { let o = offset + i * pageSize; group.addTask { (o, try await fetch(o)) } }
                var got: [(Int, [T])] = []
                for try await r in group { got.append(r) }
                return got.sorted { $0.0 < $1.0 }.map(\.1)
            }
            for page in results {
                // A server that ignores the offset sends its first page for ever.
                if let first = page.first, first.id == all.first?.id { throw SubsonicClientError.serverError }
                all += page
                // A library under a batch ends here; counted all the same, or Home sat at 0.
                if page.count < pageSize { if let progress { let n = all.count; await progress(n) }; return all }
            }
            if let progress { let n = all.count; await progress(n) }
            await soFar?(all)
            offset += batch * pageSize
        }
    }

    // MARK: Operator suggestions

    struct Chip: Hashable { let label: String; let query: String }

    /// Taps that write the query: the operators while nothing is half-typed, and the names
    /// in the library while one is (`artist:lo` → Lost Frequencies). Empty without an index,
    /// since only the index understands them.
    func chips(for query: String) -> [Chip] {
        guard let corpus, corpus.key == currentKey else { return [] }
        let head = query.hasSuffix(" ") || query.isEmpty ? query : String(query[..<(query.lastIndex(of: " ").map { query.index(after: $0) } ?? query.startIndex)])
        let last = String(query.dropFirst(head.count))
        // The operators themselves aren't offered on the empty field: they crowded it for
        // the few who use them. Typing one still completes it with the library's names.
        if last.isEmpty { return [] }
        guard let colon = last.firstIndex(of: ":") else { return [] }
        let field = last[..<colon].lowercased()
        let typed = LocalSearch.fold(String(last[last.index(after: colon)...]).replacingOccurrences(of: "\"", with: ""))
        func starts(_ name: String) -> Bool {
            typed.isEmpty || LocalSearch.words(name).joined(separator: " ").hasPrefix(typed)
                || LocalSearch.words(name).contains { $0.hasPrefix(typed) }
        }
        // What's already typed narrows the offer: after artist:Avicii, album: offers his.
        let context = LocalSearch.parse(head)
        func fits(_ doc: LocalSearch.Doc) -> Bool { context.isEmpty || LocalSearch.score(context, doc) != nil }
        let songs = context.isEmpty ? corpus.songs : corpus.songs.indices.filter { fits(corpus.songDocs[$0]) }.map { corpus.songs[$0] }
        let names: [String]
        switch field {
        case "artist", "by":
            names = corpus.artists.indices.filter { !corpus.artists[$0].name.contains(",") && starts(corpus.artists[$0].name) && fits(corpus.artistDocs[$0]) }
                .map { corpus.artists[$0] }
                .sorted { ($0.albumCount ?? 0) > ($1.albumCount ?? 0) }.map(\.name)
        case "album":
            names = corpus.albums.indices.filter { starts(corpus.albums[$0].name) && fits(corpus.albumDocs[$0]) }
                .map { corpus.albums[$0] }
                .sorted { ($0.playCount ?? 0) > ($1.playCount ?? 0) }.map(\.name)
        case "genre":
            let held = Set(songs.flatMap(\.genreNames))
            names = corpus.genres.filter { held.contains($0) && starts($0) }
        case "year", "annee", "année":
            let held = Set(songs.compactMap(\.year))
            names = corpus.years.filter { held.contains($0) }.map(String.init).filter { typed.isEmpty || $0.hasPrefix(typed) }
        default:
            return []
        }
        var seen = Set<String>()
        return names.filter { seen.insert($0.lowercased()).inserted }.prefix(8).map { name in
            let value = name.contains(" ") ? "\"\(name)\"" : name
            return Chip(label: name, query: head + field + ":" + value + " ")
        }
    }

    // MARK: Searching

    /// The library's answer, or nil when there is no index for the server in use yet, or
    /// it holds nothing for the query — a song added since it was built is the server's to find.
    func search(_ raw: String) async -> Found? {
        guard let corpus, corpus.key == currentKey else { return nil }
        let found = await Task.detached(priority: .userInitiated) {
            let (query, changes) = LocalSearch.corrected(LocalSearch.parse(raw), vocabulary: corpus.vocabulary)
            return Found(
                songs: LocalSearch.search(query, in: corpus.songDocs, limit: 100).map { corpus.songs[$0] },
                albums: LocalSearch.search(query, in: corpus.albumDocs, limit: 40).map { corpus.albums[$0] },
                artists: LocalSearch.search(query, in: corpus.artistDocs, limit: 20).map { corpus.artists[$0] },
                corrected: changes.isEmpty ? nil : LocalSearch.rewrite(raw, changes: changes)
            )
        }.value
        // A query with operators is the library's alone to answer: the server would read
        // "genre:Electronic" as words and send back songs of any genre.
        let query = LocalSearch.parse(raw)
        let usesOperators = query.years != nil || query.alternatives.count > 1
            || query.alternatives.joined().contains { $0.field != nil || $0.negated }
        return found.songs.isEmpty && found.albums.isEmpty && found.artists.isEmpty && !usesOperators ? nil : found
    }
}

extension Notification.Name {
    static let libraryIndexBuilding = Notification.Name("libraryIndexBuilding")
}
