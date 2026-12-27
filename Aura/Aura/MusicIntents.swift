import AppIntents

// Live Activities are the phone's; the Mac gets the Shortcuts below.
#if os(iOS)
struct PlayPauseIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Play or Pause"
    static var description: IntentDescription = "Toggles playback"
    static var openAppWhenRun: Bool = false
    static var isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await MainActor.run { AudioPlayer.shared.togglePlayPause() }
        #endif
        return .result()
    }
}

struct NextTrackIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Next Track"
    static var description: IntentDescription = "Skips to next track"
    static var openAppWhenRun: Bool = false
    static var isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await MainActor.run { AudioPlayer.shared.next() }
        #endif
        return .result()
    }
}

struct PreviousTrackIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Previous Track"
    static var description: IntentDescription = "Goes to previous track"
    static var openAppWhenRun: Bool = false
    static var isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await MainActor.run { AudioPlayer.shared.previous() }
        #endif
        return .result()
    }
}

/// The widget's heart. Runs in the app, like the transport above.
struct FavoriteIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Favourite Current Song"
    static var openAppWhenRun: Bool = false
    static var isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await MainActor.run { AudioPlayer.shared.toggleFavorite() }
        #endif
        return .result()
    }
}

/// The playlist widget's play button. It begins playback from cold, so it asks for the
/// audio session rather than the Live Activity the transport intents modify; either way
/// the work runs in the app, which has the server credentials and the player.
struct PlayPlaylistWidgetIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Play Playlist"
    static var description: IntentDescription = "Plays the playlist shown in the widget."
    static var openAppWhenRun: Bool = false
    static var isDiscoverable: Bool = false

    @Parameter(title: "Playlist ID")
    var playlistID: String?

    @Parameter(title: "Playlist Name")
    var playlistName: String?

    init() {}

    init(playlistID: String, playlistName: String) {
        self.playlistID = playlistID
        self.playlistName = playlistName
    }

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        guard let playlistID, let server = ServerManager.shared.currentServer else { return .result() }

        var songs: [Song] = []
        var name = playlistName ?? ""
        if !AppSettings.shared.offlineMode,
           let found = try? await SubsonicClient.shared.getPlaylist(server: server, id: playlistID) {
            songs = found.entry ?? []
            name = found.name
        } else if let saved = await MainActor.run(body: {
            OfflinePlaylistsStore.shared.playlists.first { $0.id == playlistID }
        }),
        !saved.songs.isEmpty {
            // The widget is often reached when the server is not, so the saved copy will do.
            songs = saved.songs
            name = saved.name
        }
        guard let first = songs.first else { return .result() }

        let source = PlaybackSource.playlist(id: playlistID, name: name)
        await MainActor.run {
            AudioPlayer.shared.playSong(first, fromQueue: songs, startIndex: 0, source: source)
        }
        #endif
        return .result()
    }
}
#endif

// MARK: - Siri App Shortcuts (app target only)
//
// Discoverable AppIntents + an AppShortcutsProvider so playback can be driven
// hands-free: "Hey Siri, pause Aura", "next track in Aura", "shuffle Aura".
// Kept out of the widget target, which uses the LiveActivityIntents above.
#if !WIDGET_EXTENSION

// Every playback intent below conforms to `AudioPlaybackIntent` rather than plain
// `AppIntent`.
//
// That protocol is the contract that lets an intent run in the background AND take the
// audio session. A plain `AppIntent` is allowed to run but has no standing to start or
// resume audio, so "Play Aura" with the app closed was at best unreliable.
// `AudioStartingIntent` is its stricter form, for the one intent here that begins playback
// from nothing.
//
// `openAppWhenRun` stays false throughout: bringing the app to the front to press play is
// exactly what asking out loud was meant to avoid.

/// The only one that can answer from cold, hence `AudioStartingIntent`.
struct SiriPlayIntent: AudioStartingIntent {
    static var title: LocalizedStringResource = "Play Music"
    static var description = IntentDescription("Resumes Aura, or starts something if nothing is loaded.")
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult {
        await AudioPlayer.shared.playSomething()
        return .result()
    }
}

