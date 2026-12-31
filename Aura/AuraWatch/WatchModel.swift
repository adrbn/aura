import AVFoundation
import OSLog
import SwiftUI
import UIKit
import WatchConnectivity

private let log = Logger(subsystem: "com.adrbn.aura.watchkitapp", category: "link")

/// The watch's view of the player on the iPhone, and the way back to it.
///
/// Taps answer at once — the play button flips, the heart pulses — and the phone's next
/// snapshot confirms or corrects them, the same round-trip the phone's own heart makes.
@MainActor
@Observable
final class WatchModel: NSObject {
    // Set here from the phone's snapshots, and in WatchOffline from the watch's own player.
    var state: WatchNowPlaying? { didSet { keepFace(state, artwork) } }
    var artwork: UIImage? { didSet { keepFace(state, artwork) } }
    private(set) var isReachable = false
    /// The phone's server, for when the phone itself isn't in reach.
    private(set) var server = WatchServer.load()
    var isAlone: Bool { !isReachable && server != nil }
    var tone = WatchTone()
    /// Which way the last song change went: 1 forward, -1 back. A new song slides in from
    /// that side, as it does on the phone.
    var songDirection = 1
    private var pendingDirection = 1

    /// The pages pushed over Now Playing. Emptied when something starts playing from the
    /// library, so the song is what the watch comes back to.
    var path: [WatchRoute] = []
    /// A finger is going sideways over the page: a row it lifts from isn't tapped. A row runs
    /// edge to edge, so swiping back used to end on the one it started on and open it.
    @ObservationIgnored var isSwiping = false

    // The library, as last heard from the phone: kept so a page opened again shows at once
    // while it's asked again.
    private(set) var shelf: WatchShelf?
    private(set) var listings: [WatchItem: WatchListing] = [:]
    private(set) var searches: [String: WatchSearchResults] = [:]
    var covers: [String: UIImage] = [:]
    private var coversAsked: Set<String> = []
    private var coverBatch: [String] = []
    private var isCoverBatchScheduled = false

    // Songs kept on the watch, and its own player for them (WatchOffline).
    var offline: [WatchOffline.Collection] = []
    var offlineFiles: [String: String] = [:]
    /// The song asked to play on the watch while it's still on its way from the phone.
    var awaited: WatchItem? { didSet { awaitedSince = Date() } }
    @ObservationIgnored private(set) var awaitedSince = Date.distantPast
    /// What was asked for by hand and isn't all here yet: said when it is.
    var coming: [WatchItem] = []
    /// Said for a moment over whatever page is open.
    var notice: LocalizedStringKey?
    /// The song the watch couldn't start, and why.
    var failedSong: String?
    var failure = ""
    @ObservationIgnored var localPlayer: AVPlayer?
    /// What the phone was last told this watch plays.
    @ObservationIgnored var told: WatchNowPlaying?
    @ObservationIgnored var localObservers: [any NSObjectProtocol] = []
    @ObservationIgnored var localQueue: [WatchItem] = []
    @ObservationIgnored var localSource: WatchItem?
    @ObservationIgnored var localIndex = 0
    @ObservationIgnored var localDuration: TimeInterval = 0
    @ObservationIgnored var localStarted: Date?
    // What plays before its file is whole (WatchStream).
    @ObservationIgnored var sounds: [String: WatchSound] = [:]
    @ObservationIgnored var isFetching = false
    /// Whether each song being fetched comes from the server itself, or through the phone.
    @ObservationIgnored var isDirect: [String: Bool] = [:]
    @ObservationIgnored private var isShelfPartial = false
    /// Whether the system lets the watch play, and where: asked when the watch is chosen.
    @ObservationIgnored var hasAudio = false
    /// The second of the song the file playing begins at, and the one it goes up to.
    @ObservationIgnored var localOffset: TimeInterval = 0
    @ObservationIgnored var localEnd: TimeInterval = .infinity
    /// Where the song starts once enough of it is here; nil when it has.
    @ObservationIgnored var localWait: TimeInterval?
    @ObservationIgnored var localPlays = true
    /// Told apart from the song, or the part of it, asked for before.
    @ObservationIgnored var localTurn = 0
    @ObservationIgnored var startingTurn: Int?
    /// Plays its last second as `localPlayer` takes over.
    @ObservationIgnored var leaving: AVPlayer?
    @ObservationIgnored var leavingOffset: TimeInterval = 0
    /// The cover and the words of the song playing here.
    @ObservationIgnored var localSheet: WatchOffline.Sheet?
    @ObservationIgnored var localCover: UIImage?
    @ObservationIgnored private var keptRefreshed = false

