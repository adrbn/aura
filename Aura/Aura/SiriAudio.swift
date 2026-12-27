import AppIntents
import Intents
import MediaIntents

// iOS 27's Siri plays audio through these schemas. An app that only answers the older
// `INPlayMediaIntent` can hear "play Forever on Aura" come back as "which video?": Siri has
// nothing that says Aura plays songs. Search and playback stay in `SpokenRequestHandler`,
// which still answers iOS 18 to 26 by itself.

@available(iOS 27.0, *)
@UnionValue
enum SiriAudioItem {
    case song(SiriSong)
    case album(SiriAlbum)
    case artist(SiriArtist)
    case playlist(SiriPlaylist)
    case songCollection(SiriSongCollection)

    init(_ item: INMediaItem) {
        switch item.type {
        case .song: self = .song(SiriSong(item))
        case .album: self = .album(SiriAlbum(item))
        case .artist: self = .artist(SiriArtist(item))
        case .playlist: self = .playlist(SiriPlaylist(item))
        default: self = .songCollection(SiriSongCollection(item))
        }
    }

    var media: INMediaItem {
        switch self {
        case .song(let it): INMediaItem(identifier: it.id, title: it.title, type: .song, artwork: nil)
        case .album(let it): INMediaItem(identifier: it.id, title: it.title, type: .album, artwork: nil)
        case .artist(let it): INMediaItem(identifier: it.id, title: it.name, type: .artist, artwork: nil)
        case .playlist(let it): INMediaItem(identifier: it.id, title: it.title, type: .playlist, artwork: nil)
        case .songCollection(let it): INMediaItem(identifier: it.id, title: it.title, type: .music, artwork: nil)
        }
    }
}

/// What Siri searches with.
@available(iOS 27.0, *)
struct SiriAudioQuery: IntentValueQuery {
    func values(for search: AudioSearch) async throws -> [SiriAudioItem] {
        // One answer: with two, Siri stops to ask which.
        let found: INMediaItem?
        if case .searchQuery(let said) = search.criteria, !said.isEmpty {
            found = await SpokenRequestHandler.find(said: said)
        } else {
            found = await SpokenRequestHandler.find(nil as INMediaSearch?)
        }
        guard let found, let id = found.identifier else { return [] }
        await SiriGiven.shared.keep(found, id)
        return [SiriAudioItem(found)]
    }
}

@available(iOS 27.0, *)
@AppIntent(schema: .audio.playAudio)
struct SiriPlayAudioIntent: AudioPlaybackIntent {
    var audioEntity: SiriAudioItem
    var playbackAttributes: Set<SiriPlaybackAttributes>
    var warmupAudioQueueResult: SiriWarmQueue?
    var queueLocation: SiriQueueLocation?

    func perform() async throws -> some IntentResult {
        let place: INPlaybackQueueLocation = switch queueLocation {
        case .next: .next
        case .tail: .later
        case nil: .unknown
        }
        let intent = INPlayMediaIntent(
            mediaItems: [audioEntity.media], mediaContainer: nil,
            playShuffled: playbackAttributes.contains(.shuffle) ? true : nil,
            playbackRepeatMode: .unknown, resumePlayback: nil, playbackQueueLocation: place,
            playbackSpeed: nil, mediaSearch: nil)
        guard await SpokenRequestHandler().handle(intent: intent).code == .success else {
            throw AuraIntentError.unreachable
        }
        if playbackAttributes.contains(.repeat) {
            await MainActor.run { AudioPlayer.shared.repeatMode = .all }
        }
        return .result()
    }
}

/// Siri asks again, by identifier, for what it was just given before playing it.
@available(iOS 27.0, *)
private actor SiriGiven {
    static let shared = SiriGiven()
    private var items: [String: INMediaItem] = [:]

    func keep(_ item: INMediaItem, _ id: String) { items = [id: item] }

    func items(_ ids: [String]) async -> [INMediaItem] {
        var found: [INMediaItem] = []
        for id in ids {
            if let kept = items[id] { found.append(kept) }
            else if let fetched = await SpokenRequestHandler.item(identifier: id) { found.append(fetched) }
        }
        return found
    }

    func items(named said: String, _ type: INMediaItemType) async -> [INMediaItem] {
        guard let found = await SpokenRequestHandler.find(INMediaSearch(mediaType: type, mediaName: said)),
              let id = found.identifier, found.type == type else { return [] }
        keep(found, id)
        return [found]
    }
}

// MARK: - What Siri can be given

