import AVFoundation
import MediaPlayer
import OSLog
import SwiftUI
import UIKit
import UserNotifications
import WatchConnectivity
import WatchKit

private let log = Logger(subsystem: "com.adrbn.aura.watchkitapp", category: "offline")

/// Songs kept on the watch, and the watch's own player for them: what plays when the phone is
/// left behind, to Bluetooth headphones or the watch's own speaker.
///
/// The phone sends the files; the watch keeps the collections they came with — their songs and
/// covers as listed when they were kept — in an index beside them.
extension WatchModel {
    private struct Index: Codable {
        var collections: [WatchOffline.Collection] = []
        /// File names by song id.
        var files: [String: String] = [:]
        var coming: [WatchItem]?
    }

    nonisolated static let offlineFolder = URL.documentsDirectory.appendingPathComponent("Offline", isDirectory: true)
    private static var indexURL: URL { offlineFolder.appendingPathComponent("index.json") }
    private static var coversFolder: URL { offlineFolder.appendingPathComponent("Covers", isDirectory: true) }

    // MARK: - Keeping

    func loadOffline() {
        guard let data = try? Data(contentsOf: Self.indexURL),
              let index = try? JSONDecoder().decode(Index.self, from: data) else { return }
        offline = index.collections
        offlineFiles = index.files
        coming = index.coming ?? []
        for id in offlineCovers where covers[id] == nil {
            let url = Self.coversFolder.appendingPathComponent("\(id).jpg")
            if let image = UIImage(contentsOfFile: url.path) { covers[id] = image }
        }
    }

    private func saveOffline() {
        do {
            try FileManager.default.createDirectory(at: Self.offlineFolder, withIntermediateDirectories: true)
            try JSONEncoder().encode(Index(collections: offline, files: offlineFiles, coming: coming)).write(to: Self.indexURL)
        } catch {
            log.error("Index not saved: \(error.localizedDescription)")
        }
    }

    private var offlineCovers: Set<String> {
        Set(offline.flatMap { [$0.item.coverArt] + $0.songs.map(\.coverArt) }.compactMap { $0 })
    }

    /// By kind and id alone: the subtitle ("24 songs") changes as the playlist does, and a
    /// playlist kept again was kept twice.
    func collection(_ item: WatchItem) -> WatchOffline.Collection? {
        offline.first { $0.item.kind == item.kind && $0.item.id == item.id }
    }

    /// How many of a kept collection's songs have arrived.
    func arrived(_ collection: WatchOffline.Collection) -> Int {
        collection.songs.filter { offlineFiles[$0.id] != nil }.count
    }

