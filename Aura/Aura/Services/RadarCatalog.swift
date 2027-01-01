import Foundation

/// A release the radar found: out recently, by an artist in the library.
struct RadarRelease: Codable, Hashable, Identifiable {
    /// Deezer's album id.
    let id: String
    let title: String
    /// The artist as the library knows them, so the release can be matched and the cover can
    /// find their photo.
    let artist: ArtistRef
    /// `yyyy-MM-dd`, as Deezer gives it — sorts as text.
    let released: String
    /// Deezer's `record_type`: album, ep, single or compile.
    let type: String
    /// Nil, or an address with no picture in it, for a release listed before Deezer had
    /// attached its cover — asked for again until it comes (`RadarService`).
    var cover: String?
    let link: String?
    /// Everyone Deezer credits it to, its main artist first — the radar files a collaboration
    /// under whichever of its artists is played most. Nil on a radar built before it was
    /// asked; empty when Deezer couldn't say.
    var credits: [String]? = nil

    /// The release's artists as it credits them — "John Summit, The Chainsmokers & Ilsey" —
    /// the same on the radar, on its page and in the player.
    var byline: String {
        guard let credits, let last = credits.last else { return artist.name }
        return credits.count == 1 ? last : credits.dropLast().joined(separator: ", ") + " & " + last
    }

    /// Whether `name` is one of the release's artists.
    func isBy(_ name: String) -> Bool {
        (credits?.isEmpty == false ? credits! : [artist.name])
            .contains { SongQuery.fold($0) == SongQuery.fold(name) }
    }

    var typeLabel: String {
        switch type {
        case "single": return String(localized: "Single")
        case "ep": return String(localized: "EP")
        case "compile": return String(localized: "Compilation")
        default: return String(localized: "Album")
        }
    }

    var releaseDate: Date? { RadarWindow.formatter.date(from: released) }

    /// Whether the cover points at a picture. Deezer lists a release out today before it has
    /// one, with no address or one whose image id is blank (`/images/cover//…`), which leads
    /// to its grey stand-in.
    var hasCover: Bool {
        guard let cover, !cover.isEmpty else { return false }
        return !cover.contains("/cover//")
    }

    /// Deezer's medium cover is 250 px, soft full-screen; the same picture comes larger.
    var linkTitle: LocalizedStringResource {
        link?.contains("apple.com") == true ? "Open in Apple Music" : "Open in Deezer"
    }

    var largeCover: String? {
        guard hasCover else { return nil }
        return cover.map(RadarCatalog.enlarged)
    }
}

// MARK: - Pure rules

/// Which days count as "new".
enum RadarWindow {
    static let days = 30

    static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// The first and last day of the window ending `now`, as Deezer writes dates. Tomorrow's
    /// pre-release stays out: the radar reports what can be listened to.
    static func range(now: Date = Date(), days: Int = days) -> ClosedRange<String> {
        let start = Calendar(identifier: .gregorian).date(byAdding: .day, value: -days, to: now) ?? now
        return formatter.string(from: start)...formatter.string(from: now)
    }
}

