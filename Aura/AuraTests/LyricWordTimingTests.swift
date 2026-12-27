import Testing
import Foundation
@testable import Aura

/// Word timing for lyrics that only say when each line starts.
///
/// A line followed by an instrumental break used to be treated as lasting until the next
/// line: its words were spread across the break, lighting slower than the voice sang them,
/// while the focus judged the line finished at a reading pace and moved on with its last
/// words still dark. These pin the one end the words and the focus now agree on.
@Suite("Lyric word timing")
struct LyricWordTimingTests {

    /// A lyric line of roughly `length` characters.
    private func text(_ length: Int) -> String {
        String(String(repeating: "lala ", count: length / 5 + 1).prefix(length))
            .trimmingCharacters(in: .whitespaces)
    }

    /// Lines at the given start times, all the same length.
    private func lines(at times: [TimeInterval], length: Int = 40) -> [LyricsLine] {
        times.map { LyricsLine(time: $0, text: text(length)) }
    }

    /// A line every three seconds, except the fourth (index 3), which is followed by a
    /// thirteen-second break.
    private var songWithABreak: [LyricsLine] { lines(at: [0, 3, 6, 9, 22, 25, 28, 31]) }

    // MARK: Pace

    @Test("a ballad is read as slow and a rap as quick")
    func paceFollowsTheSong() {
        let ballad = lines(at: (0..<8).map { Double($0) * 6 })
        let rap = lines(at: (0..<8).map { Double($0) * 2 })
        #expect(LyricWordTiming.pace(of: ballad) > LyricWordTiming.pace(of: rap) * 2)
    }

    @Test("a break does not change the song's pace")
    func breakIsAnOutlier() {
        let steady = lines(at: [0, 3, 6, 9, 12, 15, 18, 21])
        #expect(LyricWordTiming.pace(of: songWithABreak) == LyricWordTiming.pace(of: steady))
    }

    @Test("too little to read falls back to the default pace")
    func defaultPace() {
        #expect(LyricWordTiming.pace(of: lines(at: [0, 3])) == LyricWordTiming.defaultPace)
    }

    // MARK: Line end

    @Test("a line followed by a break ends when it is sung, not when the next begins")
    func breakEndsEarly() throws {
        let end = try #require(LyricWordTiming.lineEnd(lines: songWithABreak, index: 3))
        #expect(end > 9)
        #expect(end < 22 - 2)
    }

    @Test("an ordinary line runs all the way to the next one")
    func ordinaryRunsToNext() {
        #expect(LyricWordTiming.lineEnd(lines: songWithABreak, index: 1) == 6)
    }

    @Test("the last line still ends, rather than lasting to the end of the song")
    func lastLineEnds() throws {
        let end = try #require(LyricWordTiming.lineEnd(lines: songWithABreak, index: 7))
        #expect(end > 31)
        #expect(end < 31 + 10)
    }

    // MARK: Focus

    @Test("the focus never leaves a line before its last word has lit")
    func neverLeavesEarly() throws {
        let words = try #require(LyricWordTiming.timedWords(lines: songWithABreak, index: 3))
        let lastWord = try #require(words.last).start
        for step in 0..<260 {
            let time = 9 + Double(step) * 0.05
            if LyricWordTiming.focusIndex(lines: songWithABreak, after: 3, at: time) == 4 {
                #expect(time >= lastWord)
            }
        }
    }

    @Test("across a break, the focus moves halfway between the line's end and the next")
    func movesHalfway() throws {
        let finished = try #require(LyricWordTiming.lineFinish(lines: songWithABreak, index: 3))
        let halfway = finished + (22 - finished) / 2
        #expect(LyricWordTiming.focusIndex(lines: songWithABreak, after: 3, at: halfway - 0.1) == 3)
        #expect(LyricWordTiming.focusIndex(lines: songWithABreak, after: 3, at: halfway + 0.1) == 4)
    }

    @Test("an ordinary line keeps the focus until the next one starts")
    func ordinaryKeepsFocus() {
        for step in 0..<60 {
            let time = 3 + Double(step) * 0.05
            #expect(LyricWordTiming.focusIndex(lines: songWithABreak, after: 1, at: time) == 1)
        }
    }

    @Test("a line is always held, from before the first to after the last")
    func alwaysHoldsALine() {
        #expect(LyricWordTiming.heldIndex(lines: songWithABreak, at: 0) == 0)
        var held = 0
        for step in 0..<800 {
            let now = LyricWordTiming.heldIndex(lines: songWithABreak, at: Double(step) * 0.05)
            #expect(now == held || now == held + 1)
            held = now
        }
        #expect(held == songWithABreak.count - 1)
    }

    // MARK: Light

