import Testing
@testable import Aura

/// The words on the watch's filled button stay readable on any accent.
struct WatchAccentTests {
    @Test func whiteTakesBlackWords() {
        #expect(WatchNowPlaying.isPale([1, 1, 1]))
        #expect(WatchNowPlaying.isPale(WatchNowPlaying().accent))
    }

    @Test func aColourKeepsWhiteWords() {
        #expect(!WatchNowPlaying.isPale([0.98, 0.26, 0.4]))
        #expect(!WatchNowPlaying.isPale([0, 0, 0]))
    }
}