    var accent: Color {
        let rgb = state?.accent ?? [1, 1, 1]
        guard rgb.count == 3 else { return .white }
        return Color(red: rgb[0], green: rgb[1], blue: rgb[2])
    }

    /// Words and symbols laid on the accent: black once it's too pale for white, as it is
    /// until the phone has sent its own.
    var accentInk: Color { WatchNowPlaying.isPale(state?.accent ?? [1, 1, 1]) ? .black : .white }

    func start() {
        guard WCSession.isSupported(), WCSession.default.delegate == nil else { return }
        loadOffline()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Woken in the background with something from the phone: stays up until it's read.
    func receive() async {
        start()
        for _ in 0..<50 where WCSession.default.activationState != .activated || WCSession.default.hasContentPending {
            try? await Task.sleep(for: .milliseconds(200))
        }
        try? await Task.sleep(for: .milliseconds(300))
    }

    /// The watch face follows what plays here, redrawn only when it would look different.
    fileprivate func keepFace(_ state: WatchNowPlaying?, _ artwork: UIImage?) {
        let shown = WatchFace.current
        guard let state, let songId = state.songId else {
            if shown != nil { WatchFace.save(nil) }
            return
        }
        // Sent by two roads, an older word can come in last.
        if let shown, state.positionDate < shown.at { return }
        let rate = max(state.rate ?? 1, 0.1)
        let start = state.positionDate.addingTimeInterval(-state.position / rate)
        var face = WatchFace(songId: songId, title: state.title, artist: state.artist, isPlaying: state.isPlaying,
                             start: start, end: start.addingTimeInterval(state.duration / rate), at: state.positionDate)
        // The cover comes a moment after its song.
        if artwork == nil, let shown, shown.songId == songId { face.cover = shown.cover }
        if let artwork { face.cover = shown?.songId == songId && shown?.cover != nil ? shown?.cover : artwork.faceCover }
        if let shown, shown.looksLike(face) { return }
        WatchFace.save(face)
    }

    func send(_ command: WatchCommand) {
        if handleLocal(command) { return }
        sendToPhone(command)
    }

    func sendToPhone(_ command: WatchCommand) {
        if case .previous = command { pendingDirection = -1 }
        anticipate(command)
        guard let data = try? JSONEncoder().encode(command) else { return }
        WCSession.default.sendMessage([WatchLinkKey.command: data], replyHandler: nil) { error in
            log.error("Command not sent: \(error.localizedDescription)")
            guard case .sendToWatch(let item, _, _) = command else { return }
            let reason = error.localizedDescription
            Task { @MainActor in self.gaveUp(on: item.id, reason) }
        }
    }

    /// Plays from the library and goes back to Now Playing to watch it start.
    func play(_ item: WatchItem, index: Int = 0, shuffled: Bool = false) {
        send(.playItem(item, index: index, shuffled: shuffled))
        path = []
    }

    private static let playlistOrder = "playlist_order"

    /// False when neither the phone nor the server could be reached or answered.
    @discardableResult
    func loadShelf() async -> Bool {
        let alone = isAlone
        guard let shelf: WatchShelf = await ask(.shelf) else { return false }
        self.shelf = shelf
        isShelfPartial = alone
        guard !alone else { return true }
        UserDefaults.standard.set(shelf.playlists.map(\.id), forKey: Self.playlistOrder)
        if !keptRefreshed {
            keptRefreshed = true
            Task { await refreshKept() }
        }
        return true
    }

    @discardableResult
    func open(_ item: WatchItem) async -> Bool {
        guard let listing: WatchListing = await ask(.open(item)) else { return false }
        listings[item] = listing
        return true
    }

    @discardableResult
    func search(_ query: String) async -> Bool {
        guard let results: WatchSearchResults = await ask(.search(query)) else { return false }
        searches[query] = results
        return true
    }

    /// Asks for a cover until it's here, less and less often: the phone may be out of reach, or
    /// its server be.
    func loadCover(_ id: String) async {
        var wait = 4
        while covers[id] == nil, !Task.isCancelled {
            wantCover(id)
            try? await Task.sleep(for: .seconds(wait))
            wait = min(wait * 2, 60)
        }
    }

    /// Asks for a cover once, gathered with the others asked for in the same moment.
    private func wantCover(_ id: String) {
        guard covers[id] == nil, coversAsked.insert(id).inserted else { return }
        coverBatch.append(id)
        guard !isCoverBatchScheduled else { return }
        isCoverBatchScheduled = true
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            isCoverBatchScheduled = false
            while !coverBatch.isEmpty {
                // A mix's cover comes twice as large, so half as many fill a message.
                let mixes = coverBatch[0].hasPrefix("mix-")
                let ids = Array(coverBatch.filter { $0.hasPrefix("mix-") == mixes }
                    .prefix(mixes ? Self.coversPerMessage / 2 : Self.coversPerMessage))
                coverBatch.removeAll { ids.contains($0) }
                await fetchCovers(ids)
            }
        }
    }

