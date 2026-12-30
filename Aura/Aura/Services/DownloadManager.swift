import Foundation
import SwiftUI
import CryptoKit
#if os(iOS)
import ActivityKit
import AVFoundation
#endif

enum DownloadItemState: String {
    case waiting, downloading, completed, failed, cancelled, paused
}

struct DownloadQueueItem: Identifiable {
    let id: String // songId
    let song: Song
    var state: DownloadItemState
    var progress: Double
    var error: String?
}

@Observable
final class DownloadManager: NSObject {
    static let shared = DownloadManager()

    /// Playlists kept downloaded: the songs added to them download whenever Aura comes to
    /// the front with the server in reach.
    /// Stands for Favorite Songs among the kept playlists.
    static let favoritesId = "aura.favorites"

    private(set) var keptPlaylistIds = Set(UserDefaults.standard.stringArray(forKey: "aura.keptPlaylists") ?? [])

    func setKeepDownloaded(_ playlistId: String, _ keep: Bool) {
        if keep { keptPlaylistIds.insert(playlistId) } else { keptPlaylistIds.remove(playlistId) }
        UserDefaults.standard.set(Array(keptPlaylistIds), forKey: "aura.keptPlaylists")
        if keep { Task { await syncKeptPlaylists() } }
    }

    // ponytail: adds only — a song taken out of a playlist stays downloaded, since it may
    // have been downloaded for itself or for an album too.
    func syncKeptPlaylists() async {
        guard !keptPlaylistIds.isEmpty, !AppSettings.shared.offlineMode, ServerManager.shared.hasNetwork,
              let server = ServerManager.shared.currentServer else { return }
        // A server update can rename every song: looked at first, or all would download again.
        await LibraryIndex.shared.settled()
        for id in keptPlaylistIds {
            guard !isGroupDownloading(id) else { continue }
            let name: String, songs: [Song]
            if id == Self.favoritesId {
                guard let starred = try? await SubsonicClient.shared.getStarred2(server: server) else { continue }
                (name, songs) = (String(localized: "Favorite Songs"), starred.song ?? [])
            } else {
                guard let playlist = try? await SubsonicClient.shared.getPlaylist(server: server, id: id) else { continue }
                (name, songs) = (playlist.name, playlist.entry ?? [])
            }
            let missing = songs.filter { !isDownloaded($0.id) }
            guard !missing.isEmpty else { continue }
            AppLogger.shared.log("⬇️ Kept playlist \(name): \(missing.count) new songs")
            await downloadAlbum(missing, groupId: id, name: name)
        }
    }

