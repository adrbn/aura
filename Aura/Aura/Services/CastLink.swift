#if os(iOS)
import Foundation
import Network
import AVFoundation
import Observation

/// Google Cast speakers on the local network (Nest and Google Home speakers, Chromecast,
/// speaker groups), played through Google's Default Media Receiver over the Cast v2
/// protocol directly, so no Google SDK is bundled.
///
/// The queue stays on this iPhone: the local player keeps running, muted, as the clock,
/// and every song, pause, seek and volume change goes to the speaker, which fetches the
/// song from the server itself. The speaker's reports pull the local clock back to it.
@Observable
final class CastLink {
    static let shared = CastLink()

    struct Device: Hashable {
        let name: String
        let isGroup: Bool
        let endpoint: NWEndpoint
    }

    private(set) var devices: [Device] = []
    /// The speaker playing, once its receiver is up.
    private(set) var connected: Device?
    private(set) var connecting: Device?
    var isActive: Bool { connected != nil }
    /// True while the speaker's state is written into the local player, so it isn't sent back.
    @ObservationIgnored private(set) var isMirroring = false

    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var connection: NWConnection?
    @ObservationIgnored private var buffer = Data()
    @ObservationIgnored private var requestId = 0
    @ObservationIgnored private var transportId: String?
    @ObservationIgnored private var sessionId: String?
    @ObservationIgnored private var mediaSessionId: Int?
    /// The song before the last load: its reports, still arriving, are not this song's.
    @ObservationIgnored private var staleSessionId: Int?
    /// A command just sent wins over a report sent before the speaker had it.
    @ObservationIgnored private var lastCommand = Date.distantPast
    /// Whether the speaker fetches through this iPhone (`CastRelay`): from the start for a
    /// server it can't reach, or after it failed to load one directly.
    @ObservationIgnored private var relaying = false
    @ObservationIgnored private var heartbeat: Timer?
    @ObservationIgnored private var volumeObservation: NSKeyValueObservation?

    private static let receiverApp = "CC1AD845"
    private enum NS {
        static let connection = "urn:x-cast:com.google.cast.tp.connection"
        static let heartbeat = "urn:x-cast:com.google.cast.tp.heartbeat"
        static let receiver = "urn:x-cast:com.google.cast.receiver"
        static let media = "urn:x-cast:com.google.cast.media"
    }

    private init() {}

    // MARK: - Discovery

    /// In the background with nothing cast: the speakers stop being looked for.
    func pauseDiscovery() {
        guard connection == nil else { return }
        browser?.cancel()
        browser = nil
    }

    func start() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_googlecast._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let found = results.compactMap { result -> Device? in
                guard case .bonjour(let txt) = result.metadata, let name = txt["fn"] else { return nil }
                return Device(name: name, isGroup: txt["md"] == "Google Cast Group", endpoint: result.endpoint)
            }
            self?.devices = found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    // MARK: - Session