    @Test("a word rises gently, already on its way as it is sung")
    func wordsMeltIn() {
        let word = LyricWord(id: 0, text: "hold", start: 5)
        let ramp = stride(from: 4.8, through: 5.3, by: 0.01).map { LyricWordTiming.brightness(of: word, at: $0) }
        #expect(ramp.first == 0.35)
        #expect(ramp.last == 1)
        #expect(zip(ramp, ramp.dropFirst()).allSatisfy { $0 <= $1 && $1 - $0 < 0.05 })
        #expect((0.4...0.6).contains(LyricWordTiming.brightness(of: word, at: 5)))
    }

    // MARK: Measured words

    @Test("the server's own word timings are used as they are")
    func measuredWordsWin() throws {
        let cues = [LyricWord(id: 0, text: "hold ", start: 9), LyricWord(id: 1, text: "on", start: 10)]
        var song = songWithABreak
        song[3] = LyricsLine(time: 9, text: "hold on", words: cues)
        let words = try #require(LyricWordTiming.timedWords(lines: song, index: 3))
        #expect(words.map(\.start) == [9, 10])
        #expect(LyricWordTiming.lineFinish(lines: song, index: 3) == 10.6)
    }

    @Test("two lines that start together are lit together, word by word until the next one")
    func duetIsLitWhole() throws {
        let sheet = lines(at: [10, 14, 14, 18])
        #expect(LyricWordTiming.sungTogether(lines: sheet, focus: 2, at: 15) == 1...2)
        #expect(LyricWordTiming.sungTogether(lines: sheet, focus: 1, at: 13) == 1...2)
        #expect(LyricWordTiming.sungTogether(lines: sheet, focus: 3, at: 18) == 3...3)
        #expect(LyricWordTiming.lineEnd(lines: sheet, index: 1) == 18)
    }

    @Test("a line still being sung stays lit under the next, only when its words were timed")
    func overlapStaysLit() {
        func timed(_ start: TimeInterval, _ last: TimeInterval) -> LyricsLine {
            LyricsLine(time: start, text: "one two", words: [LyricWord(id: 0, text: "one ", start: start),
                                                             LyricWord(id: 1, text: "two", start: last)])
        }
        let sheet = [timed(10, 15), timed(13, 16)]
        #expect(LyricWordTiming.sungTogether(lines: sheet, focus: 1, at: 14) == 0...1)
        #expect(LyricWordTiming.sungTogether(lines: sheet, focus: 1, at: 15.7) == 1...1)
        #expect(LyricWordTiming.sungTogether(lines: lines(at: [10, 13]), focus: 1, at: 13.1) == 1...1)
    }

    @Test("a whole block at one time is not a choir")
    func headerIsNotSung() {
        let sheet = lines(at: [0, 0, 0, 0, 0, 9])
        #expect(LyricWordTiming.sungTogether(lines: sheet, focus: 4, at: 1) == 4...4)
    }

    // MARK: On the watch

    @Test("on a dimmed watch each line still takes its turn on time")
    func dimmedWatchKeepsUp() {
        // Dimmed, the watch only looks when a line is due: each look must find that line, and
        // nothing may be asked of a song that's paused.
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000.123)
        let times = songWithABreak.compactMap(\.time)
        let looks = LyricLooks(starts: times.map { now.addingTimeInterval($0) }, isPlaying: true)
        let seen = Array(looks.entries(from: now, mode: .lowFrequency)).dropFirst()
        #expect(seen.count == times.filter { $0 > -0.05 }.count)
        #expect(zip(seen, times.suffix(seen.count)).allSatisfy { look, time in
            let elapsed = look.timeIntervalSince(now)
            return times.last { $0 <= elapsed } == time
        })
        let paused = LyricLooks(starts: looks.starts, isPlaying: false)
        #expect(Array(paused.entries(from: now, mode: .lowFrequency)) == [now])
    }

    @Test("the watch times every line and word as the phone does")
    func watchFollowsThePhone() throws {
        let measured = [LyricWord(id: 0, text: "one ", start: 31), LyricWord(id: 1, text: "two", start: 32.4)]
        let phone = songWithABreak + [LyricsLine(time: 31, text: "one two", words: measured)]
        let offset = 0.3
        let sent = try JSONEncoder().encode(phone.map { WatchNowPlaying.Line($0, offset: offset) })
        let watch = try JSONDecoder().decode([WatchNowPlaying.Line].self, from: sent).map(\.sheet)
        for index in phone.indices {
            let mine = try #require(LyricWordTiming.timedWords(lines: watch, index: index))
            let theirs = try #require(LyricWordTiming.timedWords(lines: phone, index: index))
            #expect(mine.map(\.text) == theirs.map(\.text))
            #expect(zip(mine, theirs).allSatisfy { abs($0.start + offset - $1.start) < 0.02 })
        }
        // Half way through the break the coming line takes the stage, on both.
        for time in [2.0, 10, 21, 23, 32] {
            func focus(_ lines: [LyricsLine], _ time: TimeInterval) -> Int? {
                LyricWordTiming.focusIndex(lines: lines, after: lines.lastIndex { ($0.time ?? .infinity) <= time }, at: time)
            }
            #expect(focus(watch, time - offset) == focus(phone, time))
        }
    }
}
