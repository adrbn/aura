#if os(iOS)
import Foundation
import SwiftUI
import UIKit
import WatchConnectivity

/// Keeps the watch app in step with the player, and carries out what it asks.
///
/// Nothing runs unless a paired watch has Aura on it: the player isn't watched and nothing
/// is sent. When one does, a snapshot goes out whenever the song, the play state, the
/// favourite, the lyrics or the queue change — the position only when it drifts from what
/// the watch is counting, so a playing song isn't a message a second.
@MainActor
final class WatchLink: NSObject {
    static let shared = WatchLink()

    /// How far the watch's count may stray from the player before it's corrected. A song takes
    /// a moment to be heard after Play, and words that much early show; a player on another
    /// device reports its place too loosely to be held to that.
    private var drift: TimeInterval { player.remote == nil ? 0.1 : 0.25 }
    private static let upNextCount = 20
    /// Pixels a side: the cover fills the watch's display, and a message must stay well under
    /// WatchConnectivity's 64 KB with the lyrics and the queue beside it.
    private static let artworkSize: CGFloat = 360

    private let player = AudioPlayer.shared
    private var isObserving = false
    private var isScheduled = false
    private var lastSent: WatchNowPlaying?
    private var artworkId: String?
    private var artwork: Data?
    private var tone: Data?
    /// What the watch face was last sent. Touched on `road` only.
    private nonisolated(unsafe) var faceSent: (songId: String, isPlaying: Bool)?
    /// Where everything sent to the watch leaves from. The system holds whoever sends for as long
    /// as its own link is busy: thirty seconds of that on the main thread and iOS closed Aura.
    private nonisolated static let road = DispatchQueue(label: "aura.watch-link")
    /// The latest state, while the one before is still leaving.
    private var waiting: [String: Any]?
    private var isSending = false
    /// Why the last song asked for couldn't be made ready for the watch.
    private var unsentReason: String?
    /// Kept for songs: past it, a pause no longer reaches a sleeping watch.
    private nonisolated static let faceReserve = 20

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private var hasWatchApp: Bool {
        let session = WCSession.default
        return session.activationState == .activated && session.isPaired && session.isWatchAppInstalled
    }

    private func beginObservingIfNeeded() {
        guard hasWatchApp, !isObserving else { return }
        isObserving = true
        observe()
        schedulePublish()
    }

    private func observe() {
        guard isObserving else { return }
        withObservationTracking {
            _ = (player.currentSong, player.isPlaying, player.currentTime, player.duration,
                 player.lyrics.count, player.queue.count,
                 player.queueIndex, player.userQueue.count,
                 player.playbackSource, player.playbackSpeed,
                 player.isShuffled, player.repeatMode,
                 player.sleepTimerActive, player.sleepTimerEndOfSong)
        } onChange: { [weak self] in
            // Called before the change lands: read it on the next turn of the main loop.
            Task { @MainActor in
                self?.observe()
                self?.schedulePublish()
            }
        }
    }

    private func schedulePublish() {
        guard !isScheduled else { return }
        isScheduled = true
        Task { @MainActor in
            isScheduled = false
            publishIfChanged()
        }
    }

    private func publishIfChanged() {
        guard hasWatchApp else { return }
        let state = snapshot()
        if let lastSent, lastSent.matches(state),
           abs(lastSent.elapsed(at: Date()) - state.position) < drift { return }
        lastSent = state
        if state.artworkId != artworkId {
            artworkId = state.artworkId
            artwork = nil
            tone = nil
            loadArtwork(for: state.artworkId)
        }
        send(state)
    }

