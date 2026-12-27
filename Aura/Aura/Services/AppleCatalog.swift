import Foundation

/// Whether Deezer still answers. It is the catalogue behind the radar, the previews and the
/// search, and its open API may close one day without a word: from then on, and only then,
/// `AppleCatalog` answers in its place.
actor DeezerWatch {
    static let shared = DeezerWatch()

    private var goneUntil = Date.distantPast
    private var lastProbe = Date.distantPast
    private var probe: Task<Void, Never>?

    func isGone() -> Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "deezerGone") { return true }
        #endif
        return goneUntil > Date()
    }

    /// A call to Deezer went wrong. One question it always answers tells a bad call from a
    /// closed door, and Apple answering tells a closed door from a phone with no network.
    /// Deezer is asked again half an hour later, so a bad evening of theirs mends itself.
    func failed() async {
        if let probe { return await probe.value }
        guard !isGone(), Date().timeIntervalSince(lastProbe) > 60 else { return }
        lastProbe = Date()
        let asking = Task {
            guard await !Self.deezerAnswers(), await AppleCatalog.isReachable() else { return }
            goneUntil = Date().addingTimeInterval(30 * 60)
            AppLogger.shared.log("🍎 Deezer no longer answers: Apple's catalogue takes over")
        }
        probe = asking
        await asking.value
        probe = nil
    }

    private static func deezerAnswers() async -> Bool {
        struct Page: Decodable { struct Hit: Decodable { let id: Int }; let data: [Hit]? }
        guard let url = URL(string: "https://api.deezer.com/search/artist?q=daft%20punk&limit=1") else { return true }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return false }
        // Over quota is an answer too.
        return RadarCatalog.isQuotaError(data) || (try? JSONDecoder().decode(Page.self, from: data))?.data?.isEmpty == false
    }
}

/// Apple's open music catalogue, free and without an account, in the shapes `RadarCatalog`
/// gives Deezer's. It has the releases, their songs, covers and 30-second previews; it has no
/// artist photos and no "similar artists".
///
/// Its ids are kept negative, so one is never taken for a Deezer id: a release or a preview
/// found while Deezer was away still opens once it is back.
enum AppleCatalog {
    /// Set around work nobody is waiting for: it leaves part of Apple's allowance free.
    @TaskLocal static var patient = false

    struct Item: Decodable, Sendable {
        var wrapperType: String?
        var artistId: Int?
        var artistName: String?
        var collectionId: Int?
        var collectionName: String?
        var collectionExplicitness: String?
        var collectionViewUrl: String?
        var artworkUrl100: String?
        var trackCount: Int?
        var releaseDate: String?
        var trackId: Int?
        var trackName: String?
        var trackNumber: Int?
        var discNumber: Int?
        var trackTimeMillis: Int?
        var previewUrl: String?
    }

    static func isApple(_ id: String) -> Bool { id.hasPrefix("-") }

    private static func number(_ id: String) -> Int? { Int(id).map(abs) }

    // MARK: Artists

    private static let idsKey = "radar_apple_artist_ids_v1"

    /// The artist of exactly that name, the first one Apple gives being the one people mean.
    static func artistId(named name: String) async -> RadarCatalog.Lookup {
        let key = SongQuery.fold(name).trimmingCharacters(in: .whitespaces)
        if let known = (UserDefaults.standard.dictionary(forKey: idsKey) as? [String: String])?[key] {
            return known.isEmpty ? .none : .found(known)
        }
        guard let items = await ask("search", ["term": name, "entity": "musicArtist", "limit": "10"]) else { return .failed }
        let id = items.first { SongQuery.fold($0.artistName ?? "") == SongQuery.fold(name) }?.artistId.map { String(-$0) }
        var ids = (UserDefaults.standard.dictionary(forKey: idsKey) as? [String: String]) ?? [:]
        ids[key] = id ?? ""
        UserDefaults.standard.set(ids, forKey: idsKey)
        return id.map(RadarCatalog.Lookup.found) ?? .none
    }

    /// Asks for several artists' latest releases at once, ready for `albums(artistId:)`: one
    /// call for twenty artists rather than twenty.
    static func prepare(artists names: [String]) async {
        var ids: [String] = []
        for name in names {
            if case .found(let id) = await artistId(named: name) { ids.append(id) }
        }
        for start in stride(from: 0, to: ids.count, by: 20) {
            let some = ids[start..<min(start + 20, ids.count)].compactMap(number).map(String.init)
            guard let items = await ask("lookup", ["id": some.joined(separator: ","), "entity": "album",
                                                   "limit": "50", "sort": "recent"]) else { continue }
            await AppleDesk.shared.keep(discographies: discographies(items))
        }
    }

