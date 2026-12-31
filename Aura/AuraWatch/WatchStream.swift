import AVFoundation
import OSLog
import SwiftUI
import WatchConnectivity
import WatchKit

private let log = Logger(subsystem: "com.adrbn.aura.watchkitapp", category: "stream")

/// The watch as the place the music plays, without waiting for whole songs: the phone hands
/// each one over in pieces, it starts on the first few seconds, and every song heard stays.
extension WatchModel {
    /// Sound left in the file playing when what came since takes over.
    private static let short = 5.0
    private static let heardId = "heard-on-watch"
    private static let heardLimit = 50
    /// Songs fetched ahead of the one playing, so they start at once with the phone away.
    private static let ahead = 2

    // MARK: - Moving to the watch

    /// Moves the song playing, and the ones after it, to the watch. The phone plays on until
    /// the first seconds are here, so nothing goes silent meanwhile.
    func playHere(_ song: WatchItem) {
        // The cover on screen is the song's: kept with it, whatever the phone sends after.
        if let id = song.coverArt, id == state?.artworkId, covers[id] == nil { covers[id] = artwork }
        hasAudio = false
        awaited = song
        if !isOnWatch(song) { say("On its way: \(song.title)") }
        // The pieces come while the watch opens its headphones: one waited for the other.
        fetch()
        Task {
            guard await activateAudio(for: song.title) else {
                awaited = nil
                notice = nil
                return
            }
            fetch()
        }
    }

    /// The first piece, asked as soon as the page to move the music opens: the phone gets the
    /// song from the server meanwhile, the longest part of the wait.
    func prepareHere(_ song: WatchItem) async {
        guard !isLocal, awaited == nil, !isOnWatch(song), sounds[song.id] == nil else { return }
        let sound = sound(of: song, at: awaitedPosition)
        guard let (about, bytes) = await piece(sound.next(song.id)), sounds[song.id]?.id == sound.id else { return }
        sounds[song.id]?.add(about, bytes)
    }

    /// Starts here once there's enough to play from where the phone is. Only with the app in
    /// front: the system starts no sound from the background.
    func playAwaited() {
        forgetOldWait()
        guard hasAudio, let song = awaited, WKApplication.shared().applicationState == .active else { return }
        // The phone went on to another song meanwhile: that's the one to take over.
        if let now = state?.song, now.id != song.id {
            awaited = now
            return fetch()
        }
        guard let position = isOnWatch(song) ? awaitedPosition : sounds[song.id]?.takeover(at: awaitedPosition)
        else { return }
        awaited = nil
        notice = nil
        let next = (state?.upNext ?? []).map {
            WatchItem(kind: .song, id: $0.songId, title: $0.title, subtitle: $0.artist, coverArt: nil,
                      albumId: $0.albumId, artistId: $0.artistId)
        }
        begin([song] + next, source: state?.source, from: position)
    }

    private var awaitedPosition: TimeInterval {
        state?.songId == awaited?.id ? state?.elapsed(at: Date()) ?? 0 : 0
    }

    /// The songs of what's chosen in the library while the watch plays: they play here too.
    func playHere(_ item: WatchItem, index: Int, shuffled: Bool) {
        Task {
            var songs = await songs(of: item)
            guard !songs.isEmpty else {
                if isAlone { say("Open Aura on your iPhone") }
                return
            }
            let start = shuffled ? 0 : min(index, songs.count - 1)
            if shuffled { songs.shuffle() }
            if !isLocal {
                guard await activateAudio(for: songs[start].title) else { return }
            }
            begin(songs, source: item, at: start)
        }
    }

    func queueHere(_ item: WatchItem, next: Bool) {
        Task {
            let songs = await songs(of: item)
            guard isLocal, !localQueue.isEmpty else { return }
            localQueue.insert(contentsOf: songs, at: next ? localIndex + 1 : localQueue.count)
            publishLocal()
            fetch()
        }
    }

