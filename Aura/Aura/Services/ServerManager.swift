import Foundation
import SwiftUI
import Network

@Observable
final class ServerManager {
    static let shared = ServerManager()

    var servers: [ServerConfig] = [] { didSet { refreshHeaders() } }
    var currentServer: ServerConfig? { didSet { refreshHeaders() } }
    var isConnected = false {
        didSet { if isConnected, let url = currentServer?.url { UserDefaults.standard.set(Date(), forKey: "lastSeen." + url) } }
    }
    /// The last time the current server answered, shown while it can't be reached.
    var lastSeen: Date? { currentServer.flatMap { UserDefaults.standard.object(forKey: "lastSeen." + $0.url) as? Date } }
    var connectionError: String?
    /// True when the device has any network path available (WiFi/cellular/wired)
    var hasNetwork = true
    /// True when the app automatically switched to offline mode due to server being unreachable
    /// True when offline mode was switched on automatically (server unreachable) rather
    /// than chosen by the user. MUST persist: `offlineMode` itself survives relaunch, so a
    /// memory-only flag reset to false on launch and the "return online by itself" rule
    /// (`wasAutoOffline && offlineMode`) could never fire again — the app stayed stuck in
    /// offline mode forever even with the server plainly reachable.
    var wasAutoOffline = UserDefaults.standard.bool(forKey: "musika_was_auto_offline") {
        didSet { UserDefaults.standard.set(wasAutoOffline, forKey: "musika_was_auto_offline") }
    }
    /// Counts consecutive connection failures before auto-offline kicks in
    private var consecutiveFailures = 0
    /// Number of failures required before auto-switching to offline
    private let autoOfflineThreshold = 3
    /// How long the server has to stay out of reach before offline mode takes over.
    private let outageBeforeOffline: TimeInterval = 15
    private var firstFailureDate: Date?
    private var outageRecheck: Task<Void, Never>?
    /// Timestamp when user manually went online — suppresses auto-offline for a grace period
    private var manualOnlineDate: Date?

    private let serversKey = "musika_servers"
    private let currentServerKey = "musika_current_server"
    private let serversBackupKey = "musika_servers_backup"
    private var connectivityTimer: Timer?

    /// Network path monitor — fires on WiFi/cellular/airplane changes (instant, no polling)
    private let pathMonitor = NWPathMonitor()
    private let pathMonitorQueue = DispatchQueue(label: "musika.pathmonitor")
    private var lastPathStatus: NWPath.Status = .satisfied
    /// Cellular data or a personal hotspot: streams at the cellular quality when one is set.
    private(set) var isExpensiveNetwork = false
    /// False until the monitor has reported the device's network once.
    private var pathKnown = false
    /// How long the network has to stay gone, while the app is in use, before offline mode
    /// takes over — long enough that a tunnel or a lift doesn't flip the whole app.
    private let lostNetworkGrace: TimeInterval = 15
    private var lostNetworkTask: Task<Void, Never>?

    /// Polling interval grows exponentially while server is unreachable: 30s → 60s → 120s → 300s (max)
    private let baseInterval: TimeInterval = 30
    private let maxInterval: TimeInterval = 300

    init() {
        loadServers()
        startPathMonitoring()
    }

    deinit {
        pathMonitor.cancel()
        connectivityTimer?.invalidate()
    }

    func loadServers() {
        // The copy in a file stands in when defaults come back without the list.
        if let data = UserDefaults.standard.data(forKey: serversKey) ?? BlobStore.data(forKey: serversBackupKey),
           let decoded = try? JSONDecoder().decode([ServerConfig].self, from: data) {
            servers = decoded
        }
        if let data = UserDefaults.standard.data(forKey: currentServerKey),
           let decoded = try? JSONDecoder().decode(ServerConfig.self, from: data) {
            currentServer = decoded
        } else if let first = servers.first {
            // Servers but none chosen is never meant: the app would ask to set one up again.
            currentServer = first
        }
        // Writes the file copy for a list saved before it existed, and puts back a lost list.
        if !servers.isEmpty { saveServers() }
        #if DEBUG
        // tools/app-store-shots/shoot.sh points a fresh install at a demo server, past onboarding:
        // `-shotServer <url> -shotUser <name> -shotPassword <password>`.
        let defaults = UserDefaults.standard
        if servers.isEmpty, let url = defaults.string(forKey: "shotServer") {
            addServer(ServerConfig(url: url, username: defaults.string(forKey: "shotUser") ?? "",
                                   password: defaults.string(forKey: "shotPassword") ?? "", friendlyName: "Demo"))
            defaults.set(true, forKey: "hasCompletedOnboarding")
        }
        #endif
    }

