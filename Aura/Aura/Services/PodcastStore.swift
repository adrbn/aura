import Foundation

/// A show read from its RSS feed. Navidrome has no podcasts (getPodcasts is "not
/// implemented"), so they live in the app alone: no server is asked about them.
struct Podcast: Codable, Identifiable, Hashable {
    let feedURL: String
    var title: String
    var author: String?
    var artworkURL: String?
    var episodes: [PodcastEpisode] = []

    var id: String { feedURL }

    /// The show without its episodes: what a page is opened with, cheap to hash.
    var header: Podcast { Podcast(feedURL: feedURL, title: title, author: author, artworkURL: artworkURL) }
}

struct PodcastEpisode: Codable, Identifiable, Hashable {
    /// From the feed and the episode's guid: the key its position and download are kept under.
    let id: String
    let guid: String
    let title: String
    let date: Date?
    /// Seconds, when the feed says.
    let duration: Int?
    let enclosureURL: String
    /// The show notes, as plain text.
    let summary: String
}

/// What the listener did with an episode, kept apart from the feed so a refresh can't undo it.
struct PodcastEpisodeState: Codable {
    var position: Double = 0
    var played = false
    /// The download's file name in the podcasts' downloads folder (the folder's full path
    /// changes with each install).
    var file: String?
}

enum PodcastError: LocalizedError {
    case notAFeed
    var errorDescription: String? { String(localized: "This address is not a podcast feed") }
}

/// Subscriptions, what's been heard of each episode, and the episodes kept on the phone, as
/// JSON in Application Support (as `OfflinePlaylistsStore` keeps its playlists).
@MainActor
@Observable
final class PodcastStore {
    static let shared = PodcastStore()

    private(set) var subscriptions: [Podcast] = []
    private(set) var states: [String: PodcastEpisodeState] = [:]
    private(set) var downloading: Set<String> = []
    private var lastRefresh: Date?

    /// Song ids of episodes start with this, after it the episode's id.
    nonisolated static let songPrefix = "podcast-"

    private nonisolated static let directory: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var dir = support.appendingPathComponent("aura_podcasts")
        try? FileManager.default.createDirectory(at: dir.appendingPathComponent("downloads"),
                                                 withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir
    }()
    private static var subscriptionsURL: URL { directory.appendingPathComponent("subscriptions.json") }
    private static var statesURL: URL { directory.appendingPathComponent("episodes.json") }
    private static var downloadsDirectory: URL { directory.appendingPathComponent("downloads") }

    private init() {
        if let data = try? Data(contentsOf: Self.subscriptionsURL),
           let saved = try? JSONDecoder().decode([Podcast].self, from: data) { subscriptions = saved }
        if let data = try? Data(contentsOf: Self.statesURL),
           let saved = try? JSONDecoder().decode([String: PodcastEpisodeState].self, from: data) { states = saved }
        followPlayback()
    }

    // MARK: Subscriptions

    func subscription(_ feedURL: String) -> Podcast? { subscriptions.first { $0.feedURL == feedURL } }
    func isSubscribed(_ feedURL: String) -> Bool { subscription(feedURL) != nil }

    func subscribe(_ podcast: Podcast) {
        guard !isSubscribed(podcast.feedURL) else { return }
        subscriptions.append(podcast)
        saveSubscriptions()
    }

    /// The show goes with its downloads and what was heard of it.
    func unsubscribe(_ podcast: Podcast) {
        let gone = subscription(podcast.feedURL)?.episodes ?? podcast.episodes
        subscriptions.removeAll { $0.feedURL == podcast.feedURL }
        for episode in gone {
            if let file = states[episode.id]?.file {
                try? FileManager.default.removeItem(at: Self.downloadsDirectory.appendingPathComponent(file))
            }
            states[episode.id] = nil
        }
        saveSubscriptions()
        saveStates()
    }

    /// The feed as it stands now; the subscription takes it when there is one.
    @discardableResult
    func refresh(_ feedURL: String) async throws -> Podcast {
        let fresh = try await Self.fetch(feedURL)
        if let index = subscriptions.firstIndex(where: { $0.feedURL == feedURL }) {
            subscriptions[index] = fresh
            saveSubscriptions()
        }
        return fresh
    }

    /// Every subscription, a few feeds at once. Not again within five minutes unless asked
    /// (pull to refresh): the page asks each time it opens.
    func refreshAll(force: Bool = false) async {
        if !force, let lastRefresh, Date().timeIntervalSince(lastRefresh) < 300 { return }
        lastRefresh = Date()
        let feeds = subscriptions.map(\.feedURL)
        var fresh: [String: Podcast] = [:]
        await withTaskGroup(of: Podcast?.self) { group in
            for feed in feeds { group.addTask { try? await Self.fetch(feed) } }
            for await podcast in group { if let podcast { fresh[podcast.feedURL] = podcast } }
        }
        guard !fresh.isEmpty else { return }
        subscriptions = subscriptions.map { fresh[$0.feedURL] ?? $0 }
        saveSubscriptions()
    }

    nonisolated static func fetch(_ feedURL: String) async throws -> Podcast {
        guard let url = URL(string: feedURL), url.scheme == "http" || url.scheme == "https" else {
            throw PodcastError.notAFeed
        }
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        guard let podcast = PodcastFeedParser.parse(data, feedURL: feedURL) else { throw PodcastError.notAFeed }
        return podcast
    }

    private nonisolated static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()

    // MARK: Finding

