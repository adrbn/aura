import Foundation
import SwiftUI
import CryptoKit
import Security

// MARK: - Server Config

/// Which servers are being reached on their home-network address right now. Decided by
/// each connection check (`ServerManager.testConnection`), read by `ServerConfig.baseURL`
/// from any thread.
enum ServerAddress {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var local: Set<UUID> = []

    static func isLocal(_ id: UUID) -> Bool { lock.withLock { local.contains(id) } }

    static func setLocal(_ isLocal: Bool, for id: UUID) {
        lock.withLock { if isLocal { local.insert(id) } else { local.remove(id) } }
    }

    /// A typed address with its scheme: http:// on the home network or over Tailscale, where a
    /// server rarely has a certificate, https:// everywhere else. A typed scheme is kept.
    static func completed(_ typed: String) -> String {
        let address = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.contains("://") else { return address }
        return (isPlain(address) ? "http://" : "https://") + address
    }

    /// Signs in to a server just typed in. Returns it with the address that answered, or nil
    /// when it refuses the account. An http:// that `completed` guessed and that no music
    /// server answers is followed by https://, for the home server that does have a certificate.
    static func signIn(
        _ server: ServerConfig, typed: String,
        ping: (ServerConfig) async throws -> Bool = { try await SubsonicClient.shared.ping(server: $0, timeout: 10) }
    ) async throws -> ServerConfig? {
        do {
            return try await ping(server) ? server : nil
        } catch {
            guard let secure = secured(server, typed: typed, after: error) else { throw error }
            ServerTrust.allow(secure)
            do {
                return try await ping(secure) ? secure : nil
            } catch let second {
                // Worth telling only when something answered in https://, a certificate to
                // trust for instance. Otherwise the first try says what is wrong.
                if let code = (second as? URLError)?.code,
                   noAnswer.contains(code) || code == .secureConnectionFailed || code == .networkConnectionLost { throw error }
                throw second
            }
        }
    }

    private static let noAnswer: Set<URLError.Code> = [
        .timedOut, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .notConnectedToInternet,
    ]

    private static func secured(_ server: ServerConfig, typed: String, after error: Error) -> ServerConfig? {
        guard !typed.contains("://"), server.url.hasPrefix("http://") else { return nil }
        // Nothing answers on the port that was typed: https:// would use the same one.
        if URLComponents(string: server.url)?.port != nil, let code = (error as? URLError)?.code,
           noAnswer.contains(code) { return nil }
        var secure = server
        secure.url = "https://" + server.url.dropFirst("http://".count)
        return secure
    }

    private static func isPlain(_ address: String) -> Bool {
        guard let parts = URLComponents(string: "http://" + address), let host = parts.host?.lowercased(),
              ![443, 8443].contains(parts.port) else { return false }
        if [".local", ".lan", ".home", ".home.arpa", ".internal"].contains(where: host.hasSuffix) { return true }
        // Without a port, a Tailscale name is served with Tailscale's own certificate, and a
        // single word is an address still being typed.
        if host.hasSuffix(".ts.net") || !host.contains(".") { return parts.port != nil }
        let numbers = host.split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
        guard numbers.count == 4, let a = numbers[0], let b = numbers[1],
              numbers[2] != nil, numbers[3] != nil else { return false }
        return a == 10 || a == 127 || (a == 192 && b == 168) || (a == 172 && (16...31).contains(b))
            || (a == 169 && b == 254) || (a == 100 && (64...127).contains(b))
    }
}

struct ServerConfig: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var url: String
    var username: String
    var password: String
    var friendlyName: String
    /// A second address for the same server on the home network (LAN). While it answers,
    /// it is used instead of `url`; see `ServerAddress`.
    var localURL: String?
    /// Headers sent with every request to this server, for a reverse proxy or a sign-in
    /// gateway in front of it. Kept in the Keychain beside the password: they often carry
    /// a token. See `ServerHeaders`.
    var headers: [String: String] = [:]
    /// Signs in with an OpenSubsonic API key (Navidrome 0.65+) instead of a password: the
    /// key is kept where the password would be, and `username` comes from `tokenInfo`.
    var useAPIKey = false
    /// SHA-256 of a certificate the system refused (self-signed, or for another name) that
    /// the user chose to trust when signing in. Only that exact certificate is accepted on
    /// this server's addresses; see `ServerTrust`.
    var trustedCertificate: String?
    /// A client certificate (mutual TLS) sent when this server's addresses ask for one; the
    /// identity itself stays in the Keychain. See `ClientCertificate`.
    var clientCertificate: ClientCertificate?

    var baseURL: String {
        let chosen = localURL.flatMap { !$0.isEmpty && ServerAddress.isLocal(id) ? $0 : nil } ?? url
        return chosen.hasSuffix("/") ? String(chosen.dropLast()) : chosen
    }

    enum CodingKeys: String, CodingKey {
        case id, url, username, friendlyName, localURL, useAPIKey, trustedCertificate, clientCertificate
    }

    private enum LegacyCodingKeys: String, CodingKey {
        case password
    }

    init(id: UUID = UUID(), url: String, username: String, password: String, friendlyName: String) {
        self.id = id
        self.url = url
        self.username = username
        self.password = password
        self.friendlyName = friendlyName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        url = try c.decode(String.self, forKey: .url)
        username = try c.decode(String.self, forKey: .username)
        friendlyName = try c.decode(String.self, forKey: .friendlyName)
        localURL = try c.decodeIfPresent(String.self, forKey: .localURL)
        useAPIKey = try c.decodeIfPresent(Bool.self, forKey: .useAPIKey) ?? false
        trustedCertificate = try c.decodeIfPresent(String.self, forKey: .trustedCertificate)
        clientCertificate = try? c.decodeIfPresent(ClientCertificate.self, forKey: .clientCertificate)
        // Load from Keychain; fall back to legacy JSON field for migration
        let legacy = try decoder.container(keyedBy: LegacyCodingKeys.self)
        if let keychainPw = KeychainHelper.loadPassword(for: id.uuidString), !keychainPw.isEmpty {
            password = keychainPw
        } else if let legacyPw = try legacy.decodeIfPresent(String.self, forKey: .password), !legacyPw.isEmpty {
            password = legacyPw
            // Migrate to Keychain
            KeychainHelper.save(password: legacyPw, for: id.uuidString)
        } else {
            password = ""
        }
        headers = KeychainHelper.loadPassword(for: Self.headersKey(id))
            .flatMap { try? JSONDecoder().decode([String: String].self, from: Data($0.utf8)) } ?? [:]
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(url, forKey: .url)
        try c.encode(username, forKey: .username)
        try c.encode(friendlyName, forKey: .friendlyName)
        try c.encodeIfPresent(localURL, forKey: .localURL)
        if useAPIKey { try c.encode(true, forKey: .useAPIKey) }
        try c.encodeIfPresent(trustedCertificate, forKey: .trustedCertificate)
        try c.encodeIfPresent(clientCertificate, forKey: .clientCertificate)
        // Don't encode password to JSON — it's in Keychain
        KeychainHelper.save(password: password, for: id.uuidString)
        if let data = try? JSONEncoder().encode(headers), !headers.isEmpty {
            KeychainHelper.save(password: String(decoding: data, as: UTF8.self), for: Self.headersKey(id))
        } else {
            KeychainHelper.delete(for: Self.headersKey(id))
        }
    }

    static func headersKey(_ id: UUID) -> String { id.uuidString + ".headers" }
}

/// The custom headers of every saved server, by address, so a request reaching one of them
/// carries them whichever part of the app made it: the API, streams, covers, downloads.
/// Rebuilt whenever the servers are loaded or saved; read from any thread.
enum ServerHeaders {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var byOrigin: [String: [String: String]] = [:]

    static func update(_ servers: [ServerConfig]) {
        var table: [String: [String: String]] = [:]
        for server in servers where !server.headers.isEmpty {
            for address in [server.url, server.localURL].compactMap({ $0 }) {
                if let key = origin(of: address) { table[key] = server.headers }
            }
        }
        lock.withLock { byOrigin = table }
    }

    /// `server`'s own headers when given (a server still being added isn't saved yet),
    /// else those of whichever saved server `url` points at.
    static func headers(for url: URL, server: ServerConfig? = nil) -> [String: String] {
        if let server, !server.headers.isEmpty { return server.headers }
        guard let key = origin(of: url.absoluteString) else { return [:] }
        return lock.withLock { byOrigin[key] } ?? [:]
    }

    static func request(_ url: URL, server: ServerConfig? = nil) -> URLRequest {
        var request = URLRequest(url: url)
        for (name, value) in headers(for: url, server: server) {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return request
    }

    /// AVPlayer takes headers as an asset option rather than on a request.
    static func assetOptions(for url: URL) -> [String: Any]? {
        let headers = headers(for: url)
        return headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers]
    }

    /// "Name: value" lines as typed in a server's settings; lines without both are skipped.
    static func parse(_ text: String) -> [String: String] {
        var headers: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if !name.isEmpty, !value.isEmpty { headers[name] = value }
        }
        return headers
    }

    static func text(_ headers: [String: String]) -> String {
        headers.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "\n")
    }

    static func origin(of address: String) -> String? {
        guard let components = URLComponents(string: address), let host = components.host?.lowercased(),
              !host.isEmpty else { return nil }
        let scheme = components.scheme?.lowercased() ?? "http"
        return "\(host):\(components.port ?? (scheme == "https" ? 443 : 80))"
    }
}

/// Certificates the user chose to trust, one per server (issue 63: a free dynamic-DNS name
/// with a self-signed certificate). Trust on first use rather than an off switch: the exact
/// certificate seen at sign-in is pinned by its SHA-256, so any other certificate on that
/// address, or this one on another address, still gets the system's usual check.
/// Rebuilt with `ServerHeaders` whenever the servers change; read from any thread.
enum ServerTrust {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var byOrigin: [String: String] = [:]
    /// Client certificates (mutual TLS) by address, the same way.
    nonisolated(unsafe) private static var clientByOrigin: [String: ClientCertificate] = [:]

    static func update(_ servers: [ServerConfig]) {
        var table: [String: String] = [:]
        var clients: [String: ClientCertificate] = [:]
        for server in servers {
            for origin in origins(of: server) {
                if let pinned = server.trustedCertificate { table[origin] = pinned }
                if let client = server.clientCertificate { clients[origin] = client }
            }
        }
        lock.withLock { byOrigin = table; clientByOrigin = clients }
    }

    /// A server still being added isn't saved yet, so its certificates are let in by hand for
    /// the sign-in that follows; saving it then rebuilds the tables from the saved servers.
    static func allow(_ server: ServerConfig) {
        lock.withLock {
            for origin in origins(of: server) {
                if let pinned = server.trustedCertificate { byOrigin[origin] = pinned }
                if let client = server.clientCertificate { clientByOrigin[origin] = client }
            }
        }
    }