    private func refreshHeaders() {
        ServerHeaders.update(servers + [currentServer].compactMap { $0 })
        ServerTrust.update(servers + [currentServer].compactMap { $0 })
    }

    func saveServers() {
        if let data = try? JSONEncoder().encode(servers) {
            UserDefaults.standard.set(data, forKey: serversKey)
            BlobStore.set(data, forKey: serversBackupKey)
        }
    }

    /// The server in use, as saved: for what is read before there is a `ServerManager`.
    static var savedCurrentServerId: UUID? {
        struct Saved: Decodable { let id: UUID }
        return UserDefaults.standard.data(forKey: "musika_current_server")
            .flatMap { try? JSONDecoder().decode(Saved.self, from: $0).id }
    }

    func saveCurrentServer() {
        if let data = try? JSONEncoder().encode(currentServer) {
            UserDefaults.standard.set(data, forKey: currentServerKey)
        }
    }

    func addServer(_ server: ServerConfig) {
        AppLogger.shared.log("🖥 addServer: \(server.friendlyName)")
        servers.append(server)
        saveServers()
        if currentServer == nil {
            currentServer = server
            saveCurrentServer()
            // The first server, added to an app already open on the songs of the device: its
            // start had nothing to watch.
            startMonitoring()
            Task { await testConnection() }
        }
    }

    func moveServers(from source: IndexSet, to destination: Int) {
        servers.move(fromOffsets: source, toOffset: destination)
        saveServers()
    }

    @MainActor
    func removeServer(_ server: ServerConfig) {
        AppLogger.shared.log("🖥 removeServer: \(server.friendlyName)")
        KeychainHelper.delete(for: server.id.uuidString)
        KeychainHelper.delete(for: ServerConfig.headersKey(server.id))
        // The server's generated mixes are only meaningful against it, so they go too —
        // otherwise they'd sit in defaults forever under an id nothing can reach again.
        MixCache().removeAll(for: server.id)
        AppSettings.shared.musicFolderIdsByServer[server.id.uuidString] = nil
        AppSettings.shared.save()
        #if os(iOS)
        RadarStore.removeAll(for: server.id)
        #endif
        servers.removeAll { $0.id == server.id }
        saveServers()
        if currentServer?.id == server.id {
            currentServer = servers.first
            saveCurrentServer()
            // Same reasoning as `selectServer`: the shelf must follow the active server
            // immediately, not one refresh later.
            MixGenerator.shared.restoreForServer(currentServer?.id)
        }
        if let certificate = server.clientCertificate { forgetIfUnused(certificate) }
    }

    /// Puts a client certificate on a saved server, or takes it off, in the list and in the
    /// current selection; an old one no server uses any more leaves the Keychain.
    func setClientCertificate(_ certificate: ClientCertificate?, for id: UUID) {
        guard let index = servers.firstIndex(where: { $0.id == id }) else { return }
        let old = servers[index].clientCertificate
        servers[index].clientCertificate = certificate
        saveServers()
        if currentServer?.id == id {
            currentServer?.clientCertificate = certificate
            saveCurrentServer()
        }
        if let old, old != certificate { forgetIfUnused(old) }
    }

    /// Deletes a client certificate from the Keychain unless a saved server still uses it:
    /// importing the same file for two servers gives both the same one.
    func forgetIfUnused(_ certificate: ClientCertificate) {
        let inUse = (servers + [currentServer].compactMap { $0 })
            .contains { $0.clientCertificate?.reference == certificate.reference }
        if !inUse { certificate.deleteFromKeychain() }
    }

    @MainActor
    func selectServer(_ server: ServerConfig) {
        guard server.id != currentServer?.id else { return }
        AppLogger.shared.log("🖥 selectServer: \(server.friendlyName)")
        // Save the outgoing server's playback + tear down the (now-unreachable) live track,
        // switch, then resume the incoming server's own saved session (paused).
        AudioPlayer.shared.prepareForServerSwitch()
        // Folders chosen before each server had its own list are kept under this one.
        AppSettings.shared.save()
        currentServer = server
        saveCurrentServer()
        AudioPlayer.shared.restoreForCurrentServer()
        // Mixes are built from one library and are just as unreachable across a switch as
        // the playing track. Swap them synchronously, here, so Home never renders a frame
        // of the previous server's songs before its own `onChange` gets to refresh.
        MixGenerator.shared.restoreForServer(server.id)
    }