    private struct ITunesResponse: Decodable { let results: [ITunesPodcast] }
    private struct ITunesPodcast: Decodable {
        let collectionName: String?
        let artistName: String?
        let feedUrl: String?
        let artworkUrl600: String?
        let artworkUrl100: String?
    }

    /// Apple's public podcast directory, the same key-less search the share links use.
    nonisolated static func search(_ term: String) async throws -> [Podcast] {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "media", value: "podcast"),
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "country", value: Locale.current.region?.identifier ?? "US"),
            URLQueryItem(name: "limit", value: "30"),
        ]
        guard let url = components.url else { return [] }
        let (data, _) = try await session.data(from: url)
        return try JSONDecoder().decode(ITunesResponse.self, from: data).results.compactMap { hit in
            guard let feed = hit.feedUrl, let title = hit.collectionName else { return nil }
            return Podcast(feedURL: feed, title: title, author: hit.artistName,
                           artworkURL: (hit.artworkUrl600 ?? hit.artworkUrl100).map(PodcastFeedParser.secure))
        }
    }

    // MARK: Playing

    static func songId(_ episode: PodcastEpisode) -> String { songPrefix + episode.id }

    /// The episode as the player takes it: a song that plays straight from its address (or
    /// its download), as a radio station does, so nothing about it reaches the server, its
    /// scrobbles or the play history. It starts where it was left.
    func play(_ episode: PodcastEpisode, of podcast: Podcast) {
        guard let address = localFile(episode)?.absoluteString
                ?? URL(string: episode.enclosureURL)?.absoluteString else { return }
        let song = Song(id: Self.songId(episode), title: episode.title, album: podcast.title,
                        artist: podcast.author ?? podcast.title, albumId: nil, artistId: nil, artists: nil,
                        track: nil, year: nil, genre: nil, coverArt: podcast.artworkURL,
                        duration: episode.duration, bitRate: nil, suffix: nil, contentType: nil, isDir: false,
                        starred: nil, size: nil, path: nil, playCount: nil, mediaType: nil, explicit: nil,
                        created: nil, replayGain: nil, preview: address)
        let player = AudioPlayer.shared
        player.playSong(song)
        let state = states[episode.id]
        if let position = state?.position, position > 1, state?.played != true {
            player.pendingSeekTime = position
        }
    }

    /// Where the playing episode stands, kept every few seconds; within its last half
    /// minute it counts as played and starts over next time.
    private func followPlayback() {
        Task { @MainActor [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(5))
                guard let self else { return }
                let player = AudioPlayer.shared
                guard let song = player.currentSong, song.id.hasPrefix(Self.songPrefix),
                      player.pendingSeekTime == nil, !player.isBuffering else { continue }
                let id = String(song.id.dropFirst(Self.songPrefix.count))
                var state = states[id] ?? PodcastEpisodeState()
                let position = player.currentTime
                if player.duration > 60, position >= player.duration - 30 {
                    state.played = true
                    state.position = 0
                } else if abs(state.position - position) >= 1 {
                    state.position = position
                } else {
                    continue
                }
                states[id] = state
                saveStates()
            }
        }
    }

    func progress(_ episode: PodcastEpisode) -> Double? {
        guard let state = states[episode.id], !state.played, state.position > 0,
              let duration = episode.duration, duration > 0 else { return nil }
        return min(1, state.position / Double(duration))
    }

    func isPlayed(_ episode: PodcastEpisode) -> Bool { states[episode.id]?.played == true }

    func setPlayed(_ episode: PodcastEpisode, _ played: Bool) {
        var state = states[episode.id] ?? PodcastEpisodeState()
        state.played = played
        state.position = 0
        states[episode.id] = state
        saveStates()
    }

    // MARK: Downloads

    func localFile(_ episode: PodcastEpisode) -> URL? {
        guard let file = states[episode.id]?.file else { return nil }
        let url = Self.downloadsDirectory.appendingPathComponent(file)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func download(_ episode: PodcastEpisode) {
        guard let url = URL(string: episode.enclosureURL), !downloading.contains(episode.id) else { return }
        downloading.insert(episode.id)
        Task {
            defer { downloading.remove(episode.id) }
            do {
                let (temp, response) = try await Self.session.download(from: url)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    throw URLError(.badServerResponse)
                }
                // The player tells the format by the extension.
                let name = episode.id + "." + (url.pathExtension.isEmpty ? "mp3" : url.pathExtension)
                let destination = Self.downloadsDirectory.appendingPathComponent(name)
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: temp, to: destination)
                var state = states[episode.id] ?? PodcastEpisodeState()
                state.file = name
                states[episode.id] = state
                saveStates()
            } catch {
                AppLogger.shared.log("🎙 Podcast download failed for \(episode.title): \(error.localizedDescription)")
                ToastManager.shared.show(String(localized: "Download failed"), icon: "exclamationmark.triangle.fill")
            }
        }
    }

    func deleteDownload(_ episode: PodcastEpisode) {
        guard let file = states[episode.id]?.file else { return }
        try? FileManager.default.removeItem(at: Self.downloadsDirectory.appendingPathComponent(file))
        states[episode.id]?.file = nil
        saveStates()
    }

    // MARK: Saving

    private func saveSubscriptions() { Self.write(subscriptions, to: Self.subscriptionsURL) }
    private func saveStates() { Self.write(states, to: Self.statesURL) }

    private static func write<T: Encodable>(_ value: T, to url: URL) {
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(value) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
