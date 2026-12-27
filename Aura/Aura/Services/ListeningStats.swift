import Foundation

/// A retrospective window — a whole year or a single month.
enum WrappedPeriod: Hashable, Codable {
    case year(Int)
    case month(year: Int, month: Int)

    static var currentYear: WrappedPeriod {
        .year(Calendar.current.component(.year, from: Date()))
    }

    static var currentMonth: WrappedPeriod {
        let c = Calendar.current
        let now = Date()
        return .month(year: c.component(.year, from: now), month: c.component(.month, from: now))
    }

    /// Long, human title — "2026" or "June 2026".
    var title: String {
        switch self {
        case .year(let y):
            return String(y)
        case .month(let y, let m):
            let f = DateFormatter()
            // In the interface's language: "Your September 2026 Wrapped", not "Your septembre".
            f.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
            f.dateFormat = "LLLL yyyy"
            var comps = DateComponents()
            comps.year = y; comps.month = m; comps.day = 1
            if let date = Calendar.current.date(from: comps) { return f.string(from: date) }
            return "\(y)"
        }
    }

    /// Compact cover label — "2026" or "June".
    var coverLabel: String {
        switch self {
        case .year(let y): return String(y)
        case .month(let y, let m):
            let f = DateFormatter()
            f.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
            f.dateFormat = "LLLL"
            var comps = DateComponents()
            comps.year = y; comps.month = m; comps.day = 1
            if let date = Calendar.current.date(from: comps) { return f.string(from: date) }
            return title
        }
    }

    /// Short label for the segmented period switcher.
    var pickerLabel: String {
        switch self {
        case .year: return String(localized: "Year")
        case .month: return String(localized: "Month")
        }
    }

    /// The period's first moment.
    func start(calendar: Calendar = .current) -> Date {
        switch self {
        case .year(let y): calendar.date(from: DateComponents(year: y, month: 1, day: 1)) ?? .distantPast
        case .month(let y, let m): calendar.date(from: DateComponents(year: y, month: m, day: 1)) ?? .distantPast
        }
    }

    func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let comps = calendar.dateComponents([.year, .month], from: date)
        switch self {
        case .year(let y):
            return comps.year == y
        case .month(let y, let m):
            return comps.year == y && comps.month == m
        }
    }
}

/// Controls which retrospectives ("Wrapped") are surfaced, and when.
///
/// Edit `offeredPeriods` to gate Wrapped behind specific windows later (e.g. the
/// year recap only in December, a month recap at month-end). For now the
/// `alwaysAvailable` override keeps both year and month visible year-round so the
/// feature can be used/tested in June.
enum WrappedAvailability {
    /// While true, retrospectives are always offered regardless of the date.
    /// False → the date-window logic below (Wrapped surfaces only around the end of
    /// each period). The Home card is additionally gated behind a user setting; the
    /// explicit Settings entry point ignores this and is always reachable.
    static let alwaysAvailable = false

    /// Wrapped ships from 1.13: its story, the Home banner and the gift each December.
    static let released = true

    static func offeredPeriods(now: Date = Date()) -> [WrappedPeriod] {
        if alwaysAvailable { return [.currentYear, .currentMonth] }

        var out: [WrappedPeriod] = []
        let cal = Calendar.current
        let month = cal.component(.month, from: now)
        let day = cal.component(.day, from: now)
        let year = cal.component(.year, from: now)
        // Year in review: available in December, plus January for the year just ended.
        if month == 12 { out.append(.year(year)) }
        else if month == 1 { out.append(.year(year - 1)) }
        // Month in review: first week of the following month → the month just ended.
        if day <= 7, let prev = cal.date(byAdding: .month, value: -1, to: now) {
            out.append(.month(year: cal.component(.year, from: prev),
                              month: cal.component(.month, from: prev)))
        }
        return out
    }

    /// The year a Wrapped opens on when none is asked for: in January, the one just ended.
    static var defaultYear: WrappedPeriod {
        offeredPeriods().first { if case .year = $0 { true } else { false } } ?? .currentYear
    }

