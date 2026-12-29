import Foundation
import SwiftUI
import MultipeerConnectivity
import CryptoKit
import AVFoundation
#if canImport(UIKit)
import UIKit
#endif
#if os(iOS)
import MediaPlayer
#endif

/// Aura playing on another Aura on the same Wi-Fi: the iPhone on the Mac, the Mac on the
/// iPhone, either on an iPad. Every Aura announces itself and looks for the others. The one
/// in control mirrors the other in its own player (what plays, the queue, the moment) and
/// sends it every play, pause, skip, seek, queue edit and volume change. A device only lets
/// in one signed into the same server account as itself.
@MainActor @Observable
final class RemoteLink: NSObject {
    static let shared = RemoteLink()
    private static let service = "aura-remote"

    enum Command: Codable {
        case play, pause, playPause, next, previous, seek(Double), shuffle, cycleRepeat, volume(Double)
        case playSong(Song, queue: [Song]?, index: Int, source: PlaybackSource, at: Double)
        case setQueue(Queue)
        case removeFromQueue(Int)
        case pitch(Int)
        /// Nonstop moves over as Nonstop, not as a plain queue that stops at its end.
        case nonstop(queue: [Song], index: Int, at: Double)
        case dislikeNonstop
        /// The controller's accent, so both ends show the same colour.
        case accent(red: Double, green: Double, blue: Double)
        /// An Apple TV's lyrics, shown beside the cover or hidden for a quieter screen.
        case lyrics(Bool)
    }

    struct State: Codable {
        var song: Song?
        var isPlaying = false
        var currentTime: Double = 0
        var duration: Double = 0
        var isShuffled = false
        var repeatMode: RepeatMode = .off
        var volume: Double = 1
        /// Optional so a device from before it still reads the state.
        var pitch: Int?
        /// What plays there, so the controller shows Nonstop as Nonstop. Optional for older devices.
        var source: PlaybackSource?
        /// Sent only when it changed since the last state: a queue can be hundreds of songs.
        var queue: Queue?
        /// Sent by an Apple TV only: whether its lyrics show.
        var lyrics: Bool?
        /// The playing device's lyrics correction: it is tuned for that device's own output
        /// (AirPods on the iPhone), which is what the controller hears. Optional for older devices.
        var lyricsOffset: Double?
    }

    struct Queue: Codable {
        var songs: [Song]
        var upNext: [Song]
        var index: Int
    }

    private enum Message: Codable { case command(Command), state(State) }

    struct Device: Hashable {
        let peer: MCPeerID
        let kind: String
        /// The title it plays right now, nil while it's paused or idle; its artist and cover.
        var playing: String? = nil
        var artist: String? = nil
        var cover: String? = nil
        /// An iPhone that is itself the remote of its watch: the music comes from there.
        var isOnWatch = false
        /// What the music comes out of, for the card that says so.
        var player: (name: String, symbol: String) {
            isOnWatch ? ("Apple Watch", RemoteLink.symbol(for: "watch")) : (name, symbol)
        }
        var name: String { peer.displayName }
        var symbol: String { RemoteLink.symbol(for: kind) }
        static func == (a: Device, b: Device) -> Bool { a.peer == b.peer }
        func hash(into hasher: inout Hasher) { hasher.combine(peer) }
    }

    /// The other Auras in reach.
    var devices: [Device] = []
    /// The one this device plays on.
    private(set) var connected: Device?
    /// Playing on the watch, which this iPhone is then the remote of. Not a link of this
    /// device's own: it can still be found, and controlled, by the others.
    var isOnWatch: Bool { connected?.kind == "watch" }
    private var isLinked: Bool { connected != nil && !isOnWatch }
    /// The ones playing on this device.
    private(set) var controllers: [MCPeerID] = []
    /// The band's colour: the controller's accent, on both ends.
    private(set) var accent: Color?
    /// The connected Apple TV's lyrics switch, nil when no TV is played on.
    private(set) var tvLyrics: Bool?
    static let tvLyricsKey = "tv_show_lyrics"

