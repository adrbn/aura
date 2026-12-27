import Foundation

/// What the radar holds for one server: the releases Deezer lists, and which of them the
/// server already has.
struct Radar: Codable {
    let serverId: UUID
    /// Newest first.
    let releases: [RadarRelease]
    let fetched: Date
    /// Release id → the tracks it lends the playlist, for each release the server has.
    let inLibrary: [String: [Song]]
    let matched: Date
    /// Release id → how many of its songs the server still lacks, for each it has only part
    /// of: an album named after the single already here, one whose songs came one by one.
    /// Nil in a radar stored before this was kept, which is matched again in full.
    let lacking: [String: Int]?
    /// Whether a release on the server keeps all its new songs. Nil in a radar stored when it
    /// kept three, which is matched again in full.
    var whole: Bool? = true
    /// The artists the cover is drawn from, set at the daily pass and kept until the next, so
    /// hiding a release doesn't redraw the cover. Nil in a radar stored before it was kept.
    var coverArtists: [ArtistRef]? = nil

    var missing: [RadarRelease] { releases.filter { inLibrary[$0.id] == nil } }

    /// The releases listed under the playlist: those the server lacks, whole or in part.
    var listed: [RadarRelease] { releases.filter { inLibrary[$0.id] == nil || lacking?[$0.id] != nil } }

    /// The playlist: every new song of each release on the server, newest release first.
    var songs: [Song] {
        RadarRules.playlist(releases.compactMap { release in inLibrary[release.id].map { (release: release, songs: $0) } })
    }

    /// The radar's page before its first run, filled in live once the run lands.
    static var emptyMix: Mix {
        Mix(id: "radar", title: String(localized: "Radar"),
            subtitle: String(localized: "New releases from your artists"), songs: [], kind: .radar)
    }

    var mix: Mix {
        Mix(id: "radar", title: String(localized: "Radar"),
            subtitle: String(localized: "New releases from your artists"),
            songs: songs, kind: .radar, coverArtists: coverArtists ?? Self.artists(of: releases))
    }

    /// Each release's artist once, in the radar's order.
    static func artists(of releases: [RadarRelease]) -> [ArtistRef] {
        var seen = Set<String>()
        return releases.map(\.artist).filter { seen.insert($0.id).inserted }
    }
}

/// Release radar: what came out this month from the artists played most on this server.
///
/// Deezer's catalogue says what was released; the server says what is already here. The
/// catalogue part is the heavy one — a discography per artist — so it runs at most once a
/// day. Matching against the server is a handful of calls and reruns every quarter hour, so
/// a release fetched in the meantime moves from "missing" into the playlist.
@MainActor
@Observable
final class RadarService {
    static let shared = RadarService()

    private(set) var radar: Radar?
    /// Releases swiped away. They stay off the radar whatever the next pass finds — only
    /// that release: the artist is still followed, and their next one still shows.
    private(set) var hidden = Set(UserDefaults.standard.stringArray(forKey: hiddenKey) ?? [])
    private static let hiddenKey = "radar_hidden_v1"
    /// Artists no longer followed: none of their releases show, now or on later passes,
    /// however much they're played. Kept with their names, so Settings can list them.
    private(set) var unfollowed: [ArtistRef] = {
        guard let data = UserDefaults.standard.data(forKey: RadarService.unfollowedKey) else { return [] }
        return (try? JSONDecoder().decode([ArtistRef].self, from: data)) ?? []
    }()
    private static let unfollowedKey = "radar_unfollowed_v1"
    /// SoulSync's watchlist as it last answered, by artist: what it downloads by itself. Nil
    /// when it isn't there — the radar then follows the artists it picks alone.
    private(set) var watched: [String: SoulSyncWatchlist.Artist]?
    private var watchAsked = false
    /// Which list the last daily pass followed: a first pass with SoulSync reachable doesn't
    /// wait a day to follow its list.
    private static let followingKey = "radar_following_v1"
    /// Owned here rather than by the screen that asked: a first run takes the best part of a
    /// minute, and leaving Home must not throw it away.
    private var refreshTask: Task<Void, Never>?