    /// Pings the server and records the answer. True when it answered.
    @discardableResult
    func testConnection(timeout: TimeInterval? = nil) async -> Bool {
        guard let server = currentServer else {
            connectionError = "No server configured"
            isConnected = false
            AppLogger.shared.log("❌ testConnection: no server configured")
            return false
        }
        // Short-circuit if device has no network at all — saves a 30s timeout per failure
        if !hasNetwork {
            await MainActor.run {
                self.isConnected = false
                self.connectionError = "No network connection"
                self.consecutiveFailures += 1
                self.enableAutoOfflineIfNeeded()
            }
            return false
        }
        await chooseAddress(for: server)
        AppLogger.shared.log("🖥 testConnection: \(server.baseURL)")
        do {
            let ok = try await SubsonicClient.shared.ping(server: server, timeout: timeout)
            await MainActor.run {
                let wasConnected = self.isConnected
                self.isConnected = ok
                self.connectionError = ok ? nil : "Server returned error"

                if ok {
                    self.consecutiveFailures = 0
                    if !wasConnected {
                        // Server reachable again — artwork that fell back to a placeholder
                        // while offline is never retried on its own (the cover id, and so
                        // the task id, never changes). Ask those views to try once more.
                        ArtworkRetry.shared.requestRetry()
                    }
                    // An offline mode the app chose no longer lifts while the app is in use: the
                    // switch rebuilds every tab, and it threw the reader out of the playlist they
                    // were scrolling, back to the top. The offline bar offers Go Online at once,
                    // and the next opening of the app goes back online by itself.
                    ScrobbleQueue.shared.flush()
                    StarQueue.shared.flush()
                    PlaylistEditQueue.shared.flush()
                    LyricsOnServer.flushPending()
                    SongRatings.shared.flush()
                    // Server reachable again — restart downloads that were parked
                    // for lack of network (never user-paused ones).
                    if !AppSettings.shared.offlineMode {
                        DownloadManager.shared.repairCutDownloads()
                        DownloadManager.shared.resumeNetworkPausedDownloads()
                    }
                } else {
                    self.consecutiveFailures += 1
                    self.enableAutoOfflineIfNeeded()
                }
            }
            AppLogger.shared.log("🖥 testConnection: \(ok ? "connected" : "failed")")
            if !ok, await switchToReachableServer() { return true }
            return ok
        } catch is CancellationError {
            AppLogger.shared.log("⚠️ testConnection cancelled (view lifecycle)")
            return false
        } catch let error as URLError where error.code == .cancelled {
            AppLogger.shared.log("⚠️ testConnection URL request cancelled")
            return false
        } catch {
            await MainActor.run {
                self.isConnected = false
                self.connectionError = (error as? URLError).flatMap(ClientCertificate.message(for:)) ?? error.localizedDescription
                self.consecutiveFailures += 1
                self.enableAutoOfflineIfNeeded()
            }
            AppLogger.shared.log("❌ testConnection error: \(error.localizedDescription)")
            return await switchToReachableServer()
        }
    }

    static let autoSwitchKey = "server_auto_switch"
    private var isSwitching = false

    /// With "Switch When Unreachable" on, the first other server that answers takes over:
    /// the same library at a home and a remote address, kept as two servers (issue 10).
    @MainActor private func switchToReachableServer() async -> Bool {
        guard UserDefaults.standard.bool(forKey: Self.autoSwitchKey), !isSwitching, hasNetwork,
              let current = currentServer, servers.count > 1 else { return false }
        isSwitching = true
        defer { isSwitching = false }
        for other in servers where other.id != current.id {
            guard (try? await SubsonicClient.shared.ping(server: other, timeout: 3)) == true else { continue }
            AppLogger.shared.log("🖥 \(current.friendlyName) unreachable — switching to \(other.friendlyName)")
            selectServer(other)
            ToastManager.shared.show(String(localized: "Switched to \(other.friendlyName)"), icon: "server.rack")
            return await testConnection()
        }
        return false
    }

    /// Uses the server's home address while it answers within two seconds, its main
    /// address otherwise. Checked on every connection test, so leaving home Wi-Fi switches
    /// back at the next network change.
    private func chooseAddress(for server: ServerConfig) async {
        guard let local = server.localURL, !local.isEmpty else { return }
        var probe = server
        probe.url = local
        probe.localURL = nil
        let reachable = (try? await SubsonicClient.shared.ping(server: probe, timeout: 2)) == true
        if reachable != ServerAddress.isLocal(server.id) {
            AppLogger.shared.log("🏠 Server address → \(reachable ? "home" : "main")")
        }
        ServerAddress.setLocal(reachable, for: server.id)
    }

    /// Grace period after the user manually goes online during which auto-offline
    /// stays suppressed — respects an explicit "I want to be online" choice.
    private let manualOnlineGracePeriod: TimeInterval = 600