    private static let coversPerMessage = 6

    private func fetchCovers(_ ids: [String]) async {
        if isAlone, let server { return found(await server.covers(ids), of: ids) }
        guard let data = try? JSONEncoder().encode(WatchRequest.covers(ids)),
              WCSession.default.activationState == .activated, WCSession.default.isReachable else {
            coversAsked.subtract(ids)
            return
        }
        let found: [String: Data] = await withCheckedContinuation { continuation in
            WCSession.default.sendMessage([WatchLinkKey.request: data], replyHandler: { reply in
                continuation.resume(returning: reply[WatchLinkKey.covers] as? [String: Data] ?? [:])
            }, errorHandler: { error in
                log.error("Covers not loaded: \(error.localizedDescription)")
                continuation.resume(returning: [:])
            })
        }
        self.found(found, of: ids)
    }

    private func found(_ found: [String: Data], of ids: [String]) {
        for (id, data) in found { covers[id] = UIImage(data: data) }
        coversAsked.subtract(ids.filter { found[$0] == nil })
        if artwork == nil { artwork = state?.artworkId.flatMap { covers[$0] } }
        // Those of a collection kept before they came: shown away from the phone too.
        saveCovers(for: offline.flatMap { [$0.item] + $0.songs }.filter { $0.coverArt.map { found[$0] != nil } ?? false })
    }

    func ask<Answer: Decodable & Sendable>(_ request: WatchRequest) async -> Answer? {
        if isAlone, let server {
            switch request {
            case .shelf:
                let order = UserDefaults.standard.stringArray(forKey: Self.playlistOrder) ?? []
                return await server.shelf(order: order) as? Answer
            case .open(let item): return await server.listing(of: item) as? Answer
            case .search(let query): return await server.search(query) as? Answer
            case .covers, .devices, .piece: return nil
            }
        }
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable,
              let data = try? JSONEncoder().encode(request) else { return nil }
        return await withCheckedContinuation { continuation in
            WCSession.default.sendMessage([WatchLinkKey.request: data], replyHandler: { reply in
                let answer = (reply[WatchLinkKey.reply] as? Data)
                    .flatMap { try? JSONDecoder().decode(Answer.self, from: $0) }
                continuation.resume(returning: answer)
            }, errorHandler: { error in
                log.error("No answer from the phone: \(error.localizedDescription)")
                continuation.resume(returning: nil)
            })
        }
    }

    /// Asks the phone where it's at — on opening, and whenever it comes back in reach.
    func refresh() {
        tellPhone()
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable else { return }
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        WCSession.default.sendMessage([WatchLinkKey.hello: build], replyHandler: { reply in
            let box = UncheckedMessage(content: reply)
            Task { @MainActor in self.apply(box.content) }
        }, errorHandler: { error in
            log.error("No answer from the phone: \(error.localizedDescription)")
        })
    }