    #if os(macOS)
    static let kind = "mac"
    private let peer = MCPeerID(displayName: Host.current().localizedName ?? "Mac")
    #else
    static let kind = switch UIDevice.current.userInterfaceIdiom { case .pad: "ipad"; case .tv: "tv"; default: "iphone" }
    private let peer = MCPeerID(displayName: UIDevice.current.name)
    #endif
    nonisolated static func symbol(for kind: String) -> String {
        switch kind { case "mac": "macbook"; case "ipad": "ipad"; case "tv": "appletv"; case "watch": "applewatch"; default: "iphone" }
    }

    /// Where this device plays on another.
    @ObservationIgnored private lazy var outgoing = makeSession()
    /// Where others play on this device.
    @ObservationIgnored private lazy var incoming = makeSession()
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var ticker: Timer?
    private var volumeWatch: NSKeyValueObservation?
    private var invited: MCPeerID?
    /// What this device was on before it took control of another, given back after.
    private var local = (song: Song?.none, queue: Queue(songs: [], upNext: [], index: 0), volume: 1.0,
                         source: PlaybackSource.unknown, radio: false, radioName: "", duration: 0.0)
    /// The queue as last sent, to send it again only once it changes.
    private var sentQueue: [String]?
    var bringing = true
    #if os(iOS)
    /// What the watch last said it plays by itself, and this phone's own songs for it.
    @ObservationIgnored var watch: WatchNowPlaying?
    @ObservationIgnored var watchSongs: [Song] = []
    @ObservationIgnored var lastWatchWord = Date.distantPast
    /// What the watch was asked to play, until it answers.
    @ObservationIgnored var unanswered: (command: Command, at: Date)?
    #endif
    private var lastShown: (id: String?, playing: Bool, time: Double) = (nil, false, 0)
    /// What the announcement last said this device plays, to announce again once it changes.
    private var announced: String?