@available(iOS 27.0, *)
@AppEntity(schema: .audio.song)
struct SiriSong {
    static let defaultQuery = SiriSongQuery()
    let id: String
    var title: String
    var artistName: String
    var composerName: String?
    var albumTitle: String?
    var artists: [SiriArtist]
    var album: SiriAlbum?
    var composers: [SiriArtist]
    var internationalStandardRecordingCode: String?

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)", subtitle: "\(artistName)") }

    init(_ item: INMediaItem) {
        id = item.identifier ?? ""
        title = item.title ?? ""
        artistName = item.artist ?? ""
        artists = []
        composers = []
    }

    struct SiriSongQuery: EntityStringQuery {
        func entities(for ids: [String]) async throws -> [SiriSong] { await SiriGiven.shared.items(ids).map(SiriSong.init) }
        func entities(matching said: String) async throws -> [SiriSong] { await SiriGiven.shared.items(named: said, .song).map(SiriSong.init) }
    }
}

@available(iOS 27.0, *)
@AppEntity(schema: .audio.album)
struct SiriAlbum {
    static let defaultQuery = SiriAlbumQuery()
    let id: String
    var title: String
    var artistName: String
    var artists: [SiriArtist]
    var universalProductCode: String?

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)", subtitle: "\(artistName)") }

    init(_ item: INMediaItem) {
        id = item.identifier ?? ""
        title = item.title ?? ""
        artistName = item.artist ?? ""
        artists = []
    }

    struct SiriAlbumQuery: EntityStringQuery {
        func entities(for ids: [String]) async throws -> [SiriAlbum] { await SiriGiven.shared.items(ids).map(SiriAlbum.init) }
        func entities(matching said: String) async throws -> [SiriAlbum] { await SiriGiven.shared.items(named: said, .album).map(SiriAlbum.init) }
    }
}

@available(iOS 27.0, *)
@AppEntity(schema: .audio.artist)
struct SiriArtist {
    static let defaultQuery = SiriArtistQuery()
    let id: String
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ item: INMediaItem) {
        id = item.identifier ?? ""
        name = item.title ?? ""
    }

    struct SiriArtistQuery: EntityStringQuery {
        func entities(for ids: [String]) async throws -> [SiriArtist] { await SiriGiven.shared.items(ids).map(SiriArtist.init) }
        func entities(matching said: String) async throws -> [SiriArtist] { await SiriGiven.shared.items(named: said, .artist).map(SiriArtist.init) }
    }
}

@available(iOS 27.0, *)
@AppEntity(schema: .audio.playlist)
struct SiriPlaylist {
    static let defaultQuery = SiriPlaylistQuery()
    let id: String
    var title: String
    var owner: SiriOwner?
    var createdByMe: Bool?
    var curatedForMe: Bool?

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }

    init(_ item: INMediaItem) {
        id = item.identifier ?? ""
        title = item.title ?? ""
    }

    struct SiriPlaylistQuery: EntityStringQuery {
        func entities(for ids: [String]) async throws -> [SiriPlaylist] { await SiriGiven.shared.items(ids).map(SiriPlaylist.init) }
        func entities(matching said: String) async throws -> [SiriPlaylist] { await SiriGiven.shared.items(named: said, .playlist).map(SiriPlaylist.init) }
    }
}

@available(iOS 27.0, *)
@UnionValue
enum SiriOwner {
    case person(IntentPerson)
    case name(String)
}

/// A genre, one's favourites, or "play Aura".
@available(iOS 27.0, *)
@AppEntity(schema: .audio.songCollection)
struct SiriSongCollection {
    static let defaultQuery = SiriSongCollectionQuery()
    let id: String
    var title: String?

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title ?? "Aura")") }

    init(_ item: INMediaItem) {
        id = item.identifier ?? ""
        title = item.title
    }

    struct SiriSongCollectionQuery: EntityStringQuery {
        func entities(for ids: [String]) async throws -> [SiriSongCollection] { await SiriGiven.shared.items(ids).map(SiriSongCollection.init) }
        func entities(matching said: String) async throws -> [SiriSongCollection] { await SiriGiven.shared.items(named: said, .genre).map(SiriSongCollection.init) }
    }
}

/// The schema asks for the type; Aura never prepares a queue ahead for Siri.
@available(iOS 27.0, *)
@AppEntity(schema: .audio.warmupAudioQueueResult)
struct SiriWarmQueue {
    static let defaultQuery = SiriWarmQueueQuery()
    let id: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "Aura") }

    struct SiriWarmQueueQuery: EntityStringQuery {
        func entities(for ids: [String]) async throws -> [SiriWarmQueue] { [] }
        func entities(matching said: String) async throws -> [SiriWarmQueue] { [] }
    }
}

@available(iOS 27.0, *)
@AppEnum(schema: .audio.playbackAttributes)
enum SiriPlaybackAttributes: String {
    case shuffle
    case `repeat`

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.shuffle: "Shuffle", .repeat: "Repeat"]
}

@available(iOS 27.0, *)
@AppEnum(schema: .audio.queueInsertionLocation)
enum SiriQueueLocation: String {
    case next
    case tail

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.next: "Play Next", .tail: "Add to Queue"]
}