    @MainActor func connect(to device: Device) {
        disconnect(stopReceiver: true)
        if RemoteLink.shared.connected != nil { RemoteLink.shared.playHere() }
        connecting = device
        let tls = NWProtocolTLS.Options()
        // Cast devices present a certificate of their own making: there is nothing to check it against.
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, _, complete in complete(true) }, .main)
        let connection = NWConnection(to: device.endpoint, using: NWParameters(tls: tls))
        connection.stateUpdateHandler = { [weak self] state in
            guard let self, self.connection === connection else { return }
            switch state {
            case .ready:
                self.send(NS.connection, ["type": "CONNECT"])
                self.send(NS.receiver, ["type": "LAUNCH", "appId": Self.receiverApp])
                self.heartbeat = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.beat() }
            case .failed(let error):
                AppLogger.shared.log("📡 Cast: \(device.name) failed: \(error)")
                self.disconnect(stopReceiver: false)
            default: break
            }
        }
        self.connection = connection
        connection.start(queue: .main)
        receive(on: connection)
    }

    /// Back to this iPhone: the song carries on here from where the speaker was.
    func disconnect(stopReceiver: Bool = true) {
        if stopReceiver, let sessionId { send(NS.receiver, ["type": "STOP", "sessionId": sessionId]) }
        let wasActive = connected != nil
        heartbeat?.invalidate(); heartbeat = nil
        volumeObservation = nil
        connection?.cancel(); connection = nil
        buffer = Data()
        transportId = nil; sessionId = nil; mediaSessionId = nil; staleSessionId = nil
        relaying = false
        CastRelay.shared.stop()
        connected = nil; connecting = nil
        if wasActive { AudioPlayer.shared.applyOutputVolume() }
    }

    private func beat() {
        send(NS.heartbeat, ["type": "PING"])
        // The local clock follows the speaker's, so it asks where the speaker is.
        if let transportId, mediaSessionId != nil { send(NS.media, ["type": "GET_STATUS"], to: transportId) }
    }

    // MARK: - Commands from the player

    /// Sends the song to the speaker, `at` seconds in.
    func load(_ song: Song, at time: TimeInterval = 0, playing: Bool = true) {
        guard let transportId, let sessionId,
              let server = ServerManager.shared.currentServer else { return }
        let stream = song.preview.flatMap(URL.init(string:)) ?? URL(string:
            "\(server.baseURL)/rest/stream?\(SubsonicClient.authQuery(for: server))&id=\(song.id)&format=mp3&maxBitRate=320&estimateContentLength=true")
        guard let stream else { return }
        if connected != nil, !relaying, song.preview == nil, CastRelay.needsRelay(stream) { relaying = true }
        // A preview comes from Deezer, which any speaker reaches.
        let viaPhone = relaying && song.preview == nil
        func reachable(_ url: URL) -> String { (viaPhone ? CastRelay.shared.address(for: url) : nil)?.absoluteString ?? url.absoluteString }
        var metadata: [String: Any] = ["metadataType": 3, "title": song.title, "artist": song.artist ?? ""]
        if let album = song.album { metadata["albumName"] = album }
        if let cover = song.coverArt, let url = SubsonicClient.shared.coverArtURL(server: server, id: cover, size: 600) {
            metadata["images"] = [["url": reachable(url)]]
        }
        let address = reachable(stream)
        staleSessionId = mediaSessionId ?? staleSessionId
        mediaSessionId = nil
        lastCommand = Date()
        send(NS.media, [
            "type": "LOAD", "sessionId": sessionId, "autoplay": playing, "currentTime": time,
            "media": ["contentId": address, "contentType": "audio/mpeg", "streamType": "BUFFERED", "metadata": metadata],
        ], to: transportId)
    }

    func setPlaying(_ playing: Bool) {
        mediaCommand(["type": playing ? "PLAY" : "PAUSE"])
    }

    func seek(to time: TimeInterval) {
        mediaCommand(["type": "SEEK", "currentTime": time])
    }

    func setVolume(_ level: Double) {
        send(NS.receiver, ["type": "SET_VOLUME", "volume": ["level": min(max(level, 0), 1)]])
    }

    private func mediaCommand(_ payload: [String: Any]) {
        guard let transportId, let mediaSessionId else { return }
        var payload = payload
        payload["mediaSessionId"] = mediaSessionId
        lastCommand = Date()
        send(NS.media, payload, to: transportId)
    }

    // MARK: - Messages from the speaker

    private func handle(namespace: String, source: String, json: [String: Any]) {
        let type = json["type"] as? String
        switch (namespace, type) {
        case (NS.heartbeat, "PING"):
            send(NS.heartbeat, ["type": "PONG"], to: source)
        case (NS.receiver, "RECEIVER_STATUS"):
            let status = json["status"] as? [String: Any]
            let app = (status?["applications"] as? [[String: Any]])?.first { $0["appId"] as? String == Self.receiverApp }
            guard let app, let transport = app["transportId"] as? String else {
                // Another sender took the speaker, or it was stopped from the Home app.
                if transportId != nil { stopHere() }
                return
            }
            guard transportId == nil else { return }
            transportId = transport
            sessionId = app["sessionId"] as? String
            send(NS.connection, ["type": "CONNECT"], to: transport)
            becomeConnected()
        case (NS.media, "LOAD_FAILED"):
            relayAfterFailure()
        case (NS.media, "MEDIA_STATUS"):
            guard let status = (json["status"] as? [[String: Any]])?.first else { return }
            guard let id = status["mediaSessionId"] as? Int, id != staleSessionId else { return }
            mediaSessionId = id
            staleSessionId = nil
            if status["playerState"] as? String == "IDLE", status["idleReason"] as? String == "ERROR" {
                relayAfterFailure()
                return
            }
            follow(status)
        case (NS.connection, "CLOSE"):
            if source == transportId || source == "receiver-0" { stopHere() }
        default:
            break
        }
    }

    private func becomeConnected() {
        guard let device = connecting else { return }
        connected = device
        connecting = nil
        let player = AudioPlayer.shared
        player.applyOutputVolume()
        if let song = player.currentSong { load(song, at: player.currentTime, playing: player.isPlaying) }
        // The volume buttons turn the speaker up and down.
        volumeObservation = AVAudioSession.sharedInstance().observe(\.outputVolume) { [weak self] session, _ in
            let level = Double(session.outputVolume)
            DispatchQueue.main.async { self?.setVolume(level) }
        }
        AppLogger.shared.log("📡 Cast: playing on \(device.name)")
    }

    /// The speaker's state, written into the local player.
    private func follow(_ status: [String: Any]) {
        let player = AudioPlayer.shared
        let state = status["playerState"] as? String
        guard Date().timeIntervalSince(lastCommand) > 2 else { return }
        isMirroring = true
        defer { isMirroring = false }
        switch state {
        case "PLAYING":
            if !player.isPlaying { player.play() }
            if let time = status["currentTime"] as? Double, abs(player.currentTime - time) > 1 {
                player.seek(to: time)
            }
        case "PAUSED":
            if player.isPlaying { player.pause() }
        default:
            break
        }
    }

    /// The speaker couldn't fetch the song from the server: it gets it through this iPhone.
    private func relayAfterFailure() {
        let player = AudioPlayer.shared
        guard !relaying, let song = player.currentSong, song.preview == nil else {
            AppLogger.shared.log("📡 Cast: the speaker couldn't play \(player.currentSong?.title ?? "the song")")
            return
        }
        AppLogger.shared.log("📡 Cast: the speaker can't reach the server, relaying through this iPhone")
        relaying = true
        load(song, at: player.currentTime, playing: player.isPlaying)
    }

    /// The speaker went away: the music stops rather than burst out of the phone.
    private func stopHere() {
        let player = AudioPlayer.shared
        disconnect(stopReceiver: false)
        if player.isPlaying { player.pause() }
    }

    // MARK: - Wire format

    /// A CastMessage protobuf, length-prefixed: version, source, destination, namespace,
    /// payload type (string) and the JSON payload.
    private func send(_ namespace: String, _ payload: [String: Any], to destination: String = "receiver-0") {
        guard let connection else { return }
        var payload = payload
        if payload["type"] as? String != "PING", payload["type"] as? String != "PONG", payload["type"] as? String != "CONNECT" {
            requestId += 1
            payload["requestId"] = requestId
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        var message = Data([0x08, 0x00])
        message += Self.field(2, "sender-0")
        message += Self.field(3, destination)
        message += Self.field(4, namespace)
        message += Data([0x28, 0x00])
        message += Self.field(6, json)
        var length = UInt32(message.count).bigEndian
        connection.send(content: Data(bytes: &length, count: 4) + message, completion: .idempotent)
    }

    private static func field(_ number: UInt8, _ text: String) -> Data {
        let bytes = Data(text.utf8)
        return Data([number << 3 | 2]) + varint(bytes.count) + bytes
    }

    private static func varint(_ value: Int) -> Data {
        var value = UInt64(value), out = Data()
        repeat {
            var byte = UInt8(value & 0x7F)
            value >>= 7
            if value != 0 { byte |= 0x80 }
            out.append(byte)
        } while value != 0
        return out
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, done, error in
            guard let self, self.connection === connection else { return }
            if let data { self.buffer += data; self.drain() }
            if done || error != nil { self.stopHere(); return }
            self.receive(on: connection)
        }
    }

    private func drain() {
        while buffer.count >= 4 {
            let bytes = [UInt8](buffer.prefix(4))
            let length = Int(bytes[0]) << 24 | Int(bytes[1]) << 16 | Int(bytes[2]) << 8 | Int(bytes[3])
            guard buffer.count >= 4 + length else { return }
            let message = [UInt8](buffer.dropFirst(4).prefix(length))
            buffer = Data(buffer.dropFirst(4 + length))
            if let parsed = Self.parse(message),
               let data = parsed.payload.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                handle(namespace: parsed.namespace, source: parsed.source, json: json)
            }
        }
    }

    /// The source, namespace and string payload of a CastMessage.
    static func parse(_ bytes: [UInt8]) -> (source: String, namespace: String, payload: String)? {
        var index = 0
        func readVarint() -> UInt64? {
            var result: UInt64 = 0, shift: UInt64 = 0
            while index < bytes.count {
                let byte = bytes[index]; index += 1
                result |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return result }
                shift += 7
                if shift > 63 { return nil }
            }
            return nil
        }
        var strings: [UInt64: String] = [:]
        while index < bytes.count {
            guard let key = readVarint() else { return nil }
            switch key & 7 {
            case 0: guard readVarint() != nil else { return nil }
            case 2:
                guard let length = readVarint(), index + Int(length) <= bytes.count else { return nil }
                strings[key >> 3] = String(decoding: bytes[index..<index + Int(length)], as: UTF8.self)
                index += Int(length)
            default: return nil
            }
        }
        guard let source = strings[2], let namespace = strings[4], let payload = strings[6] else { return nil }
        return (source, namespace, payload)
    }
}
#endif