    /// The year in review being offered: from December 1st to January 13th. Its gift
    /// sits at the top right of Home and its row at the top of Library until then.
    static func season(now: Date = Date()) -> WrappedPeriod? {
        guard released, !UserDefaults.standard.bool(forKey: offSeasonPreviewKey) else { return nil }
        let cal = Calendar.current
        let year = cal.component(.year, from: now)
        switch (cal.component(.month, from: now), cal.component(.day, from: now)) {
        case (12, _): return .year(year)
        case (1, ..<14): return .year(year - 1)
        default: return nil
        }
    }

    /// The season whose Wrapped was opened: the gift stops moving once it has been.
    static let openedSeasonKey = "wrappedOpenedSeason"
    /// The season whose row was taken out of Library: next season's comes back.
    static let libraryHiddenSeasonKey = "wrappedLibraryHiddenSeason"
    /// Developer option: the app as it is outside the season, banner and gift gone.
    static let offSeasonPreviewKey = "wrappedOffSeasonPreview"
}

/// Aggregated listening statistics for a period — the data behind a Wrapped screen.
struct ListeningStats: Codable {
    /// Where the numbers came from. `.lastfm` is real long-term scrobble history;
    /// `.device` is the app's local play log (accurate only since logging began).
    enum Source: String, Codable { case device, lastfm }

    struct RankedSong: Identifiable, Codable {
        let id: String            // stable list identity (device: server id; Last.fm: synthetic)
        let title: String
        let artist: String
        let coverArt: String?     // Subsonic cover id (device source / resolved)
        let imageURL: String?     // remote image (Last.fm source)
        let plays: Int
        var serverId: String? = nil  // resolved server song id → tap plays it
    }
    struct RankedArtist: Identifiable, Codable {
        var id: String { name }
        let name: String
        let plays: Int
        let minutes: Int
        let imageURL: String?
        var serverId: String? = nil       // resolved server artist id → tap opens it
        var serverCoverArt: String? = nil // resolved server cover (Last.fm drops artist images)
    }
    struct RankedAlbum: Identifiable, Codable {
        var id: String { "\(name)|\(artist)" }
        let name: String
        let artist: String
        let coverArt: String?
        let imageURL: String?
        let plays: Int
        var serverId: String? = nil       // resolved server album id → tap opens it
    }
    struct RankedGenre: Identifiable, Codable {
        var id: String { name }
        let name: String
        let plays: Int
    }

    let period: WrappedPeriod
    let source: Source
    let totalPlays: Int
    let totalMinutes: Int
    let uniqueSongs: Int
    let uniqueArtists: Int
    let topSongs: [RankedSong]
    let topArtists: [RankedArtist]
    let topAlbums: [RankedAlbum]
    let topGenres: [RankedGenre]
    /// Last.fm only — all-time scrobbles and the year the account started.
    let allTimeScrobbles: Int?
    let scrobblingSinceYear: Int?

    var hasData: Bool { totalPlays > 0 || !topArtists.isEmpty }
    var totalHours: Double { Double(totalMinutes) / 60.0 }

    /// A light-hearted "listener type" derived from the dominant genre's energy.
    var personality: String {
        guard let top = topGenres.first else { return String(localized: "The Explorer") }
        let energy = Energy.score(genre: top.name)
        switch energy {
        case ..<0.3: return String(localized: "The Calm Listener")
        case ..<0.55: return String(localized: "The Easy Rider")
        case ..<0.75: return String(localized: "The Groover")
        default: return String(localized: "The Energizer")
        }
    }

    /// The artist a play counts for: the lead of "A feat. B", and of "A • B", which is how
    /// Navidrome joins a song's artists — not an artist of its own with its own count.
    static func lead(_ artist: String) -> String {
        var name = artist
        for sep in [" • ", " / ", "; ", " feat. ", " ft. ", " featuring ", " Feat. ", " Ft. ", " Featuring "] {
            if let r = name.range(of: sep) { name = String(name[..<r.lowerBound]) }
        }
        return name.trimmingCharacters(in: .whitespaces)
    }