    private func makeSession() -> MCSession {
        let session = MCSession(peer: peer, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self
        return session
    }

    /// The server account, hashed: the one thing two devices must share to pair.
    private var accountKey: Data? {
        guard let server = ServerManager.shared.currentServer else { return nil }
        return Data(SHA256.hash(data: Data("\(server.url)|\(server.username)".utf8)))
    }

    /// A few bytes of that key in the announcement, so a device signed into another account,
    /// which could never pair and whose covers this server doesn't have, isn't offered at all.
    private var accountTag: String? {
        accountKey.map { $0.prefix(8).map { String(format: "%02x", $0) }.joined() }
    }

    var bandText: (text: String, symbol: String)? {
        if let connected { return (String(localized: "Playing on \(connected.name)"), connected.symbol) }
        if let controller = controllers.first {
            let kind = devices.first { $0.name == controller.displayName }?.kind ?? "iphone"
            return (String(localized: "Controlled from \(controller.displayName)"), Self.symbol(for: kind))
        }
        return nil
    }

    // MARK: Starting

    func start() {
        #if DEBUG
        // A capture run: "Aura is open on your Mac" has no place on a store screenshot.
        if UserDefaults.standard.string(forKey: "shot") != nil { return }
        #endif
        guard advertiser == nil else { return }
        announce()
        let browser = MCNearbyServiceBrowser(peer: peer, serviceType: Self.service)
        browser.delegate = self
        browser.startBrowsingForPeers()
        self.browser = browser
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in RemoteLink.shared.tick() }
        }
        #if os(iOS)
        // The volume buttons, while this iPhone plays on another device, set that one's volume.
        volumeWatch = AVAudioSession.sharedInstance().observe(\.outputVolume) { session, _ in
            let volume = Double(session.outputVolume)
            Task { @MainActor in if RemoteLink.shared.connected != nil { RemoteLink.shared.send(.volume(volume)) } }
        }
        followWatch()
        #endif
    }

    private var ticks = 0

    /// In the background, unlinked: no more advertising and looking for other Auras. Kept up,
    /// the radio search (a fresh browser every six seconds, a tick every second) ran all
    /// night behind the music and emptied the battery. Back in front, `start()` resumes.
    func pauseDiscovery() {
        // The watch's remote only while Aura is open: from the lock screen, a car or Siri,
        // this phone plays its own music.
        if isOnWatch, controllers.isEmpty { letGo() }
        guard advertiser != nil, connected == nil, controllers.isEmpty else { return }
        ticker?.invalidate()
        ticker = nil
        advertiser?.stopAdvertisingPeer()
        advertiser?.delegate = nil
        advertiser = nil
        announced = nil
        browser?.stopBrowsingForPeers()
        browser?.delegate = nil
        if let browser { retire(browser) }
        browser = nil
    }

    private func tick() {
        #if os(iOS)
        followWatch()
        #endif
        broadcast()
        announce()
        // A peer already found isn't reported again when its announcement changes: looking
        // afresh every few seconds is what shows a song started on the other device.
        ticks += 1
        // Each fresh browser finds the others again; one not found for a while has gone.
        // Written only when one has gone: a write, even of the same list, redraws every view
        // that reads it, and once a second that made an open menu in Now Playing blink.
        let gone: (Device) -> Bool = { [connected, lastFound] device in
            device != connected && device.kind != "watch" && Date().timeIntervalSince(lastFound[device.name] ?? .distantPast) > 20
        }
        if devices.contains(where: gone) { devices.removeAll(where: gone) }
        // Never under a pending invitation: the browser that sent it carries it, and
        // replacing it left a tapped device connecting for up to the 15 s timeout.
        // Only with another Aura around: a new one is found by the running browser anyway,
        // and each swap risks CFNetwork's teardown race (crash reports from 1.10 and 1.11,
        // _BrowserCancel and _SocketCallBack), so a lone phone never swaps at all.
        if ticks % 10 == 0, devices.contains(where: { $0.kind != "watch" }), !isLinked, controllers.isEmpty, invited == nil, let old = browser {
            // A fresh browser rather than the same one stopped and started: restarting one
            // crashed in CFNetwork, cancelling a search still being torn down.
            old.stopBrowsingForPeers()
            old.delegate = nil
            retire(old)
            let browser = MCNearbyServiceBrowser(peer: peer, serviceType: Self.service)
            browser.delegate = self
            browser.startBrowsingForPeers()
            self.browser = browser
        }
    }

    private var lastFound: [String: Date] = [:]

    /// Kept alive half a minute after being stopped, for the network to finish with it: freed
    /// sooner, its cancel could still land on it.
    private var retired: [NSObject] = []
    private func retire(_ object: NSObject) {
        retired.append(object)
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            self?.retired.removeAll { $0 === object }
        }
    }

    /// Announces this device, with what it plays: the others see it playing without
    /// connecting. An announcement can't change, so a new one replaces it.
    private func announce() {
        let player = AudioPlayer.shared
        // Never while linked: the announcement that let a controller in carries its session,
        // and replacing it dropped the link seconds later.
        guard advertiser == nil || (!isLinked && controllers.isEmpty) else { return }
        let song = player.isPlaying ? player.currentSong : nil
        let said = song.map { isOnWatch ? "watch " + $0.id : $0.id }
        guard advertiser == nil || said != announced else { return }
        announced = said
        if let old = advertiser {
            old.stopAdvertisingPeer()
            old.delegate = nil
            retire(old)
        }
        var info = ["kind": Self.kind]
        info["acct"] = accountTag
        // Kept short: the whole announcement has to fit in a Bonjour record.
        info["playing"] = song.map { String($0.title.prefix(80)) }
        info["artist"] = song?.artist.map { String($0.prefix(60)) }
        info["cover"] = song?.coverArt.map { String($0.prefix(80)) }
        info["on"] = song != nil && isOnWatch ? "watch" : nil
        let advertiser = MCNearbyServiceAdvertiser(peer: peer, discoveryInfo: info, serviceType: Self.service)
        advertiser.delegate = self
        advertiser.startAdvertisingPeer()
        self.advertiser = advertiser
    }

    /// Another Aura playing at the same time as this one, which plays nothing of it.
    var playingElsewhere: Device? {
        guard connected == nil, controllers.isEmpty else { return nil }
        return devices.first { $0.playing != nil }
    }

    // MARK: Played on

    private func broadcast() {
        guard !incoming.connectedPeers.isEmpty else { return }
        let player = AudioPlayer.shared
        var now = State(song: player.currentSong, isPlaying: player.isPlaying,
                        // The player's exact position, not its last 100 ms report.
                        currentTime: player.liveTime, duration: player.duration,
                        isShuffled: player.isShuffled, repeatMode: player.repeatMode, volume: player.volume,
                        pitch: player.pitchSemitones, source: player.playbackSource)
        now.lyricsOffset = AppSettings.shared.lyricsOffset
        if Self.kind == "tv" { now.lyrics = UserDefaults.standard.object(forKey: Self.tvLyricsKey) as? Bool ?? true }
        #if os(iOS)
        now.volume = Double(AVAudioSession.sharedInstance().outputVolume)
        #endif
        let ids = [String(player.queueIndex)] + player.queue.map(\.id) + ["|"] + player.userQueue.map(\.id)
        if ids != sentQueue {
            now.queue = Queue(songs: player.queue, upNext: player.userQueue, index: player.queueIndex)
            sentQueue = ids
        }
        guard let data = try? JSONEncoder().encode(Message.state(now)) else { return }
        try? incoming.send(data, toPeers: incoming.connectedPeers, with: now.queue == nil ? .unreliable : .reliable)
    }

    private func perform(_ command: Command) {
        handOver()
        let player = AudioPlayer.shared
        switch command {
        case .play: player.play()
        case .pause: player.pause()
        case .playPause: player.togglePlayPause()
        case .next: player.next()
        case .previous: player.previous()
        case .seek(let time): player.seek(to: time)
        case .shuffle: player.toggleShuffle()
        case .cycleRepeat: player.cycleRepeat()
        case .volume(let volume):
            #if os(iOS)
            // The iPhone's own volume, the one its buttons set, rather than Aura's fader
            // under it: at a low system volume the Mac's slider topped out quiet.
            Self.setSystemVolume(Float(min(1, max(0, volume))))
            #else
            player.volume = min(1, max(0, volume))
            #endif
        case .playSong(let song, let queue, let index, let source, let time):
            player.playSong(song, fromQueue: queue, startIndex: index, source: source)
            if time > 1 { player.pendingSeekTime = time }
        case .setQueue(let queue):
            player.queue = queue.songs
            player.userQueue = queue.upNext
            player.queueIndex = min(queue.index, max(queue.songs.count - 1, 0))
        case .pitch(let semitones): player.pitchSemitones = semitones
        case .nonstop(let queue, let index, let time):
            player.continueNonstop(queue, at: index)
            if time > 1 { player.pendingSeekTime = time }
        case .dislikeNonstop: player.dislikeNonstopSong()
        case .removeFromQueue(let index):
            if player.queue.indices.contains(index) { player.removeFromQueue(at: index) }
        case .accent(let red, let green, let blue):
            accent = Color(.sRGB, red: red, green: green, blue: blue)
        case .lyrics(let on):
            UserDefaults.standard.set(on, forKey: Self.tvLyricsKey)
        }
        broadcast()
    }

    // MARK: Playing on

    /// `bringing`: what plays here moves over and replaces what plays there. Without it,
    /// this device stops and takes the remote of what the other one already plays.
    func connect(to device: Device, bringing: Bool = true) {
        #if os(iOS)
        CastLink.shared.disconnect()
        #endif
        if connected != nil { playHere() }
        #if os(iOS)
        if device.kind == "watch" { return connectToWatch(bringing: bringing) }
        #endif
        self.bringing = bringing
        invited = device.peer
        browser?.invitePeer(device.peer, to: outgoing, withContext: accountKey, timeout: 15)
    }

    /// Back to this device: what the other one was playing carries on here, from the same
    /// moment, and the other one stops.
    func playHere() {
        guard connected != nil else { return }
        #if os(iOS)
        if isOnWatch, takeBackFromWatch() { return }
        #endif
        let player = AudioPlayer.shared
        let song = player.currentSong, queue = player.queue, index = player.queueIndex
        let time = player.currentTime, wasPlaying = player.isPlaying, source = player.playbackSource
        let radio = player.isRadioMode, radioName = player.radioPlaylistName
        send(.pause)
        // A moment for the pause to arrive before the line drops.
        let session = outgoing
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { session.disconnect() }
        letGo()
        guard wasPlaying, let song else { return }
        // Carries the source over too, or Now Playing loses the line above the cover.
        player.playSong(song, fromQueue: queue, startIndex: index, source: source)
        player.isRadioMode = radio
        player.radioPlaylistName = radioName
        if time > 1 { player.pendingSeekTime = time }
    }

    #if os(iOS)
    /// iOS sets its volume only through the system's own slider, kept here off screen.
    private static let volumeView = MPVolumeView(frame: CGRect(x: -100, y: -100, width: 1, height: 1))

    private static func setSystemVolume(_ volume: Float) {
        guard let slider = volumeView.subviews.lazy.compactMap({ $0 as? UISlider }).first else { return }
        slider.value = volume
    }
    #endif

    func send(_ command: Command) {
        #if os(iOS)
        if isOnWatch { return sendToWatch(command) }
        #endif
        guard let connected, let data = try? JSONEncoder().encode(Message.command(command)) else { return }
        try? outgoing.send(data, toPeers: [connected.peer], with: .reliable)
    }

    func takeControl(of peerID: MCPeerID) {
        let device = devices.first { $0.peer == peerID } ?? Device(peer: peerID, kind: "mac")
        let player = AudioPlayer.shared
        local = (player.currentSong, Queue(songs: player.queue, upNext: player.userQueue, index: player.queueIndex), player.volume,
                 player.playbackSource, player.isRadioMode, player.radioPlaylistName, player.duration)
        let wasNonstop = player.isNonstop
        let wasPlaying = player.isPlaying, time = player.currentTime
        player.pause()
        player.remote = { command in MainActor.assumeIsolated { RemoteLink.shared.send(command) } }
        connected = device
        let tone = Color.appAccent.resolve(in: EnvironmentValues())
        accent = Color.appAccent
        send(.accent(red: Double(tone.red), green: Double(tone.green), blue: Double(tone.blue)))
        // What this device was playing moves over, from the same moment.
        // Paused, it comes over paused, so play there resumes it and not what that device last had.
        if bringing, let song = local.song {
            send(wasNonstop ? .nonstop(queue: local.queue.songs, index: local.queue.index, at: time)
                            : .playSong(song, queue: local.queue.songs, index: local.queue.index, source: local.source, at: time))
            if !wasPlaying { send(.pause) }
        }
    }

    /// Another device plays on this one: this one stops playing on any other, or each
    /// would drive the other. What the new controller plays comes over with its first command.
    private func handOver() {
        guard isLinked else { return }
        outgoing.disconnect()
        letGo()
    }

    func letGo() {
        guard connected != nil else { return }
        connected = nil
        tvLyrics = nil
        if controllers.isEmpty { accent = nil }
        let player = AudioPlayer.shared
        player.remote = nil
        player.remoteAnchor = nil
        player.remoteLyricsOffset = nil
        player.isMirroring = true
        player.isPlaying = false
        player.currentSong = local.song
        // Where its own song was left, asked of the player that still holds it.
        player.currentTime = 0
        player.currentTime = player.liveTime
        player.duration = local.duration
        player.queue = local.queue.songs
        player.userQueue = local.queue.upNext
        player.queueIndex = local.queue.index
        player.volume = local.volume
        player.playbackSource = local.source
        player.isRadioMode = local.radio
        player.radioPlaylistName = local.radioName
        player.isMirroring = false
        if let song = local.song { player.loadLyrics(for: song) }
        player.updateNowPlayingInfo()
    }

    func mirror(_ state: State) {
        let player = AudioPlayer.shared
        player.isMirroring = true
        defer { player.isMirroring = false }
        if let song = state.song, song.id != player.currentSong?.id {
            player.currentSong = song
            player.loadLyrics(for: song)
        }
        // A report arrives a little late, so the clock it sets runs behind: moved forward as
        // soon as a report is ahead of it, back only when it has clearly run past one, so the
        // word highlight never steps back by the network's delay.
        let running = player.remoteAnchor.map { $0.time + (player.isPlaying ? Date().timeIntervalSince($0.at) : 0) }
        let drift = running.map { state.currentTime - $0 } ?? 0
        if running == nil || drift > 0.05 || drift < -0.4 || state.isPlaying != player.isPlaying || state.song?.id != player.currentSong?.id {
            player.remoteAnchor = (state.currentTime, Date())
        }
        player.isPlaying = state.isPlaying
        player.currentTime = state.currentTime
        player.duration = state.duration
        player.isShuffled = state.isShuffled
        player.repeatMode = state.repeatMode
        player.volume = state.volume
        if let pitch = state.pitch { player.pitchSemitones = pitch }
        player.remoteLyricsOffset = state.lyricsOffset
        tvLyrics = state.lyrics
        if let source = state.source {
            player.playbackSource = source
            if case .radio(let name) = source {
                player.isRadioMode = true
                player.radioPlaylistName = name
            } else {
                player.isRadioMode = false
            }
        }
        if let queue = state.queue {
            player.queue = queue.songs
            player.userQueue = queue.upNext
            player.queueIndex = queue.index
        }
        // The lock screen and the Dynamic Island show the other device, refreshed when what
        // they show changes, not every second (the elapsed time runs on by itself).
        let expected = lastShown.time + (lastShown.playing ? 1 : 0)
        if lastShown.id != state.song?.id || lastShown.playing != state.isPlaying || abs(state.currentTime - expected) > 2 {
            player.updateNowPlayingInfo()
            player.publishPlaybackState()
        }
        lastShown = (state.song?.id, state.isPlaying, state.currentTime)
    }
}