enum RadarRules {
    /// Whether a Deezer preview address has run out, or will within `margin` — read from the
    /// `exp=` stamp Deezer signs it with, a quarter of an hour after handing it out. An
    /// address without one doesn't expire.
    static func previewExpired(_ address: String, now: Date = Date(), margin: TimeInterval = 45) -> Bool {
        guard let range = address.range(of: #"exp=\d+"#, options: .regularExpression),
              let stamp = TimeInterval(address[range].dropFirst(4)) else { return false }
        return now.timeIntervalSince1970 + margin >= stamp
    }

    /// Artists followed, most-played first.
    static let artistLimit = 80
    /// Of which at least this many come from plays, whatever the favourites.
    static let playedFloor = 60
    /// Newest releases kept per artist, so a remix spree doesn't bury everyone else.
    static let perArtist = 3
    /// Previews a release the server lacks lends to the playlist — a taste of it. One on the
    /// server plays whole.
    static let previewsPerRelease = 3

    /// The artists to follow: the most-played album artists, then favourites, then more of
    /// the most-played. Credits that run several artists together, and "Various Artists",
    /// are left out — each real artist has a row of their own.
    static func artists(frequent: [Album], starred: [Artist], limit: Int = artistLimit,
                        playedFloor: Int = playedFloor) -> [ArtistRef] {
        var plays: [String: Int] = [:]
        var names: [String: String] = [:]
        var order: [String] = []
        for album in frequent {
            guard let id = album.artistId, !id.isEmpty, let name = album.artist, isSingleArtist(name) else { continue }
            if plays[id] == nil { order.append(id) }
            plays[id, default: 0] += album.playCount ?? 0
            names[id] = name
        }
        let played = order.enumerated()
            .sorted { a, b in
                let (pa, pb) = (plays[a.element] ?? 0, plays[b.element] ?? 0)
                return pa != pb ? pa > pb : a.offset < b.offset
            }
            .map { ArtistRef(id: $0.element, name: names[$0.element] ?? "") }

        var picked = Array(played.prefix(playedFloor))
        var seen = Set(picked.map(\.id))
        for artist in starred where picked.count < limit && isSingleArtist(artist.name) {
            if seen.insert(artist.id).inserted { picked.append(ArtistRef(id: artist.id, name: artist.name)) }
        }
        for artist in played.dropFirst(playedFloor) where picked.count < limit {
            if seen.insert(artist.id).inserted { picked.append(artist) }
        }
        return picked
    }

    static func isSingleArtist(_ name: String) -> Bool {
        let folded = SongQuery.fold(name).trimmingCharacters(in: .whitespaces)
        guard !folded.isEmpty, !name.contains("•"), !name.contains(", ") else { return false }
        return !["various artists", "[unknown artist]", "unknown artist"].contains(folded)
    }

    /// How long before a release the server may have its songs and they still count as new:
    /// an album leaks a week or two early; one on the server for months is an older release.
    static let earlyDays = 14

    /// An artist's releases inside the window, newest first, at most `perArtist` — less the
    /// re-issues, which Deezer dates as new.
    static func fresh(_ albums: [DeezerAlbum], in window: ClosedRange<String>,
                      perArtist: Int = perArtist) -> [DeezerAlbum] {
        Array(albums
            .filter { $0.release_date.map(window.contains) ?? false }
            .filter { !isReissue($0, in: albums) }
            .sorted { ($0.release_date ?? "") > ($1.release_date ?? "") }
            .prefix(perArtist))
    }

    /// Whether the discography has this title out before — or the same day, listed first, as
    /// with an explicit and a clean copy. A single out ahead of the album named after it
    /// announces the album; it doesn't make it old.
    static func isReissue(_ album: DeezerAlbum, in discography: [DeezerAlbum]) -> Bool {
        guard let date = album.release_date else { return false }
        return discography.contains { other in
            guard other.id != album.id, let otherDate = other.release_date,
                  sameTitle(other.title, album.title),
                  other.record_type != "single" || album.record_type == "single" else { return false }
            return otherDate < date || (otherDate == date && other.id < album.id)
        }
    }

    /// The songs of a release that came to the server with it: one added long before is from
    /// an older release of the same name, or an earlier single — already heard.
    static func newSongs(_ songs: [Song], of release: RadarRelease, earlyDays: Int = earlyDays) -> [Song] {
        guard let date = release.releaseDate,
              let start = Calendar(identifier: .gregorian).date(byAdding: .day, value: -earlyDays, to: date)
        else { return songs }
        let cutoff = RadarWindow.formatter.string(from: start)
        // ISO 8601 begins with the day, so the two compare as text.
        return songs.filter { song in song.created.map { String($0.prefix(10)) >= cutoff } ?? true }
    }

    /// A title reduced to its words: case, accents, ligatures, punctuation and the store's
    /// " - Single" / " - EP" suffixes don't stop a release matching the album on the server.
    static func normalized(_ title: String) -> String {
        // Featured artists dropped: Deezer writes "Chalk feat. Jim-E Stack" where the file
        // has "Chalk" and the guest in its artist tag.
        var s = SongQuery.fold(SongQuery.cleanTitle(title)).trimmingCharacters(in: .whitespaces)
        for suffix in [" - single", " - ep"] where s.hasSuffix(suffix) {
            s = String(s.dropLast(suffix.count))
        }
        return SongQuery.plainWords(s)
    }

    static func sameTitle(_ a: String, _ b: String) -> Bool {
        let (na, nb) = (normalized(a), normalized(b))
        // A title of punctuation only (Bon Iver's "...") normalises to nothing: compare it
        // as written, or the song read as missing from an album that has it.
        if na.isEmpty && nb.isEmpty {
            let (ra, rb) = (a.trimmingCharacters(in: .whitespaces), b.trimmingCharacters(in: .whitespaces))
            return !ra.isEmpty && ra.replacingOccurrences(of: "…", with: "...") == rb.replacingOccurrences(of: "…", with: "...")
        }
        return !na.isEmpty && na == nb
    }

    /// Whether a credit names the artist — the whole credit, or one of the artists it runs
    /// together. Names are compared whole: "Air" is not in "Sinclair", nor in "Air Supply".
    static func credits(_ credit: String?, _ artist: String) -> Bool {
        let name = normalized(artist)
        guard let credit, !name.isEmpty else { return false }
        return SongQuery.creditedNames(credit).contains { normalized($0) == name }
    }

    /// The tracks of a release no song on the server is titled after: what's still to get.
    static func unheld(_ tracks: [DeezerTrack], among songs: [Song]) -> [DeezerTrack] {
        tracks.filter { track in !songs.contains { sameTitle($0.title, track.title) } }
    }

    /// The artist's song for each title, among songs a search turned up — one a title, and
    /// none for a title no song of theirs carries.
    static func matching(_ titles: [String], in songs: [Song], by artist: String) -> [Song] {
        let theirs = songs.filter { credits($0.artist, artist) }
        return titles.compactMap { title in theirs.first { sameTitle($0.title, title) } }
    }

    /// Everything each release lends to the playlist, newest release first, no song twice.
    static func playlist(_ tracks: [(release: RadarRelease, songs: [Song])]) -> [Song] {
        var seen = Set<String>()
        return tracks
            .sorted { $0.release.released > $1.release.released }
            .flatMap(\.songs)
            .filter { seen.insert($0.id).inserted }
    }
}

// MARK: - Deezer

struct DeezerAlbum: Decodable, Hashable {
    let id: Int
    let title: String
    let release_date: String?
    let record_type: String?
    let cover_medium: String?
    let link: String?
}

/// A track of a Deezer release, with its thirty-second preview.
struct DeezerTrack: Decodable, Hashable, Identifiable {
    struct Credit: Decodable, Hashable {
        let name: String
    }