    /// The certificate a sign-in was refused for, when the refusal was about trusting it
    /// rather than about the connection itself: what the user is then asked to trust.
    static func refusedCertificate(in error: Error) -> String? {
        guard let error = error as? URLError,
              [.serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
               .serverCertificateHasBadDate, .serverCertificateNotYetValid].contains(error.code),
              let value = error.userInfo[NSURLErrorFailingURLPeerTrustErrorKey],
              CFGetTypeID(value as CFTypeRef) == SecTrustGetTypeID()
        else { return nil }
        return fingerprint(of: value as! SecTrust)
    }

    /// The SHA-256 of the server's own (leaf) certificate, as "AB:CD:…".
    static func fingerprint(of trust: SecTrust) -> String? {
        guard let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else { return nil }
        return SHA256.hash(data: SecCertificateCopyData(leaf) as Data)
            .map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    /// Accepts the pinned certificate on its own address; everything else, including every
    /// server with nothing pinned, goes through the system's check untouched.
    /// A server asking for a client certificate gets the one saved for its address, if any.
    static func answer(_ challenge: URLAuthenticationChallenge) -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        let space = challenge.protectionSpace
        let origin = "\(space.host.lowercased()):\(space.port > 0 ? space.port : 443)"
        if space.authenticationMethod == NSURLAuthenticationMethodClientCertificate {
            guard let identity = lock.withLock({ clientByOrigin[origin] })?.identity
            else { return (.performDefaultHandling, nil) }
            return (.useCredential, URLCredential(identity: identity, certificates: nil, persistence: .forSession))
        }
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = space.serverTrust,
              let pinned = lock.withLock({ byOrigin[origin] }),
              fingerprint(of: trust) == pinned
        else { return (.performDefaultHandling, nil) }
        return (.useCredential, URLCredential(trust: trust))
    }

    /// Whether `url` points at an address with a pinned certificate or a client certificate:
    /// the player then needs `Delegate` to answer for it.
    static func pins(_ url: URL) -> Bool {
        guard let origin = ServerHeaders.origin(of: url.absoluteString) else { return false }
        return lock.withLock { byOrigin[origin] != nil || clientByOrigin[origin] != nil }
    }

    private static func origins(of server: ServerConfig) -> [String] {
        [server.url, server.localURL].compactMap { $0 }.compactMap(ServerHeaders.origin(of:))
    }

    /// Given to every session that talks to the servers. URLSession keeps its delegate, so
    /// one shared instance lives as long as the app.
    final class Delegate: NSObject, URLSessionDelegate {
        static let shared = Delegate()

        func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            let (disposition, credential) = ServerTrust.answer(challenge)
            completionHandler(disposition, credential)
        }
    }

    /// Stands in for `URLSession.shared` on requests to a server: the same defaults, plus
    /// the pinned certificates.
    static let session = URLSession(configuration: .default, delegate: Delegate.shared, delegateQueue: nil)
}

// MARK: - App Settings

@Observable
final class AppSettings {
    static let shared = AppSettings()

    var tabOrder: [TabItem] = TabItem.defaultOrder
    var pinnedPlaylistIds: Set<String> = []
    var pinnedPlaylistOrder: [String] = []
    var streamingQuality: StreamingQuality = .high
    /// The quality on cellular data and personal hotspots; nil streams as on Wi-Fi.
    var cellularQuality: StreamingQuality? = nil
    /// What the server converts to when a quality below Lossless asks for it.
    var transcodeFormat: TranscodeFormat = .mp3
    var maxBitRate: Int = 320
    var cacheEnabled: Bool = true
    var cacheMaxSize: Int = 2048 // MB
    var scrobbleEnabled: Bool = true
    var scrobbleThreshold: Double = 0.5
    var replayGain: Bool = false
    /// Seconds the end of a song overlaps the start of the next; 0 plays them gapless.
    var crossfadeSeconds: Double = 0
    var downloadQuality: DownloadQuality = .high
    /// What songs kept on the Apple Watch are converted to: small, for its storage.
    var watchQuality: DownloadQuality = .low
    /// Offline mode as switched on, by hand or by the app, and saved with the settings.
    var offlineChosen: Bool = false
    /// THE answer to "only what's on this iPhone?", read by everything that asks: offline
    /// mode, or no server at all (issue 67), which is the offline app on the imported songs.
    /// Setting it sets the switch; with no server it reads true whatever the switch says.
    var offlineMode: Bool {
        get { offlineChosen || !ServerManager.shared.hasServer }
        set { offlineChosen = newValue }
    }
    var betaFeaturesEnabled: Bool = false
    var externalServiceURL: String = "127.0.0.1"
    var externalServicePort: Int = 5030
    var slskdUsername: String = "slskd"
    /// Kept in the Keychain, never in UserDefaults — `save()`/`load()` handle the sync.
    var slskdPassword: String = ""
    var showStatsOnHome: Bool = true
    var homeTitleStyle: HomeTitleStyle = .server
    /// What Home says on top when its title is set to Custom.
    var homeCustomTitle: String = ""
    var listDensity: ListDensity = .normal
    var appLanguage: AppLanguage = .english
    var showUpNext: Bool = true
    var appAccentColor: AppAccentColor = .pink
    var activeTheme: AppTheme = .standard
    /// Dark by default. Aura is a dark-first app — the artwork canvas and Now Playing are
    /// always dark — so following a light system appearance made
    /// the app disagree with itself. Users who prefer Light or System still get their
    /// stored choice back; this only changes what a fresh install starts on.
    var appearanceMode: AppearanceMode = .dark
    /// Which full-screen player opens from the mini player.
    var fullPlayerStyle: FullPlayerStyle = .aura
    var eqPreset: EQPreset = .flat
    /// The curve behind Custom: ten parametric bands.
    var eqCustom: EQCurve = .flat
    /// Saved curves, AutoEq headphone profiles mostly.
    var eqProfiles: [EQProfile] = []
    /// The profile playing, over the preset; nil plays the preset.
    var eqProfileID: UUID?
    /// The profile each audio output gets, by `AudioOutput.id`.
    var eqOutputProfiles: [String: UUID] = [:]
    /// Folders the app is limited to on each server, by the server's id: one server's folder
    /// numbers mean nothing on another.
    var musicFolderIdsByServer: [String: [Int]] = [:]

    func musicFolderIds(for serverId: UUID) -> [Int] { musicFolderIdsByServer[serverId.uuidString] ?? [] }

    /// Those of the server in use; empty means every folder. Navidrome takes the
    /// `musicFolderId` parameter several times, so any subset can be shown at once.
    /// Setting it saves it and rebuilds what was made from the folders before.
    var selectedMusicFolderIds: [Int] {
        get { ServerManager.shared.currentServer.map { musicFolderIds(for: $0.id) } ?? [] }
        set {
            guard let serverId = ServerManager.shared.currentServer?.id,
                  newValue != musicFolderIds(for: serverId) else { return }
            musicFolderIdsByServer[serverId.uuidString] = newValue
            save()
            Task { @MainActor in
                #if os(iOS)
                SongsCache.shared.invalidateAll()
                #endif
                LibraryIndex.shared.foldersChanged()
                await MixGenerator.shared.foldersChanged()
            }
        }
    }

    /// One list served every server at first: it goes to the server in use, the one it was
    /// showing. -1 in the oldest setting meant "all folders".
    static func foldersByServer(shared: [Int]?, oldest: Int?, current: UUID?) -> [String: [Int]] {
        let ids = shared ?? oldest.flatMap { $0 == -1 ? nil : [$0] } ?? []
        guard let current, !ids.isEmpty else { return [:] }
        return [current.uuidString: ids]
    }

    /// What a page shows belongs to: the server in use and its chosen folders.
    var libraryKey: String { "\(ServerManager.shared.currentServer?.id.uuidString ?? "")|\(selectedMusicFolderIds)" }
    var enabledLibraryCategories: [LibraryCategory] = LibraryCategory.defaultEnabled
    var showPlayCounts: Bool = false
    /// A small heart on the favorites, in every list of songs.
    var showSongHearts: Bool = true
    /// The song's format between the two times of the player.
    var showSongQuality: Bool = true
    var homeSectionOrder: [HomeSection] = HomeSection.defaultOrder
    /// Display typeface for the wordmark and big titles. Vavin Condensed is the app's
    /// face; `resolved` falls back to it when a stored choice isn't bundled in this build —
    /// which is what happens to the dev-only faces in a shipping one.
    var displayFont: DisplayFont = .vavinCondensed

    /// Manual lyrics timing correction, in seconds. Negative shows words earlier.
    ///
    /// The automatic output-latency compensation gets the route right but not the last
    /// tenth of a second: AVPlayer already absorbs part of that delay, and the sources
    /// themselves vary. One knob, set once.
    var lyricsOffset: Double = 0

    /// Highlight lyrics word by word inside the current line. Uses the server's own cue
    /// timings when it publishes them, and interpolates from the line duration otherwise —
    /// see `LyricWordTiming`. On by default; the toggle exists because the interpolated
    /// case is inferred rather than measured.
    var betaKaraokeLyrics: Bool = true

    /// ALPHA — Now Playing hides its options bar behind a small glass handle, so the
    /// screen stays on the artwork. Tapping the handle reveals the bar for a few seconds.
    var alphaAutoHideToolbar: Bool = false

    /// Turning the phone in Now Playing opens the landscape view (car or desk); on by default.
    var landscapeClockEnabled: Bool = true
    /// The Lock Screen's side buttons go back and forward 15 seconds instead of changing song.
    var lockScreenSkip: Bool = false
    /// The same choice for the player's own buttons (#98).
    var playerSkip: Bool = false
    /// How far those buttons go, in seconds. Only lengths with a symbol of their own.
    var skipBack: Int = 15
    var skipForward: Int = 15
    static let skipLengths = [5, 10, 15, 30, 45, 60, 75, 90]
    /// "± 15 s", or "− 10 / + 30 s" when the two differ.
    var skipLabel: String { skipBack == skipForward ? "± \(skipBack) s" : "− \(skipBack) / + \(skipForward) s" }
    /// How many of the next songs are fetched whole while one plays, 0 to 5: fewer on a small
    /// data plan, more where the network comes and goes.
    var songsLoadedAhead: Int = 2
    /// The mini player rides in the tab bar (iOS 26.1+), folding in between the first tab
    /// and Search as a list scrolls down, on every iPhone that has it: no longer an option.
    var compactMiniPlayer: Bool {
        #if os(iOS)
        if #available(iOS 26.1, *) { return UIDevice.current.userInterfaceIdiom != .pad }
        #endif
        return false
    }