    /// Auto-enable offline mode when server is unreachable and downloads exist
    private func enableAutoOfflineIfNeeded() {
        // Don't auto-offline within 10 minutes of user manually going online
        if let manualDate = manualOnlineDate, Date().timeIntervalSince(manualDate) < manualOnlineGracePeriod {
            return
        }
        if consecutiveFailures == 1 { firstFailureDate = Date() }
        // A network switch (Wi-Fi taking over, a VPN reconnecting) fails a few pings in a
        // few seconds; offline mode then rebuilt the tabs and closed the page the user was
        // on. Only an outage that lasts switches it.
        guard consecutiveFailures >= autoOfflineThreshold else { return }
        let waited = Date().timeIntervalSince(firstFailureDate ?? .distantPast)
        guard waited >= outageBeforeOffline else {
            // Asked again once the outage has lasted, so a real one still switches.
            outageRecheck?.cancel()
            outageRecheck = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds((self?.outageBeforeOffline ?? 15) - waited))
                guard !Task.isCancelled else { return }
                await self?.testConnection()
            }
            return
        }
        goOfflineAutomatically(announce: true)
    }

    /// Offline mode, switched on because the server can't be reached — and so switched off
    /// again by itself once it can. Only with something downloaded: offline mode shows the
    /// downloads, and with none it would be an empty screen in place of the error states.
    private func goOfflineAutomatically(announce: Bool) {
        guard !AppSettings.shared.offlineMode, !DownloadManager.shared.downloadedSongs.isEmpty else { return }
        AppSettings.shared.offlineMode = true
        AppSettings.shared.save()
        wasAutoOffline = true
        if announce { ToastManager.shared.show(String(localized: "Switched to offline mode"), icon: "wifi.slash") }
        AppLogger.shared.log("📴 Offline mode — \(hasNetwork ? "server unreachable" : "no network") (\(consecutiveFailures) failures)")
    }

    // MARK: - Choosing the Mode When the App Opens

    /// True while `settleModeOnOpen` runs, so reopening twice in quick succession can't
    /// start a second check racing the first.
    private var isSettlingMode = false
    /// How long each ping made on opening waits. Short, because the app is deciding which
    /// face to show; a server that takes longer than this to answer a ping isn't one to
    /// browse anyway.
    private let openCheckTimeout: TimeInterval = 5

    /// On launch and on every return to the app: online if the server answers, offline if
    /// it doesn't — unless the reader chose offline by hand, which holds until they leave it.
    ///
    /// Opening used to trust the saved mode. Offline chosen by hand never lifted by itself;
    /// offline switched on automatically lifted only if the first ping, fired before the
    /// network (or the VPN the server sits behind) was up, happened to succeed, and then
    /// waited out the backoff; and a phone with no network at all stayed "online" with an
    /// error on every screen, because the checks that count failures skip themselves when
    /// there's no network. The mode only changes on opening: while the app is in use, the
    /// existing rules stand, so a hand-picked offline mode holds until the next opening.
    @MainActor
    func settleModeOnOpen() async {
        guard currentServer != nil, !isSettlingMode else { return }
        isSettlingMode = true
        defer { isSettlingMode = false }

        await waitForFirstPath()
        var reachable = false
        if hasNetwork {
            reachable = await testConnection(timeout: openCheckTimeout)
            if !reachable, hasNetwork {
                // The first request after a wake often fails while Wi-Fi or the VPN comes
                // back up; one more try, a moment later, before calling it offline.
                try? await Task.sleep(for: .seconds(1.5))
                reachable = await testConnection(timeout: openCheckTimeout)
            }
        }
        if reachable {
            // Only an offline mode the app chose lifts by itself: one the reader picked is
            // theirs — on a plane, saving data — and reopening the app isn't changing it.
            if AppSettings.shared.offlineMode && wasAutoOffline { goBackOnline(manual: false) }
        } else {
            goOfflineAutomatically(announce: false)
        }
        AppLogger.shared.log("🔌 Opened \(AppSettings.shared.offlineMode ? "offline" : "online") — server \(reachable ? "answered" : "unreachable")")
    }

    /// The path monitor answers within moments of starting; until it has, `hasNetwork` is
    /// only its optimistic default.
    @MainActor
    private func waitForFirstPath() async {
        var waits = 0
        while !pathKnown && waits < 20 {
            try? await Task.sleep(for: .milliseconds(50))
            waits += 1
        }
    }

    // MARK: - Network Path Monitoring

    private func startPathMonitoring() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let isReachable = path.status == .satisfied
            let prev = self.lastPathStatus
            self.lastPathStatus = path.status

            DispatchQueue.main.async {
                self.hasNetwork = isReachable
                // iOS calls 5G inexpensive, like Wi-Fi, when "Allow More Data on 5G" is on: the
                // interface is asked too, or the cellular quality would never apply there.
                let metered = path.isExpensive || path.usesInterfaceType(.cellular)
                if metered != self.isExpensiveNetwork {
                    AppLogger.shared.log("📶 Cellular quality \(metered ? "on" : "off") (expensive: \(path.isExpensive))")
                }
                self.isExpensiveNetwork = metered
                self.pathKnown = true

                if !isReachable {
                    // Network gone — short-circuit ping logic
                    self.isConnected = false
                    self.connectionError = "No network connection"
                    AppLogger.shared.log("📡 Network unavailable")
                    self.goOfflineIfNetworkStaysLost()
                    return
                }
                self.lostNetworkTask?.cancel()

                // Network came back (or first satisfied) — re-test the server immediately
                if prev != .satisfied {
                    AppLogger.shared.log("📡 Network restored — testing server")
                }
                if self.hasServer { Task { await self.testConnection() } }

                // Restart timer with base interval after a state change
                if self.connectivityTimer != nil {
                    self.startMonitoring()
                }
            }
        }
        pathMonitor.start(queue: pathMonitorQueue)
    }

    /// Without a network the periodic checks skip themselves, so no failure is ever counted
    /// and the failure rule can't fire: the app stayed "online" with an error on every
    /// screen. A network that stays gone switches it here instead; the monitor's next
    /// satisfied path pings, and the ping brings it back online.
    private func goOfflineIfNetworkStaysLost() {
        lostNetworkTask?.cancel()
        lostNetworkTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(self?.lostNetworkGrace ?? 15))
            guard let self, !Task.isCancelled, !self.hasNetwork else { return }
            if let manualDate = self.manualOnlineDate,
               Date().timeIntervalSince(manualDate) < self.manualOnlineGracePeriod { return }
            self.goOfflineAutomatically(announce: true)
        }
    }

    /// Offline mode because the reader asked for it: it stays until they leave it, the app
    /// reopening or the server answering included.
    func goOfflineManually() {
        AppSettings.shared.offlineMode = true
        AppSettings.shared.save()
        wasAutoOffline = false
        AppLogger.shared.log("📴 Offline mode — chosen")
    }

    /// Leaves offline mode and resets state. `manual` is the user's own choice, which holds
    /// off automatic offline for a while; the app coming back online by itself doesn't.
    func goBackOnline(manual: Bool = true) {
        AppSettings.shared.offlineMode = false
        AppSettings.shared.save()
        wasAutoOffline = false
        consecutiveFailures = 0
        if manual { manualOnlineDate = Date() }
        // Offline mode short-circuits artwork fetches to the downloaded-only master, so
        // anything not downloaded is showing a placeholder. Leaving offline mode has to
        // let those retry — nothing else will.
        ArtworkRetry.shared.requestRetry()
        AppLogger.shared.log("🟢 Back online")
        ScrobbleQueue.shared.flush()
        StarQueue.shared.flush()
        Task { @MainActor in PlaylistEditQueue.shared.flush() }
        LyricsOnServer.flushPending()
        Task { await LyricsOnServer.sendKeptOnce() }
        SongRatings.shared.flush()
    }

    // MARK: - Periodic Connectivity Check (with exponential backoff while failing)

    func startMonitoring() {
        stopMonitoring()
        // Nothing to watch with no server: the online app starts it again once one is added.
        guard hasServer else { return }
        scheduleNextCheck()
    }

    func stopMonitoring() {
        connectivityTimer?.invalidate()
        connectivityTimer = nil
    }

    /// Schedule the next ping with backoff based on consecutiveFailures.
    /// 0 failures → 30s, 1 → 60s, 2 → 120s, 3+ → 300s (capped).
    private func scheduleNextCheck() {
        let multiplier = pow(2.0, Double(min(consecutiveFailures, 4)))
        let interval = min(baseInterval * multiplier, maxInterval)
        connectivityTimer?.invalidate()
        connectivityTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.hasNetwork {
                    await self.testConnection()
                }
                self.scheduleNextCheck()
            }
        }
    }

    var hasServer: Bool { currentServer != nil }

    /// Chosen in the onboarding instead of a server (issue 67): Aura on the songs imported
    /// from Files. With no server set up, `AppSettings.offlineMode` is on, so the app is its
    /// offline self; a server added later brings the online app back, the imports kept.
    var usesLocalLibrary = UserDefaults.standard.bool(forKey: "aura_local_library") {
        didSet { UserDefaults.standard.set(usesLocalLibrary, forKey: "aura_local_library") }
    }

    /// Something to open the app on: a server, or the songs on this iPhone. Otherwise the
    /// onboarding's server page.
    var hasLibrary: Bool { hasServer || usesLocalLibrary }
}