    private func anticipate(_ command: WatchCommand) {
        guard var state else { return }
        switch command {
        case .playPause:
            state.position = state.elapsed(at: Date())
            state.positionDate = Date()
            state.isPlaying.toggle()
        case .favorite:
            state.isFavorite.toggle()
        case .seek(let time):
            state.position = time
            state.positionDate = Date()
        case .shuffle:
            state.shuffled?.toggle()
        case .nextRepeat:
            state.repeats = switch state.repeats { case "off": "all"; case "all": "one"; default: "off" }
        case .sleep(let sleep):
            state.sleepEnds = nil
            state.sleepAtSongEnd = sleep == .endOfSong
            if case .minutes(let minutes) = sleep { state.sleepEnds = Date().addingTimeInterval(Double(minutes) * 60) }
        default:
            return
        }
        self.state = state
    }

    fileprivate func apply(_ message: [String: Any]) {
        if let data = message[WatchLinkKey.server] as? Data {
            WatchServer.save(data)
            server = try? JSONDecoder().decode(WatchServer.self, from: data)
        }
        if let songId = message[WatchLinkKey.unsent] as? String {
            gaveUp(on: songId, message[WatchLinkKey.reason] as? String ?? "")
        }
        let said = (message[WatchLinkKey.state] as? Data)
            .flatMap { try? JSONDecoder().decode(WatchNowPlaying.self, from: $0) }
        if let said { giveWay(to: said) }
        // The watch's own player is what Now Playing shows while it plays.
        guard !isLocal else { return }
        if let state = said {
            if state.artworkId != self.state?.artworkId {
                // The list's small one until the phone sends its own.
                artwork = state.artworkId.flatMap { covers[$0] }
                tone = WatchTone()
            }
            if state.songId != self.state?.songId {
                songDirection = pendingDirection
                pendingDirection = 1
            }
            self.state = state
        }
        if let data = message[WatchLinkKey.artwork] as? Data { artwork = UIImage(data: data) }
        if let data = message[WatchLinkKey.tone] as? Data,
           let tone = try? JSONDecoder().decode(WatchTone.self, from: data) {
            self.tone = tone
        }
    }

    fileprivate func giveWay(to phone: WatchNowPlaying) {
        if isLocal, state?.givesWay(to: phone) == true { stopLocal() }
    }

    fileprivate func setReachable(_ reachable: Bool) {
        isReachable = reachable
        if reachable { refresh() }
        // The server's has no mixes: the phone's takes its place.
        if reachable, isShelfPartial { Task { await loadShelf() } }
    }
}

extension WatchModel: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState,
                             error: Error?) {
        let context = session.receivedApplicationContext
        let reachable = session.isReachable
        let box = UncheckedMessage(content: context)
        Task { @MainActor in
            self.apply(box.content)
            self.setReachable(reachable)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in self.setReachable(reachable) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        let box = UncheckedMessage(content: context)
        Task { @MainActor in self.apply(box.content) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if obeys(message) { return }
        let box = UncheckedMessage(content: message)
        Task { @MainActor in self.apply(box.content) }
    }

    /// The song for the watch face, sent by the phone while this app sleeps.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        if obeys(userInfo) { return }
        guard let data = userInfo[WatchLinkKey.state] as? Data,
              let state = try? JSONDecoder().decode(WatchNowPlaying.self, from: data) else { return }
        let artwork = (userInfo[WatchLinkKey.artwork] as? Data).flatMap { UIImage(data: $0) }
        Task { @MainActor in
            self.giveWay(to: state)
            if !self.isLocal { self.keepFace(state, artwork) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let kept = WatchModel.store(file) else { return }
        Task { @MainActor in self.arrived(songId: kept.songId, name: kept.name) }
    }
}

private extension UIImage {
    /// Small enough for a widget, which has little memory to draw with.
    var faceCover: Data? {
        let side: CGFloat = 112
        UIGraphicsBeginImageContextWithOptions(CGSize(width: side, height: side), true, 1)
        defer { UIGraphicsEndImageContext() }
        draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        return UIGraphicsGetImageFromCurrentImageContext()?.jpegData(compressionQuality: 0.7)
    }
}

/// A WatchConnectivity dictionary, carried to the main actor. It holds only property-list
/// values, which nothing else keeps a reference to.
private struct UncheckedMessage: @unchecked Sendable {
    let content: [String: Any]
}
