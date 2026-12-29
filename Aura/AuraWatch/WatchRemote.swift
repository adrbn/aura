import Foundation
import WatchConnectivity

/// The iPhone as the remote of what the watch plays by itself: the watch says what it plays
/// each time that changes, and carries out what the phone asks.
extension WatchModel {
    /// By both roads: a message, which wakes a phone in reach, and the context, which waits
    /// for one that isn't.
    func tellPhone(again: Bool = false) {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        var here = WatchNowPlaying()
        if isLocal, let state {
            here = state
            here.lyrics = []
            here.upNext = localNext(WatchOrder.most)
        }
        if !again, let told, told.matches(here), abs(told.elapsed(at: here.positionDate) - here.position) < 1 { return }
        guard let data = try? JSONEncoder().encode(here) else { return }
        told = here
        try? session.updateApplicationContext([WatchLinkKey.here: data])
        if session.isReachable { session.sendMessage([WatchLinkKey.here: data], replyHandler: nil) }
    }

    /// Whether a message was an order from the phone.
    nonisolated func obeys(_ message: [String: Any]) -> Bool {
        guard let data = message[WatchLinkKey.order] as? Data else { return false }
        let sent = message[WatchLinkKey.sent] as? Date ?? .distantPast
        guard let order = try? JSONDecoder().decode(WatchOrder.self, from: data) else { return true }
        Task { @MainActor in self.obey(order, sent: sent) }
        return true
    }

    private func obey(_ order: WatchOrder, sent: Date) {
        // Queued while the watch was out of reach, an order may come long after: too late for
        // anything but silence.
        let isQuieter = order == .stop || order == .play(false)
        if isLocal, Date().timeIntervalSince(sent) < (isQuieter ? 60 : 8) { carryOut(order) }
        tellPhone(again: true)
    }

    private func carryOut(_ order: WatchOrder) {
        switch order {
        case .play(let on): if on != localSounds { _ = handleLocal(.playPause) }
        case .next: _ = handleLocal(.next)
        case .previous: _ = handleLocal(.previous)
        case .seek(let time): _ = handleLocal(.seek(time))
        case .start(let songs, let source, let time):
            if !songs.isEmpty { begin(songs, source: source, from: time) }
        case .upNext(let songs, let current):
            guard localQueue.indices.contains(localIndex), localQueue[localIndex].id == current else { return }
            localQueue = Array(localQueue[...localIndex]) + songs
            publishLocal()
            fetch()
        case .stop: stopLocal()
        }
    }
}