    let id: Int
    let title: String
    let duration: Int?
    /// An MP3 of thirty seconds on Deezer's CDN; empty when the rights holder allows none.
    let preview: String?
    let track_position: Int?
    /// Set on an album's track list; nil from search and top-track results.
    var disk_number: Int? = nil
    /// Deezer's popularity score, for the tracks a release leads with.
    let rank: Int?
    let artist: Credit?

    /// The disc to head this track with: on the first track of each disc of a release
    /// that has more than one, nil otherwise.
    static func discHeading(_ tracks: [DeezerTrack], at index: Int) -> Int? {
        guard Set(tracks.compactMap(\.disk_number)).count > 1, let disc = tracks[index].disk_number,
              index == 0 || tracks[index - 1].disk_number != disc else { return nil }
        return disc
    }

    var previewURL: URL? {
        guard let preview, !preview.isEmpty, let url = URL(string: preview), url.scheme == "https" else { return nil }
        return url
    }

    /// The track as a song the player can queue: its preview for a stream, the release's
    /// cover, and the artist as the library knows them, so Now Playing can go to them.
    func previewSong(of release: RadarRelease) -> Song? {
        guard let previewURL else { return nil }
        // A song by the release's own artists is credited like the release; one of a
        // compilation keeps its own.
        let credit = artist.map(\.name).flatMap { release.isBy($0) ? nil : $0 } ?? release.byline
        return Song(id: "deezer-\(id)", title: title, album: release.title,
                    artist: credit, albumId: nil, artistId: release.artist.libraryId,
                    artists: nil, track: track_position, year: Int(release.released.prefix(4)), genre: nil,
                    coverArt: release.largeCover, duration: Self.previewLength, bitRate: nil, suffix: previewURL.pathExtension,
                    contentType: RadarCatalog.previewType(previewURL), isDir: false, starred: nil, size: nil, path: nil, playCount: nil,
                    mediaType: "song", explicit: nil, created: nil, replayGain: nil,
                    preview: previewURL.absoluteString)
    }

