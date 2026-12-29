import Foundation
import Testing
@testable import Aura

/// The watch plays a song from the piece it asked for: the cut has to fall on a frame.
struct SoundFramesTests {
    /// MPEG 1 layer III, 128 kbps, 44.1 kHz, no padding: 417 bytes, 1152 samples.
    private static let frame = Data([0xFF, 0xFB, 0x90, 0x00]) + Data(count: 413)
    private static let length = 1152.0 / 44100

    private static func song(frames: Int) -> Data {
        (0..<frames).reduce(into: Data()) { data, _ in data.append(frame) }
    }

    @Test func cutsOnTheFrameHoldingTheSecond() throws {
        let cut = try #require(SoundFrames.cut(Self.song(frames: 400), at: 5))
        #expect(cut.offset % 417 == 0)
        #expect(cut.time <= 5 && cut.time > 5 - 2 * Self.length)
    }

    @Test func knowsHowFarTheBytesGo() {
        let seconds = SoundFrames.seconds(Self.song(frames: 400), upTo: 417 * 200)
        #expect(abs(seconds - 200 * Self.length) < 2 * Self.length)
    }

    @Test func leavesWhatIsNotFramesWhole() {
        #expect(SoundFrames.cut(Data(count: 5000), at: 1) == nil)
    }

    /// The tail first, then the head: put together, the file the server sent.
    @Test func piecesMakeTheWholeFile() {
        let file = Data((0..<1000).map { UInt8($0 % 251) })
        let song = WatchItem(kind: .song, id: "a", title: "", subtitle: "", coverArt: nil)
        var sound = WatchSound(from: 40)
        while !sound.isWhole {
            let offset = sound.next("a").offset ?? 400
            let bytes = file.dropFirst(offset).prefix(150)
            sound.add(.init(offset: offset, start: 40, end: Double(offset + bytes.count) / 10, total: file.count,
                            ext: "mp3", duration: 100, song: song), Data(bytes))
        }
        #expect(sound.head + sound.tail == file)
        #expect(sound.plays(from: 41))
    }
}