struct SiriPlayPauseIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Play or Pause"
    static var description = IntentDescription("Toggles playback in Aura.")
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult {
        await MainActor.run { AudioPlayer.shared.togglePlayPause() }
        return .result()
    }
}

struct SiriNextTrackIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Next Track"
    static var description = IntentDescription("Skips to the next track in Aura.")
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult {
        await MainActor.run { AudioPlayer.shared.next() }
        return .result()
    }
}

struct SiriPreviousTrackIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Previous Track"
    static var description = IntentDescription("Goes to the previous track in Aura.")
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult {
        await MainActor.run { AudioPlayer.shared.previous() }
        return .result()
    }
}

/// Shuffle and repeat set to a given state, not only flipped: a shortcut that turns
/// shuffle on must leave it on, whatever it was before (#59). Flipping stays the default,
/// so shortcuts made before keep doing what they did.
enum ShuffleChoice: String, AppEnum {
    case toggle, on, off
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Shuffle"
    static var caseDisplayRepresentations: [ShuffleChoice: DisplayRepresentation] = [
        .toggle: "Toggle", .on: "On", .off: "Off"
    ]
}

enum RepeatChoice: String, AppEnum {
    case cycle, off, all, one
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Repeat"
    static var caseDisplayRepresentations: [RepeatChoice: DisplayRepresentation] = [
        .cycle: "Toggle", .off: "Off", .all: "All", .one: "One"
    ]
}

struct SiriShuffleIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Shuffle"
    static var description = IntentDescription("Toggles shuffle in Aura.")
    static var openAppWhenRun = false
    @Parameter(title: "Mode", default: .toggle) var mode: ShuffleChoice
    func perform() async throws -> some IntentResult {
        await MainActor.run {
            let player = AudioPlayer.shared
            switch mode {
            case .toggle: player.toggleShuffle()
            case .on: if !player.isShuffled { player.toggleShuffle() }
            case .off: if player.isShuffled { player.toggleShuffle() }
            }
        }
        return .result()
    }
}

struct SiriRepeatIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Repeat"
    static var description = IntentDescription("Cycles repeat in Aura: off, all, then one.")
    static var openAppWhenRun = false
    @Parameter(title: "Mode", default: .cycle) var mode: RepeatChoice
    func perform() async throws -> some IntentResult {
        await MainActor.run {
            let player = AudioPlayer.shared
            let wanted: RepeatMode? = switch mode {
            case .cycle: nil
            case .off: .off
            case .all: .all
            case .one: .one
            }
            guard let wanted else { player.cycleRepeat(); return }
            // Through the same cycle as the button, so a phone driving another device sends
            // the same commands. Steps counted first: a remote player's mode only comes
            // back later, so testing it after each step would overshoot.
            var steps = 0, mode = player.repeatMode
            while mode != wanted, steps < 3 { mode = mode.next; steps += 1 }
            for _ in 0..<steps { player.cycleRepeat() }
        }
        return .result()
    }
}

/// The sleep timer from a shortcut: a number of minutes, or the end of the song playing
/// (#59). "Play this playlist, shuffled, and stop in 30 minutes" is one automation.
struct SleepTimerIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Sleep Timer"
    static var description = IntentDescription("Sets a sleep timer in Aura.")
    static var openAppWhenRun = false
    @Parameter(title: "Minutes", default: 30, inclusiveRange: (1, 600)) var minutes: Int
    @Parameter(title: "End of Song", default: false) var endOfSong: Bool
    func perform() async throws -> some IntentResult {
        await MainActor.run {
            if endOfSong { AudioPlayer.shared.startSleepTimerEndOfSong() }
            else { AudioPlayer.shared.startSleepTimer(minutes: minutes) }
        }
        return .result()
    }
}

struct CancelSleepTimerIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Turn Off Sleep Timer"
    static var description = IntentDescription("Turns off the sleep timer in Aura.")
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult {
        await MainActor.run { AudioPlayer.shared.cancelSleepTimer() }
        return .result()
    }
}