    private static let catalogueAge: TimeInterval = 20 * 3600
    /// A cover still missing is asked for whenever the radar is opened, but not more than
    /// once a minute — Deezer may take hours to attach one.
    private static let coverRetry: TimeInterval = 60
    private var coversAsked: Date?
    /// Only the releases still missing are looked for again, so this can be short: a song
    /// fetched outside the app shows up a quarter of an hour after the server lists it.
    private static let libraryAge: TimeInterval = 15 * 60

    /// Deezer's track lists for the releases the server lacks, for their previews. Held for
    /// the session only: a preview's address stops working after a quarter of an hour.
    private(set) var trackLists: [String: TrackList] = [:]
    private var trackListTask: Task<Void, Never>?
    private static let previewAge: TimeInterval = 10 * 60

    struct TrackList {
        let tracks: [DeezerTrack]
        let fetched: Date
    }

    private init() {
        radar = ServerManager.shared.currentServer.flatMap { RadarStore.load(for: $0.id) }.map(Self.inWindow)
    }

    /// The stored radar without what has aged past the window: opened after weeks away, the
    /// page listed October's releases until the day's refresh came back.
    private static func inWindow(_ radar: Radar) -> Radar {
        let window = RadarWindow.range()
        guard radar.releases.contains(where: { !window.contains($0.released) }) else { return radar }
        return Radar(serverId: radar.serverId, releases: radar.releases.filter { window.contains($0.released) },
                     fetched: radar.fetched, inLibrary: radar.inLibrary, matched: radar.matched,
                     lacking: radar.lacking, whole: radar.whole, coverArtists: radar.coverArtists)
    }

    /// The radar for the server on screen, or nil while it is someone else's.
    var current: Radar? {
        guard let radar, radar.serverId == ServerManager.shared.currentServer?.id else { return nil }
        return radar
    }

    /// `force`: a pull on the radar — what the server has is looked up again at once, a song
    /// filed there by hand included.
    func refreshIfNeeded(force: Bool = false) async {
        // One refresh at a time; once it lands, check again — it may have been another
        // server's, the active one having changed meanwhile.
        if let refreshTask { await refreshTask.value }
        guard refreshTask == nil, AppSettings.shared.radarEnabled, !AppSettings.shared.offlineMode,
              let server = ServerManager.shared.currentServer else { return }
        if radar?.serverId != server.id { radar = RadarStore.load(for: server.id).map(Self.inWindow) }
        let now = Date()
        // A radar from before releases were credited in full is asked again at once.
        let staleCatalogue = radar.map {
            now.timeIntervalSince($0.fetched) > Self.catalogueAge || $0.releases.contains { $0.credits == nil }
        } ?? true || SoulSyncWatchlist.isEnabled && UserDefaults.standard.string(forKey: Self.followingKey) == nil
        let staleLibrary = force || radar.map { now.timeIntervalSince($0.matched) > Self.libraryAge || $0.lacking == nil || $0.whole == nil } ?? true
        guard staleCatalogue || staleLibrary else {
            await fillMissingCovers()
            return
        }

        // Clears itself before anyone waiting on it resumes, so they see the way clear.
        let task = Task {
            await refresh(server: server, catalogue: staleCatalogue)
            refreshTask = nil
        }
        refreshTask = task
        await task.value
    }

    // MARK: Previews

    /// Fetches the track lists of the listed releases that have none yet, or one too old to
    /// play from. Callers arriving meanwhile wait for the same run.
    func loadTrackLists() async {
        if let trackListTask { return await trackListTask.value }
        guard let radar = current else { return }
        let now = Date()
        let due = radar.listed.filter { release in
            trackLists[release.id].map { now.timeIntervalSince($0.fetched) > Self.previewAge } ?? true
        }
        guard !due.isEmpty else { return }
        // Eight at a time: one after the other, a radar of forty releases kept Play waiting
        // some ten seconds. Deezer allows fifty requests in five seconds.
        let task = Task {
            await withTaskGroup(of: (String, [DeezerTrack]?).self) { group in
                var pending = due.makeIterator()
                for _ in 0..<8 {
                    guard let release = pending.next() else { break }
                    group.addTask { (release.id, await RadarCatalog.tracks(of: release)) }
                }
                for await (id, tracks) in group {
                    // Deezer out of reach: the release is left out rather than the whole run.
                    if let tracks { trackLists[id] = TrackList(tracks: tracks, fetched: Date()) }
                    if let release = pending.next() {
                        group.addTask { (release.id, await RadarCatalog.tracks(of: release)) }
                    }
                }
            }
            trackListTask = nil
        }
        trackListTask = task
        await task.value
    }