    static func compute(from plays: [PlayHistory.PlayRecord], period: WrappedPeriod, source: Source = .device) -> ListeningStats {
        let scoped = plays.filter { period.contains($0.playedAt) && !WrappedHidden.contains($0.artist) }
        // "A feat. B" is A's: a guest doesn't make a new artist.

        // Top songs by play count (representative metadata from the first occurrence).
        var songOrder: [String] = []
        var songCount: [String: Int] = [:]
        var songMeta: [String: PlayHistory.PlayRecord] = [:]
        for p in scoped {
            if songCount[p.songId] == nil { songOrder.append(p.songId); songMeta[p.songId] = p }
            songCount[p.songId, default: 0] += 1
        }
        let topSongs = songOrder
            .sorted { (songCount[$0] ?? 0) > (songCount[$1] ?? 0) }
            .prefix(50)
            .compactMap { id -> RankedSong? in
                guard let meta = songMeta[id] else { return nil }
                // Device play records already carry a real Subsonic song id → playable;
                // a listen the library didn't match ("lb:") is looked up like a scrobble.
                return RankedSong(id: id, title: meta.title, artist: meta.artist,
                                  coverArt: meta.coverArt, imageURL: nil,
                                  plays: songCount[id] ?? 0, serverId: id.hasPrefix("lb:") ? nil : id)
            }

        // Top artists by play count, tie-broken by minutes.
        var artistOrder: [String] = []
        var artistPlays: [String: Int] = [:]
        var artistMinutes: [String: Int] = [:]
        for p in scoped {
            let artist = Self.lead(p.artist)
            if artistPlays[artist] == nil { artistOrder.append(artist) }
            artistPlays[artist, default: 0] += 1
            artistMinutes[artist, default: 0] += p.durationSeconds
        }
        let topArtists = artistOrder
            .sorted {
                let a = artistPlays[$0] ?? 0, b = artistPlays[$1] ?? 0
                return a != b ? a > b : (artistMinutes[$0] ?? 0) > (artistMinutes[$1] ?? 0)
            }
            .prefix(10)
            .map { RankedArtist(name: $0, plays: artistPlays[$0] ?? 0,
                                minutes: (artistMinutes[$0] ?? 0) / 60, imageURL: nil) }

        // Top albums by play count (representative cover/artist from the first play).
        var albumOrder: [String] = []
        var albumCount: [String: Int] = [:]
        var albumMeta: [String: PlayHistory.PlayRecord] = [:]
        for p in scoped {
            guard let album = p.album, !album.isEmpty else { continue }
            // One cover per album on the server, so a compilation stays one album.
            let key = "\(album)|\(p.coverArt ?? p.artist)"
            if albumCount[key] == nil { albumOrder.append(key); albumMeta[key] = p }
            albumCount[key, default: 0] += 1
        }
        let topAlbums = albumOrder
            .sorted { (albumCount[$0] ?? 0) > (albumCount[$1] ?? 0) }
            .prefix(10)
            .compactMap { key -> RankedAlbum? in
                guard let meta = albumMeta[key], let album = meta.album else { return nil }
                return RankedAlbum(name: album, artist: meta.artist, coverArt: meta.coverArt,
                                   imageURL: nil, plays: albumCount[key] ?? 0)
            }

        // Top genres by play count.
        var genreOrder: [String] = []
        var genreCount: [String: Int] = [:]
        for p in scoped {
            guard let g = p.genre, !g.isEmpty else { continue }
            if genreCount[g] == nil { genreOrder.append(g) }
            genreCount[g, default: 0] += 1
        }
        let topGenres = genreOrder
            .sorted { (genreCount[$0] ?? 0) > (genreCount[$1] ?? 0) }
            .prefix(6)
            .map { RankedGenre(name: $0, plays: genreCount[$0] ?? 0) }

        return ListeningStats(
            period: period,
            source: source,
            totalPlays: scoped.count,
            totalMinutes: scoped.reduce(0) { $0 + $1.durationSeconds } / 60,
            uniqueSongs: Set(scoped.map(\.songId)).count,
            uniqueArtists: Set(scoped.map { Self.lead($0.artist) }).count,
            topSongs: Array(topSongs),
            topArtists: Array(topArtists),
            topAlbums: Array(topAlbums),
            topGenres: Array(topGenres),
            allTimeScrobbles: nil,
            scrobblingSinceYear: nil
        )
    }