/// Your favourite songs, shuffled — the one thing worth asking for by voice with no name
/// to give, at the wheel especially.
struct SiriPlayFavouritesIntent: AudioStartingIntent {
    static var title: LocalizedStringResource = "Play Favourites"
    static var description = IntentDescription("Shuffles your favourite songs in Aura.")
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult {
        guard let server = ServerManager.shared.currentServer else { throw AuraIntentError.noServer }
        guard let starred = try? await SubsonicClient.shared.getStarred2(server: server) else {
            throw AuraIntentError.unreachable
        }
        let songs = starred.song ?? []
        guard !songs.isEmpty else { throw AuraIntentError.empty(String(localized: "Favourites")) }
        await MainActor.run { AudioPlayer.shared.playShuffled(songs, source: .favorites) }
        return .result()
    }
}

/// Favouriting touches the library, not the audio session, so a plain `AppIntent` is the
/// honest conformance — claiming playback rights it does not need would be worse, not safer.
struct SiriFavouriteIntent: AppIntent {
    static var title: LocalizedStringResource = "Favourite Current Song"
    static var description = IntentDescription("Adds the song playing in Aura to your favourites.")
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult {
        await MainActor.run { AudioPlayer.shared.toggleFavorite() }
        return .result()
    }
}

struct AuraAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SiriPlayIntent(),
            phrases: [
                "Play \(.applicationName)",
                "Play music on \(.applicationName)",
                "Start \(.applicationName)"
            ],
            shortTitle: "Play",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: SiriPlayPauseIntent(),
            phrases: [
                "Play or pause \(.applicationName)",
                "Pause \(.applicationName)",
                "Resume \(.applicationName)"
            ],
            shortTitle: "Play / Pause",
            systemImageName: "playpause.fill"
        )
        AppShortcut(
            intent: SiriNextTrackIntent(),
            phrases: [
                "Skip in \(.applicationName)",
                "Next track in \(.applicationName)",
                "Play the next song in \(.applicationName)"
            ],
            shortTitle: "Next Track",
            systemImageName: "forward.fill"
        )
        AppShortcut(
            intent: SiriPreviousTrackIntent(),
            phrases: [
                "Previous track in \(.applicationName)",
                "Go back a track in \(.applicationName)"
            ],
            shortTitle: "Previous Track",
            systemImageName: "backward.fill"
        )
        AppShortcut(
            intent: SiriShuffleIntent(),
            phrases: [
                "Shuffle \(.applicationName)",
                "Toggle shuffle in \(.applicationName)"
            ],
            shortTitle: "Shuffle",
            systemImageName: "shuffle"
        )
        // The three parameterised ones. A spoken phrase resolves its parameter only against
        // the values `suggestedEntities()` supplied beforehand, which is why playlists,
        // recent albums and the songs played most work this way while the library at large
        // does not — and why all are still fully usable by name in the Shortcuts app, where
        // you type it. An app has ten of these: Repeat gave its place to songs, and stays
        // in the Shortcuts app.
        AppShortcut(
            intent: PlaySongIntent(),
            phrases: [
                "Play \(\.$song) in \(.applicationName)"
            ],
            shortTitle: "Play Song",
            systemImageName: "music.note"
        )
        AppShortcut(
            intent: PlayPlaylistIntent(),
            phrases: [
                "Play \(\.$playlist) in \(.applicationName)",
                "Play the \(\.$playlist) playlist in \(.applicationName)"
            ],
            shortTitle: "Play Playlist",
            systemImageName: "music.note.list"
        )
        AppShortcut(
            intent: PlayAlbumIntent(),
            phrases: [
                "Play the album \(\.$album) in \(.applicationName)",
                "Play \(\.$album) album in \(.applicationName)"
            ],
            shortTitle: "Play Album",
            systemImageName: "square.stack"
        )
        AppShortcut(
            intent: SiriPlayFavouritesIntent(),
            phrases: [
                "Play my favourites in \(.applicationName)",
                "Play my favorites in \(.applicationName)",
                "Shuffle my favourites in \(.applicationName)",
                "Shuffle my favorites in \(.applicationName)"
            ],
            shortTitle: "Favourites",
            systemImageName: "heart.circle.fill"
        )
        AppShortcut(
            intent: SiriFavouriteIntent(),
            phrases: [
                "Favourite this in \(.applicationName)",
                "Favorite this song in \(.applicationName)",
                "Like this in \(.applicationName)"
            ],
            shortTitle: "Favourite",
            systemImageName: "heart.fill"
        )
    }
}

#endif