    /// One release's track list: the one at hand while its previews still play, else fetched
    /// again. Nil when Deezer can't be reached.
    func tracks(of release: RadarRelease) async -> [DeezerTrack]? {
        if let list = trackLists[release.id], Date().timeIntervalSince(list.fetched) < Self.previewAge {
            return list.tracks
        }
        guard let tracks = await RadarCatalog.tracks(of: release) else { return nil }
        trackLists[release.id] = TrackList(tracks: tracks, fetched: Date())
        return tracks
    }

    /// Everything the radar plays: all the server's new songs of what it has, a few of
    /// Deezer's previews — the releases' most-played tracks — for the rest, newest release first.
    var queue: [Song] { playlist(of: current?.releases ?? []) }

    /// The radar's queue with one release's songs — all of them, in their own order — where
    /// the release falls among the others, so they run on into the next releases'.
    func queue(playing songs: [Song], of release: RadarRelease) -> [Song] {
        let others = current?.releases.filter { $0.id != release.id } ?? []
        let newer = playlist(of: others.filter { $0.released > release.released })
        let older = playlist(of: others.filter { $0.released <= release.released })
        var seen = Set<String>()
        return (newer + songs + older).filter { seen.insert($0.id).inserted }
    }

    private func playlist(of releases: [RadarRelease]) -> [Song] {
        guard let radar = current else { return [] }
        return RadarRules.playlist(releases.compactMap { release in
            if let songs = radar.inLibrary[release.id] { return (release: release, songs: songs) }
            guard let list = trackLists[release.id] else { return nil }
            let ranked = list.tracks.sorted { ($0.rank ?? 0) > ($1.rank ?? 0) }
            return (release: release, songs: Array(ranked.compactMap { $0.previewSong(of: release) }
                .prefix(RadarRules.previewsPerRelease)))
        })
    }

    /// The release a preview comes from, if the radar still lists it — or Search turned it up.
    func release(of preview: Song) -> RadarRelease? {
        guard preview.isPreview else { return nil }
        let isIt = { (release: RadarRelease) in
            release.title == preview.album && release.artist.libraryId == preview.artistId
        }
        return current?.releases.first(where: isIt) ?? elsewhere.values.first(where: isIt)
    }

    /// Whether this song is from the radar's releases, and from another than the one named.
    func lists(_ song: Song, outside release: String) -> Bool {
        let titles = song.isPreview ? [self.release(of: song)?.title].compactMap { $0 }
            : current?.releases.filter { current?.inLibrary[$0.id]?.contains { $0.id == song.id } == true }.map(\.title) ?? []
        return !titles.isEmpty && !titles.contains(release)
    }

    /// Releases met outside the radar, in Search, so their previews still know where they're
    /// from. Kept for the session.
    @ObservationIgnored private var elsewhere: [String: RadarRelease] = [:]

    func remember(_ releases: [RadarRelease]) {
        for release in releases { elsewhere[release.id] = release }
    }

    /// Looks for one release on the server now, rather than at the next match, and moves it
    /// into the playlist when it's there. Nil while it isn't.
    func lookUp(_ release: RadarRelease) async -> [Song]? {
        guard let server = ServerManager.shared.currentServer else { return nil }
        guard let found = await Self.find(release, among: await Self.albums(of: release, server: server),
                                          server: server) else { return nil }
        let held = await holdings(release, found: found, server: server)
        let songs = RadarRules.newSongs(held.songs, of: release)
        guard !songs.isEmpty else { return nil }
        take(release, songs: songs, lacking: held.lacking)
        return songs
    }

    /// Every song of a release the server has, whatever album it's filed under and whenever
    /// it came in — for its page to tell them from those still to get.
    /// How many of a release's songs the library lacks, matched as its page matches them —
    /// so a count in search is the one its Get button says. Nil when Deezer can't be reached
    /// or the library holds none of it.
    func missingCount(_ release: RadarRelease) async -> Int? {
        guard let tracks = await tracks(of: release) else { return nil }
        let owned = await held(release)
        guard !owned.isEmpty else { return nil }
        return tracks.filter { track in !owned.contains { RadarRules.sameTitle($0.title, track.title) } }.count
    }