    /// Apple lists each artist followed by their releases. A release made with someone else is
    /// filed under one of them only, so the order says whose it is, not the release.
    static func discographies(_ items: [Item]) -> [Int: [Item]] {
        var found: [Int: [Item]] = [:]
        var current: Int?
        for item in items {
            if item.wrapperType == "artist" {
                current = item.artistId
                if let current { found[current] = [] }
            } else if let current {
                found[current]?.append(item)
            }
        }
        return found
    }

    static func albums(artistId: String) async -> [DeezerAlbum]? {
        guard let id = number(artistId) else { return nil }
        if let ready = await AppleDesk.shared.discography(of: id) { return albums(ready) }
        guard let items = await ask("lookup", ["id": "\(id)", "entity": "album", "limit": "200", "sort": "recent"]) else { return nil }
        return albums(items)
    }

    static func topTracks(artistId: String, limit: Int) async -> [DeezerHit]? {
        guard let id = number(artistId) else { return nil }
        return await ask("lookup", ["id": "\(id)", "entity": "song", "limit": "\(limit)"])?.compactMap(hit)
    }

    // MARK: Releases

    static func tracks(albumId: String) async -> [DeezerTrack]? {
        guard let id = number(albumId) else { return nil }
        return await ask("lookup", ["id": "\(id)", "entity": "song", "limit": "200"]).map(tracks)
    }

    /// Everyone a release is by. Apple writes them in one line, split here unless the line is
    /// one act's own name, as Simon & Garfunkel's.
    static func credits(albumId: String) async -> [String]? {
        guard let item = await collection(albumId), let line = item.artistName else { return nil }
        if let artistId = item.artistId, let act = await AppleDesk.shared.name(of: artistId),
           SongQuery.fold(act) == SongQuery.fold(line) { return [line] }
        return SongQuery.names(in: line)
    }

    static func releaseDate(albumId: String) async -> String? {
        await collection(albumId)?.releaseDate.map { String($0.prefix(10)) }
    }

    static func cover(albumId: String) async -> String? {
        await collection(albumId)?.cover
    }

    private static func collection(_ id: String) async -> Item? {
        guard let id = number(id) else { return nil }
        if let seen = await AppleDesk.shared.collection(id) { return seen }
        return await ask("lookup", ["id": "\(id)"])?.first
    }

    /// A release found on Deezer, looked for here by name.
    static func albumId(titled title: String, by artist: String) async -> String? {
        await ask("search", ["term": artist + " " + title, "entity": "album", "limit": "15"])?.first {
            RadarRules.sameTitle($0.releaseTitle, title) && RadarRules.credits($0.artistName, artist)
        }?.collectionId.map { String(-$0) }
    }

    // MARK: Songs

    static func search(_ query: String) async -> (songs: [DeezerHit], albums: [DeezerAlbumHit])? {
        let words = plain(query)
        async let albums = ask("search", ["term": words, "entity": "album", "limit": "25"])
        guard let songs = await ask("search", ["term": words, "entity": "song", "limit": "15"]) else { return nil }
        return (songs.compactMap(hit), once(await albums ?? []).compactMap(albumHit))
    }

