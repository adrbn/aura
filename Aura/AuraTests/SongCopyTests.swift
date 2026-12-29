import Foundation
import Network
import Testing
@testable import Aura

/// A server that takes every request and never answers, so a copy stays under way.
@Suite(.serialized) struct SongCopyTests {
    /// Five long lossless songs in a small cache would push out the very next one to play.
    @Test func songsAheadFitInHalfTheCache() throws {
        func songs(_ megabytes: Int) throws -> [Song] {
            try (0..<5).map {
                try JSONDecoder().decode(Song.self, from: Data(
                    #"{"id":"\#($0)","title":"t","duration":240,"size":\#(megabytes * 1_000_000)}"#.utf8))
            }
        }
        let flac = try songs(30), hiRes = try songs(200)
        #expect(AudioPlayer.fitting(flac, cacheMB: 2048, bitRate: nil).count == 5)
        #expect(AudioPlayer.fitting(flac, cacheMB: 256, bitRate: nil).map(\.id) == (0..<4).map(String.init))
        // Two at least, as before, however large they are.
        #expect(AudioPlayer.fitting(hiRes, cacheMB: 512, bitRate: nil).count == 2)
        // Converted to 320 kbps they are 10 MB each, whatever the file weighs on the server.
        #expect(AudioPlayer.fitting(hiRes, cacheMB: 512, bitRate: 320).count == 5)
        #expect(AudioPlayer.fitting([], cacheMB: 512, bitRate: nil).isEmpty)
    }

    @Test func copiesRunOneAtATimeAndStopWithTheSkip() async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        let held = Held()
        listener.newConnectionHandler = { held.keep($0) }
        listener.start(queue: .global())
        defer { listener.cancel() }
        while listener.port?.rawValue ?? 0 == 0 { try await Task.sleep(for: .milliseconds(10)) }
        let server = ServerConfig(url: "http://127.0.0.1:\(listener.port!.rawValue)",
                                  username: "t", password: "t", friendlyName: "t")
        let cache = AudioCacheManager.shared
        // The app the tests run in may have a song of its own arriving.
        cache.keepCopies(of: [])
        let ids = ["a", "b", "c"].map { "copytest-\($0)" }
        for id in ids { cache.prefetch(songId: id, server: server, bitRate: 320) }
        #expect(cache.copying == ids[0])
        #expect(cache.waiting == [ids[1], ids[2]])

        // Skipped to the second song: the first one stops, and nothing starts by itself.
        cache.keepCopies(of: [ids[1], ids[2]])
        #expect(cache.copying == nil)
        #expect(cache.waiting == [ids[1], ids[2]])
        // Asked for again, the second takes its turn.
        cache.prefetch(songId: ids[1], server: server, bitRate: 320)
        #expect(cache.copying == ids[1])
        #expect(cache.waiting == [ids[2]])

        // The one stopped ends later on its own thread, and takes nobody's turn.
        try await Task.sleep(for: .milliseconds(300))
        #expect(cache.copying == ids[1])

        cache.keepCopies(of: [])
        #expect(cache.copying == nil)
        #expect(cache.waiting.isEmpty)
    }

    /// The player's own stream is the only one a server converts until it has arrived.
    @Test func copiesWaitForTheSongThePlayerIsTaking() async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        let held = Held()
        listener.newConnectionHandler = { held.keep($0) }
        listener.start(queue: .global())
        defer { listener.cancel() }
        while listener.port?.rawValue ?? 0 == 0 { try await Task.sleep(for: .milliseconds(10)) }
        let server = ServerConfig(url: "http://127.0.0.1:\(listener.port!.rawValue)",
                                  username: "t", password: "t", friendlyName: "t")
        let cache = AudioCacheManager.shared
        let ids = ["d", "e", "f"].map { "copytest-\($0)" }
        cache.prefetch(songId: ids[1], server: server, bitRate: 320)
        #expect(cache.copying == ids[1])

        // The player takes the first song: the copy under way makes room, later ones wait.
        cache.waitForArrival(of: ids[0], from: server)
        #expect(cache.copying == nil)
        for id in ids { cache.prefetch(songId: id, server: server, bitRate: 320) }
        #expect(cache.copying == nil)
        #expect(cache.waiting == ids)
        cache.playerHolds(1, of: ids[2])
        cache.playerHolds(0.5, of: ids[0])
        #expect(cache.copying == nil)
        cache.playerHolds(0.92, of: ids[0])
        #expect(cache.copying == ids[0])

        // Skipped while arriving: the song left holds nothing back any more.
        cache.waitForArrival(of: ids[0], from: server)
        cache.keepCopies(of: [ids[1], ids[2]])
        #expect(cache.arriving == nil)
        cache.prefetch(songId: ids[1], server: server, bitRate: 320)
        #expect(cache.copying == ids[1])

        // Navidrome converts once for both: the copy starts with the music.
        cache.note(server, type: "navidrome")
        cache.waitForArrival(of: ids[0], from: server)
        cache.prefetch(songId: ids[0], server: server, bitRate: 320)
        #expect(cache.copying == nil)
        cache.playerHolds(0.02, of: ids[0])
        #expect(cache.copying == ids[0])
        cache.keepCopies(of: [])
    }

    @Test func changedLyricsAreToldFromTheKeptOnes() {
        let kept = [LyricsLine(time: 1.23, text: "One"), LyricsLine(time: 4, text: "Two")]
        #expect(!LyricsLine.differ([LyricsLine(time: 1.2304, text: "One "), LyricsLine(time: 4, text: "Two")], kept))
        #expect(LyricsLine.differ([LyricsLine(time: 1.5, text: "One"), LyricsLine(time: 4, text: "Two")], kept))
        #expect(LyricsLine.differ([LyricsLine(time: 1.23, text: "Uno"), LyricsLine(time: 4, text: "Two")], kept))
    }
}

private final class Held: @unchecked Sendable {
    private var connections: [NWConnection] = []
    private let lock = NSLock()
    func keep(_ connection: NWConnection) {
        connection.start(queue: .global())
        lock.withLock { connections.append(connection) }
    }
}