    func held(_ release: RadarRelease) async -> [Song] {
        guard let server = ServerManager.shared.currentServer else { return current?.inLibrary[release.id] ?? [] }
        let found = await Self.find(release, among: await Self.albums(of: release, server: server),
                                    server: server) ?? []
        return await holdings(release, found: found, server: server).songs
    }

    /// The songs of a release the server has, from those found for it and the rest filed
    /// elsewhere, and how many it still lacks. Deezer out of reach: what was found is taken
    /// as the whole.
    private func holdings(_ release: RadarRelease, found: [Song],
                          server: ServerConfig) async -> (songs: [Song], lacking: Int) {
        guard let tracks = await tracks(of: release), !tracks.isEmpty else { return (found, 0) }
        return await Self.holdings(release, tracks: tracks, found: found, server: server)
    }

    /// Whether the server has every song of a release now — the album of its name, or its
    /// songs filed under others, as songs fetched one by one are. If so, the release moves
    /// into the playlist rather than waiting for the next match.
    func settle(_ release: RadarRelease) async -> Bool {
        guard let server = ServerManager.shared.currentServer,
              let tracks = await tracks(of: release), !tracks.isEmpty else { return false }
        let found = await Self.find(release, among: await Self.albums(of: release, server: server),
                                    server: server) ?? []
        let held = await Self.holdings(release, tracks: tracks, found: found, server: server)
        guard held.lacking == 0 else { return false }
        take(release, songs: RadarRules.newSongs(held.songs, of: release), lacking: 0)
        return true
    }

    /// A release the server has, into the playlist — while the radar still lists it — and
    /// still under it while `lacking` some of its songs.
    private func take(_ release: RadarRelease, songs: [Song], lacking count: Int) {
        guard !songs.isEmpty, let radar = current, radar.releases.contains(where: { $0.id == release.id })
        else { return }
        var inLibrary = radar.inLibrary
        inLibrary[release.id] = songs
        var lacking = radar.lacking ?? [:]
        lacking[release.id] = count > 0 ? count : nil
        let updated = Radar(serverId: radar.serverId, releases: radar.releases, fetched: radar.fetched,
                            inLibrary: inLibrary, matched: radar.matched, lacking: lacking, whole: radar.whole,
                            coverArtists: radar.coverArtists)
        RadarStore.save(updated)
        self.radar = updated
    }

    /// The artist's albums on the server — none for an artist it doesn't know, as with a
    /// release Search turned up.
    private static func albums(of release: RadarRelease, server: ServerConfig) async -> [Album] {
        guard let id = release.artist.libraryId else { return [] }
        return (try? await SubsonicClient.shared.getArtist(server: server, id: id))?.album ?? []
    }

    /// One of a release's songs on the server, when only that was fetched. Leaves the radar
    /// as it is: the rest of the release is still to be had.
    func lookUp(song title: String, of release: RadarRelease) async -> [Song]? {
        guard let server = ServerManager.shared.currentServer else { return nil }
        return await Self.song(titled: title, by: release.artist.name, server: server).map { [$0] }
    }

    /// The artist's song of that title on the server, on whatever album.
    private static func song(titled title: String, by artist: String, server: ServerConfig) async -> Song? {
        // Title and artist together first: a common title ("Forever") has more songs than one
        // page, and the artist's could sit past it — the fetch card then waited out its limit.
        for (query, count) in [("\(title) \(SongQuery.primaryArtist(artist))", 20), (title, 100)] {
            guard let hits = try? await SubsonicClient.shared.search3(server: server, query: query, artistCount: 0,
                                                                      albumCount: 0, songCount: count) else { continue }
            if let song = RadarRules.matching([title], in: hits.song ?? [], by: artist).first { return song }
        }
        return nil
    }

