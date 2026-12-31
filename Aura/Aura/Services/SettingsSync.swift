import Foundation

/// Carries the settings that are a matter of taste between the listener's devices, over the
/// same iCloud store as `PinSync` and under the same last-write-wins rule.
///
/// Off until it is switched on, on each device: the first one publishes what it has, the
/// next ones take it. On by itself, an update would have put one device's looks on another.
@MainActor
final class SettingsSync {
    static let shared = SettingsSync()

    nonisolated static let enabledKey = "settings_sync"
    private static let payloadKey = "aura.settings.payload"
    private static let stampKey = "aura.settings.stamp"
    private static let localStampKey = "aura.settings.localStamp"
    private static let lastKey = "aura.settings.last"

    /// The fields of `SettingsData` that travel. A list of what goes rather than of what
    /// stays, so a field added later stays home until someone adds it here: addresses,
    /// account names, sound quality and the equalizer of the moment never leave a device.
    nonisolated static let fields: Set<String> = {
        var fields: Set<String> = [
            "replayGain", "crossfadeSeconds", "lockScreenSkip", "playerSkip", "skipBack", "skipForward", "showStatsOnHome", "homeTitleStyle",
            "homeCustomTitle", "homeSectionOrder", "listDensity", "showUpNext", "showPlayCounts",
            "showSongHearts", "showSongQuality", "appAccentColor", "customAccentRGB", "activeTheme", "appearanceMode",
            "displayFont", "landscapeClockEnabled", "betaKaraokeLyrics", "translateLyrics",
            "eqCustomCurve", "eqProfiles", "wrappedShowOnHome", "radarEnabled",
        ]
        #if os(iOS)
        // The tab bar and the Library's rows, which the Mac's sidebar has no use for.
        fields.formUnion(["tabOrder", "enabledLibraryCategories"])
        #endif
        return fields
    }()

    /// The settings kept as plain defaults that travel too.
    nonisolated static let defaultsKeys: [String] = [
        "player_buttons", "artist_sections", "lyrics_size", "lyricsBlurNeighbours", AudioPlayer.autoplayKey,
        MixPreferences.timeOfDayKey, MixPreferences.genreMixesKey, MixPreferences.discoverKey,
        MixPreferences.genresKey, MixPreferences.lengthKey, MixPreferences.blendGenresKey,
        MixPreferences.excludedGenresKey, FolderSort.key,
        "albums_sort", "albums_reversed", "artists_sort", "artists_reversed",
        "genres_sort", "genres_reversed", "playlists_sort", "playlists_pinned_on_top",
    ] + MixGenerator.Mood.allCases.map(MixPreferences.moodKey)

    private let store = NSUbiquitousKeyValueStore.default
    private let defaults = UserDefaults.standard
    private var pendingCheck = false

    private init() {}

    var isOn: Bool { defaults.bool(forKey: Self.enabledKey) }