    /// Deezer's previews all run thirty seconds.
    static let previewLength = 30
}

/// A song Deezer's search turned up, with the release it's from.
struct DeezerHit: Decodable, Hashable, Identifiable {
    struct Artist: Decodable, Hashable {
        let id: Int
        let name: String
    }
    struct Release: Decodable, Hashable {
        let id: Int
        let title: String
        let cover_medium: String?
    }

    let id: Int
    let title: String
    let duration: Int?
    let preview: String?
    let rank: Int?
    let artist: Artist
    let album: Release

    var track: DeezerTrack {
        DeezerTrack(id: id, title: title, duration: duration, preview: preview, track_position: nil,
                    rank: rank, artist: DeezerTrack.Credit(name: artist.name))
    }
}

/// A release Deezer's search turned up.
struct DeezerAlbumHit: Decodable, Hashable, Identifiable {
    let id: Int
    let title: String
    let cover_medium: String?
    let record_type: String?
    let link: String?
    let nb_tracks: Int?
    let artist: DeezerHit.Artist
}

/// Deezer's public catalogue, for the artists' discographies. Keyless, and paced by
/// `DeezerPacer` with the covers' artist photos.
enum RadarCatalog {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    private struct Search: Decodable {
        struct Hit: Decodable {
            let id: Int
            let name: String
            let nb_fan: Int?
        }
        let data: [Hit]?
    }

    private struct Albums: Decodable {
        let data: [DeezerAlbum]?
    }

    private struct Tracks: Decodable {
        let data: [DeezerTrack]?
    }

    /// Answers kept between launches: a name either has a Deezer id or is known to have none.
    /// A failed call is never written here — it says nothing about the artist.
    private static let idsKey = "radar_deezer_artist_ids_v1"

    enum Lookup: Equatable {
        case found(String)
        case none
        case failed
    }

    static func artistId(for name: String) async -> Lookup {
        if await DeezerWatch.shared.isGone() { return await AppleCatalog.artistId(named: name) }
        if let proven = await ArtistIdentity.known(name) { return .found(proven.deezerId) }
        let key = SongQuery.fold(name).trimmingCharacters(in: .whitespaces)
        if let known = (UserDefaults.standard.dictionary(forKey: idsKey) as? [String: String])?[key] {
            return known.isEmpty ? .none : .found(known)
        }
        // Several artists can share a name; the one with the following is the one people mean.
        guard let namesakes = await artists(named: name) else {
            return await DeezerWatch.shared.isGone() ? await AppleCatalog.artistId(named: name) : .failed
        }
        let id = namesakes.first?.id
        var ids = (UserDefaults.standard.dictionary(forKey: idsKey) as? [String: String]) ?? [:]
        ids[key] = id ?? ""
        UserDefaults.standard.set(ids, forKey: idsKey)
        return id.map(Lookup.found) ?? .none
    }

    /// Every artist of that name, the best-followed first.
    static func artists(named name: String) async -> [(id: String, name: String, fans: Int)]? {
        var components = URLComponents(string: "https://api.deezer.com/search/artist")
        components?.queryItems = [URLQueryItem(name: "q", value: name), URLQueryItem(name: "limit", value: "10")]
        guard let url = components?.url, let search: Search = await fetch(url) else { return nil }
        return search.data?.filter { SongQuery.fold($0.name) == SongQuery.fold(name) }
            .map { (String($0.id), $0.name, $0.nb_fan ?? 0) }
            .sorted { $0.2 > $1.2 }
    }