    /// The songs of a release the server has — those found for it, then the rest wherever
    /// they're filed — and how many of its tracks it still lacks.
    ///
    /// A few missing songs are looked for by title; more at once, by the artist's name in one
    /// search first, so a release that is mostly missing costs one call rather than one a song.
    private static func holdings(_ release: RadarRelease, tracks: [DeezerTrack], found: [Song],
                                 server: ServerConfig) async -> (songs: [Song], lacking: Int) {
        let artist = release.artist.name
        var held = found
        var unheld = RadarRules.unheld(tracks, among: held)
        if unheld.count > 3,
           let hits = try? await SubsonicClient.shared.search3(server: server, query: artist, artistCount: 0,
                                                               albumCount: 0, songCount: 500) {
            held += RadarRules.matching(unheld.map(\.title), in: hits.song ?? [], by: artist)
            unheld = RadarRules.unheld(unheld, among: held)
        }
        if unheld.count <= 3 {
            for track in unheld {
                if let song = await song(titled: track.title, by: artist, server: server) { held.append(song) }
            }
            unheld = RadarRules.unheld(unheld, among: held)
        }
        return (held, unheld.count)
    }

    private func refresh(server: ServerConfig, catalogue staleCatalogue: Bool) async {
        let now = Date()
        var releases: [RadarRelease]
        let fetched: Date
        if staleCatalogue {
            let watchlist = await SoulSyncWatchlist.artists()
            let previous = radar?.releases ?? []
            let found = await AppleCatalog.$patient.withValue(true, operation: { [unfollowed] in
                await Self.findReleases(server: server, previous: previous,
                                        unfollowed: unfollowed, watchlist: watchlist)
            })
            guard let found else {
                // Deezer out of reach: the old radar stays, but not what has aged out of the
                // window — a radar that failed for weeks still listed October in December.
                AppLogger.shared.log("📡 Radar: catalogue refresh failed, keeping the last one", level: .warning)
                if let radar {
                    let pruned = Self.inWindow(radar)
                    if pruned.releases.count != radar.releases.count { RadarStore.save(pruned); self.radar = pruned }
                }
                return
            }
            (releases, fetched) = (found, now)
            watched = watchlist.map(Self.index)
            watchAsked = true
            UserDefaults.standard.set(watchlist == nil ? "radar" : "soulsync", forKey: Self.followingKey)
        } else {
            if !watchAsked {
                watchAsked = true
                watched = await SoulSyncWatchlist.artists().map(Self.index)
            }
            (releases, fetched) = ((radar?.releases ?? []).filter { RadarWindow.range().contains($0.released) },
                                   radar?.fetched ?? now)
        }
        releases = await Self.withCovers(releases)
        // Once a day everything is checked again; in between, only what was still missing,
        // whole or in part.
        let lacked = radar?.lacking
        let known = staleCatalogue || lacked == nil || radar?.whole == nil ? [:]
            : (radar?.inLibrary ?? [:]).filter { lacked?[$0.key] == nil }
        let (matched, lacking) = await match(releases, known: known, server: server)
        // A release whose songs were all on the server long before it came out is one the
        // listener already has under another date: nothing new, nothing missing.
        let heard = Set(matched.filter(\.value.isEmpty).keys)
        let inLibrary = matched.filter { !$0.value.isEmpty }
        let shown = releases.filter { !heard.contains($0.id) && isShown($0) }
        // The cover is redrawn with the catalogue, once a day, and not between.
        let coverArtists = staleCatalogue ? Radar.artists(of: shown)
            : radar?.coverArtists ?? Radar.artists(of: shown)
        let built = Radar(serverId: server.id, releases: shown,
                          fetched: fetched, inLibrary: inLibrary, matched: Date(), lacking: lacking,
                          coverArtists: coverArtists)
        RadarStore.save(built)
        AppLogger.shared.log("📡 Radar: \(built.releases.count) releases, \(inLibrary.count) on the server (\(lacking.count) in part), \(heard.count) already heard")
        if ServerManager.shared.currentServer?.id == server.id { radar = built }
    }

    // MARK: Catalogue

