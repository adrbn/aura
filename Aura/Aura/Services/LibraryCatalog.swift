#if os(iOS)
import SwiftUI

/// The library as the watch and the car browse it: what the phone's Home makes for you, the
/// playlists, search, and what's in each — answered from what the phone already has where it
/// can, from the server where it must — and played as the phone plays it.
@MainActor
enum LibraryCatalog {
    /// A long list stays a small message: the watch shows this many songs of a collection.
    private static let listed = 100
    /// Pixels a side: a 36 pt row's cover and a 60 pt header's, at the watch's scale.
    private static let coverSide: CGFloat = 120

    /// Songs the watch has been shown, so one it plays on its own — a search result — is the
    /// phone's own song, not a copy rebuilt from a name.
    private static var shown: [String: Song] = [:]

    private static let player = AudioPlayer.shared

    static func answer(_ request: WatchRequest) async -> [String: Any] {
        switch request {
        case .shelf: return reply(await shelf())
        case .open(let item): return reply(await listing(of: item))
        case .search(let query): return reply(await search(query))
        case .covers(let ids): return [WatchLinkKey.covers: await covers(ids)]
        case .devices: return reply(await devices())
        case .piece(let ask):
            guard let (about, sound) = await WatchRelay.shared.piece(ask) else { return [:] }
            return reply(about).merging([WatchLinkKey.sound: sound]) { $1 }
        }
    }

    static func play(_ item: WatchItem, index: Int, shuffled: Bool) async {
        if item.kind == .song {
            guard let song = await song(item.id) else { return }
            player.playSong(song, source: .search(query: ""))
            return
        }
        await play(await songs(of: item), of: item, at: index, shuffled: shuffled)
    }

    /// Plays songs already fetched for `item` — the car's list holds them — as the phone
    /// would play that item.
    static func play(_ songs: [Song], of item: WatchItem, at index: Int, shuffled: Bool) async {
        var songs = songs
        if item.kind == .mix, item.id == "radar" {
            // A preview's address lasts a quarter of an hour: fetch what has gone stale.
            await RadarService.shared.loadTrackLists()
            songs = RadarService.shared.queue
        }
        guard !songs.isEmpty else { return }
        let source = source(of: item)
        if shuffled {
            player.playShuffled(songs, source: source)
        } else {
            let start = songs.indices.contains(index) ? index : 0
            player.playSong(songs[start], fromQueue: songs, startIndex: start, source: source)
        }
    }

    /// Queues all of `item`, right after the song playing or after everything queued so far.
    static func queue(_ item: WatchItem, next: Bool) async {
        let songs = await songs(of: item)
        guard let first = songs.first else { return }
        switch (next, songs.count) {
        case (true, 1): player.playNext(first)
        case (true, _): player.playNext(songs, name: item.title)
        case (false, 1): player.addToQueue(first)
        case (false, _): player.addToQueue(songs)
        }
    }

    /// Plays a song from Up Next: one queued by hand leaves the queue as it plays, one from
    /// the rest plays from where it stands. Checked first, in case the queue moved on.
    static func playUpcoming(_ songId: String, slot: Int, queued: Bool) {
        if queued {
            guard player.userQueue.indices.contains(slot), player.userQueue[slot].id == songId else { return }
            player.playQueued(at: slot)
        } else {
            guard player.queue.indices.contains(slot), player.queue[slot].id == songId else { return }
            player.playFromQueue(at: slot)
        }
    }

    // MARK: - Answers