    private func snapshot() -> WatchNowPlaying {
        guard let song = player.currentSong else { return WatchNowPlaying(accent: accent) }
        let offset = player.lyricsOffset
        let source = player.playbackSource.displayName
        let item = LibraryCatalog.item(player.playbackSource, playing: song)
        if let item, item.kind != .song {
            LibraryCatalog.note(WatchResume(item: item, songId: song.id, songTitle: song.title))
        }
        let queued = player.userQueue.enumerated().map { slot, song in
            upcoming(song, slot: slot, isQueued: true)
        }
        let rest = player.queue.indices.dropFirst(player.queueIndex + 1).map { slot in
            upcoming(player.queue[slot], slot: slot, isQueued: false)
        }
        return WatchNowPlaying(
            songId: song.id,
            title: song.title,
            artist: song.artist?.displayCredit ?? String(localized: "Unknown Artist"),
            albumId: song.albumId,
            albumTitle: song.album,
            artistId: song.artistId,
            sourceName: source.isEmpty ? nil : source,
            source: item,
            artworkId: song.coverArt,
            isPlaying: player.isPlaying,
            // Asked of the player itself: the reported time is up to a tenth of a second old.
            position: player.liveTime,
            positionDate: Date(),
            rate: Double(player.playbackSpeed),
            duration: player.duration,
            isFavorite: song.isStarred,
            canFavorite: !song.isPreview,
            lyrics: player.lyrics.map { .init($0, offset: offset) },
            upNext: Array((queued + rest).prefix(Self.upNextCount)),
            accent: accent,
            karaoke: AppSettings.shared.betaKaraokeLyrics,
            blursLines: UserDefaults.standard.object(forKey: "lyricsBlurNeighbours") as? Bool ?? true,
            shuffled: player.isShuffled,
            repeats: player.repeatMode.rawValue,
            sleepEnds: player.sleepTimerActive && !player.sleepTimerEndOfSong
                ? Date().addingTimeInterval(player.sleepTimerRemaining) : nil,
            sleepAtSongEnd: player.sleepTimerEndOfSong)
    }

    private func upcoming(_ song: Song, slot: Int, isQueued: Bool) -> WatchNowPlaying.Upcoming {
        .init(songId: song.id, title: song.title, artist: song.artist?.displayCredit ?? String(localized: "Unknown Artist"),
              slot: slot, isQueued: isQueued, albumId: song.albumId, artistId: song.artistId)
    }

    private var accent: [Double] {
        var red: CGFloat = 1, green: CGFloat = 1, blue: CGFloat = 1, alpha: CGFloat = 1
        // The watch is always dark: Mono is its white there, not the phone's light-mode black.
        UIColor(AppSettings.shared.activeTheme.accentColor)
            .resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
            .getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return [red, green, blue].map(Double.init)
    }