// MARK: - Offline Scrobble Queue

final class ScrobbleQueue {
    static let shared = ScrobbleQueue()
    private let key = "musika_scrobble_queue"
    private let lock = NSLock()
    private var isFlushing = false

    /// Stored as "id|milliseconds", so the server dates the play when it was heard, not
    /// when the phone got back online. Entries from before carry no time.
    func enqueue(songId: String, at time: Date = .now) {
        lock.lock()
        defer { lock.unlock() }
        var queue = load()
        queue.append("\(songId)|\(Int64(time.timeIntervalSince1970 * 1000))")
        save(queue)
        AppLogger.shared.log("📝 Scrobble queued offline: \(songId) (total: \(queue.count))")
    }

    /// Entries stay persisted until their individual send succeeds — a crash
    /// mid-flush loses nothing (at worst the in-flight scrobble is sent twice).
    func flush() {
        lock.lock()
        guard !isFlushing else { lock.unlock(); return }
        let queue = load()
        guard !queue.isEmpty else { lock.unlock(); return }
        guard let server = ServerManager.shared.currentServer else { lock.unlock(); return }
        isFlushing = true
        lock.unlock()

        AppLogger.shared.log("📤 Flushing \(queue.count) offline scrobbles")
        Task {
            var sent = 0
            for entry in queue {
                let parts = entry.split(separator: "|", maxSplits: 1).map(String.init)
                let time = parts.count == 2 ? Double(parts[1]).map { Date(timeIntervalSince1970: $0 / 1000) } : nil
                do {
                    try await SubsonicClient.shared.scrobble(server: server, id: parts[0], time: time)
                    // Success — now remove this entry from the persisted queue.
                    self.removeFirstOccurrence(of: entry)
                    sent += 1
                } catch {
                    // Server unreachable again — stop; survivors stay persisted
                    // and the next flush picks them up.
                    break
                }
            }
            AppLogger.shared.log("📤 Scrobble flush done: \(sent)/\(queue.count) sent")
            self.lock.withLock { self.isFlushing = false }
        }
    }

