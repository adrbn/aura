import Foundation
import SwiftUI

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

    var baseURL: String {
        let chosen = localURL.flatMap { !$0.isEmpty && ServerAddress.isLocal(id) ? $0 : nil } ?? url
        return chosen.hasSuffix("/") ? String(chosen.dropLast()) : chosen
    }

    enum CodingKeys: String, CodingKey {
        case id, url, username, friendlyName, localURL, useAPIKey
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

    private static func origin(of address: String) -> String? {
        guard let components = URLComponents(string: address), let host = components.host?.lowercased(),
              !host.isEmpty else { return nil }
        let scheme = components.scheme?.lowercased() ?? "http"
        return "\(host):\(components.port ?? (scheme == "https" ? 443 : 80))"
    }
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
    var offlineMode: Bool = false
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
    /// Dark by default. Aura is a dark-first app — the artwork canvas, Now Playing and
    /// the landscape clock are always dark — so following a light system appearance made
    /// the app disagree with itself. Users who prefer Light or System still get their
    /// stored choice back; this only changes what a fresh install starts on.
    var appearanceMode: AppearanceMode = .dark
    var eqPreset: EQPreset = .flat
    var eqCustomBands: [Float] = [0, 0, 0, 0, 0]
    /// Folders the app is limited to; empty means every folder. Navidrome takes the
    /// `musicFolderId` parameter several times, so any subset can be shown at once.
    var selectedMusicFolderIds: [Int] = []
    var enabledLibraryCategories: [LibraryCategory] = LibraryCategory.defaultEnabled
    var showPlayCounts: Bool = false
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

    /// Opt-in: when off, rotating the device while Now Playing is open does nothing.
    /// When on, landscape reveals the full-screen clock/lyrics view.
    var landscapeClockEnabled: Bool = false
    /// The Lock Screen's side buttons go back and forward 15 seconds instead of changing song.
    var lockScreenSkip: Bool = false
    /// Beta: the mini player rides in the tab bar (iOS 26.1+), folding in between the
    /// first tab and Search as a list scrolls down, instead of floating above it.
    var compactMiniPlayer: Bool = false
    /// Compact Player variant: the classic mini player floats over the open bar and gives
    /// way to the compact one once the bar folds.
    var compactUntilScroll: Bool = false
    /// Compact Player variant: larger cover, title and buttons above the bar.
    var compactLarge: Bool = false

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
    /// Lyrics in another language show a translation under each line, made on the device.
    var translateLyrics: Bool = false
    /// The reader's own accent, as sRGB components, used when `appAccentColor` is `.custom`.
    var customAccentRGB: [Double] = AppAccentColor.defaultCustomRGB

    private let settingsKey = "musika_app_settings"
    private static let slskdKeychainAccount = "slskd-external-service"
    private static let lastfmKeychainAccount = "lastfm-api-key"

    init() { load() }

    func load() {
        if let data = UserDefaults.standard.data(forKey: settingsKey),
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
            offlineMode = decoded.offlineMode ?? false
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
            eqPreset = decoded.eqPreset ?? .flat
            eqCustomBands = decoded.eqCustomBands ?? [0, 0, 0, 0, 0]
            // -1 once meant "all folders". Sent as-is it would be a real `musicFolderId`
            // matching nothing, so it is read back as no filter at all.
            selectedMusicFolderIds = decoded.selectedMusicFolderIds
                ?? decoded.selectedMusicFolderId.flatMap { $0 == -1 ? nil : [$0] } ?? []
            enabledLibraryCategories = decoded.enabledLibraryCategories ?? LibraryCategory.defaultEnabled
            showPlayCounts = decoded.showPlayCounts ?? false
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
            landscapeClockEnabled = decoded.landscapeClockEnabled ?? false
            lockScreenSkip = decoded.lockScreenSkip ?? false
            compactMiniPlayer = decoded.compactMiniPlayer ?? false
            compactUntilScroll = decoded.compactUntilScroll ?? false
            compactLarge = decoded.compactLarge ?? false
            cellularQuality = decoded.cellularQuality
            transcodeFormat = decoded.transcodeFormat ?? .mp3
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
    }

    func save() {
        let data = SettingsData(
            tabOrder: tabOrder, pinnedPlaylistIds: pinnedPlaylistIds,
            streamingQuality: streamingQuality, maxBitRate: maxBitRate,
            cacheEnabled: cacheEnabled, cacheMaxSize: cacheMaxSize,
            scrobbleEnabled: scrobbleEnabled,
            scrobbleThreshold: scrobbleThreshold, replayGain: replayGain,
            downloadQuality: downloadQuality, offlineMode: offlineMode,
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
            eqPreset: eqPreset,
            eqCustomBands: eqCustomBands,
            selectedMusicFolderId: selectedMusicFolderIds.first,
            selectedMusicFolderIds: selectedMusicFolderIds,
            enabledLibraryCategories: enabledLibraryCategories,
            showPlayCounts: showPlayCounts,
            homeSectionOrder: homeSectionOrder,
            landscapeClockEnabled: landscapeClockEnabled,
            lockScreenSkip: lockScreenSkip,
            compactMiniPlayer: compactMiniPlayer,
            compactUntilScroll: compactUntilScroll,
            compactLarge: compactLarge,
            cellularQuality: cellularQuality,
            displayFont: displayFont,
            betaKaraokeLyrics: betaKaraokeLyrics,
            lyricsOffset: lyricsOffset,
            alphaAutoHideToolbar: alphaAutoHideToolbar,
            lastfmUsername: lastfmUsername,
            wrappedShowOnHome: wrappedShowOnHome,
            radarEnabled: radarEnabled,
            radarInLibraryOffered: radarInLibraryOffered,
            translateLyrics: translateLyrics,
            customAccentRGB: customAccentRGB,
            crossfadeSeconds: crossfadeSeconds,
            listenbrainzUsername: listenbrainzUsername,
            transcodeFormat: transcodeFormat
        )
        if let encoded = try? JSONEncoder().encode(data) {
            UserDefaults.standard.set(encoded, forKey: settingsKey)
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
        // Pins travel between devices; everything else in here is per-device. Hopped onto
        // the main actor because AppSettings itself is not isolated to one.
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
    var eqPreset: EQPreset?
    var eqCustomBands: [Float]?
    var selectedMusicFolderId: Int?
    var selectedMusicFolderIds: [Int]?
    var enabledLibraryCategories: [LibraryCategory]?
    var showPlayCounts: Bool?
    var homeSectionOrder: [HomeSection]?
    var landscapeClockEnabled: Bool?
    var lockScreenSkip: Bool?
    var compactMiniPlayer: Bool?
    var compactUntilScroll: Bool?
    var compactLarge: Bool?
    var cellularQuality: StreamingQuality?
    var displayFont: DisplayFont?
    var betaKaraokeLyrics: Bool?
    var lyricsOffset: Double?
    var alphaAutoHideToolbar: Bool?
    var lastfmUsername: String?
    var wrappedShowOnHome: Bool?
    var radarEnabled: Bool?
    var radarInLibraryOffered: Bool?
    var translateLyrics: Bool?
    var customAccentRGB: [Double]?
    var crossfadeSeconds: Double?
    var listenbrainzUsername: String?
    var transcodeFormat: TranscodeFormat?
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

    var bands: [Float] {
        // [60Hz, 230Hz, 910Hz, 3.6kHz, 14kHz]
        switch self {
        case .flat:          return [0, 0, 0, 0, 0]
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
        case .custom:        return AppSettings.shared.eqCustomBands
        }
    }

    static let bandFrequencies: [Float] = [60, 230, 910, 3600, 14000]
    static let bandLabels = ["60", "230", "910", "3.6k", "14k"]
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

enum StreamingQuality: String, Codable, CaseIterable {
    case low = "Low (128kbps)"
    case medium = "Medium (192kbps)"
    case high = "High (320kbps)"
    case lossless = "Lossless (Original)"

    var bitRate: Int? {
        switch self {
        case .low: return 128
        case .medium: return 192
        case .high: return 320
        case .lossless: return nil
        }
    }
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
struct ArtistRef: Codable, Hashable, Identifiable {
    let id: String
    let name: String

    /// The id, when the library knows the artist: one found only on Deezer has none.
    var libraryId: String? { id.isEmpty || id.hasPrefix(Self.deezerPrefix) ? nil : id }

    /// Marks the id of an artist the radar follows who isn't in the library yet.
    static let deezerPrefix = "dz:"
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
    let suffix: String?
    let contentType: String?
    let isDir: Bool?
    var starred: String?
    /// When the song was last played (OpenSubsonic; Navidrome sends it).
    var played: String? = nil
    let size: Int?
    let path: String?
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

    var isExplicit: Bool { explicit == true }
    /// What alphabetical lists sort on: the sort tag when the files carry one.
    var sortKey: String { sortName.flatMap { $0.isEmpty ? nil : $0 } ?? title }
    var isPreview: Bool { preview != nil }

    /// Cover art to display for this song. Songs without embedded art get
    /// `coverArt: nil` from the server — fall back to the album's art
    /// (getCoverArt accepts album ids) instead of showing a placeholder.
    var displayCoverArt: String? { coverArt ?? albumId }

    var durationFormatted: String {
        guard let d = duration else { return "--:--" }
        let minutes = d / 60
        let seconds = d % 60
        return String(format: "%d:%02d", minutes, seconds)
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
    /// OpenSubsonic: the name the server lists it under ("wall" for The Wall on Navidrome).
    var sortName: String? = nil

    /// What alphabetical lists sort on, as for artists and songs.
    var sortKey: String { sortName.flatMap { $0.isEmpty ? nil : $0 } ?? name }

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
        case .wrapped(let period): return String(localized: "Wrapped • \(period.title)")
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
        case .album, .playlist, .mix, .wrapped, .artist, .radio, .favorites, .genre, .recentlyPlayed, .frequentlyPlayed, .queue, .autoplay: return true
        case .search, .songs, .unknown: return false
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
    let year: Int?; let genre: String?; let song: [Song]?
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
struct ScanStatus: Decodable { let scanning: Bool; let count: Int?; var lastScan: String? = nil }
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

struct LyricsLine: Identifiable {
    let id = UUID()
    let time: TimeInterval?
    let text: String
    /// Real per-word timings from the server when it publishes them (OpenSubsonic
    /// `songLyrics` v2). `nil` means only the line's start time is known, and the karaoke
    /// display falls back to interpolating — see `LyricWordTiming`.
    var words: [LyricWord]? = nil
}

enum LyricsSource: String, CaseIterable {
    case structured = "Synced (OpenSubsonic)"
    case legacy = "Legacy (Artist/Title)"
}

// MARK: - Download

enum DownloadQuality: String, Codable, CaseIterable {
    case low = "Low (128kbps)"
    case medium = "Medium (256kbps)"
    case high = "High (320kbps)"
    case lossless = "Lossless (Original)"

    var bitRate: Int? {
        switch self {
        case .low: return 128
        case .medium: return 256
        case .high: return 320
        case .lossless: return nil
        }
    }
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

    var icon: String {
        switch self {
        case .name: return "textformat.abc"
        case .mostPlayed: return "chart.bar.fill"
        case .albumCount: return "square.stack.fill"
        }
    }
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
    case radar = "Radar"
    case radio = "Radio Stations"
    case stats = "Listening Stats"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .songs: return "music.note"
        case .recentlyPlayed: return "clock.fill"
        case .albums: return "square.stack.fill"
        case .folders: return "folder.fill"
        case .favourites: return "heart.fill"
        case .frequentlyPlayed: return "star.fill"
        case .random: return "shuffle"
        case .genres: return "guitars.fill"
        case .artists: return "music.mic"
        case .albumArtists: return "person.2.fill"
        case .downloaded: return "arrow.down.circle.fill"
        case .radar: return "dot.radiowaves.left.and.right"
        case .radio: return "radio.fill"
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

