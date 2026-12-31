import Foundation
import Testing
@testable import Aura

/// The quality written under the player's bar.
@Suite("Song format")
struct SongFormatTests {
    private func format(_ fields: [String: Any]) throws -> String? {
        try JSONDecoder().decode(Song.self, from: JSONSerialization.data(withJSONObject:
            fields.merging(["id": "1", "title": "Song"]) { a, _ in a })).fileFormat
    }

    @Test("lossless files give their rate and depth")
    func lossless() throws {
        #expect(try format(["suffix": "flac", "samplingRate": 44100, "bitDepth": 16, "bitRate": 900]) == "FLAC 44/16")
        #expect(try format(["suffix": "flac", "samplingRate": 96000, "bitDepth": 24]) == "FLAC 96/24")
        #expect(try format(["suffix": "flac", "samplingRate": 44100]) == "FLAC 44 kHz")
        #expect(try format(["suffix": "m4a", "samplingRate": 44100, "bitDepth": 16, "bitRate": 993]) == "ALAC 44/16")
    }

    @Test("the others give their bitrate")
    func lossy() throws {
        #expect(try format(["suffix": "mp3", "samplingRate": 44100, "bitRate": 320]) == "MP3 320")
        #expect(try format(["suffix": "m4a", "samplingRate": 44100, "bitDepth": 16, "bitRate": 256]) == "AAC 256")
        #expect(try format([:]) == nil)
    }
}

@Suite("Playback speed")
struct PlaybackSpeedTests {
    /// 5 % at a time, never out of half speed to three times, and back on the usual ones exactly.
    @Test func stepsStayOnTheGrid() {
        #expect(AudioPlayer.speed(1, steps: 1) == 1.05)
        #expect((0..<10).reduce(Float(1)) { speed, _ in AudioPlayer.speed(speed, steps: 1) } == 1.5)
        #expect(AudioPlayer.speed(0.5, steps: -1) == 0.5)
        #expect(AudioPlayer.speed(3, steps: 1) == 3)
        #expect(AudioPlayer.speeds.allSatisfy { AudioPlayer.speed($0, steps: 0) == $0 })
    }
}