    var downloadedSongs: [DownloadedSong] = [] {
        didSet { downloadedIndex = Dictionary(downloadedSongs.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a }) }
    }
    /// Each download's place in `downloadedSongs` by song id: song rows ask about every
    /// song they draw, and a search through the whole list each time added up.
    @ObservationIgnored private var downloadedIndex: [String: Int] = [:]
    /// Set by the onboarding's "Use Without a Server": Home opens the Files picker once.
    var importOnOpen = false
    var activeDownloads: Set<String> = []
    var downloadProgress: [String: Double] = [:]  // songId -> 0.0...1.0
    var currentDownloadTitle: String?
    var currentDownloadAlbum: String?
    var totalQueueCount: Int = 0
    var completedQueueCount: Int = 0
    var queueItems: [DownloadQueueItem] = [] {
        didSet {
            // Persist only on membership/state changes — progress ticks mutate the
            // array many times per second and don't need to hit disk.
            let states = Dictionary(queueItems.map { ($0.id, $0.state) }, uniquingKeysWith: { $1 })
            if states != itemStates {
                itemStates = states
                saveQueue()
            }
        }
    }
    /// Per-song queue state for row badges; only updates on state transitions,
    /// not on progress ticks, so idle rows don't re-render while another song downloads.
    private(set) var itemStates: [String: DownloadItemState] = [:]
    // Group download tracking: maps a groupId (album/playlist id) to songIds
    var activeGroupDownloads: [String: Set<String>] = [:]
    var groupDownloadCompleted: [String: Int] = [:]
    var groupDownloadTotal: [String: Int] = [:]
    /// What each group is called (an album, a playlist, Favorite Songs), for the download card.
    var groupNames: [String: String] = [:]
    private var cancelledIds: Set<String> = []
    /// When true, the serial batch drivers (`downloadAlbum`, the artist multi-album loop)
    /// stop spawning new downloads. Set by Pause All / Stop All; cleared when a fresh
    /// batch begins or downloads are resumed. Without this, halting only cancels the one
    /// song currently in flight while the loop keeps starting the next.
    var isHalted = false
    /// Songs the user has paused — distinct from cancelled so we can resume them later.
    /// When a song is in this set, the download task being cancelled is treated as a pause.
    private var pausedIds: Set<String> = []
    /// Subset of paused songs that were parked automatically because the network was
    /// unavailable (not user-paused) — these auto-resume when the server comes back.
    private var networkPausedIds: Set<String> = []
    private var activeTasks: [String: Task<Void, Never>] = [:]
    private var activeURLTasks: [String: URLSessionDownloadTask] = [:]
    /// Song currently being downloaded — drives the progress ring in DownloadIndicatorView
    var currentDownloadId: String?

    var hasPaused: Bool { queueItems.contains { $0.state == .paused } }

    var isDownloading: Bool { !activeDownloads.isEmpty }
    /// Files coming in from the Files app: how many are done, of how many, and the one now.
    var importProgress: (done: Int, total: Int, current: String)?
    /// The progress card above the mini player: downloads, or files coming in.
    var showsCard: Bool { isDownloading || importProgress != nil }
    /// Set by a tap on a downloads notification: the app opens their list.
    var listAsked = false

    private let metadataKey = "musika_downloaded_songs"
    private let queueKey = "musika_download_queue"

    /// Continuations parked by `downloadSong` while the delegate drives the transfer.
    /// MainActor-only access.
    private var pendingContinuations: [String: CheckedContinuation<Void, Error>] = [:]

    /// Song metadata readable from the URLSession delegate queue (off-main).
    private let knownSongsLock = NSLock()
    private var knownSongs: [String: Song] = [:]
    /// Background tasks set aside on relaunch (all but one): their cancellation must not
    /// mark the row cancelled, since it goes back in line. Read off-main, hence the lock.
    private let droppedTasksLock = NSLock()
    private var droppedTasks: Set<Int> = []

    /// Background session: transfers keep running while the app is suspended and
    /// survive a system kill (iOS relaunches us via handleEventsForBackgroundURLSession).
    @ObservationIgnored
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: "\(Bundle.main.bundleIdentifier ?? "com.adrbn.aura").downloads")
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    /// Made once, like the audio cache's: asked for per song row, it went to the disk each time.
    @ObservationIgnored private lazy var downloadsDirectory: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return Self.backupExcludedDirectory(docs.appendingPathComponent("Downloads"))
    }()

    /// Resume blobs for paused/interrupted transfers — kept outside the Downloads
    /// directory so the orphan cleanup never touches them. Survives relaunch.
    private var resumeDataDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return Self.backupExcludedDirectory(support.appendingPathComponent("musika_download_resume"))
    }

    /// Creates the directory if needed and keeps it out of iCloud backups —
    /// downloads are re-fetchable from the server and shouldn't inflate backups.
    private static func backupExcludedDirectory(_ dir: URL) -> URL {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var url = dir
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return dir
    }

    /// Headroom required before starting a download so a transfer can't fill the volume.
    private static let minimumFreeDiskSpace: Int64 = 200_000_000

    private func hasSufficientDiskSpace() -> Bool {
        #if os(tvOS)
        // No downloads on the Apple TV, and no volume capacity key to ask.
        return true
        #else
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        guard let values = try? docs.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let available = values.volumeAvailableCapacityForImportantUsage else { return true }
        return available > Self.minimumFreeDiskSpace
        #endif
    }

    private func resumeDataURL(for songId: String) -> URL {
        resumeDataDirectory.appendingPathComponent("\(songId).resume")
    }

    private func saveResumeData(_ data: Data, for songId: String) {
        try? data.write(to: resumeDataURL(for: songId), options: .atomic)
    }

    /// Returns and deletes the stored resume blob — it's single-use.
    private func consumeResumeData(for songId: String) -> Data? {
        let url = resumeDataURL(for: songId)
        guard let data = try? Data(contentsOf: url) else { return nil }
        try? FileManager.default.removeItem(at: url)
        return data
    }

    private func deleteResumeData(for songId: String) {
        try? FileManager.default.removeItem(at: resumeDataURL(for: songId))
    }

    override init() {
        super.init()
        loadMetadata()
        restoreQueue()
        cleanupOrphanedFiles()
        reattachBackgroundSession()
    }

    private func rememberSong(_ song: Song) {
        knownSongsLock.lock()
        knownSongs[song.id] = song
        knownSongsLock.unlock()
    }

    private func knownSong(_ id: String) -> Song? {
        knownSongsLock.lock()
        defer { knownSongsLock.unlock() }
        return knownSongs[id]
    }

    /// Re-adopt download tasks that kept running while the app was dead
    /// (system kill — user force-quit cancels them, which restoreQueue covers).
    private func reattachBackgroundSession() {
        session.getAllTasks { all in
            // Keep the furthest-along transfer only; the rest go back in line and run one
            // after another. An older build could leave hundreds running at once, every
            // row at 0 % and none actually moving.
            let tasks = all.filter { $0.state == .running || $0.state == .suspended }
                .sorted { $0.countOfBytesReceived > $1.countOfBytesReceived }
            // The songs handed over on leaving the app keep going (handOffQueueForBackground).
            let kept = Array(tasks.prefix(Self.backgroundHandoff))
            let extras = Array(tasks.dropFirst(Self.backgroundHandoff))
            self.droppedTasksLock.lock()
            self.droppedTasks.formUnion(extras.map(\.taskIdentifier))
            self.droppedTasksLock.unlock()
            for task in extras {
                guard let songId = task.taskDescription else { task.cancel(); continue }
                (task as? URLSessionDownloadTask)?.cancel { data in
                    if let data { self.saveResumeData(data, for: songId) }
                }
            }
            Task { @MainActor in
                for task in extras {
                    guard let songId = task.taskDescription,
                          let idx = self.queueItems.firstIndex(where: { $0.id == songId }) else { continue }
                    self.pausedIds.remove(songId)
                    self.queueItems[idx].state = .waiting
                }
                for task in kept {
                    guard let songId = task.taskDescription,
                          let downloadTask = task as? URLSessionDownloadTask else { continue }
                    self.activeURLTasks[songId] = downloadTask
                    self.activeDownloads.insert(songId)
                    // The card names the song instead of a bare "Downloading…".
                    if let song = self.knownSong(songId) {
                        self.currentDownloadId = songId
                        self.currentDownloadTitle = song.title
                        self.currentDownloadAlbum = song.album
                    }
                    self.pausedIds.remove(songId)
                    if let idx = self.queueItems.firstIndex(where: { $0.id == songId }) {
                        self.queueItems[idx].state = .downloading
                    }
                    AppLogger.shared.log("🔄 Re-attached in-flight download: \(songId)")
                }
                self.restartWaitingDownloads()
            }
        }
    }

    /// How many songs go to the system at once when the app leaves the screen.
    static let backgroundHandoff = 20

    /// iOS treats a transfer started while the app is in the background as discretionary
    /// and wakes the app only once every transfer is done, so one song after another
    /// stalls as soon as the app leaves the screen. Leaving hands the next songs in line
    /// to the session at once; they finish while the app sleeps.
    @MainActor
    func handOffQueueForBackground() {
        guard let server = ServerManager.shared.currentServer, !isHalted,
              ServerManager.shared.hasNetwork, !AppSettings.shared.offlineMode else { return }
        let free = Self.backgroundHandoff - activeDownloads.count
        guard free > 0 else { return }
        let next = queueItems.filter { $0.state == .waiting && !activeDownloads.contains($0.id) }.prefix(free)
        for item in next {
            guard let url = buildDownloadURL(server: server, id: item.id) else { continue }
            rememberSong(item.song)
            activeDownloads.insert(item.id)
            let task = consumeResumeData(for: item.id).map { session.downloadTask(withResumeData: $0) }
                ?? session.downloadTask(with: ServerHeaders.request(url))
            task.taskDescription = item.id
            activeURLTasks[item.id] = task
            if let idx = queueItems.firstIndex(where: { $0.id == item.id }) { queueItems[idx].state = .downloading }
            task.resume()
        }
        if !next.isEmpty { AppLogger.shared.log("🌙 Handed \(next.count) download(s) to the system for the background") }
    }

    /// Queue items persisted as `.waiting` belong to a batch whose driver died with
    /// the process — restart them, or park them as paused when offline.
    @MainActor
    private func restartWaitingDownloads() {
        let waiting = queueItems.filter {
            $0.state == .waiting && activeTasks[$0.id] == nil && !activeDownloads.contains($0.id)
        }
        guard !waiting.isEmpty else { return }
        if AppSettings.shared.offlineMode || !ServerManager.shared.hasNetwork {
            for item in waiting {
                pausedIds.insert(item.id)
                networkPausedIds.insert(item.id)
                if let idx = queueItems.firstIndex(where: { $0.id == item.id }) {
                    queueItems[idx].state = .paused
                    queueItems[idx].error = String(localized: "Network unavailable")
                }
            }
            AppLogger.shared.log("📴 Parked \(waiting.count) download(s) — network unavailable")
            return
        }
        AppLogger.shared.log("🔁 Restarting \(waiting.count) queued download(s) from last session")
        downloadSerially(waiting.map(\.song))
    }

    /// One song after another, like an album. Starting each in its own task handed the
    /// whole batch to the session at once: hundreds of rows read as downloading while
    /// none moved, and the card lost track of which one was actually going.
    @MainActor
    private func downloadSerially(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        isHalted = false
        Task { await downloadAlbum(songs, isBatchStart: false) }
    }

    /// Clears a paused row's flags and puts it back in line, without starting it.
    @MainActor
    private func requeue(_ songId: String) -> Song? {
        guard let idx = queueItems.firstIndex(where: { $0.id == songId && $0.state == .paused }) else { return nil }
        pausedIds.remove(songId)
        networkPausedIds.remove(songId)
        cancelledIds.remove(songId)
        queueItems[idx].state = .waiting
        if !FileManager.default.fileExists(atPath: resumeDataURL(for: songId).path) {
            queueItems[idx].progress = 0
        }
        queueItems[idx].error = nil
        return queueItems[idx].song
    }

    /// Exporting hands over the file itself, so it is always the original — the point of
    /// "export" is the actual track, not a copy re-encoded to a listening preference.
    func buildExportURL(server: ServerConfig, id: String) -> URL? {
        buildTransferURL(server: server, id: id, capBitRate: nil)
    }

    // MARK: - Whole library
    // Settings' "Download Entire Library", on the phone and the Mac alike. `progress` gets
    // each step's line while it runs and nil once it's over.

    /// Every song on the server, in batches.
    private func allServerSongs(server: ServerConfig, progress: @escaping @MainActor (String?) -> Void) async throws -> [Song] {
        var allSongs: [Song] = []
        var offset = 0
        let batchSize = 500
        while true {
            let batch = try await SubsonicClient.shared.search3(server: server, query: "", songCount: batchSize, songOffset: offset)
            let songs = batch.song ?? []
            if songs.isEmpty { break }
            allSongs.append(contentsOf: songs)
            offset += songs.count
            await progress(String(localized: "Found \(allSongs.count) songs..."))
            if songs.count < batchSize { break }
        }
        return allSongs
    }

    func downloadEntireLibrary(server: ServerConfig, progress: @escaping @MainActor (String?) -> Void) async {
        await progress(String(localized: "Scanning library..."))
        do {
            let allSongs = try await allServerSongs(server: server, progress: progress)
            // Filter out already-downloaded songs
            let downloadedIds = Set(downloadedSongs.map { $0.id })
            let toDownload = allSongs.filter { !downloadedIds.contains($0.id) }
            AppLogger.shared.log("Download All: \(toDownload.count) songs to download (\(allSongs.count) total, \(downloadedIds.count) already downloaded)")
            if toDownload.isEmpty {
                await MainActor.run {
                    progress(nil)
                    ToastManager.shared.show(String(localized: "All songs already downloaded!"), icon: "checkmark.circle.fill")
                }
                return
            }
            await progress(String(localized: "Downloading \(toDownload.count) songs..."))
            await downloadAlbum(toDownload, groupId: "library-all", name: String(localized: "Library"))
            await MainActor.run {
                progress(nil)
                ToastManager.shared.show(String(localized: "Download complete!"), icon: "checkmark.circle.fill")
            }
        } catch {
            AppLogger.shared.log("Download All failed: \(error.localizedDescription)")
            await MainActor.run {
                progress(nil)
                ToastManager.shared.show(String(localized: "Download failed"), icon: "xmark.circle")
            }
        }
    }

    /// Every song's original file, written into `folderURL`, which the caller has access to.
    func exportEntireLibrary(server: ServerConfig, to folderURL: URL, progress: @escaping @MainActor (String?) -> Void) async {
        await progress(String(localized: "Scanning library..."))
        do {
            let allSongs = try await allServerSongs(server: server, progress: progress)
            if allSongs.isEmpty {
                await MainActor.run {
                    progress(nil)
                    ToastManager.shared.show(String(localized: "No songs found"), icon: "xmark.circle")
                }
                return
            }

            var exported = 0
            var failed = 0
            for song in allSongs {
                await progress(String(localized: "Exporting \(exported + 1)/\(allSongs.count): \(song.title)"))
                do {
                    guard let url = buildExportURL(server: server, id: song.id) else { continue }
                    let (data, _) = try await ServerTrust.session.data(for: ServerHeaders.request(url))
                    let ext = song.suffix ?? "mp3"
                    let artist = song.artist ?? "Unknown Artist"
                    // Sanitize filename
                    let safeName = "\(artist) - \(song.title)".replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
                    let fileName = "\(safeName).\(ext)"
                    let destURL = folderURL.appendingPathComponent(fileName)
                    try data.write(to: destURL)
                    exported += 1
                } catch {
                    failed += 1
                    AppLogger.shared.log("❌ Export failed for \(song.title): \(error.localizedDescription)")
                }
            }

            await MainActor.run { [exported, failed] in
                progress(nil)
                if failed == 0 {
                    ToastManager.shared.show(String(localized: "Exported \(exported) songs!"), icon: "checkmark.circle.fill")
                } else {
                    ToastManager.shared.show(String(localized: "Exported \(exported), \(failed) failed"), icon: "exclamationmark.triangle")
                }
            }
        } catch {
            AppLogger.shared.log("Export All failed: \(error.localizedDescription)")
            await MainActor.run {
                progress(nil)
                ToastManager.shared.show(String(localized: "Export failed"), icon: "xmark.circle")
            }
        }
    }

    private func buildDownloadURL(server: ServerConfig, id: String) -> URL? {
        buildTransferURL(server: server, id: id, capBitRate: downloadBitRate(for: id))
    }

    /// The download quality's bit rate — or 320 kbps for an original iOS can't play (WMA,
    /// APE…), which would otherwise land on the phone as a file that never starts.
    private func downloadBitRate(for songId: String) -> Int? {
        if let cap = AppSettings.shared.downloadQuality.bitRate { return cap }
        let suffix = knownSong(songId)?.suffix?.lowercased() ?? ""
        return SubsonicClient.unplayableSuffixes.contains(suffix) ? 320 : nil
    }

    /// `stream` when a bit rate is asked for, `download` when the original is.
    ///
    /// These are not interchangeable, and using the wrong one is why the quality setting
    /// did nothing at all: the Subsonic spec defines `download` as returning the media
    /// "without transcoding or downsampling", and it ignores `maxBitRate` outright. Every
    /// download came back as the original file — a FLAC library downloaded as FLAC no
    /// matter which of the four qualities was chosen. Only `stream` transcodes.
    private func buildTransferURL(server: ServerConfig, id: String, capBitRate: Int?) -> URL? {
        let endpoint = capBitRate == nil ? "download" : "stream"
        var urlString = "\(server.baseURL)/rest/\(endpoint)?\(SubsonicClient.authQuery(for: server))&id=\(id)"
        if let capBitRate {
            // `format` as well as `maxBitRate`: without it the server is free to answer in
            // the source container, and a 320 kbps stream still wrapped as FLAC saves none
            // of the space the setting was chosen for.
            urlString += "&maxBitRate=\(capBitRate)&format=\(TranscodeFormat.current.rawValue)"
            // No estimateContentLength: a converted AAC runs some 8% past the estimate, and a
            // download held to it lost the song's last seconds (issue 41). The progress ring
            // makes the same estimate itself instead.
        } else {
            // `raw` said out loud: a server with AutoTranscodeDownload on converts a download
            // with no format to the player's transcoding, and the original came down as AAC.
            urlString += "&format=raw"
        }
        return URL(string: urlString)
    }

    /// What a downloaded file should be called on disk.
    ///
    /// A capped download arrives transcoded, so it must not keep the source's extension —
    /// naming an MP3 `.flac` leaves a file nothing can play.
    private func downloadExtension(for songId: String) -> String {
        downloadBitRate(for: songId) == nil
            ? (knownSong(songId)?.suffix ?? "mp3")
            : TranscodeFormat.current.fileExtension
    }

    // MARK: - Group progress helpers

    func groupProgress(for groupId: String) -> Double {
        guard let total = groupDownloadTotal[groupId], total > 0 else { return 0 }
        let completed = groupDownloadCompleted[groupId] ?? 0
        return Double(completed) / Double(total)
    }

    /// The named group (album, playlist, Favorite Songs) the song now downloading belongs to.
    var currentGroup: (name: String, completed: Int, total: Int)? {
        guard let id = currentDownloadId,
              let gid = activeGroupDownloads.first(where: { $0.value.contains(id) && groupNames[$0.key] != nil })?.key,
              let total = groupDownloadTotal[gid], total > 1 else { return nil }
        return (groupNames[gid]!, min(groupDownloadCompleted[gid] ?? 0, total), total)
    }

    func isGroupDownloading(_ groupId: String) -> Bool {
        activeGroupDownloads[groupId] != nil
    }

    // MARK: - Public

    /// Songs downloading side by side in a batch. One after another left the connection
    /// mostly idle between files (#58); three keep it busy without crowding the server.
    private static let parallelDownloads = 3

    @MainActor
    func downloadSong(_ song: Song, groupId: String? = nil) async {
        guard !isDownloaded(song.id), !activeDownloads.contains(song.id) else {
            // If already downloaded, count it towards the group
            if let gid = groupId {
                groupDownloadCompleted[gid, default: 0] += 1
            }
            return
        }
        guard let server = ServerManager.shared.currentServer,
              let url = buildDownloadURL(server: server, id: song.id) else { return }

        guard hasSufficientDiskSpace() else {
            AppLogger.shared.log("❌ Download blocked (low disk space): \(song.title)")
            if let idx = queueItems.firstIndex(where: { $0.id == song.id }) {
                queueItems[idx].state = .failed
                queueItems[idx].error = String(localized: "Not enough free storage")
            } else {
                queueItems.append(DownloadQueueItem(id: song.id, song: song, state: .failed, progress: 0, error: String(localized: "Not enough free storage")))
            }
            ToastManager.shared.show(String(localized: "Not enough free storage to download"), icon: "exclamationmark.triangle.fill")
            return
        }

        AppLogger.shared.log("⬇️ Download start: \(song.title) by \(song.artist ?? "?")")
        rememberSong(song)
        activeDownloads.insert(song.id)
        currentDownloadTitle = song.title
        currentDownloadAlbum = song.album
        currentDownloadId = song.id
        syncBatchActivity()
        // A transfer restarting from resume data keeps its shown progress; only a
        // from-scratch download starts back at zero.
        let resuming = FileManager.default.fileExists(atPath: resumeDataURL(for: song.id).path)
        downloadProgress[song.id] = resuming ? (queueItems.first(where: { $0.id == song.id })?.progress ?? 0) : 0

        // Track in queue
        if let idx = queueItems.firstIndex(where: { $0.id == song.id }) {
            queueItems[idx].state = .downloading
            if !resuming { queueItems[idx].progress = 0 }
            queueItems[idx].error = nil
        } else {
            queueItems.append(DownloadQueueItem(id: song.id, song: song, state: .downloading, progress: 0))
        }

        do {
            // Check cancellation before starting
            guard !cancelledIds.contains(song.id) else {
                throw CancellationError()
            }

            // The background-session delegate drives the transfer: progress via
            // didWriteData, file move + metadata in finalizeDownload, then it
            // resumes this continuation so batch drivers stay sequential.
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                pendingContinuations[song.id] = continuation
                // Resume from the last byte offset if a previous attempt left resume data.
                let task: URLSessionDownloadTask
                if let resumeData = consumeResumeData(for: song.id) {
                    AppLogger.shared.log("⏯ Resuming \(song.title) from saved offset")
                    task = session.downloadTask(withResumeData: resumeData)
                } else {
                    task = session.downloadTask(with: ServerHeaders.request(url))
                }
                task.taskDescription = song.id
                activeURLTasks[song.id] = task
                task.resume()
            }

            completedQueueCount += 1
            if let gid = groupId {
                groupDownloadCompleted[gid, default: 0] += 1
            }
            cleanupQueueCounts()
        } catch is CancellationError {
            handleInterruptedDownload(song)
        } catch let urlError as URLError where urlError.code == .cancelled {
            // URLSession's task.cancel() (used by pause/cancel) throws URLError.cancelled,
            // NOT CancellationError — treat it as an intentional interruption, not a failure.
            handleInterruptedDownload(song)
        } catch {
            AppLogger.shared.log("❌ Download failed: \(song.title) - \(error.localizedDescription)")
            downloadProgress.removeValue(forKey: song.id)
            activeDownloads.remove(song.id)
            activeURLTasks.removeValue(forKey: song.id)
            if let idx = queueItems.firstIndex(where: { $0.id == song.id }) {
                queueItems[idx].state = .failed
                queueItems[idx].error = error.localizedDescription
            }
            cleanupQueueCounts()
        }
    }

    /// Record a finished transfer: called on the main actor by the session delegate
    /// after the file has been moved into the Downloads directory. Works both for
    /// awaited downloads and for transfers that completed while the app was dead.
    @MainActor
    private func finalizeDownload(songId: String, filename: String, fileSize: Int64) {
        guard !cancelledIds.contains(songId) else {
            try? FileManager.default.removeItem(at: downloadsDirectory.appendingPathComponent(filename))
            if let song = knownSong(songId) { handleInterruptedDownload(song) }
            pendingContinuations.removeValue(forKey: songId)?.resume(throwing: CancellationError())
            return
        }
        guard let song = knownSong(songId) ?? queueItems.first(where: { $0.id == songId })?.song else {
            // No metadata for this transfer (shouldn't happen — queue is persisted).
            AppLogger.shared.log("⚠️ Finished download with no metadata, discarding: \(songId)")
            try? FileManager.default.removeItem(at: downloadsDirectory.appendingPathComponent(filename))
            pendingContinuations.removeValue(forKey: songId)?.resume(throwing: URLError(.unknown))
            return
        }

        if !isDownloaded(songId) {
            downloadedSongs.append(DownloadedSong(
                id: songId,
                song: song,
                localPath: filename,
                downloadDate: Date(),
                fileSize: fileSize
            ))
            saveMetadata()
        }
        downloadProgress.removeValue(forKey: songId)
        activeDownloads.remove(songId)
        activeURLTasks.removeValue(forKey: songId)
        if let idx = queueItems.firstIndex(where: { $0.id == songId }) {
            queueItems[idx].state = .completed
            queueItems[idx].progress = 1.0
        }
        batchDone += 1
        AppLogger.shared.log("✅ Downloaded: \(song.title) (\(fileSize) bytes)")
        deleteResumeData(for: songId)

        // Persist a permanent master artwork so cover art shows offline.
        if let coverArt = song.coverArt, let server = ServerManager.shared.currentServer {
            Task.detached(priority: .utility) {
                await ArtworkCache.shared.cacheOfflineArtwork(forCoverArt: coverArt, server: server)
            }
        }
        // Lyrics are best-effort and shouldn't block the queue.
        Task { await self.downloadLyrics(for: song) }

        if let continuation = pendingContinuations.removeValue(forKey: songId) {
            continuation.resume(returning: ())
        } else {
            // Completed without an awaiting caller (app was relaunched mid-transfer).
            cleanupQueueCounts()
        }
    }

    /// Failure/interruption path shared by the delegate callbacks.
    @MainActor
    private func handleCompletionError(songId: String, error: Error) {
        if let continuation = pendingContinuations.removeValue(forKey: songId) {
            continuation.resume(throwing: error)
            return
        }
        // No awaiting caller — update state directly.
        downloadProgress.removeValue(forKey: songId)
        activeDownloads.remove(songId)
        activeURLTasks.removeValue(forKey: songId)
        if let idx = queueItems.firstIndex(where: { $0.id == songId }) {
            if pausedIds.contains(songId) {
                queueItems[idx].state = .paused
            } else if (error as? URLError)?.code == .cancelled {
                queueItems[idx].state = .cancelled
            } else {
                queueItems[idx].state = .failed
                queueItems[idx].error = error.localizedDescription
            }
        }
        cancelledIds.remove(songId)
        cleanupQueueCounts()
    }

    /// Shared cleanup when a download is paused or cancelled (vs. genuinely failed).
    private func handleInterruptedDownload(_ song: Song) {
        let isPaused = pausedIds.contains(song.id)
        AppLogger.shared.log(isPaused ? "⏸ Download paused: \(song.title)" : "🚫 Download cancelled: \(song.title)")
        downloadProgress.removeValue(forKey: song.id)
        activeDownloads.remove(song.id)
        activeURLTasks.removeValue(forKey: song.id)
        cancelledIds.remove(song.id)
        if let idx = queueItems.firstIndex(where: { $0.id == song.id }) {
            queueItems[idx].state = isPaused ? .paused : .cancelled
        }
        cleanupQueueCounts()
    }

    private func cleanupQueueCounts() {
        syncBatchActivity()
        if activeDownloads.isEmpty {
            #if os(iOS)
            // The whole batch is on the phone: one tap of success, not one per song.
            if completedQueueCount > 0, !queueItems.contains(where: { $0.state == .failed || $0.state == .waiting }) {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            #endif
            currentDownloadTitle = nil
            currentDownloadAlbum = nil
            currentDownloadId = nil
            totalQueueCount = 0
            completedQueueCount = 0
        }
    }

    // MARK: - Live Activity (issue 31)

    /// Songs saved since the batch card went up, and the most the batch has counted.
    @ObservationIgnored private var batchDone = 0
    @ObservationIgnored private var batchTotal = 0
    #if os(iOS)
    @ObservationIgnored private var batchActivity: Activity<DownloadBatchAttributes>?
    #endif

    /// Up while two or more songs are on their way, gone when none is left to download.
    private func syncBatchActivity() {
        #if os(iOS)
        let pending = queueItems.filter { $0.state == .waiting || $0.state == .downloading }.count
        guard pending > 0 else {
            if let activity = batchActivity {
                // The full count stays up a moment, so the batch is seen to finish.
                let last = DownloadBatchAttributes.ContentState(title: activity.content.state.title,
                                                                done: min(batchDone, batchTotal), total: batchTotal)
                Task { await activity.end(ActivityContent(state: last, staleDate: nil), dismissalPolicy: .after(.now + 4)) }
            }
            batchActivity = nil
            batchDone = 0
            batchTotal = 0
            return
        }
        if batchActivity == nil { batchDone = 0 }
        batchTotal = max(batchTotal, batchDone + pending)
        guard batchTotal >= 2 else { return }
        let state = DownloadBatchAttributes.ContentState(
            title: currentGroup?.name ?? currentDownloadTitle ?? "", done: min(batchDone, batchTotal), total: batchTotal)
        let content = ActivityContent(state: state, staleDate: nil)
        if let activity = batchActivity {
            Task { await activity.update(content) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            for old in Activity<DownloadBatchAttributes>.activities { Task { await old.end(nil, dismissalPolicy: .immediate) } }
            NowPlayingSnapshot.saveAccent(.appAccent)
            batchActivity = try? Activity.request(attributes: DownloadBatchAttributes(), content: content, pushType: nil)
        }
        #endif
    }

    /// Resume ONLY the downloads parked automatically for lack of network
    /// (`restartWaitingDownloads`), leaving user-paused items alone. Called from
    /// ServerManager when the server becomes reachable again.
    @MainActor
    func resumeNetworkPausedDownloads() {
        guard !networkPausedIds.isEmpty else { return }
        let ids = networkPausedIds
        networkPausedIds.removeAll()
        let toResume = ids.filter { id in
            queueItems.contains { $0.id == id && $0.state == .paused }
        }
        guard !toResume.isEmpty else { return }
        AppLogger.shared.log("🔁 Auto-resuming \(toResume.count) network-paused download(s)")
        downloadSerially(queueItems.map(\.id).filter(toResume.contains).compactMap(requeue))
    }

    @MainActor
    func cancelDownload(_ songId: String) {
        cancelledIds.insert(songId)
        pausedIds.remove(songId)
        networkPausedIds.remove(songId)
        activeURLTasks[songId]?.cancel()
        activeURLTasks.removeValue(forKey: songId)
        activeTasks[songId]?.cancel()
        activeTasks.removeValue(forKey: songId)
        deleteResumeData(for: songId)
        // A waiting or paused item has no in-flight task whose catch block would
        // mark it cancelled, so update its state here.
        if !activeDownloads.contains(songId),
           let idx = queueItems.firstIndex(where: { $0.id == songId }),
           queueItems[idx].state == .waiting || queueItems[idx].state == .paused {
            queueItems[idx].state = .cancelled
        }
    }

    @MainActor
    func pauseDownload(_ songId: String) {
        guard activeDownloads.contains(songId) || queueItems.contains(where: { $0.id == songId && ($0.state == .downloading || $0.state == .waiting) }) else { return }
        pausedIds.insert(songId)
        networkPausedIds.remove(songId)  // explicit user pause — no auto-resume
        cancelledIds.insert(songId)  // tell the in-flight task to stop
        // Produce resume data so resuming continues from the current byte offset.
        if let task = activeURLTasks[songId] {
            task.cancel { [weak self] resumeData in
                guard let self, let resumeData else { return }
                self.saveResumeData(resumeData, for: songId)
            }
        }
        activeURLTasks.removeValue(forKey: songId)
        activeTasks[songId]?.cancel()
        activeTasks.removeValue(forKey: songId)
        // A waiting (not-yet-started) item has no in-flight task whose catch block would
        // mark it paused, so set the state here.
        if let idx = queueItems.firstIndex(where: { $0.id == songId }), queueItems[idx].state == .waiting {
            queueItems[idx].state = .paused
        }
        AppLogger.shared.log("⏸ pauseDownload: \(songId)")
    }

    @MainActor
    func resumeDownload(_ songId: String) {
        guard let item = queueItems.first(where: { $0.id == songId && $0.state == .paused }) else { return }
        isHalted = false
        pausedIds.remove(songId)
        networkPausedIds.remove(songId)
        cancelledIds.remove(songId)
        if let idx = queueItems.firstIndex(where: { $0.id == songId }) {
            queueItems[idx].state = .waiting
            // Keep the shown progress when resume data lets the transfer continue
            // mid-file; only a from-scratch restart goes back to zero.
            if !FileManager.default.fileExists(atPath: resumeDataURL(for: songId).path) {
                queueItems[idx].progress = 0
            }
            queueItems[idx].error = nil
        }
        let task = Task { await downloadSong(item.song) }
        activeTasks[songId] = task
        AppLogger.shared.log("▶️ resumeDownload: \(songId)")
    }

    @MainActor
    func pauseAllDownloads() {
        // Halt the batch drivers FIRST so they stop spawning the next song, then pause
        // everything already queued.
        isHalted = true
        let toPause = queueItems
            .filter { $0.state == .downloading || $0.state == .waiting }
            .map(\.id)
        AppLogger.shared.log("⏸ pauseAllDownloads: \(toPause.count) items")
        for id in toPause {
            pauseDownload(id)
        }
    }

    @MainActor
    func resumeAllDownloads() {
        isHalted = false
        let toResume = queueItems
            .filter { $0.state == .paused }
            .map(\.id)
        AppLogger.shared.log("▶️ resumeAllDownloads: \(toResume.count) items")
        downloadSerially(toResume.compactMap(requeue))
    }

    @MainActor
    func cancelGroupDownload(_ groupId: String) {
        guard let songIds = activeGroupDownloads[groupId] else { return }
        AppLogger.shared.log("🚫 Cancelling group download: \(groupId) (\(songIds.count) songs)")
        for songId in songIds {
            cancelDownload(songId)
        }
        activeGroupDownloads.removeValue(forKey: groupId)
        groupNames.removeValue(forKey: groupId)
        groupDownloadCompleted.removeValue(forKey: groupId)
        groupDownloadTotal.removeValue(forKey: groupId)
    }

    @MainActor
    func retryDownload(_ song: Song) {
        // Remove from queue to re-add
        queueItems.removeAll { $0.id == song.id }
        cancelledIds.remove(song.id)
        let task = Task { await downloadSong(song) }
        activeTasks[song.id] = task
    }

    @MainActor
    func cancelAllDownloads() {
        AppLogger.shared.log("🛑 cancelAllDownloads: \(activeDownloads.count) active, \(queueItems.filter { $0.state == .paused }.count) paused")
        // Halt the batch drivers so they stop spawning new downloads.
        isHalted = true
        // Clear paused items first — Stop All means stop everything, and late delegate
        // callbacks must not re-mark items as .paused (handleCompletionError checks pausedIds).
        pausedIds.removeAll()
        networkPausedIds.removeAll()
        for id in activeDownloads {
            cancelledIds.insert(id)
        }
        for (_, task) in activeURLTasks {
            task.cancel()
        }
        activeURLTasks.removeAll()
        for (_, task) in activeTasks {
            task.cancel()
        }
        activeTasks.removeAll()
        activeDownloads.removeAll()
        downloadProgress.removeAll()
        activeGroupDownloads.removeAll()
        groupNames.removeAll()
        groupDownloadCompleted.removeAll()
        groupDownloadTotal.removeAll()
        // Mark anything still in flight, paused, or not-yet-started as cancelled so it doesn't linger
        for idx in queueItems.indices where queueItems[idx].state == .paused || queueItems[idx].state == .waiting || queueItems[idx].state == .downloading {
            queueItems[idx].state = .cancelled
        }
        // Stop All discards partial transfers entirely.
        for item in queueItems where item.state == .cancelled {
            deleteResumeData(for: item.id)
        }
        cleanupQueueCounts()
    }

    @MainActor
    func clearFinishedFromQueue() {
        queueItems.removeAll { $0.state == .completed || $0.state == .cancelled || $0.state == .failed }
    }

    /// - Parameter isBatchStart: `true` for a user-initiated batch (clears a prior
    ///   Pause/Stop All). Pass `false` when called as one step of a larger batch the
    ///   caller is already managing (e.g. the artist multi-album loop), so an in-progress
    ///   halt isn't accidentally cleared between albums.
    @MainActor
    func downloadAlbum(_ songs: [Song], groupId: String? = nil, name: String? = nil, isBatchStart: Bool = true) async {
        if isBatchStart {
            isHalted = false
            for song in songs { cancelledIds.remove(song.id); pausedIds.remove(song.id) }
        }
        guard ServerManager.shared.currentServer != nil else { return }
        guard hasSufficientDiskSpace() else {
            AppLogger.shared.log("❌ Album download blocked (low disk space): \(songs.count) songs")
            ToastManager.shared.show(String(localized: "Not enough free storage to download"), icon: "exclamationmark.triangle.fill")
            return
        }
        let gid = groupId ?? UUID().uuidString
        AppLogger.shared.log("⬇️ Download album: \(songs.count) songs, group: \(gid)")
        let songIds = Set(songs.map { $0.id })
        activeGroupDownloads[gid] = songIds
        groupNames[gid] = name
        groupDownloadTotal[gid] = songs.count
        groupDownloadCompleted[gid] = 0
        totalQueueCount += songs.count
        // Enqueue (or reset) the whole batch up-front in one assignment so Pause All /
        // Stop All, the queue UI and row badges see every pending song without rewriting
        // the queue JSON per track.
        var updatedQueue = queueItems
        var queueChanged = false
        for song in songs where !isDownloaded(song.id) && !activeDownloads.contains(song.id)
                                && !cancelledIds.contains(song.id) && !pausedIds.contains(song.id) {
            if let idx = updatedQueue.firstIndex(where: { $0.id == song.id }) {
                if updatedQueue[idx].state != .waiting {
                    updatedQueue[idx].state = .waiting
                    updatedQueue[idx].progress = 0
                    updatedQueue[idx].error = nil
                    queueChanged = true
                }
            } else {
                updatedQueue.append(DownloadQueueItem(id: song.id, song: song, state: .waiting, progress: 0))
                queueChanged = true
            }
        }
        if queueChanged { queueItems = updatedQueue }
        // Three workers taking the next song in order; all on the main actor, so they only
        // take turns at their awaits and the shared position needs no lock.
        final class Cursor: @unchecked Sendable { var next = 0 }
        let cursor = Cursor()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<Self.parallelDownloads {
                group.addTask { @MainActor in
                    while cursor.next < songs.count {
                        // Halting stops the whole driver, not just the active items.
                        if self.isHalted || self.activeGroupDownloads[gid] == nil { return }
                        let song = songs[cursor.next]
                        cursor.next += 1
                        if self.cancelledIds.contains(song.id) || self.pausedIds.contains(song.id) { continue }
                        await self.downloadSong(song, groupId: gid)
                    }
                }
            }
        }
        activeGroupDownloads.removeValue(forKey: gid)
        groupNames.removeValue(forKey: gid)
    }

    /// Songs added from Files: on this iPhone only, unknown to the server.
    var importedSongs: [Song] { downloadedSongs.compactMap { $0.song.isLocal ? $0.song : nil } }

    func isDownloaded(_ songId: String) -> Bool {
        _ = downloadedSongs  // observed, so a row redraws when its download lands
        return downloadedIndex[songId] != nil
    }

    func allDownloaded(_ songIds: [String]) -> Bool {
        songIds.allSatisfy { isDownloaded($0) }
    }

    func localURL(for songId: String) -> URL? {
        let songs = downloadedSongs
        guard let i = downloadedIndex[songId], i < songs.count, songs[i].id == songId else { return nil }
        return downloadsDirectory.appendingPathComponent(songs[i].localPath)
    }

    /// Downloads made by 1.11 converted to AAC stop seconds short (the request carried
    /// estimateContentLength, and Navidrome cut the file at its estimate). Each one found is
    /// downloaded again, whole. Once, when the server is reachable.
    @MainActor
    func repairCutDownloads() {
        let key = "aura_cut_aac_downloads_repaired"
        guard !UserDefaults.standard.bool(forKey: key), !AppSettings.shared.offlineMode else { return }
        UserDefaults.standard.set(true, forKey: key)
        let candidates = downloadedSongs.filter { $0.localPath.lowercased().hasSuffix(".aac") && !$0.song.isLocal }
        let dir = downloadsDirectory
        Task.detached(priority: .utility) {
            let cut = candidates.filter { ADTS.isCut(dir.appendingPathComponent($0.localPath), for: $0.song) }
            guard !cut.isEmpty else { return }
            await MainActor.run {
                AppLogger.shared.log("✂️ \(cut.count) cut AAC downloads: downloading them again")
                for item in cut { self.deleteSong(item.id) }
                Task { for item in cut { await self.downloadSong(item.song) } }
            }
        }
    }

    func deleteSong(_ songId: String) {
        guard let idx = downloadedSongs.firstIndex(where: { $0.id == songId }) else { return }
        let song = downloadedSongs[idx]
        AppLogger.shared.log("🗑 Delete download: \(song.song.title)")
        let fileURL = downloadsDirectory.appendingPathComponent(song.localPath)
        try? FileManager.default.removeItem(at: fileURL)
        downloadedSongs.remove(at: idx)
        // Remove the offline master only if no remaining download shares this artwork.
        if let coverArt = song.song.coverArt,
           !downloadedSongs.contains(where: { $0.song.coverArt == coverArt }) {
            ArtworkCache.shared.removeOfflineArtwork(forCoverArt: coverArt)
        }
        saveMetadata()
    }

    func deleteAll() {
        AppLogger.shared.log("🗑 Delete ALL downloads: \(downloadedSongs.count) songs")
        for song in downloadedSongs {
            let fileURL = downloadsDirectory.appendingPathComponent(song.localPath)
            try? FileManager.default.removeItem(at: fileURL)
            if let coverArt = song.song.coverArt {
                ArtworkCache.shared.removeOfflineArtwork(forCoverArt: coverArt)
            }
        }
        downloadedSongs.removeAll()
        saveMetadata()
    }

    /// Backfill permanent artwork for everything available offline — both downloaded
    /// songs AND streamed/cached songs (whose albums also appear in the offline library).
    /// Safe to call repeatedly; only fetches what's missing. Online only.
    @MainActor
    func ensureOfflineArtwork() async {
        guard let server = ServerManager.shared.currentServer else { return }
        var coverArts = Set(downloadedSongs.compactMap { $0.song.coverArt })
        coverArts.formUnion(AudioCacheManager.shared.getCachedSongs().compactMap { $0.coverArt })
        // Playlists' own pictures too, or their pages show a placeholder offline.
        coverArts.formUnion(OfflinePlaylistsStore.shared.playlists.compactMap(\.coverArt))
        // Which ones are missing, checked off the main thread: one disk check per download
        // held the screen for a moment once the app was up.
        let artwork = ArtworkCache.shared
        let missing = await Task.detached(priority: .utility) {
            coverArts.filter { !artwork.hasOfflineArtwork(forCoverArt: $0) }
        }.value
        for coverArt in missing {
            await ArtworkCache.shared.cacheOfflineArtwork(forCoverArt: coverArt, server: server)
        }
    }

    /// Lyrics for downloaded and cached songs that have none kept yet: asked once a song,
    /// the server first, then LRCLIB. Online only.
    @MainActor
    func ensureOfflineLyrics() async {
        guard let server = ServerManager.shared.currentServer else { return }
        let key = "aura.offlineLyricsTried"
        var tried = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        let songs = downloadedSongs.map(\.song) + AudioCacheManager.shared.getCachedSongs()
        for song in songs where !tried.contains(song.id) && localLyrics(for: song.id) == nil {
            if let sheets = try? await SubsonicClient.shared.getLyricsBySongId(server: server, id: song.id),
               let sheet = sheets.first(where: { $0.synced == true }) ?? sheets.first,
               let lines = sheet.line, !lines.isEmpty {
                let offset = Double(sheet.offset ?? 0) / 1000
                keepLyrics(lines.compactMap { line in
                    line.value.map { LyricsLine(time: sheet.synced == true ? line.start.map { Double($0) / 1000 + offset } : nil, text: $0) }
                }, for: song.id)
            }
            if localLyrics(for: song.id) == nil { await downloadLyrics(for: song) }
            if Task.isCancelled { return }
            tried.insert(song.id)
            UserDefaults.standard.set(Array(tried), forKey: key)
        }
    }

    /// Keeps the lyrics found for a downloaded or cached song, so they show with the network off.
    /// Drops the lyrics kept next to the song, so the next play looks them up again.
    func forgetLyrics(for songId: String) {
        try? FileManager.default.removeItem(at: downloadsDirectory.appendingPathComponent("\(songId).lrc"))
    }

    func keepLyrics(_ lines: [LyricsLine], for songId: String) {
        // A copy kept without timing gives way to a timed one.
        let kept = localLyrics(for: songId)
        guard !lines.isEmpty, kept == nil || (kept?.range(of: #"(?m)^\[\d"#, options: .regularExpression) == nil
                                   && lines.contains(where: { $0.time != nil })),
              isDownloaded(songId) || AudioCacheManager.shared.getCachedSongs().contains(where: { $0.id == songId })
        else { return }
        let text = lines.map { line in
            line.time.map { "[\(LyricsOverrides.stamp($0))]\(line.text)" } ?? line.text
        }.joined(separator: "\n")
        try? text.write(to: downloadsDirectory.appendingPathComponent("\(songId).lrc"), atomically: true, encoding: .utf8)
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        // « 0 ko », not « Zéro ko ».
        formatter.allowsNonnumericFormatting = false
        return formatter.string(fromByteCount: bytes)
    }

    var totalDownloadSize: String {
        Self.formatBytes(downloadedSongs.reduce(Int64(0)) { $0 + $1.fileSize })
    }

    // MARK: - Lyrics Download

    private func downloadLyrics(for song: Song) async {
        guard let artist = song.artist, !artist.isEmpty else { return }
        var components = URLComponents(string: "https://lrclib.net/api/get")
        components?.queryItems = [
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "track_name", value: song.title),
            URLQueryItem(name: "album_name", value: song.album ?? ""),
            URLQueryItem(name: "duration", value: String(song.duration ?? 0))
        ]
        guard let url = components?.url else { return }
        do {
            var request = URLRequest(url: url)
            request.setValue("Aura/1.0.0 (https://github.com/adrbn)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return }
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            if let syncedLyrics = json?["syncedLyrics"] as? String, !syncedLyrics.isEmpty {
                let lrcFile = downloadsDirectory.appendingPathComponent("\(song.id).lrc")
                try syncedLyrics.write(to: lrcFile, atomically: true, encoding: .utf8)
                AppLogger.shared.log("📝 Downloaded synced lyrics for: \(song.title)")
            } else if let plainLyrics = json?["plainLyrics"] as? String, !plainLyrics.isEmpty {
                let lrcFile = downloadsDirectory.appendingPathComponent("\(song.id).lrc")
                try plainLyrics.write(to: lrcFile, atomically: true, encoding: .utf8)
                AppLogger.shared.log("📝 Downloaded plain lyrics for: \(song.title)")
            }
        } catch {
            // Lyrics download is best-effort, don't fail the song download
        }
    }

    /// The lyrics saved beside a downloaded song, if any.
    ///
    /// These are written at download time and, until now, never read again: playback went
    /// to the server and then to LRCLIB, so a downloaded song played offline reported "no
    /// lyrics" with its own `.lrc` sitting next to the audio.
    func localLyrics(for songId: String) -> String? {
        let file = downloadsDirectory.appendingPathComponent("\(songId).lrc")
        guard let text = try? String(contentsOf: file, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    // MARK: - Persistence

    /// Download metadata lives in JSON files, not UserDefaults — the full Song array
    /// can outgrow the ~4MB defaults limit, and a silent write failure there would
    /// make every download look lost (and get its file orphan-cleaned).
    private var metadataDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return Self.backupExcludedDirectory(support.appendingPathComponent("musika_download_meta"))
    }

    private var metadataFileURL: URL { metadataDirectory.appendingPathComponent("downloaded_songs.json") }
    private var queueFileURL: URL { metadataDirectory.appendingPathComponent("download_queue.json") }

    /// The downloads, and those waiting, under the ids their songs have now (`SongNumbers`).
    /// The audio files keep their name, which `localPath` holds.
    @MainActor
    func renumber(_ moved: [String: Song]) {
        var there = Set(downloadedSongs.map(\.id))
        let lyrics = { (id: String) in self.downloadsDirectory.appendingPathComponent("\(id).lrc") }
        downloadedSongs = downloadedSongs.map { old in
            guard let song = moved[old.id], there.insert(song.id).inserted else { return old }
            try? FileManager.default.moveItem(at: lyrics(old.id), to: lyrics(song.id))
            return DownloadedSong(id: song.id, song: song, localPath: old.localPath, downloadDate: old.downloadDate, fileSize: old.fileSize)
        }
        saveMetadata()
        var queued = Set(queueItems.map(\.id))
        queueItems = queueItems.map { old in
            guard let song = moved[old.id], !activeDownloads.contains(old.id), queued.insert(song.id).inserted else { return old }
            return DownloadQueueItem(id: song.id, song: song, state: old.state, progress: old.progress, error: old.error)
        }
        pausedIds = Set(pausedIds.map { moved[$0]?.id ?? $0 })
        networkPausedIds = Set(networkPausedIds.map { moved[$0]?.id ?? $0 })
        Task { await ensureOfflineArtwork() }
    }

    private func saveMetadata() {
        if let data = try? JSONEncoder().encode(downloadedSongs) {
            try? data.write(to: metadataFileURL, options: .atomic)
        }
    }

    private func loadMetadata() {
        let data: Data
        if let fileData = try? Data(contentsOf: metadataFileURL) {
            data = fileData
        } else if let legacy = UserDefaults.standard.data(forKey: metadataKey) {
            // One-time migration out of UserDefaults.
            try? legacy.write(to: metadataFileURL, options: .atomic)
            UserDefaults.standard.removeObject(forKey: metadataKey)
            data = legacy
        } else {
            return
        }
        if let decoded = try? JSONDecoder().decode([DownloadedSong].self, from: data) {
            downloadedSongs = decoded
        }
    }

    private struct PersistedQueueItem: Codable {
        let song: Song
        let state: String
    }

    /// Persist unfinished queue items so a crash or force-quit doesn't lose them.
    private func saveQueue() {
        let unfinished = queueItems
            .filter { $0.state == .waiting || $0.state == .downloading || $0.state == .paused || $0.state == .failed }
            .map { PersistedQueueItem(song: $0.song, state: $0.state.rawValue) }
        if let data = try? JSONEncoder().encode(unfinished) {
            try? data.write(to: queueFileURL, options: .atomic)
        }
    }

    /// Restore the unfinished queue from the previous run. Items that were in flight
    /// come back as `.paused` so the user can resume them from the download manager
    /// (reattachBackgroundSession flips them back to `.downloading` if the transfer
    /// actually survived in the background session). Items still `.waiting` — the rest
    /// of a killed batch — keep that state so restartWaitingDownloads picks them up.
    private func restoreQueue() {
        let data: Data
        if let fileData = try? Data(contentsOf: queueFileURL) {
            data = fileData
        } else if let legacy = UserDefaults.standard.data(forKey: queueKey) {
            // One-time migration out of UserDefaults.
            try? legacy.write(to: queueFileURL, options: .atomic)
            UserDefaults.standard.removeObject(forKey: queueKey)
            data = legacy
        } else {
            return
        }
        guard let items = try? JSONDecoder().decode([PersistedQueueItem].self, from: data),
              !items.isEmpty else { return }
        var restored = 0
        for item in items where !isDownloaded(item.song.id) && !queueItems.contains(where: { $0.id == item.song.id }) {
            rememberSong(item.song)
            let state: DownloadItemState
            switch item.state {
            case DownloadItemState.failed.rawValue: state = .failed
            case DownloadItemState.waiting.rawValue: state = .waiting
            default: state = .paused
            }
            if state == .paused { pausedIds.insert(item.song.id) }
            queueItems.append(DownloadQueueItem(id: item.song.id, song: item.song, state: state, progress: 0))
            restored += 1
        }
        if restored > 0 {
            AppLogger.shared.log("🔁 Restored \(restored) interrupted download(s) from last session")
        }
    }

    /// Delete files in the Downloads directory that no metadata references —
    /// leftovers from a crash between file write and metadata save.
    private func cleanupOrphanedFiles() {
        let fm = FileManager.default
        let referenced = Set(downloadedSongs.map(\.localPath))
        // Lyrics are kept for songs in the listening cache too.
        let downloadedIds = Set(downloadedSongs.map(\.id)).union(AudioCacheManager.shared.getCachedSongs().map(\.id))
        guard let files = try? fm.contentsOfDirectory(at: downloadsDirectory, includingPropertiesForKeys: nil) else { return }
        for file in files {
            let name = file.lastPathComponent
            if file.pathExtension == "lrc" {
                let songId = String(name.dropLast(".lrc".count))
                if !downloadedIds.contains(songId) {
                    AppLogger.shared.log("🧹 Removing orphaned lyrics file: \(name)")
                    try? fm.removeItem(at: file)
                }
            } else if !referenced.contains(name) {
                AppLogger.shared.log("🧹 Removing orphaned download file: \(name)")
                try? fm.removeItem(at: file)
            }
        }
    }
}

#if os(iOS)
// MARK: - Import from Files (issue 67)

extension DownloadManager {
    /// Copies audio files picked in the Files app into the downloads folder and keeps each one
    /// as a downloaded song, so the offline library, search, deletion and the player take it
    /// exactly like a download. Returns how many came in and how many could not be played.
    @MainActor
    func importFiles(_ picked: [URL]) async -> (imported: Int, failed: Int) {
        let dir = downloadsDirectory
        var imported = 0, failed = 0
        var added: [Song] = []
        // A picked folder opens only while its own access is held: held for the whole import.
        let scoped = picked.filter { $0.startAccessingSecurityScopedResource() }
        defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }
        let urls = await Task.detached(priority: .userInitiated) { Self.audioFiles(in: picked) }.value
        // Carries on for the minute or so iOS allows once the app goes to the background.
        let background = UIApplication.shared.beginBackgroundTask(withName: "Import") { }
        defer {
            importProgress = nil
            UIApplication.shared.endBackgroundTask(background)
        }
        for (index, url) in urls.enumerated() {
            importProgress = (index, urls.count, url.deletingPathExtension().lastPathComponent)
            // The same room a download needs: a folder of FLACs can fill the phone.
            guard hasSufficientDiskSpace() else { failed += 1; continue }
            guard let file = await Task.detached(priority: .userInitiated, operation: {
                await Self.importFile(url, into: dir)
            }).value else { failed += 1; continue }
            imported += 1
            // Picked twice: the copy just made goes, the song already here stays.
            if downloadedSongs.contains(where: { $0.song.isLocal && $0.song.path == file.record.song.path
                                                 && $0.fileSize == file.record.fileSize }) {
                try? FileManager.default.removeItem(at: dir.appendingPathComponent(file.record.localPath))
                continue
            }
            if let coverArt = file.record.song.coverArt, let data = file.artwork,
               !ArtworkCache.shared.hasOfflineArtwork(forCoverArt: coverArt),
               let image = PlatformImage(data: data) {
                ArtworkCache.shared.storeOfflineArtwork(image, forCoverArt: coverArt)
            }
            downloadedSongs.append(file.record)
            saveMetadata()
            added.append(file.record.song)
            AppLogger.shared.log("📥 Imported from Files: \(file.record.song.title)")
        }
        ImportReview.shared.review(added)
        return (imported, failed)
    }

    /// Songs imported before the Deezer lookup, missing their artist or album: offered once
    /// each in the review, so a bare file can stop showing as "Unknown Artist".
    @MainActor func completeImported() {
        // The review skips what it has already shown.
        ImportReview.shared.review(downloadedSongs.filter {
            $0.song.isLocal && (($0.song.artist ?? "").isEmpty || ($0.song.album ?? "").isEmpty)
        }.map(\.song))
    }

    /// Every song of one album shares a cover, kept once under a key the server never sees.
    static func coverKey(artist: String?, album: String?, uuid: String) -> String {
        Song.localPrefix + "cover:" + "\(artist ?? "")|\(album ?? uuid)"
    }

    /// An imported song's details, as reviewed or edited: the file itself is never rewritten.
    func updateImported(_ song: Song, artwork: Data?) {
        guard let index = downloadedSongs.firstIndex(where: { $0.id == song.id }) else { return }
        if let coverArt = song.coverArt, let artwork, let image = PlatformImage(data: artwork) {
            ArtworkCache.shared.storeOfflineArtwork(image, forCoverArt: coverArt)
        }
        let record = downloadedSongs[index]
        downloadedSongs[index] = DownloadedSong(id: record.id, song: song, localPath: record.localPath,
                                                downloadDate: record.downloadDate, fileSize: record.fileSize)
        saveMetadata()
    }

    /// The song as its file's own tags describe it: what "Use the File's Tags" goes back to.
    func fileTags(of songId: String) async -> (song: Song, artwork: Data?)? {
        guard let record = downloadedSongs.first(where: { $0.id == songId }) else { return nil }
        let url = downloadsDirectory.appendingPathComponent(record.localPath)
        return await Self.readSong(at: url, uuid: String(songId.dropFirst(Song.localPrefix.count)),
                                   originalName: record.song.path ?? record.localPath)
    }

    /// The audio files picked, a folder standing for every audio file inside it, at any depth,
    /// in name order so an album comes in track by track.
    nonisolated private static func audioFiles(in picked: [URL]) -> [URL] {
        picked.flatMap { url -> [URL] in
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return [url] }
            let found = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey],
                                                       options: [.skipsHiddenFiles])
            return (found?.allObjects as? [URL] ?? [])
                .filter { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .audio) == true }
                .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        }
    }

    /// One picked file, copied in and read: nil when it can't be copied or AVFoundation can't play it.
    private static func importFile(_ url: URL, into dir: URL) async -> (record: DownloadedSong, artwork: Data?)? {
        // Files hands out a security-scoped address: it opens only between these two calls.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let uuid = UUID().uuidString
        let ext = url.pathExtension.lowercased()
        // The extension is kept: AVFoundation goes by it to pick a decoder.
        let filename = "local-\(uuid).\(ext)"
        let dest = dir.appendingPathComponent(filename)
        do {
            try FileManager.default.copyItem(at: url, to: dest)
        } catch {
            AppLogger.shared.log("❌ Import copy failed \(url.lastPathComponent): \(error.localizedDescription)")
            return nil
        }
        guard let read = await readSong(at: dest, uuid: uuid, originalName: url.lastPathComponent) else {
            AppLogger.shared.log("❌ Import: not playable \(url.lastPathComponent)")
            try? FileManager.default.removeItem(at: dest)
            return nil
        }
        let size = ((try? FileManager.default.attributesOfItem(atPath: dest.path))?[.size] as? NSNumber)?.int64Value ?? 0
        return (DownloadedSong(id: read.song.id, song: read.song, localPath: filename, downloadDate: Date(), fileSize: size),
                read.artwork)
    }

    /// An imported file's song, from its own tags only. What Deezer adds is offered in the
    /// review after the import, never written without it.
    static func readSong(at dest: URL, uuid: String, originalName: String) async -> (song: Song, artwork: Data?)? {
        let asset = AVURLAsset(url: dest)
        guard (try? await asset.load(.isPlayable)) == true else { return nil }
        let ext = dest.pathExtension.lowercased()
        let tags = await LocalTags(asset: asset)
        let size = ((try? FileManager.default.attributesOfItem(atPath: dest.path))?[.size] as? NSNumber)?.int64Value ?? 0
        let seconds = (try? await asset.load(.duration)).map(CMTimeGetSeconds) ?? 0
        let album = await tags.string(.commonKeyAlbumName, ["©alb", "talb", "album"])
        let albumArtist = await tags.string(nil, ["aart", "tpe2", "albumartist", "album artist"])
        let artist = await tags.string(.commonKeyArtist, ["©art", "tpe1", "artist"]) ?? albumArtist
        let year = await tags.string(.commonKeyCreationDate, ["©day", "tyer", "tdrc", "date", "year"])
            .flatMap { Int($0.prefix(4)) }
        let artwork = await tags.data(.commonKeyArtwork)
        let coverArt = artwork == nil ? nil : Self.coverKey(artist: albumArtist ?? artist, album: album, uuid: uuid)
        // Untagged files are named after themselves.
        let name = await tags.string(.commonKeyTitle, ["©nam", "tit2", "title"])
            ?? (originalName as NSString).deletingPathExtension
        let track = await tags.number(["trkn", "trck", "tracknumber"])
        let disc = await tags.number(["disk", "tpos", "discnumber"])
        let genre = await tags.string(nil, ["©gen", "tcon", "genre"])
        // No album or artist id: those would send the album and artist pages to the server.
        let song = Song(
            id: Song.localPrefix + uuid, title: name,
            album: album, artist: artist, albumId: nil, artistId: nil, artists: nil,
            track: track, discNumber: disc, year: year, genre: genre, coverArt: coverArt,
            duration: seconds.isFinite ? Int(seconds.rounded()) : nil, bitRate: nil, suffix: ext,
            contentType: nil, isDir: false, starred: nil,
            // The original name: what tells a file picked twice from a new one.
            size: Int(size), path: originalName, playCount: nil, mediaType: "song",
            explicit: nil, created: ISO8601DateFormatter().string(from: Date()))
        return (song, artwork)
    }
}