    /// The room these songs take on the watch, or every song kept when nil.
    func size(of songs: [WatchItem]?) -> String {
        let names = songs.map { songs in Set(songs.map(\.id)).compactMap { offlineFiles[$0] } }
            ?? Array(offlineFiles.values)
        let bytes = names.reduce(0) { total, name in
            let url = Self.offlineFolder.appendingPathComponent(name)
            return total + ((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        }
        return Int64(bytes).formatted(.byteCount(style: .file))
    }

    func isOnWatch(_ song: WatchItem) -> Bool { offlineFiles[song.id] != nil }

    /// Keeps a collection as listed, and asks the phone for its songs. `quietly` for what
    /// nobody has just asked for: nothing is said, before or after.
    func keep(_ item: WatchItem, songs: [WatchItem], quietly: Bool = false) {
        let songs = Array(songs.prefix(WatchOffline.songLimit))
        if !quietly, songs.contains(where: { !isOnWatch($0) }) { announce(item) }
        let kept = WatchOffline.Collection(item: item, songs: songs)
        if let at = offline.firstIndex(where: { $0.item.kind == item.kind && $0.item.id == item.id }) {
            offline[at] = kept
        } else {
            offline.insert(kept, at: 0)
        }
        saveCovers(for: [item] + songs)
        prune()
        ask(for: item, songs: songs)
    }

    private func ask(for item: WatchItem, songs: [WatchItem]) {
        sendToPhone(.sendToWatch(item, has: songs.map(\.id).filter { offlineFiles[$0] != nil },
                                 sheets: songs.map(\.id).filter(hasSheet)))
    }

    /// Says it's on its way — or that the phone, which sends it, can't be reached — and asks
    /// to be allowed to say when it's here.
    private func announce(_ item: WatchItem) {
        coming.removeAll { $0.kind == item.kind && $0.id == item.id }
        coming.append(item)
        let said: LocalizedStringKey = isReachable ? "On its way: \(item.title)" : "Open Aura on your iPhone"
        notice = said
        Task {
            try? await Task.sleep(for: .seconds(4))
            if notice == said { notice = nil }
        }
        Task {
            do {
                _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            } catch {
                log.error("Notifications not asked for: \(error.localizedDescription)")
            }
        }
    }

    /// What was asked for and is now all here. With the app in front it shows by itself.
    private func sayArrived() {
        for item in coming {
            guard let kept = collection(item) else { coming.removeAll { $0.id == item.id }; continue }
            guard arrived(kept) == kept.songs.count else { continue }
            coming.removeAll { $0.id == item.id }
            guard WKApplication.shared().applicationState != .active else { continue }
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = String(localized: "On This Watch")
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: item.id, content: content, trigger: nil)) { error in
                if let error { log.error("Not said: \(error.localizedDescription)") }
            }
        }
    }

    /// The phone can't be reached, or can't send this song: said, rather than waited for.
    func gaveUp(on songId: String, _ reason: String) {
        guard let song = awaited, song.id == songId else { return }
        awaited = nil
        coming.removeAll { $0.id == songId }
        notice = nil
        failure = reason
        failedSong = song.title
    }

    /// Each kept collection as the phone lists it now: songs added on the server come, songs
    /// taken off go. Asked when the library first reaches the phone.
    func refreshKept() async {
        for kept in offline where kept.item.kind == .song && !kept.songs.allSatisfy({ hasSheet($0.id) }) {
            ask(for: kept.item, songs: kept.songs)
        }
        for kept in offline where kept.item.kind != .song {
            guard let listing: WatchListing = await ask(.open(kept.item)), !listing.songs.isEmpty else { continue }
            let fresh = Array(listing.songs.prefix(WatchOffline.songLimit))
            let missing = fresh.contains { offlineFiles[$0.id] == nil || !hasSheet($0.id) }
            if fresh.map(\.id) != kept.songs.map(\.id) || missing { keep(kept.item, songs: fresh, quietly: true) }
        }
    }

    /// Forgets a collection, and deletes the songs no other kept collection holds.
    func remove(_ item: WatchItem) {
        offline.removeAll { $0.item.kind == item.kind && $0.item.id == item.id }
        prune()
    }