    /// Deezer's `artist:"…" track:"…"`, as the plain words Apple searches by.
    static func plain(_ query: String) -> String {
        query.replacingOccurrences(of: #"\b(artist|track|album):(?=")"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "\"", with: "")
    }

    static func release(ofTrack trackId: String) async -> RadarRelease? {
        guard let id = number(trackId), let item = await ask("lookup", ["id": "\(id)"])?.first else { return nil }
        return release(item)
    }

    static func previewAddress(trackId: String) async -> String? {
        guard let id = number(trackId) else { return nil }
        return await ask("lookup", ["id": "\(id)"])?.first?.preview
    }

    /// A song Deezer numbered, found here by name.
    static func trackId(titled title: String, by artist: String) async -> String? {
        await ask("search", ["term": artist + " " + title, "entity": "song", "limit": "15"])?.first {
            RadarRules.sameTitle($0.trackName ?? "", title) && RadarRules.credits($0.artistName, artist)
        }?.trackId.map { String(-$0) }
    }

    /// Covers of what is most played where this device lives.
    static func chartCovers(_ count: Int) async -> [URL] {
        struct Chart: Decodable {
            struct Feed: Decodable { struct Album: Decodable { let artworkUrl100: String?; let artistName: String? }; let results: [Album]? }
            let feed: Feed
        }
        let region = region.lowercased()
        guard let url = URL(string: "https://rss.marketingtools.apple.com/api/v2/\(region)/music/most-played/50/albums.json"),
              let (data, _) = try? await session.data(from: url),
              let chart = try? JSONDecoder().decode(Chart.self, from: data) else { return [] }
        var artists = Set<String>()
        return Array((chart.feed.results ?? [])
            .filter { album in album.artistName.map { artists.insert($0).inserted } ?? true }
            .compactMap { $0.artworkUrl100.map(sized).flatMap(URL.init) }
            .prefix(count))
    }

    // MARK: Apple's shapes, as Deezer's

    static func albums(_ items: [Item]) -> [DeezerAlbum] {
        once(items).compactMap { item in
            guard let id = item.collectionId else { return nil }
            return DeezerAlbum(id: -id, title: item.releaseTitle, release_date: item.releaseDate.map { String($0.prefix(10)) },
                               record_type: item.kind, cover_medium: item.cover, link: item.collectionViewUrl)
        }
    }

    /// Releases only, without DJ mixes, whose songs Apple doesn't list, and with the clean
    /// edition of an explicit release left out, and Apple's own edition of one sold everywhere.
    private static func once(_ items: [Item]) -> [Item] {
        let releases = items.filter { $0.wrapperType == "collection" && $0.collectionName?.contains("(DJ Mix)") == false }
        let explicit = Set(releases.filter { $0.collectionExplicitness == "explicit" }.map(\.edition))
        let names = Set(releases.compactMap(\.collectionName))
        let own = " (iTunes Exclusive)"
        var seen = Set<String>()
        return releases.filter {
            let name = $0.collectionName ?? ""
            if name.hasSuffix(own), names.contains(String(name.dropLast(own.count))) { return false }
            return ($0.collectionExplicitness == "explicit" || !explicit.contains($0.edition)) && seen.insert($0.edition).inserted
        }
    }

    static func tracks(_ items: [Item]) -> [DeezerTrack] {
        items.filter { $0.trackId != nil && $0.trackName != nil }
            .sorted { ($0.discNumber ?? 1, $0.trackNumber ?? 0) < ($1.discNumber ?? 1, $1.trackNumber ?? 0) }
            .map {
                DeezerTrack(id: -($0.trackId ?? 0), title: $0.trackName ?? "", duration: $0.seconds, preview: $0.preview,
                            track_position: $0.trackNumber, disk_number: $0.discNumber, rank: nil,
                            artist: $0.artistName.map(DeezerTrack.Credit.init))
            }
    }

    static func hit(_ item: Item) -> DeezerHit? {
        guard let id = item.trackId, let title = item.trackName, let album = item.collectionId else { return nil }
        return DeezerHit(id: -id, title: title, duration: item.seconds, preview: item.preview, rank: nil,
                         artist: .init(id: -(item.artistId ?? 0), name: item.artistName ?? ""),
                         album: .init(id: -album, title: item.releaseTitle, cover_medium: item.cover))
    }

    private static func albumHit(_ item: Item) -> DeezerAlbumHit? {
        guard let id = item.collectionId else { return nil }
        return DeezerAlbumHit(id: -id, title: item.releaseTitle, cover_medium: item.cover, record_type: item.kind,
                              link: item.collectionViewUrl, nb_tracks: item.trackCount,
                              artist: .init(id: -(item.artistId ?? 0), name: item.artistName ?? ""))
    }

    static func release(_ item: Item) -> RadarRelease? {
        guard let id = item.collectionId else { return nil }
        return RadarRelease(id: String(-id), title: item.releaseTitle,
                            artist: ArtistRef(id: ArtistRef.deezerPrefix + String(-(item.artistId ?? 0)), name: item.artistName ?? ""),
                            released: item.releaseDate.map { String($0.prefix(10)) } ?? "", type: item.kind,
                            cover: item.cover, link: item.collectionViewUrl)
    }

    /// Apple's 100-pixel cover at the size Deezer's comes in.
    static func sized(_ address: String) -> String {
        address.replacingOccurrences(of: "/100x100bb", with: "/250x250bb")
    }

    // MARK: Calls

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    private static let noStoreKey = "apple_catalog_no_store"

    /// The country whose catalogue is asked: this device's, or the American one where Apple
    /// sells no music.
    private static var region: String {
        let here = Locale.current.region?.identifier ?? "US"
        return UserDefaults.standard.string(forKey: noStoreKey) == here ? "US" : here
    }

    /// Too many calls is an answer as well.
    static func isReachable() async -> Bool {
        guard let url = URL(string: "https://itunes.apple.com/lookup?id=5468295") else { return false }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        guard let (_, response) = try? await session.data(for: request) else { return false }
        return [200, 429].contains((response as? HTTPURLResponse)?.statusCode)
    }

    private struct Page: Decodable { let results: [Item] }

    private static func ask(_ path: String, _ query: [String: String]) async -> [Item]? {
        for attempt in 0..<3 {
            var components = URLComponents(string: "https://itunes.apple.com/\(path)")
            components?.queryItems = (query.merging(["media": path == "search" ? "music" : "", "country": region]) { $1 })
                .filter { !$0.value.isEmpty }.map(URLQueryItem.init)
            guard let url = components?.url else { return nil }
            await (path == "search" ? AppleDesk.searches : AppleDesk.shared).wait(patient: patient)
            guard let (data, response) = try? await session.data(from: url),
                  let response = response as? HTTPURLResponse else { return nil }
            switch response.statusCode {
            case 200:
                guard let items = (try? JSONDecoder().decode(Page.self, from: data))?.results else { return nil }
                await AppleDesk.shared.keep(items)
                return items
            case 400 where region != "US":
                UserDefaults.standard.set(region, forKey: noStoreKey)
            case 429 where attempt < 2:
                let pause = response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 20
                try? await Task.sleep(for: .seconds(min(pause, 60) + 1))
            default:
                return nil
            }
            if Task.isCancelled { return nil }
        }
        return nil
    }
}

private extension AppleCatalog.Item {
    var kind: String {
        guard let collectionName else { return "album" }
        return collectionName.hasSuffix(" - Single") ? "single" : collectionName.hasSuffix(" - EP") ? "ep" : "album"
    }