    /// What an artist released, albums and best-known songs.
    static func titles(artistId: String) async -> [String]? {
        struct Songs: Decodable { struct Song: Decodable { let title: String }; let data: [Song]? }
        guard let albums = await albums(artistId: artistId),
              let url = URL(string: "https://api.deezer.com/artist/\(artistId)/top?limit=100"),
              let songs: Songs = await fetch(url) else { return nil }
        return albums.map(\.title) + (songs.data ?? []).map(\.title)
    }

    /// The artist's whole discography. Deezer groups it by type rather than date, so there is
    /// no asking for "the latest" — the window is applied by the caller.
    static func albums(artistId: String) async -> [DeezerAlbum]? {
        if AppleCatalog.isApple(artistId) { return await AppleCatalog.albums(artistId: artistId) }
        guard let url = URL(string: "https://api.deezer.com/artist/\(artistId)/albums?limit=300"),
              let albums: Albums = await fetch(url) else { return nil }
        return albums.data
    }

    private struct AlbumCredits: Decodable {
        struct Contributor: Decodable {
            let name: String
            let role: String?
        }
        let artist: DeezerTrack.Credit?
        let contributors: [Contributor]?
    }

    /// Everyone a release is by, its main artist first: an artist's discography lists the
    /// collaborations they're in, while the release's own page names all its artists.
    static func credits(albumId: String) async -> [String]? {
        if AppleCatalog.isApple(albumId) { return await AppleCatalog.credits(albumId: albumId) }
        guard Int(albumId) != nil, let url = URL(string: "https://api.deezer.com/album/\(albumId)"),
              let album: AlbumCredits = await fetch(url) else { return nil }
        let main = (album.contributors ?? []).filter { ($0.role ?? "Main") == "Main" }.map(\.name)
        let names = main.isEmpty ? [album.artist?.name].compactMap { $0 } : main
        return names.enumerated().filter { names.firstIndex(of: $0.element) == $0.offset }.map(\.element)
    }

    private struct AlbumDate: Decodable {
        let release_date: String?
    }

    /// A release's date (`yyyy-MM-dd`), from its own page: search results come without one.
    static func releaseDate(albumId: String) async -> String? {
        if AppleCatalog.isApple(albumId) { return await AppleCatalog.releaseDate(albumId: albumId) }
        guard Int(albumId) != nil, let url = URL(string: "https://api.deezer.com/album/\(albumId)"),
              let album: AlbumDate = await fetch(url) else { return nil }
        return album.release_date
    }

    private struct AlbumCover: Decodable {
        let cover_medium: String?
    }

    /// A release's cover, from its own page — nil while Deezer still has none for it.
    static func cover(albumId: String) async -> String? {
        if AppleCatalog.isApple(albumId) { return await AppleCatalog.cover(albumId: albumId) }
        guard Int(albumId) != nil, let url = URL(string: "https://api.deezer.com/album/\(albumId)"),
              let album: AlbumCover = await fetch(url),
              let cover = album.cover_medium, !cover.isEmpty, !cover.contains("/cover//") else { return nil }
        return cover
    }

    /// A release's tracks in order. Asked when the release is opened: the previews' links
    /// carry a token that expires, so they are never kept.
    static func tracks(albumId: String) async -> [DeezerTrack]? {
        if AppleCatalog.isApple(albumId) { return await AppleCatalog.tracks(albumId: albumId) }
        guard Int(albumId) != nil,
              let url = URL(string: "https://api.deezer.com/album/\(albumId)/tracks?limit=200"),
              let tracks: Tracks = await fetch(url) else { return nil }
        return tracks.data ?? []
    }