    /// Last.fm — powers the "Wrapped" retrospective from real long-term scrobble
    /// history. Username is public; the API key lives in the Keychain.
    var lastfmUsername: String = ""
    var lastfmApiKey: String = ""
    var lastfmConfigured: Bool {
        !lastfmUsername.trimmingCharacters(in: .whitespaces).isEmpty && !lastfmApiKey.isEmpty
    }
    /// ListenBrainz — the same Wrapped from its public stats, no key needed. Used when
    /// Last.fm isn't connected (a Last.fm key needs Last.fm Pro from 1 December 2026).
    var listenbrainzUsername: String = ""
    /// Wrapped has an online scrobble history to read, from either service.
    var scrobblesConfigured: Bool {
        lastfmConfigured || !listenbrainzUsername.trimmingCharacters(in: .whitespaces).isEmpty
    }
    /// Whether the Wrapped retrospective surfaces on the Home tab. Off by default —
    /// Wrapped is reached from its explicit entry in Settings, and (when this is on)
    /// only during its seasonal windows. Configuring Last.fm no longer force-shows it.
    var wrappedShowOnHome: Bool = false
    /// Whether the release radar looks up new releases (in Deezer's public catalogue) and
    /// shows them on Home. On by default; off, nothing is sent.
    var radarEnabled: Bool = true
    /// Whether the Library has been given its Radar row once. Remove it, and it stays gone.
    var radarInLibraryOffered: Bool = false
    /// On This iPhone joined the Library's tiles after they were set up: offered once.
    var importTileOffered: Bool = false
    /// Lyrics in another language show a translation under each line, made on the device.
    var translateLyrics: Bool = false
    /// The reader's own accent, as sRGB components, used when `appAccentColor` is `.custom`.
    var customAccentRGB: [Double] = AppAccentColor.defaultCustomRGB

    static let settingsKey = "musika_app_settings"
    private static let slskdKeychainAccount = "slskd-external-service"
    private static let lastfmKeychainAccount = "lastfm-api-key"

    init() { load() }

    func load() {
        if let data = UserDefaults.standard.data(forKey: Self.settingsKey),
           let decoded = try? JSONDecoder().decode(SettingsData.self, from: data) {
            tabOrder = decoded.tabOrder
            pinnedPlaylistIds = decoded.pinnedPlaylistIds
            streamingQuality = decoded.streamingQuality
            maxBitRate = decoded.maxBitRate
            cacheEnabled = decoded.cacheEnabled
            cacheMaxSize = decoded.cacheMaxSize
            scrobbleEnabled = decoded.scrobbleEnabled
            scrobbleThreshold = decoded.scrobbleThreshold
            replayGain = decoded.replayGain
            downloadQuality = decoded.downloadQuality ?? .high
            offlineChosen = decoded.offlineMode ?? false
            betaFeaturesEnabled = decoded.betaFeaturesEnabled ?? false
            externalServiceURL = decoded.externalServiceURL ?? "127.0.0.1"
            externalServicePort = decoded.externalServicePort ?? 5030
            slskdUsername = decoded.slskdUsername ?? "slskd"
            // Migrate a password previously stored in UserDefaults into the Keychain
            // (one-time; the next save() scrubs it from UserDefaults).
            if KeychainHelper.loadPassword(for: Self.slskdKeychainAccount) == nil,
               let legacy = decoded.slskdPassword, !legacy.isEmpty {
                KeychainHelper.save(password: legacy, for: Self.slskdKeychainAccount)
            }
            slskdPassword = KeychainHelper.loadPassword(for: Self.slskdKeychainAccount) ?? ""
            // Migrate: the old SoulSync default port, which slskd — the only service the
            // app speaks to — never listens on.
            if externalServicePort == 8008 {
                externalServicePort = 5030
            }
            showStatsOnHome = decoded.showStatsOnHome ?? true
            homeTitleStyle = decoded.homeTitleStyle ?? (decoded.hideHomeTitle == true ? .none : (decoded.showServerName == false ? .home : .server))
            homeCustomTitle = decoded.homeCustomTitle ?? ""
            listDensity = decoded.listDensity ?? .normal
            pinnedPlaylistOrder = decoded.pinnedPlaylistOrder ?? Array(pinnedPlaylistIds)
            appLanguage = decoded.appLanguage ?? .english
            showUpNext = decoded.showUpNext ?? true
            appAccentColor = decoded.appAccentColor ?? .pink
            activeTheme = decoded.activeTheme ?? .standard
            appearanceMode = decoded.appearanceMode ?? .dark
            fullPlayerStyle = decoded.fullPlayerStyle ?? .aura
            eqPreset = decoded.eqPreset ?? .flat
            // A five-band Custom from before the parametric equalizer is fitted onto the ten bands.
            eqCustom = decoded.eqCustomCurve ?? decoded.eqCustomBands.map(EQCurve.init(legacyGains:)) ?? .flat
            eqProfiles = decoded.eqProfiles ?? []
            eqProfileID = decoded.eqProfileID
            eqOutputProfiles = decoded.eqOutputProfiles ?? [:]
            musicFolderIdsByServer = decoded.musicFolderIdsByServer
                ?? Self.foldersByServer(shared: decoded.selectedMusicFolderIds, oldest: decoded.selectedMusicFolderId,
                                        current: ServerManager.savedCurrentServerId)
            enabledLibraryCategories = decoded.enabledLibraryCategories ?? LibraryCategory.defaultEnabled
            showPlayCounts = decoded.showPlayCounts ?? false
            showSongHearts = decoded.showSongHearts ?? true
            showSongQuality = decoded.showSongQuality ?? true
            let loadedOrder = decoded.homeSectionOrder ?? HomeSection.defaultOrder
            // Migrate: if user has the old CaseIterable default order, switch to new preferred default
            let oldCaseIterableOrder: [HomeSection] = [.upNext, .recentlyPlayed, .recentlyAdded, .frequentlyPlayed, .randomAlbums, .favoriteSongs, .favoriteArtists]
            if loadedOrder == oldCaseIterableOrder {
                homeSectionOrder = HomeSection.defaultOrder
                // Persist the migration
                DispatchQueue.main.async { [self] in self.save() }
            } else {
                homeSectionOrder = loadedOrder
            }
            landscapeClockEnabled = decoded.landscapeClockEnabled ?? true
            lockScreenSkip = decoded.lockScreenSkip ?? false
            playerSkip = decoded.playerSkip ?? false
            skipBack = decoded.skipBack.flatMap { Self.skipLengths.contains($0) ? $0 : nil } ?? 15
            skipForward = decoded.skipForward.flatMap { Self.skipLengths.contains($0) ? $0 : nil } ?? 15
            songsLoadedAhead = decoded.songsLoadedAhead ?? 2
            cellularQuality = decoded.cellularQuality
            transcodeFormat = decoded.transcodeFormat ?? .mp3
            watchQuality = decoded.watchQuality ?? .low
            displayFont = decoded.displayFont ?? .vavinCondensed
            betaKaraokeLyrics = decoded.betaKaraokeLyrics ?? true
            lyricsOffset = decoded.lyricsOffset ?? 0
            alphaAutoHideToolbar = decoded.alphaAutoHideToolbar ?? false
            lastfmUsername = decoded.lastfmUsername ?? ""
            listenbrainzUsername = decoded.listenbrainzUsername ?? ""
            lastfmApiKey = KeychainHelper.loadPassword(for: Self.lastfmKeychainAccount) ?? ""
            wrappedShowOnHome = decoded.wrappedShowOnHome ?? false
            radarEnabled = decoded.radarEnabled ?? true
            radarInLibraryOffered = decoded.radarInLibraryOffered ?? false
            importTileOffered = decoded.importTileOffered ?? false
            translateLyrics = decoded.translateLyrics ?? false
            crossfadeSeconds = decoded.crossfadeSeconds ?? 0
            customAccentRGB = decoded.customAccentRGB.flatMap { $0.count == 3 ? $0 : nil }
                ?? AppAccentColor.defaultCustomRGB
        }
        // The Radar joined the Library's rows after they were set up: offered once, on top.
        if !radarInLibraryOffered {
            if !enabledLibraryCategories.contains(.radar) { enabledLibraryCategories.insert(.radar, at: 0) }
            radarInLibraryOffered = true
        }
        #if os(iOS)
        if !importTileOffered {
            if !enabledLibraryCategories.contains(.onThisIPhone) {
                let after = enabledLibraryCategories.firstIndex(of: .downloaded).map { $0 + 1 }
                enabledLibraryCategories.insert(.onThisIPhone, at: after ?? enabledLibraryCategories.count)
            }
            importTileOffered = true
        }
        #endif
    }

    func save() {
        let data = SettingsData(
            tabOrder: tabOrder, pinnedPlaylistIds: pinnedPlaylistIds,
            streamingQuality: streamingQuality, maxBitRate: maxBitRate,
            cacheEnabled: cacheEnabled, cacheMaxSize: cacheMaxSize,
            scrobbleEnabled: scrobbleEnabled,
            scrobbleThreshold: scrobbleThreshold, replayGain: replayGain,
            downloadQuality: downloadQuality, offlineMode: offlineChosen,
            betaFeaturesEnabled: betaFeaturesEnabled,
            externalServiceURL: externalServiceURL,
            externalServicePort: externalServicePort,
            slskdUsername: slskdUsername,
            slskdPassword: "", // never persisted to UserDefaults — lives in the Keychain
            showStatsOnHome: showStatsOnHome,
            homeTitleStyle: homeTitleStyle,
            homeCustomTitle: homeCustomTitle,
            listDensity: listDensity,
            pinnedPlaylistOrder: pinnedPlaylistOrder,
            appLanguage: appLanguage,
            showUpNext: showUpNext,
            appAccentColor: appAccentColor,
            activeTheme: activeTheme,
            appearanceMode: appearanceMode,
            fullPlayerStyle: fullPlayerStyle,
            eqPreset: eqPreset,
            eqCustomBands: nil,
            eqCustomCurve: eqCustom,
            eqProfiles: eqProfiles,
            eqProfileID: eqProfileID,
            eqOutputProfiles: eqOutputProfiles,
            musicFolderIdsByServer: musicFolderIdsByServer,
            enabledLibraryCategories: enabledLibraryCategories,
            showPlayCounts: showPlayCounts,
            showSongHearts: showSongHearts,
            showSongQuality: showSongQuality,
            homeSectionOrder: homeSectionOrder,
            landscapeClockEnabled: landscapeClockEnabled,
            lockScreenSkip: lockScreenSkip,
            playerSkip: playerSkip,
            skipBack: skipBack,
            skipForward: skipForward,
            songsLoadedAhead: songsLoadedAhead,
            cellularQuality: cellularQuality,
            displayFont: displayFont,
            betaKaraokeLyrics: betaKaraokeLyrics,
            lyricsOffset: lyricsOffset,
            alphaAutoHideToolbar: alphaAutoHideToolbar,
            lastfmUsername: lastfmUsername,
            wrappedShowOnHome: wrappedShowOnHome,
            radarEnabled: radarEnabled,
            radarInLibraryOffered: radarInLibraryOffered,
            importTileOffered: importTileOffered,
            translateLyrics: translateLyrics,
            customAccentRGB: customAccentRGB,
            crossfadeSeconds: crossfadeSeconds,
            listenbrainzUsername: listenbrainzUsername,
            transcodeFormat: transcodeFormat,
            watchQuality: watchQuality
        )
        if let encoded = try? JSONEncoder().encode(data) {
            UserDefaults.standard.set(encoded, forKey: Self.settingsKey)
        }
        // Password is kept out of the snapshot above — sync it to the Keychain.
        if slskdPassword.isEmpty {
            KeychainHelper.delete(for: Self.slskdKeychainAccount)
        } else {
            KeychainHelper.save(password: slskdPassword, for: Self.slskdKeychainAccount)
        }
        // Last.fm API key likewise lives only in the Keychain.
        if lastfmApiKey.isEmpty {
            KeychainHelper.delete(for: Self.lastfmKeychainAccount)
        } else {
            KeychainHelper.save(password: lastfmApiKey, for: Self.lastfmKeychainAccount)
        }
    }