    /// Build stats from real Last.fm scrobble history.
    static func from(lastfm w: LastfmWrapped, period: WrappedPeriod) -> ListeningStats {
        let topSongs = w.topTracks.filter { !WrappedHidden.contains($0.artist) }.prefix(50).enumerated().map { idx, t in
            RankedSong(id: "\(t.artist)|\(t.name)|\(idx)", title: t.name, artist: t.artist,
                       coverArt: nil, imageURL: t.imageURL, plays: t.playcount)
        }
        let topArtists = w.topArtists.filter { !WrappedHidden.contains($0.name) }.prefix(10).map {
            // Last.fm doesn't expose per-artist listening minutes; leave at 0.
            RankedArtist(name: $0.name, plays: $0.playcount, minutes: 0, imageURL: $0.imageURL)
        }
        let topAlbums = w.topAlbums.filter { !WrappedHidden.contains($0.artist) }.prefix(10).map {
            RankedAlbum(name: $0.name, artist: $0.artist, coverArt: nil,
                        imageURL: $0.imageURL, plays: $0.playcount)
        }
        let topGenres = w.topTags.prefix(6).map { RankedGenre(name: $0.name, plays: $0.count) }

        // Period total ≈ sum of the fetched top tracks' play counts (covers the bulk).
        let periodPlays = w.topTracks.reduce(0) { $0 + $1.playcount }
        // No listening time: the top tracks alone, half of them without a length, gave a
        // figure far under the truth that the story then stated as fact.

        return ListeningStats(
            period: period,
            source: .lastfm,
            totalPlays: periodPlays,
            totalMinutes: 0,
            // True period-wide distinct counts (from @attr total), not the fetch cap.
            uniqueSongs: w.totalTrackCount ?? w.topTracks.count,
            uniqueArtists: w.totalArtistCount ?? w.topArtists.count,
            topSongs: Array(topSongs),
            topArtists: Array(topArtists),
            topAlbums: Array(topAlbums),
            topGenres: Array(topGenres),
            allTimeScrobbles: w.allTimeScrobbles,
            scrobblingSinceYear: w.scrobblingSinceYear
        )
    }

    /// A server entity resolved for one Wrapped row: its id, plus (optionally) a
    /// Subsonic cover-art id to display instead of Last.fm's star placeholder.
    struct Resolved { let serverId: String; let coverArt: String? }

    /// Return a copy with server-resolved ids/cover art merged into the top rows.
    /// Keyed by each ranked item's `id`. Unmatched rows keep their original values.
    func withResolved(songs: [String: Resolved] = [:],
                      albums: [String: Resolved] = [:],
                      artists: [String: Resolved] = [:]) -> ListeningStats {
        let newSongs = topSongs.map { s -> RankedSong in
            guard let r = songs[s.id] else { return s }
            return RankedSong(id: s.id, title: s.title, artist: s.artist,
                              coverArt: r.coverArt ?? s.coverArt, imageURL: s.imageURL,
                              plays: s.plays, serverId: r.serverId)
        }
        let newAlbums = topAlbums.map { a -> RankedAlbum in
            guard let r = albums[a.id] else { return a }
            return RankedAlbum(name: a.name, artist: a.artist,
                               coverArt: r.coverArt ?? a.coverArt, imageURL: a.imageURL,
                               plays: a.plays, serverId: r.serverId)
        }
        let newArtists = topArtists.map { ar -> RankedArtist in
            guard let r = artists[ar.id] else { return ar }
            return RankedArtist(name: ar.name, plays: ar.plays, minutes: ar.minutes,
                                imageURL: ar.imageURL, serverId: r.serverId,
                                serverCoverArt: r.coverArt)
        }
        return ListeningStats(period: period, source: source, totalPlays: totalPlays,
                              totalMinutes: totalMinutes, uniqueSongs: uniqueSongs,
                              uniqueArtists: uniqueArtists, topSongs: newSongs,
                              topArtists: newArtists, topAlbums: newAlbums, topGenres: topGenres,
                              allTimeScrobbles: allTimeScrobbles, scrobblingSinceYear: scrobblingSinceYear)
    }
}

// MARK: - Keeping a retrospective between visits

