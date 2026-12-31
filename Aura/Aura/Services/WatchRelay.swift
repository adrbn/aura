#if os(iOS) || os(watchOS)
import Foundation
import os

/// Where the sound of an MP3 or raw AAC file can be cut, and up to which second a part of it
/// goes. Read frame by frame, so it's exact at a variable bitrate and on a file still arriving.
nonisolated enum SoundFrames {
    struct Cut: Equatable {
        var offset: Int
        var time: TimeInterval
    }

    /// The frame that sounds at `time`; nil when it isn't here yet, or in any other format.
    static func cut(_ data: Data, at time: TimeInterval) -> Cut? {
        var found: Cut?
        walk(data) { cut, _, duration in
            guard cut.time + duration > time else { return true }
            found = cut
            return false
        }
        return found
    }

    /// The second the first `count` bytes go up to.
    static func seconds(_ data: Data, upTo count: Int) -> TimeInterval {
        var end = 0.0
        walk(data) { cut, length, duration in
            guard cut.offset + length <= count else { return false }
            end = cut.time + duration
            return true
        }
        return end
    }

    private static func walk(_ data: Data, _ visit: (Cut, _ length: Int, _ duration: TimeInterval) -> Bool) {
        data.withUnsafeBytes { bytes in
            var cut = Cut(offset: 0, time: 0)
            // The ID3 tag before the sound, its size in four groups of seven bits.
            if bytes.count > 10, bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 {
                cut.offset = 10 + (6..<10).reduce(0) { $0 << 7 | Int(bytes[$1] & 0x7F) }
            }
            if let first = frame(bytes, at: cut.offset), isIndex(bytes, at: cut.offset) { cut.offset += first.length }
            while let frame = frame(bytes, at: cut.offset), cut.offset + frame.length <= bytes.count,
                  visit(cut, frame.length, frame.duration) {
                cut.offset += frame.length
                cut.time += frame.duration
            }
        }
    }

    /// An MP3's first frame can hold its table of contents instead of sound.
    private static func isIndex(_ bytes: UnsafeRawBufferPointer, at offset: Int) -> Bool {
        guard offset + 60 <= bytes.count else { return false }
        let head = String(decoding: bytes[offset..<offset + 60], as: UTF8.self)
        return ["Xing", "Info", "VBRI"].contains(where: head.contains)
    }

    private static func frame(_ bytes: UnsafeRawBufferPointer, at offset: Int) -> (length: Int, duration: TimeInterval)? {
        guard offset >= 0, offset + 7 <= bytes.count, bytes[offset] == 0xFF else { return nil }
        let (b1, b2) = (Int(bytes[offset + 1]), Int(bytes[offset + 2]))
        if b1 & 0xF6 == 0xF0 {
            let rates = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350]
            let length = Int(bytes[offset + 3] & 3) << 11 | Int(bytes[offset + 4]) << 3 | Int(bytes[offset + 5]) >> 5
            guard rates.indices.contains(b2 >> 2 & 15), length > 7 else { return nil }
            return (length, 1024 / Double(rates[b2 >> 2 & 15]))
        }
        // MPEG 1, 2 or 2.5, layer III.
        let version = b1 >> 3 & 3
        guard b1 & 0xE0 == 0xE0, version != 1, b1 >> 1 & 3 == 1, b2 >> 4 < 15, b2 >> 4 > 0, b2 >> 2 & 3 < 3 else { return nil }
        let rate = [44100, 48000, 32000][b2 >> 2 & 3] / (version == 3 ? 1 : version == 2 ? 2 : 4)
        let bitRates = version == 3 ? [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320]
            : [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160]
        let samples = version == 3 ? 1152 : 576
        return (samples / 8 * bitRates[b2 >> 4] * 1000 / rate + b2 >> 1 & 1, Double(samples) / Double(rate))
    }
}

