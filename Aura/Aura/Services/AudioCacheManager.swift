import Foundation
import AVFoundation
import CryptoKit
import UniformTypeIdentifiers

/// Manages audio stream caching using AVAssetResourceLoaderDelegate.
/// Intercepts requests using a custom URL scheme, serves from disk cache when available,
/// otherwise downloads from the real server URL and writes to cache.
final class AudioCacheManager: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let shared = AudioCacheManager()

    private let cacheScheme = "musika-cache"
    private let delegateQueue = DispatchQueue(label: "com.aura.musika.audiocache", qos: .userInitiated)
    private var activeTasks: [String: URLSessionDataTask] = [:]
    private let lock = NSLock()
    /// The song whose copy is under way, and those waiting for it: one at a time. A server that
    /// converts every stream runs an encoder for each one asked for, and a small one that ran
    /// out of them left the song playing without sound (issue 84).
    private(set) var copying: String?
    private(set) var waiting: [String] = []
    /// The song the player is taking from the server as it converts it: the copies wait, its
    /// own included, until the player holds enough of it. Navidrome runs one conversion for
    /// everyone asking for the same song (`shared`), so its first seconds are enough. Any other
    /// server ran one encoder for the player and another for the copy, both on the same song
    /// (issue 84): there, nearly all of it, as a converted AAC can stop at 92% of its stated
    /// length.
    private(set) var arriving: (songId: String, shared: Bool)?
    /// The servers that said they are Navidrome, by id.
    private var sharing: Set<UUID> = []

    func note(_ server: ServerConfig, type: String?) {
        lock.lock()
        defer { lock.unlock() }
        if type?.lowercased() == "navidrome" { sharing.insert(server.id) } else { sharing.remove(server.id) }
    }

    private let metadataCacheKey = "musika_cached_audio_metadata"
    private var cachedMetadata: [String: Song] = [:]

    private func persistMetadata(_ snapshot: [String: Song]) {
        DispatchQueue.global(qos: .utility).async { [metadataCacheKey] in
            if let data = try? JSONEncoder().encode(snapshot) {
                BlobStore.set(data, forKey: metadataCacheKey)
            }
        }
    }

    /// The kept songs and their files under the ids they have now (`SongNumbers`).
    func renumber(_ moved: [String: Song]) {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: cacheDirectory.path)) ?? [] where name.hasSuffix(".audio") {
            let parts = name.split(separator: "_")
            guard parts.count >= 3, let song = moved[parts.dropLast(2).joined(separator: "_")] else { continue }
            let renamed = ([song.id] + parts.suffix(2).map(String.init)).joined(separator: "_")
            try? fm.moveItem(at: cacheDirectory.appendingPathComponent(name), to: cacheDirectory.appendingPathComponent(renamed))
        }
        lock.lock()
        cachedMetadata = cachedMetadata.renumbered(moved.mapValues(\.id))
        for song in moved.values where cachedMetadata[song.id] != nil { cachedMetadata[song.id] = song }
        bestCopiesRead = .distantPast
        let snapshot = cachedMetadata
        lock.unlock()
        persistMetadata(snapshot)
    }

    /// Every song with a copy in the cache.
    var cachedSongs: [Song] { lock.withLock { Array(cachedMetadata.values) } }

    override init() {
        super.init()
        if let data = BlobStore.data(forKey: metadataCacheKey),
           let dict = try? JSONDecoder().decode([String: Song].self, from: data) {
            cachedMetadata = dict
        }
        migrateCacheIfNeeded()
        DispatchQueue.global(qos: .utility).async { [weak self] in self?.dropCutCopies() }
    }

    /// Cached AACs from 1.11 stop short: the cache then asked with estimateContentLength, and
    /// Navidrome cut the file at its estimate, some 5% under the real size, so a song played
    /// from the cache stopped seconds from its end. Any copy shorter than its song goes, and
    /// is fetched whole the next time it plays.
    private func dropCutCopies() {
        lock.lock(); let songs = cachedMetadata; lock.unlock()
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(atPath: cacheDirectory.path)) ?? []
        var dropped = 0
        for name in files where name.hasSuffix("_aac.audio") {
            let id = String(name.prefix { $0 != "_" })
            guard let song = songs[id] else { continue }
            let url = cacheDirectory.appendingPathComponent(name)
            if ADTS.isCut(url, for: song) { try? fm.removeItem(at: url); dropped += 1 }
        }
        if dropped > 0 { AppLogger.shared.log("✂️ Dropped \(dropped) cut AAC copies from the cache") }
    }

    /// One-time migration: clear cache that may contain OGG files (iOS can't play OGG).
    /// Now that we request format=mp3, new downloads will be in a playable format.
    private func migrateCacheIfNeeded() {
        let key = "audioCacheVersion"
        if UserDefaults.standard.integer(forKey: key) < 6 {
            clearCache()
            UserDefaults.standard.set(6, forKey: key)
            AppLogger.shared.log("🔄 Audio cache cleared (purge poisoned entries)")
        }
    }

    /// Made once: each song row asked for it, and each ask went to the disk to create the
    /// folder, thousands of times while a long list was laid out (an 8 s freeze in Songs).
    private let cacheDirectory: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = caches.appendingPathComponent("musika_audio")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    // MARK: - Public API

    func saveMetadata(_ song: Song) {
        lock.lock()
        cachedMetadata[song.id] = song
        let snapshot = cachedMetadata
        lock.unlock()
        persistMetadata(snapshot)
    }

    /// Persist the song's album artwork to the permanent offline store so the cached
    /// song's album shows cover art in offline mode (without waiting for the next launch).
    private func persistOfflineArtwork(for songId: String) {
        lock.lock()
        let coverArt = cachedMetadata[songId]?.coverArt
        lock.unlock()
        guard let coverArt, let server = ServerManager.shared.currentServer else { return }
        Task.detached(priority: .utility) {
            await ArtworkCache.shared.cacheOfflineArtwork(forCoverArt: coverArt, server: server)
        }
    }

    /// Returns a list of cached songs that are currently on disk
    func getCachedSongs() -> [Song] {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(atPath: cacheDirectory.path)) ?? []
        let audioFiles = files.filter { $0.hasSuffix(".audio") }
        
        lock.lock()
        let dict = cachedMetadata
        lock.unlock()
        
        var cachedSongs: [Song] = []
        for (id, song) in dict {
            if audioFiles.contains(where: { $0.hasPrefix(id + "_") }) {
                cachedSongs.append(song)
            }
        }
        
        return cachedSongs.sorted { $0.title < $1.title }
    }

    /// True when this song's audio sits in the stream cache on disk, resolving
    /// bitRate/transcoding exactly the way `playerItem(songId:...)` does.
    func hasCachedAudio(for song: Song, bitRate: Int?) -> Bool {
        let transcoded = shouldTranscodeStream(songSuffix: song.suffix, songContentType: song.contentType)
        return isCached(songId: song.id, bitRate: bitRate, transcoded: transcoded)
    }

    /// Create an AVPlayerItem. Cached files are served via resource loader delegate.
    /// Non-cached files use the real URL directly for instant progressive playback,
    /// with a background download to populate the cache.
    func playerItem(songId: String, server: ServerConfig, bitRate: Int?, songSuffix: String? = nil, songContentType: String? = nil) -> AVPlayerItem {
        // Check for offline download first (these have proper file extensions)
        if let localURL = DownloadManager.shared.localURL(for: songId) {
            AppLogger.shared.log("📀 Playing from download: \(songId)")
            return AVPlayerItem(asset: AVURLAsset(url: localURL, options: Self.exactTiming))
        }

        let usesTranscoding = shouldTranscodeStream(songSuffix: songSuffix, songContentType: songContentType)

        // Build the real streaming URL
        guard let realURL = SubsonicClient.shared.streamURL(server: server, id: songId, maxBitRate: bitRate, songSuffix: songSuffix, songContentType: songContentType) else {
            return AVPlayerItem(url: URL(string: "about:blank")!)
        }

        // If cached, use resource loader delegate to serve from disk with correct UTI
        if isCached(songId: songId, bitRate: bitRate, transcoded: usesTranscoding) {
            AppLogger.shared.log("💾 Playing from cache: \(songId) | mode: \(usesTranscoding ? "mp3" : "source")")
            guard let cacheURL = cacheSchemedURL(songId: songId, bitRate: bitRate, transcoded: usesTranscoding, realURL: realURL) else {
                return Self.streamItem(realURL)
            }
            let asset = AVURLAsset(url: cacheURL, options: Self.exactTiming)
            asset.resourceLoader.setDelegate(self, queue: delegateQueue)
            return AVPlayerItem(asset: asset)
        }

        // A copy at another quality or format — saved on Wi-Fi and asked for now on a 4G set
        // lower, or before a switch from MP3 to AAC: the phone's copy plays and the network,
        // weak or not, isn't asked for a song already here.
        if let copy = substituteCopy(songId: songId, bitRate: bitRate),
           let cacheURL = cacheSchemedURL(songId: songId, bitRate: bitRate, transcoded: usesTranscoding,
                                          realURL: realURL, file: copy.lastPathComponent) {
            AppLogger.shared.log("💾 Playing from cache, another quality: \(copy.lastPathComponent)")
            let asset = AVURLAsset(url: cacheURL, options: Self.exactTiming)
            asset.resourceLoader.setDelegate(self, queue: delegateQueue)
            return AVPlayerItem(asset: asset)
        }

        // Not cached — use real URL directly for instant progressive playback
        AppLogger.shared.log("🌐 Streaming directly: \(songId) | mode: \(usesTranscoding ? "mp3" : "source")")
        // Started together, the copy left the player the server's half-written file, with no
        // audio track in it yet (CoreMedia -12640): the player asks first.
        if usesTranscoding { waitForArrival(of: songId, from: server) }
        // Its own copy comes after the next songs' (`prefetchNextTrack`): asked for here, it
        // took half the line from the player, and the next songs waited behind it.
        return Self.streamItem(realURL)
    }

    /// The stream of a song not on this phone, for a player to open before its turn. Nil when
    /// the phone has it, and when the server converts it: that would be one more conversion
    /// at a time (issue 84).
    func streamAhead(of song: Song, server: ServerConfig, bitRate: Int?) -> HeldStream? {
        guard !shouldTranscodeStream(songSuffix: song.suffix, songContentType: song.contentType),
              DownloadManager.shared.localURL(for: song.id) == nil,
              !isCached(songId: song.id, bitRate: bitRate, transcoded: false),
              substituteCopy(songId: song.id, bitRate: bitRate) == nil,
              let url = SubsonicClient.shared.streamURL(server: server, id: song.id, maxBitRate: bitRate,
                                                        songSuffix: song.suffix, songContentType: song.contentType)
        else { return nil }
        return HeldStream(url: url, copy: cacheFileURL(songId: song.id, bitRate: bitRate, transcoded: false))
    }

    /// Download audio in the background for caching (doesn't block playback)
    /// The server's stream of a song it converts as it sends, begun `offset` seconds in.
    ///
    /// Such a stream carries no length and answers no byte range, so the player can't seek
    /// past what has arrived; a jump further on asks the server to start converting from
    /// there instead. Nil when the song plays from a download or the cache, or is streamed
    /// as the file itself, all of which seek anywhere. Its copy keeps waiting for the
    /// song to arrive, as it did with the song's first stream.
    func streamItem(songId: String, server: ServerConfig, bitRate: Int?, songSuffix: String?,
                    songContentType: String?, from offset: Int) -> AVPlayerItem? {
        guard DownloadManager.shared.localURL(for: songId) == nil,
              shouldTranscodeStream(songSuffix: songSuffix, songContentType: songContentType),
              !isCached(songId: songId, bitRate: bitRate, transcoded: true),
              let url = SubsonicClient.shared.streamURL(server: server, id: songId, maxBitRate: bitRate,
                                                        songSuffix: songSuffix, songContentType: songContentType)
        else { return nil }
        guard offset > 0 else { return Self.streamItem(url) }
        return URL(string: url.absoluteString + "&timeOffset=\(offset)").map(Self.streamItem)
    }

    /// Without it a jump in a variable-rate MP3, a FLAC or a raw AAC lands by a guess: up to a
    /// minute away from where the clock says it is, and the synced lyrics with it (issue 104).
    static let exactTiming: [String: Any] = [AVURLAssetPreferPreciseDurationAndTimingKey: true]

    /// A stream from the server, with the server's custom headers when it has some.
    /// A converted AAC is a raw ADTS stream, but Navidrome before 0.65 labels it audio/mp4,
    /// which the player then fails to open: the type is told to it instead.
    static func streamItem(_ url: URL) -> AVPlayerItem {
        var options = ServerHeaders.assetOptions(for: url) ?? [:]
        // A stream converted as it is sent has no length to be exact about.
        if url.query?.contains("maxBitRate=") != true { options.merge(exactTiming) { mine, _ in mine } }
        if url.query?.contains("format=aac") == true { options[AVURLAssetOverrideMIMETypeKey] = "audio/aac" }
        let asset = AVURLAsset(url: url, options: options)
        // The player makes its own connection, outside every URLSession, and asks its
        // resource loader about a certificate the system refused, and about a client
        // certificate (mutual TLS). Only set for a server with a pinned or a client
        // certificate, so every other stream loads exactly as before.
        if ServerTrust.pins(url) {
            asset.resourceLoader.setDelegate(ServerTrust.Delegate.shared, queue: .global(qos: .userInitiated))
        }
        return AVPlayerItem(asset: asset)
    }

    /// The stream as a download asks for it: without the estimated length. A converted AAC
    /// runs some 8% past Navidrome's estimate, so a download held to it hung up early, the
    /// server's conversion never finished, and the player's late request for the song's end
    /// got a fresh conversion from the top: the song restarted near its end (issue 41).
    /// Read to its real end, the conversion completes and later requests seek within it.
    static func wholeFile(_ url: URL) -> URL {
        URL(string: url.absoluteString.replacingOccurrences(of: "&estimateContentLength=true", with: "")) ?? url
    }

    private func backgroundCache(songId: String, realURL: URL, bitRate: Int?, transcoded: Bool) {
        lock.lock()
        defer { lock.unlock() }
        // Already asked for, and held since: its turn may have come.
        guard activeTasks[songId] == nil else { return startNextCopy() }
        activeTasks[songId] = ServerTrust.session.dataTask(with: ServerHeaders.request(Self.wholeFile(realURL))) { [weak self] data, response, error in
            // Dropped by `keepCopies`, which already gave its turn away.
            guard let self, (error as? URLError)?.code != .cancelled else { return }
            defer { self.endCopy(songId) }
            guard let data, error == nil, let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                AppLogger.shared.log("❌ Copy failed: \(songId) — \(error?.localizedDescription ?? "bad response")")
                return
            }
            // Don't cache error responses (Subsonic returns HTTP 200 with error JSON/XML)
            guard data.count > 1024, data.first != 0x7B, data.first != 0x3C else { // '{' or '<'
                AppLogger.shared.log("⚠️ Copy skipped: \(songId) — not audio (\(data.count) bytes)")
                return
            }
            let fileURL = self.cacheFileURL(songId: songId, bitRate: bitRate, transcoded: transcoded)
            do {
                try data.write(to: fileURL, options: .atomic)
                self.touchFile(at: fileURL)
                self.dropLesserCopies(keeping: fileURL)
                self.persistOfflineArtwork(for: songId)
                AppLogger.shared.log("💾 Copied: \(songId) (\(data.count) bytes)")
                self.enforceCacheLimit()
            } catch { AppLogger.shared.log("❌ Copy write failed for \(songId): \(error.localizedDescription)") }
        }
        waiting.append(songId)
        startNextCopy()
    }

    /// Called with the lock held.
    private func startNextCopy() {
        guard arriving == nil, copying == nil, !waiting.isEmpty else { return }
        let songId = waiting.removeFirst()
        copying = songId
        activeTasks[songId]?.resume()
    }

    private func endCopy(_ songId: String) {
        lock.lock()
        defer { lock.unlock() }
        activeTasks.removeValue(forKey: songId)
        if copying == songId { copying = nil }
        startNextCopy()
    }

    /// Called with the lock held.
    private func dropCopies(where dropped: (String) -> Bool) {
        for songId in waiting + [copying].compactMap({ $0 }) where dropped(songId) {
            activeTasks.removeValue(forKey: songId)?.cancel()
            waiting.removeAll { $0 == songId }
            if copying == songId { copying = nil }
        }
    }

    /// Stops the copies of songs skipped or no longer next, so the server stops converting them.
    /// The song playing comes first in `songIds`. Starts none of those left: on a skip, the
    /// player is about to ask for its own song.
    func keepCopies(of songIds: [String]) {
        lock.lock()
        defer { lock.unlock() }
        if arriving?.songId != songIds.first { arriving = nil }
        dropCopies { !songIds.contains($0) }
    }

    /// The player is about to stream this song, converted as it comes: every copy makes way.
    /// Those dropped here are asked for again five seconds into the song.
    func waitForArrival(of songId: String, from server: ServerConfig) {
        lock.lock()
        defer { lock.unlock() }
        arriving = (songId, sharing.contains(server.id))
        dropCopies { _ in true }
    }

    /// The player holds this share of the song: enough, and the copies take their turns.
    // ponytail: the player loads about a minute ahead, so on a server that shares nothing the
    // next songs come near the end of this one. Feed the player from the copy if that hurts.
    func playerHolds(_ share: Double, of songId: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let arriving, arriving.songId == songId, share >= (arriving.shared ? 0.01 : 0.9) else { return }
        self.arriving = nil
        startNextCopy()
    }

    /// The song as the player will play it, on disk: the download, or the stream cache —
    /// filled now if it isn't yet. Handed back under its format's own extension, which
    /// decoders go by, as a link beside the cache's file. Nil when the server can't send it.
    func localCopy(of song: Song, server: ServerConfig, bitRate: Int?) async -> URL? {
        if let local = DownloadManager.shared.localURL(for: song.id) { return local }
        let transcoded = shouldTranscodeStream(songSuffix: song.suffix, songContentType: song.contentType)
        let file = cacheFileURL(songId: song.id, bitRate: bitRate, transcoded: transcoded)
        if !FileManager.default.fileExists(atPath: file.path) {
            guard let url = SubsonicClient.shared.streamURL(server: server, id: song.id, maxBitRate: bitRate,
                                                            songSuffix: song.suffix, songContentType: song.contentType),
                  let (data, response) = try? await ServerTrust.session.data(for: ServerHeaders.request(url)),
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  // Subsonic answers an error with 200 and a JSON or XML body.
                  data.count > 1024, data.first != 0x7B, data.first != 0x3C
            else { return nil }
            do {
                try data.write(to: file, options: .atomic)
            } catch {
                AppLogger.shared.log("❌ Local copy write failed for \(song.id): \(error.localizedDescription)")
                return nil
            }
            touchFile(at: file)
            dropLesserCopies(keeping: file)
            enforceCacheLimit()
        }
        let ext = transcoded ? TranscodeFormat.current.fileExtension : (song.suffix?.lowercased() ?? "mp3")
        let named = FileManager.default.temporaryDirectory.appendingPathComponent("\(song.id)-copy.\(ext)")
        try? FileManager.default.removeItem(at: named)
        do {
            try FileManager.default.linkItem(at: file, to: named)
        } catch {
            guard (try? FileManager.default.copyItem(at: file, to: named)) != nil else { return nil }
        }
        return named
    }

    /// Prefetch a song into cache without playing it
    func prefetch(songId: String, server: ServerConfig, bitRate: Int?, songSuffix: String? = nil, songContentType: String? = nil) {
        guard AppSettings.shared.cacheEnabled else { return }

        let usesTranscoding = shouldTranscodeStream(songSuffix: songSuffix, songContentType: songContentType)

        // Already cached or downloaded
        if isCached(songId: songId, bitRate: bitRate, transcoded: usesTranscoding) || DownloadManager.shared.isDownloaded(songId) { return }
        // A copy as good as this one, or better, already here.
        if let copy = bestCopy(of: songId), copy.quality >= bitRate ?? Int.max { return }

        guard let realURL = SubsonicClient.shared.streamURL(server: server, id: songId, maxBitRate: bitRate, songSuffix: songSuffix, songContentType: songContentType) else { return }
        AppLogger.shared.log("🔮 Prefetching: \(songId)")
        backgroundCache(songId: songId, realURL: realURL, bitRate: bitRate, transcoded: usesTranscoding)
    }

    /// Clear the entire audio cache
    func clearCache() {
        lock.lock()
        cachedMetadata.removeAll()
        lock.unlock()
        persistMetadata([:])

        let fm = FileManager.default
        if let files = try? fm.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) {
            for file in files {
                try? fm.removeItem(at: file)
            }
        }
        AppLogger.shared.log("🗑 Audio cache cleared")
    }

    /// Current cache size in bytes
    var currentCacheSizeBytes: Int64 {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return files.reduce(Int64(0)) { total, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return total + Int64(size)
        }
    }

    var currentCacheSizeFormatted: String {
        let bytes = currentCacheSizeBytes
        if bytes > 1_000_000_000 {
            return String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
        } else if bytes > 1_000_000 {
            return String(format: "%.1f MB", Double(bytes) / 1_000_000)
        }
        return String(format: "%.0f KB", Double(bytes) / 1_000)
    }

    // MARK: - Cache File Management

    private func cacheFileURL(songId: String, bitRate: Int?, transcoded: Bool) -> URL {
        let suffix = bitRate.map { "_\($0)" } ?? "_orig"
        // The format is in the name, so switching MP3/AAC never serves the other's copy.
        let mode = transcoded ? (TranscodeFormat.current == .mp3 ? "_mp3" : "_\(TranscodeFormat.current.rawValue)") : "_src"
        return cacheDirectory.appendingPathComponent("\(songId)\(suffix)\(mode).audio")
    }

    /// Throws away every cached copy of a song, whatever its quality: a copy the player
    /// refused may be a broken one, and it would be served again on the next try.
    func discardCached(songId: String) {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(atPath: cacheDirectory.path)) ?? []
        for name in files where name.hasPrefix(songId + "_") && name.hasSuffix(".audio") {
            try? fm.removeItem(at: cacheDirectory.appendingPathComponent(name))
        }
    }

    func isCached(songId: String, bitRate: Int?, transcoded: Bool) -> Bool {
        FileManager.default.fileExists(atPath: cacheFileURL(songId: songId, bitRate: bitRate, transcoded: transcoded).path)
    }

    // MARK: - A copy at any quality

    /// Each cached song's best copy by song id, read from the folder at most every few
    /// seconds: checking a whole queue doesn't list it once per song.
    private var bestCopies: [String: String] = [:]
    private var bestCopiesRead = Date.distantPast

    /// A copy's quality from its name ("<id>_<bitrate or orig>_<mode>.audio"): the
    /// original above any bitrate.
    private static func quality(of name: String) -> Int {
        let parts = name.split(separator: "_")
        guard parts.count >= 3 else { return 0 }
        let quality = parts[parts.count - 2]
        return quality == "orig" ? Int.max : Int(quality) ?? 0
    }

    /// The song's best copy in the cache, whatever quality or format it was saved at.
    func bestCopy(of songId: String) -> (url: URL, quality: Int)? {
        lock.lock()
        if Date().timeIntervalSince(bestCopiesRead) > 5 {
            var best: [String: String] = [:]
            let names = (try? FileManager.default.contentsOfDirectory(atPath: cacheDirectory.path)) ?? []
            for name in names where name.hasSuffix(".audio") {
                let parts = name.split(separator: "_")
                guard parts.count >= 3 else { continue }
                let id = parts.dropLast(2).joined(separator: "_")
                if best[id].map({ Self.quality(of: $0) < Self.quality(of: name) }) ?? true { best[id] = name }
            }
            bestCopies = best
            bestCopiesRead = Date()
        }
        let name = bestCopies[songId]
        lock.unlock()
        guard let name else { return nil }
        let url = cacheDirectory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? (url, Self.quality(of: name)) : nil
    }

    /// A better copy just saved: the song's lower ones would never play again, only take
    /// room the cache limit then counts.
    func dropLesserCopies(keeping kept: URL) {
        let name = kept.lastPathComponent
        let parts = name.split(separator: "_")
        guard parts.count >= 3 else { return }
        let songId = parts.dropLast(2).joined(separator: "_")
        let fm = FileManager.default
        for other in (try? fm.contentsOfDirectory(atPath: cacheDirectory.path)) ?? []
        where other != name && other.hasPrefix(songId + "_") && other.hasSuffix(".audio") {
            let otherParts = other.split(separator: "_")
            guard otherParts.count >= 3, otherParts.dropLast(2).joined(separator: "_") == songId,
                  Self.quality(of: other) < Self.quality(of: name) else { continue }
            try? fm.removeItem(at: cacheDirectory.appendingPathComponent(other))
        }
        lock.lock(); bestCopiesRead = .distantPast; lock.unlock()
    }

    /// The copy to play instead of the network: one at least as good as asked for, or any
    /// copy at all on a metered network — a weak 4G is where a stream stalls — or with none.
    /// On Wi-Fi a lower copy gives way to the quality asked for.
    private func substituteCopy(songId: String, bitRate: Int?) -> URL? {
        guard let copy = bestCopy(of: songId) else { return nil }
        let constrained = ServerManager.shared.isExpensiveNetwork || !ServerManager.shared.hasNetwork
            || AppSettings.shared.offlineMode
        return copy.quality >= bitRate ?? Int.max || constrained ? copy.url : nil
    }

    /// Update modification date (for LRU)
    private func touchFile(at url: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    // MARK: - Cache Eviction (LRU)

    func enforceCacheLimit() {
        guard AppSettings.shared.cacheEnabled else { return }
        let maxBytes = Int64(AppSettings.shared.cacheMaxSize) * 1_000_000 // MB → bytes
        guard maxBytes > 0 else { return }

        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return }

        // Build list with metadata
        struct CacheEntry {
            let url: URL
            let size: Int64
            let modified: Date
        }

        var entries: [CacheEntry] = []
        var totalSize: Int64 = 0
        for file in files {
            guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { continue }
            let size = Int64(values.fileSize ?? 0)
            let modified = values.contentModificationDate ?? .distantPast
            entries.append(CacheEntry(url: file, size: size, modified: modified))
            totalSize += size
        }

        guard totalSize > maxBytes else { return }

        // Sort by modification date ascending (oldest = least recently used first)
        entries.sort { $0.modified < $1.modified }

        var freed: Int64 = 0
        for entry in entries {
            guard totalSize - freed > maxBytes else { break }
            try? fm.removeItem(at: entry.url)
            freed += entry.size
            AppLogger.shared.log("🗑 Cache evict: \(entry.url.lastPathComponent) (\(entry.size) bytes)")
        }
    }

    // MARK: - Custom URL Scheme

    /// Encode the real URL into a custom-scheme URL: musika-cache://<songId>?br=<bitRate>&mode=<mode>&real=<encodedRealURL>
    private func cacheSchemedURL(songId: String, bitRate: Int?, transcoded: Bool, realURL: URL, file: String? = nil) -> URL? {
        var components = URLComponents()
        components.scheme = cacheScheme
        components.host = songId
        var queryItems = [URLQueryItem(name: "real", value: realURL.absoluteString)]
        // A copy saved at another quality, played in place of the one asked for.
        if let file { queryItems.append(URLQueryItem(name: "file", value: file)) }
        if let br = bitRate {
            queryItems.append(URLQueryItem(name: "br", value: String(br)))
        }
        queryItems.append(URLQueryItem(name: "mode", value: transcoded ? "mp3" : "source"))
        components.queryItems = queryItems
        return components.url
    }

    /// Parse song ID, bitrate, and real URL from a custom-scheme URL
    private func parseSchemeURL(_ url: URL) -> (songId: String, bitRate: Int?, transcoded: Bool, realURL: URL, file: String?)? {
        guard url.scheme == cacheScheme else { return nil }
        let songId = url.host ?? ""
        guard !songId.isEmpty else { return nil }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = components?.queryItems ?? []
        guard let realString = items.first(where: { $0.name == "real" })?.value,
              let realURL = URL(string: realString) else { return nil }
        let bitRate = items.first(where: { $0.name == "br" })?.value.flatMap(Int.init)
        let transcoded = items.first(where: { $0.name == "mode" })?.value == "mp3"
        // Only a name in the cache folder, never a path out of it.
        let file = items.first(where: { $0.name == "file" })?.value.flatMap { $0.contains("/") ? nil : $0 }
        return (songId, bitRate, transcoded, realURL, file)
    }

    // MARK: - AVAssetResourceLoaderDelegate

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard let url = loadingRequest.request.url,
              let parsed = parseSchemeURL(url) else {
            return false
        }

        let songId = parsed.songId
        let bitRate = parsed.bitRate
        let realURL = parsed.realURL
        let fileURL = cacheFileURL(songId: songId, bitRate: bitRate, transcoded: parsed.transcoded)
        // The copy chosen in its place, when one was; a download still lands under its own name.
        let readURL = parsed.file.map { cacheDirectory.appendingPathComponent($0) } ?? fileURL

        // Serve from cache if available
        if FileManager.default.fileExists(atPath: readURL.path),
           let data = try? Data(contentsOf: readURL) {
            let contentType = detectUTI(from: data)
            if isUnsupportedPlaybackType(contentType) {
                AppLogger.shared.log("🗑 Removing unsupported cached audio for \(songId) | UTI: \(contentType)")
                try? FileManager.default.removeItem(at: readURL)
                // Fall through to download below
            } else {
                serve(data: data, contentType: contentType, loadingRequest: loadingRequest)
                touchFile(at: readURL)
                return true
            }
        }

        // Download, cache, then serve
        let task = ServerTrust.session.dataTask(with: ServerHeaders.request(Self.wholeFile(realURL))) { [weak self] data, response, error in
            guard let self = self else {
                loadingRequest.finishLoading(with: URLError(.cancelled))
                return
            }
            if let error = error {
                AppLogger.shared.log("❌ ResourceLoader: download error: \(error.localizedDescription)")
                loadingRequest.finishLoading(with: error)
                return
            }
            guard let data = data, let response = response as? HTTPURLResponse, (200...299).contains(response.statusCode) else {
                let status = (response as? HTTPURLResponse)?.statusCode ?? -1
                AppLogger.shared.log("❌ ResourceLoader: bad response status \(status)")
                loadingRequest.finishLoading(with: URLError(.badServerResponse))
                return
            }
            // Write to cache
            if AppSettings.shared.cacheEnabled {
                do {
                    try data.write(to: fileURL, options: .atomic)
                    self.touchFile(at: fileURL)
                    self.dropLesserCopies(keeping: fileURL)
                    self.persistOfflineArtwork(for: songId)
                    self.enforceCacheLimit()
                } catch {
                    AppLogger.shared.log("⚠️ Cache write failed: \(error.localizedDescription)")
                }
            }

            // Detect content type UTI from actual file data (not MIME header)
            let contentType = self.detectUTI(from: data)

            if self.isUnsupportedPlaybackType(contentType) {
                AppLogger.shared.log("❌ ResourceLoader: unsupported stream format for \(songId) | UTI: \(contentType)")
            }

            self.serve(data: data, contentType: contentType, loadingRequest: loadingRequest)
        }

        lock.lock()
        activeTasks[songId] = task
        lock.unlock()
        task.resume()

        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        if let url = loadingRequest.request.url, let parsed = parseSchemeURL(url) {
            lock.lock()
            // A copy of the same song has its turn in the queue: only `keepCopies` ends it early.
            let isCopy = copying == parsed.songId || waiting.contains(parsed.songId)
            let task = isCopy ? nil : activeTasks.removeValue(forKey: parsed.songId)
            lock.unlock()
            task?.cancel()
        }
    }

    private func serveFromFile(fileURL: URL, loadingRequest: AVAssetResourceLoadingRequest) {
        guard let data = try? Data(contentsOf: fileURL) else {
            AppLogger.shared.log("❌ serveFromFile: can't open \(fileURL.lastPathComponent)")
            loadingRequest.finishLoading(with: URLError(.cannotOpenFile))
            return
        }

        // Detect content type from file magic bytes (the .audio extension is unrecognisable)
        let contentType = detectUTI(from: data)

        serve(data: data, contentType: contentType, loadingRequest: loadingRequest)
    }

    private func serve(data: Data, contentType: String, loadingRequest: AVAssetResourceLoadingRequest) {
        if isUnsupportedPlaybackType(contentType) {
            loadingRequest.finishLoading(with: URLError(.fileDoesNotExist))
            return
        }

        if let infoRequest = loadingRequest.contentInformationRequest {
            infoRequest.contentType = contentType
            infoRequest.contentLength = Int64(data.count)
            infoRequest.isByteRangeAccessSupported = true
        }

        if let dataRequest = loadingRequest.dataRequest {
            let offset = Int(dataRequest.requestedOffset)
            let length = dataRequest.requestedLength
            let end = min(offset + length, data.count)
            if offset < data.count {
                dataRequest.respond(with: data[offset..<end])
            }
        }

        loadingRequest.finishLoading()
    }

    /// The quality heard for `song`: its own file's, or that of the copy the server converts.
    /// ponytail: a better copy kept from an earlier setting shows as the setting's quality.
    func playedFormat(of song: Song) -> String? {
        guard !song.isPreview else { return nil }
        if let file = DownloadManager.shared.localURL(for: song.id) {
            let kept = file.pathExtension.lowercased()
            return kept.isEmpty || kept == song.suffix?.lowercased() ? song.fileFormat : kept.uppercased()
        }
        guard shouldTranscodeStream(songSuffix: song.suffix, songContentType: song.contentType) else { return song.fileFormat }
        return "\(TranscodeFormat.current.label) \(AppSettings.shared.effectiveStreamingQuality.bitRate ?? 320)"
    }

    private func shouldTranscodeStream(songSuffix: String?, songContentType: String?) -> Bool {
        let suffix = songSuffix?.lowercased() ?? ""
        let contentType = songContentType?.lowercased() ?? ""
        let isLossless = AppSettings.shared.effectiveStreamingQuality == .lossless

        // Lossy formats iOS can play natively — never transcode
        let nativeSuffixes: Set<String> = ["mp3", "m4a", "aac", "wav", "aif", "aiff", "caf", "mp4", "m4b"]
        // Lossless formats iOS can play natively — transcode only if quality != lossless
        let losslessNativeSuffixes: Set<String> = ["flac", "alac"]

        if !suffix.isEmpty {
            if nativeSuffixes.contains(suffix) { return false }
            if losslessNativeSuffixes.contains(suffix) { return !isLossless }
            // Everything else (ogg, opus, wma, ape, etc.) always needs transcoding
            return true
        }

        if !contentType.isEmpty {
            let nativeContentTypes = [
                "audio/mpeg", "audio/mp3", "audio/mp4", "audio/x-m4a", "audio/aac",
                "audio/wav", "audio/x-wav", "audio/aiff", "audio/x-aiff", "audio/vnd.wave"
            ]
            if nativeContentTypes.contains(where: { contentType.contains($0) }) { return false }
            if contentType.contains("flac") { return !isLossless }
            return true
        }

        return false
    }

    private func isUnsupportedPlaybackType(_ contentType: String) -> Bool {
        let normalized = contentType.lowercased()
        // Only OGG (Vorbis/Opus) is unsupported on iOS. FLAC is natively supported since iOS 11.
        return normalized == "org.xiph.ogg"
    }

    /// Detect audio format UTI from file magic bytes
    func detectUTI(from data: Data) -> String {
        guard data.count >= 12 else { return UTType.mp3.identifier }
        let bytes = [UInt8](data.prefix(12))

        // FLAC: "fLaC"
        if bytes[0] == 0x66, bytes[1] == 0x4C, bytes[2] == 0x61, bytes[3] == 0x43 {
            return "org.xiph.flac"
        }
        // OGG/Opus: "OggS"
        if bytes[0] == 0x4F, bytes[1] == 0x67, bytes[2] == 0x67, bytes[3] == 0x53 {
            return "org.xiph.ogg"
        }
        // WAV: "RIFF"
        if bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46 {
            return UTType.wav.identifier
        }
        // MP4/M4A: "ftyp" at offset 4
        if data.count >= 8, bytes[4] == 0x66, bytes[5] == 0x74, bytes[6] == 0x79, bytes[7] == 0x70 {
            return UTType.mpeg4Audio.identifier
        }
        // AAC in ADTS frames (the server's `aac` transcoding): sync word with layer bits 00.
        // Checked before MP3's frame sync, which would otherwise claim it.
        if bytes[0] == 0xFF, (bytes[1] & 0xF6) == 0xF0 {
            return UTType("public.aac-audio")?.identifier ?? "public.aac-audio"
        }
        // MP3: ID3 tag
        if bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 {
            return UTType.mp3.identifier
        }
        // MP3: frame sync
        if bytes[0] == 0xFF, (bytes[1] & 0xE0) == 0xE0 {
            return UTType.mp3.identifier
        }
        // Default to MP3 (most common transcoded format)
        return UTType.mp3.identifier
    }
}

