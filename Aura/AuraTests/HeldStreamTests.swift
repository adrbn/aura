import AVFoundation
import Network
import Testing
@testable import Aura

/// The next song waits with its first seconds, and no more of the line than those.
@Suite(.serialized) struct HeldStreamTests {
    @Test func bringsTheFirstSecondsThenTheRest() async throws {
        let song = SongServer(bytes: 10_584_044) // a minute of WAV
        try await song.start()
        defer { song.stop() }
        let stream = HeldStream(url: song.url, copy: URL(fileURLWithPath: "/nowhere"))
        let player = AVQueuePlayer(playerItem: stream.item())
        player.volume = 0
        defer { player.removeAllItems() }

        try await until { player.currentItem?.isPlaybackLikelyToKeepUp == true }
        try await Task.sleep(for: .seconds(2))
        #expect(player.currentItem?.status == .readyToPlay)
        #expect(song.sent < 3_000_000, "\(song.sent) bytes")

        stream.release()
        try await until { song.sent > 9_000_000 }
        #expect(song.sent > 9_000_000)
    }

    /// Once its copy is on the device, the server is asked for nothing more than the first bytes.
    @Test func readsTheCopyOnceItIsThere() async throws {
        let song = SongServer(bytes: 10_584_044)
        try await song.start()
        defer { song.stop() }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("held-\(UUID().uuidString)")
        try song.file.write(to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        let stream = HeldStream(url: song.url, copy: copy)
        let player = AVQueuePlayer(playerItem: stream.item())
        player.volume = 0
        defer { player.removeAllItems() }

        try await until { player.currentItem?.isPlaybackLikelyToKeepUp == true }
        #expect(player.currentItem?.status == .readyToPlay)
        #expect(song.sent < 1000)
    }

    private func until(_ done: () -> Bool) async throws {
        for _ in 0..<150 where !done() { try await Task.sleep(for: .milliseconds(100)) }
    }
}

/// Serves one silent WAV by ranges, and counts what it gave.
private final class SongServer: @unchecked Sendable {
    let file: Data
    private let listener: NWListener
    private let lock = NSLock()
    private var given = 0
    var sent: Int { lock.withLock { given } }
    var url: URL { URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/song")! }

    init(bytes: Int) {
        func le(_ value: UInt32, _ count: Int) -> [UInt8] { (0..<count).map { UInt8(value >> (8 * $0) & 0xFF) } }
        let size = UInt32(bytes - 44)
        file = Data(Array("RIFF".utf8) + le(size + 36, 4) + Array("WAVEfmt ".utf8) + le(16, 4) + le(1, 2) + le(2, 2)
            + le(44100, 4) + le(176_400, 4) + le(4, 2) + le(16, 2) + Array("data".utf8) + le(size, 4)) + Data(count: Int(size))
        listener = try! NWListener(using: .tcp, on: .any)
    }

    func start() async throws {
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global())
            self?.answer(connection)
        }
        listener.start(queue: .global())
        while listener.port?.rawValue ?? 0 == 0 { try await Task.sleep(for: .milliseconds(10)) }
    }

    func stop() { listener.cancel() }

    private func answer(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, error in
            guard let self, error == nil, let data, let head = String(data: data, encoding: .utf8),
                  let asked = head.firstMatch(of: /bytes=(\d+)-(\d+)/), let from = Int(asked.1), let to = Int(asked.2) else {
                return connection.cancel()
            }
            let part = self.file[from...min(to, self.file.count - 1)]
            self.lock.withLock { self.given += part.count }
            let header = "HTTP/1.1 206 Partial Content\r\nContent-Length: \(part.count)\r\n"
                + "Content-Range: bytes \(from)-\(part.endIndex - 1)/\(self.file.count)\r\n\r\n"
            connection.send(content: Data(header.utf8) + part, completion: .contentProcessed { _ in self.answer(connection) })
        }
    }
}