    private func songs(of item: WatchItem) async -> [WatchItem] {
        if item.kind == .song { return [item] }
        if let listed = listings[item]?.songs { return listed }
        let kept = collection(item)?.songs.filter(isOnWatch) ?? []
        // Without the phone, what's here starts at once: the server may be out of reach too.
        if isAlone, !kept.isEmpty { return kept }
        let listing: WatchListing? = await ask(.open(item))
        return listing?.songs ?? kept
    }

    // MARK: - Fetching

    /// Brings what's wanted, a piece after another: the song playing from where it is on, the
    /// next ones, then the start of the one playing, so that it's kept whole.
    func fetch() {
        guard !isFetching else { return }
        isFetching = true
        Task {
            defer { isFetching = false }
            var misses: [String: Int] = [:]
            while true {
                playAwaited()
                await playWhatCame()
                guard let (song, sound) = wanted() else { return }
                if let (about, bytes) = await piece(sound.next(song.id)) {
                    misses[song.id] = nil
                    guard sounds[song.id]?.id == sound.id else { continue }
                    sounds[song.id]?.add(about, bytes)
                    keepWhole(song, about.song)
                } else if let (fresh, listed) = await otherWay(song, sound) {
                    misses[song.id] = nil
                    guard sounds[song.id]?.id == sound.id else { continue }
                    sounds[song.id] = fresh
                    keepWhole(song, listed)
                } else {
                    misses[song.id, default: 0] += 1
                    await missed(song, misses[song.id] ?? 0)
                }
            }
        }
    }

    /// The phone left, or came back, in the middle of a song: begun again from the other side,
    /// whose file may not be cut at the same bytes. What's here stays until that one answers.
    private func otherWay(_ song: WatchItem, _ sound: WatchSound) async -> (WatchSound, WatchItem)? {
        guard let way = isDirect[song.id], way != isAlone else { return nil }
        let isPlaying = isLocal && localQueue[safe: localIndex]?.id == song.id
        var fresh = WatchSound(from: isPlaying ? localWait ?? localTime : sound.from)
        guard let (about, bytes) = await piece(fresh.next(song.id)) else {
            isDirect[song.id] = way
            return nil
        }
        fresh.add(about, bytes)
        return (fresh, about.song)
    }

    private func wanted() -> (WatchItem, WatchSound)? {
        if let awaited {
            guard !isOnWatch(awaited) else { return nil }
            return (awaited, sound(of: awaited, at: awaitedPosition))
        }
        guard isLocal, localQueue.indices.contains(localIndex) else {
            sounds = [:]
            return nil
        }
        let song = localQueue[localIndex]
        let next = localQueue.dropFirst(localIndex + 1).prefix(Self.ahead)
        let near = Set([song.id] + next.map(\.id))
        sounds = sounds.filter { near.contains($0.key) }
        let current = isOnWatch(song) ? nil : sound(of: song, at: localWait ?? localTime)
        if let current, !current.hasEnd { return (song, current) }
        if let next = next.first(where: { !isOnWatch($0) }) { return (next, sound(of: next, at: 0)) }
        return current.map { (song, $0) }
    }

    /// What has come of a song, begun again when the phone was moved to another part of it.
    private func sound(of song: WatchItem, at position: TimeInterval) -> WatchSound {
        if let sound = sounds[song.id], sound.isNear(position) { return sound }
        let sound = WatchSound(from: position)
        sounds[song.id] = sound
        return sound
    }