    func togglePin(playlistId: String) {
        if pinnedPlaylistIds.contains(playlistId) {
            pinnedPlaylistIds.remove(playlistId)
            pinnedPlaylistOrder.removeAll { $0 == playlistId }
        } else {
            pinnedPlaylistIds.insert(playlistId)
            pinnedPlaylistOrder.append(playlistId)
        }
        save()
        // Pins always travel between devices; the rest does when `SettingsSync` is on. Hopped
        // onto the main actor because AppSettings itself is not isolated to one.
        Task { @MainActor in PinSync.shared.push() }
    }

    func movePinnedPlaylist(from source: IndexSet, to destination: Int) {
        pinnedPlaylistOrder.move(fromOffsets: source, toOffset: destination)
        save()
        Task { @MainActor in PinSync.shared.push() }
    }

    func isPinned(_ playlistId: String) -> Bool {
        pinnedPlaylistIds.contains(playlistId)
    }
}

struct SettingsData: Codable {
    var tabOrder: [TabItem]
    var pinnedPlaylistIds: Set<String>
    var streamingQuality: StreamingQuality
    var maxBitRate: Int
    var cacheEnabled: Bool
    var cacheMaxSize: Int
    var scrobbleEnabled: Bool
    var scrobbleThreshold: Double
    var replayGain: Bool
    var downloadQuality: DownloadQuality?
    var offlineMode: Bool?
    var betaFeaturesEnabled: Bool?
    var externalServiceURL: String?
    var externalServicePort: Int?
    var slskdUsername: String?
    var slskdPassword: String?
    var showStatsOnHome: Bool?
    var showServerName: Bool?
    var hideHomeTitle: Bool?
    var homeTitleStyle: HomeTitleStyle?
    var homeCustomTitle: String?
    var listDensity: ListDensity?
    var pinnedPlaylistOrder: [String]?
    var appLanguage: AppLanguage?
    var showUpNext: Bool?
    var appAccentColor: AppAccentColor?
    var activeTheme: AppTheme?
    var appearanceMode: AppearanceMode?
    var fullPlayerStyle: FullPlayerStyle?
    var eqPreset: EQPreset?
    /// The five-band Custom, read once to migrate it and no longer written.
    var eqCustomBands: [Float]?
    var eqCustomCurve: EQCurve?
    var eqProfiles: [EQProfile]?
    var eqProfileID: UUID?
    var eqOutputProfiles: [String: UUID]?
    var selectedMusicFolderId: Int?
    var selectedMusicFolderIds: [Int]?
    var musicFolderIdsByServer: [String: [Int]]?
    var enabledLibraryCategories: [LibraryCategory]?
    var showPlayCounts: Bool?
    var showSongHearts: Bool?
    var showSongQuality: Bool?
    var homeSectionOrder: [HomeSection]?
    var landscapeClockEnabled: Bool?
    var lockScreenSkip: Bool?
    var playerSkip: Bool?
    var skipBack: Int?
    var skipForward: Int?
    var songsLoadedAhead: Int?
    var cellularQuality: StreamingQuality?
    var displayFont: DisplayFont?
    var betaKaraokeLyrics: Bool?
    var lyricsOffset: Double?
    var alphaAutoHideToolbar: Bool?
    var lastfmUsername: String?
    var wrappedShowOnHome: Bool?
    var radarEnabled: Bool?
    var radarInLibraryOffered: Bool?
    var importTileOffered: Bool?
    var translateLyrics: Bool?
    var customAccentRGB: [Double]?
    var crossfadeSeconds: Double?
    var listenbrainzUsername: String?
    var transcodeFormat: TranscodeFormat?
    var watchQuality: DownloadQuality?
}

/// Which full-screen player the app presents.
enum FullPlayerStyle: String, Codable, CaseIterable {
    case aura = "Aura"
    case appy = "Appy"
}

enum AppAccentColor: String, Codable, CaseIterable {
    case pink = "Pink"
    case red = "Red"
    case orange = "Orange"
    case yellow = "Yellow"
    case green = "Green"
    case teal = "Teal"
    case blue = "Blue"
    case indigo = "Indigo"
    case purple = "Purple"
    /// The system grey: neutral, like Apple's own graphite.
    case graphite = "Graphite"
    /// No colour at all: white on Aura's dark pages, black on light ones.
    case mono = "Mono"
    /// Any colour, picked with the system colour picker.
    case custom = "Custom"

    /// The ready-made accents, without `custom`.
    static var presets: [AppAccentColor] { allCases.filter { $0 != .custom } }

    /// Where the picker opens the first time: Aura's own pink.
    static let defaultCustomRGB: [Double] = [1.0, 0.18, 0.33]

    var color: Color {
        switch self {
        case .custom:
            let rgb = AppSettings.shared.customAccentRGB
            return Color(.sRGB, red: rgb[0], green: rgb[1], blue: rgb[2])
        case .pink: return .pink
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .teal: return .teal
        case .blue: return .blue
        case .indigo: return .indigo
        case .purple: return .purple
        case .graphite: return .gray
        case .mono:
            #if canImport(UIKit)
            return Color(UIColor { $0.userInterfaceStyle == .dark ? .white : .black })
            #else
            return Color(nsColor: NSColor(name: nil) {
                $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .white : .black
            })
            #endif
        }
    }
}

/// Light/dark preference. `.system` follows iOS; the other two pin the whole app.
/// Surfaces that live on top of album artwork (Now Playing, the nightstand clock,
/// the photo viewer) stay dark regardless — they pin their own subtree.
enum AppearanceMode: String, Codable, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    /// `nil` hands control back to iOS.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var icon: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }
}

enum AppTheme: String, Codable, CaseIterable {
    case standard = "Standard"

    var accentColor: Color {
        return AppSettings.shared.appAccentColor.color
    }

    var usePureBlack: Bool {
        return false
    }
}

// MARK: - Accent Color Environment Key

private struct AppAccentColorKey: EnvironmentKey {
    static let defaultValue: Color = .pink
}

extension EnvironmentValues {
    var appAccentColor: Color {
        get { self[AppAccentColorKey.self] }
        set { self[AppAccentColorKey.self] = newValue }
    }
}

extension Color {
    static var appAccent: Color { AppSettings.shared.activeTheme.accentColor }

    /// The title of the song playing: a page tinted by a grey cover marks things in white, as
    /// its other titles are, so there it takes the app's own colour.
    var playing: Color { self == .white ? .appAccent : self }

    /// What reads on a fill of this colour: white, or black when the fill is near white
    /// (the Mono accent on a dark page, a pale custom one), where white content vanished.
    var onFill: Color {
        #if canImport(UIKit)
        Color(UIColor { traits in
            Color.isPale(UIColor(self).resolvedColor(with: traits)) ? .black : .white
        })
        #else
        Color(nsColor: NSColor(name: nil) { _ in
            Color.isPale(NSColor(self).usingColorSpace(.sRGB) ?? .black) ? .black : .white
        })
        #endif
    }

    /// Above this relative luminance, white on the colour stops reading.
    #if canImport(UIKit)
    static func isPale(_ colour: UIColor) -> Bool {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        colour.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return luminance(red, green, blue) > 0.75
    }
    #else
    static func isPale(_ colour: NSColor) -> Bool {
        luminance(colour.redComponent, colour.greenComponent, colour.blueComponent) > 0.75
    }
    #endif