    /// Nil when the server couldn't say who the artists are, or Deezer answered for none of
    /// them — the old radar stays up. An artist Deezer fails on keeps yesterday's releases.
    private static func findReleases(server: ServerConfig, previous: [RadarRelease], unfollowed: [ArtistRef],
                                     watchlist: [SoulSyncWatchlist.Artist]?) async -> [RadarRelease]? {
        let client = SubsonicClient.shared
        guard let frequent = try? await client.getAlbumList2(server: server, type: "frequent", size: 500) else {
            return nil
        }
        let starred = (try? await client.getStarred2(server: server))?.artist ?? []
        let skipped = Set(unfollowed.map(\.id))
        let picks = RadarRules.artists(frequent: frequent.filter { !skipped.contains($0.artistId ?? "") },
                                       starred: starred.filter { !skipped.contains($0.id) })
        let artists = await following(picks, watchlist: watchlist, unfollowed: unfollowed, server: server)
        let window = RadarWindow.range()

        var releases: [RadarRelease] = []
        var seen = Set<Int>()
        var answered = 0
        if await DeezerWatch.shared.isGone() { await AppleCatalog.prepare(artists: artists.map { $0.0.name }) }
        for (artist, deezerId) in artists {
            guard let albums = await discography(of: artist, deezerId: deezerId) else {
                for release in previous where release.artist.id == artist.id && window.contains(release.released)
                    && seen.insert(Int(release.id) ?? 0).inserted {
                    releases.append(release)
                }
                continue
            }
            answered += 1
            // A collaboration lists under each of its artists; the more-played one keeps it.
            for album in RadarRules.fresh(albums, in: window) where seen.insert(album.id).inserted {
                let found = RadarRelease(id: String(album.id), title: album.title, artist: artist,
                                         released: album.release_date ?? "", type: album.record_type ?? "album",
                                         cover: album.cover_medium, link: album.link)
                // Met in the other catalogue before: one release, kept as it was, hidden or not.
                let met = previous.first {
                    $0.artist.id == artist.id && AppleCatalog.isApple($0.id) != AppleCatalog.isApple(found.id)
                        && RadarRules.sameTitle($0.title, found.title)
                }
                releases.append(met ?? found)
            }
        }
        // Deezer down or out of reach: an empty radar would say "nothing new" for a day.
        guard answered > 0 || artists.isEmpty else { return nil }
        return await credited(releases, known: previous).sorted { $0.released > $1.released }
    }

    /// The artists followed: SoulSync's list when it answers, the radar's picks put on it, each
    /// with the Deezer id SoulSync has for them; else the picks alone, looked up by name.
    private static func following(_ picks: [ArtistRef], watchlist: [SoulSyncWatchlist.Artist]?,
                                  unfollowed: [ArtistRef], server: ServerConfig) async -> [(ArtistRef, String?)] {
        guard let watchlist else { return picks.map { ($0, nil) } }
        let library = (try? await SubsonicClient.shared.getArtists(server: server)) ?? []
        let ids = Dictionary(library.map { (SoulSyncWatchlist.key($0.name), $0.id) }, uniquingKeysWith: { first, _ in first })
        let followed = await SoulSyncWatchlist.following(watched: watchlist, picks: picks, library: ids,
                                                         unfollowed: Set(unfollowed.map { SoulSyncWatchlist.key($0.name) }))
        return followed.map { ($0.artist, $0.deezerId) }
    }

