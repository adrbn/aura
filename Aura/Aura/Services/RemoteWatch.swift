#if os(iOS)
import AVFoundation
import MultipeerConnectivity
import UIKit

/// The Apple Watch playing by itself, as one more device this iPhone is the remote of. It has
/// no Multipeer: what it plays comes through `WatchLink`, and the orders go back that way.
extension RemoteLink {
    static let watchPeer = MCPeerID(displayName: "Apple Watch")
    /// How long the watch has to start what it was asked before this phone plays it instead.
    private static let patience: TimeInterval = 6

    /// The watch says what it plays, or that it plays nothing by itself.
    func watchPlays(_ state: WatchNowPlaying) async {
        // Each word comes by two roads, the slower one maybe after a newer word.
        guard state.positionDate > lastWatchWord else { return }
        lastWatchWord = state.positionDate
        guard state.isLive(at: Date()) else {
            if let unanswered { playInstead(unanswered.command) } else { watchStopped() }
            return
        }
        if state.isPlaying { unanswered = nil }
        watch = state
        if [state.songId] + state.upNext.map(\.songId) != watchSongs.map(\.id) {
            let songs = await LibraryCatalog.songs(on: state)
            guard lastWatchWord == state.positionDate, watch != nil else { return }
            watchSongs = songs
        }
        followWatch()
    }

    /// Every second, and at each word from the watch: the watch among the devices, and this
    /// phone, when it plays nothing itself, as its remote.
    func followWatch() {
        guard let watch else { return }
        if let unanswered, Date().timeIntervalSince(unanswered.at) > Self.patience { return playInstead(unanswered.command) }
        guard unanswered != nil || watch.isLive(at: Date()) else { return watchStopped() }
        guard let song = watchSongs.first, song.id == watch.songId else { return }
        let device = Device(peer: Self.watchPeer, kind: "watch", playing: watch.sounds ? song.title : nil,
                            artist: song.artist, cover: song.coverArt)
        // Written only when it says something new: a write redraws every view that reads it.
        if let old = devices.firstIndex(of: device) {
            if devices[old].playing != device.playing || devices[old].cover != device.cover { devices[old] = device }
        } else {
            devices.append(device)
        }
        if watch.sounds, isFree {
            bringing = false
            takeControl(of: Self.watchPeer)
        }
        guard isOnWatch else { return }
        let player = AudioPlayer.shared
        var state = State(song: song, isPlaying: watch.sounds, currentTime: watch.elapsed(at: Date()),
                          duration: watch.duration, isShuffled: player.isShuffled, repeatMode: player.repeatMode,
                          volume: player.volume,
                          source: watch.source.map(LibraryCatalog.source) ?? .unknown)
        if player.queue.map(\.id) != watchSongs.map(\.id) || player.queueIndex != 0 || !player.userQueue.isEmpty {
            state.queue = Queue(songs: watchSongs, upNext: [], index: 0)
        }
        mirror(state)
    }

    /// Open, silent, and playing nowhere else. Not in a car, where what's asked is for the car.
    private var isFree: Bool {
        connected == nil && controllers.isEmpty && !AudioPlayer.shared.isPlaying && CastLink.shared.connected == nil
            && UIApplication.shared.applicationState != .background
            && !AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .carAudio }
    }

    /// The watch plays nothing any more, or hasn't been heard of for longer than its song.
    func watchStopped() {
        (watch, watchSongs, unanswered) = (nil, [], nil)
        if devices.contains(where: { $0.kind == "watch" }) { devices.removeAll { $0.kind == "watch" } }
        if isOnWatch { letGo() }
    }

    /// What the watch plays carries on here from the same moment, and the watch stops. False
    /// when it plays nothing by itself.
    @discardableResult
    func takeBackFromWatch(playing: Bool? = nil) -> Bool {
        guard let watch, let song = watchSongs.first else { return false }
        let songs = watchSongs, time = watch.elapsed(at: Date())
        WatchLink.shared.tell(.stop)
        watchStopped()
        guard playing ?? watch.isPlaying else { return true }
        let player = AudioPlayer.shared
        player.playSong(song, fromQueue: songs, startIndex: 0, source: watch.source.map(LibraryCatalog.source) ?? .unknown)
        if time > 1 { player.pendingSeekTime = time }
        return true
    }

    /// Chosen in a "Play on" menu while this phone plays something of its own.
    func connectToWatch(bringing: Bool) {
        let player = AudioPlayer.shared
        let song = player.currentSong, rest = player.userQueue + player.queue.dropFirst(player.queueIndex + 1)
        let time = player.currentTime, source = player.playbackSource
        self.bringing = false
        takeControl(of: Self.watchPeer)
        if bringing, let song { start(.playSong(song, queue: [song] + rest, index: 0, source: source, at: time)) }
        followWatch()
    }

    func sendToWatch(_ command: Command) {
        let link = WatchLink.shared
        switch command {
        case .play: link.tell(.play(true))
        case .pause: link.tell(.play(false))
        case .playPause: link.tell(.play(watch?.isPlaying != true))
        case .next: link.tell(.next)
        case .previous: link.tell(.previous)
        case .seek(let time): link.tell(.seek(time))
        case .playSong:
            // Paused, the watch may be back on its charger: what's chosen here plays here.
            if watch?.isPlaying == true { start(command) } else { playInstead(command) }
            return
        case .setQueue(let queue):
            watchReplaces(queue.upNext + queue.songs.dropFirst(queue.index + 1))
            return
        case .removeFromQueue(let index):
            guard index > 0, watchSongs.indices.contains(index) else { return }
            watchReplaces(watchSongs.indices.dropFirst().filter { $0 != index }.map { watchSongs[$0] })
            return
        case .shuffle:
            watchReplaces(watchSongs.dropFirst().shuffled())
            return
        // The watch has no say in the others.
        case .cycleRepeat, .volume, .pitch, .nonstop, .dislikeNonstop, .accent, .lyrics: return
        }
        // Asked to play and silent, this phone will. Asked to pause, silence is the answer.
        switch command {
        case .play: unanswered = (command, Date())
        case .playPause: unanswered = watch?.isPlaying == true ? nil : (command, Date())
        case .pause: unanswered = nil
        default: break
        }
    }

    private func start(_ command: Command) {
        guard case .playSong(let song, let queue, let index, let source, let time) = command else { return }
        let songs = queue.map { Array($0.dropFirst(index)) } ?? [song]
        WatchLink.shared.tell(.start(songs.prefix(WatchOrder.most).map(LibraryCatalog.item),
                                     source: LibraryCatalog.item(source, playing: song), at: time))
        unanswered = (command, Date())
    }

    private func watchReplaces(_ next: [Song]) {
        guard let current = watchSongs.first else { return }
        let next = Array(next.prefix(WatchOrder.most))
        watchSongs = [current] + next
        WatchLink.shared.tell(.upNext(next.map(LibraryCatalog.item), after: current.id))
    }

    /// The watch didn't answer, or is paused: this phone plays what was asked for.
    private func playInstead(_ command: Command) {
        unanswered = nil
        guard case .playSong(let song, let queue, let index, let source, let time) = command else {
            // Already playing, it had nothing new to say.
            if watch?.isPlaying != true { takeBackFromWatch(playing: true) }
            return
        }
        WatchLink.shared.tell(.stop)
        watchStopped()
        let player = AudioPlayer.shared
        player.playSong(song, fromQueue: queue, startIndex: index, source: source)
        if time > 1 { player.pendingSeekTime = time }
    }
}
#endif