    private static func luminance(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGFloat {
        let linear = [red, green, blue].map { c in c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }
    /// Default page background: WHITE in light, black in dark. Content tabs (Home,
    /// Library, Search, Playlists) use this — they are not grouped lists.
    static var themeBg: Color {
        AppSettings.shared.activeTheme.usePureBlack ? .black : .canvas
    }

    /// The page in dark mode is near-black (#121212, Spotify's canvas) rather than black, so
    /// artwork sits on a surface instead of in a void; cards step up one shade (`card`).
    /// #1C1C1E was tried as the canvas and read too light. Light mode keeps the system white.
    #if canImport(UIKit)
    private static let darkCanvas = UIColor(red: 0x12 / 255, green: 0x12 / 255, blue: 0x12 / 255, alpha: 1)
    /// One step above the dark canvas.
    private static let darkCard = UIColor(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255, alpha: 1)
    #endif

    static let canvas: Color = {
        #if canImport(UIKit)
        return Color(UIColor { $0.userInterfaceStyle == .dark ? darkCanvas : .auraSystemBackground })
        #else
        return Color(nsColor: NSColor(name: nil) {
            $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(red: 0x12 / 255, green: 0x12 / 255, blue: 0x12 / 255, alpha: 1) : .white
        })
        #endif
    }()
    static var themeSecondaryBg: Color {
        AppSettings.shared.activeTheme.usePureBlack ? Color(white: 0.07) : card
    }
    static var themeGroupedBg: Color {
        AppSettings.shared.activeTheme.usePureBlack ? Color(white: 0.07) : groupedCard
    }

    private static let card: Color = {
        #if canImport(UIKit)
        return Color(UIColor { $0.userInterfaceStyle == .dark ? darkCard : .auraSecondarySystemBackground })
        #else
        return .platformSecondaryBackground
        #endif
    }()

    private static let groupedCard: Color = {
        #if canImport(UIKit)
        return Color(UIColor { $0.userInterfaceStyle == .dark ? darkCard : .auraSecondarySystemGroupedBackground })
        #else
        return .platformGroupedBackground
        #endif
    }()
    /// Page background for GROUPED list screens ONLY (Settings). Grey in light, so the
    /// white `themeGroupedBg` rows read as distinct cards — the iOS Settings convention.
    /// Identical to `themeBg` in dark, so Settings sits on the same canvas as every tab.
    static var themeGroupedPageBg: Color {
        AppSettings.shared.activeTheme.usePureBlack ? .black : groupedCanvas
    }

    private static let groupedCanvas: Color = {
        #if canImport(UIKit)
        return Color(UIColor { $0.userInterfaceStyle == .dark ? darkCanvas : .auraSystemGroupedBackground })
        #else
        return .platformGroupedPageBackground
        #endif
    }()

    // MARK: Platform system colours
    //
    // The semantic greys are named after UIKit and have no counterpart of the same name on
    // macOS. AppKit's equivalents are named for what they sit behind — a window, a control,
    // a page — rather than for how they are nested, so the mapping is by role: the plain
    // page background becomes the window's, and the "grouped" backgrounds, which exist on
    // iOS to make list rows read as cards on grey, become AppKit's control and
    // under-page colours.

    static var platformBackground: Color {
        #if canImport(UIKit)
        Color(.auraSystemBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    static var platformSecondaryBackground: Color {
        #if canImport(UIKit)
        Color(.auraSecondarySystemBackground)
        #else
        Color(nsColor: .underPageBackgroundColor)
        #endif
    }

    static var platformGroupedBackground: Color {
        #if canImport(UIKit)
        Color(.auraSecondarySystemGroupedBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }

    static var platformGroupedPageBackground: Color {
        #if canImport(UIKit)
        Color(.auraSystemGroupedBackground)
        #else
        Color(nsColor: .underPageBackgroundColor)
        #endif
    }
}

enum EQPreset: String, Codable, CaseIterable {
    case flat = "Flat"
    case bass = "Bass Boost"
    case treble = "Treble Boost"
    case vocal = "Vocal"
    case rock = "Rock"
    case pop = "Pop"
    case jazz = "Jazz"
    case electronic = "Electronic"
    case classical = "Classical"
    case hiphop = "Hip-Hop"
    case rnb = "R&B"
    case acoustic = "Acoustic"
    case lateNight = "Late Night"
    case loudness = "Loudness"
    case smallSpeakers = "Small Speakers"
    case custom = "Custom"

    /// The preset on the ten parametric bands; Custom is the user's own curve.
    var curve: EQCurve {
        self == .custom ? AppSettings.shared.eqCustom : Self.fittedCurves[self] ?? .flat
    }

    /// Each preset was voiced on the old five bands: fitted once to the ten, so it sounds as before.
    private static let fittedCurves: [EQPreset: EQCurve] = Dictionary(
        uniqueKeysWithValues: allCases.filter { $0 != .custom }.map { ($0, EQCurve(legacyGains: $0.legacyGains)) }
    )

    /// [60Hz, 230Hz, 910Hz, 3.6kHz, 14kHz], peaks of Q 1: the five-band equalizer's presets.
    private var legacyGains: [Float] {
        switch self {
        case .flat, .custom: return [0, 0, 0, 0, 0]
        case .bass:          return [10, 7, 0, -1, -2]
        case .treble:        return [-2, -1, 0, 7, 10]
        case .vocal:         return [-4, 0, 8, 6, 2]
        case .rock:          return [8, 4, -2, 6, 8]
        case .pop:           return [-2, 4, 8, 4, -2]
        case .jazz:          return [6, 2, -2, 2, 6]
        case .electronic:    return [10, 6, 0, 4, 8]
        case .classical:     return [6, 2, 0, 2, 6]
        case .hiphop:        return [10, 8, 2, 0, 4]
        case .rnb:           return [6, 10, 4, -2, 2]
        case .acoustic:      return [4, 2, 0, 4, 4]
        case .lateNight:     return [6, 4, 2, 0, -2]
        case .loudness:      return [8, 4, -4, 4, 2]
        case .smallSpeakers: return [10, 8, 4, 2, 4]
        }
    }
}

/// One parametric filter: a bell, or a shelf below or above its frequency.
struct EQBand: Codable, Hashable {
    enum Kind: String, Codable, CaseIterable {
        case peak, lowShelf, highShelf
    }

    var kind: Kind
    var frequency: Float
    var gain: Float
    var q: Float

    /// "60", "910", "3.6k", "16k".
    var frequencyLabel: String {
        guard frequency >= 1000 else { return String(format: "%.0f", frequency) }
        return String(format: "%.1fk", frequency / 1000).replacingOccurrences(of: ".0k", with: "k")
    }

    /// The biquad's [b0, b1, b2, a1, a2], normalised by a0, as `vDSP_biquad` takes them
    /// (RBJ Audio EQ Cookbook). A flat band, or one past Nyquist, passes the sound unchanged.
    func coefficients(sampleRate: Double) -> [Double] {
        guard gain != 0, Double(frequency) < sampleRate * 0.49, frequency > 0 else { return [1, 0, 0, 0, 0] }
        let A = pow(10.0, Double(gain) / 40.0)
        let w0 = 2.0 * Double.pi * Double(frequency) / sampleRate
        let alpha = sin(w0) / (2.0 * Double(max(q, 0.05)))
        let cosW0 = cos(w0)
        let b0, b1, b2, a0, a1, a2: Double
        switch kind {
        case .peak:
            b0 = 1 + alpha * A; b1 = -2 * cosW0; b2 = 1 - alpha * A
            a0 = 1 + alpha / A; a1 = -2 * cosW0; a2 = 1 - alpha / A
        case .lowShelf:
            let s = 2 * sqrt(A) * alpha
            b0 = A * ((A + 1) - (A - 1) * cosW0 + s)
            b1 = 2 * A * ((A - 1) - (A + 1) * cosW0)
            b2 = A * ((A + 1) - (A - 1) * cosW0 - s)
            a0 = (A + 1) + (A - 1) * cosW0 + s
            a1 = -2 * ((A - 1) + (A + 1) * cosW0)
            a2 = (A + 1) + (A - 1) * cosW0 - s
        case .highShelf:
            let s = 2 * sqrt(A) * alpha
            b0 = A * ((A + 1) + (A - 1) * cosW0 + s)
            b1 = -2 * A * ((A - 1) + (A + 1) * cosW0)
            b2 = A * ((A + 1) + (A - 1) * cosW0 - s)
            a0 = (A + 1) - (A - 1) * cosW0 + s
            a1 = 2 * ((A - 1) - (A + 1) * cosW0)
            a2 = (A + 1) - (A - 1) * cosW0 - s
        }
        return [b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0]
    }

    /// What this band does to `freq`, in dB.
    func responseDB(at freq: Double, sampleRate: Double = 48000) -> Double {
        let c = coefficients(sampleRate: sampleRate)
        let w = 2.0 * Double.pi * freq / sampleRate
        let nRe = c[0] + c[1] * cos(w) + c[2] * cos(2 * w), nIm = -(c[1] * sin(w) + c[2] * sin(2 * w))
        let dRe = 1 + c[3] * cos(w) + c[4] * cos(2 * w), dIm = -(c[3] * sin(w) + c[4] * sin(2 * w))
        return 10 * log10((nRe * nRe + nIm * nIm) / max(dRe * dRe + dIm * dIm, 1e-12))
    }
}

/// A whole equalizer setting: a preamp and its bands, in series.
struct EQCurve: Codable, Hashable {
    var preamp: Float = 0
    var bands: [EQBand]

    /// Ten octave bands at 0 dB: a low shelf, eight bells, a high shelf.
    static let flat = EQCurve(bands: ([32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000] as [Float])
        .enumerated().map { pair -> EQBand in
            let kind: EQBand.Kind = pair.offset == 0 ? .lowShelf : (pair.offset == 9 ? .highShelf : .peak)
            return EQBand(kind: kind, frequency: pair.element, gain: 0, q: kind == .peak ? 1.41 : 0.71)
        })

    var isActive: Bool { preamp != 0 || bands.contains { $0.gain != 0 } }

    /// The bands' summed response at `freq`, in dB, preamp left out.
    func responseDB(at freq: Double) -> Double {
        bands.reduce(0) { $0 + $1.responseDB(at: freq) }
    }

    /// The ten bands set to sound like a curve of the old five-band equalizer, which a
    /// saved Custom or a preset still is: each band nudged in turn until the two curves
    /// meet at its frequency (a shelf is matched further out, where it alone holds).
    init(legacyGains gains: [Float]) {
        self = .flat
        guard gains.count == 5, gains.contains(where: { $0 != 0 }) else { return }
        let old = EQCurve(bands: zip([Float(60), 230, 910, 3600, 14000], gains).map {
            EQBand(kind: .peak, frequency: $0, gain: $1, q: 1)
        })
        let targets: [Double] = bands.map { band in
            switch band.kind {
            case .peak: return Double(band.frequency)
            case .lowShelf: return Double(band.frequency) * 0.625
            case .highShelf: return min(Double(band.frequency) * 1.25, 20000)
            }
        }
        for _ in 0..<40 {
            for i in bands.indices {
                let miss = old.responseDB(at: targets[i]) - responseDB(at: targets[i])
                bands[i].gain += Float(miss) * 0.8
            }
        }
        for i in bands.indices { bands[i].gain = (bands[i].gain * 10).rounded() / 10 }
    }

    init(preamp: Float = 0, bands: [EQBand]) {
        self.preamp = preamp
        self.bands = bands
    }
}

/// A saved curve under a name: an imported AutoEq headphone profile, mostly.
struct EQProfile: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var curve: EQCurve
}

/// An audio output as the equalizer remembers it: `id` is stable (the port's UID on
/// iPhone, the device name on a Mac), `name` is what the user sees.
struct AudioOutput: Equatable {
    let id: String
    let name: String
}

extension AppSettings {
    var eqActiveProfile: EQProfile? { eqProfiles.first { $0.id == eqProfileID } }

    /// What the equalizer plays: the profile in use, else the preset.
    var eqCurve: EQCurve { eqActiveProfile?.curve ?? eqPreset.curve }

    /// A hand edit lands on what is playing: the profile, else Custom, which a preset becomes.
    func setEQCurve(_ curve: EQCurve) {
        if let i = eqProfiles.firstIndex(where: { $0.id == eqProfileID }) {
            eqProfiles[i].curve = curve
        } else {
            eqCustom = curve
            eqPreset = .custom
        }
    }

    /// Saves an imported curve as a profile and puts it on.
    func addEQProfile(name: String, curve: EQCurve) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = EQProfile(name: trimmed.isEmpty ? String(localized: "Headphone profile") : trimmed, curve: curve)
        eqProfiles.append(profile)
        eqProfileID = profile.id
        save()
    }

    func deleteEQProfile(_ id: UUID) {
        eqProfiles.removeAll { $0.id == id }
        eqOutputProfiles = eqOutputProfiles.filter { $0.value != id }
        if eqProfileID == id { eqProfileID = nil }
    }

    /// Picks the profile kept for `outputID`. Leaving for an output with none drops a
    /// profile that belongs to another output, and keeps one chosen by hand. True on a change.
    func eqFollowOutput(_ outputID: String?) -> Bool {
        let kept = outputID.flatMap { eqOutputProfiles[$0] }
        if let kept, kept != eqProfileID, eqProfiles.contains(where: { $0.id == kept }) {
            eqProfileID = kept
            return true
        }
        if kept == nil, let current = eqProfileID, eqOutputProfiles.values.contains(current) {
            eqProfileID = nil
            return true
        }
        return false
    }
}

enum HomeTitleStyle: String, Codable, CaseIterable {
    case server = "Server"
    case home = "Home"
    case custom = "Custom"
    case none = "None"
}

enum TabItem: String, Codable, Identifiable, CaseIterable {
    case home, library, playlists, settings, search

    var id: String { rawValue }

    /// On an iPad, Search leaves the row of named tabs for the magnifier at its end.
    #if os(iOS)
    var role: TabRole? {
        // The compact player folds the bar to the first tab, itself and Search: Search
        // stands apart for it, as an iPad's does.
        self == .search && (UIDevice.current.userInterfaceIdiom == .pad || AppSettings.shared.compactMiniPlayer) ? .search : nil
    }
    #endif

    var title: String {
        switch self {
        case .home: return String(localized: "Home")
        case .library: return String(localized: "Library")
        case .playlists: return String(localized: "Playlists")
        case .settings: return String(localized: "Settings")
        case .search: return String(localized: "Search")
        }
    }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .library: return "square.stack.fill"
        case .playlists: return "music.note.list"
        case .settings: return "gearshape.fill"
        case .search: return "magnifyingglass"
        }
    }

    static var defaultOrder: [TabItem] { [.home, .library, .playlists, .settings, .search] }
}

/// The server's output when it converts. Both play natively; AAC sounds better at the
/// same bit rate. The server needs an `aac` transcoding (Navidrome ships one).
enum TranscodeFormat: String, Codable, CaseIterable {
    case mp3, aac