    /// The same for a release met while Deezer answered, found by name once it no longer does.
    static func tracks(of release: RadarRelease) async -> [DeezerTrack]? {
        if let tracks = await tracks(albumId: release.id) { return tracks }
        guard !AppleCatalog.isApple(release.id), await DeezerWatch.shared.isGone(),
              let id = await AppleCatalog.albumId(titled: release.title, by: release.artist.name) else { return nil }
        return await AppleCatalog.tracks(albumId: id)
    }

    /// An artist's most-played tracks on Deezer. Nil when Deezer can't be reached.
    static func topTracks(artistId: String, limit: Int = 20) async -> [DeezerHit]? {
        if AppleCatalog.isApple(artistId) { return await AppleCatalog.topTracks(artistId: artistId, limit: limit) }
        guard Int(artistId) != nil,
              let url = URL(string: "https://api.deezer.com/artist/\(artistId)/top?limit=\(limit)"),
              let page: Page<DeezerHit> = await fetch(url) else { return nil }
        return page.data ?? []
    }

    /// Artists Deezer's listeners pair with this one. Nil when Deezer can't be reached.
    static func related(artistId: String, limit: Int = 10) async -> [DeezerHit.Artist]? {
        guard Int(artistId) != nil,
              let url = URL(string: "https://api.deezer.com/artist/\(artistId)/related?limit=\(limit)"),
              let page: Page<DeezerHit.Artist> = await fetch(url) else { return nil }
        return page.data ?? []
    }

    /// What Deezer's catalogue holds for a search, most relevant first. Nil when Deezer
    /// can't be reached.
    static func search(_ query: String) async -> (songs: [DeezerHit], albums: [DeezerAlbumHit])? {
        guard let songsURL = searchURL("search", query: query, limit: 15),
              let albumsURL = searchURL("search/album", query: query, limit: 25) else { return nil }
        async let songs: Page<DeezerHit>? = fetch(songsURL)
        async let albums: Page<DeezerAlbumHit>? = fetch(albumsURL)
        guard let found = await songs else {
            return await DeezerWatch.shared.isGone() ? await AppleCatalog.search(query) : nil
        }
        return (found.data ?? [], await albums?.data ?? [])
    }

