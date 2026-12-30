import Foundation

/// Tracks played songs locally:
/// - `entries`: a small, deduplicated "recently played" list for the Home screen.
/// - `plays`:   an append-only, richer log used to build listening stats / Wrapped.
final class PlayHistory: @unchecked Sendable {
    static let didRecord = Notification.Name("PlayHistory.didRecord")
    static let shared = PlayHistory()

    private let key = "musika_play_history"
    private let maxEntries = 200
    private var entries: [Entry] = []

    private let logKey = "musika_listening_log_v1"
    /// Retain a year and a half: a full year, plus the months before it that tell a new
    /// artist from an old friend. The cap only stops a runaway log (about 55 plays a day).
    private let logRetentionDays = 550
    private let logMaxRecords = 30_000
    private var plays: [PlayRecord] = []
    private let lock = NSLock()

    struct Entry: Codable {
        let songId: String
        let timestamp: Date
    }

    /// One rich play event (never deduplicated — every play counts toward stats).
    struct PlayRecord: Codable {
        let songId: String
        let title: String
        let artist: String
        let album: String?
        let genre: String?
        let coverArt: String?
        /// Seconds heard: set to the furthest point reached once the song is left.
        var durationSeconds: Int
        let playedAt: Date
        /// The server it was played from; nil in logs written before it was kept.
        var serverId: String?
        /// Where it was played from (an album, a playlist, a radio…), for the history's
        /// groups; nil in logs written before it was kept.
        var source: PlaybackSource? = nil
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = decoded
        }
        if let data = BlobStore.data(forKey: logKey),
           let decoded = try? JSONDecoder().decode([PlayRecord].self, from: data) {
            plays = decoded
        }
    }

    /// Record a song play — updates both the recents list and the rich stats log.
    func record(song: Song, serverId: String?, source: PlaybackSource? = nil) {
        lock.lock()
        // Recents (deduped, newest first).
        entries.removeAll { $0.songId == song.id }
        entries.insert(Entry(songId: song.id, timestamp: Date()), at: 0)
        if entries.count > maxEntries {
            entries = Array(entries.prefix(maxEntries))
        }
        // Rich log (append-only).
        plays.append(PlayRecord(
            songId: song.id,
            title: song.title,
            artist: song.artist ?? "Unknown Artist",
            album: song.album,
            genre: song.genre,
            coverArt: song.displayCoverArt,
            durationSeconds: max(0, song.duration ?? 0),
            playedAt: Date(),
            serverId: serverId,
            source: source
        ))
        pruneLogLocked()
        let entriesSnapshot = entries
        let playsSnapshot = plays
        lock.unlock()
        save(entriesSnapshot)
        saveLog(playsSnapshot)
        // An open history page shows it straight away.
        DispatchQueue.main.async { NotificationCenter.default.post(name: PlayHistory.didRecord, object: nil) }
    }

    /// Back-compat entry point for callers that only have a song id.
    func record(songId: String) {
        lock.lock()
        entries.removeAll { $0.songId == songId }
        entries.insert(Entry(songId: songId, timestamp: Date()), at: 0)
        if entries.count > maxEntries {
            entries = Array(entries.prefix(maxEntries))
        }
        let entriesSnapshot = entries
        lock.unlock()
        save(entriesSnapshot)
    }

    /// Returns the most recently played song IDs, newest first, deduplicated.
    func recentSongIds(limit: Int = 50) -> [String] {
        lock.lock(); defer { lock.unlock() }
        return Array(entries.prefix(limit).map(\.songId))
    }

    /// The last play of `songId` heard for `seconds` in all, not its whole length.
    func setListened(songId: String, seconds: Int) {
        lock.lock()
        guard let i = plays.lastIndex(where: { $0.songId == songId }), plays[i].durationSeconds != seconds else {
            lock.unlock(); return
        }
        plays[i].durationSeconds = max(0, seconds)
        let snapshot = plays
        lock.unlock()
        saveLog(snapshot)
    }

    /// Snapshot of the rich play log (newest last), for stats aggregation: the plays of
    /// `serverId`, and the old ones that didn't say where they came from.
    func allPlays(serverId: String? = nil) -> [PlayRecord] {
        lock.lock(); defer { lock.unlock() }
        guard let serverId else { return plays }
        return plays.filter { $0.serverId == nil || $0.serverId == serverId }
    }

    /// When the log starts: before this, Wrapped knows nothing.
    var firstPlay: Date? {
        lock.lock(); defer { lock.unlock() }
        return plays.first?.playedAt
    }

    private func pruneLogLocked() {
        let cutoff = Calendar.current.date(byAdding: .day, value: -logRetentionDays, to: Date()) ?? .distantPast
        plays.removeAll { $0.playedAt < cutoff }
        if plays.count > logMaxRecords {
            plays = Array(plays.suffix(logMaxRecords))
        }
    }

    /// The plays under the ids their songs have now (`SongNumbers`).
    func renumber(_ ids: [String: String]) {
        lock.lock(); defer { lock.unlock() }
        entries = entries.map { Entry(songId: ids[$0.songId] ?? $0.songId, timestamp: $0.timestamp) }
        plays = plays.map { old in
            guard let id = ids[old.songId] else { return old }
            return PlayRecord(songId: id, title: old.title, artist: old.artist, album: old.album, genre: old.genre,
                              coverArt: old.coverArt, durationSeconds: old.durationSeconds, playedAt: old.playedAt,
                              serverId: old.serverId, source: old.source)
        }
        save(entries)
        saveLog(plays)
    }

    private func save(_ snapshot: [Entry]) {
        DispatchQueue.global(qos: .utility).async { [key] in
            if let data = try? JSONEncoder().encode(snapshot) {
                UserDefaults.standard.set(data, forKey: key)
            }
        }
    }

    private func saveLog(_ snapshot: [PlayRecord]) {
        DispatchQueue.global(qos: .utility).async { [logKey] in
            if let data = try? JSONEncoder().encode(snapshot) {
                BlobStore.set(data, forKey: logKey)
            }
        }
    }
}