    var label: String { rawValue.uppercased() }
    /// Raw ADTS AAC from the server keeps `.aac`; AVFoundation plays it by extension.
    var fileExtension: String { rawValue }

    nonisolated static var current: TranscodeFormat { AppSettings.shared.transcodeFormat }
}

/// The raw values are what settings are saved as: they never change.
enum StreamingQuality: String, Codable, CaseIterable {
    case veryLow = "Very Low (96kbps)"
    case low = "Low (128kbps)"
    case medium = "Medium (192kbps)"
    case good = "Good (256kbps)"
    case high = "High (320kbps)"
    case lossless = "Lossless (Original)"

    var bitRate: Int? {
        switch self {
        case .veryLow: return 96
        case .low: return 128
        case .medium: return 192
        case .good: return 256
        case .high: return 320
        case .lossless: return nil
        }
    }

    var label: LocalizedStringKey { bitRate.map { "\($0)kbps" } ?? "Lossless (Original)" }
}

// MARK: - Subsonic Response Types

struct SubsonicResponse<T: Decodable>: Decodable {
    let subsonicResponse: SubsonicResponseBody<T>
    enum CodingKeys: String, CodingKey { case subsonicResponse = "subsonic-response" }
}

struct SubsonicResponseBody<T: Decodable>: Decodable {
    let status: String
    let version: String
    let type: String?
    let serverVersion: String?
    let openSubsonic: Bool?
    let error: SubsonicError?
    enum CodingKeys: String, CodingKey { case status, version, type, serverVersion, openSubsonic, error }
}

struct SubsonicError: Decodable {
    let code: Int
    let message: String
}

// MARK: - Music Models

/// One credited artist, with the id needed to actually go there.
struct GenreRef: Codable, Hashable {
    let name: String

    /// Every genre when the server lists them, else the one it gives.
    static func names(_ all: [GenreRef]?, or one: String?) -> [String] {
        if let all, !all.isEmpty { return all.map(\.name).filter { !$0.isEmpty } }
        return [one].compactMap { $0 }.filter { !$0.isEmpty }
    }
}

struct ArtistRef: Codable, Hashable, Identifiable {
    let id: String
    let name: String

    /// The id, when the library knows the artist: one found only on Deezer has none.
    var libraryId: String? { id.isEmpty || id.hasPrefix(Self.deezerPrefix) ? nil : id }

    /// Marks the id of an artist the radar follows who isn't in the library yet.
    static let deezerPrefix = "dz:"

    /// The credits the library can open, each once, in the server's order.
    static func openable(_ refs: [ArtistRef]?) -> [ArtistRef] {
        var seen = Set<String>()
        return (refs ?? []).filter { $0.libraryId != nil && seen.insert($0.id).inserted }
    }
}

/// OpenSubsonic: someone credited on a song in a role from the tags ("composer",
/// "lyricist", "performer" with the instrument as `subRole`…). Every field optional so a
/// server that shapes it differently costs the credit, never the song.
struct SongContributor: Codable, Hashable {
    let role: String?
    let subRole: String?
    let artist: ArtistRef?
}

/// A song's ReplayGain values from the server, in dB (gains) and linear full scale
/// (peaks).
///
/// Decoded leniently, on purpose. It rides inside every song the server sends, so a
/// server that shapes it differently must cost the gain and never the song: a strict
/// decode that threw here would take the whole list of songs down with it.
struct ReplayGainInfo: Codable, Hashable {
    var trackGain: Double?
    var albumGain: Double?
    var trackPeak: Double?
    var albumPeak: Double?

    private enum CodingKeys: String, CodingKey {
        case trackGain, albumGain, trackPeak, albumPeak
    }

    init(from decoder: Decoder) {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        trackGain = try? c.decodeIfPresent(Double.self, forKey: .trackGain)
        albumGain = try? c.decodeIfPresent(Double.self, forKey: .albumGain)
        trackPeak = try? c.decodeIfPresent(Double.self, forKey: .trackPeak)
        albumPeak = try? c.decodeIfPresent(Double.self, forKey: .albumPeak)
    }
}

extension String {
    /// A server credit as shown: Navidrome joins artists with " • " ("A • B"), the app
    /// shows "A, B". Display only; the stored credit keeps its dots for parsing.
    var displayCredit: String {
        replacingOccurrences(of: " • ", with: ", ")
    }
}

/// "(feat. X)" read out of a title, for display only: the title without it, and the
/// guests the artist line doesn't name yet. Tags, search and scrobbles keep the real title.
extension Song {
    private static let featPatterns: [NSRegularExpression] = [
        "\\s*[(\\[](?:feat\\.?|ft\\.?|featuring)\\s+([^)\\]]+)[)\\]]",
        // Without brackets, the guests stop at the next ones: "Pray ft. Kameron (Blanke Remix)"
        // is still a remix. And not in "Artist feat. Guest - Song", which would lose its name.
        "\\s+(?:feat\\.?|ft\\.?|featuring)\\s+((?:(?!- )[^()\\[\\]])+?)(?=\\s*[(\\[]|$)",
    ].compactMap { try? NSRegularExpression(pattern: $0, options: .caseInsensitive) }

    private var featSplit: (title: String, guests: [String]) {
        guard !isStation, !isPodcast else { return (title, []) }
        for regex in Self.featPatterns {
            let ns = NSRange(title.startIndex..., in: title)
            guard let match = regex.firstMatch(in: title, range: ns),
                  let whole = Range(match.range, in: title), let names = Range(match.range(at: 1), in: title)
            else { continue }
            let cleaned = title.replacingCharacters(in: whole, with: "").trimmingCharacters(in: .whitespaces)
            guard !cleaned.isEmpty else { return (title, []) }
            let artistLine = artist ?? ""
            // Not before "the": "King Gizzard & the Lizard Wizard" and "Tyler, the Creator"
            // are one guest each.
            let guests = String(title[names])
                .replacingOccurrences(of: "\\s*(?:,|\\s(?:&|and|x)\\s)(?!\\s*the\\s)", with: "\n",
                                      options: [.regularExpression, .caseInsensitive])
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { guest in
                    // Whole names: "Ye" isn't named by "Kanye West".
                    let name = "(?<!\\w)\(NSRegularExpression.escapedPattern(for: guest))(?!\\w)"
                    return !guest.isEmpty && artistLine.range(of: name, options: [.regularExpression, .caseInsensitive]) == nil
                }
            return (cleaned, guests)
        }
        return (title, [])
    }

    /// The title without its "(feat. X)": the guests go to the artist line.
    var displayTitle: String { featSplit.title }

    /// The guests the title names and the artist line doesn't.
    var titleGuests: [String] { featSplit.guests }

    /// The artist line with the title's guests added, joined as the server joins credits.
    var displayArtist: String? {
        let guests = featSplit.guests
        guard !guests.isEmpty else { return artist }
        return ([artist].compactMap { $0 } + guests).joined(separator: " • ")
    }
}

struct Song: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let album: String?
    let artist: String?
    let albumId: String?
    let artistId: String?
    /// OpenSubsonic's per-artist credits. `artist` is one string with every name run
    /// together and `artistId` points at only the first of them, so a collaboration cannot
    /// be navigated from those two alone. Servers below the extension omit this, hence the
    /// default — see `creditedArtists` for the fallback.
    var artists: [ArtistRef]?
    let track: Int?
    /// Which disc of a multi-disc release the song is on.
    var discNumber: Int? = nil
    let year: Int?
    let genre: String?
    let coverArt: String?
    let duration: Int?
    let bitRate: Int?
    /// The file's own sample rate (OpenSubsonic), asked of the output so a USB DAC plays it
    /// at that rate instead of everything going through 48 kHz.
    var samplingRate: Int? = nil
    /// OpenSubsonic: the bits of each sample.
    var bitDepth: Int? = nil
    let suffix: String?
    let contentType: String?
    let isDir: Bool?
    var starred: String?
    /// When the song was last played (OpenSubsonic; Navidrome sends it).
    var played: String? = nil
    let size: Int?
    var path: String?
    let playCount: Int?
    let mediaType: String?  // OpenSubsonic extension
    let explicit: Bool?     // OpenSubsonic: explicit content flag (proposed)
    let created: String?    // ISO 8601 date when song was added to server
    /// OpenSubsonic loudness data. Absent on servers below the extension and on songs
    /// whose files carry no ReplayGain tags — see `AudioPlayer.replayGainFactor`.
    var replayGain: ReplayGainInfo? = nil
    /// The user's 1–5 rating on the server, absent when unrated. One set in Aura shows
    /// through `SongRatings` before the server has it.
    var userRating: Int? = nil
    /// A song not on the server — a new release's track, from the radar — carries the
    /// address of its thirty-second preview here. Nothing about it can be asked of the
    /// server or told to it: no stream, no star, no scrobble, no lyrics by id.
    var preview: String? = nil
    /// OpenSubsonic: the title to sort by, from the files' titlesort tag.
    var sortName: String? = nil
    /// OpenSubsonic: beats per minute, from the files' BPM tag; 0 or absent when untagged.
    var bpm: Int? = nil
    /// OpenSubsonic: the album's own artists, each with an id.
    var albumArtists: [ArtistRef]? = nil
    /// OpenSubsonic: everyone credited in a role (composer, lyricist, producer…).
    var contributors: [SongContributor]? = nil
    /// OpenSubsonic: every genre of the file; `genre` is only the first of them.
    var genres: [GenreRef]? = nil

    var genreNames: [String] { GenreRef.names(genres, or: genre) }

    /// The file's quality in a few letters: "FLAC 44/16", "MP3 320".
    var fileFormat: String? {
        guard let suffix = suffix?.lowercased(), !suffix.isEmpty else { return nil }
        // An .m4a is AAC or ALAC, and Navidrome gives both a bit depth: the bitrate tells.
        let isALAC = ["m4a", "mp4", "alac"].contains(suffix) && (bitRate ?? 0) > 600
        let name = isALAC ? "ALAC" : suffix == "m4a" || suffix == "mp4" ? "AAC" : suffix.uppercased()
        guard isALAC || ["flac", "alac", "wav", "aif", "aiff", "ape", "wv"].contains(suffix) else {
            return [name, bitRate.flatMap { $0 > 0 ? "\($0)" : nil }].compactMap { $0 }.joined(separator: " ")
        }
        guard let rate = samplingRate, rate > 0 else { return name }
        guard let bits = bitDepth, bits > 0 else { return "\(name) \(rate / 1000) kHz" }
        return "\(name) \(rate / 1000)/\(bits)"
    }

    /// Whether the files credit this person in any role: composer, producer, performer…
    func involves(_ artistId: String) -> Bool {
        contributors?.contains { $0.artist?.id == artistId } == true
    }