    /// Without the " - Single" Apple ends short releases' names with.
    var releaseTitle: String {
        let name = collectionName ?? ""
        return kind == "single" ? String(name.dropLast(9)) : kind == "ep" ? String(name.dropLast(5)) : name
    }

    var edition: String { [collectionName ?? "", artistName ?? "", trackCount.map(String.init) ?? ""].joined(separator: "\n") }
    var cover: String? { artworkUrl100.map(AppleCatalog.sized) }
    var seconds: Int? { trackTimeMillis.map { $0 / 1000 } }
    var preview: String? { previewUrl.flatMap { $0.hasPrefix("https://") ? $0 : nil } }
}

/// Paces the calls to Apple and remembers what came back. Apple allows about 20 searches a
/// minute; looking something up by its number is counted apart, and more freely.
private actor AppleDesk {
    static let searches = AppleDesk(perMinute: 18)
    static let shared = AppleDesk(perMinute: 40)

    private let perMinute: Int
    private var sent: [Date] = []
    private var collections: [Int: AppleCatalog.Item] = [:]
    private var names: [Int: String] = [:]
    private var ready: [Int: [AppleCatalog.Item]] = [:]

    init(perMinute: Int) { self.perMinute = perMinute }

    func wait(patient: Bool) async {
        let share = patient ? perMinute * 2 / 3 : perMinute
        while !Task.isCancelled {
            let now = Date()
            sent.removeAll { now.timeIntervalSince($0) > 60 }
            guard sent.count >= share else { return sent.append(now) }
            let free = 60 - now.timeIntervalSince(sent[sent.count - share])
            try? await Task.sleep(for: .seconds(max(free, 0.2)))
        }
    }

    func keep(_ items: [AppleCatalog.Item]) {
        for item in items {
            if item.wrapperType == "collection", let id = item.collectionId { collections[id] = item }
            if item.wrapperType == "artist", let id = item.artistId { names[id] = item.artistName }
        }
    }

    func collection(_ id: Int) -> AppleCatalog.Item? { collections[id] }
    func name(of artist: Int) -> String? { names[artist] }

    func keep(discographies: [Int: [AppleCatalog.Item]]) { ready.merge(discographies) { $1 } }

    /// Handed over once: tomorrow's radar asks again.
    func discography(of artist: Int) -> [AppleCatalog.Item]? { ready.removeValue(forKey: artist) }
}