extension RemoteLink: MCSessionDelegate, MCNearbyServiceAdvertiserDelegate, MCNearbyServiceBrowserDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor in
            if session === incoming {
                controllers = session.connectedPeers
                // One just in gets the whole queue with the next state.
                if state == .connected { sentQueue = nil; handOver() }
                if controllers.isEmpty, connected == nil { accent = nil }
            } else if state == .connected, invited == peerID {
                invited = nil
                takeControl(of: peerID)
            } else if state == .notConnected, invited == peerID {
                // The invitation went nowhere: most often a device that relaunched, still
                // listed under its old identity. Gone from the list, the button stops lying.
                invited = nil
                devices.removeAll { $0.peer == peerID }
            } else if state == .notConnected, let lost = connected, lost.peer == peerID {
                letGo()
                // Dropped rather than handed back: link up again, or the next Space plays here
                // and pulls the AirPods away from the device that was playing.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    MainActor.assumeIsolated {
                        let link = RemoteLink.shared
                        guard link.connected == nil, link.invited == nil,
                              let device = link.devices.first(where: { $0.name == lost.name }) else { return }
                        link.connect(to: device, bringing: false)
                    }
                }
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        Task { @MainActor in
            switch try? JSONDecoder().decode(Message.self, from: data) {
            case .command(let command) where session === incoming: perform(command)
            case .state(let state) where session === outgoing && connected?.peer == peerID: mirror(state)
            default: break
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                                withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        Task { @MainActor in
            let accepted = context != nil && context == accountKey
            invitationHandler(accepted, accepted ? incoming : nil)
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        Task { @MainActor in
            guard peerID != peer else { return }
            // A device that relaunched comes back under a new identity with the same name.
            devices.removeAll { $0.name == peerID.displayName }
            // An older Aura announces no account: kept, the invitation still checks it.
            if let tag = info?["acct"], tag != accountTag { return }
            lastFound[peerID.displayName] = Date()
            devices.append(Device(peer: peerID, kind: info?["kind"] ?? "mac", playing: info?["playing"],
                                  artist: info?["artist"], cover: info?["cover"], isOnWatch: info?["on"] == "watch"))
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        Task { @MainActor in devices.removeAll { $0.peer == peerID } }
    }
}

/// A device in a "Play on" menu. While this one plays, it asks which music goes on: the
/// song playing here, or the one already playing there.
struct RemoteDeviceItem: View {
    let device: RemoteLink.Device

    var body: some View {
        let link = RemoteLink.shared
        if AudioPlayer.shared.isPlaying, link.connected == nil {
            Menu {
                Button("Send This Song") { link.connect(to: device) }
                Button("Control What It Plays") { link.connect(to: device, bringing: false) }
            } label: {
                Label(device.name, systemImage: device.symbol)
            }
        } else {
            Button { link.connect(to: device) } label: {
                Label(device.name, systemImage: link.connected == device ? "checkmark" : device.symbol)
            }
        }
    }
}

/// The band along the bottom while one device plays for another: the same colour, the
/// controlling phone's accent, on both ends.
struct RemoteBand: View {
    let text: String
    let systemImage: String
    var bottomInset: CGFloat = 0

    var body: some View {
        let colour = RemoteLink.shared.accent ?? .accentColor
        let tone = colour.resolve(in: EnvironmentValues())
        // Dark text on a light accent (yellow, green), white on a deep one.
        let light = 0.2126 * tone.red + 0.7152 * tone.green + 0.0722 * tone.blue > 0.55
        Label(text, systemImage: systemImage)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(light ? .black : .white)
            .frame(maxWidth: .infinity)
            // On an Apple TV, its lyrics switch at the band's end.
            .overlay(alignment: .trailing) {
                if let on = RemoteLink.shared.tvLyrics {
                    Button { RemoteLink.shared.send(.lyrics(!on)) } label: {
                        Image(systemName: on ? "quote.bubble.fill" : "quote.bubble")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(light ? .black : .white)
                            .padding(.horizontal, 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Lyrics on TV"))
                }
            }
            .padding(.top, 5)
            // The text sits just above the home indicator, not a whole safe area higher.
            .padding(.bottom, max(5, bottomInset - 14))
            .background(colour)
    }
}

/// Another Aura playing at the same time, the Mac on the phone, the phone on the Mac: what it plays, and a tap to
/// control it from here. Left alone, this device plays its own music beside it.
struct PlayingElsewhereRow: View {
    @Environment(\.appAccentColor) private var accentColor
    @State private var dismissed: String?
    /// On an iPad, the size of the mini player it sits over.
    #if os(iOS)
    private let pad = BottomChrome.isPad
    private var corner: CGFloat { pad ? 28 : BottomChrome.shared.pillRadius }
    #else
    private let pad = false
    private let corner: CGFloat = 22
    #endif

    var body: some View {
        let link = RemoteLink.shared
        // Closed, it stays closed for that device while it plays on, song after song, and
        // comes back once the device has stopped and starts again.
        Group {
        if let device = link.playingElsewhere, let playing = device.playing, dismissed != device.name {
            // The mini player's own shape, over it: a second player, the other device's. Left
            // alone, this device goes on playing its own music.
            HStack(spacing: 12) {
                CoverArtImage(coverArt: device.cover, size: pad ? 60 : 44, cornerRadius: pad ? 8 : 6,
                              placeholderName: playing, placeholderKind: .song)
                VStack(alignment: .leading, spacing: pad ? 3 : 2) {
                    Text(playing)
                        .font((pad ? Font.body : .subheadline).weight(.semibold))
                        .lineLimit(1)
                    Label(device.player.name, systemImage: device.player.symbol)
                        .font((pad ? Font.subheadline : .caption).weight(.semibold))
                        .foregroundStyle(accentColor)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button { link.connect(to: device, bringing: false) } label: {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: pad ? 20 : 15, weight: .semibold))
                        .foregroundStyle(accentColor.onFill)
                        .frame(width: pad ? 48 : 36, height: pad ? 48 : 36)
                        .background(accentColor, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Control")
                Button {
                    withAnimation(.smooth(duration: 0.3)) { dismissed = device.name }
                } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
                        .frame(width: 26, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
            .padding(.leading, pad ? 20 : 16).padding(.trailing, 10)
            .padding(.vertical, pad ? 14 : 12)
            .contentShape(Rectangle())
            .onTapGesture { link.connect(to: device, bringing: false) }
            .auraGlass(in: RoundedRectangle(cornerRadius: corner))
            #if os(iOS)
            .pillFrame()
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            #else
            .frame(width: 340)
            .transition(.move(edge: .trailing).combined(with: .opacity))
            #endif
        }
        }
        .onChange(of: link.playingElsewhere?.name) { _, name in
            if name != dismissed { dismissed = nil }
        }
    }
}