    private func payload(_ state: WatchNowPlaying) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(state) else { return [:] }
        var message: [String: Any] = [WatchLinkKey.state: data]
        if let artwork { message[WatchLinkKey.artwork] = artwork }
        if let tone { message[WatchLinkKey.tone] = tone }
        return message
    }

    private func send(_ state: WatchNowPlaying) {
        let message = payload(state)
        guard !message.isEmpty else { return }
        waiting = message
        sendWaiting()
        // Without its cover yet, the song waits for it: `loadArtwork` sends it again.
        if artwork != nil || state.artworkId == nil { sendToFace(state) }
    }

    private func sendWaiting() {
        guard !isSending, let message = waiting else { return }
        waiting = nil
        isSending = true
        Self.road.async {
            let session = WCSession.default
            // The context waits for the watch app to open; a message reaches it at once if it's up.
            do { try session.updateApplicationContext(message) } catch {
                AppLogger.shared.log("⌚️ Watch context not sent: \(error.localizedDescription)")
            }
            if session.isReachable {
                session.sendMessage(message, replyHandler: nil) { error in
                    AppLogger.shared.log("⌚️ Watch message not sent: \(error.localizedDescription)")
                }
            }
            Task { @MainActor in
                self.isSending = false
                self.sendWaiting()
            }
        }
    }

    /// The song on the watch face, by the one road that wakes a sleeping watch app. It's open
    /// fifty times a day and only while Aura is on the face: once a song, and for a pause.
    private func sendToFace(_ state: WatchNowPlaying) {
        let artwork = artwork
        Self.road.async { self.sendToFace(state, artwork: artwork) }
    }

    private nonisolated func sendToFace(_ state: WatchNowPlaying, artwork: Data?) {
        let session = WCSession.default
        guard let songId = state.songId, session.isComplicationEnabled else { return }
        let isNew = songId != faceSent?.songId
        guard isNew ? state.isPlaying : state.isPlaying != faceSent?.isPlaying,
              session.remainingComplicationUserInfoTransfers > (isNew ? 0 : Self.faceReserve) else { return }
        var state = state
        state.lyrics = []
        state.upNext = []
        guard let data = try? JSONEncoder().encode(state) else { return }
        var info: [String: Any] = [WatchLinkKey.state: data]
        if let artwork { info[WatchLinkKey.artwork] = artwork }
        faceSent = (songId, state.isPlaying)
        session.transferCurrentComplicationUserInfo(info)
    }

    /// A small copy of the cover, fetched once per cover and sent with every snapshot after.
    private func loadArtwork(for coverArt: String?) {
        guard let coverArt, ServerManager.shared.currentServer != nil else { return }
        Task {
            guard let small = await Self.smallCover(coverArt) else {
                if artworkId == coverArt, let lastSent { sendToFace(lastSent) }
                return
            }
            guard artworkId == coverArt, let lastSent else { return }
            artwork = small.jpegData(compressionQuality: 0.6)
            tone = try? JSONEncoder().encode(Self.tone(of: small))
            send(lastSent)
        }
    }

    private static func smallCover(_ coverArt: String) async -> UIImage? {
        guard let server = ServerManager.shared.currentServer,
              let url = SubsonicClient.shared.coverArtURL(server: server, id: coverArt, size: Int(artworkSize)),
              let (data, _) = try? await ServerTrust.session.data(for: ServerHeaders.request(url)),
              let image = UIImage(data: data) else { return nil }
        let side = artworkSize
        // At one pixel a point: the renderer would otherwise draw at the phone's scale, three
        // times the pixels the watch is sent for.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
    }

    private nonisolated static func tone(of image: UIImage) -> WatchTone {
        let measured = NowPlayingView.analyseBackdrop(image)
        var tone = WatchTone(veil: measured.veil)
        if let vibrant = measured.vibrant {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            UIColor(vibrant).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            tone.vibrant = [red, green, blue].map(Double.init)
        }
        return tone
    }

    private func perform(_ command: WatchCommand) {
        switch command {
        case .playPause: player.togglePlayPause()
        case .next: player.next()
        case .previous: player.previous()
        case .favorite: player.toggleFavorite()
        case .seek(let time): player.seek(to: time)
        case .playSomething: Task { await player.playSomething() }
        case .play(let upcoming): play(upcoming)
        case .playItem(let item, let index, let shuffled):
            Task { await LibraryCatalog.play(item, index: index, shuffled: shuffled) }
        case .playNext(let item): Task { await LibraryCatalog.queue(item, next: true) }
        case .addToQueue(let item): Task { await LibraryCatalog.queue(item, next: false) }
        case .resume(let resume): Task { await LibraryCatalog.play(resume) }
        case .shuffle: player.toggleShuffle()
        case .nextRepeat: player.cycleRepeat()
        case .sleep(.off): player.cancelSleepTimer()
        case .sleep(.endOfSong): player.startSleepTimerEndOfSong()
        case .sleep(.minutes(let minutes)): player.startSleepTimer(minutes: minutes)
        case .playOn(let device): LibraryCatalog.play(on: device)
        case .addToPlaylist(let item, let playlist): Task { await LibraryCatalog.add(item, to: playlist) }
        case .sendToWatch(let item, let has, let sheets):
            Task { await sendToWatch(item, has: Set(has), sheets: sheets.map(Set.init)) }
        }
    }

    // MARK: - Songs kept on the watch

    /// Where songs converted for the watch wait until they've been sent.
    private static let transfers = FileManager.default.temporaryDirectory
        .appendingPathComponent("WatchTransfers", isDirectory: true)
    private static let lossy: Set<String> = ["mp3", "m4a", "aac"]

    /// Sends the songs the watch doesn't have yet as files, one after another: a downloaded
    /// lossy file as it is when it's no bigger than the watch's quality asks, any other
    /// converted at that quality — sent by the phone because the watch can't reach a server
    /// behind a VPN.
    private func sendToWatch(_ item: WatchItem, has: Set<String>, sheets: Set<String>?) async {
        let songs = Array(await LibraryCatalog.songs(of: item).filter { !$0.isPreview }.prefix(WatchOffline.songLimit))
        let session = WCSession.default
        let sending = outstanding(sheets: false)
        AppLogger.shared.log("⌚️ Sending \(songs.count) songs of \(item.title) to the watch")
        // Beside the songs rather than before them: words can take seconds to find.
        if let sheets { Task { await sendSheets(of: songs.filter { !sheets.contains($0.id) }) } }
        var isMissing = songs.isEmpty
        for song in songs where !sending.contains(song.id) && !has.contains(song.id) {
            guard let file = await watchFile(for: song) else { isMissing = true; continue }
            session.transferFile(file, metadata: [WatchOffline.songKey: song.id,
                                                  WatchOffline.extensionKey: file.pathExtension])
        }
        // The watch is waiting for this very song: it's told, instead of waiting for good.
        if item.kind == .song, isMissing, !has.contains(item.id) {
            session.sendMessage([WatchLinkKey.unsent: item.id, WatchLinkKey.reason: unsentReason ?? ""],
                                replyHandler: nil) { error in
                AppLogger.shared.log("⌚️ Watch not told: \(error.localizedDescription)")
            }
        }
        unsentReason = nil
    }

    /// The songs whose file, or whose sheet, is still on its way.
    private func outstanding(sheets: Bool) -> Set<String> {
        Set(WCSession.default.outstandingFileTransfers.compactMap {
            guard let about = $0.file.metadata,
                  (about[WatchOffline.extensionKey] as? String == WatchOffline.sheetExtension) == sheets
            else { return nil }
            return about[WatchOffline.songKey] as? String
        })
    }

    /// Each song's cover and words, for the watch to show them away from the phone.
    private func sendSheets(of songs: [Song]) async {
        let sending = outstanding(sheets: true)
        var covers: [String: (data: Data?, tone: WatchTone)] = [:]
        for song in songs where !sending.contains(song.id) {
            var sheet = WatchOffline.Sheet(karaoke: AppSettings.shared.betaKaraokeLyrics,
                                           blursLines: UserDefaults.standard.object(forKey: "lyricsBlurNeighbours") as? Bool)
            if let id = song.coverArt {
                if covers[id] == nil, let image = await Self.smallCover(id) {
                    // Up to a hundred in a row: off the main thread, which draws the app.
                    covers[id] = await Task.detached(priority: .utility) {
                        (image.jpegData(compressionQuality: 0.6), Self.tone(of: image))
                    }.value
                }
                sheet.cover = covers[id]?.data
                sheet.tone = covers[id]?.tone
            }
            sheet.lines = await player.findLyricsForWatch(song).map {
                .init($0, offset: AppSettings.shared.lyricsOffset)
            }
            // Nothing found with the network off says nothing about the song: the watch asks again.
            if player.isEffectivelyOffline, sheet.lines.isEmpty || sheet.cover == nil { continue }
            do {
                try FileManager.default.createDirectory(at: Self.transfers, withIntermediateDirectories: true)
                let file = Self.transfers.appendingPathComponent("\(UUID().uuidString).\(WatchOffline.sheetExtension)")
                try JSONEncoder().encode(sheet).write(to: file)
                WCSession.default.transferFile(file, metadata: [WatchOffline.songKey: song.id,
                                                                WatchOffline.extensionKey: WatchOffline.sheetExtension])
                AppLogger.shared.log("⌚️ \(song.title): cover \(sheet.cover == nil ? "missing" : "sent"), \(sheet.lines.count) lines")
            } catch {
                AppLogger.shared.log("⌚️ \(song.title): cover and words not sent: \(error.localizedDescription)")
            }
        }
    }

    private func watchFile(for song: Song) async -> URL? {
        let settings = AppSettings.shared
        let bitRate = settings.watchQuality.bitRate ?? 320
        let format = settings.transcodeFormat
        if let local = DownloadManager.shared.localURL(for: song.id),
           Self.lossy.contains(local.pathExtension.lowercased()), (song.bitRate ?? 0) <= bitRate {
            return local
        }
        guard let server = ServerManager.shared.currentServer,
              let url = URL(string: "\(server.baseURL)/rest/stream?\(SubsonicClient.authQuery(for: server))"
                            + "&id=\(song.id)&format=\(format.rawValue)&maxBitRate=\(bitRate)") else { return nil }
        do {
            let (temp, _) = try await ServerTrust.session.download(for: ServerHeaders.request(url))
            try FileManager.default.createDirectory(at: Self.transfers, withIntermediateDirectories: true)
            let file = Self.transfers.appendingPathComponent("\(UUID().uuidString).\(format.fileExtension)")
            try FileManager.default.moveItem(at: temp, to: file)
            return file
        } catch {
            AppLogger.shared.log("⌚️ \(song.title) not converted for the watch: \(error.localizedDescription)")
            unsentReason = error.localizedDescription
            return nil
        }
    }

    /// The same as tapping the row in the phone's queue — once it's sure the row is still
    /// the song the watch showed.
    private func play(_ upcoming: WatchNowPlaying.Upcoming) {
        LibraryCatalog.playUpcoming(upcoming.songId, slot: upcoming.slot, queued: upcoming.isQueued)
    }
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState,
                             error: Error?) {
        if let error { AppLogger.shared.log("⌚️ Watch session: \(error.localizedDescription)") }
        Task { @MainActor in beginObservingIfNeeded() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in beginObservingIfNeeded() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// A converted song is thrown away once sent; a downloaded one stays where it is.
    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        if let error { AppLogger.shared.log("⌚️ Song not sent to the watch: \(error.localizedDescription)") }
        let url = fileTransfer.file.fileURL
        if url.path.contains("/WatchTransfers/") { try? FileManager.default.removeItem(at: url) }
    }

    /// Another watch was switched to: the session has to be started again for it.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    /// Songs played on the watch away from the phone: scrobbled at the time they were heard.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let data = userInfo[WatchLinkKey.plays] as? Data,
              let plays = try? JSONDecoder().decode([WatchOffline.Play].self, from: data) else { return }
        Task { @MainActor in
            guard AppSettings.shared.scrobbleEnabled else { return }
            for play in plays { ScrobbleQueue.shared.enqueue(songId: play.songId, at: play.at) }
            ScrobbleQueue.shared.flush()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let data = message[WatchLinkKey.command] as? Data,
              let command = try? JSONDecoder().decode(WatchCommand.self, from: data) else { return }
        Task { @MainActor in perform(command) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        let reply = UncheckedReply(send: replyHandler)
        if let build = message[WatchLinkKey.hello] as? String { AppLogger.shared.log("⌚️ Watch app \(build) opened") }
        // The library's questions, answered from the phone's own lists and the server.
        if let data = message[WatchLinkKey.request] as? Data,
           let request = try? JSONDecoder().decode(WatchRequest.self, from: data) {
            Task { @MainActor in reply.send(await LibraryCatalog.answer(request)) }
            return
        }
        Task { @MainActor in
            beginObservingIfNeeded()
            let state = snapshot()
            lastSent = state
            if state.artworkId != artworkId {
                artworkId = state.artworkId
                artwork = nil
                tone = nil
                loadArtwork(for: state.artworkId)
            }
            reply.send(payload(state))
        }
    }
}

/// WatchConnectivity's reply block, carried to the main actor where the answer is built.
private struct UncheckedReply: @unchecked Sendable {
    let send: ([String: Any]) -> Void
}
#endif