    private static func reply<T: Encodable>(_ value: T) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(value) else { return [:] }
        return [WatchLinkKey.reply: data]
    }

    /// The Home's Made For You, the radar leading once it has found something, then the
    /// favourites and the playlists.
    private static func shelf() async -> WatchShelf {
        await MixGenerator.shared.generateIfNeeded()
        var playlists = [favourites]
        if let server = ServerManager.shared.currentServer {
            do {
                playlists += ordered(try await SubsonicClient.shared.getPlaylists(server: server)).map { Self.item($0) }
            } catch {
                AppLogger.shared.log("📚 Playlists not loaded: \(error.localizedDescription)")
            }
        }
        return WatchShelf(mixes: mixes.map(watchItem), playlists: playlists, resume: resume)
    }

    private static let resumeKey = "watch_resume_v1"
    /// Kept in memory: `note` is called at every tick of the song.
    private static var past: [WatchResume] = UserDefaults.standard.data(forKey: resumeKey)
        .flatMap { try? JSONDecoder().decode([WatchResume].self, from: $0) } ?? []

    /// Remembers what's playing, and where it's at, to offer it again on the watch.
    static func note(_ resume: WatchResume) {
        guard past.first != resume else { return }
        past = WatchResume.noting(resume, in: past)
        UserDefaults.standard.set(try? JSONEncoder().encode(past), forKey: resumeKey)
    }

    /// What was on before, or what's on now when it's paused.
    private static var resume: WatchResume? {
        let playing = player.isPlaying
            ? player.currentSong.flatMap { item(player.playbackSource, playing: $0) } : nil
        return WatchResume.offered(from: past, playing: playing)
    }

    /// Goes on where it stopped: the player itself when it still holds it, or the collection
    /// again from that song — from the top if the song has since left it.
    static func play(_ resume: WatchResume) async {
        if let song = player.currentSong, song.id == resume.songId,
           let held = item(player.playbackSource, playing: song), resume.isSame(as: held) {
            if !player.isPlaying { player.togglePlayPause() }
            return
        }
        let songs = await songs(of: resume.item)
        await play(songs, of: resume.item, at: songs.firstIndex { $0.id == resume.songId } ?? 0, shuffled: false)
    }

    /// The radar once it has found something, then the Home's mixes — as there, no two covers
    /// on the same artist's face.
    private static var mixes: [Mix] {
        let radar = AppSettings.shared.radarEnabled ? RadarService.shared.current : nil
        return CoverArtists.distinctLeads((radar.map { $0.releases.isEmpty ? [] : [$0.mix] } ?? [])
                                          + MixGenerator.shared.mixes)
    }

    private static var favourites: WatchItem {
        WatchItem(kind: .favorites, id: "favorites", title: String(localized: "Favorites"),
                  subtitle: String(localized: "Your starred songs"), coverArt: nil)
    }

    private static func watchItem(_ mix: Mix) -> WatchItem {
        WatchItem(kind: .mix, id: mix.id, title: mix.title, subtitle: mix.subtitle, coverArt: coverId(mix))
    }

    /// The sort chosen on the phone's Playlists tab.
    static var playlistOrder: PlaylistSortOrder {
        UserDefaults.standard.string(forKey: "playlists_sort").flatMap(PlaylistSortOrder.init) ?? .recentlyChanged
    }

    /// The pinned playlists, in the order they were pinned in.
    static func pinned(_ playlists: [Playlist]) -> [Playlist] {
        let settings = AppSettings.shared
        let order = settings.pinnedPlaylistOrder
        return playlists.filter { settings.isPinned($0.id) }.sorted {
            (order.firstIndex(of: $0.id) ?? .max) < (order.firstIndex(of: $1.id) ?? .max)
        }
    }

    /// As the phone's Playlists tab lists them: the pinned ones first while they stay on top.
    static func ordered(_ playlists: [Playlist]) -> [Playlist] {
        let onTop = UserDefaults.standard.object(forKey: "playlists_pinned_on_top") as? Bool ?? true
        let first = onTop ? pinned(playlists) : []
        let ids = Set(first.map(\.id))
        return first + playlistOrder.sorted(playlists.filter { !ids.contains($0.id) })
    }

    // MARK: - Where it plays

    /// The phone, then the other Auras and the Cast speakers in reach. Asleep, the phone has
    /// stopped looking for them: it looks again for a moment before it answers.
    private static func devices() async -> [WatchDevice] {
        let link = RemoteLink.shared, cast = CastLink.shared
        if UIApplication.shared.applicationState == .background {
            link.start()
            cast.start()
            try? await Task.sleep(for: .seconds(2.5))
        }
        let isHere = link.connected == nil && cast.connected == nil
        return [WatchDevice(kind: .phone, name: UIDevice.current.model, symbol: "iphone", isPlaying: isHere)]
            + link.devices.filter { $0.kind != "watch" }.map {
                WatchDevice(kind: .aura, name: $0.name, symbol: $0.symbol, isPlaying: $0 == link.connected)
            }
            + cast.devices.map {
                WatchDevice(kind: .cast, name: $0.name, symbol: $0.isGroup ? "hifispeaker.2" : "hifispeaker",
                            isPlaying: $0 == cast.connected)
            }
    }

    static func play(on device: WatchDevice) {
        let link = RemoteLink.shared, cast = CastLink.shared
        // Asked by a watch that plays by itself: its music is what moves.
        let isBack = link.takeBackFromWatch()
        switch device.kind {
        case .phone:
            if !isBack { link.playHere() }
            cast.disconnect()
        case .aura:
            if let found = link.devices.first(where: { $0.name == device.name }) { link.connect(to: found, bringing: true) }
        case .cast:
            if let found = cast.devices.first(where: { $0.name == device.name }) { cast.connect(to: found) }
        }
    }

    /// As the phone's own sheet adds: at once here, on the server once it's in reach.
    static func add(_ item: WatchItem, to playlist: WatchItem) async {
        let songs = await songs(of: item)
        do {
            try await PlaylistEditQueue.shared.add(songs, to: playlist.id)
            for song in songs { PlaylistMembershipCache.shared.markSongInPlaylist(songId: song.id, playlistId: playlist.id) }
            AppLogger.shared.log("⌚️ Added \(songs.count) songs to \(playlist.title)")
        } catch {
            AppLogger.shared.log("⌚️ Not added to \(playlist.title): \(error.localizedDescription)")
        }
    }

    /// A mix's cover is drawn here, not fetched. Its name says what it's drawn from, so the
    /// watch asks again once the mix has changed, and names a file with it.
    private static func coverId(_ mix: Mix) -> String {
        let spec = MixCoverSpec(mix)
        return "mix-3-\(mix.id)-\((spec.artists.first?.id ?? "").suffix(40))-\((spec.fallbackCoverArt ?? "").suffix(40))"
            .replacingOccurrences(of: "/", with: "_")
    }

    private static func listing(of item: WatchItem) async -> WatchListing {
        let songs = await songs(of: item)
        var listing = WatchListing(songs: songs.prefix(listed).map { Self.item($0) })
        if item.kind == .artist, let server = ServerManager.shared.currentServer {
            do {
                let artist = try await SubsonicClient.shared.getArtist(server: server, id: item.id)
                listing.albums = (artist.album ?? []).map { Self.item($0) }
                listing.coverArt = artist.coverArt
            } catch {
                AppLogger.shared.log("📚 Artist not loaded: \(error.localizedDescription)")
            }
        } else if item.kind != .favorites {
            listing.coverArt = songs.first?.coverArt
        }
        return listing
    }

    private static func search(_ query: String) async -> WatchSearchResults {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let server = ServerManager.shared.currentServer else { return WatchSearchResults() }
        do {
            let found = try await SubsonicClient.shared.search3(server: server, query: trimmed,
                                                                artistCount: 5, albumCount: 8, songCount: 20)
            let songs = found.song ?? []
            remember(songs)
            return WatchSearchResults(songs: songs.map { Self.item($0) }, albums: (found.album ?? []).map { Self.item($0) },
                                      artists: (found.artist ?? []).map { Self.item($0) })
        } catch {
            AppLogger.shared.log("📚 Search failed: \(error.localizedDescription)")
            return WatchSearchResults()
        }
    }

    /// Each cover small, loaded side by side; one that fails, or is slow to come, is left out,
    /// not the rest: the watch asks again, and finds it on the phone by then.
    private static func covers(_ ids: [String]) async -> [String: Data] {
        let ids = ids.prefix(8)
        let mixes = mixes
        let (arrivals, inbox) = AsyncStream.makeStream(of: (String, Data?).self)
        for id in ids {
            Task {
                let data: Data? = if let mix = mixes.first(where: { coverId($0) == id }) {
                    await mixCover(mix)
                } else if id.hasPrefix("mix-") {
                    nil
                } else {
                    await cover(id, side: coverSide)?.jpegData(compressionQuality: 0.7)
                }
                inbox.yield((id, data))
            }
        }
        // Mixes are asked for apart, and drawn one after another.
        let limit = ids.contains { $0.hasPrefix("mix-") } ? 15 : 4
        Task {
            try? await Task.sleep(for: .seconds(limit))
            inbox.finish()
        }
        var found: [String: Data] = [:]
        for await (id, data) in arrivals.prefix(ids.count) {
            if let data { found[id] = data }
        }
        return found
    }

    /// A cover for the watch, square: the phone's own copy at any size, or its album's, before
    /// the server's, which can be slow or out of reach.
    static func cover(_ id: String, albumId: String? = nil, side: CGFloat) async -> UIImage? {
        var image = await ownCopy(of: id)
        if image == nil, let albumId = albumId ?? shown.values.first(where: { $0.coverArt == id })?.albumId,
           let album = await albumCover(albumId), album != id {
            image = await ownCopy(of: album)
        }
        if image == nil {
            let size = side > CGFloat(ArtworkCache.thumbSize) ? ArtworkCache.fullSize : ArtworkCache.thumbSize
            image = await ArtworkCache.shared.fetchImage(coverArt: id, requestSize: size, key: "\(id)_\(size)")
        }
        return image.flatMap { CarPlayArtwork.square($0, side: side) }
    }

    /// Off the main thread: it's read from the disk.
    private nonisolated static func ownCopy(of id: String) async -> UIImage? {
        ArtworkCache.shared.cachedImage(forCoverArt: id, atLeast: 0)?.image
            ?? ArtworkCache.shared.offlineArtwork(forCoverArt: id)
    }

    private static func albumCover(_ albumId: String) async -> String? {
        if let seen = ArtworkCache.shared.albumCoverArt(forAlbumId: albumId) { return seen }
        // The library isn't read in yet when it's the watch that woke the phone's app.
        _ = await LibraryIndex.shared.loadedSongs()
        return LibraryIndex.shared.album(albumId)?.album.coverArt
    }

    /// A mix's cover as the Home shows it. A portrait slow to come is left out: the cover is
    /// complete without it, and the others wait in the same answer.
    private static func mixCover(_ mix: Mix) async -> Data? {
        let spec = MixCoverSpec(mix)
        // The Home's own drawing of it, when it has one.
        if let drawn = MixCoverSnapshots.image(mix.id, key: spec.taskKey), !CarPlayArtwork.isBlack(drawn) {
            return CarPlayArtwork.square(drawn, side: coverSide * 2)?.jpegData(compressionQuality: 0.7)
        }
        let portrait = Task { await MixCoverArt.load(spec) }
        let limit = Task {
            try await Task.sleep(for: .seconds(4))
            portrait.cancel()
        }
        let art = await portrait.value
        limit.cancel()
        // Twice a row's: the library shows them large.
        return CarPlayArtwork.draw(spec, art, side: coverSide * 2, scale: 1)?.jpegData(compressionQuality: 0.7)
    }

    // MARK: - Songs

    static func songs(of item: WatchItem) async -> [Song] {
        guard let server = ServerManager.shared.currentServer else { return [] }
        let songs: [Song]
        do {
            switch item.kind {
            case .mix:
                if item.id == "radar" {
                    songs = RadarService.shared.queue
                } else {
                    songs = MixGenerator.shared.mixes.first { $0.id == item.id }?.songs ?? []
                }
            case .playlist:
                songs = try await SubsonicClient.shared.getPlaylist(server: server, id: item.id).entry ?? []
            case .favorites:
                songs = try await SubsonicClient.shared.getStarred2(server: server).song ?? []
            case .album:
                songs = try await SubsonicClient.shared.getAlbum(server: server, id: item.id).song ?? []
            case .artist:
                let top = try await SubsonicClient.shared.getTopSongs(server: server, artistName: item.title, count: 50)
                songs = top.isEmpty ? await albumSongs(ofArtist: item.id, server: server) : top
            case .song:
                songs = await song(item.id).map { [$0] } ?? []
            }
        } catch {
            AppLogger.shared.log("📚 \(item.kind.rawValue) not loaded: \(error.localizedDescription)")
            return []
        }
        remember(songs)
        return songs
    }

    /// A server with no top-song source (no Last.fm agent) returns none: the artist's own
    /// albums stand in, most played first, so a favourite artist is never "Nothing to play".
    private static func albumSongs(ofArtist id: String, server: ServerConfig) async -> [Song] {
        let albums = (try? await SubsonicClient.shared.getArtist(server: server, id: id).album) ?? []
        var songs: [Song] = []
        for album in albums.prefix(8) {
            songs += (try? await SubsonicClient.shared.getAlbum(server: server, id: album.id).song) ?? []
        }
        return songs.enumerated().sorted { a, b in
            let pa = a.element.playCount ?? 0, pb = b.element.playCount ?? 0
            return pa == pb ? a.offset < b.offset : pa > pb
        }.map(\.element).prefix(50).map { $0 }
    }

    static func song(_ id: String) async -> Song? {
        if let song = shown[id] { return song }
        guard let server = ServerManager.shared.currentServer else { return nil }
        return try? await SubsonicClient.shared.getSong(server: server, id: id)
    }

    /// What the watch plays by itself, as this phone's own songs: the one on, then the rest.
    static func songs(on watch: WatchNowPlaying) async -> [Song] {
        if let source = watch.source, watch.upNext.contains(where: { shown[$0.songId] == nil }) {
            remember(await songs(of: source))
        }
        guard let id = watch.songId else { return [] }
        let isOffline = AudioPlayer.shared.isEffectivelyOffline
        let known = isOffline ? shown[id] : await song(id)
        let current = known ?? plain(id, title: watch.title, artist: watch.artist, album: watch.albumTitle,
                                     albumId: watch.albumId, artistId: watch.artistId, cover: watch.artworkId)
        return [current] + watch.upNext.map {
            shown[$0.songId] ?? plain($0.songId, title: $0.title, artist: $0.artist, albumId: $0.albumId, artistId: $0.artistId)
        }
    }

    private static func plain(_ id: String, title: String, artist: String, album: String? = nil,
                              albumId: String?, artistId: String?, cover: String? = nil) -> Song {
        Song(id: id, title: title, album: album, artist: artist, albumId: albumId,
             artistId: artistId, artists: nil, track: nil, year: nil, genre: nil, coverArt: cover,
             duration: nil, bitRate: nil, suffix: nil, contentType: nil, isDir: false, starred: nil,
             size: nil, path: nil, playCount: nil, mediaType: nil, explicit: nil, created: nil,
             replayGain: nil)
    }

    private static func remember(_ songs: [Song]) {
        // Only the latest few hundred: enough for what's on the watch's screen.
        if shown.count > 600 { shown.removeAll(keepingCapacity: true) }
        for song in songs { shown[song.id] = song }
    }

    static func source(of item: WatchItem) -> PlaybackSource {
        switch item.kind {
        case .mix: return .mix(id: item.id, name: item.title)
        case .playlist: return .playlist(id: item.id, name: item.title)
        case .favorites: return .favorites
        case .album: return .album(id: item.id, name: item.title)
        case .artist: return .artist(id: item.id, name: item.title)
        case .song: return .search(query: "")
        }
    }

    /// The page to go back to for what's playing; nil when the watch has none for it.
    static func item(_ source: PlaybackSource, playing song: Song) -> WatchItem? {
        switch source {
        case .album(let id, let name):
            return WatchItem(kind: .album, id: id, title: name, subtitle: song.artist?.displayCredit ?? "", coverArt: song.coverArt)
        case .playlist(let id, let name): return WatchItem(kind: .playlist, id: id, title: name, subtitle: "", coverArt: nil)
        case .artist(let id, let name):
            return WatchItem(kind: .artist, id: id, title: name, subtitle: String(localized: "Artist"), coverArt: nil)
        case .mix(let id, _): return mixes.first { $0.id == id }.map(watchItem)
        case .favorites: return favourites
        default: return nil
        }
    }

    // MARK: - Items

    static func item(_ mix: Mix) -> WatchItem {
        WatchItem(kind: .mix, id: mix.id, title: mix.title, subtitle: mix.subtitle, coverArt: mix.coverArt)
    }

    static func item(_ playlist: Playlist) -> WatchItem {
        let count = playlist.songCount.map { String(localized: "\($0) songs") } ?? ""
        return WatchItem(kind: .playlist, id: playlist.id, title: playlist.name, subtitle: count,
                         coverArt: playlist.coverArt)
    }

    static func item(_ album: Album) -> WatchItem {
        WatchItem(kind: .album, id: album.id, title: album.name, subtitle: album.artist?.displayCredit ?? "",
                  coverArt: album.coverArt)
    }

    static func item(_ artist: Artist) -> WatchItem {
        WatchItem(kind: .artist, id: artist.id, title: artist.name, subtitle: String(localized: "Artist"),
                  coverArt: artist.coverArt)
    }

    static func item(_ song: Song) -> WatchItem {
        WatchItem(kind: .song, id: song.id, title: song.title, subtitle: song.artist?.displayCredit ?? String(localized: "Unknown Artist"),
                  coverArt: song.coverArt, albumId: song.albumId, albumTitle: song.album, artistId: song.artistId)
    }
}
#endif