    /// Drop a single occurrence (duplicates are legitimate — same song played twice
    /// offline) while holding the lock so concurrent enqueues aren't clobbered.
    private func removeFirstOccurrence(of songId: String) {
        lock.lock()
        defer { lock.unlock() }
        var queue = load()
        if let idx = queue.firstIndex(of: songId) {
            queue.remove(at: idx)
            save(queue)
        }
    }

    func renumber(_ ids: [String: String]) {
        lock.withLock {
            save(load().map { entry in
                let parts = entry.split(separator: "|", maxSplits: 1)
                guard let id = parts.first.flatMap({ ids[String($0)] }) else { return entry }
                return parts.count > 1 ? "\(id)|\(parts[1])" : id
            })
        }
    }

    private func load() -> [String] {
        (UserDefaults.standard.stringArray(forKey: key)) ?? []
    }

    private func save(_ queue: [String]) {
        UserDefaults.standard.set(queue, forKey: key)
    }
}

// MARK: - Favourites

/// Songs favourited or not since the app opened. A list holds copies of its songs, so its hearts
/// would otherwise stay as they were when it loaded. Read and set on the main thread.
@Observable final class SongStars {
    static let shared = SongStars()
    private var changed: [String: Bool] = [:]

    func isStarred(_ song: Song) -> Bool { changed[song.id] ?? song.isStarred }
    func set(_ id: String, _ starred: Bool) { changed[id] = starred }
}

// MARK: - Offline Favourites

/// Songs favourited or unfavourited while the server couldn't be reached, sent once it's back.
/// The latest choice for a song wins.
final class StarQueue {
    static let shared = StarQueue()
    private let key = "aura_pending_stars"
    private let lock = NSLock()
    private var isFlushing = false

    func enqueue(_ id: String, starred: Bool) {
        lock.withLock {
            var pending = load()
            pending[id] = starred
            save(pending)
        }
        AppLogger.shared.log("📝 Favourite kept for later: \(id) \(starred)")
    }

    /// The server took a choice for this song: an older one waiting must not undo it.
    func sent(_ id: String) {
        lock.withLock {
            var pending = load()
            guard pending.removeValue(forKey: id) != nil else { return }
            save(pending)
        }
    }