/// The songs the watch plays while they reach it: read or converted once here, and handed over
/// a piece at a time, from the second it asked for.
actor WatchRelay {
    static let shared = WatchRelay()

    /// A message holds 64 KB, the words around the sound included.
    private static let pieceSize = 60_000
    /// The song playing, and the next ones it fetches ahead.
    private static let kept = 3

    private struct Source {
        let id = UUID()
        let song: WatchItem
        let ext: String
        let duration: TimeInterval
        let opened = Date()
        var data = Data()
        var isWhole = false
    }

    private var sources: [String: Source] = [:]
    private var order: [String] = []

    /// Nil when the song can't be had: the watch asks again, then for the whole file.
    func piece(_ ask: WatchPiece) async -> (about: WatchPiece.Answer, sound: Data)? {
        if sources[ask.songId] == nil { await open(ask.songId) }
        for _ in 0..<200 {
            guard let source = sources[ask.songId] else { return nil }
            if let piece = Self.piece(of: source, ask) {
                if ask.offset == nil || piece.about.offset + piece.sound.count == piece.about.total { note(source, piece.about) }
                return piece
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    /// Nil while the server is still converting that far.
    private static func piece(of source: Source, _ ask: WatchPiece) -> (about: WatchPiece.Answer, sound: Data)? {
        var offset = ask.offset ?? 0
        var start: TimeInterval?
        if ask.offset == nil {
            let cut = SoundFrames.cut(source.data, at: ask.at)
            guard cut != nil || source.isWhole else { return nil }
            offset = cut?.offset ?? 0
            start = cut?.time
        }
        guard source.isWhole || source.data.count >= offset + pieceSize else { return nil }
        let end = min(source.data.count, offset + pieceSize)
        guard offset <= end else { return nil }
        return (WatchPiece.Answer(offset: offset, start: start, end: SoundFrames.seconds(source.data, upTo: end),
                                  total: source.isWhole ? source.data.count : nil, ext: source.ext,
                                  duration: source.duration, song: source.song),
                source.data.subdata(in: offset..<end))
    }

    private func note(_ source: Source, _ about: WatchPiece.Answer) {
        let after = Date().timeIntervalSince(source.opened).formatted(.number.precision(.fractionLength(1)))
        let what = about.start.map { "first piece, from \(Int($0)) s," } ?? "last piece"
        Self.log("\(source.song.title): \(what) sent after \(after) s")
    }

    private static func log(_ line: String) {
        #if os(watchOS)
        Logger(subsystem: "com.adrbn.aura.watchkitapp", category: "server").info("\(line)")
        #else
        Task { @MainActor in AppLogger.shared.log("⌚️ " + line) }
        #endif
    }

    #if os(watchOS)
    private static let session = URLSession.shared

    /// On the watch itself, the phone out of reach: always from the server.
    private func open(_ id: String) async {
        guard let server = WatchServer.load(), let request = server.stream(id),
              let (song, duration) = await server.song(id), sources[id] == nil else { return }
        order.append(id)
        if order.count > Self.kept { sources[order.removeFirst()] = nil }
        let source = Source(song: song, ext: server.ext, duration: duration)
        sources[id] = source
        Task { await fetch(request, for: id, into: source.id) }
    }
    #else
    private static let session = ServerTrust.session

    private func open(_ id: String) async {
        guard let (song, from) = await WatchLink.shared.watchSource(for: id), sources[id] == nil else { return }
        let item = await LibraryCatalog.item(song)
        // Asked twice at once: the first one opened it meanwhile.
        guard sources[id] == nil else { return }
        order.append(id)
        if order.count > Self.kept { sources[order.removeFirst()] = nil }
        switch from {
        case .file(let url):
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return close(id) }
            sources[id] = Source(song: item, ext: url.pathExtension.lowercased(), duration: TimeInterval(song.duration ?? 0), data: data, isWhole: true)
        case .stream(let request, let ext):
            let source = Source(song: item, ext: ext, duration: TimeInterval(song.duration ?? 0))
            sources[id] = source
            Task { await fetch(request, for: id, into: source.id) }
        }
    }
    #endif

    private func close(_ id: String) {
        sources[id] = nil
        order.removeAll { $0 == id }
    }

    /// Stops once the song has made room for others: opened again, it's another source, and
    /// two of these writing to it would mix its sound.
    private func fetch(_ request: URLRequest, for id: String, into source: UUID) async {
        do {
            let (bytes, response) = try await Self.session.bytes(for: request)
            // An error comes as text, with a status of 200.
            guard response.mimeType?.hasPrefix("audio") == true else { throw URLError(.badServerResponse) }
            var chunk = Data(capacity: 16_384)
            for try await byte in bytes {
                chunk.append(byte)
                guard chunk.count == 16_384 else { continue }
                guard sources[id]?.id == source else { return }
                sources[id]?.data.append(chunk)
                chunk.removeAll(keepingCapacity: true)
            }
            guard sources[id]?.id == source else { return }
            sources[id]?.data.append(chunk)
            sources[id]?.isWhole = true
        } catch {
            guard sources[id]?.id == source else { return }
            close(id)
            Self.log("Song not streamed to the watch: \(error.localizedDescription)")
        }
    }
}
#endif