    private func piece(_ ask: WatchPiece) async -> (WatchPiece.Answer, Data)? {
        if ask.offset == nil { isDirect[ask.songId] = isAlone }
        if isDirect[ask.songId] == true { return await WatchRelay.shared.piece(ask) }
        guard WCSession.default.activationState == .activated,
              let data = try? JSONEncoder().encode(WatchRequest.piece(ask)) else { return nil }
        return await withCheckedContinuation { continuation in
            WCSession.default.sendMessage([WatchLinkKey.request: data], replyHandler: { reply in
                guard let about = (reply[WatchLinkKey.reply] as? Data)
                    .flatMap({ try? JSONDecoder().decode(WatchPiece.Answer.self, from: $0) }),
                    let bytes = reply[WatchLinkKey.sound] as? Data else { return continuation.resume(returning: nil) }
                continuation.resume(returning: (about, bytes))
            }, errorHandler: { error in
                log.error("No piece from the phone: \(error.localizedDescription)")
                continuation.resume(returning: nil)
            })
        }
    }

    /// A message needs the phone in reach and this app awake. Asked the other way, the whole
    /// file comes by itself, later; meanwhile a song that's here plays instead of silence.
    private func missed(_ song: WatchItem, _ misses: Int) async {
        if misses == 3, let data = try? JSONEncoder().encode(WatchCommand.sendToWatch(song, has: [], sheets: [])) {
            WCSession.default.transferUserInfo([WatchLinkKey.command: data])
        }
        if misses == 5, localWait != nil, localPlays,
           let here = localQueue.indices.first(where: { $0 > localIndex && isOnWatch(localQueue[$0]) }) {
            playLocal(at: here)
        }
        try? await Task.sleep(for: .seconds(misses < 3 ? 1 : min(misses, 10)))
    }

    // MARK: - Keeping

    private func keepWhole(_ song: WatchItem, _ listed: WatchItem) {
        // The queue came with titles alone; the phone names the cover too.
        for at in localQueue.indices where localQueue[at].id == song.id && localQueue[at].coverArt == nil {
            localQueue[at] = listed
        }
        guard let sound = sounds[song.id], sound.isWhole, !sound.tail.isEmpty else { return }
        let name = "\(song.id).\(sound.ext)"
        do {
            try FileManager.default.createDirectory(at: Self.offlineFolder, withIntermediateDirectories: true)
            try (sound.head + sound.tail).write(to: Self.offlineFolder.appendingPathComponent(name))
            offlineFiles[song.id] = name
            // The one playing plays on from its part; the file is for next time.
            if localQueue[safe: localIndex]?.id != song.id || localEnd < .infinity { sounds[song.id] = nil }
            noteHeard()
        } catch {
            log.error("Song not kept: \(error.localizedDescription)")
            sounds[song.id] = nil
        }
    }

    /// The song playing joins the last ones heard here, once its file is.
    func noteHeard() {
        guard isLocal, let song = localQueue[safe: localIndex], isOnWatch(song) else { return }
        let before = offline.first { $0.item.id == Self.heardId }?.songs.filter { $0.id != song.id } ?? []
        let songs = Array(([song] + before).prefix(Self.heardLimit))
        let item = WatchItem(kind: .playlist, id: Self.heardId, title: String(localized: "Recently Played"),
                             subtitle: String(localized: "\(songs.count) songs"), coverArt: song.coverArt)
        offline.removeAll { $0.item.id == Self.heardId }
        offline.append(WatchOffline.Collection(item: item, songs: songs))
        saveCovers(for: [song])
        prune()
    }

    /// The last songs heard are the watch's own list: the phone knows nothing of it.
    func isHeard(_ item: WatchItem) -> Bool { item.id == Self.heardId }

    // MARK: - Playing what's here

    private nonisolated static let parts = FileManager.default.temporaryDirectory
        .appendingPathComponent("Parts", isDirectory: true)

