import AVFoundation

/// The stream of a player standing by: the song's first seconds, and the rest from `release()` on.
///
/// AVPlayer reads a file to its end even while paused, whatever buffer it is asked to keep, so the
/// next song came whole here and whole again as its copy. This asks the server for one piece at a
/// time, and reads the copy instead as soon as that one is on the device.
final class HeldStream: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    // ponytail: a fixed size, some 15 s of a FLAC; scale it to the song's bitrate if hi-res songs
    // still start late.
    private static let head: Int64 = 2_000_000
    private static let piece: Int64 = 500_000

    private let url: URL
    private let copy: URL
    private let lock = NSLock()
    private var held = true
    private var given: Int64 = 0
    private var parked: [AVAssetResourceLoadingRequest] = []

    init(url: URL, copy: URL) {
        self.url = url
        self.copy = copy
    }

    func item() -> AVPlayerItem {
        let asset = AVURLAsset(url: URL(string: "aura-held://song")!, options: AudioCacheManager.exactTiming)
        asset.resourceLoader.setDelegate(self, queue: .global(qos: .userInitiated))
        return AVPlayerItem(asset: asset)
    }

    func release() {
        lock.lock()
        let waiting = parked
        held = false
        parked = []
        lock.unlock()
        waiting.forEach(feed)
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        feed(loadingRequest)
        return true
    }

    /// Whether `request` waits for `release()`: the player opens several, and they share the start.
    /// A short one never waits: the player reads the end of the file too before it is ready.
    private func parks(_ request: AVAssetResourceLoadingRequest) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard held, given >= Self.head, let data = request.dataRequest,
              data.requestedOffset + Int64(data.requestedLength) - data.currentOffset > Self.head else { return false }
        parked.append(request)
        return true
    }

    private func feed(_ request: AVAssetResourceLoadingRequest) {
        Task {
            var failures = 0
            while !request.isCancelled, !request.isFinished, !parks(request) {
                do {
                    try await give(request)
                    failures = 0
                } catch {
                    // A lift, a tunnel: the player has seconds in hand.
                    failures += 1
                    guard failures < 5, (error as? URLError)?.code != .badServerResponse else {
                        return request.finishLoading(with: error)
                    }
                    try? await Task.sleep(for: .seconds(2))
                }
            }
        }
    }

    private func give(_ request: AVAssetResourceLoadingRequest) async throws {
        if let info = request.contentInformationRequest, info.contentType == nil {
            // Read as it comes: a server that ignores ranges would send the whole song.
            let (bytes, total) = try await opening()
            info.contentType = AudioCacheManager.shared.detectUTI(from: bytes)
            info.contentLength = total
            info.isByteRangeAccessSupported = true
        }
        guard let data = request.dataRequest else { return request.finishLoading() }
        let from = data.currentOffset
        let end = data.requestsAllDataToEndOfResource ? Int64.max : data.requestedOffset + Int64(data.requestedLength)
        let (bytes, total) = try await piece(from: from, to: min(end, from + Self.piece))
        guard !request.isCancelled else { return }
        lock.withLock { given += Int64(bytes.count) }
        data.respond(with: bytes)
        if bytes.isEmpty || from + Int64(bytes.count) >= min(end, total) { request.finishLoading() }
    }

    private func opening() async throws -> (Data, Int64) {
        let (stream, response) = try await ServerTrust.session.bytes(for: ranged(0, 64))
        guard let total = Self.total(response) else {
            stream.task.cancel()
            throw URLError(.badServerResponse)
        }
        var bytes = Data()
        for try await byte in stream { bytes.append(byte) }
        return (bytes, total)
    }

    private func piece(from: Int64, to: Int64) async throws -> (Data, Int64) {
        if let file = try? FileHandle(forReadingFrom: copy) {
            defer { try? file.close() }
            let total = Int64(try file.seekToEnd())
            try file.seek(toOffset: UInt64(from))
            return (try file.read(upToCount: Int(to - from)) ?? Data(), total)
        }
        let (bytes, response) = try await ServerTrust.session.data(for: ranged(from, to))
        guard let total = Self.total(response) else { throw URLError(.badServerResponse) }
        return (bytes, total)
    }

    private func ranged(_ from: Int64, _ to: Int64) -> URLRequest {
        var request = ServerHeaders.request(url)
        request.setValue("bytes=\(from)-\(to - 1)", forHTTPHeaderField: "Range")
        return request
    }

    /// The song's length, from an answer that holds only the part asked for.
    private static func total(_ response: URLResponse) -> Int64? {
        guard let http = response as? HTTPURLResponse, http.statusCode == 206 else { return nil }
        return http.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last.flatMap { Int64($0) }
    }
}
