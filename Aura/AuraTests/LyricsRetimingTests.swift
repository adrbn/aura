import Foundation
import Testing
@testable import Aura

/// What a tap moves on the lyrics sync page: the line, its verse, or all that follows.
@Suite("Lyrics retiming")
struct LyricsRetimingTests {
    private let found: [TimeInterval?] = [10, 12, 14, 16, 30, 32, 34, 50, 52]

    private func times(_ placed: (line: Int, at: TimeInterval, reach: LyricsRetiming.Reach)...,
                       from start: [TimeInterval?]? = nil) -> [TimeInterval?] {
        var retiming = LyricsRetiming(found: start ?? found)
        for tap in placed { retiming.place(tap.line, at: tap.at, moving: tap.reach) }
        return retiming.times
    }

    @Test("a verse ends at the next long gap")
    func verses() {
        let retiming = LyricsRetiming(found: found)
        #expect(retiming.verseEnd(after: 0) == 4)
        #expect(retiming.verseEnd(after: 4) == 7)
        #expect(retiming.verseEnd(after: 7) == 9)
    }

    @Test("a line moves alone")
    func line() {
        #expect(times((1, 13, .line)) == [10, 13, 14, 16, 30, 32, 34, 50, 52])
        #expect(times((4, 31, .rest), (2, 15, .line)) == [11, 13, 15, 17, 31, 33, 35, 51, 53])
    }

    @Test("a verse moves without the ones around it")
    func verse() {
        #expect(times((4, 31, .verse)) == [10, 12, 14, 16, 31, 33, 35, 50, 52])
        #expect(times((8, 53, .verse)) == [10, 12, 14, 16, 30, 32, 34, 50, 53])
        #expect(times((4, 31, .verse), (5, 34, .rest)) == [10, 12, 14, 16, 31, 34, 36, 50, 52])
    }

    @Test("all after carries the whole song when nothing is held")
    func rest() {
        #expect(times((2, 15, .rest)) == [11, 13, 15, 17, 31, 33, 35, 51, 53])
    }

    @Test("lyrics without times are filled between two taps")
    func untimed() {
        #expect(times((0, 5, .line), (2, 9, .line), from: [nil, nil, nil]) == [5, 7, 9])
    }
}