/// An imported song looked up on Deezer, the way tagit does it: title and artist from the
/// tags or the file name, the duration to tell versions apart. Only a close match counts.
enum ImportMatch {
    struct Found {
        let title: String
        let artist: String
        let album: String
        let year: Int?
        let cover: Data?
    }

    /// One song Deezer knows, before its year and cover are fetched.
    struct Candidate: Decodable, Identifiable, Hashable {
        struct Artist: Decodable, Hashable { let name: String }
        struct Album: Decodable, Hashable { let id: Int; let title: String; let cover_medium: String?; let cover_xl: String? }
        let id: Int
        let title: String
        let duration: Int?
        let artist: Artist
        let album: Album
    }

    private static func candidate(_ hit: DeezerHit) -> Candidate {
        Candidate(id: hit.id, title: hit.title, duration: hit.duration, artist: .init(name: hit.artist.name),
                  album: .init(id: hit.album.id, title: hit.album.title, cover_medium: hit.album.cover_medium,
                               cover_xl: hit.album.cover_medium.map(RadarCatalog.enlarged)))
    }

    private struct Page: Decodable { let data: [Candidate] }

    /// The closest match, or nil: the title must agree and the length be within 4 seconds.
    static func find(title: String?, artist: String?, fileName: String, seconds: Int?) async -> Found? {
        let (wantedTitle, wantedArtist) = title.map { ($0, artist) } ?? guess(fileName)
        // "En nuit (Instrumental)" is often only "En nuit" on Deezer: then the bare title, the
        // file's own kept, and the length still has to agree.
        let bare = wantedTitle.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "",
                                                     options: .regularExpression)
        for searched in Set([wantedTitle, bare]).sorted(by: { $0.count > $1.count }) where !searched.isEmpty {
            var query = "track:\"\(searched)\""
            if let wantedArtist { query += " artist:\"\(wantedArtist)\"" }
            let match = await candidates(query, seconds: seconds).first { hit in
                let closeTitle = fold(hit.title).contains(fold(searched)) || fold(searched).contains(fold(hit.title))
                let closeLength = seconds.flatMap { s in hit.duration.map { abs($0 - s) <= 4 } } ?? true
                return closeTitle && closeLength
            }
            guard let match else { continue }
            let found = await details(match)
            return searched == wantedTitle ? found
                : Found(title: wantedTitle, artist: found.artist, album: found.album, year: found.year, cover: found.cover)
        }
        return nil
    }

    /// What Deezer finds for a search, the closest in length to the file first.
    static func candidates(_ query: String, seconds: Int?) async -> [Candidate] {
        var components = URLComponents(string: "https://api.deezer.com/search")!
        components.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: "15")]
        var found: [Candidate] = []
        if let page: Page = await decode(components.url) {
            found = page.data
        } else {
            await DeezerWatch.shared.failed()
            if await DeezerWatch.shared.isGone() { found = (await AppleCatalog.search(query)?.songs ?? []).map(candidate) }
        }
        guard let seconds else { return found }
        return found.enumerated().sorted { a, b in
            let da = abs((a.element.duration ?? .max / 2) - seconds), db = abs((b.element.duration ?? .max / 2) - seconds)
            // Within a few seconds Deezer's own order (relevance) decides.
            return min(da, 5) != min(db, 5) ? min(da, 5) < min(db, 5) : a.offset < b.offset
        }.map(\.element)
    }

    /// A candidate's year and full-size cover.
    static func details(_ hit: Candidate) async -> Found {
        async let cover = data(hit.album.cover_xl.flatMap(URL.init(string:)))
        async let released = RadarCatalog.releaseDate(albumId: String(hit.album.id))
        let year = await released.flatMap { Int($0.prefix(4)) }
        return Found(title: hit.title, artist: hit.artist.name, album: hit.album.title, year: year, cover: await cover)
    }

    /// "03 - Artist - Title", "Artist - Title", "01. Title": the parts a file name holds.
    static func guess(_ name: String) -> (title: String, artist: String?) {
        let bare = name.replacingOccurrences(of: #"^\d{1,3}[\s.\-_]+"#, with: "", options: .regularExpression)
        let parts = bare.components(separatedBy: " - ").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard parts.count >= 2 else { return (bare.replacingOccurrences(of: "_", with: " "), nil) }
        return (parts.dropFirst().joined(separator: " - "), parts[0])
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    private static func decode<T: Decodable>(_ url: URL?) async -> T? {
        guard let body = await data(url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: body)
    }

    private static func data(_ url: URL?) async -> Data? {
        guard let url, let (body, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return body
    }
}

/// A file's tags, whatever the format wrote them as: iTunes atoms for M4A, ID3 frames for MP3,
/// Vorbis comments for FLAC. Each is matched by its common key or by its own key name.
private struct LocalTags {
    let items: [AVMetadataItem]

    init(asset: AVURLAsset) async {
        let common = (try? await asset.load(.commonMetadata)) ?? []
        let all = (try? await asset.load(.metadata)) ?? []
        items = common + all
    }

    /// "itsk/%A9day" → "©day", "id3/TRCK" → "trck", a Vorbis "TRACKNUMBER" → "tracknumber".
    private static func name(_ item: AVMetadataItem) -> String {
        let raw = item.identifier.flatMap { $0.rawValue.split(separator: "/").last.map(String.init) }
            ?? (item.key as? String) ?? ""
        // The iTunes "©" is escaped as the lone MacRoman byte %A9, which isn't UTF-8.
        let name = raw.replacingOccurrences(of: "%A9", with: "©")
        return (name.removingPercentEncoding ?? name).lowercased()
    }

    private func matching(_ common: AVMetadataKey?, _ names: Set<String>) -> [AVMetadataItem] {
        items.filter { item in
            (common != nil && item.commonKey == common) || names.contains(Self.name(item))
        }
    }

    func string(_ common: AVMetadataKey?, _ names: Set<String>) async -> String? {
        for item in matching(common, names) {
            if let value = (try? await item.load(.stringValue))?.trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty { return value }
        }
        return nil
    }

    /// "3/12" as written by ID3 and Vorbis, or the iTunes atom's binary pair.
    func number(_ names: Set<String>) async -> Int? {
        for item in matching(nil, names) {
            if let text = try? await item.load(.stringValue),
               let n = Int(text.split(separator: "/").first?.trimmingCharacters(in: .whitespaces) ?? ""), n > 0 {
                return n
            }
            if let n = (try? await item.load(.numberValue))?.intValue, n > 0 { return n }
            // trkn/disk: two bytes of padding, then the number as a big-endian 16-bit value.
            if let data = try? await item.load(.dataValue), data.count >= 4 {
                let bytes = [UInt8](data)
                let n = Int(bytes[2]) << 8 | Int(bytes[3])
                if n > 0 { return n }
            }
        }
        return nil
    }

    func data(_ common: AVMetadataKey) async -> Data? {
        for item in matching(common, []) {
            if let data = try? await item.load(.dataValue), !data.isEmpty { return data }
        }
        return nil
    }
}
#endif

// MARK: - Background URLSession delegate

extension DownloadManager: URLSessionDownloadDelegate {
    /// A server whose certificate the user trusted downloads like any other.
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let (disposition, credential) = ServerTrust.answer(challenge)
        completionHandler(disposition, credential)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let songId = downloadTask.taskDescription else { return }
        Task { @MainActor in
            var expected = Double(totalBytesExpectedToWrite)
            // A converted song comes with no length: its duration at the asked bit rate stands in.
            if expected <= 0, let song = self.queueItems.first(where: { $0.id == songId })?.song,
               let seconds = song.duration, let kbps = self.downloadBitRate(for: songId) {
                expected = Double(seconds) * Double(kbps) * 125
            }
            guard expected > 0 else { return }
            let value = min(Double(totalBytesWritten) / expected, 0.99)
            self.downloadProgress[songId] = value
            if let idx = self.queueItems.firstIndex(where: { $0.id == songId }) {
                self.queueItems[idx].progress = value
            }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let songId = downloadTask.taskDescription else { return }
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            AppLogger.shared.log("❌ Download HTTP \(http.statusCode) for \(songId)")
            Task { @MainActor in self.handleCompletionError(songId: songId, error: URLError(.badServerResponse)) }
            return
        }
        // The temp file disappears when this method returns — move it synchronously.
        let destination = downloadsDirectory.appendingPathComponent("\(songId).\(downloadExtension(for: songId))")
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
            let attrs = try? FileManager.default.attributesOfItem(atPath: destination.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            Task { @MainActor in
                self.finalizeDownload(songId: songId, filename: destination.lastPathComponent, fileSize: size)
            }
        } catch {
            AppLogger.shared.log("❌ Could not move downloaded file for \(songId): \(error.localizedDescription)")
            Task { @MainActor in self.handleCompletionError(songId: songId, error: error) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let songId = task.taskDescription, let error else { return }
        // Network loss / pause hand us resume data — keep it so the next attempt
        // continues from the same byte offset instead of restarting.
        if let resumeData = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
            saveResumeData(resumeData, for: songId)
        }
        droppedTasksLock.lock()
        let dropped = droppedTasks.remove(task.taskIdentifier) != nil
        droppedTasksLock.unlock()
        if dropped { return }
        Task { @MainActor in
            self.handleCompletionError(songId: songId, error: error)
        }
    }

    // Only iOS hands a background session back to a relaunched app; on macOS the process
    // is simply still running, so there is no completion handler to call.
    #if os(iOS)
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in
            AppDelegate.backgroundSessionCompletionHandler?()
            AppDelegate.backgroundSessionCompletionHandler = nil
        }
    }
    #endif
}