    func flush() {
        let pending: [String: Bool]? = lock.withLock {
            guard !isFlushing else { return nil }
            isFlushing = true
            return load()
        }
        guard let pending else { return }
        guard !pending.isEmpty, let server = ServerManager.shared.currentServer else {
            lock.withLock { isFlushing = false }
            return
        }
        Task {
            defer { lock.withLock { isFlushing = false } }
            for (id, starred) in pending {
                // Each call takes its song off the list when the server has it, or puts it back.
                if starred {
                    try? await SubsonicClient.shared.star(server: server, id: id)
                } else {
                    try? await SubsonicClient.shared.unstar(server: server, id: id)
                }
                if lock.withLock({ load()[id] }) != nil { break }
            }
        }
    }

    func renumber(_ ids: [String: String]) {
        lock.withLock { save(load().renumbered(ids)) }
    }

    private func load() -> [String: Bool] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: Bool] ?? [:]
    }

    private func save(_ pending: [String: Bool]) {
        UserDefaults.standard.set(pending, forKey: key)
    }
}

// MARK: - Offline Playlist Edits

/// A playlist edit kept for the server. Songs go by id, never by position: a position saved
/// offline points at the wrong row once earlier edits land, so a removal finds its song in
/// the server's list when it is sent.
struct PlaylistEdit: Codable {
    enum Kind: String, Codable { case add, remove, replace }
    let playlistId: String
    let kind: Kind
    var songIds: [String] = []
    /// The playlist's name, which `replace` sends along with its songs.
    var name: String? = nil
}

/// Playlist edits the server couldn't take, sent in the order they were made once it's back.
/// Each shows at once in the playlist's saved copy, so offline the edit reads as done.
@MainActor
final class PlaylistEditQueue {
    static let shared = PlaylistEditQueue()
    private let key = "aura_pending_playlist_edits"
    private var isFlushing = false

    var pendingPlaylistIds: Set<String> { Set(load().map(\.playlistId)) }

    /// False when the songs were kept for later rather than sent. Throws only when the server
    /// refused them.
    @discardableResult
    func add(_ songs: [Song], to playlistId: String) async throws -> Bool {
        try await perform(PlaylistEdit(playlistId: playlistId, kind: .add, songIds: songs.map(\.id))) { $0 + songs }
    }

    /// `indexes`, the rows the user picked, are trusted only when the removal goes at once;
    /// kept for later, the first copy of each song goes.
    @discardableResult
    func remove(_ songIds: [String], at indexes: [Int]? = nil, from playlistId: String) async throws -> Bool {
        try await perform(PlaylistEdit(playlistId: playlistId, kind: .remove, songIds: songIds), indexes: indexes) { songs in
            var left = songs
            for id in songIds { if let i = left.firstIndex(where: { $0.id == id }) { left.remove(at: i) } }
            return left
        }
    }

    /// The whole list in its new order, the way Subsonic takes a reorder.
    @discardableResult
    func replace(_ playlistId: String, name: String, with songs: [Song]) async throws -> Bool {
        try await perform(PlaylistEdit(playlistId: playlistId, kind: .replace, songIds: songs.map(\.id), name: name)) { _ in songs }
    }

    private func perform(_ edit: PlaylistEdit, indexes: [Int]? = nil, local: ([Song]) -> [Song]) async throws -> Bool {
        // An older edit of this playlist still waiting goes first, or the two would land swapped.
        let waiting = pendingPlaylistIds.contains(edit.playlistId)
        if !waiting, let server = ServerManager.shared.currentServer {
            do {
                try await send(edit, indexes: indexes, server: server)
                return true
            } catch where Self.refused(error) {
                throw error
            } catch {}
        }
        save(load() + [edit])
        OfflinePlaylistsStore.shared.applyLocally(edit.playlistId, local)
        AppLogger.shared.log("📝 Playlist edit kept for later: \(edit.kind.rawValue) \(edit.playlistId)")
        if waiting { flush() }
        return false
    }

    func flush() {
        guard !isFlushing, !load().isEmpty, let server = ServerManager.shared.currentServer else { return }
        isFlushing = true
        Task {
            defer { isFlushing = false }
            while let edit = load().first {
                do {
                    try await send(edit, indexes: nil, server: server)
                } catch where Self.refused(error) {
                    // It will never be taken (the playlist is gone, or not ours): waiting
                    // would hold every edit behind it.
                    AppLogger.shared.log("⚠️ Playlist edit refused, dropped: \(edit.kind.rawValue) \(edit.playlistId)")
                } catch {
                    break // Still out of reach: it stays first in line for the next time.
                }
                save(Array(load().dropFirst()))
            }
        }
    }