/// A raw AAC stream (ADTS), as Navidrome converts to: its true length, counted frame by frame.
enum ADTS {
    private static let rates: [Double] = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050,
                                          16000, 12000, 11025, 8000, 7350]

    /// Seconds of audio in the file, or nil when it isn't ADTS.
    static func duration(of url: URL) -> Double? {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        return data.withUnsafeBytes { (b: UnsafeRawBufferPointer) -> Double? in
            var i = 0, frames = 0
            var rate: Double?
            while i + 7 <= b.count, b[i] == 0xFF, b[i + 1] & 0xF6 == 0xF0 {
                let length = Int(b[i + 3] & 0x03) << 11 | Int(b[i + 4]) << 3 | Int(b[i + 5]) >> 5
                guard length >= 7 else { break }
                if rate == nil {
                    let index = Int(b[i + 2] >> 2) & 0x0F
                    guard index < rates.count else { return nil }
                    rate = rates[index]
                }
                frames += 1
                i += length
            }
            guard let rate, frames > 0 else { return nil }
            return Double(frames) * 1024 / rate
        }
    }

    /// An ADTS file more than three seconds shorter than its song.
    static func isCut(_ url: URL, for song: Song) -> Bool {
        guard let expected = song.duration, expected > 10, let real = duration(of: url) else { return false }
        return real < Double(expected) - 3
    }
}

/// The player's half of `ServerTrust`: a stream from a server whose certificate the user
/// trusted, or that asks for a client certificate, plays like the API calls and covers do.
/// Should the player not pass a client-certificate challenge on, the stream fails, but the
/// copy cached beside it (`backgroundCache`, through `ServerTrust.session`) and downloads
/// still play. Declared here, beside AVFoundation,
/// so the models don't have to import it.
extension ServerTrust.Delegate: AVAssetResourceLoaderDelegate {
    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForResponseTo authenticationChallenge: URLAuthenticationChallenge) -> Bool {
        let (disposition, credential) = ServerTrust.answer(authenticationChallenge)
        guard disposition == .useCredential, let credential else { return false }
        authenticationChallenge.sender?.use(credential, for: authenticationChallenge)
        return true
    }
}