    var isExplicit: Bool { explicit == true }
    /// What alphabetical lists sort on: the sort tag when the files carry one.
    var sortKey: String { sortName.flatMap { $0.isEmpty ? nil : $0 } ?? title }
    var isPreview: Bool { preview != nil }

    /// A song imported from the Files app (issue 67) lives only on this iPhone. Its id, and
    /// its cover's, carry this prefix so the server is never asked about something it
    /// has never seen: no stream, no star, no scrobble, no lyrics or cover by id.
    static let localPrefix = "local:"
    static func isLocalId(_ id: String) -> Bool { id.hasPrefix(localPrefix) }
    var isLocal: Bool { Self.isLocalId(id) }

    /// Cover art to display for this song. Songs without embedded art get
    /// `coverArt: nil` from the server — fall back to the album's art
    /// (getCoverArt accepts album ids) instead of showing a placeholder.
    var displayCoverArt: String? { coverArt ?? albumId }

    var durationFormatted: String {
        guard let d = duration else { return "--:--" }
        let minutes = d / 60
        let seconds = d % 60
        // Not String(format:): it showed among the costs of drawing a long list.
        return "\(minutes):" + (seconds < 10 ? "0" : "") + "\(seconds)"
    }

    var isStarred: Bool { starred != nil }

    var fileSizeFormatted: String {
        guard let s = size else { return String(localized: "Unknown") }
        if s > 1_000_000 { return String(format: "%.1f MB", Double(s) / 1_000_000) }
        return String(format: "%.0f KB", Double(s) / 1_000)
    }
}

struct Album: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let artist: String?
    let artistId: String?
    let coverArt: String?
    let songCount: Int?
    let duration: Int?
    let year: Int?
    let genre: String?
    let starred: String?
    let created: String?
    let playCount: Int?
    /// OpenSubsonic: the release's MusicBrainz types ("album", "single", "ep"…), when tagged.
    var releaseTypes: [String]? = nil
    /// OpenSubsonic: when it was last played.
    var played: String? = nil
    /// OpenSubsonic: the name to sort by, from the files' albumsort tag, or without its "The".
    var sortName: String? = nil
    /// OpenSubsonic: the album's artists, each with an id. `artist` runs them together and
    /// `artistId` points at one of them only.
    var artists: [ArtistRef]? = nil
    /// OpenSubsonic: every genre of the album; `genre` is only the first of them.
    var genres: [GenreRef]? = nil

    var genreNames: [String] { GenreRef.names(genres, or: genre) }

    /// What alphabetical lists sort on: the server's sort name when it gives one.
    var sortKey: String { sortName.flatMap { $0.isEmpty ? nil : $0 } ?? name }
    /// The same for its artist, whose sort name the server only gives with the artists.
    func artistSortKey(_ keys: [String: String]) -> String { keys[artistId ?? ""] ?? artist ?? "" }

    /// Played in the last `days` days. False when the server doesn't say.
    func playedWithin(days: Double) -> Bool {
        guard let played else { return false }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = withFraction.date(from: played) ?? ISO8601DateFormatter().date(from: played) else { return false }
        return Date().timeIntervalSince(date) < days * 24 * 3600
    }

    /// The most played albums among those played this past month, in the server's order: its
    /// all-time counts alone kept the same few at the top for months. The all-time ones
    /// when too few were played lately.
    static func frequentLately(_ frequent: [Album], count: Int) -> [Album] {
        let lately = frequent.filter { $0.playedWithin(days: 30) }
        return Array((lately.count >= 6 ? lately : frequent).prefix(count))
    }

    var isStarred: Bool { starred != nil }

    /// A single or an EP: the server's release type when the files carry one, otherwise a
    /// short release — three songs or fewer, or six or fewer under half an hour.
    var isSingleOrEP: Bool {
        if let type = releaseTypes?.first?.lowercased(), !type.isEmpty {
            return type == "single" || type == "ep"
        }
        guard let count = songCount else { return false }
        return count <= 3 || (count <= 6 && (duration ?? .max) < 30 * 60)
    }
}

struct Artist: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let coverArt: String?
    let albumCount: Int?
    let starred: String?
    let artistImageUrl: String?
    let playCount: Int?
    /// OpenSubsonic: the name to sort by, from the files' artistsort tag ("Beatles, The").
    var sortName: String? = nil

    var isStarred: Bool { starred != nil }
    /// What alphabetical lists sort on: the sort tag when the files carry one.
    var sortKey: String { sortName.flatMap { $0.isEmpty ? nil : $0 } ?? name }
}

struct ArtistIndex: Codable {
    let name: String
    let artist: [Artist]
}

struct Playlist: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let songCount: Int?
    let duration: Int?
    let coverArt: String?
    let owner: String?
    let created: String?
    let changed: String?
    let comment: String?
    let `public`: Bool?
}

struct PlaylistWithSongs: Codable {
    let id: String
    let name: String
    var songCount: Int?
    let duration: Int?
    let coverArt: String?
    let owner: String?
    var entry: [Song]?
    let comment: String?
    let `public`: Bool?
    /// Keys the cover cache the same way the Playlists list does, so both draw one picture.
    var changed: String? = nil
}

extension Song {
    /// An imported song's album and artist, as the iPhone's own pages know them.
    var importedAlbumId: String? { isLocal ? "local:album:" + (albumId ?? album ?? "unknown") : nil }
    var importedArtistId: String? { isLocal ? "local:artist:" + (artistId ?? artist ?? "unknown") : nil }
}

extension Album {
    /// Imported onto this iPhone, not on the server: `ImportedLibrary` makes these.
    var isImported: Bool { id.hasPrefix("local:album:") }
}

extension Artist {
    var isImported: Bool { id.hasPrefix("local:artist:") }
}

enum PlaybackSource: Equatable, Codable {
    case album(id: String, name: String)
    case playlist(id: String, name: String)
    case mix(id: String, name: String)
    /// A retrospective. Carries the period rather than an id, because a Wrapped is
    /// recomputed from listening history and has no identity on the server to point at.
    case wrapped(period: WrappedPeriod)
    case radio(name: String)
    case artist(id: String, name: String)
    case genre(name: String)
    case favorites
    case search(query: String)
    case songs
    case recentlyPlayed
    case frequentlyPlayed
    case queue
    case autoplay
    case unknown

    var displayName: String {
        switch self {
        case .album(_, let name): return name
        case .playlist(_, let name): return name
        // The radar's full name: "Radar" alone, over Now Playing, said nothing of what it is.
        case .mix(let id, let name):
            // A release page names its own songs; the radar's list keeps its name.
            if id == "radar", name.isEmpty || name == String(localized: "Radar") { return String(localized: "Release Radar") }
            return name
        case .wrapped(let period): return String(localized: "Wrapped \(period.title)")
        case .radio(let name): return name
        case .artist(_, let name): return name
        case .genre(let name): return name
        case .favorites: return String(localized: "Favorites")
        // Played from the history list there is no query to show, and "Search:" followed
        // by nothing read as a bug. Name the list the song was picked from instead — the
        // same words as the section heading in Search.
        case .search(let query):
            let trimmed = query.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? String(localized: "Recently Searched") : String(localized: "Search: \(trimmed)")
        case .songs: return String(localized: "Songs")
        case .recentlyPlayed: return String(localized: "Recently Played")
        case .frequentlyPlayed: return String(localized: "Frequently Played")
        case .queue: return String(localized: "Queue")
        case .autoplay: return String(localized: "Autoplay")
        case .unknown: return ""
        }
    }

    var systemImage: String {
        switch self {
        case .album: return "square.stack"
        case .playlist: return "music.note.list"
        case .mix(let id, _):
            if id == "radar" { return "dot.radiowaves.left.and.right" }
            if id == "discover_daily" { return "sparkles" }
            return "square.stack.3d.up.fill"
        case .wrapped: return "sparkles"
        case .radio: return "antenna.radiowaves.left.and.right"
        case .artist: return "music.mic"
        case .genre: return "guitars"
        case .favorites: return "heart.fill"
        case .search: return "magnifyingglass"
        case .songs: return "music.note"
        case .recentlyPlayed: return "clock.arrow.circlepath"
        case .frequentlyPlayed: return "arrow.counterclockwise"
        case .queue: return "list.bullet"
        case .autoplay: return "sparkles"
        case .unknown: return ""
        }
    }

    var isNavigable: Bool {
        switch self {
        case .album, .playlist, .mix, .wrapped, .artist, .radio, .favorites, .genre, .recentlyPlayed, .frequentlyPlayed, .songs, .queue, .autoplay: return true
        case .search, .unknown: return false
        }
    }
}

struct SearchResult3: Codable {
    let artist: [Artist]?
    let album: [Album]?
    let song: [Song]?
}

struct AlbumList2: Decodable { let album: [Album]? }
struct AlbumWithSongs: Codable {
    let id: String; let name: String; let artist: String?; let artistId: String?
    let coverArt: String?; let songCount: Int?; let duration: Int?
    let year: Int?; let genre: String?; var song: [Song]?
    /// OpenSubsonic: the album's artists, each with an id.
    var artists: [ArtistRef]? = nil
}
struct ArtistsContainer: Decodable { let index: [ArtistIndex]? }
struct ArtistWithAlbums: Codable {
    let id: String; let name: String; let coverArt: String?
    let albumCount: Int?; let artistImageUrl: String?; let album: [Album]?
}
struct PlaylistsContainer: Decodable { let playlist: [Playlist]? }
/// One of the server's internet radio stations: a name and the live stream it plays.
/// `coverArt` (OpenSubsonic) names the picture uploaded for it on the server, when there is one.
struct InternetRadioStation: Decodable, Identifiable {
    let id: String; let name: String; let streamUrl: String; let coverArt: String?
}
struct InternetRadioStationsContainer: Decodable { let internetRadioStation: [InternetRadioStation]? }

extension InternetRadioStation {
    /// The station's picture on the server. Navidrome sends an empty string for a station
    /// without one rather than leaving the field out.
    var stationArt: String? { coverArt.flatMap { $0.isEmpty ? nil : $0 } }

    /// The station as the player takes it: a song that plays straight from the stream's address,
    /// as a radar preview does — nothing about it can be asked of the server or told to it, so
    /// no star, no scrobble and no queue grow around it.
    var song: Song {
        Song(id: "radio-\(id)", title: name, album: nil, artist: String(localized: "Radio"), albumId: nil,
             artistId: nil, artists: nil, track: nil, year: nil, genre: nil, coverArt: stationArt,
             duration: nil, bitRate: nil, suffix: nil, contentType: nil, isDir: false, starred: nil,
             size: nil, path: nil, playCount: nil, mediaType: nil, explicit: nil, created: nil,
             replayGain: nil, preview: streamUrl)
    }
}

extension Song {
    /// The played songs, most played first, each album leading with its two most played and
    /// the rest of it after the others: one album heard through no longer fills the top of
    /// Frequently Played with its songs alone (issue 46).
    static func mostPlayedSpread(_ songs: [Song]) -> [Song] {
        let ranked = songs.filter { ($0.playCount ?? 0) > 0 }.sorted { ($0.playCount ?? 0) > ($1.playCount ?? 0) }
        var perAlbum: [String: Int] = [:]
        var leads: [Song] = [], rest: [Song] = []
        for song in ranked {
            let key = song.albumId ?? song.id
            perAlbum[key, default: 0] += 1
            if perAlbum[key]! <= 2 { leads.append(song) } else { rest.append(song) }
        }
        return leads + rest
    }