    private static func index(_ watchlist: [SoulSyncWatchlist.Artist]) -> [String: SoulSyncWatchlist.Artist] {
        Dictionary(watchlist.map { (SoulSyncWatchlist.key($0.artistName), $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// A release SoulSync will download by itself: its artist is on the list, and the list
    /// takes releases of its kind.
    func isComing(_ release: RadarRelease) -> Bool {
        watched?[SoulSyncWatchlist.key(release.artist.name)]?.fetches(release.type) == true
    }

    /// The releases with all their artists named, asked of Deezer once per release. One
    /// Deezer can't answer for gets none, and shows the artist it was found under.
    private static func credited(_ releases: [RadarRelease], known previous: [RadarRelease]) async -> [RadarRelease] {
        let known = Dictionary(previous.compactMap { release in release.credits.map { (release.id, $0) } },
                               uniquingKeysWith: { first, _ in first })
        var credited: [RadarRelease] = []
        for release in releases {
            var named = release
            if let credits = named.credits ?? known[release.id] {
                named.credits = credits
            } else {
                named.credits = await RadarCatalog.credits(albumId: release.id) ?? []
            }
            credited.append(named)
        }
        return credited
    }

    func hide(_ release: RadarRelease) {
        hidden.insert(release.id)
        UserDefaults.standard.set(Array(hidden), forKey: Self.hiddenKey)
        dropUnshown()
    }

    /// SoulSync stops following them too, and downloading what they put out.
    func unfollow(_ artist: ArtistRef) {
        guard !unfollowed.contains(where: { $0.id == artist.id }) else { return }
        unfollowed.append(artist)
        saveUnfollowed()
        dropUnshown()
        let key = SoulSyncWatchlist.key(artist.name)
        guard let deezerId = watched?[key]?.deezerArtistId ?? Self.deezerId(of: artist) else { return }
        watched?[key] = nil
        Task { await SoulSyncWatchlist.remove(deezerId: deezerId) }
    }

    /// Their releases come back at the next daily pass, not at once: the catalogue is
    /// what's asked again, and it isn't asked more than once a day.
    func follow(_ artist: ArtistRef) {
        unfollowed.removeAll { $0.id == artist.id }
        saveUnfollowed()
        guard watched != nil else { return }
        Task {
            var deezerId = Self.deezerId(of: artist)
            if deezerId == nil, case .found(let id) = await RadarCatalog.artistId(for: artist.name) { deezerId = id }
            guard let deezerId, !AppleCatalog.isApple(deezerId) else { return }
            await SoulSyncWatchlist.add([(deezerId, artist.name)])
        }
    }

    private static func deezerId(of artist: ArtistRef) -> String? {
        artist.id.hasPrefix(ArtistRef.deezerPrefix) ? String(artist.id.dropFirst(ArtistRef.deezerPrefix.count)) : nil
    }

    private func saveUnfollowed() {
        UserDefaults.standard.set(try? JSONEncoder().encode(unfollowed), forKey: Self.unfollowedKey)
    }

    private func isShown(_ release: RadarRelease) -> Bool {
        // By name too: an artist followed before the library had them changes id when it does.
        let name = SoulSyncWatchlist.key(release.artist.name)
        return !hidden.contains(release.id)
            && !unfollowed.contains { $0.id == release.artist.id || SoulSyncWatchlist.key($0.name) == name }
    }

    /// Takes what was just hidden or unfollowed off the radar on screen, without a pass.
    private func dropUnshown() {
        guard let radar else { return }
        // A hidden release leaves the cover as it is; an artist no longer followed leaves it.
        let cover = (radar.coverArtists ?? Radar.artists(of: radar.releases))
            .filter { artist in !unfollowed.contains { $0.id == artist.id } }
        let kept = Radar(serverId: radar.serverId, releases: radar.releases.filter(isShown),
                         fetched: radar.fetched, inLibrary: radar.inLibrary, matched: radar.matched,
                         lacking: radar.lacking, whole: radar.whole, coverArtists: cover)
        RadarStore.save(kept)
        self.radar = kept
    }

    /// Between passes, the covers still missing — so a release listed before it had one
    /// shows it as soon as Deezer does, not at the next quarter-hour pass.
    private func fillMissingCovers() async {
        guard let radar, radar.releases.contains(where: { !$0.hasCover }),
              Date().timeIntervalSince(coversAsked ?? .distantPast) > Self.coverRetry else { return }
        coversAsked = Date()
        let releases = await Self.withCovers(radar.releases)
        guard releases != radar.releases, self.radar?.serverId == radar.serverId,
              self.radar?.matched == radar.matched else { return }
        let covered = Radar(serverId: radar.serverId, releases: releases.filter(isShown),
                            fetched: radar.fetched,
                            inLibrary: radar.inLibrary, matched: radar.matched, lacking: radar.lacking,
                            whole: radar.whole, coverArtists: radar.coverArtists)
        RadarStore.save(covered)
        self.radar = covered
    }

    /// The releases, with the covers Deezer had not attached yet when they were listed. A
    /// release out today can come without one, and the artist's discography keeps saying so
    /// for hours after its own page has it. Asked again on every pass until it comes: one
    /// call each, for those alone.
    private static func withCovers(_ releases: [RadarRelease]) async -> [RadarRelease] {
        var covered: [RadarRelease] = []
        for release in releases {
            guard !release.hasCover, let cover = await RadarCatalog.cover(albumId: release.id) else {
                covered.append(release)
                continue
            }
            var found = release
            found.cover = cover
            covered.append(found)
        }
        return covered
    }

    /// Nil when Deezer couldn't be asked; empty when it doesn't know the artist.
    private static func discography(of artist: ArtistRef, deezerId: String?) async -> [DeezerAlbum]? {
        if let deezerId {
            let albums = await RadarCatalog.albums(artistId: deezerId)
            guard albums == nil, await DeezerWatch.shared.isGone() else { return albums }
        }
        switch await RadarCatalog.artistId(for: artist.name) {
        case .found(let id): return await RadarCatalog.albums(artistId: id)
        case .none: return []
        case .failed: return nil
        }
    }

    // MARK: Library

    /// Which releases the server has, and how many songs it lacks of those it has in part.
    /// A release with no new song is "heard" (an empty entry) only when it's whole: an album
    /// named after a single long on the server is still to get.
    private func match(_ releases: [RadarRelease], known: [String: [Song]],
                       server: ServerConfig) async -> (inLibrary: [String: [Song]], lacking: [String: Int]) {
        var discographies: [String: [Album]] = [:]
        var inLibrary: [String: [Song]] = [:]
        var lacking: [String: Int] = [:]
        for release in releases {
            if let songs = known[release.id] {
                inLibrary[release.id] = songs
                continue
            }
            if discographies[release.artist.id] == nil {
                discographies[release.artist.id] =
                    (try? await SubsonicClient.shared.getArtist(server: server, id: release.artist.id))?.album ?? []
            }
            guard let found = await Self.find(release, among: discographies[release.artist.id] ?? [],
                                              server: server)
            else { continue }
            let held = await holdings(release, found: found, server: server)
            let songs = RadarRules.newSongs(held.songs, of: release)
            if held.lacking > 0 { lacking[release.id] = held.lacking }
            guard !songs.isEmpty || held.lacking == 0 else { continue }
            inLibrary[release.id] = songs
        }
        return (inLibrary, lacking)
    }

    /// The release on the server: an album of the same name by the artist, else one filed
    /// under another credit, else — for a single — the song itself on some other album.
    private static func find(_ release: RadarRelease, among albums: [Album],
                             server: ServerConfig) async -> [Song]? {
        let client = SubsonicClient.shared
        var album = albums.first { RadarRules.sameTitle($0.name, release.title) }
        if album == nil,
           let hits = try? await client.search3(server: server, query: release.title,
                                                artistCount: 0, albumCount: 20, songCount: 0) {
            album = hits.album?.first {
                RadarRules.sameTitle($0.name, release.title) && RadarRules.credits($0.artist, release.artist.name)
            }
        }
        if let album, let full = try? await client.getAlbum(server: server, id: album.id) {
            return full.song ?? []
        }
        guard release.type == "single",
              let hits = try? await client.search3(server: server, query: release.title,
                                                   artistCount: 0, albumCount: 0, songCount: 20) else { return nil }
        let songs = (hits.song ?? []).filter {
            RadarRules.sameTitle($0.title, release.title) && RadarRules.credits($0.artist, release.artist.name)
        }
        return songs.first.map { [$0] }
    }

}

/// Where each server's radar lives between launches. Not tied to the main actor, so removing
/// a server can clear it from wherever that happens.
enum RadarStore {
    /// v2: re-issues and songs already on the server no longer count as new, so a radar
    /// built before is rebuilt rather than kept for the day.
    private static func key(_ serverId: UUID) -> String { "radar_v2_\(serverId.uuidString)" }
    private static func formerKey(_ serverId: UUID) -> String { "radar_v1_\(serverId.uuidString)" }

    static func load(for serverId: UUID) -> Radar? {
        UserDefaults.standard.removeObject(forKey: formerKey(serverId))
        guard let data = UserDefaults.standard.data(forKey: key(serverId)) else { return nil }
        return try? JSONDecoder().decode(Radar.self, from: data)
    }

    static func save(_ radar: Radar) {
        guard let data = try? JSONEncoder().encode(radar) else { return }
        UserDefaults.standard.set(data, forKey: key(radar.serverId))
    }

    static func removeAll(for serverId: UUID) {
        UserDefaults.standard.removeObject(forKey: key(serverId))
        UserDefaults.standard.removeObject(forKey: formerKey(serverId))
    }
}