/// Remembers the last retrospective worked out for each period, so reopening Wrapped
/// shows it at once instead of computing and re-resolving from scratch.
///
/// A retrospective is expensive in a way its appearance hides: the Last.fm source is a
/// network fetch, and either source then resolves its top rows against the server for
/// real cover art. Doing all of that on every visit meant a spinner every time, for
/// numbers that had not meaningfully changed since the last look.
///
/// Kept per server as well as per period — two servers are two libraries and two sets of
/// listening, and the mixes learned that lesson already.
enum WrappedCache {
    private static func key(period: WrappedPeriod, source: ListeningStats.Source) -> String {
        let server = ServerManager.shared.currentServer?.id.uuidString ?? "none"
        return "musika_wrapped_v1_\(server)_\(source.rawValue)_\(period.title)"
    }

    static func load(period: WrappedPeriod, source: ListeningStats.Source) -> ListeningStats? {
        guard let data = UserDefaults.standard.data(forKey: key(period: period, source: source)) else { return nil }
        return try? JSONDecoder().decode(ListeningStats.self, from: data)
    }

    static func save(_ stats: ListeningStats) {
        guard let data = try? JSONEncoder().encode(stats) else { return }
        UserDefaults.standard.set(data, forKey: key(period: stats.period, source: stats.source))
    }
}

// MARK: - Retrospectives saved as playlists

/// Which saved playlists are retrospectives, so Aura can draw them with the same cover
/// the Wrapped screen used instead of a collage of whatever landed at track one.
///
/// Client-side, and it has to be: the Subsonic API has no way to set a playlist's
/// artwork. `updatePlaylist` carries a name, a comment and a visibility flag and nothing
/// else, and a server derives the picture from the songs. So the cover is remembered here
/// and drawn here — inside Aura it looks like the retrospective it is; in the web UI or
/// another client it stays whatever the server made of it.
enum WrappedCovers {
    private static let key = "musika_wrapped_playlist_covers_v1"

    private static var map: [String: WrappedPeriod] {
        get {
            guard let data = UserDefaults.standard.data(forKey: key) else { return [:] }
            return (try? JSONDecoder().decode([String: WrappedPeriod].self, from: data)) ?? [:]
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func remember(playlistId: String, period: WrappedPeriod) {
        var current = map
        current[playlistId] = period
        map = current
    }

    static func period(for playlistId: String) -> WrappedPeriod? { map[playlistId] }

    /// The artists a Wrapped playlist's cover shows: its own songs' artists, most present
    /// first, kept from the last time it was opened. The lead one's photo is the cover.
    private static let artistsKey = "wrapped_playlist_artists_v1"

    static func artists(for playlistId: String) -> [ArtistRef] {
        guard let data = UserDefaults.standard.data(forKey: artistsKey),
              let all = try? JSONDecoder().decode([String: [ArtistRef]].self, from: data) else { return [] }
        return all[playlistId] ?? []
    }

    /// From the playlist's songs, for one saved before the artists were kept with it.
    static func remember(playlistId: String, songs: [Song]) {
        guard map[playlistId] != nil, !songs.isEmpty, artists(for: playlistId).isEmpty else { return }
        remember(playlistId: playlistId, artists: Array(CoverArtists.ranked(songs).prefix(3)))
    }

    /// The year's own top artists, as Wrapped counted them, kept when it's saved.
    static func remember(playlistId: String, artists: [ArtistRef]) {
        guard !artists.isEmpty else { return }
        var all = (UserDefaults.standard.data(forKey: artistsKey))
            .flatMap { try? JSONDecoder().decode([String: [ArtistRef]].self, from: $0) } ?? [:]
        all[playlistId] = Array(artists.prefix(3))
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: artistsKey)
    }

    /// The saved playlist of a period, if it was saved from this iPhone.
    static func playlistId(for period: WrappedPeriod) -> String? {
        map.first { $0.value == period }?.key
    }

    /// The mix that draws a Wrapped playlist's cover: its lead artist's photo, "Wrapped"
    /// over the period.
    static func coverMix(playlistId: String, period: WrappedPeriod, artists: [ArtistRef]) -> Mix {
        Mix(id: "aura.wrapped.\(playlistId)", title: period.coverLabel, subtitle: "",
            songs: [], kind: .retrospective, templateSeed: period.coverLabel, coverArtists: artists)
    }
}

// MARK: - Listening habits

/// When and how someone listened in a period, from this device's own play log (Last.fm
/// keeps no hour of day for its totals). nil fields when there is too little to say.
struct ListeningHabits {
    /// 1 = Sunday … 7 = Saturday, as `Calendar` counts.
    var favoriteWeekday: Int?
    var favoriteHour: Int?
    /// The most days in a row with at least one song.
    var longestStreak: Int
    var activeDays: Int
    /// The most played artist first heard in this period. Only when the log reaches back
    /// before it, or every artist would be a "discovery".
    var discovery: String?
    /// Songs played at each hour of the day, 0 to 23.
    var hourCounts: [Int] = Array(repeating: 0, count: 24)
    /// Songs played each day, keyed by the day's start.
    var dayCounts: [Date: Int] = [:]
    /// Songs played each month, January first; the leader of each month alongside.
    var monthCounts: [Int] = Array(repeating: 0, count: 12)
    var monthArtists: [String?] = Array(repeating: nil, count: 12)
    /// When the play log starts, if after the period does: the counts begin there.
    var since: Date?
    /// The first day of the longest run of days.
    var streakStart: Date?
    /// Minutes of the day listened to the most.
    var bestDayMinutes = 0
    /// The artist whose last two months outweigh the rest of the period the most.
    var risingArtist: String?
    var firstSong: (title: String, artist: String, coverArt: String?)?
    var lastSong: (title: String, artist: String, coverArt: String?)?