    private func send(_ edit: PlaylistEdit, indexes: [Int]?, server: ServerConfig) async throws {
        let client = SubsonicClient.shared
        switch edit.kind {
        case .add:
            try await client.addSongsToPlaylist(server: server, playlistId: edit.playlistId, songIds: edit.songIds)
        case .remove:
            var positions = indexes ?? []
            if indexes == nil {
                // One row per id, as they stand on the server now.
                let entries = try await client.getPlaylist(server: server, id: edit.playlistId).entry ?? []
                for id in edit.songIds {
                    if let i = entries.indices.first(where: { entries[$0].id == id && !positions.contains($0) }) {
                        positions.append(i)
                    }
                }
            }
            guard !positions.isEmpty else { return }
            try await client.removeSongsFromPlaylist(server: server, playlistId: edit.playlistId, songIndexes: positions)
        case .replace:
            try await client.createPlaylist(server: server, name: edit.name ?? "", songIds: edit.songIds,
                                            playlistId: edit.playlistId)
        }
    }

    /// The server answered no, as opposed to not answering.
    private static func refused(_ error: Error) -> Bool {
        if case SubsonicClientError.apiError = error { return true }
        return false
    }

    func renumber(_ ids: [String: String]) {
        save(load().map { edit in
            var edit = edit
            edit.songIds = edit.songIds.map { ids[$0] ?? $0 }
            return edit
        })
    }

    private func load() -> [PlaylistEdit] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([PlaylistEdit].self, from: data)) ?? []
    }

    private func save(_ edits: [PlaylistEdit]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(edits), forKey: key)
    }
}

// MARK: - Song Ratings

/// Ratings set in Aura. A song carries the server's rating; one set here shows at once,
/// and waits in the pending list until the server has taken it — offline, until it is
/// back.
@Observable
final class SongRatings {
    static let shared = SongRatings()
    private let pendingKey = "aura_pending_ratings"
    private var local: [String: Int] = [:]
    @ObservationIgnored private var isFlushing = false

    func rating(for song: Song) -> Int { local[song.id] ?? song.userRating ?? 0 }

    /// `rating` 0 clears it.
    func set(_ rating: Int, for song: Song) {
        // An imported song's rating could never reach the server, and a pending one that
        // can't be sent stops every rating queued behind it.
        guard !song.isPreview, !song.isLocal else { return }
        local[song.id] = rating
        var pending = loadPending()
        pending[song.id] = rating
        savePending(pending)
        flush()
    }

    func flush() {
        guard !isFlushing, let server = ServerManager.shared.currentServer,
              !AppSettings.shared.offlineMode else { return }
        let pending = loadPending()
        guard !pending.isEmpty else { return }
        isFlushing = true
        Task { @MainActor in
            defer { isFlushing = false }
            for (id, rating) in pending {
                do {
                    try await SubsonicClient.shared.setRating(server: server, id: id, rating: rating)
                } catch {
                    AppLogger.shared.log("⭐️ Rating kept for later: \(error.localizedDescription)")
                    return
                }
                // A newer rating set meanwhile stays pending.
                var now = loadPending()
                if now[id] == rating { now[id] = nil; savePending(now) }
            }
        }
    }

    func renumber(_ ids: [String: String]) {
        local = local.renumbered(ids)
        savePending(loadPending().renumbered(ids))
    }

    private func loadPending() -> [String: Int] {
        UserDefaults.standard.dictionary(forKey: pendingKey) as? [String: Int] ?? [:]
    }

    private func savePending(_ pending: [String: Int]) {
        UserDefaults.standard.set(pending, forKey: pendingKey)
    }
}

extension AppSettings {
    /// The quality to stream at now: the cellular one on cellular data, when it is set.
    var effectiveStreamingQuality: StreamingQuality {
        if let cellularQuality, ServerManager.shared.isExpensiveNetwork { return cellularQuality }
        return streamingQuality
    }
}


/// Big caches kept as files rather than in UserDefaults: iOS wants an app's defaults under
/// 4 MB, and past that writes can go missing — once the list of servers with them.
enum BlobStore {
    private static let folder: URL = {
        let url = URL.applicationSupportDirectory.appending(path: "Blobs", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static func data(forKey key: String) -> Data? {
        let url = folder.appending(path: key)
        if let data = try? Data(contentsOf: url) { return data }
        // Still in UserDefaults from an older version: the first read moves it over.
        guard let old = UserDefaults.standard.data(forKey: key) else { return nil }
        if write(old, to: url) { UserDefaults.standard.removeObject(forKey: key) }
        return old
    }

    static func set(_ data: Data, forKey key: String) {
        if write(data, to: folder.appending(path: key)) { UserDefaults.standard.removeObject(forKey: key) }
    }

    /// Readable before the phone's first unlock, as defaults are: iOS can start the app in
    /// the background then, and an unreadable file would be taken for an empty one.
    private static func write(_ data: Data, to url: URL) -> Bool {
        (try? data.write(to: url, options: [.atomic, .noFileProtection])) != nil
    }
}
