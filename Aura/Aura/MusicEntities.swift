import AppIntents
#if os(iOS)
import Intents
#endif
import Foundation

#if !WIDGET_EXTENSION

/// What went wrong, in words Siri can say out loud.
///
/// A thrown `Error` alone gives the user "something went wrong"; conforming to
/// `CustomLocalizedStringResourceConvertible` is what lets the reason be spoken instead. It
/// matters more here than in most apps, because the usual failure is not a bug — it is a
/// self-hosted server that happens to be unreachable, and that is worth saying plainly.
enum AuraIntentError: Error, CustomLocalizedStringResourceConvertible {
    case noServer
    case unreachable
    case empty(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noServer: "No server is set up in Aura yet."
        case .unreachable: "Aura can't reach your server right now."
        case .empty(let name): "\(name) is empty."
        }
    }
}

// MARK: - Playlists

/// A playlist, as something Siri and the Shortcuts app can hold and pass around.
struct PlaylistEntity: AppEntity {
    let id: String
    let name: String
    let songCount: Int?

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Playlist"
    static var defaultQuery = PlaylistQuery()

    var displayRepresentation: DisplayRepresentation {
        guard let songCount else { return DisplayRepresentation(title: "\(name)") }
        return DisplayRepresentation(title: "\(name)", subtitle: "\(songCount) songs")
    }
}

/// `EntityStringQuery` rather than plain `EntityQuery` because that is what adds
/// `entities(matching:)` — the hook the system uses to turn a name someone *said* into an
/// entity. Without it a parameter can only be picked from a list by hand.
struct PlaylistQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [PlaylistEntity] {
        let wanted = Set(identifiers)
        return try await all().filter { wanted.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [PlaylistEntity] {
        let all = try await all()
        // Exact first: with playlists called "2019 - A" and "2019 - B", a contains-match
        // alone hands Siri two candidates and forces a disambiguation nobody wanted.
        if let exact = all.first(where: { $0.name.localizedCaseInsensitiveCompare(string) == .orderedSame }) {
            return [exact]
        }
        return all.filter { $0.name.localizedCaseInsensitiveContains(string) }
    }

    /// What a spoken phrase can resolve against. App Shortcut phrases only match values
    /// supplied here in advance, so this list *is* the vocabulary — which is precisely why
    /// playlists work by voice and a fifty-thousand-song library does not.
    func suggestedEntities() async throws -> [PlaylistEntity] {
        try await all()
    }

    private func all() async throws -> [PlaylistEntity] {
        guard let server = ServerManager.shared.currentServer else { throw AuraIntentError.noServer }
        guard let playlists = try? await SubsonicClient.shared.getPlaylists(server: server) else {
            throw AuraIntentError.unreachable
        }
        return playlists.map { PlaylistEntity(id: $0.id, name: $0.name, songCount: $0.songCount) }
    }
}

struct PlayPlaylistIntent: AudioStartingIntent {
    static var title: LocalizedStringResource = "Play Playlist"
    static var description = IntentDescription("Plays one of your playlists in Aura.")
    static var openAppWhenRun = false

    @Parameter(title: "Playlist")
    var playlist: PlaylistEntity

    @Parameter(title: "Shuffle", default: false)
    var shuffled: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Play \(\.$playlist)") {
            \.$shuffled
        }
    }

    func perform() async throws -> some IntentResult {
        guard let server = ServerManager.shared.currentServer else { throw AuraIntentError.noServer }
        guard let found = try? await SubsonicClient.shared.getPlaylist(server: server, id: playlist.id) else {
            throw AuraIntentError.unreachable
        }
        let songs = found.entry ?? []
        guard !songs.isEmpty else { throw AuraIntentError.empty(playlist.name) }

        let source = PlaybackSource.playlist(id: playlist.id, name: playlist.name)
        let shuffle = shuffled
        await MainActor.run {
            if shuffle {
                AudioPlayer.shared.playShuffled(songs, source: source)
            } else {
                AudioPlayer.shared.playSong(songs[0], fromQueue: songs, startIndex: 0, source: source)
            }
        }
        return .result()
    }
}

// MARK: - Albums

struct AlbumEntity: AppEntity {
    let id: String
    let name: String
    let artist: String?

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Album"
    static var defaultQuery = AlbumQuery()

    var displayRepresentation: DisplayRepresentation {
        guard let artist else { return DisplayRepresentation(title: "\(name)") }
        return DisplayRepresentation(title: "\(name)", subtitle: "\(artist)")
    }
}

struct AlbumQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [AlbumEntity] {
        guard let server = ServerManager.shared.currentServer else { throw AuraIntentError.noServer }
        // One request per id rather than trawling the library: identifiers arrive when a
        // saved shortcut is re-run, so there are only ever a handful.
        var found: [AlbumEntity] = []
        for id in identifiers {
            if let album = try? await SubsonicClient.shared.getAlbum(server: server, id: id) {
                found.append(AlbumEntity(id: album.id, name: album.name, artist: album.artist))
            }
        }
        return found
    }

    func entities(matching string: String) async throws -> [AlbumEntity] {
        guard let server = ServerManager.shared.currentServer else { throw AuraIntentError.noServer }
        guard let results = try? await SubsonicClient.shared.search3(
            server: server, query: string, artistCount: 0, albumCount: 12, songCount: 0
        ) else { throw AuraIntentError.unreachable }
        return (results.album ?? []).map { AlbumEntity(id: $0.id, name: $0.name, artist: $0.artist) }
    }

    /// Deliberately the recently-added shelf and not the whole library: this list is offered
    /// as a menu, and a menu of every album anyone owns is not a menu.
    func suggestedEntities() async throws -> [AlbumEntity] {
        guard let server = ServerManager.shared.currentServer else { return [] }
        let albums = (try? await SubsonicClient.shared.getAlbumList2(
            server: server, type: "newest", size: 25)) ?? []
        return albums.map { AlbumEntity(id: $0.id, name: $0.name, artist: $0.artist) }
    }
}