    /// Starts the song waited for, or lets the file playing be followed by a longer one.
    func playWhatCame() async {
        let turn = localTurn
        guard let player = localPlayer, let song = localQueue[safe: localIndex], startingTurn != turn,
              localWait != nil || (localEnd < .infinity && !isLeaving) else { return }
        startingTurn = turn
        defer { if startingTurn == turn { startingTurn = nil } }

        let url: URL
        var (offset, end) = (0.0, TimeInterval.infinity)
        if let name = offlineFiles[song.id] {
            url = Self.offlineFolder.appendingPathComponent(name)
        } else {
            guard let sound = sounds[song.id], !sound.tail.isEmpty else { return }
            if let localWait {
                guard sound.plays(from: localWait) else { return }
            } else {
                guard sound.hasEnd || (sound.end > localEnd + 1 && localEnd - localTime < Self.short) else { return }
            }
            offset = sound.start
            // Short of the last bytes, so that what follows takes over in the middle of sound.
            if !sound.hasEnd { end = sound.end - 0.2 }
            if localDuration == 0 { localDuration = sound.duration }
            url = Self.parts.appendingPathComponent("\(UUID().uuidString).\(sound.ext)")
            let tail = sound.tail
            do {
                try await Task.detached {
                    try FileManager.default.createDirectory(at: Self.parts, withIntermediateDirectories: true)
                    try tail.write(to: url)
                }.value
            } catch {
                log.error("Part not written: \(error.localizedDescription)")
                return
            }
        }
        // To the frame: what's here of a song says nothing of its length.
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let item = AVPlayerItem(asset: asset)
        // Set before it plays: a playing item given an end stumbles.
        if end < .infinity { item.forwardPlaybackEndTime = Self.time(end - offset) }
        if localWait == nil {
            await follow(with: item, offset: offset, end: end, turn: turn)
        } else {
            player.replaceCurrentItem(with: item)
            await Self.ready(item)
            guard localTurn == turn, let position = localWait else { return }
            if position > offset {
                await player.seek(to: Self.time(position - offset), toleranceBefore: .zero, toleranceAfter: .zero)
            }
            guard localTurn == turn else { return }
            (localWait, localOffset, localEnd) = (nil, offset, end)
            if localPlays { player.play() }
            publishLocal()
        }
        guard offset == 0, end == .infinity, let length = try? await asset.load(.duration).seconds,
              localTurn == turn, length.isFinite else { return }
        localDuration = length
        publishLocal()
    }

    /// A second player takes up the sound at the very instant the first leaves it, both set
    /// on the watch's own clock: one player going from file to file is silent a tenth of a second.
    private func follow(with item: AVPlayerItem, offset: TimeInterval, end: TimeInterval, turn: Int) async {
        let next = AVPlayer(playerItem: item)
        next.automaticallyWaitsToMinimizeStalling = false
        await Self.ready(item)
        guard item.status == .readyToPlay, localTurn == turn, localWait == nil, let player = localPlayer,
              let timebase = player.currentItem?.timebase else { return }
        var left = 0.0
        if player.rate == 0 {
            await next.seek(to: Self.time(localTime - offset), toleranceBefore: .zero, toleranceAfter: .zero)
            guard localTurn == turn, player.rate == 0 else { return }
        } else {
            let clock = CMClockGetHostTimeClock()
            let instant = CMSyncConvertTime(Self.time(localEnd - localOffset), from: timebase, to: clock)
            await next.seek(to: Self.time(localEnd - offset), toleranceBefore: .zero, toleranceAfter: .zero)
            // Too late for this one: it runs out, and the next starts from there.
            left = (instant - CMClockGetTime(clock)).seconds
            guard localTurn == turn, player.rate != 0, left > 0.1 else { return }
            next.setRate(1, time: Self.time(localEnd - offset), atHostTime: instant)
        }
        (leaving, leavingOffset) = (player, localOffset)
        (localPlayer, localOffset, localEnd) = (next, offset, end)
        // More may have come by the time it has taken over.
        Task {
            try? await Task.sleep(for: .seconds(left + 0.2))
            await playWhatCame()
        }
    }

    private static func ready(_ item: AVPlayerItem) async {
        for _ in 0..<100 where item.status == .unknown { try? await Task.sleep(for: .milliseconds(30)) }
    }

    private static func time(_ seconds: TimeInterval) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 1_000_000)
    }

    static func clearParts() { try? FileManager.default.removeItem(at: parts) }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