    /// Called once at launch, from each app's entry point.
    func start() {
        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: .main
        ) { [weak self] note in
            let reason = note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            MainActor.assumeIsolated {
                // Anything written before iCloud's first download was thrown away by the
                // system: what came down wins over the stamp this device gave itself.
                if reason == NSUbiquitousKeyValueStoreInitialSyncChange {
                    self?.forgetSent()
                }
                self?.pull()
                self?.scheduleCheck()
            }
        }
        // Every setting ends up in the defaults, so one observer sees them all. No queue here:
        // with `.main`, whoever writes a setting waits for the main thread, and the app froze
        // when the main thread was itself waiting for that writer.
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: nil
        ) { [weak self] _ in
            Task { @MainActor in self?.scheduleCheck() }
        }
        guard isOn else { return }
        store.synchronize()
        pull()
        scheduleCheck()
    }

    /// Switched on here: the settings already in iCloud if there are some, else this device's.
    func turnOn() {
        store.synchronize()
        forgetSent()
        pull()
        // Time for what another device just wrote to come down before anything is sent over it.
        scheduleCheck(after: 15)
    }

    private func forgetSent() {
        defaults.removeObject(forKey: Self.localStampKey)
        defaults.removeObject(forKey: Self.lastKey)
    }

    /// A slider writes many times a second and iCloud limits how often it is written to: one
    /// look two seconds later is enough for all of it.
    private func scheduleCheck(after seconds: Double = 2) {
        guard isOn, !pendingCheck else { return }
        pendingCheck = true
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            pendingCheck = false
            pushIfChanged()
        }
    }

    private func pushIfChanged() {
        guard isOn, let local = localPayload(), let data = Self.encode(local),
              data != defaults.data(forKey: Self.lastKey) else { return }
        // Over what is there: a field only another kind of device writes stays in place.
        let remote = store.data(forKey: Self.payloadKey).flatMap(Self.decode) ?? [:]
        store.set(Self.encode(Self.merged(remote, with: local)), forKey: Self.payloadKey)
        let stamp = Date().timeIntervalSince1970
        store.set(stamp, forKey: Self.stampKey)
        let accepted = store.synchronize()
        defaults.set(stamp, forKey: Self.localStampKey)
        defaults.set(data, forKey: Self.lastKey)
        AppLogger.shared.log("☁️ SettingsSync push: \(data.count) bytes, store \(accepted ? "accepted" : "REFUSED")")
    }

    private func pull() {
        let stamp = store.double(forKey: Self.stampKey)
        guard isOn, stamp > defaults.double(forKey: Self.localStampKey),
              let remote = store.data(forKey: Self.payloadKey).flatMap(Self.decode) else { return }
        let settings = AppSettings.shared
        settings.save()   // what is on screen, before anything is laid over it
        guard let stored = defaults.data(forKey: AppSettings.settingsKey),
              let merged = Self.settings(stored, taking: remote["settings"] ?? [:]) else {
            AppLogger.shared.log("☁️ SettingsSync pull: settings from a newer version, left alone")
            return
        }
        defaults.set(merged, forKey: AppSettings.settingsKey)
        settings.load()
        for (key, value) in remote["defaults"] ?? [:] where Self.defaultsKeys.contains(key) {
            defaults.set(value, forKey: key)
        }
        defaults.set(stamp, forKey: Self.localStampKey)
        // Compared with what this device holds now, not with what came: a version that
        // knows fewer settings would otherwise send its own back, for ever.
        defaults.set(localPayload().flatMap(Self.encode), forKey: Self.lastKey)
        AudioPlayer.shared.applyOutputVolume()
        EqualizerManager.shared.refresh()
        AppLogger.shared.log("☁️ SettingsSync pull: settings taken from iCloud")
    }

    private func localPayload() -> [String: [String: Any]]? {
        guard let stored = defaults.data(forKey: AppSettings.settingsKey) else { return nil }
        var plain: [String: Any] = [:]
        for key in Self.defaultsKeys { plain[key] = defaults.object(forKey: key) }
        return ["settings": Self.travelling(stored), "defaults": plain]
    }

    // MARK: The pure half, tested

    /// The part of the stored settings that may leave the device.
    nonisolated static func travelling(_ stored: Data) -> [String: Any] {
        ((try? JSONSerialization.jsonObject(with: stored)) as? [String: Any] ?? [:])
            .filter { fields.contains($0.key) }
    }

    /// The stored settings with the travelling fields that came laid over them, or nil when
    /// this version can't read the result: a list with a tab it doesn't know would otherwise
    /// fail to load and reset every setting.
    nonisolated static func settings(_ stored: Data, taking remote: [String: Any]) -> Data? {
        guard var local = (try? JSONSerialization.jsonObject(with: stored)) as? [String: Any] else { return nil }
        for (key, value) in remote where fields.contains(key) { local[key] = value }
        guard let data = try? JSONSerialization.data(withJSONObject: local),
              (try? JSONDecoder().decode(SettingsData.self, from: data)) != nil else { return nil }
        return data
    }

    nonisolated static func merged(_ remote: [String: [String: Any]],
                                   with local: [String: [String: Any]]) -> [String: [String: Any]] {
        remote.merging(local) { old, new in old.merging(new) { _, mine in mine } }
    }

    nonisolated static func encode(_ payload: [String: [String: Any]]) -> Data? {
        guard JSONSerialization.isValidJSONObject(payload) else { return nil }
        return try? JSONSerialization.data(withJSONObject: payload, options: .sortedKeys)
    }

    nonisolated static func decode(_ data: Data) -> [String: [String: Any]]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: [String: Any]]
    }
}