    /// A song as these slides show it, with its server id so the story can play it.
    struct Pick { let title: String; let artist: String; let songId: String }
    /// The most played song of each month, January first.
    var monthSongs: [Pick?] = Array(repeating: nil, count: 12)
    /// The most played song between midnight and 5 in the morning.
    var nightSong: Pick?
    /// The top five artists of the period and their running play count at each month's end.
    var raceArtists: [String] = []
    var raceTotals: [[Int]] = []
    /// Artists first heard this period, most played first, with how many there were.
    var newArtists: [String] = []
    var newArtistCount = 0
    /// Played before, silent for half a year before the period, back in it.
    var comebacks: [String] = []
    /// Played before the period and among its most played.
    var loyal: [String] = []
    /// The discovery's most played song, for the music under that slide.
    var discoverySong: String?
    /// The release year the plays lean on (play-weighted median), and the decade most played.
    var medianYear: Int?
    /// Plays by the year their song came out.
    var yearCounts: [Int: Int] = [:]
    /// The most played song from long before the rest: the exception to the listening age.
    var oldFavorite: (pick: Pick, year: Int, plays: Int)?
    /// The period's very first song, and when it played.
    var firstPlay: (pick: Pick, at: Date)?
    var topDecade: Int?
    var decadeSong: String?

    /// Songs played between midnight and 5 in the morning.
    var nightPlays: Int { hourCounts[0..<5].reduce(0, +) }
    var morningPlays: Int { hourCounts[5..<9].reduce(0, +) }
    var totalPlays: Int { hourCounts.reduce(0, +) }