    private static func searchURL(_ path: String, query: String, limit: Int) -> URL? {
        var components = URLComponents(string: "https://api.deezer.com/\(path)")
        components?.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: "\(limit)")]
        return components?.url
    }

    private struct Page<Item: Decodable>: Decodable {
        let data: [Item]?
    }

    private struct TrackRelease: Decodable {
        struct Album: Decodable {
            let id: Int
            let title: String
            let cover_medium: String?
            let release_date: String?
        }
        let album: Album
        let artist: DeezerHit.Artist
    }

    /// The release a track is on, for a preview met outside the radar. Its artist is filed
    /// under Deezer's id, as the preview carries no library artist to match.
    static func release(ofTrack trackId: String, like song: Song? = nil) async -> RadarRelease? {
        if AppleCatalog.isApple(trackId) { return await AppleCatalog.release(ofTrack: trackId) }
        guard Int(trackId) != nil, let url = URL(string: "https://api.deezer.com/track/\(trackId)") else { return nil }
        guard let track: TrackRelease = await fetch(url) else {
            guard let id = await appleTrack(like: song) else { return nil }
            return await AppleCatalog.release(ofTrack: id)
        }
        return RadarRelease(id: String(track.album.id), title: track.album.title,
                            artist: ArtistRef(id: ArtistRef.deezerPrefix + String(track.artist.id),
                                              name: track.artist.name),
                            released: track.album.release_date ?? "", type: "album",
                            cover: track.album.cover_medium, link: nil)
    }

    /// One track's preview address, freshly signed.
    static func previewAddress(trackId: String, like song: Song? = nil) async -> String? {
        if AppleCatalog.isApple(trackId) { return await AppleCatalog.previewAddress(trackId: trackId) }
        guard Int(trackId) != nil, let url = URL(string: "https://api.deezer.com/track/\(trackId)") else { return nil }
        guard let track: DeezerTrack = await fetch(url) else {
            guard let id = await appleTrack(like: song) else { return nil }
            return await AppleCatalog.previewAddress(trackId: id)
        }
        return track.previewURL?.absoluteString
    }

    /// Apple's number for a preview kept under Deezer's, once Deezer no longer answers.
    private static func appleTrack(like song: Song?) async -> String? {
        guard let song, let artist = song.artist, await DeezerWatch.shared.isGone() else { return nil }
        return await AppleCatalog.trackId(titled: song.title, by: artist)
    }

    /// Deezer's previews are MP3, Apple's M4A.
    static func previewType(_ address: URL) -> String {
        address.pathExtension == "m4a" ? "audio/mp4" : "audio/mpeg"
    }

    /// A catalogue's 250-pixel cover, at the size that fills the screen.
    static func enlarged(_ cover: String) -> String {
        cover.replacingOccurrences(of: "/250x250-", with: "/1000x1000-")
            .replacingOccurrences(of: "/250x250bb", with: "/1000x1000bb")
    }

    /// The way back, for a list: a preview's song carries the large cover, and thirty of those
    /// drawn as thumbnails were 5 MB to download and filled the memory kept for covers.
    static func fitted(_ cover: String, size: Int) -> String {
        size > ArtworkCache.thumbSize ? cover : cover.replacingOccurrences(of: "/1000x1000", with: "/250x250")
    }

    /// Over quota, Deezer answers 200 with an error object and no `data`; that gets one retry
    /// once the quota window has passed.
    private static func fetch<T: Decodable>(_ url: URL) async -> T? {
        guard await !DeezerWatch.shared.isGone() else { return nil }
        for attempt in 0..<2 {
            await DeezerPacer.shared.wait()
            do {
                let (data, response) = try await session.data(from: url)
                let code = errorCode(data)
                guard (response as? HTTPURLResponse)?.statusCode == 200, !(code.map(isRefusal) ?? false) else {
                    await DeezerWatch.shared.failed()
                    return nil
                }
                if let decoded = try? JSONDecoder().decode(T.self, from: data), code != 4 {
                    return decoded
                }
                guard attempt == 0, code == 4 else { return nil }
                try await Task.sleep(for: .seconds(5))
            } catch {
                AppLogger.shared.log("⚠️ Radar: Deezer call failed: \(error.localizedDescription)", level: .debug)
                if !Task.isCancelled { await DeezerWatch.shared.failed() }
                return nil
            }
        }
        return nil
    }

    static func isQuotaError(_ data: Data) -> Bool { errorCode(data) == 4 }

    private static func errorCode(_ data: Data) -> Int? {
        struct Failure: Decodable { struct Body: Decodable { let code: Int? }; let error: Body? }
        return (try? JSONDecoder().decode(Failure.self, from: data))?.error?.code
    }

    /// An error about who asks rather than what is asked. Over quota (4), a wrong question
    /// (500, 501, 600) and nothing found (800) come from a catalogue that still answers.
    private static func isRefusal(_ code: Int) -> Bool { ![4, 500, 501, 600, 800].contains(code) }

}

/// Deezer allows 50 API calls per 5 seconds, per client. The radar and the covers' artist
/// photos both call it, each in its own lane with its own share of that budget.
///
/// One queue for both put a cover's photo behind the radar's whole run — a hundred and more
/// lookups when it asks every release for its artists — so the covers on screen came up
/// flat for minutes, and the lookups that ran into the quota never came back.
actor DeezerPacer {
    /// The radar, the release pages and the catalogue search: 5 calls a second.
    static let shared = DeezerPacer(spacing: .milliseconds(200))
    /// The covers' artist photos, which someone is looking at: 4 a second. Both lanes
    /// together stay under Deezer's 10.
    static let photos = DeezerPacer(spacing: .milliseconds(250))

    private let spacing: Duration
    private var next = ContinuousClock.now

    init(spacing: Duration) {
        self.spacing = spacing
    }

    /// Returns when the caller's slot comes. Slots are handed out in order of asking.
    func wait() async {
        let now = ContinuousClock.now
        let slot = max(now, next)
        next = slot + spacing
        if slot > now { try? await Task.sleep(until: slot, clock: .continuous) }
    }
}