    /// A live internet radio station rather than a song: a preview to the player, but with no
    /// release behind it to fetch and no thirty seconds to count down.
    var isStation: Bool { isPreview && id.hasPrefix("radio-") }

    /// A podcast episode (`PodcastStore`): played from its feed's address or its download,
    /// with no release to fetch, no preview to count down and no lyrics to look for.
    var isPodcast: Bool { isPreview && id.hasPrefix("podcast-") }

    /// The station with what it's playing now in the artist's place — the stream's own
    /// "Artist - Title" line, as the station sends it, or just "Radio" while it says nothing.
    /// The station's name stays the title, so the mini player and the Lock Screen still say
    /// which station this is.
    func onAir(_ streamTitle: String?) -> Song {
        Song(id: id, title: title, album: album, artist: streamTitle ?? String(localized: "Radio"), albumId: nil,
             artistId: nil, artists: nil, track: nil, year: nil, genre: nil, coverArt: coverArt,
             duration: nil, bitRate: nil, suffix: nil, contentType: nil, isDir: false, starred: nil,
             size: nil, path: nil, playCount: nil, mediaType: nil, explicit: nil, created: nil,
             replayGain: nil, preview: preview)
    }
}
struct RandomSongsContainer: Decodable { let song: [Song]? }
struct Starred2: Decodable { let artist: [Artist]?; let album: [Album]?; let song: [Song]? }
struct TopSongsContainer: Decodable { let song: [Song]? }
struct SimilarSongsContainer: Decodable { let song: [Song]? }
struct GenresContainer: Decodable { let genre: [GenreEntry]? }
struct GenreEntry: Codable { let songCount: Int?; let albumCount: Int?; let value: String }
struct ScanStatus: Decodable { let scanning: Bool; let count: Int?; var lastScan: String? = nil; var version: String? = nil }
struct MusicFolder: Decodable, Identifiable { let id: Int; let name: String? }
struct MusicFoldersContainer: Decodable { let musicFolder: [MusicFolder]? }

// MARK: - Artist Info (Similar Artists)

struct ArtistInfo2Container: Decodable {
    let similarArtist: [SimilarArtist]?
    let biography: String?
    let musicBrainzId: String?
    let lastFmUrl: String?
    let smallImageUrl: String?
    let mediumImageUrl: String?
    let largeImageUrl: String?
}

struct AlbumInfo: Decodable {
    let notes: String?
}

struct SimilarArtist: Identifiable, Decodable {
    let id: String
    let name: String
    let coverArt: String?
    let albumCount: Int?
}

// MARK: - Structured Lyrics (OpenSubsonic)

struct LyricsListContainer: Decodable {
    let structuredLyrics: [StructuredLyrics]?
}

struct StructuredLyrics: Decodable {
    let displayArtist: String?
    let displayTitle: String?
    let lang: String?
    let offset: Int?
    let synced: Bool?
    let line: [StructuredLyricsLine]?
    /// OpenSubsonic `songLyrics` **v2**: real word/syllable timings, present only when the
    /// server has them and `enhanced=true` was requested. Servers below v2 simply omit it.
    let cueLine: [StructuredCueLine]?
    /// v2 classification of the track — `main`, a translation, a romanisation…
    let kind: String?
}

/// One line's worth of v2 timing data. `index` points back at the matching entry in `line`.
struct StructuredCueLine: Decodable {
    let index: Int?
    let start: Int?      // milliseconds
    let end: Int?
    let value: String?
    let cue: [StructuredCue]?
    let agentId: String?
}

/// A single timed word or syllable inside a `StructuredCueLine`.
struct StructuredCue: Decodable {
    let start: Int?      // milliseconds
    let end: Int?
    let value: String?
    /// Byte offsets into the parent `cueLine.value`. They disambiguate a repeated token —
    /// which "love" in "Oh love love me tonight" this cue means — and are the only reliable
    /// way to rebuild the line when untimed text sits between timed cues.
    let byteStart: Int?
    let byteEnd: Int?
}

struct StructuredLyricsLine: Decodable {
    let start: Int? // milliseconds
    let value: String?
}

// MARK: - Lyrics

extension LyricsLine {
    /// Whether two sheets say something else, or at other times. To the hundredth: the copy
    /// kept as `.lrc` holds no more.
    static func differ(_ a: [LyricsLine], _ b: [LyricsLine]) -> Bool {
        func sheet(_ lines: [LyricsLine]) -> [String] {
            lines.map { line in
                (line.time.map(LyricsOverrides.stamp) ?? "") + line.text.trimmingCharacters(in: .whitespaces)
            }
        }
        return sheet(a) != sheet(b)
    }
}

enum LyricsSource: String, CaseIterable {
    case structured = "Synced (OpenSubsonic)"
    case legacy = "Legacy (Artist/Title)"
}

// MARK: - Download

/// The raw values are what settings are saved as: they never change.
enum DownloadQuality: String, Codable, CaseIterable {
    case veryLow = "Very Low (96kbps)"
    case low = "Low (128kbps)"
    case standard = "Standard (192kbps)"
    case medium = "Medium (256kbps)"
    case high = "High (320kbps)"
    case lossless = "Lossless (Original)"

    var bitRate: Int? {
        switch self {
        case .veryLow: return 96
        case .low: return 128
        case .standard: return 192
        case .medium: return 256
        case .high: return 320
        case .lossless: return nil
        }
    }

    var label: LocalizedStringKey { bitRate.map { "\($0)kbps" } ?? "Lossless (Original)" }
}

// MARK: - Downloaded Song

struct DownloadedSong: Codable, Identifiable {
    let id: String
    let song: Song
    let localPath: String
    let downloadDate: Date
    let fileSize: Int64
}

// MARK: - Enums

enum AppLanguage: String, Codable, CaseIterable {
    case english = "en"

    var displayName: String {
        switch self {
        case .english: return String(localized: "English")
        }
    }

    var localeIdentifier: String { rawValue }
}

enum ListDensity: String, Codable, CaseIterable {
    case compact = "Compact"
    case normal = "Normal"
    case comfortable = "Comfortable"

    var verticalPadding: CGFloat {
        switch self {
        case .compact: return 2
        case .normal: return 4
        case .comfortable: return 8
        }
    }
}

enum ArtistSortOrder: String, CaseIterable {
    case name = "Name"
    case mostPlayed = "Most Played"
    case albumCount = "Album Count"
}

enum LibraryCategory: String, Codable, CaseIterable, Identifiable {
    case songs = "Songs"
    case recentlyPlayed = "Recently Played"
    case albums = "Albums"
    case folders = "Folders"
    case favourites = "Favorite Songs"
    case frequentlyPlayed = "Frequently Played"
    case random = "Random"
    case genres = "Genres"
    case artists = "Artists"
    case albumArtists = "Album Artists"
    case downloaded = "Downloaded"
    /// Songs imported from the Files app, and the way in for more.
    case onThisIPhone = "On This iPhone"
    case radar = "Radar"
    case radio = "Radio Stations"
    case podcasts = "Podcasts"
    case stats = "Listening Stats"
    /// The last year's Wrapped, for the rest of the year once its banner has gone.
    case wrapped = "Wrapped"

    var id: String { rawValue }

    /// The name shown, as its page is titled. The raw value stays the saved key: renaming
    /// it would lose the order people gave their categories.
    var title: String {
        self == .recentlyPlayed ? "Listening History" : rawValue
    }

    var icon: String {
        switch self {
        case .songs: return "music.note"
        case .recentlyPlayed: return "clock.fill"
        case .wrapped: return "gift.fill"
        case .albums: return "square.stack.fill"
        case .folders: return "folder.fill"
        case .favourites: return "heart.fill"
        case .frequentlyPlayed: return "star.fill"
        case .random: return "shuffle"
        case .genres: return "guitars.fill"
        case .artists: return "music.mic"
        case .albumArtists: return "person.2.fill"
        case .downloaded: return "arrow.down.circle.fill"
        case .onThisIPhone: return "iphone"
        case .radar: return "dot.radiowaves.left.and.right"
        case .radio: return "radio.fill"
        case .podcasts: return "mic.fill"
        case .stats: return "chart.bar.fill"
        }
    }

    static var defaultEnabled: [LibraryCategory] {
        [.radar, .songs, .recentlyPlayed, .albums, .favourites, .frequentlyPlayed, .random]
    }
}

enum HomeSection: String, Codable, CaseIterable, Identifiable {
    case upNext = "Up Next"
    case recentlyPlayed = "Recently Played"
    case recentlyAdded = "Recently Added"
    case frequentlyPlayed = "Frequently Played"
    case randomAlbums = "Random Albums"
    case favoriteSongs = "Favorite Songs"
    case favoriteArtists = "Favorite Artists"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .upNext: return "forward.fill"
        case .recentlyPlayed: return "clock.fill"
        case .recentlyAdded: return "sparkles"
        case .frequentlyPlayed: return "star.fill"
        case .randomAlbums: return "shuffle"
        case .favoriteSongs: return "heart.fill"
        case .favoriteArtists: return "music.mic"
        }
    }

    static var defaultOrder: [HomeSection] {
        [.favoriteArtists, .favoriteSongs, .recentlyAdded, .upNext, .recentlyPlayed, .frequentlyPlayed, .randomAlbums]
    }
}

enum PlaylistSortOrder: String, CaseIterable {
    case name = "Name"
    case songCount = "Song Count"
    case recentlyChanged = "Recently Changed"
    case created = "Date Created"

    var icon: String {
        switch self {
        case .name: return "textformat.abc"
        case .songCount: return "music.note"
        case .recentlyChanged: return "clock"
        case .created: return "calendar"
        }
    }

    func sorted(_ list: [Playlist]) -> [Playlist] {
        switch self {
        case .name: list.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        case .songCount: list.sorted { ($0.songCount ?? 0) > ($1.songCount ?? 0) }
        case .recentlyChanged: list.sorted { ($0.changed ?? "") > ($1.changed ?? "") }
        case .created: list.sorted { ($0.created ?? "") > ($1.created ?? "") }
        }
    }
}

enum RepeatMode: String, Codable {
    case off, all, one

    var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    var systemImage: String {
        switch self {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }
}

extension Song {
    /// An artist's songs for "Top Songs": first the ones the server ranks by worldwide
    /// popularity (getTopSongs, from Last.fm or ListenBrainz), in that order; then the rest
    /// of the artist's songs, most played by you first. Ranking everything by your own plays
    /// buried the songs the artist is known for under whatever you happened to play.
    static func rankedTopSongs(_ songs: [Song], popularCount: Int) -> [Song] {
        let cut = min(max(popularCount, 0), songs.count)
        let rest = songs[cut...].enumerated().sorted { a, b in
            let pa = a.element.playCount ?? 0, pb = b.element.playCount ?? 0
            return pa == pb ? a.offset < b.offset : pa > pb
        }.map(\.element)
        return Array(songs[..<cut]) + rest
    }
}