    static func compute(from plays: [PlayHistory.PlayRecord], period: WrappedPeriod,
                        years: [String: Int] = [:],
                        calendar: Calendar = .current) -> ListeningHabits? {
        // Counted by lead artist, as the top artists are.
        let plays = plays.map { p in
            PlayHistory.PlayRecord(songId: p.songId, title: p.title, artist: ListeningStats.lead(p.artist),
                                   album: p.album, genre: p.genre, coverArt: p.coverArt,
                                   durationSeconds: p.durationSeconds, playedAt: p.playedAt, serverId: p.serverId)
        }.filter { !WrappedHidden.contains($0.artist) }
        let scoped = plays.filter { period.contains($0.playedAt) }
        guard scoped.count >= 10 else { return nil }
        func mode(_ values: [Int]) -> Int? {
            Dictionary(values.map { ($0, 1) }, uniquingKeysWith: +).max { $0.value < $1.value }?.key
        }
        let days = Set(scoped.map { calendar.startOfDay(for: $0.playedAt) }).sorted()
        var longest = days.isEmpty ? 0 : 1, run = 1
        var streakStart = days.first, runStart = days.first
        for (a, b) in zip(days, days.dropFirst()) {
            if calendar.dateComponents([.day], from: a, to: b).day == 1 { run += 1 } else { run = 1; runStart = b }
            if run > longest { longest = run; streakStart = runStart }
        }
        // New artists and comebacks only when the log reaches half a year before the
        // period: with a month of history behind it, every old friend reads as new.
        let periodStart = period.start(calendar: calendar)
        let reachesBack = plays.first.map {
            $0.playedAt <= (calendar.date(byAdding: .month, value: -6, to: periodStart) ?? periodStart)
        } ?? false
        var discovery: String?
        if reachesBack, let start = scoped.map(\.playedAt).min() {
            let known = Set(plays.filter { $0.playedAt < start }.map(\.artist))
            let fresh = scoped.filter { !known.contains($0.artist) }.map(\.artist)
            discovery = Dictionary(fresh.map { ($0, 1) }, uniquingKeysWith: +).max { $0.value < $1.value }?.key
        }
        var habits = ListeningHabits(
            favoriteWeekday: mode(scoped.map { calendar.component(.weekday, from: $0.playedAt) }),
            favoriteHour: mode(scoped.map { calendar.component(.hour, from: $0.playedAt) }),
            longestStreak: longest, activeDays: days.count, discovery: discovery)
        habits.streakStart = streakStart
        // The log began inside the period: the story says since when it counts.
        if let first = plays.first?.playedAt, first > periodStart { habits.since = first }
        var dayMinutes: [Date: Int] = [:]
        var monthArtistCounts = Array(repeating: [String: Int](), count: 12)
        for play in scoped {
            habits.hourCounts[calendar.component(.hour, from: play.playedAt)] += 1
            let day = calendar.startOfDay(for: play.playedAt)
            habits.dayCounts[day, default: 0] += 1
            dayMinutes[day, default: 0] += play.durationSeconds / 60
            let month = calendar.component(.month, from: play.playedAt) - 1
            habits.monthCounts[month] += 1
            monthArtistCounts[month][play.artist, default: 0] += 1
        }
        habits.monthArtists = monthArtistCounts.map { $0.max { $0.value < $1.value }?.key }
        habits.bestDayMinutes = dayMinutes.values.max() ?? 0
        let ordered = scoped.sorted { $0.playedAt < $1.playedAt }
        habits.firstSong = ordered.first.map { ($0.title, $0.artist, $0.coverArt) }
        habits.firstPlay = ordered.first.map { (Pick(title: $0.title, artist: $0.artist, songId: $0.songId), $0.playedAt) }
        habits.lastSong = ordered.last.map { ($0.title, $0.artist, $0.coverArt) }
        // Rising: most plays in the last 60 days against what came before, from at least 5.
        if let end = ordered.last?.playedAt, let cut = calendar.date(byAdding: .day, value: -60, to: end) {
            var late: [String: Int] = [:], early: [String: Int] = [:]
            for play in ordered { if play.playedAt >= cut { late[play.artist, default: 0] += 1 } else { early[play.artist, default: 0] += 1 } }
            habits.risingArtist = late.filter { $0.value >= 5 }
                .max { Double($0.value) / Double(early[$0.key, default: 0] + 1) < Double($1.value) / Double(early[$1.key, default: 0] + 1) }?.key
        }
        habits.addPicks(scoped: scoped, all: reachesBack ? plays : scoped, years: years, calendar: calendar)
        return habits
    }

    private static func mostPlayed(_ plays: [PlayHistory.PlayRecord]) -> Pick? {
        var count: [String: Int] = [:]
        for p in plays { count[p.songId, default: 0] += 1 }
        guard let id = count.max(by: { $0.value < $1.value })?.key,
              let p = plays.first(where: { $0.songId == id }) else { return nil }
        return Pick(title: p.title, artist: p.artist, songId: id)
    }