    /// Deletes the songs and covers no kept collection holds any more.
    private func prune() {
        let kept = Set(offline.flatMap { $0.songs.map(\.id) })
        for (id, name) in offlineFiles where !kept.contains(id) {
            try? FileManager.default.removeItem(at: Self.offlineFolder.appendingPathComponent(name))
            offlineFiles[id] = nil
        }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: Self.offlineFolder.path)) ?? []
        for name in names where name.hasSuffix(".\(WatchOffline.sheetExtension)")
            && !kept.contains((name as NSString).deletingPathExtension) {
            try? FileManager.default.removeItem(at: Self.offlineFolder.appendingPathComponent(name))
        }
        let covers = offlineCovers
        if let names = try? FileManager.default.contentsOfDirectory(atPath: Self.coversFolder.path) {
            for name in names where !covers.contains((name as NSString).deletingPathExtension) {
                try? FileManager.default.removeItem(at: Self.coversFolder.appendingPathComponent(name))
            }
        }
        saveOffline()
    }

    /// The covers on screen when a collection is kept, so it shows them away from the phone.
    private func saveCovers(for items: [WatchItem]) {
        try? FileManager.default.createDirectory(at: Self.coversFolder, withIntermediateDirectories: true)
        for id in Set(items.compactMap(\.coverArt)) {
            let url = Self.coversFolder.appendingPathComponent("\(id).jpg")
            guard !FileManager.default.fileExists(atPath: url.path),
                  let data = covers[id]?.jpegData(compressionQuality: 0.7) else { continue }
            try? data.write(to: url)
        }
    }

    private static func sheetURL(_ songId: String) -> URL {
        offlineFolder.appendingPathComponent("\(songId).\(WatchOffline.sheetExtension)")
    }

    private func hasSheet(_ songId: String) -> Bool {
        FileManager.default.fileExists(atPath: Self.sheetURL(songId).path)
    }

    /// The cover and the words of the song starting here, asked of the phone when it has none.
    private func openSheet(of song: WatchItem, asking: Bool = true) {
        localSheet = (try? Data(contentsOf: Self.sheetURL(song.id)))
            .flatMap { try? JSONDecoder().decode(WatchOffline.Sheet.self, from: $0) }
        localCover = localSheet?.cover.flatMap { UIImage(data: $0) }
        if localSheet == nil, asking {
            sendToPhone(.sendToWatch(song, has: [song.id], sheets: []))
        }
    }

    /// Its cover goes to the lists too, and both to Now Playing when that's the song playing.
    private func sheetArrived(for songId: String) {
        if isLocal, localQueue.indices.contains(localIndex), localQueue[localIndex].id == songId {
            // One it can't read is not asked for again: it would come back the same, for good.
            openSheet(of: localQueue[localIndex], asking: false)
            publishLocal()
        }
        guard let song = offline.lazy.flatMap(\.songs).first(where: { $0.id == songId }),
              let id = song.coverArt, covers[id] == nil,
              let data = try? Data(contentsOf: Self.sheetURL(songId)),
              let sheet = try? JSONDecoder().decode(WatchOffline.Sheet.self, from: data) else { return }
        covers[id] = sheet.cover.flatMap { UIImage(data: $0) }
        saveCovers(for: [song])
    }

    /// A song file the phone sent, or its sheet, already moved into the offline folder.
    func arrived(songId: String, name: String) {
        if name.hasSuffix(".\(WatchOffline.sheetExtension)") { return sheetArrived(for: songId) }
        if let old = offlineFiles[songId], old != name {
            try? FileManager.default.removeItem(at: Self.offlineFolder.appendingPathComponent(old))
        }
        offlineFiles[songId] = name
        sayArrived()
        saveOffline()
        playAwaited()
    }

    /// Moves the song playing to the watch: at once when it's kept here, else as soon as the
    /// phone has sent it.
    func playHere(_ song: WatchItem) {
        awaited = song
        // The cover on screen is the song's: kept with it, whatever the phone sends after.
        if let id = song.coverArt, id == state?.artworkId, covers[id] == nil { covers[id] = artwork }
        if isOnWatch(song) { return playAwaited() }
        keep(song, songs: [song])
        Task {
            try? await Task.sleep(for: .seconds(Self.longestWait))
            forgetOldWait()
        }
    }

    /// A song that takes longer still comes, and is announced: it just doesn't start by
    /// surprise, over what has been playing since.
    private static let longestWait = 300.0

    private func forgetOldWait() {
        if awaited != nil, Date().timeIntervalSince(awaitedSince) >= Self.longestWait { awaited = nil }
    }

    /// Only with the app in front: the system starts no sound from the background, so a song
    /// that arrives with the wrist down waits for the next look.
    func playAwaited() {
        forgetOldWait()
        guard let song = awaited, isOnWatch(song), WKApplication.shared().applicationState == .active,
              let kept = offline.first(where: { $0.songs.contains { $0.id == song.id } }) else { return }
        awaited = nil
        let position = state?.songId == song.id ? state?.elapsed(at: Date()) ?? 0 : 0
        playOffline(kept.item, index: kept.songs.firstIndex { $0.id == song.id } ?? 0, from: position)
    }

    /// Called before WatchConnectivity deletes the file it received.
    nonisolated static func store(_ file: WCSessionFile) -> (songId: String, name: String)? {
        guard let songId = file.metadata?[WatchOffline.songKey] as? String else { return nil }
        let ext = file.metadata?[WatchOffline.extensionKey] as? String ?? "mp3"
        let name = "\(songId).\(ext)"
        let url = offlineFolder.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: offlineFolder, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: url)
            try FileManager.default.moveItem(at: file.fileURL, to: url)
            return (songId, name)
        } catch {
            log.error("Song not kept: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Playing

    var isLocal: Bool { localPlayer != nil }

    /// Plays a kept collection on the watch. The system asks where to play first if it can't
    /// tell; nothing plays if that's dismissed.
    func playOffline(_ item: WatchItem, index: Int = 0, shuffled: Bool = false, from position: TimeInterval = 0) {
        guard let collection = collection(item) else { return }
        var queue = collection.songs.filter(isOnWatch)
        guard !queue.isEmpty else { return }
        var start = queue.firstIndex { $0.id == collection.songs[safe: index]?.id } ?? 0
        if shuffled {
            queue.shuffle()
            start = 0
        }
        path = []
        Task {
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
                guard try await session.activate(options: []) else { return }
            } catch {
                log.error("Audio not started: \(error.localizedDescription)")
                failure = error.localizedDescription
                failedSong = queue[start].title
                return
            }
            // The phone stops, so two players aren't heard at once.
            if !isLocal, state?.isPlaying == true { sendToPhone(.playPause) }
            if localPlayer == nil { startLocalPlayer() }
            localQueue = queue
            localSource = collection.item
            playLocal(at: start)
            if position > 0 { _ = handleLocal(.seek(position)) }
        }
    }

    private func startLocalPlayer() {
        let player = AVPlayer()
        localPlayer = player
        localObservers = [
            NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                                   object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.localStep(1) }
            },
        ]
        let center = MPRemoteCommandCenter.shared()
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in _ = self?.handleLocal(.playPause) }
            return .success
        }
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.localPlayer?.rate == 0 { _ = self?.handleLocal(.playPause) } }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.localPlayer?.rate != 0 { _ = self?.handleLocal(.playPause) } }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.localStep(1) }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in _ = self?.handleLocal(.previous) }
            return .success
        }
    }

    /// Back to the phone's player: something was started from the phone's library.
    func stopLocal() {
        guard let player = localPlayer else { return }
        notePlayed()
        player.pause()
        localObservers.forEach(NotificationCenter.default.removeObserver)
        localObservers = []
        let center = MPRemoteCommandCenter.shared()
        for command in [center.togglePlayPauseCommand, center.playCommand, center.pauseCommand,
                        center.nextTrackCommand, center.previousTrackCommand] {
            command.removeTarget(nil)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        localPlayer = nil
        localQueue = []
        try? AVAudioSession.sharedInstance().setActive(false)
        state = nil
        artwork = nil
        refresh()
    }

    private func playLocal(at index: Int) {
        guard let player = localPlayer, localQueue.indices.contains(index),
              let name = offlineFiles[localQueue[index].id] else { return }
        notePlayed()
        localStarted = Date()
        let direction = index < localIndex ? -1 : 1
        localIndex = index
        let asset = AVURLAsset(url: Self.offlineFolder.appendingPathComponent(name))
        player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
        player.play()
        localDuration = 0
        songDirection = direction
        openSheet(of: localQueue[index])
        publishLocal()
        Task {
            let duration = (try? await asset.load(.duration))?.seconds ?? 0
            guard localPlayer?.currentItem?.asset === asset else { return }
            localDuration = duration.isFinite ? duration : 0
            publishLocal()
        }
    }

    private func localStep(_ step: Int) {
        let next = localIndex + step
        if localQueue.indices.contains(next) {
            playLocal(at: next)
        } else {
            notePlayed()
            localPlayer?.pause()
            localPlayer?.seek(to: .zero)
            publishLocal()
        }
    }

    /// Carries out a command on the watch's player. False for one that belongs to the phone.
    func handleLocal(_ command: WatchCommand) -> Bool {
        guard let player = localPlayer else { return false }
        switch command {
        case .playPause:
            if player.rate == 0 { player.play() } else { player.pause() }
        case .next:
            localStep(1)
            return true
        case .previous:
            if player.currentTime().seconds > 3 || localIndex == 0 {
                player.seek(to: .zero)
            } else {
                localStep(-1)
                return true
            }
        case .seek(let time):
            player.seek(to: CMTime(seconds: time, preferredTimescale: 600))
        case .play(let upcoming):
            playLocal(at: upcoming.slot)
            return true
        case .favorite, .playSomething, .shuffle, .nextRepeat, .sleep:
            return true
        case .sendToWatch, .playNext, .addToQueue, .addToPlaylist:
            return false
        case .playItem, .resume, .playOn:
            stopLocal()
            return false
        }
        publishLocal()
        return true
    }

    /// The song being left counts as played past half of it, or four minutes, as the phone
    /// scrobbles; it goes to the phone, queued until they're next in range.
    private func notePlayed() {
        guard let started = localStarted, let player = localPlayer,
              localQueue.indices.contains(localIndex) else { return }
        localStarted = nil
        let heard = player.currentTime().seconds
        let ended = player.currentItem.map { $0.currentTime() >= $0.duration } ?? false
        let enough = ended || (heard.isFinite && localDuration > 30 && heard >= min(localDuration / 2, 240))
        guard enough else { return }
        let play = WatchOffline.Play(songId: localQueue[localIndex].id, at: started)
        guard let data = try? JSONEncoder().encode([play]) else { return }
        WCSession.default.transferUserInfo([WatchLinkKey.plays: data])
    }

    /// The watch's player, shown the way the phone's is.
    private func publishLocal() {
        guard let player = localPlayer, localQueue.indices.contains(localIndex) else { return }
        let song = localQueue[localIndex]
        let position = player.currentTime().seconds
        var next = WatchNowPlaying(accent: state?.accent ?? [1, 1, 1])
        next.songId = song.id
        next.title = song.title
        next.artist = song.subtitle
        next.artworkId = song.coverArt
        next.albumId = song.albumId
        next.albumTitle = song.albumTitle
        next.artistId = song.artistId
        if let source = localSource, source.kind != .song {
            next.sourceName = source.title
            next.source = source
        }
        next.isPlaying = player.rate != 0
        next.position = position.isFinite ? position : 0
        next.duration = localDuration
        next.upNext = localQueue.indices.dropFirst(localIndex + 1).prefix(20).map {
            .init(songId: localQueue[$0].id, title: localQueue[$0].title, artist: localQueue[$0].subtitle,
                  slot: $0, isQueued: false)
        }
        next.lyrics = localSheet?.lines ?? []
        next.karaoke = localSheet?.karaoke ?? false
        next.blursLines = localSheet?.blursLines
        // The cover first: the watch face takes the one that's there when its song changes.
        artwork = localCover ?? song.coverArt.flatMap { covers[$0] }
        tone = localSheet?.tone ?? WatchTone()
        state = next
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.subtitle,
            MPMediaItemPropertyPlaybackDuration: localDuration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: next.position,
            MPNowPlayingInfoPropertyPlaybackRate: next.isPlaying ? 1.0 : 0.0,
        ]
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
