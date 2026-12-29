import Foundation
import Testing
@testable import Aura

/// The iPhone as the remote of what the watch plays by itself.
@MainActor
@Suite(.serialized)
struct WatchRemoteTests {
    private func state(_ id: String? = "w1", playing: Bool = true, at position: TimeInterval = 12,
                       ago: TimeInterval = 0) -> WatchNowPlaying {
        var state = WatchNowPlaying()
        state.songId = id
        state.title = "Sultans Of Swing"
        state.artist = "Dire Straits"
        state.isPlaying = playing
        state.position = position
        state.positionDate = Date().addingTimeInterval(-ago)
        state.duration = 200
        state.upNext = [.init(songId: "w2", title: "Next", artist: "Someone", slot: 1, isQueued: false)]
        return state
    }

    @Test func aWordFromTheWatchHoldsUntilItsSongIsOver() {
        #expect(state().isLive(at: Date()))
        #expect(state(ago: 240).isLive(at: Date()))
        #expect(!state(ago: 260).isLive(at: Date()))
        #expect(state(playing: false, ago: 100).isLive(at: Date()))
        #expect(!state(playing: false, ago: 130).isLive(at: Date()))
        #expect(!state(nil).isLive(at: Date()))
    }

    @Test func aPausedWatchGivesWayToAPhoneThatPlays() {
        #expect(state(playing: false, ago: 60).givesWay(to: state("p1", ago: 5)))
        #expect(!state(playing: true, ago: 60).givesWay(to: state("p1", ago: 5)))
        #expect(!state(playing: false, ago: 60).givesWay(to: state("p1", playing: false, ago: 5)))
        #expect(!state(playing: false, ago: 5).givesWay(to: state("p1", ago: 60)))
    }

    @Test func aSongWaitedForStandsStill() {
        var waiting = state(ago: 100)
        waiting.rate = WatchNowPlaying.waiting
        #expect(!waiting.sounds)
        #expect(abs(waiting.elapsed(at: Date()) - 12) < 0.5)
    }

    @Test func ordersSurviveTheTrip() throws {
        let song = WatchItem(kind: .song, id: "w1", title: "A", subtitle: "B", coverArt: nil)
        for order in [WatchOrder.play(false), .next, .seek(3), .upNext([song], after: "w0"), .stop,
                      .start([song], source: nil, at: 9)] {
            #expect(try JSONDecoder().decode(WatchOrder.self, from: JSONEncoder().encode(order)) == order)
        }
    }

    @Test func thePhoneShowsWhatTheWatchPlaysThenLetsGo() async {
        let link = RemoteLink.shared, player = AudioPlayer.shared
        let before = player.currentSong?.id
        await link.watchPlays(state())
        #expect(link.isOnWatch)
        #expect(player.currentSong?.id == "w1")
        #expect(player.currentSong?.title == "Sultans Of Swing")
        #expect(player.isPlaying)
        #expect(player.queue.map(\.id) == ["w1", "w2"])

        // Paused from here, the watch stays silent and this phone too.
        link.sendToWatch(.playPause)
        #expect(link.unanswered == nil)

        await link.watchPlays(state(playing: false, at: 40))
        #expect(link.isOnWatch)
        #expect(!player.isPlaying)

        link.sendToWatch(.playPause)
        #expect(link.unanswered != nil)
        link.sendToWatch(.pause)
        #expect(link.unanswered == nil)

        // An older word, come by the slower road, changes nothing.
        await link.watchPlays(state("old", ago: 30))
        #expect(player.currentSong?.id == "w1")

        await link.watchPlays(state(nil))
        #expect(!link.isOnWatch)
        #expect(!link.devices.contains { $0.kind == "watch" })
        #expect(player.currentSong?.id == before)
    }
}