    private static func ranked(_ plays: [PlayHistory.PlayRecord]) -> [(String, Int)] {
        Dictionary(plays.map { ($0.artist, 1) }, uniquingKeysWith: +).sorted { $0.value > $1.value }
    }

    /// Songs of the month, the night song, the race, discoveries and comebacks, the era.
    private mutating func addPicks(scoped: [PlayHistory.PlayRecord], all: [PlayHistory.PlayRecord],
                                   years: [String: Int], calendar: Calendar) {
        let byMonth = Dictionary(grouping: scoped) { calendar.component(.month, from: $0.playedAt) - 1 }
        monthSongs = (0..<12).map { byMonth[$0].flatMap(Self.mostPlayed) }
        nightSong = Self.mostPlayed(scoped.filter { calendar.component(.hour, from: $0.playedAt) < 5 })

        raceArtists = Self.ranked(scoped).prefix(5).map(\.0)
        var running = Dictionary(uniqueKeysWithValues: raceArtists.map { ($0, 0) })
        raceTotals = (0..<12).map { m in
            for p in byMonth[m] ?? [] where running[p.artist] != nil { running[p.artist]! += 1 }
            return raceArtists.map { running[$0] ?? 0 }
        }

        // Only when the log reaches back before the period, or everyone would be new.
        if let start = scoped.map(\.playedAt).min() {
            let before = all.filter { $0.playedAt < start }
            if !before.isEmpty {
                let known = Set(before.map(\.artist))
                let fresh = Self.ranked(scoped.filter { !known.contains($0.artist) })
                newArtistCount = fresh.count
                newArtists = fresh.prefix(3).map(\.0)
                if let first = newArtists.first {
                    discoverySong = Self.mostPlayed(scoped.filter { $0.artist == first })?.songId
                }
                let halfYear = calendar.date(byAdding: .month, value: -6, to: start) ?? start
                let recent = Set(before.filter { $0.playedAt >= halfYear }.map(\.artist))
                comebacks = Self.ranked(scoped.filter { known.contains($0.artist) && !recent.contains($0.artist) })
                    .filter { $0.1 >= 3 }.prefix(3).map(\.0)
                loyal = Self.ranked(scoped.filter { known.contains($0.artist) }).prefix(3).map(\.0)
            }
        }

        let dated = scoped.compactMap { p in years[p.songId].map { (p, $0) } }.filter { $0.1 > 1900 }
        // A third of the plays at least, or the era says more about the tags than the listening.
        if dated.count >= 20, dated.count * 3 >= scoped.count {
            let sorted = dated.map(\.1).sorted()
            medianYear = sorted[sorted.count / 2]
            for (_, year) in dated { yearCounts[year, default: 0] += 1 }
            let old = dated.filter { $0.1 <= sorted[sorted.count / 2] - 15 }
            if let pick = Self.mostPlayed(old.map(\.0)), let year = old.first(where: { $0.0.songId == pick.songId })?.1 {
                let plays = old.filter { $0.0.songId == pick.songId }.count
                if plays >= 3 { oldFavorite = (pick, year, plays) }
            }
            let decades = Dictionary(grouping: dated) { $0.1 / 10 * 10 }
            if let top = decades.max(by: { $0.value.count < $1.value.count }) {
                topDecade = top.key
                decadeSong = Self.mostPlayed(top.value.map(\.0))?.songId
            }
        }
    }
}

/// Artists the listener keeps out of their Wrapped: a child's songs, a partner's, a joke.
/// Kept lowercased; the story and the stats leave them out entirely.
enum WrappedHidden {
    private static let key = "wrapped_hidden_artists"

    static var names: [String] { (UserDefaults.standard.stringArray(forKey: key) ?? []).sorted() }

    static func contains(_ artist: String) -> Bool {
        guard let all = UserDefaults.standard.stringArray(forKey: key), !all.isEmpty else { return false }
        return all.contains(ListeningStats.lead(artist).lowercased())
    }

    static func toggle(_ artist: String) {
        let name = ListeningStats.lead(artist).lowercased()
        var all = UserDefaults.standard.stringArray(forKey: key) ?? []
        if let i = all.firstIndex(of: name) { all.remove(at: i) } else { all.append(name) }
        UserDefaults.standard.set(all, forKey: key)
    }
}