struct PlayAlbumIntent: AudioStartingIntent {
    static var title: LocalizedStringResource = "Play Album"
    static var description = IntentDescription("Plays an album in Aura.")
    static var openAppWhenRun = false

    @Parameter(title: "Album")
    var album: AlbumEntity

    @Parameter(title: "Shuffle", default: false)
    var shuffled: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Play \(\.$album)") {
            \.$shuffled
        }
    }

    func perform() async throws -> some IntentResult {
        guard let server = ServerManager.shared.currentServer else { throw AuraIntentError.noServer }
        guard let found = try? await SubsonicClient.shared.getAlbum(server: server, id: album.id) else {
            throw AuraIntentError.unreachable
        }
        let songs = found.song ?? []
        guard !songs.isEmpty else { throw AuraIntentError.empty(album.name) }

        let source = PlaybackSource.album(id: album.id, name: album.name)
        let shuffle = shuffled
        await MainActor.run {
            if shuffle {
                AudioPlayer.shared.playShuffled(songs, source: source)
            } else {
                AudioPlayer.shared.playSong(songs[0], fromQueue: songs, startIndex: 0, source: source)
            }
        }
        return .result()
    }
}

// MARK: - Songs

/// "Play Forever by Chris Brown on Aura" was taken for a film three times out of four, and
/// Aura was never asked. As one of Aura's own phrases, Siri has it before it wonders.
struct SongEntity: AppEntity {
    let id: String
    let title: String
    let artist: String?

    init(_ song: Song) {
        id = song.id
        title = song.title
        artist = song.artist
    }

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Song"
    static var defaultQuery = SongEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        guard let artist, !artist.isEmpty else { return DisplayRepresentation(title: "\(title)") }
        var said: LocalizedStringResource = "\(title) by \(artist)"
#if os(iOS)
        // Said to Siri, so in Siri's language: an iPhone in English can have a French one.
        let siri = INPreferences.siriLanguageCode()
        if !siri.isEmpty { said.locale = Locale(identifier: siri) }
#endif
        return DisplayRepresentation(title: said)
    }
}

struct SongEntityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [SongEntity] {
        _ = await LibraryIndex.shared.loadedSongs()
        let mine = await LibraryIndex.shared.songs(ids: identifiers)
        var found: [SongEntity] = []
        for id in identifiers {
            if let song = mine[id] {
                found.append(SongEntity(song))
            } else if let server = ServerManager.shared.currentServer,
                      let song = try? await SubsonicClient.shared.getSong(server: server, id: id) {
                found.append(SongEntity(song))
            }
        }
        return found
    }

    func entities(matching string: String) async throws -> [SongEntity] {
        guard let server = ServerManager.shared.currentServer else { throw AuraIntentError.noServer }
        guard let results = try? await SubsonicClient.shared.search3(
            server: server, query: string, artistCount: 0, albumCount: 0, songCount: 12
        ) else { throw AuraIntentError.unreachable }
        return (results.song ?? []).map(SongEntity.init)
    }

    func suggestedEntities() async throws -> [SongEntity] {
        let songs = await LibraryIndex.shared.loadedSongs()
        return await Task.detached(priority: .utility) { Self.likeliest(songs) }.value.map(SongEntity.init)
    }

    /// The favourites, then what is played most, then what was just added. Siri keeps a
    /// thousand phrases for an app, and the playlists and albums need theirs.
    static func likeliest(_ songs: [Song]) -> [Song] {
        let favourites = songs.filter { $0.starred != nil }.sorted { ($0.playCount ?? 0) > ($1.playCount ?? 0) }
        let played = songs.filter { ($0.playCount ?? 0) > 0 }.sorted { ($0.playCount ?? 0) > ($1.playCount ?? 0) }
        let added = songs.sorted { ($0.created ?? "") > ($1.created ?? "") }
        var seen = Set<String>()
        return (favourites.prefix(250) + played.prefix(150) + added.prefix(200))
            .filter { seen.insert("\($0.title)|\($0.artist ?? "")".lowercased()).inserted }
    }
}

struct PlaySongIntent: AudioStartingIntent {
    static var title: LocalizedStringResource = "Play Song"
    static var description = IntentDescription("Plays a song in Aura.")
    static var openAppWhenRun = false

    @Parameter(title: "Song")
    var song: SongEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Play \(\.$song)")
    }

    func perform() async throws -> some IntentResult {
        guard let server = ServerManager.shared.currentServer else { throw AuraIntentError.noServer }
        var found = await LibraryIndex.shared.songs(ids: [song.id])[song.id]
        if found == nil { found = try? await SubsonicClient.shared.getSong(server: server, id: song.id) }
        guard let found else { throw AuraIntentError.unreachable }
        await MainActor.run {
            AudioPlayer.shared.playSong(found, fromQueue: [found], startIndex: 0, source: .search(query: found.title))
        }
        return .result()
    }
}

#endif
