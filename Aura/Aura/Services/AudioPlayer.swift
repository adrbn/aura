import Foundation
import AVFoundation
import MediaPlayer
import SwiftUI
#if os(iOS)
import ActivityKit
import StoreKit
import WidgetKit
#endif

@Observable
final class AudioPlayer {
    static let shared = AudioPlayer()
    /// A preview is thirty seconds cut from the middle of a song: it fades out over its last
    /// few rather than stopping dead.
    private static let previewFade: TimeInterval = 3

    var currentSong: Song? {
        // The pitch is for the song it was set on: the next one starts back at 0.
        didSet {
            guard oldValue?.id != currentSong?.id else { return }
            CurrentSongRows.shared.set(currentSong?.id)
            if pitchSemitones != 0 { pitchSemitones = 0 }
            #if os(iOS)
            if let currentSong, remote == nil, CastLink.shared.isActive { CastLink.shared.load(currentSong, playing: isPlaying) }
            #endif
        }
    }
    var queue: [Song] = [] { didSet { syncQueueToRemote() } }
    var userQueue: [Song] = [] { didSet { syncQueueToRemote() } }
    var queueIndex: Int = 0
    /// The last like on its way to the server; the next one waits its turn behind it.
    @ObservationIgnored private var favoriteRequest: Task<Void, Never>?
    /// Bumped each time a song becomes a favourite — drives the one-shot sparkle burst.
    var favoriteCelebration = 0

    /// Which way the last song change went: +1 forward, -1 backward — or 0 when a preview
    /// became its own song, which dissolves in place rather than sliding. Drives the Now
    /// Playing slide transition.
    ///
    /// It lives here, not in the view, because the view only ever sees *some* of the
    /// song changes. Autoplay, the lock screen, CarPlay and Siri all move the queue
    /// without any on-screen gesture, and a view-owned flag would keep serving the
    /// stale direction from the last thing the user touched. Worse, `previous()`
    /// restarts the track instead of moving when past 3 s, so a view that set "-1"
    /// on the gesture left it wrong even though nothing had changed.
    var songChangeDirection: Int = 1
    /// Output level, 0...1, independent of the system volume.
    ///
    /// Desktop music apps are expected to have their own fader — you set the app against
    /// everything else once and leave the system volume alone. Persisted, because a level
    /// that resets on every launch is worse than none at all.
    // A silent fader is never kept: one saved at 0 left the app mute with nothing to raise it.
    var volume: Double = (UserDefaults.standard.object(forKey: "aura_volume") as? Double).flatMap { $0 > 0 ? $0 : nil } ?? 1 {
        didSet {
            // Remote, the other device's volume is shown here, never applied or kept here.
            if let remote { if !isMirroring { remote(.volume(volume)) }; return }
            applyOutputVolume()
            UserDefaults.standard.set(volume, forKey: "aura_volume")
        }
    }
    var isPlaying = false {
        didSet {
            #if os(tvOS)
            // While music plays, the TV's screen saver stays away: Now Playing is the screen (#74).
            if isPlaying != oldValue { UIApplication.shared.isIdleTimerDisabled = isPlaying }
            #endif
        }
    }
    /// Set while this player is a remote for Aura on a Mac (`RemoteLink`): every transport
    /// command goes there instead of to the local player.
    @ObservationIgnored var remote: ((RemoteLink.Command) -> Void)?
    /// True while `RemoteLink` writes the other device's state in, so it isn't sent back.
    @ObservationIgnored var isMirroring = false
    /// The other device's moment and when it was reported, for `liveTime` while mirroring.
    @ObservationIgnored var remoteAnchor: (time: TimeInterval, at: Date)?
    /// The lyrics correction of the device played on, while this one is its remote.
    @ObservationIgnored var remoteLyricsOffset: Double?
    @ObservationIgnored private var queueSyncPending = false

    /// A queue edited here while playing on another device goes there, once per change
    /// however many steps it took (a removal moves the index too).
    private func syncQueueToRemote() {
        guard remote != nil, !isMirroring, !queueSyncPending else { return }
        queueSyncPending = true
        DispatchQueue.main.async { [self] in
            queueSyncPending = false
            remote?(.setQueue(.init(songs: queue, upNext: userQueue, index: queueIndex)))
        }
    }
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0
    // Told to the system from here: "Shuffle" on an album, a restored session and the radio
    // set them without it, and a car's own button then asked for the mode already on.
    var isShuffled = false { didSet { if isShuffled != oldValue { syncRemoteModes() } } }
    var repeatMode: RepeatMode = .off { didSet { if repeatMode != oldValue { syncRemoteModes() } } }
    var isShowingNowPlaying = false
    var pendingArtistId: String?
    var pendingAlbumId: String?
    /// A preview's release, opened from the player's title: its page, to hear and get the rest.
    var pendingRelease: RadarRelease?
    var isRadioMode = false
    var isShowingRadioPlaylist = false {
        didSet { if isShowingRadioPlaylist { radioOpenRequestedAt = .now } }
    }
    /// When the radio page was last asked for. A request the Playlists tab only finds later,
    /// on its next appearance, is stale: it pushed the page long after anyone wanted it.
    var radioOpenRequestedAt: Date?
    /// Nonstop's page opens on Home, under its card, not with the radios in Playlists.
    var pendingNonstopOpen = false
    /// The radio page on screen, so going offline or back online can open it again in the
    /// tabs it rebuilds.
    @ObservationIgnored var radioPageOpen = false
    @ObservationIgnored var radioPageClosedAt: Date?
    var pendingRadioOpen = false
    var pendingFavoritesOpen = false
    var pendingGenreName: String?
    var pendingRecentlyPlayedOpen = false
    var pendingFrequentlyPlayedOpen = false
    /// A Library page to open from Now Playing: Songs (its source), Downloaded (its menu).
    var pendingLibraryPage: LibraryCategory?
    /// Set when the user taps a "mix" playback source on Now Playing — Home opens that mix.
    var pendingMixId: String?
    var pendingWrappedPeriod: WrappedPeriod?
    var playbackSource: PlaybackSource = .unknown
    var pendingPlaylistId: String?
    var lyrics: [LyricsLine] = []
    var lyricsSource: LyricsSource = .structured
    var lyricsStatus: String = ""
    /// Lyrics that only say there are none to sing: a lone "Instrumental" line.
    var lyricsAreInstrumental: Bool {
        !lyrics.isEmpty && lyrics.allSatisfy {
            $0.text.range(of: #"^\W*instrumental\W*$"#, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }
    /// True while lyrics are being fetched. The empty-state ("No lyrics available") must
    /// wait on this being false — otherwise it flashes before any source has been tried.
    var isLoadingLyrics = false
    /// Which lyrics fetch is the current one. Bumped by every `loadLyrics`, so a fetch still
    /// running for the song before — a slow server, a retry — can neither put its words on
    /// this song nor end this song's spinner when it lands.
    private var lyricsGeneration = 0
    private var lyricsTask: Task<Void, Never>?
    /// The next song's lyrics, looked for near the end of this one; `lines` nil means none.
    private struct AheadLyrics {
        let songId: String
        let generation: Int
        var lines: [LyricsLine]?
        var source: LyricsSource?
        var done = false
    }
    private var aheadLyrics: AheadLyrics?
    private var aheadLyricsTask: Task<Void, Never>?
    private var aheadGeneration = 0
    /// Lyrics looked for on behalf of the watch, by fetch: they never show here.
    private var watchLyrics: [Int: [LyricsLine]] = [:]
    var isShowingQueue = false
    var radioPlaylistSongs: [Song] = []
    var radioPlaylistName: String = ""
    var radioPlaylistCoverArt: String?
    private var radioPlayedIds: Set<String> = []  // All song IDs played/queued in this radio session
    private(set) var isFetchingRadioSongs = false  // Guard against concurrent fetches
    /// Which radio is the current one. Bumped whenever a new radio replaces the last, so a
    /// fetch still running for the old one can neither add its songs to the new one nor
    /// switch off the new one's loader when it lands.
    private var radioGeneration = 0
    private var radioFetchTimestamp: Date?  // Cache: skip refetch if < 5 min old
    var sleepTimerRemaining: TimeInterval = 0
    var sleepTimerActive: Bool = false
    var sleepTimerEndOfSong: Bool = false
    var bufferProgress: Double = 0
    /// True while a freshly-selected track is loading and hasn't reached
    /// `readyToPlay` yet — drives the shimmering progress bar in Now Playing.
    var isBuffering = false
    var isBuildingQueue = false  // True while fetching similar songs for autoplay

    private var player: AVPlayer? {
        // A player made again for the same song (a retry, a quality change) starts at 1×:
        // it keeps the pitch still shown instead of dropping it until the next song.
        didSet {
            if pitchSemitones != 0 || playbackSpeed != 1 {
                player?.currentItem?.audioTimePitchAlgorithm = pitchAlgorithm
                player?.defaultRate = playRate
            }
            #if os(macOS)
            // Each song gets a new player: the output picked in the player bar goes with it.
            if let chosen = oldValue?.audioOutputDeviceUniqueID { macOutputDevice = chosen }
            if let device = macOutputDevice, player?.audioOutputDeviceUniqueID != device {
                player?.audioOutputDeviceUniqueID = device
            }
            #endif
        }
    }
    #if os(macOS)
    private var macOutputDevice: String?
    /// The player the Mac's output picker routes; it follows each new one.
    var outputPlayer: AVPlayer? { player }
    #endif
    /// The song fading out under the next one during a crossfade, on a player of its own.
    private var fadingPlayer: AVPlayer?
    private var crossfadeTask: Task<Void, Never>?
    /// How far the incoming song has faded in: 1 outside a crossfade.
    private var fadeInLevel: Float = 1

    /// The song played up or down by whole semitones. It is a
    /// turntable's pitch — the speed goes with it — since AVPlayer can't move one without the
    /// other. Back to 0 at the next song.
    var pitchSemitones = 0 {
        didSet {
            guard pitchSemitones != oldValue else { return }
            // Controlling another device: the pitch is its player's, sent there.
            if let remote, !isMirroring { remote(.pitch(pitchSemitones)) } else { applyPitch(reseek: true) }
        }
    }

    /// The speed the pitch sets, passed to the Lock Screen and the car so their bar keeps time.
    private var pitchRate: Float { Float(pow(2, Double(pitchSemitones) / 12)) }

    /// Playback speed, for podcasts, audiobooks and practice: unlike the pitch, the voice
    /// keeps its pitch, and the speed stays from song to song until it is set back to 1×.
    var playbackSpeed: Float = UserDefaults.standard.object(forKey: "aura_playback_speed") as? Float ?? 1 {
        didSet {
            guard playbackSpeed != oldValue else { return }
            UserDefaults.standard.set(playbackSpeed, forKey: "aura_playback_speed")
            applyPitch(reseek: true)
        }
    }
    static let speeds: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3]
    /// One 5 % step slower or faster, from half speed to three times (#103).
    static func speed(_ speed: Float, steps: Int) -> Float {
        min(3, max(0.5, ((speed * 20).rounded() + Float(steps)) / 20))
    }

    /// Both together: the pitch's speed times the chosen one.
    private var playRate: Float { pitchRate * playbackSpeed }
    /// A pitch moves the speed with it (varispeed); a speed alone keeps the voice's pitch.
    private var pitchAlgorithm: AVAudioTimePitchAlgorithm {
        pitchSemitones == 0 && playbackSpeed != 1 ? .timeDomain : .varispeed
    }

    private func applyPitch(reseek: Bool = false) {
        guard let player else { return }
        let changed = player.currentItem?.audioTimePitchAlgorithm != pitchAlgorithm
        player.currentItem?.audioTimePitchAlgorithm = pitchAlgorithm
        player.defaultRate = playRate
        if player.rate != 0 { player.rate = playRate }
        // A new algorithm only takes hold once the audio is rendered again: a seek to where
        // it is does that without a gap worth hearing.
        if reseek && changed, let item = player.currentItem {
            item.seek(to: item.currentTime(), toleranceBefore: .zero, toleranceAfter: .zero, completionHandler: nil)
        }
        updateNowPlayingInfo()
    }
    private var timeObserver: Any?
    private var originalQueue: [Song] = []
    #if os(iOS)
    private var currentActivity: Activity<MusicPlaybackAttributes>?
    private var lastWidgetSnapshot: NowPlayingSnapshot?
    private var widgetCoverSongId: String?
    #endif
    private var backgroundImage: PlatformImage?
    /// Per-server key so each server profile keeps (and resumes) its own queue/track.
    /// A track from server A can't stream once you've switched to server B, so we never
    /// share one playback session across servers.
    private var lastPlaybackKey: String {
        "musika_last_playback_\(ServerManager.shared.currentServer?.id.uuidString ?? "none")"
    }
    private var sleepTimerTask: Task<Void, Never>?
    /// Watches a play actually take effect — see `confirmPlaybackStarted`.
    /// Called when something starts from a named source — an album, a playlist, an artist.
    /// The phone tells Siri, which is how it comes to offer it again.
    var sourceStarted: ((PlaybackSource) -> Void)?
    /// Called as each song is first heard.
    var songStarted: ((Song) -> Void)?
    private var playbackWatchdog: Task<Void, Never>?
    private var loadTimeout: Task<Void, Never>?
    /// When an interruption cut off a song that was playing; nil if it found us paused.
    private var interruptedWhilePlayingAt: Date?
    private var interruptionRecovery: Task<Void, Never>?
    /// Set by an interruption: the player it leaves behind cannot be trusted to play again.
    private var playerNeedsRebuild = false
    private var playHistoryTask: Task<Void, Never>?
    /// Last fraction of the current song seen while playing, and whether it has been
    /// scrobbled — see `scrobbleIfDue`.
    private var scrobbleProgress: Double?
    private var hasScrobbledCurrent = false
    private var lastActivityUpdateTime = Date.distantPast
    private var lastActivityWasPlaying: Bool?
    private var cachedArtwork: PlatformImage?
    private var cachedArtworkSongId: String?
    /// The cover last looked at for the Lock Screen, and its animated artwork when it moves.
    private var lockScreenCoverId: String?
    private var lockScreenCover: [String: Any] = [:]
    private var stableCoverArtURL: String?
    private var savedPlaybackSource: PlaybackSource?
    /// The songs heard before this one, the last at the end: the way back. The queue can't tell
    /// it: another list replaces it, and a song added by hand was never in it.
    @ObservationIgnored private var heard: [Song] = []
    /// The last song that started, pushed on `heard` when another one does.
    @ObservationIgnored private var onAir: Song?
    private(set) var autoplayFromIndex: Int?  // Index where autoplay/random-fill songs begin
    private var isSeeking = false
    /// Where the current item's stream begins in the song. Past zero once a jump ahead in a
    /// stream the server converts as it sends has asked for it again from there (see
    /// `reopen(at:)`): the player's own clock then counts from that point.
    private var streamOffset: TimeInterval = 0
    /// Set when a stream is asked for again from `streamOffset`, until the player's first
    /// report of where that stream starts. Some servers' streams don't start their clock at
    /// zero: 43 s in, one reported 43,307 s, the bar jumped past the end and the song skipped.
    private var streamClockUnchecked = false
    /// Playback position used to sync lyrics.
    ///
    /// No automatic output-latency compensation, deliberately. Subtracting
    /// `AVAudioSession.outputLatency` seemed principled — Bluetooth really does add
    /// 150–300 ms — but measuring on AirPods Pro 2 showed it needed cancelling out almost
    /// exactly, which means `AVPlayer.currentTime` already reports presentation time with
    /// that delay accounted for. Subtracting it again was double-counting.
    ///
    /// What remains is one manual correction, because sources genuinely disagree by a
    /// tenth of a second either way. Positive shows the words earlier.
    /// Playback position read straight from the player, rather than from its last periodic
    /// report.
    ///
    /// The time observer fires every 100ms. That is ample for a progress bar and far too
    /// coarse for anything drawn per frame: a word fade sampled at 10Hz visibly steps.
    /// AVPlayer will state its exact position whenever asked, so anything redrawing on the
    /// display link should ask rather than read `currentTime`.
    ///
    /// Falls back to the reported time while seeking, where the player's own answer is the
    /// old position until the seek lands.
    var liveTime: TimeInterval {
        // Playing on another device: its last reported moment, run on since.
        if remote != nil, let anchor = remoteAnchor {
            return anchor.time + (isPlaying ? Date().timeIntervalSince(anchor.at) : 0)
        }
        guard let player, !isSeeking else { return currentTime }
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? streamOffset + seconds : currentTime
    }

    /// `lyricsTime`, at whatever resolution the caller asks for it.
    var liveLyricsTime: TimeInterval { max(0, liveTime + lyricsOffset) }

    var lyricsTime: TimeInterval {
        max(0, currentTime + lyricsOffset)
    }

    var lyricsOffset: Double {
        remote != nil ? remoteLyricsOffset ?? AppSettings.shared.lyricsOffset : AppSettings.shared.lyricsOffset
    }

    /// Id of the most recent seek request.
    ///
    /// AVPlayer reports `finished == false` when a seek is superseded by a newer one. The
    /// old code treated that as a failure and RE-ISSUED the same target — dragging playback
    /// back to a stale position, which is what made a scrub or a rewind visibly snap back
    /// to where it had been. An interrupted seek must simply be abandoned: the newer
    /// request already owns the outcome. Only the newest completion clears `isSeeking`, so
    /// a late one can't unfreeze the clock mid-scrub either.
    private var seekGeneration = 0
    /// Counts seeks, for SharePlay to notice one and pass it on.
    private(set) var seekCount = 0
    /// One-shot: a saved position to seek to as soon as the restored item is ready to play.
    var pendingSeekTime: TimeInterval?
    private var consecutiveFailures = 0
    /// Songs the player refused twice this session. Going back steps over them: landing on
    /// one again only skipped forward again, so the song before it could not be reached.
    private var failedSongIds: Set<String> = []
    /// The song already given its second try, so a refusal is retried once, not for ever.
    private var retriedSongId: String?
    /// One-shot per track: prevents repeated offline error toasts/skips from the
    /// multiple AVPlayerItem failure signals a single dead item can emit.
    private var playbackErrorHandled = false
    private var playerItemStatusObservation: NSKeyValueObservation?
    private var bufferObservation: NSKeyValueObservation?
    /// Hears what the station playing announces; replaced with each station played.
    private var streamTitleReader: StreamTitleReader?

    init() {
        setupAudioSession()
        setupRemoteCommands()
        restoreLastPlayback()
    }

    private func setupAudioSession() {
        // No counterpart on macOS, and none wanted: there is no audio session to claim,
        // no interruption to arbitrate with a phone call, and no route to be yanked out.
        #if os(iOS) || os(tvOS)
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            AppLogger.shared.log("❌ Audio session setup failed: \(error.localizedDescription)")
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(handleInterruption(_:)),
            name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance()
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(handleRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance()
        )
        #endif
    }

    #if os(iOS) || os(tvOS)
    @objc private func handleInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
        switch type {
        case .began:
            AppLogger.shared.log("🔇 Audio session interrupted — pausing")
            DispatchQueue.main.async {
                let wasPlaying = self.isPlaying
                self.pause()
                self.playerNeedsRebuild = true
                // After the pause, which clears it: a pause of the user's own during the
                // interruption must still cancel the resume.
                self.interruptedWhilePlayingAt = wasPlaying ? Date() : nil
            }
        case .ended:
            let optionsValue = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
            DispatchQueue.main.async {
                // A declined call ends without `.shouldResume` often enough that the flag
                // alone left the music stopped. Something that cut us off mid-song and was
                // over within a minute is a call turned down or a short clip, not the user
                // moving on to something else, so that resumes too.
                let brief = self.interruptedWhilePlayingAt.map { Date().timeIntervalSince($0) < 60 } ?? false
                let shouldResume = options.contains(.shouldResume) || brief
                self.interruptedWhilePlayingAt = nil
                AppLogger.shared.log("🔊 Interruption ended — \(shouldResume ? "resuming" : "staying paused")")
                self.reclaimSession(resuming: shouldResume)
            }
        @unknown default:
            break
        }
    }

    /// Takes the session back once an interruption is over, and plays if asked to.
    ///
    /// Reclaimed either way: without it we correctly stay paused, but the session stays
    /// dead too, and the *next* press of play would be a silent no-op — which is how one
    /// voice message in another app used to end listening until the app was force-quit.
    ///
    /// Tried more than once because a call that has just ended still holds the audio
    /// hardware for a moment, and the first claim is refused.
    private func reclaimSession(resuming: Bool) {
        interruptionRecovery?.cancel()
        interruptionRecovery = Task { @MainActor [weak self] in
            for attempt in 1...6 {
                guard let self, !Task.isCancelled else { return }
                if self.activateAudioSession() {
                    if resuming { self.play() }
                    return
                }
                AppLogger.shared.log("⏳ Session not handed back yet (attempt \(attempt))")
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        guard let info = notification.userInfo,
              let reasonValue = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }
        if reason == .oldDeviceUnavailable {
            AppLogger.shared.log("🎧 Audio route lost (device unplugged) — pausing")
            DispatchQueue.main.async { self.pause() }
        }
    }
    #endif

    /// ⏮ / ⏭ on the Lock Screen and in Control Center, or a skip back and forward when Settings says so.
    func applyLockScreenButtons() {
        let center = MPRemoteCommandCenter.shared()
        let skip = AppSettings.shared.lockScreenSkip
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: AppSettings.shared.skipForward)]
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: AppSettings.shared.skipBack)]
        center.skipForwardCommand.isEnabled = skip
        center.skipBackwardCommand.isEnabled = skip
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in self?.play(); return .success }
        center.pauseCommand.addTarget { [weak self] _ in
            #if os(tvOS)
            if self?.isPlaying == false { self?.play(); return .success }
            #endif
            self?.pause()
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in self?.next(); return .success }
        center.previousTrackCommand.addTarget { [weak self] _ in self?.previous(); return .success }
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            if let e = event as? MPChangePlaybackPositionCommandEvent {
                self?.seek(to: e.positionTime)
            }
            return .success
        }

        // Some Bluetooth accessories, and macOS itself, send a single toggle rather than
        // separate play and pause. Unhandled, they did nothing at all.
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.togglePlayPause()
            return .success
        }

        // Aura is a track player, so Control Center and the Lock Screen must show ⏮ / ⏭.
        //
        // Those two buttons are not ours to place: the system picks between track
        // navigation and interval skipping, and interval skipping wins whenever it is
        // enabled — the arrows are meant for podcasts and audiobooks, where there is no
        // next track to go to. Registering a handler on a command enables it implicitly,
        // so simply *supporting* "skip ahead thirty seconds" as a spoken command was
        // enough to replace both track buttons with ⏪15 / ⏩15 everywhere.
        //
        // Being able to change song from the Lock Screen is worth more to a music app
        // than a spoken seek, so the skip commands stay off, explicitly.
        //
        // Unless the listener asks for them in Settings (Lock Screen Buttons).
        center.skipForwardCommand.addTarget { [weak self] _ in self?.skip(by: Double(AppSettings.shared.skipForward)); return .success }
        center.skipBackwardCommand.addTarget { [weak self] _ in self?.skip(by: -Double(AppSettings.shared.skipBack)); return .success }
        applyLockScreenButtons()

        // The Lock Screen's heart (#23). Under test: if the system trades ⏮ for a "…" menu to
        // show it, this goes.
        center.likeCommand.isEnabled = true
        center.likeCommand.localizedTitle = String(localized: "Favourite")
        center.likeCommand.addTarget { [weak self] _ in
            guard let self, self.currentSong != nil else { return .noActionableNowPlayingItem }
            self.toggleFavorite()
            return .success
        }

        center.stopCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }

        // Car head units and some Bluetooth remotes carry their own shuffle and repeat
        // buttons. They ask for a mode, not a toggle, so each answer lands on the one asked.
        center.changeShuffleModeCommand.addTarget { [weak self] event in
            guard let self, let e = event as? MPChangeShuffleModeCommandEvent else { return .commandFailed }
            if (e.shuffleType != .off) != self.isShuffled { self.toggleShuffle() }
            return .success
        }
        center.changeRepeatModeCommand.addTarget { [weak self] event in
            guard let self, let e = event as? MPChangeRepeatModeCommandEvent else { return .commandFailed }
            switch e.repeatType {
            case .one: self.repeatMode = .one
            case .all: self.repeatMode = .all
            default: self.repeatMode = .off
            }
            self.applyRepeatMode()
            self.saveLastPlayback()
            return .success
        }
        syncRemoteModes()
    }

    /// Tells the system which shuffle and repeat modes are on, for the remotes that show them.
    func syncRemoteModes() {
        let center = MPRemoteCommandCenter.shared()
        center.changeShuffleModeCommand.currentShuffleType = isShuffled ? .items : .off
        center.changeRepeatModeCommand.currentRepeatType = switch repeatMode {
        case .off: .off
        case .all: .all
        case .one: .one
        }
    }

    /// Starts something when nothing is playing.
    ///
    /// Every remote command above needs a session that already exists, so none of them can
    /// answer "play Aura" from cold — this is the one path that can. It resumes whatever is
    /// loaded if there is anything, and only reaches for the server when there is not.
    func playSomething() async {
        if currentSong != nil {
            await MainActor.run { self.play() }
            return
        }
        await startNonstop()
    }

    // MARK: - Nonstop

    static let nonstopName = String(localized: "Nonstop")

    /// A radio, and the playlist it is saved as, are named after what they grew from.
    static func radioName(_ seed: String) -> String { "Radio · \(seed)" }

    /// What a radio grew from, by its name: "Radio: …" for those from before the dot. Nil for
    /// any other name.
    static func radioSeed(_ name: String) -> String? {
        ["Radio · ", "Radio: "].first(where: name.hasPrefix).map { String(name.dropFirst($0.count)) }
    }

    static func sameRadio(_ one: String, _ other: String) -> Bool {
        one == other || (radioSeed(one) != nil && radioSeed(one) == radioSeed(other))
    }
    /// Playing Nonstop: the endless mix of liked songs, songs near them and songs not heard.
    var isNonstop: Bool { isRadioMode && radioPlaylistName == Self.nonstopName }
    /// Who Nonstop's cover shows, as Home drew it, so its page wears the same face.
    var nonstopCoverArtists: [ArtistRef]?
    /// Artists skipped in the first half minute during this Nonstop; twice and they're left out.
    private var nonstopSkips: [String: Int] = [:]

    /// Songs said "not for me" in this Nonstop, not played in it again, and how many times
    /// each artist was: twice and the artist is left out of it. A new Nonstop starts clean.
    private var nonstopDislikedSongs: Set<String> = []
    private var nonstopDislikedArtists: [String: Int] = [:]
    private var nonstopBannedArtists: Set<String> {
        Set(nonstopDislikedArtists.filter { $0.value >= 2 }.keys)
    }

    /// "Not for me": the song goes, and so do the artist's songs still to come once the
    /// artist has been turned down twice, for this Nonstop only.
    func dislikeNonstopSong() {
        if let remote { remote(.dislikeNonstop); return }
        guard isNonstop, let song = currentSong else { return }
        nonstopDislikedSongs.insert(song.id)
        if let artist = song.artist {
            nonstopDislikedArtists[artist, default: 0] += 1
            if nonstopDislikedArtists[artist, default: 0] >= 2 {
                let upcoming = queue.indices.dropFirst(queueIndex + 1).filter { queue[$0].artist == artist }
                for index in upcoming.reversed() { removeFromQueue(at: index) }
            }
        }
        next()
    }

    /// Nonstop carried over from another device: its songs, from the one playing there,
    /// still refilling here as it runs out.
    func continueNonstop(_ songs: [Song], at index: Int) {
        beginNewRadio()
        nonstopSkips = [:]
        nonstopDislikedSongs = []
        nonstopDislikedArtists = [:]
        radioPlaylistName = Self.nonstopName
        radioPlaylistSongs = songs
        radioPlayedIds = Set(songs.map(\.id))
        playRadioPlaylistFromIndex(index)
    }

    /// Starts Nonstop: an endless queue built from what you like, refilled as it runs out.
    /// `liked`: the liked songs already on screen, so the first one plays at once; the rest
    /// of the batch, which waits on songs near them, follows behind it.
    /// Offline it is built from the songs on this device.
    func startNonstop(liked: [Song] = []) async {
        let offline = isEffectivelyOffline
        let server = ServerManager.shared.currentServer
        guard offline || server != nil else { return }
        let generation = await MainActor.run { () -> Int in
            beginNewRadio()
            nonstopSkips = [:]
            nonstopDislikedSongs = []
            nonstopDislikedArtists = [:]
            return radioGeneration
        }
        let excluded = MixPreferences.excludedGenres
        var pool = liked
        if offline {
            let here = await MainActor.run { songsHere }
            pool = pool.filter(isPlayableOffline)
            if pool.isEmpty { pool = here.filter(\.isStarred) }
            if pool.isEmpty { pool = here }
        } else if let server {
            if pool.isEmpty { pool = (try? await SubsonicClient.shared.getStarred2(server: server))?.song ?? [] }
            if pool.isEmpty { pool = (try? await SubsonicClient.shared.getRandomSongs(server: server, size: 20)) ?? [] }
        }
        // A few liked songs by different artists, not one alone: a lone song gets the
        // random autoplay fill behind it, which showed in the queue until the batch came.
        var opening: [Song] = []
        for song in pool.shuffled() where opening.count < 4 && MixPreferences.allows(song, excluded: excluded)
            && !opening.contains(where: { $0.artist == song.artist }) {
            opening.append(song)
        }
        if opening.isEmpty { opening = Array(pool.prefix(4)) }
        await MainActor.run {
            guard radioGeneration == generation, let first = opening.first else { return }
            radioPlaylistName = Self.nonstopName
            radioPlaylistSongs = opening
            radioPlaylistCoverArt = first.coverArt
            radioPlayedIds = Set(opening.map(\.id))
            playRadioPlaylistFromIndex(0)
            refillNonstop()
        }
    }

    /// Thirty more for Nonstop, claimed like a radio fetch so only one runs at a time.
    private func refillNonstop() {
        if isEffectivelyOffline { refillNonstopFromDevice(); return }
        guard !isFetchingRadioSongs, let server = ServerManager.shared.currentServer else { return }
        isFetchingRadioSongs = true
        let generation = radioGeneration
        let played = radioPlayedIds
        let skipped = Set(nonstopSkips.filter { $0.value >= 2 }.keys)
        Task {
            let batch = await nonstopBatch(server: server, played: played, skipped: skipped)
            await MainActor.run {
                defer { endRadioFetch(generation) }
                guard radioGeneration == generation, isNonstop else { return }
                appendToNonstop(batch)
            }
        }
    }

    private func appendToNonstop(_ batch: [Song]) {
        radioPlaylistSongs += batch
        radioPlayedIds.formUnion(batch.map(\.id))
        queue += batch
        originalQueue += batch
    }

    /// What this device can play with no server; nothing on the Apple TV, which keeps no songs.
    var songsHere: [Song] {
        #if os(tvOS)
        []
        #else
        MainActor.assumeIsolated { OfflineLibrary.shared.songs }
        #endif
    }

    /// Nonstop offline: the same mix, drawn from the songs on this device.
    private func refillNonstopFromDevice() {
        let here = songsHere
        let artists = Set(here.filter(\.isStarred).compactMap(\.artist))
        let others = here.filter { !$0.isStarred }
        let near = others.filter { artists.contains($0.artist ?? "") }
        let random = others.filter { !artists.contains($0.artist ?? "") }
        let skipped = Set(nonstopSkips.filter { $0.value >= 2 }.keys)
        func pick(played: Set<String>) -> [Song] {
            nonstopPick(liked: here.filter(\.isStarred).shuffled(), near: near.shuffled(),
                        random: random.shuffled(), played: played, skipped: skipped)
        }
        var batch = pick(played: radioPlayedIds)
        // Few songs here, all heard: they come round again, bar the ones just played and those
        // still to come, rather than Nonstop stopping.
        if batch.count < 10 {
            let recent = queue.suffix(here.count / 2) + queue.dropFirst(queueIndex) + batch
            batch += pick(played: Set(recent.map(\.id)))
        }
        appendToNonstop(batch)
    }

    /// Four liked songs, four near them, two not heard, in turn; no more than two songs
    /// by one artist, nothing already played, no artist skipped twice, no genre left out
    /// of the mixes.
    private func nonstopBatch(server: ServerConfig, played: Set<String>, skipped: Set<String>) async -> [Song] {
        async let starredFetch = try? SubsonicClient.shared.getStarred2(server: server)
        async let randomFetch = try? SubsonicClient.shared.getRandomSongs(server: server, size: 50)
        let liked = ((await starredFetch)?.song ?? []).shuffled()
        let random = (await randomFetch) ?? []
        var near: [Song] = []
        for seed in (liked.isEmpty ? random : liked).prefix(2) {
            near += await buildSimilarTail(for: seed, server: server, limit: 60)
        }
        return nonstopPick(liked: liked, near: near.shuffled(), random: random, played: played, skipped: skipped)
    }

    private func nonstopPick(liked: [Song], near: [Song], random: [Song], played: Set<String>, skipped: Set<String>) -> [Song] {
        let excluded = MixPreferences.excludedGenres
        var taken = played.union(nonstopDislikedSongs)
        let skipped = skipped.union(nonstopBannedArtists)
        var perArtist: [String: Int] = [:]
        func fits(_ song: Song) -> Bool {
            let artist = song.artist ?? ""
            guard !taken.contains(song.id), !skipped.contains(artist), perArtist[artist, default: 0] < 2,
                  MixPreferences.allows(song, excluded: excluded) else { return false }
            taken.insert(song.id)
            perArtist[artist, default: 0] += 1
            return true
        }
        var pools = [liked, near, random].map { $0.makeIterator() }
        let pattern = [0, 1, 0, 1, 2, 0, 1, 0, 1, 2]
        var batch: [Song] = []
        var dry = 0
        while batch.count < 30, dry < pattern.count {
            dry = 0
            for slot in pattern where batch.count < 30 {
                // A pool that runs dry hands its turn to the next one.
                var found: Song?
                for offset in 0..<3 {
                    while let song = pools[(slot + offset) % 3].next() {
                        if fits(song) { found = song; break }
                    }
                    if found != nil { break }
                }
                if let found { batch.append(found) } else { dry += 1 }
            }
        }
        return batch
    }

    private struct LastPlayback: Codable {
        let currentSong: Song
        let queue: [Song]
        let queueIndex: Int
        var userQueue: [Song] = []
        var playbackSource: PlaybackSource = .unknown
        var repeatMode: RepeatMode = .off
        /// Playback position (seconds) within `currentSong` at the moment of saving, so a
        /// cold relaunch resumes where the user left off — not just the same track at 0:00.
        var position: TimeInterval = 0
        /// Where the autoplay tail begins. Not kept before, so after a relaunch the songs
        /// autoplay added behind a one-song album went on showing as that album's.
        var autoplayFromIndex: Int?

        enum CodingKeys: String, CodingKey {
            case currentSong, queue, queueIndex, userQueue, playbackSource, repeatMode, position, autoplayFromIndex
        }

        init(currentSong: Song, queue: [Song], queueIndex: Int, userQueue: [Song] = [], playbackSource: PlaybackSource = .unknown, repeatMode: RepeatMode = .off, position: TimeInterval = 0, autoplayFromIndex: Int? = nil) {
            self.currentSong = currentSong
            self.queue = queue
            self.queueIndex = queueIndex
            self.userQueue = userQueue
            self.playbackSource = playbackSource
            self.repeatMode = repeatMode
            self.position = position
            self.autoplayFromIndex = autoplayFromIndex
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            currentSong = try c.decode(Song.self, forKey: .currentSong)
            queue = try c.decode([Song].self, forKey: .queue)
            queueIndex = try c.decode(Int.self, forKey: .queueIndex)
            userQueue = try c.decodeIfPresent([Song].self, forKey: .userQueue) ?? []
            playbackSource = try c.decodeIfPresent(PlaybackSource.self, forKey: .playbackSource) ?? .unknown
            repeatMode = try c.decodeIfPresent(RepeatMode.self, forKey: .repeatMode) ?? .off
            position = try c.decodeIfPresent(TimeInterval.self, forKey: .position) ?? 0
            autoplayFromIndex = try c.decodeIfPresent(Int.self, forKey: .autoplayFromIndex)
        }
    }

    /// The queue under the ids its songs have now (`SongNumbers`); what plays goes on.
    func renumber(_ moved: [String: Song]) {
        func renewed(_ songs: [Song]) -> [Song] { songs.map { moved[$0.id] ?? $0 } }
        queue = renewed(queue)
        userQueue = renewed(userQueue)
        originalQueue = renewed(originalQueue)
        heard = renewed(heard)
        onAir = onAir.map { moved[$0.id] ?? $0 }
        if let next = queuedNext, let song = moved[next.songId] { queuedNext = (next.item, song.id) }
        if let id = currentSong?.id, let song = moved[id] { currentSong = song }
        saveLastPlayback()
    }

    private func saveLastPlayback() {
        // A preview's address expires within the hour: the session to come back to is the
        // last one played from the server.
        guard let song = currentSong, !song.isPreview else { return }
        // A window of the queue around the song, not all of it: a song played from Songs
        // queued the whole library (22 000 songs), and writing then reading that back cost a
        // third of a second on each song change and at every launch.
        // ponytail: 100 behind, 500 ahead; past that a relaunch ends the queue early.
        let lower = max(0, queueIndex - 100)
        let upper = min(queue.count, queueIndex + 501)
        let window = lower < upper ? Array(queue[lower..<upper]) : queue
        let index = lower < upper ? queueIndex - lower : queueIndex
        let autoplayFrom = autoplayFromIndex.map { max(0, $0 - lower) }
        let state = LastPlayback(currentSong: song, queue: window, queueIndex: index, userQueue: userQueue, playbackSource: playbackSource, repeatMode: repeatMode, position: currentTime, autoplayFromIndex: autoplayFrom)
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: lastPlaybackKey)
        }
    }

    /// Persist the current session — song, queue, AND live playback position — so a cold
    /// relaunch resumes exactly where the user left off. Call when the app leaves the
    /// foreground: iOS can terminate a backgrounded app with no further callback, and the
    /// periodic saves elsewhere fire on track changes (position 0), not mid-song.
    func persistPlaybackState() {
        saveLastPlayback()
        // When Aura was last left, for `resumeQueueFromServer` to tell a newer queue from
        // another client. Not stamped by every save: autoplay saves right after a restore.
        UserDefaults.standard.set(Date(), forKey: Self.lastPlaybackSavedAtKey)
    }

    /// Hands the queue to the server (savePlayQueue) when the app leaves the foreground,
    /// for other clients to resume. Best effort: offline, it is simply not sent.
    func saveQueueOnServer() {
        guard let song = currentSong, !song.isPreview, !AppSettings.shared.offlineMode,
              let server = ServerManager.shared.currentServer else { return }
        // ponytail: from the current song, 200 at most — a GET with thousands of ids is
        // refused by proxies. The whole queue would need OpenSubsonic's form POST.
        let ahead = queue.indices.contains(queueIndex) ? Array(queue[queueIndex...]) : [song]
        let ids = ahead.filter { !$0.isPreview }.prefix(200).map(\.id)
        let position = Int(currentTime * 1000)
        Task {
            do {
                try await SubsonicClient.shared.savePlayQueue(server: server, ids: ids.isEmpty ? [song.id] : ids,
                                                              current: song.id, position: position)
            } catch {
                AppLogger.shared.log("💾 savePlayQueue failed: \(error.localizedDescription)")
            }
        }
    }

    private static let lastPlaybackSavedAtKey = "aura.lastPlaybackSavedAt"

    /// Picks up the queue another client left on the server — a desktop player, the web
    /// UI — when Aura opens with nothing playing and that queue is newer than Aura's own
    /// session. It loads paused, at the saved position, as a restored session does.
    func resumeQueueFromServer() {
        // Not while this device drives another: the queue lives there, and one picked up
        // here would be sent over and replace it under the label of what it was playing.
        guard remote == nil, !isPlaying, !isEffectivelyOffline,
              let server = ServerManager.shared.currentServer else { return }
        let savedAt = UserDefaults.standard.object(forKey: Self.lastPlaybackSavedAtKey) as? Date ?? .distantPast
        Task {
            // Not one this app saved itself. The phone and the Mac go by different names, so
            // each picks up the other's; another iPhone's Aura shares the phone's and isn't.
            guard let remote = try? await SubsonicClient.shared.getPlayQueue(server: server),
                  remote.changedBy != SubsonicClient.clientName,
                  let songs = remote.entry, !songs.isEmpty,
                  let stamp = remote.changed,
                  // Fractions of a second come in varying lengths: the second is enough.
                  let changed = ISO8601DateFormatter().date(from: String(stamp.prefix(19)) + "Z"),
                  changed > savedAt else { return }
            await MainActor.run {
                guard self.remote == nil, !self.isPlaying else { return }
                let index = songs.firstIndex { $0.id == remote.current } ?? 0
                let position = TimeInterval(remote.position ?? 0) / 1000
                let source = Self.sourceOfResumed(songs, keeping: self.queue, self.playbackSource)
                self.currentSong = songs[index]
                self.queue = songs
                self.originalQueue = songs
                self.queueIndex = index
                self.userQueue = []
                self.playbackSource = source
                self.autoplayFromIndex = nil
                self.currentTime = position
                self.pendingSeekTime = position > 1 ? position : nil
                self.preparePlayback(songs[index])
                self.loadLyrics(for: songs[index])
                self.lineUpAutoplay(songs[index])
                self.saveLastPlayback()
                AppLogger.shared.log("🎵 Resumed the queue \(remote.changedBy ?? "another client") saved: \(songs.count) songs")
            }
        }
    }

    /// The source a queue picked up from the server goes on showing: the one already here
    /// when it is the same queue, else its album when every song comes from one. The server
    /// keeps no source, and without one the queue lost its "From …" line.
    private static func sourceOfResumed(_ songs: [Song], keeping local: [Song], _ current: PlaybackSource) -> PlaybackSource {
        if songs.map(\.id) == local.map(\.id) { return current }
        if let first = songs.first, let id = first.albumId, let name = first.album,
           songs.allSatisfy({ $0.albumId == id }) { return .album(id: id, name: name) }
        return .unknown
    }

    private func restoreLastPlayback() {
        guard let data = UserDefaults.standard.data(forKey: lastPlaybackKey),
              let state = try? JSONDecoder().decode(LastPlayback.self, from: data) else { return }
        currentSong = state.currentSong
        onAir = state.currentSong
        CurrentSongRows.shared.set(state.currentSong.id)
        queue = state.queue
        originalQueue = state.queue
        queueIndex = state.queueIndex
        userQueue = state.userQueue
        playbackSource = state.playbackSource
        repeatMode = state.repeatMode
        // Only a window of a long queue was saved: autoplay may begin past its end.
        autoplayFromIndex = state.autoplayFromIndex.map { min($0, state.queue.count) }
        leaveSourceIfForeign(state.currentSong)
        // Restore radioPlaylistName from persisted source
        if case .radio(let kept) = state.playbackSource {
            let name = Self.radioSeed(kept).map(Self.radioName) ?? kept
            playbackSource = .radio(name: name)
            radioPlaylistName = name
            // A radio's songs are its queue: kept, so its page opens full after a relaunch
            // rather than on an empty list under the name.
            radioPlaylistSongs = state.queue
            // Nonstop comes back as it was, the same songs ahead, still refilling as it runs
            // out: tapping its tile then plays on instead of starting a new one.
            if name == Self.nonstopName {
                isRadioMode = true
                radioPlayedIds = Set(state.queue.map(\.id))
            }
        }
        // Resume at the saved position: show it right away, and stash it so the seek fires
        // once the player item is ready (see the readyToPlay handler in observePlayerItem).
        if state.position > 1 {
            currentTime = state.position
            pendingSeekTime = state.position
        }
        // Prepare the player so pressing play works immediately
        preparePlayback(state.currentSong)
        // Resuming doesn't announce the song, so without this its lyrics stayed empty
        // until a refetch by hand.
        loadLyrics(for: state.currentSong)
        // A queue saved before autoplay was lined up up front gets its tail now.
        lineUpAutoplay(state.currentSong)
    }

    /// Called by `ServerManager` *before* switching to a different server. Persists the
    /// current session under the outgoing server's key, then tears the live player down —
    /// its tracks stop being reachable the moment we point the app at another server, so we
    /// must not leave a dead item loaded (that's what used to make the queue unplayable).
    func prepareForServerSwitch() {
        saveLastPlayback()                 // capture outgoing server's queue/track under ITS key
        playHistoryTask?.cancel()
        player?.pause()
        dropQueuedNext()
        dropStandby()
        player?.replaceCurrentItem(with: nil)
        isPlaying = false
        isBuffering = false
        currentSong = nil
        queue = []
        originalQueue = []
        userQueue = []
        heard = []
        onAir = nil
        queueIndex = 0
        currentTime = 0
        duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        publishPlaybackState()
    }

    /// Called by `ServerManager` *after* `currentServer` is set to the new server. Restores
    /// that server's saved session (prepared but paused, so a single tap resumes it). If the
    /// server has no prior session, playback simply stays cleared.
    func restoreForCurrentServer() {
        restoreLastPlayback()
    }

    /// The item for a song: its preview's address for a release not on the server, else the
    /// download, the cache or the server's stream. `server` is nil with no server set up:
    /// only downloads and imported songs play then.
    private func makePlayerItem(for song: Song, server: ServerConfig?, bitRate: Int?) -> AVPlayerItem {
        let item: AVPlayerItem
        if let preview = song.preview, let url = URL(string: preview) {
            item = AVPlayerItem(url: url)
            if song.isStation { readStreamTitle(of: item, for: song) }
        } else if let server {
            item = AudioCacheManager.shared.playerItem(songId: song.id, server: server, bitRate: bitRate,
                                                      songSuffix: song.suffix, songContentType: song.contentType)
        } else {
            item = AVPlayerItem(asset: AVURLAsset(url: DownloadManager.shared.localURL(for: song.id) ?? URL(string: "about:blank")!,
                                                  options: AudioCacheManager.exactTiming))
        }
        // Set before the item plays: switched on mid-song, the pitch moved only the speed.
        // At 1× varispeed changes nothing.
        item.audioTimePitchAlgorithm = pitchAlgorithm
        return item
    }

    /// A station says what it's playing in the stream itself — its ICY "StreamTitle" — and
    /// says it again each time the song changes. It takes the artist's place under the
    /// station's name, in the app and on the Lock Screen.
    private func readStreamTitle(of item: AVPlayerItem, for station: Song) {
        let reader = StreamTitleReader { [weak self] title in
            let onAir = station.onAir(title)
            guard let self, self.currentSong?.id == station.id, self.currentSong?.artist != onAir.artist else { return }
            // The playing copy only: the station in the queue stays as listed, so coming back
            // to it later doesn't show a song long over.
            self.currentSong = onAir
            self.updateNowPlayingInfo()
        }
        item.add(reader.output)
        streamTitleReader = reader
    }

    /// Load the stream URL and set up AVPlayer without starting playback
    private func preparePlayback(_ song: Song) {
        playerNeedsRebuild = false
        if !song.isPreview { AudioCacheManager.shared.saveMetadata(song) }
        // Restored session (launch / server switch): warm its art too, so opening Now
        // Playing straight after launch is instant.
        ArtworkCache.shared.prefetchNowPlayingCover(coverArt: song.coverArt ?? song.albumId)
        // No server is the local library: its files play all the same.
        let server = ServerManager.shared.currentServer
        let bitRate = AppSettings.shared.effectiveStreamingQuality.bitRate

        player?.pause()
        dropQueuedNext()
        player?.replaceCurrentItem(with: nil)
        streamOffset = 0
        streamClockUnchecked = false
        isSeeking = false

        if let observer = timeObserver {
            player?.removeTimeObserver(observer)
            timeObserver = nil
        }
        playerItemStatusObservation?.invalidate()
        playerItemStatusObservation = nil
        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemDidPlayToEndTime, object: nil)
        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemFailedToPlayToEndTime, object: nil)
        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemNewErrorLogEntry, object: nil)

        let playerItem = makePlayerItem(for: song, server: server, bitRate: bitRate)
        observePlayerItem(playerItem, song: song)
        observeBuffer(playerItem, songId: song.id)
        EqualizerManager.shared.attachToPlayerItem(playerItem, fadeOut: song.isPreview ? Self.previewFade : nil)
        player = AVQueuePlayer(playerItem: playerItem)
        applyOutputVolume(for: song)
        // A new player starts at 1×: a song played again on repeat keeps the pitch it shows.
        applyPitch()
        resetScrobbleProgress()
        player?.pause()

        // The same watch as a song begun by a tap: this one had its own, without the
        // prefetch, the gapless lining-up or the crossfade, so the first song after a
        // relaunch always ended in a cut.
        watchPlayback(of: playerItem)

        if let songDuration = song.duration, songDuration > 0 {
            duration = Double(songDuration)
        }

        isPlaying = false
        if let coverArt = song.coverArt, let srv = ServerManager.shared.currentServer {
            stableCoverArtURL = SubsonicClient.shared.coverArtURL(server: srv, id: coverArt, size: ArtworkCache.thumbSize)?.absoluteString
        }
        updateNowPlayingInfo()
    }

    /// Play a list of songs in shuffled order, preserving the *real* order in `originalQueue`
    /// so toggling shuffle off later restores the natural sequence.
    func playShuffled(_ songs: [Song], source: PlaybackSource = .unknown) {
        // The same recording often sits on a single and its album under two ids; in a
        // shuffle that reads as a repeat, so keep one per title and artist.
        var seen = Set<String>()
        let songs = songs.filter { seen.insert("\($0.title.lowercased())|\(($0.artist ?? "").lowercased())").inserted }
        guard !songs.isEmpty else { return }
        AppLogger.shared.log("🎲 playShuffled: \(songs.count) songs | source: \(source)")
        let pick = songs.randomElement() ?? songs[0]
        isRadioMode = false
        playbackSource = source
        autoplayFromIndex = nil
        userQueue = []
        originalQueue = songs
        isShuffled = true
        songChangeDirection = 1
        var rest = songs.filter { $0.id != pick.id }
        rest.shuffle()
        queue = [pick] + rest
        queueIndex = 0
        currentSong = pick
        startPlayback(pick)
        saveLastPlayback()
    }

    func playSong(_ song: Song, fromQueue songs: [Song]? = nil, startIndex: Int = 0, source: PlaybackSource = .unknown) {
        if let remote { remote(.playSong(song, queue: songs, index: startIndex, source: source, at: 0)); return }
        AppLogger.shared.log("🎵 playSong: \(song.title) | queue: \(songs?.count ?? 1) songs | idx: \(startIndex)")
        if case .radio = source {} else { isRadioMode = false }
        if source != playbackSource { sourceStarted?(source) }
        self.playbackSource = source
        self.autoplayFromIndex = nil  // Reset autoplay boundary
        // A picked song isn't "back" from anywhere — always slide in forward.
        self.songChangeDirection = 1
        userQueue = []
        if let songs = songs, songs.count > 1 {
            originalQueue = songs
            queue = songs
            queueIndex = startIndex
        } else {
            originalQueue = [song]
            queue = [song]
            queueIndex = 0
            // Single song or no queue — fill with random songs for autoplay. Not after a
            // preview: the release is what was asked for, not the library around it.
            if !song.isPreview, Self.autoplays { Task { await fillQueueWithRandomSongs(around: song) } }
        }
        if isShuffled { shuffleQueue() }
        currentSong = song
        startPlayback(song)
        saveLastPlayback()
    }

    /// Bumped by every fill. A fetch that finishes after a newer one started — or after
    /// the user moved on — compares its captured value and stands down.
    private var autoplayFillGeneration = 0

    func fillQueueWithRandomSongs(around song: Song) async {
        guard let server = ServerManager.shared.currentServer else { return }
        let generation = await MainActor.run { () -> Int in
            autoplayFillGeneration += 1
            isBuildingQueue = true
            return autoplayFillGeneration
        }
        defer { Task { @MainActor in
            if self.autoplayFillGeneration == generation { self.isBuildingQueue = false }
        } }

        // Offline the queue still goes on, from the songs on this device: the same artist's
        // first, then the rest at random. It used to stay empty.
        // The Apple TV keeps no songs on the device, so it has no offline pool.
        #if !os(tvOS)
        if isEffectivelyOffline {
            let pool = await MainActor.run { OfflineLibrary.shared.songs }
            _ = await applyAutoplay(Self.offlineTail(around: song, from: pool, excluding: [song.id], limit: 50),
                                    around: song, generation: generation)
            return
        }
        #endif

        // Two sources, asked at the same time rather than one after the other.
        // Random songs answer in about a second and exist so the queue is never
        // empty; similar songs are the ones actually worth having, but they come
        // from the server's Last.fm agent, which takes twenty seconds on a good
        // day and over a minute when Last.fm doesn't answer. Waiting for them in
        // sequence is what left "Nothing in the queue" on screen long after the
        // music had started.
        async let similarFetch = try? SubsonicClient.shared.getSimilarSongs2(server: server, id: song.id, count: 50)
        async let nearbyFetch = buildSimilarTail(for: song, server: server, limit: 50)

        let nearby = await nearbyFetch
        if !nearby.isEmpty, await applyAutoplay(nearby, around: song, generation: generation) {
            AppLogger.shared.log("🎵 Autoplay: seeded with \(nearby.count) songs from nearby artists and genre")
        }

        guard let similar = await similarFetch, !similar.isEmpty else {
            if nearby.isEmpty {
                AppLogger.shared.log("🎵 Autoplay: nothing to queue behind \(song.title)", level: .warning)
            }
            return
        }

        // De-duplicate by id. getSimilarSongs2 (Last.fm-backed) can repeat the
        // same track — and sometimes the seed itself — inside one response. A queue
        // holding duplicate ids breaks everything keyed on id: SwiftUI's queue list
        // (a tap lands on the FIRST row sharing that id) and every firstIndex(where:id)
        // that positions queueIndex. That's what made the queue appear to "loop back
        // to the first song". Keep only the first occurrence of each id.
        var autoplaySongs = Self.deduplicated(similar, excluding: song.id)
        let removed = similar.count - autoplaySongs.count
        if removed > 0 {
            AppLogger.shared.log("🎵 Autoplay: dropped \(removed) duplicate similar song(s)", level: .warning)
        }

        // Too few to carry a listening session on their own — pad from the tail
        // already in hand rather than asking the server a second time.
        if autoplaySongs.count < 20, !nearby.isEmpty {
            let taken = Set(autoplaySongs.map { $0.id } + [song.id])
            autoplaySongs += nearby.filter { !taken.contains($0.id) }.prefix(50 - autoplaySongs.count)
        }

        if await applyAutoplay(autoplaySongs, around: song, generation: generation) {
            AppLogger.shared.log("🎵 Autoplay: upgraded to \(autoplaySongs.count) similar songs")
        } else {
            AppLogger.shared.log("🎵 Autoplay: similar songs arrived too late — queue had moved on")
        }
    }

    /// Songs that actually belong next to `song`, found without waiting on the
    /// server's recommendation agent.
    ///
    /// Navidrome answers `getSimilarSongs2` by asking Last.fm for similar artists and
    /// then for the top tracks of each, one HTTP call at a time — measured at twenty
    /// to seventy seconds on a cold cache. This asks for the similar artists only, a
    /// single call it answers in about a second, and then reads their music straight
    /// out of the library, which is a local database query. Same idea, a second
    /// instead of half a minute, and every track is one you own.
    private func buildSimilarTail(for song: Song, server: ServerConfig, limit: Int) async -> [Song] {
        async let nearbyFetch = songsByArtistsNear(song, server: server)
        async let genreFetch: [Song] = {
            guard let genre = song.genre, !genre.isEmpty else { return [] }
            return (try? await SubsonicClient.shared.getSongsByGenre(server: server, genre: genre, count: 100)) ?? []
        }()

        let nearby = await nearbyFetch
        var genre = await genreFetch

        // Prefer the same era when the seed is dated — a 1974 chanson and a 2024 one
        // share a genre label and very little else.
        if let seedYear = song.year, seedYear > 0 {
            genre.sort { a, b in
                let da = a.year.map { abs($0 - seedYear) } ?? Int.max
                let db = b.year.map { abs($0 - seedYear) } ?? Int.max
                return da < db
            }
        } else {
            genre.shuffle()
        }

        // Artists the server calls close come first; the genre pool is what keeps the
        // queue long enough to be worth having.
        // Two songs an artist at most, as Nonstop does: when one near artist is all the
        // library holds, its two albums otherwise made the whole tail.
        var tail = Self.capped(Self.deduplicated(nearby.shuffled() + genre, excluding: song.id), perArtist: 2)
        if tail.count < 10 {
            // No artist match and no genre — a library with bare tags. Rather than
            // leave the queue empty, fall back to whatever the server offers.
            let random = (try? await SubsonicClient.shared.getRandomSongs(server: server, size: 50)) ?? []
            tail = Self.deduplicated(tail + random, excluding: song.id)
        }
        return Array(tail.prefix(limit))
    }

    /// Up to two albums' worth of music from each artist the server places near this
    /// one, fetched concurrently. Every call here hits the library, not the internet.
    private func songsByArtistsNear(_ song: Song, server: ServerConfig) async -> [Song] {
        guard let artistId = song.artistId, !artistId.isEmpty else { return [] }
        guard let info = try? await SubsonicClient.shared.getArtistInfo2(server: server, id: artistId, count: 12),
              let similar = info.similarArtist, !similar.isEmpty else { return [] }

        // The seed's own artist belongs in the mix too, and costs nothing extra.
        let ids = ([artistId] + similar.map(\.id)).filter { !$0.isEmpty }.prefix(10)

        return await withTaskGroup(of: [Song].self) { group in
            for id in ids {
                group.addTask {
                    guard let artist = try? await SubsonicClient.shared.getArtist(server: server, id: id),
                          let albums = artist.album else { return [] }
                    var songs: [Song] = []
                    for album in albums.shuffled().prefix(2) {
                        if let full = try? await SubsonicClient.shared.getAlbum(server: server, id: album.id) {
                            songs += full.song ?? []
                        }
                    }
                    return songs
                }
            }
            var all: [Song] = []
            for await songs in group { all += songs }
            return all
        }
    }

    private static func capped(_ songs: [Song], perArtist cap: Int) -> [Song] {
        var counts: [String: Int] = [:]
        return songs.filter { song in
            let key = song.artistId ?? song.artist ?? ""
            counts[key, default: 0] += 1
            return key.isEmpty || counts[key]! <= cap
        }
    }

    private static func deduplicated(_ songs: [Song], excluding seedId: String) -> [Song] {
        var seen: Set<String> = [seedId]
        return songs.filter { seen.insert($0.id).inserted }
    }

    /// Installs an autoplay tail behind `song`, but only while the queue is still the
    /// one this fill is entitled to write: same seed, still sitting on it, nothing the
    /// listener has queued or played since. Returns whether it was applied.
    @MainActor
    private func applyAutoplay(_ autoplaySongs: [Song], around song: Song, generation: Int) -> Bool {
        guard autoplayFillGeneration == generation else { return false }
        guard userQueue.isEmpty else { return false }
        guard queueIndex == 0, queue.first?.id == song.id, currentSong?.id == song.id else { return false }
        // Either an untouched single-song queue, or the tail an earlier pass of this
        // same fill put there. Anything else is a real context and not ours to replace.
        guard queue.count <= 1 || autoplayFromIndex == 1 else { return false }

        queue = [song] + autoplaySongs
        originalQueue = queue
        queueIndex = 0
        autoplayFromIndex = 1  // Songs after index 0 are autoplay
        if isShuffled { shuffleQueue() }
        saveLastPlayback()
        return true
    }

    private var hasPrefetchedNext = false
    @ObservationIgnored private var prefetchedAhead: [String] = []
    /// The song lined up behind this one in the queue player, so it starts on the very
    /// sample this one ends.
    private var queuedNext: (item: AVPlayerItem, songId: String)?
    /// The next song, paused in a player of its own with its first seconds loaded: a skip
    /// swaps to it instead of opening the stream then, 4 seconds of silence on 4G.
    @ObservationIgnored private var standby: (player: AVQueuePlayer, stream: HeldStream, songId: String, bitRate: Int?)?
    /// The stream of the song playing, when it came from there: its loader keeps no hold of it.
    @ObservationIgnored private var takenStream: HeldStream?
    /// How long before the end the next song is lined up: enough for a stream to buffer.
    private static let gaplessLead: Double = 15

    // MARK: - Offline playability

    /// Effectively offline: offline mode is on (manual or auto), or the device has
    /// no network path at all — either way only local audio can play.
    var isEffectivelyOffline: Bool {
        AppSettings.shared.offlineMode || !ServerManager.shared.hasNetwork
    }

    /// A song the queue will skip for now: offline, and not on this device. Its row is dimmed.
    func isUnavailable(_ song: Song) -> Bool { isEffectivelyOffline && !isPlayableOffline(song) }

    /// True when the song can play without the server: a permanent download exists,
    /// or the stream cache has its audio on disk — at any quality, not only the one set now.
    func isPlayableOffline(_ song: Song) -> Bool {
        // A downloaded podcast episode plays from its file.
        if song.isPodcast, song.preview?.hasPrefix("file:") == true { return true }
        if DownloadManager.shared.localURL(for: song.id) != nil { return true }
        // Any copy in the stream cache, the exact quality included: read from one listing of
        // the folder, not a file check per song row.
        return AudioCacheManager.shared.bestCopy(of: song.id) != nil
    }

    /// While effectively offline, advance to the next offline-playable song in the
    /// queue (user queue first, then a single bounded pass over the main queue).
    /// Pauses with a toast when nothing in the queue is playable.
    /// Offline, when nothing ahead in the queue is on the device (an autoplay tail or an
    /// album fetched online), the rest is replaced by downloaded songs, the same artist
    /// first. Called on Next and as soon as offline mode turns on, so the queue on screen
    /// is the one that will play.
    func refillWithDownloadsIfNothingAhead() {
        #if !os(tvOS)
        guard isEffectivelyOffline else { return }
        if isNonstop {
            // It has no list of its own to keep: what can't play here leaves, and songs on the
            // device come in behind.
            let gone = Set(queue.dropFirst(queueIndex + 1).filter { !isPlayableOffline($0) }.map(\.id))
            if !gone.isEmpty {
                queue = Array(queue.prefix(queueIndex + 1)) + queue.dropFirst(queueIndex + 1).filter { !gone.contains($0.id) }
                originalQueue.removeAll { gone.contains($0.id) }
                radioPlaylistSongs = queue
            }
            if queueIndex >= queue.count - 5 { refillNonstop() }
            return
        }
        if !queue.dropFirst(queueIndex + 1).contains(where: isPlayableOffline),
           !goesRound, let current = currentSong {
            let heard = Set(queue.prefix(queueIndex + 1).map(\.id))
            let pool = MainActor.assumeIsolated { OfflineLibrary.shared.songs }.filter { !heard.contains($0.id) && isPlayableOffline($0) }
            let sameArtist = pool.filter { $0.artist == current.artist }.shuffled().prefix(10)
            let taken = Set(sameArtist.map(\.id))
            let tail = Array((Array(sameArtist) + pool.filter { !taken.contains($0.id) }.shuffled()).prefix(50))
            if !tail.isEmpty {
                // Appended, not swapped in: what was queued online stays, for when the
                // connection comes back; offline playback skips over it.
                if autoplayFromIndex == nil { autoplayFromIndex = queue.count }
                queue += tail
                originalQueue += tail
                AppLogger.shared.log("🎵 Offline autoplay: \(tail.count) downloaded songs behind \(current.title)")
            }
        }
        #endif
    }

    private func skipToNextPlayableOffline() {
        // User queue first — mirrors next()'s priority.
        // Songs queued that aren't on the device stay queued for when the connection is back:
        // only the first playable one is taken out to play.
        if let index = userQueue.firstIndex(where: isPlayableOffline) {
            let song = userQueue.remove(at: index)
            if savedPlaybackSource == nil { savedPlaybackSource = playbackSource }
            playbackSource = .queue
            songChangeDirection = 1
            currentSong = song
            startPlayback(song)
            saveLastPlayback()
            return
        }
        // Forward only: wrapping round to the start replayed songs already heard (an
        // autoplay tail fetched online, none of it on the device, sent Next back to the
        // song before). Only repeat-all goes round.
        refillWithDownloadsIfNothingAhead()
        let count = queue.count
        if count > 1 {
            for offset in 1..<count {
                guard queueIndex + offset < count || goesRound else { break }
                let idx = (queueIndex + offset) % count
                if isPlayableOffline(queue[idx]) {
                    queueIndex = idx
                    if repeatMode == .all { applyRepeatMode() }
                    if let autoIdx = autoplayFromIndex, idx >= autoIdx { enterAutoplay() }
                    leaveSourceIfForeign(queue[idx])
                    AppLogger.shared.log("⏭ Offline skip → idx \(idx): \(queue[idx].title)")
                    // This walks the queue forward like next() does, so it has to say so —
                    // otherwise the artwork slides using whatever the last manual action left.
                    songChangeDirection = 1
                    currentSong = queue[idx]
                    startPlayback(queue[idx])
                    saveLastPlayback()
                    return
                }
            }
        }
        AppLogger.shared.log("⏸ Offline: no playable songs left in queue")
        player?.pause()
        stoppedPlaying()
        endLiveActivity()
        ToastManager.shared.show(String(localized: "No offline songs in queue"), icon: "wifi.slash")
    }

    /// Warm the hero artwork for the tracks on either side of the current one.
    ///
    /// Only the *current* song's art used to be prefetched, so skipping showed a
    /// placeholder while the next cover downloaded — the wait landed exactly on the
    /// interaction. Both directions are warmed because the Now Playing cover can be
    /// swiped backwards as well as forwards.
    private func prefetchNeighbourCovers() {
        // Three ahead, two back. One each way was not enough: swiping quickly through the
        // Now Playing artwork outruns a single-song buffer and you land on a cover that
        // hasn't started loading.
        //
        // Widening costs almost nothing in steady state. Advancing one song shifts the
        // window by one, so only the newly exposed track actually needs fetching — the
        // rest were warmed on the previous change and are already cached.
        let forward = 3, backward = 2
        var neighbours: [Song] = Array(userQueue.prefix(forward))
        if !queue.isEmpty {
            for step in 1...forward {
                let index = (queueIndex + step) % queue.count
                if index != queueIndex { neighbours.append(queue[index]) }
            }
            for step in 1...backward where queueIndex - step >= 0 {
                neighbours.append(queue[queueIndex - step])
            }
        }
        // The queue's thumbnails too, so its rows never open on placeholders.
        let upcoming = userQueue + queue.dropFirst(queueIndex + 1)
        ArtworkCache.shared.prefetch(coverArtIds: upcoming.prefix(30).compactMap(\.coverArt), pointSize: 52)
        // A song can sit in both the user queue and the main queue; fetch it once.
        var seen: Set<String> = []
        for song in neighbours where seen.insert(song.id).inserted {
            // Utility, not userInitiated: these must never compete for a download slot with
            // the cover actually on screen.
            ArtworkCache.shared.prefetchNowPlayingCover(coverArt: song.coverArt ?? song.albumId,
                                                        priority: .utility)
        }
    }

    /// Line autoplay up behind the source as soon as it plays, as Apple Music does, so the
    /// queue shows what follows the album or playlist instead of stopping at its last song.
    /// Seeded from that last song, which is what the autoplay has to follow on from.
    /// Songs on the device to follow `seed`: its artist's first, then the rest at random.
    nonisolated static func offlineTail(around seed: Song, from pool: [Song], excluding: Set<String>, limit: Int) -> [Song] {
        let pool = pool.filter { !excluding.contains($0.id) && $0.id != seed.id }
        let sameArtist = pool.filter { $0.artist == seed.artist }.shuffled().prefix(10)
        let taken = Set(sameArtist.map(\.id))
        let rest = pool.filter { !taken.contains($0.id) }.shuffled()
        return Array((Array(sameArtist) + rest).prefix(limit))
    }

    /// Next was pressed at the end of the queue while autoplay was still being fetched.
    @ObservationIgnored private var advanceWhenLinedUp = false

    /// Whether similar songs go on after an album, a playlist or a lone song (#80).
    static let autoplayKey = "autoplay"
    private static var autoplays: Bool { UserDefaults.standard.object(forKey: autoplayKey) as? Bool ?? true }

    /// The switch, heard on the queue already there: its autoplay songs leave or arrive.
    func applyAutoplaySetting() {
        if Self.autoplays {
            if let song = currentSong { lineUpAutoplay(song, afterClear: true) }
        } else if let from = autoplayFromIndex, queueIndex < from {
            dropAutoplay(at: from)
        }
    }

    /// Where autoplay's songs leave once Repeat goes round the album or playlist (#87): the
    /// ones ahead while it plays among them, all of them back in the source. A lone song has
    /// nothing to go round and keeps its own.
    static func repeatCut(autoplayFrom: Int?, index: Int) -> Int? {
        guard let from = autoplayFrom, from > 1 else { return nil }
        return max(from, index + 1)
    }

    /// Whether the end of the queue leads back to its start. A lone song with autoplay behind
    /// it is no album to go round: autoplay goes on, where Repeat replayed its fifty songs.
    static func goesRound(_ mode: RepeatMode, autoplays: Bool, autoplayFrom: Int?) -> Bool {
        guard mode == .all else { return false }
        guard autoplays, let from = autoplayFrom else { return true }
        return from > 1
    }

    private var goesRound: Bool {
        Self.goesRound(repeatMode, autoplays: Self.autoplays, autoplayFrom: autoplayFromIndex)
    }

    private func applyRepeatMode() {
        if repeatMode == .off, let song = currentSong {
            lineUpAutoplay(song, afterClear: true)
        } else if repeatMode == .all, let cut = Self.repeatCut(autoplayFrom: autoplayFromIndex, index: queueIndex) {
            dropAutoplay(at: cut)
        }
    }

    private func dropAutoplay(at cut: Int) {
        if cut < queue.count {
            let gone = Set(queue[cut...].map(\.id))
            queue = Array(queue[..<cut])
            originalQueue.removeAll { gone.contains($0.id) }
        }
        if cut == autoplayFromIndex {
            autoplayFromIndex = nil
            if playbackSource == .autoplay, let source = sourceBeforeAutoplay { playbackSource = source }
        }
        saveLastPlayback()
    }

    /// What was playing before autoplay took over, for when Repeat goes back to it.
    @ObservationIgnored private var sourceBeforeAutoplay: PlaybackSource?

    private func enterAutoplay() {
        guard playbackSource != .autoplay else { return }
        sourceBeforeAutoplay = playbackSource
        playbackSource = .autoplay
    }

    private func lineUpAutoplay(_ song: Song, afterClear: Bool = false) {
        // A tail nearly played gets more behind it, so autoplay never runs out (#78).
        guard Self.autoplays, autoplayFromIndex == nil || queueIndex >= queue.count - 5,
              repeatMode != .one, !goesRound, !isRadioMode, !song.isPreview,
              queue.count > 1 || afterClear, let seed = queue.last else { return }
        if case .radio = playbackSource { return }
        let source = queue.map(\.id)
        let boundary = autoplayFromIndex
        // As long as what it follows, within what one request finds.
        let length = boundary == nil ? min(max(queue.count, 30), 100) : 30
        // Offline the tail comes from the songs on this device: a playlist played offline
        // used to end on "Nothing in the queue".
        #if !os(tvOS)
        if isEffectivelyOffline {
            let fresh = Self.offlineTail(around: seed, from: MainActor.assumeIsolated { OfflineLibrary.shared.songs }, excluding: Set(source), limit: length)
            guard !fresh.isEmpty else { return }
            autoplayFromIndex = boundary ?? queue.count
            queue += fresh
            originalQueue += fresh
            saveLastPlayback()
            AppLogger.shared.log("🎵 Autoplay: lined up \(fresh.count) downloaded songs after the source")
            return
        }
        #endif
        guard let server = ServerManager.shared.currentServer else { return }
        Task {
            // All it finds: what the queue already holds is taken out before the cut.
            let tail = await buildSimilarTail(for: seed, server: server, limit: .max)
            await MainActor.run {
                // Stand down if the source changed or something else filled the tail meanwhile.
                guard !self.goesRound, self.autoplayFromIndex == boundary,
                      self.queue.map(\.id) == source else { return }
                let have = Set(source)
                let fresh = tail.filter { !have.contains($0.id) }.prefix(length)
                guard !fresh.isEmpty else { return }
                self.autoplayFromIndex = boundary ?? self.queue.count
                self.queue += fresh
                self.originalQueue += fresh
                self.prefetchNeighbourCovers()
                self.saveLastPlayback()
                AppLogger.shared.log("🎵 Autoplay: lined up \(fresh.count) songs after the source")
                if self.advanceWhenLinedUp { self.advanceWhenLinedUp = false; self.next() }
            }
        }
    }

    private func startPlayback(_ song: Song, renewing: Bool = true) {
        // A preview's address runs out a quarter of an hour after Deezer hands it out, and a
        // radar queue plays for longer than that: an expired one is asked for again first.
        #if os(iOS)
        if renewing, !song.isPodcast, let preview = song.preview, RadarRules.previewExpired(preview) {
            renewPreview(song)
            return
        }
        #endif
        if !song.isPreview { AudioCacheManager.shared.saveMetadata(song) }
        AudioCacheManager.shared.keepCopies(of: [song.id] + songsAhead.map(\.id))
        #if os(iOS)
        // A USB DAC follows the rate asked for; the phone's own speaker and AirPods keep theirs.
        if let rate = song.samplingRate, rate > 0 {
            try? AVAudioSession.sharedInstance().setPreferredSampleRate(Double(rate))
        }
        #endif
        // Warm the Now Playing artwork as soon as the track starts, not when the screen
        // opens — by the time the user swipes up, it's already there.
        ArtworkCache.shared.prefetchNowPlayingCover(coverArt: song.coverArt ?? song.albumId)
        // ...and the neighbours, so a skip swaps to art that is already in memory instead
        // of starting its download at the moment the user asks for it.
        prefetchNeighbourCovers()
        lineUpAutoplay(song)
        // No server is the local library: offline mode is on then, so the guard below keeps
        // to the songs on this iPhone.
        let server = ServerManager.shared.currentServer
        // Offline guard: never silently hand AVPlayer a stream URL it can't load.
        if isEffectivelyOffline && !isPlayableOffline(song) {
            AppLogger.shared.log("📴 Not available offline: \(song.title) — skipping")
            ToastManager.shared.show(String(localized: "Not available offline"), icon: "wifi.slash")
            skipToNextPlayableOffline()
            return
        }
        playbackErrorHandled = false
        endCrossfade()
        if let queued = queuedNext, queued.songId == song.id,
           let queuePlayer = player as? AVQueuePlayer, queuePlayer.items().contains(queued.item) {
            continueGapless(into: queued.item, song: song, on: queuePlayer)
            return
        }
        queuedNext = nil
        let bitRate = AppSettings.shared.effectiveStreamingQuality.bitRate
        silentSince = Date()
        AppLogger.shared.log("▶️ Playing: \(song.title) by \(song.artist ?? "Unknown") | bitRate: \(bitRate) | id: \(song.id)")
        currentTime = 0
        duration = 0
        // A new song starts at 0:00. Siri in CarPlay cuts our audio while it listens, and
        // the play that ends that cut rebuilt the old song's player with a seek to where
        // it stood; the song Siri then asked for picked that seek up and began at 1:30.
        pendingSeekTime = nil
        playerNeedsRebuild = false

        player?.pause()
        if let observer = timeObserver {
            player?.removeTimeObserver(observer)
            timeObserver = nil
        }
        // Emptied, not just let go: a player dropped with its song kept the stream open, and
        // the server went on converting a song nobody was listening to (issue 84).
        player?.replaceCurrentItem(with: nil)
        player = nil

        playerItemStatusObservation?.invalidate()
        playerItemStatusObservation = nil
        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemDidPlayToEndTime, object: nil)
        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemFailedToPlayToEndTime, object: nil)
        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemNewErrorLogEntry, object: nil)

        hasPrefetchedNext = false
        resetScrobbleProgress()
        isSeeking = false
        streamOffset = 0
        streamClockUnchecked = false
        bufferProgress = 0
        let fresh = makePlayerItem(for: song, server: server, bitRate: bitRate)
        let ready = takeStandby(for: song, bitRate: bitRate, over: fresh)
        let playerItem = ready?.currentItem ?? fresh
        observePlayerItem(playerItem, song: song)
        observeBuffer(playerItem, songId: song.id)
        if ready == nil {
            EqualizerManager.shared.attachToPlayerItem(playerItem, fadeOut: song.isPreview ? Self.previewFade : nil)
        }
        player = ready ?? AVQueuePlayer(playerItem: playerItem)
        // This path never applied the fader: every song started from here played at full
        // level until the fader was next touched.
        applyOutputVolume(for: song)
        applyPitch()
        watchPlayback(of: playerItem)

        // Initialize duration from song metadata so Now Playing info shows it immediately
        if let songDuration = song.duration, songDuration > 0 {
            duration = Double(songDuration)
        }

        // The same claim the play button makes. Without it a track change simply
        // inherited whatever state the session was left in: after an interruption — a
        // call, a voice prompt in another app — the session is dead, `play()` on it is a
        // silent no-op, and the queue looked like it had stopped of its own accord at the
        // end of a song. The watchdog then covers the other half of that failure, where
        // the session comes back but the item is still dead.
        activateAudioSession()
        // Told to play before the item is ready, iOS opens the stream twice for about one song
        // in eight: a second conversion of the whole song on a server that shares none (issue
        // 84). Not in the background, where a player that isn't told to play yet can see the
        // app suspended before it starts.
        #if os(macOS)
        let visible = true
        #else
        let visible = UIApplication.shared.applicationState != .background
        #endif
        if visible, AudioCacheManager.shared.arriving?.shared == false {
            startsWhenReady = playerItem
        } else {
            player?.play()
        }
        isPlaying = true
        currentSong = song
        publishPlaybackState()
        confirmPlaybackStarted()
        announce(song)
    }

    /// The clock, the next songs' fetch, the scrobble, and the end or failure of the item.
    /// When the song was asked for, until it is heard: how long a skip took is in the logs.
    @ObservationIgnored private var silentSince: Date?

    private func watchPlayback(of playerItem: AVPlayerItem) {
        startStuckWatch()
        timeObserver = player?.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self = self, !self.isSeeking else { return }
            // A reopened stream counts from its own start, wherever its clock begins.
            if self.streamClockUnchecked, time.seconds.isFinite {
                self.streamClockUnchecked = false
                if time.seconds > 2 { self.streamOffset -= time.seconds }
            }
            self.currentTime = self.streamOffset + time.seconds
            if let since = self.silentSince, self.player?.timeControlStatus == .playing {
                self.silentSince = nil
                AppLogger.shared.log("🔊 Heard after \(Int(Date().timeIntervalSince(since) * 1000)) ms: \(self.currentSong?.title ?? "")")
            }
            // A stream begun partway is only the rest of the song: its length isn't the song's.
            // Never shorter than the song itself: a stream reopened partway whose clock runs
            // from the song's start reads that far and no further, and the crossfade, due
            // in the last seconds of that length, cut the song short.
            if self.streamOffset == 0, let d = self.player?.currentItem?.duration.seconds, !d.isNaN {
                self.duration = max(d, Double(self.currentSong?.duration ?? 0))
            }
            self.refreshNowPlayingInfoIfDue()

            // The next songs are fetched five seconds in: a quarter of the song left every skip
            // before that waiting 2 to 3 seconds on 5G. Again when others come next.
            if self.duration > 0, self.currentTime >= 5 || self.currentTime / self.duration >= 0.25 {
                let ahead = self.songsAhead.map(\.id)
                if !self.hasPrefetchedNext || ahead != self.prefetchedAhead, self.readyNext() {
                    self.hasPrefetchedNext = true
                    self.prefetchedAhead = ahead
                    self.prefetchNextTrack()
                }
            }
            self.queueSuccessor()
            self.crossfadeIfDue()
            self.scrobbleIfDue()
        }

        NotificationCenter.default.addObserver(
            self, selector: #selector(playerDidFinish),
            name: .AVPlayerItemDidPlayToEndTime, object: playerItem
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(playerItemFailedToPlayToEnd(_:)),
            name: .AVPlayerItemFailedToPlayToEndTime, object: playerItem
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(playerItemNewErrorLogEntry(_:)),
            name: .AVPlayerItemNewErrorLogEntry, object: playerItem
        )
    }

    /// The song that will follow this one when it ends — the same choice
    /// `handlePlayerDidFinish` makes — or nil when that end does something else: stops,
    /// pauses for the sleep timer, waits for a radio fetch, or plays a preview.
    private var gaplessSuccessor: Song? {
        guard !sleepTimerEndOfSong, let current = currentSong, !current.isPreview else { return nil }
        let candidate: Song?
        switch repeatMode {
        case .one:
            candidate = current
        case .all:
            candidate = userQueue.first ?? (queue.count > 1 ? queue[(queueIndex + 1) % queue.count] : nil)
        case .off:
            guard queueIndex < queue.count - 1 || !userQueue.isEmpty || isRadioMode else { return nil }
            candidate = userQueue.first ?? (queueIndex + 1 < queue.count ? queue[queueIndex + 1] : nil)
        }
        guard let song = candidate, !song.isPreview,
              !isEffectivelyOffline || isPlayableOffline(song) else { return nil }
        return song
    }

    /// Opens the next song's stream, and says whether whole songs may be fetched yet. Everything
    /// shares one line: the song playing comes first, until it is 20 s ahead, then the first
    /// seconds of the next. Past 30 s, or near the end, the fetch starts whatever the line gave.
    private func readyNext() -> Bool {
        let late = currentTime >= 30 || duration - currentTime <= 30
        guard late || bufferProgress * duration - currentTime >= 20 else { return false }
        openStandby()
        return late || standby?.player.currentItem?.isPlaybackLikelyToKeepUp ?? true
    }

    private func openStandby() {
        let next = songsAhead.first
        guard standby?.songId != next?.id else { return }
        dropStandby()
        let bitRate = AppSettings.shared.effectiveStreamingQuality.bitRate
        guard let next, !isCasting, !isEffectivelyOffline, let server = ServerManager.shared.currentServer,
              let stream = AudioCacheManager.shared.streamAhead(of: next, server: server, bitRate: bitRate) else { return }
        let item = stream.item()
        item.audioTimePitchAlgorithm = pitchAlgorithm
        EqualizerManager.shared.attachToPlayerItem(item)
        standby = (AVQueuePlayer(playerItem: item), stream, next.id, bitRate)
        AppLogger.shared.log("⏭ Standing by: \(next.title)")
    }

    /// The player standing by, when it holds `song` and the phone still has to stream it:
    /// `fresh` reads the copy instead when that one has arrived whole meanwhile.
    private func takeStandby(for song: Song, bitRate: Int?, over fresh: AVPlayerItem) -> AVQueuePlayer? {
        guard let held = standby, held.songId == song.id, held.bitRate == bitRate,
              let item = held.player.currentItem, item.status != .failed,
              (fresh.asset as? AVURLAsset)?.url.scheme?.hasPrefix("http") == true else {
            dropStandby()
            return nil
        }
        standby = nil
        takenStream = held.stream
        held.stream.release()
        item.audioTimePitchAlgorithm = pitchAlgorithm
        return held.player
    }

    private func dropStandby() {
        // Emptied, so its stream closes.
        standby?.player.replaceCurrentItem(with: nil)
        standby = nil
    }

    /// Lines the next song up behind this one near its end, and takes it back out when the
    /// queue changes under it, so the queue player runs straight from one into the other.
    private func queueSuccessor() {
        guard let queuePlayer = player as? AVQueuePlayer else { return }
        let successor = gaplessSuccessor
        if let queued = queuedNext, queued.songId != successor?.id, queued.item !== queuePlayer.currentItem {
            dropQueuedNext()
        }
        guard queuedNext == nil, let song = successor, hasPrefetchedNext, !isSeeking,
              duration > 0, duration - currentTime <= Self.gaplessLead,
              !crossfades(into: song), let current = queuePlayer.currentItem else { return }
        let item = makePlayerItem(for: song, server: ServerManager.shared.currentServer, bitRate: AppSettings.shared.effectiveStreamingQuality.bitRate)
        EqualizerManager.shared.attachToPlayerItem(item)
        queuePlayer.insert(item, after: current)
        queuePlayer.actionAtItemEnd = .advance
        queuedNext = (item, song.id)
        dropStandby()
        AppLogger.shared.log("⏭ Gapless: \(song.title) lined up")
    }

    /// Whether the end of the current song overlaps `next`: always, with Crossfade on, as in
    /// the system's music app. Sparing songs of the same album made it seem broken to anyone
    /// listening to an album through (issue 31); with Crossfade off, songs run gapless.
    /// Not over AirPlay: a HomePod plays one player at a time, so the next song's player
    /// would cut the end of this one off (issue 43). There, songs run gapless instead.
    private func crossfades(into next: Song) -> Bool {
        AppSettings.shared.crossfadeSeconds > 0 && remote == nil && currentSong != nil && !isCasting
            && !onAirPlay
    }

    private var onAirPlay: Bool {
        #if os(iOS) || os(tvOS)
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay }
        #else
        false
        #endif
    }

    /// In the last seconds of a song with a crossfade due, the song moves to a player of its
    /// own to fade out there while the next one starts, fading in, on a new main player.
    private func crossfadeIfDue() {
        let seconds = AppSettings.shared.crossfadeSeconds
        guard seconds > 0, fadingPlayer == nil, isPlaying, !isSeeking, streamOffset == 0,
              duration > seconds * 2, duration - currentTime <= seconds,
              let next = gaplessSuccessor, crossfades(into: next), let outgoing = player else { return }
        AppLogger.shared.log("🔀 Crossfade into \(next.title)")
        dropQueuedNext()
        if let observer = timeObserver {
            outgoing.removeTimeObserver(observer)
            timeObserver = nil
        }
        // Its end must not advance the queue a second time.
        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemDidPlayToEndTime, object: nil)
        player = nil
        let outgoingLevel = outgoing.volume
        let length = max(1, duration - currentTime)
        handlePlayerDidFinish()
        // After the start, which ends any earlier crossfade and so resets the level.
        fadeInLevel = 0
        applyOutputVolume()
        fadingPlayer = outgoing
        crossfadeTask = Task { @MainActor [weak self] in
            let steps = max(1, Int(length * 20))
            for step in 1...steps {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, !Task.isCancelled else { return }
                // Equal power: the sum stays as loud as either song alone.
                let t = Double(step) / Double(steps)
                outgoing.volume = outgoingLevel * Float(cos(t * .pi / 2))
                self.fadeInLevel = Float(sin(t * .pi / 2))
                self.applyOutputVolume()
            }
            self?.endCrossfade()
        }
    }

    /// Stops the song fading out and brings the one playing to its full level.
    private func endCrossfade() {
        crossfadeTask?.cancel()
        crossfadeTask = nil
        fadingPlayer?.pause()
        fadingPlayer?.replaceCurrentItem(with: nil)
        fadingPlayer = nil
        if fadeInLevel != 1 {
            fadeInLevel = 1
            applyOutputVolume()
        }
    }

    private func dropQueuedNext() {
        guard let queued = queuedNext else { return }
        if let queuePlayer = player as? AVQueuePlayer {
            queuePlayer.remove(queued.item)
            queuePlayer.actionAtItemEnd = .pause
        }
        queuedNext = nil
    }

    /// The queued song is already playing, or next in line for a skip: no new player, no
    /// gap — only the watching moves over to it.
    private func continueGapless(into item: AVPlayerItem, song: Song, on queuePlayer: AVQueuePlayer) {
        AppLogger.shared.log("▶️ Playing gapless: \(song.title) | id: \(song.id)")
        if queuePlayer.currentItem !== item { queuePlayer.advanceToNextItem() }
        queuePlayer.actionAtItemEnd = .pause
        queuedNext = nil
        if let observer = timeObserver {
            queuePlayer.removeTimeObserver(observer)
            timeObserver = nil
        }
        playerItemStatusObservation?.invalidate()
        playerItemStatusObservation = nil
        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemDidPlayToEndTime, object: nil)
        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemFailedToPlayToEndTime, object: nil)
        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemNewErrorLogEntry, object: nil)

        hasPrefetchedNext = false
        resetScrobbleProgress()
        isSeeking = false
        streamOffset = 0
        streamClockUnchecked = false
        bufferProgress = 0
        currentTime = 0
        duration = Double(max(song.duration ?? 0, 0))
        observePlayerItem(item, song: song)
        observeBuffer(item, songId: song.id)
        applyOutputVolume(for: song)
        watchPlayback(of: item)

        activateAudioSession()
        queuePlayer.play()
        isPlaying = true
        currentSong = song
        publishPlaybackState()
        confirmPlaybackStarted()
        announce(song)
    }

    /// What follows a song starting: history, lyrics, artwork, the Lock Screen, the radio.
    private func announce(_ song: Song) {
        if let left = onAir, left.id != song.id, songChangeDirection != -1 {
            heard = heard.suffix(99) + [left]
        }
        onAir = song
        // Local history only — what Wrapped and the stats count — on the rule it has
        // always used, half the song or 30 seconds. The server scrobble is separate: it
        // follows the "Scrobble After" setting on the playback position, in
        // `scrobbleIfDue`.
        // Counted on the playhead, so a pause doesn't count; once the song is left, the
        // play keeps the time actually heard rather than the song's whole length.
        playHistoryTask?.cancel()
        let serverId = ServerManager.shared.currentServer?.id.uuidString
        let source = playbackSource
        playHistoryTask = Task { @MainActor [weak self] in
            guard !song.isPreview else { return }
            let songDuration = Double(song.duration ?? 0)
            let threshold = songDuration > 0 ? min(30.0, songDuration / 2) : 30.0
            var furthest = 0.0
            var recorded = false
            while !Task.isCancelled, let self, self.currentSong?.id == song.id {
                furthest = max(furthest, self.currentTime)
                if !recorded, furthest >= threshold {
                    PlayHistory.shared.record(song: song, serverId: serverId, source: source)
                    recorded = true
                }
                try? await Task.sleep(for: .seconds(1))
            }
            if recorded { PlayHistory.shared.setListened(songId: song.id, seconds: Int(furthest)) }
        }

        loadLyrics(for: song)
        // Clear cached artwork for new song, pre-populate stable cover URL
        cachedArtwork = nil
        cachedArtworkSongId = nil
        if let coverArt = song.coverArt, let srv = ServerManager.shared.currentServer {
            stableCoverArtURL = SubsonicClient.shared.coverArtURL(server: srv, id: coverArt, size: ArtworkCache.thumbSize)?.absoluteString
        } else {
            stableCoverArtURL = nil
        }
        updateNowPlayingInfo()
        startLiveActivity(for: song)

        if isNonstop && queueIndex >= queue.count - 5 {
            refillNonstop()
        } else if isRadioMode && queueIndex >= queue.count - 2 {
            // Evolving seed: use the current song as the new seed, not the original
            startSmartRadioFetch(seed: song)
        }
    }

    private func stopAtEnd() {
        pause()
        seek(to: 0)
    }

    @objc private func playerDidFinish() {
        DispatchQueue.main.async { [weak self] in
            self?.handlePlayerDidFinish()
        }
    }

    private func handlePlayerDidFinish() {
        AppLogger.shared.log("⏭ playerDidFinish | repeatMode: \(repeatMode) | queueIdx: \(queueIndex)/\(queue.count) | radio: \(isRadioMode)")
        if sleepTimerEndOfSong {
            AppLogger.shared.log("😴 Sleep timer (end of song) — pausing")
            pause()
            cancelSleepTimer()
            return
        }
        // A station whose server closed the stream: the station was what was asked for, not
        // the next one in the list. It stops, as it did when a station played alone.
        if currentSong?.isStation == true {
            pause()
            seek(to: 0)
            return
        }
        switch repeatMode {
        case .one:
            if let song = currentSong { startPlayback(song) }
        case .all where goesRound:
            next()
        case .all, .off:
            if queueIndex < queue.count - 1 || !userQueue.isEmpty {
                next()
            } else if isRadioMode {
                next()
            } else if currentSong?.isPreview == true || !Self.autoplays {
                // The release's previews have all played, and nothing on the server follows
                // them; or the listener wants the album to end where it ends.
                stopAtEnd()
            } else {
                // Auto-start radio when single song ends with nothing next.
                // Radio needs the server — never kick it off while offline.
                if let song = currentSong, !isEffectivelyOffline {
                    isRadioMode = true
                    beginNewRadio()
                    isFetchingRadioSongs = true  // Claimed here: this path awaits the fetch itself
                    let generation = radioGeneration
                    radioPlaylistName = Self.radioName(song.title)
                    radioPlaylistSongs = [song]
                    radioPlayedIds = Set(queue.map { $0.id })
                    radioPlayedIds.insert(song.id)
                    playbackSource = .radio(name: radioPlaylistName)
                    Task {
                        await fetchSmartRadioSongs(seed: song, generation: generation)
                        await MainActor.run {
                            // Another radio took over while this one loaded — not ours to advance.
                            guard self.radioGeneration == generation else { return }
                            if self.queue.count > self.queueIndex + 1 {
                                self.next()
                            } else {
                                self.stoppedPlaying()
                                self.endLiveActivity()
                            }
                        }
                    }
                } else {
                    stoppedPlaying()
                    endLiveActivity()
                }
            }
        }
    }

    private func observeBuffer(_ playerItem: AVPlayerItem, songId: String) {
        bufferObservation?.invalidate()
        bufferObservation = playerItem.observe(\.loadedTimeRanges, options: [.initial, .new]) { item, _ in
            guard let range = item.loadedTimeRanges.first?.timeRangeValue else { return }
            let buffered = CMTimeGetSeconds(range.start) + CMTimeGetSeconds(range.duration)
            let dur = CMTimeGetSeconds(item.duration)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.currentSong?.id == songId else { return }
                // A stream the server converts as it sends states no length, and one begun
                // partway counts from there: both are measured against the song's own.
                let length = self.streamOffset == 0 && dur > 0 ? dur : self.duration
                self.bufferProgress = length > 0 ? min((self.streamOffset + buffered) / length, 1.0) : 0
                AudioCacheManager.shared.playerHolds(self.bufferProgress, of: songId)
            }
        }
    }

    /// The item that plays as soon as it is ready, if nobody paused it meanwhile.
    @ObservationIgnored private weak var startsWhenReady: AVPlayerItem?

    private func observePlayerItem(_ playerItem: AVPlayerItem, song: Song) {
        isBuffering = true
        startsWhenReady = nil
        // A server that never answers leaves the item unknown for good, with no failure to
        // react to: the song sat at 0:00 and nothing happened. After 15 s it counts as failed.
        loadTimeout?.cancel()
        loadTimeout = Task { @MainActor [weak self, weak playerItem] in
            try? await Task.sleep(for: .seconds(15))
            guard let self, let playerItem, !Task.isCancelled, self.isPlaying,
                  self.currentSong?.id == song.id, playerItem.status == .unknown else { return }
            AppLogger.shared.log("⏱ \(song.title) still not loaded after 15 s — handled as failed")
            self.handleItemFailure(song)
        }
        playerItemStatusObservation = playerItem.observe(\.status, options: [.initial, .new]) { item, _ in
            switch item.status {
            case .unknown:
                AppLogger.shared.log("🎧 PlayerItem status unknown for \(song.title)")
            case .readyToPlay:
                AppLogger.shared.log("✅ PlayerItem readyToPlay for \(song.title)")
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.consecutiveFailures = 0
                    self.failedSongIds.remove(song.id)
                    if self.retriedSongId == song.id { self.retriedSongId = nil }
                    self.isBuffering = false
                    if self.startsWhenReady === item {
                        self.startsWhenReady = nil
                        if self.isPlaying { self.player?.play() }
                    }
                    // Resume from the position saved at last quit (one-shot). Applied here
                    // because seeking before the item is ready is unreliable.
                    // Through `seek(to:)`, so a stream that can't reach it yet is asked for
                    // again from there rather than left at the start.
                    if let resume = self.pendingSeekTime {
                        self.pendingSeekTime = nil
                        self.seek(to: resume)
                    }
                }
            case .failed:
                AppLogger.shared.log("❌ PlayerItem failed for \(song.title): \(item.error?.localizedDescription ?? "unknown error")")
                DispatchQueue.main.async { [weak self] in
                    guard let self = self, self.currentSong?.id == song.id else { return }
                    self.handleItemFailure(song)
                }
            @unknown default:
                AppLogger.shared.log("⚠️ PlayerItem returned an unknown future status for \(song.title)")
            }
        }
    }

    /// A song that breaks with nothing playing (the one restored at launch, or one left paused)
    /// waits for Play, which builds it afresh: going on to the next song started the music by
    /// itself when Aura opened offline.
    private func waitsForPlay() -> Bool {
        guard !isPlaying else { return false }
        playerNeedsRebuild = true
        return true
    }

    /// A song that could not load: once more without its cached copy, then skipped.
    private func handleItemFailure(_ song: Song) {
        isBuffering = false
        if waitsForPlay() { return }
        if isEffectivelyOffline {
            handleOfflinePlaybackError()
            return
        }
        // Once more before giving up, without the cached copy: most refusals
        // are a broken cache file or a stream cut short, not a song that can't play.
        if retriedSongId != song.id, !song.isPreview {
            AppLogger.shared.log("🔁 Retrying failed track once, without its cached copy: \(song.title)")
            retriedSongId = song.id
            AudioCacheManager.shared.discardCached(songId: song.id)
            startPlayback(song)
            return
        }
        failedSongIds.insert(song.id)
        // Reached by going back: carry on backwards, where the listener was heading.
        if songChangeDirection < 0, queueIndex > 0, queue.indices.contains(queueIndex),
           queue[queueIndex].id == song.id {
            ToastManager.shared.show(String(localized: "Couldn't play \"\(song.title)\" — skipped"), icon: "backward.fill")
            previous(restartsFirst: false)
            return
        }
        consecutiveFailures += 1
        if consecutiveFailures >= 3 {
            AppLogger.shared.log("🛑 Stopping playback: \(consecutiveFailures) consecutive failures (server may be unreachable)")
            ToastManager.shared.show(String(localized: "Playback stopped — server unreachable"), icon: "exclamationmark.icloud")
            stoppedPlaying()
            consecutiveFailures = 0
        } else if queueIndex < queue.count - 1 {
            AppLogger.shared.log("⏭ Auto-skipping failed track (\(consecutiveFailures)/3): \(song.title)")
            ToastManager.shared.show(String(localized: "Couldn't play \"\(song.title)\" — skipped"), icon: "forward.fill")
            next()
        } else {
            AppLogger.shared.log("⏸ No more tracks after failed: \(song.title)")
            ToastManager.shared.show(String(localized: "Couldn't play \"\(song.title)\""), icon: "exclamationmark.triangle")
            stoppedPlaying()
        }
    }

    @objc private func playerItemFailedToPlayToEnd(_ notification: Notification) {
        let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
        AppLogger.shared.log("❌ playerItemFailedToPlayToEnd: \(error?.localizedDescription ?? "unknown error")")
        DispatchQueue.main.async { [weak self] in
            self?.handleStreamEndedEarly()
        }
    }

    @objc private func playerItemNewErrorLogEntry(_ notification: Notification) {
        guard let playerItem = notification.object as? AVPlayerItem,
              let event = playerItem.errorLog()?.events.last else {
            AppLogger.shared.log("⚠️ PlayerItem emitted an empty error log entry")
            return
        }

        AppLogger.shared.log(
            "❌ PlayerItem errorLog: domain=\(event.errorDomain) status=\(event.errorStatusCode) comment=\(event.errorComment ?? "n/a") uri=\(event.uri ?? "n/a") server=\(event.serverAddress ?? "n/a")"
        )
        DispatchQueue.main.async { [weak self] in
            self?.handleOfflinePlaybackError()
        }
    }

    /// Offline recovery for a track AVPlayer can't load: toast once and move on to
    /// the next locally-playable song instead of failing silently.
    private func handleOfflinePlaybackError() {
        guard isEffectivelyOffline, isPlaying, !playbackErrorHandled else { return }
        playbackErrorHandled = true
        AppLogger.shared.log("📴 Playback error while offline — advancing to next playable song")
        ToastManager.shared.show(String(localized: "Not available offline"), icon: "wifi.slash")
        skipToNextPlayableOffline()
    }

    /// A stream that broke instead of finishing.
    ///
    /// `AVPlayerItemDidPlayToEndTime` never arrives for these, and online this was the
    /// end of it: the error was logged and nothing else happened. The song stopped —
    /// typically seconds from its end, where a dropped connection is least likely to be
    /// noticed as one — the queue never advanced, and the result was indistinguishable
    /// from the app having paused itself. A queue does not stop because one stream died.
    ///
    /// From the queue's point of view this is simply the track being over, so it takes
    /// the ordinary end-of-track path: repeat, user queue, next, radio, all of it. The
    /// exception is repeat-one, where replaying an item that just failed would fail the
    /// same way, forever.
    private func handleStreamEndedEarly() {
        if waitsForPlay() { return }
        if isEffectivelyOffline { handleOfflinePlaybackError(); return }
        // Far from the end, the song isn't over: a seek (a tap on a lyric line, the bar)
        // broke the stream. Pick it up again where it was rather than skip the song.
        if let song = currentSong, duration > 0, duration - currentTime > 10,
           resumedAfterBreak[song.id, default: 0] < 2 {
            resumedAfterBreak[song.id, default: 0] += 1
            // A converted stream cut near its end is cut at Navidrome's estimate: asked again
            // from the top it stops at the same byte, and the player waited for ever for a
            // moment that never came. The rest is asked for from that moment instead.
            if playsLiveConversion, duration - currentTime < max(30, duration * 0.12),
               playRest(of: song, from: currentTime) { return }
            resumeAfterBreak(song, at: currentTime)
            return
        }
        guard !playbackErrorHandled else { return }
        playbackErrorHandled = true
        AppLogger.shared.log("⚠️ Stream ended early at \(Int(currentTime))s/\(Int(duration))s — treating as end of track")
        if repeatMode == .one { next() } else { handlePlayerDidFinish() }
    }

    @objc private func playerItemStalled() {
        DispatchQueue.main.async { [weak self] in self?.handleStall() }
    }

    /// A converted stream that ran dry before the song's end.
    ///
    /// Navidrome before 0.65 cuts a converted stream off at the length it estimates, and an
    /// AAC runs some 5% past that estimate: the player had all the server would send, seconds
    /// short of the end, and sat there still "playing", with nothing more coming. The song is
    /// whole in the cache by then (its download skips the estimate), so it goes on from there.
    private func handleStall() {
        let bitRate = AppSettings.shared.effectiveStreamingQuality.bitRate
        guard playsLiveConversion, let song = currentSong,
              AudioCacheManager.shared.hasCachedAudio(for: song, bitRate: bitRate),
              resumedAfterBreak[song.id, default: 0] < 2 else { return }
        resumedAfterBreak[song.id, default: 0] += 1
        resumeAfterBreak(song, at: currentTime)
    }

    /// Once a second: a converted stream frozen while it should play. AVPlayer doesn't always
    /// say it stalled when Navidrome's stream ends at its estimate (the bug above), and the
    /// song sat seconds from its end with the pause button showing. Frozen 3 s with the song
    /// whole in the cache, it goes on from there; frozen 8 s in its last 30 s without one,
    /// the song is treated as over, so the queue moves on instead of hanging.
    @ObservationIgnored private var stuckWatch: Timer?
    @ObservationIgnored private var stuckSince: Date?
    @ObservationIgnored private var stuckAt: TimeInterval = -1

    private func startStuckWatch() {
        guard stuckWatch == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkStuck() }
        }
        RunLoop.main.add(timer, forMode: .common)
        stuckWatch = timer
    }

    private func checkStuck() {
        // Paused, the watch stops ticking; the next song or play starts it again.
        guard isPlaying else { stuckWatch?.invalidate(); stuckWatch = nil; stuckSince = nil; return }
        guard let status = player?.timeControlStatus, status != .playing,
              let song = currentSong, !song.isPreview, !song.isStation, duration > 0 else { stuckSince = nil; return }
        // Navidrome states a song it is converting some 2% longer than it turns out. Played to
        // its last sound, it isn't stuck, it's over: asked for its rest, its last second played
        // twice, after 3 s of silence, before the next song.
        if playsLiveConversion, !isSeeking, currentTime > max(duration - 1.5, 1), !playbackErrorHandled {
            stuckSince = nil
            playbackErrorHandled = true
            handlePlayerDidFinish()
            return
        }
        guard let since = stuckSince, abs(currentTime - stuckAt) < 0.5 else {
            stuckSince = Date(); stuckAt = currentTime; return
        }
        let waited = Date().timeIntervalSince(since)
        updateNowPlayingInfo()  // Held up for a second now: the bar stops with the sound.
        guard playsLiveConversion else {
            // A copy on the phone that stops short: a 1.11 download or cache entry, cut at
            // Navidrome's estimate. It goes, and the rest of the song comes from the server.
            guard waited >= 3, duration - currentTime < max(30, duration * 0.12), !playbackErrorHandled else { return }
            stuckSince = nil
            AppLogger.shared.log("✂️ Local copy of \(song.title) stops at \(Int(currentTime))s/\(Int(duration))s")
            AudioCacheManager.shared.discardCached(songId: song.id)
            #if os(iOS)
            // An imported song has no server copy to replace it with: it stays.
            if DownloadManager.shared.isDownloaded(song.id), !song.isLocal, !isEffectivelyOffline {
                DownloadManager.shared.deleteSong(song.id)
                Task { await DownloadManager.shared.downloadSong(song) }
            }
            #endif
            if !isEffectivelyOffline, playRest(of: song, from: currentTime) { return }
            playbackErrorHandled = true
            if repeatMode == .one { next() } else { handlePlayerDidFinish() }
            return
        }
        // A seek held until the item is ready gets longer: a slow network is not a cut stream.
        if isSeeking && waited < 8 { return }
        let bitRate = AppSettings.shared.effectiveStreamingQuality.bitRate
        if waited >= 3, duration - currentTime < max(30, duration * 0.12), !isEffectivelyOffline,
           resumedAfterBreak[song.id, default: 0] < 3 {
            stuckSince = nil
            resumedAfterBreak[song.id, default: 0] += 1
            if playRest(of: song, from: currentTime) { return }
        }
        if waited >= 3, AudioCacheManager.shared.hasCachedAudio(for: song, bitRate: bitRate),
           resumedAfterBreak[song.id, default: 0] < 2 {
            stuckSince = nil
            resumedAfterBreak[song.id, default: 0] += 1
            resumeAfterBreak(song, at: currentTime)
        } else if waited >= 8, duration - currentTime < 30, !playbackErrorHandled {
            stuckSince = nil
            playbackErrorHandled = true
            AppLogger.shared.log("⚠️ Stream frozen at \(Int(currentTime))s/\(Int(duration))s — treating as end of track")
            if repeatMode == .one { next() } else { handlePlayerDidFinish() }
        }
    }

    /// The song from `time` on, converted by the server from there.
    private func playRest(of song: Song, from time: TimeInterval) -> Bool {
        // Without the estimated length: held to it, this stream too would stop short.
        guard let server = ServerManager.shared.currentServer,
              let url = SubsonicClient.shared.streamURL(
                server: server, id: song.id, maxBitRate: AppSettings.shared.effectiveStreamingQuality.bitRate,
                songSuffix: song.suffix, songContentType: song.contentType),
              url.query?.contains("format=") == true, url.query?.contains("format=raw") == false,
              let rest = URL(string: AudioCacheManager.wholeFile(url).absoluteString + "&timeOffset=\(Int(time))")
        else { return false }
        AppLogger.shared.log("⏩ \(song.title): the rest from \(Int(time))s")
        let item = AudioCacheManager.streamItem(rest)
        streamOffset = TimeInterval(Int(time))
        streamClockUnchecked = true
        isSeeking = false
        pendingSeekTime = nil
        currentTime = time
        observePlayerItem(item, song: song)
        observeBuffer(item, songId: song.id)
        EqualizerManager.shared.attachToPlayerItem(item)
        watchEnd(of: item)
        player?.replaceCurrentItem(with: item)
        applyPitch()
        player?.play()
        return true
    }

    /// How many times a song's broken stream was picked up again, so a song that keeps
    /// breaking ends after two tries instead of looping.
    private var resumedAfterBreak: [String: Int] = [:]

    /// The song again from the server, held on `time` until it is ready and seeks there.
    private func resumeAfterBreak(_ song: Song, at time: TimeInterval) {
        guard let server = ServerManager.shared.currentServer else { return }
        AppLogger.shared.log("🔁 Stream broke at \(Int(time))s of \(song.title): picking it up again")
        let item = makePlayerItem(for: song, server: server, bitRate: AppSettings.shared.effectiveStreamingQuality.bitRate)
        streamOffset = 0
        streamClockUnchecked = false
        isSeeking = true
        pendingSeekTime = time
        currentTime = time
        observePlayerItem(item, song: song)
        observeBuffer(item, songId: song.id)
        EqualizerManager.shared.attachToPlayerItem(item)
        watchEnd(of: item)
        player?.replaceCurrentItem(with: item)
        applyPitch()
        if isPlaying { player?.play() }
    }

    #if os(iOS)
    /// Plays a preview from a freshly signed address, put in its place in the queue too. If
    /// Deezer can't be reached, the old address is tried anyway and fails like any stream.
    private func renewPreview(_ song: Song) {
        let trackId = String(song.id.dropFirst("deezer-".count))
        Task { @MainActor [weak self] in
            let address = await RadarCatalog.previewAddress(trackId: trackId, like: song)
            guard let self, self.currentSong?.id == song.id else { return }
            guard let address else {
                self.startPlayback(song, renewing: false)
                return
            }
            var renewed = song
            renewed.preview = address
            self.queue = self.queue.map { $0.id == song.id ? renewed : $0 }
            self.originalQueue = self.originalQueue.map { $0.id == song.id ? renewed : $0 }
            self.currentSong = renewed
            self.startPlayback(renewed, renewing: false)
        }
    }
    #endif

    // MARK: - Output level

    /// Sets the player's level: the app's own fader, times the song's ReplayGain.
    /// Every place a player is created goes through here, and so does the toggle.
    func applyOutputVolume(for song: Song? = nil) {
        // Casting, the speaker plays: the player here only keeps the time, silently.
        player?.volume = isCasting ? 0 : Float(volume * replayGainFactor(for: song ?? currentSong)) * fadeInLevel
    }

    /// Whether a Google Cast speaker plays instead of this device (`CastLink`).
    var isCasting: Bool {
        #if os(iOS)
        CastLink.shared.isActive
        #else
        false
        #endif
    }

    #if os(iOS)
    /// A transport command made here goes to the speaker too, unless it came from it.
    private func castCommand(_ command: (CastLink) -> Void) {
        let link = CastLink.shared
        if remote == nil, link.isActive, !link.isMirroring { command(link) }
    }
    #endif

    /// ReplayGain as a multiplier of the fader, or 1 when it is off or the song has none.
    ///
    /// Track gain first, album gain as the fallback. Capped at 1, because `AVPlayer.volume`
    /// can only attenuate: loud masters come down to the reference level and quiet ones
    /// stay where they are. That narrows the gap between them rather than closing it —
    /// which is also how most mobile players do it without a DSP of their own.
    private func replayGainFactor(for song: Song?) -> Double {
        guard AppSettings.shared.replayGain,
              let gain = song?.replayGain?.trackGain ?? song?.replayGain?.albumGain
        else { return 1 }
        return min(1, pow(10, gain / 20))
    }

    // MARK: - Scrobbling

    private func resetScrobbleProgress() {
        scrobbleProgress = nil
        hasScrobbledCurrent = false
    }

    /// Scrobbles the current song when its playback position *crosses* the "Scrobble
    /// After" share, while playing.
    ///
    /// Position rather than time: the old timer ran on the wall clock, so a song paused a
    /// few seconds in was scrobbled anyway once the timer ran out. Crossing rather than
    /// being past: a song restored at launch already beyond the threshold was scrobbled in
    /// the session that played it, and must not be counted twice.
    private func scrobbleIfDue() {
        guard isPlaying, duration > 0 else { return }
        let fraction = currentTime / duration
        let previous = scrobbleProgress
        scrobbleProgress = fraction
        if previous == nil, let song = currentSong, !song.isPreview { songStarted?(song) }
        // The first moment of playing: the server learns what's on now.
        if previous == nil, let song = currentSong, !song.isPreview, AppSettings.shared.scrobbleEnabled,
           !isEffectivelyOffline, let server = ServerManager.shared.currentServer {
            Task { try? await SubsonicClient.shared.scrobble(server: server, id: song.id, submission: false) }
        }
        let threshold = AppSettings.shared.scrobbleThreshold
        guard !hasScrobbledCurrent, let previous, previous < threshold, fraction >= threshold,
              let song = currentSong, !song.isPreview else { return }
        hasScrobbledCurrent = true
        askForReviewIfDue()
        guard AppSettings.shared.scrobbleEnabled,
              let server = ServerManager.shared.currentServer else { return }
        let playedAt = Date()
        Task {
            do {
                try await SubsonicClient.shared.scrobble(server: server, id: song.id)
            } catch {
                // Offline or failed — queued with its moment, and sent once the server is back.
                ScrobbleQueue.shared.enqueue(songId: song.id, at: playedAt)
            }
        }
    }

    /// Counts the songs listened to past the scrobble point, for the rating prompt and the
    /// Ko-fi card that follow (iOS itself caps the rating prompt at three times a year).
    private func askForReviewIfDue() {
        #if os(iOS)
        let defaults = UserDefaults.standard
        defaults.set(defaults.integer(forKey: "reviewPromptPlays") + 1, forKey: "reviewPromptPlays")
        Task { @MainActor in self.requestReviewIfDue() }
        #elseif os(macOS)
        // The Mac app lives on GitHub, not the App Store, so it asks for a star and points
        // to Ko-fi instead, with the same once-per-version rule, after ten songs.
        let defaults = UserDefaults.standard
        let plays = defaults.integer(forKey: "reviewPromptPlays") + 1
        defaults.set(plays, forKey: "reviewPromptPlays")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        guard plays >= 10, defaults.string(forKey: "reviewPromptVersion") != version,
              ServerManager.shared.currentServer?.url.contains("demo.navidrome.org") == false
        else { return }
        defaults.set(version, forKey: "reviewPromptVersion")
        Task { @MainActor in MacSupportPrompt.show() }
        #endif
    }

    /// The Ko-fi card when it is due, never on the demo server, and only while the app is on
    /// screen. Most listening happens in the background, so ContentView also calls this
    /// when the app comes back to the front. The rating prompt no longer comes from here:
    /// see `askForRatingAtGoodMoment`.
    @MainActor func requestReviewIfDue() {
        #if os(iOS)
        guard ServerManager.shared.currentServer?.url.contains("demo.navidrome.org") != true,
              UIApplication.shared.connectedScenes.contains(where: { $0.activationState == .foregroundActive })
        else { return }
        // A song heard through with the app open is a good moment too: most listeners
        // never tap the heart, so waiting for it asked almost no one.
        AudioPlayer.askForRatingAtGoodMoment()
        // The card is a sheet of the main screen, which cannot show one over Now Playing.
        guard !isShowingNowPlaying else { return }
        SupportPrompt.shared.showIfDue()
        #endif
    }

    func play() {
        if let remote { remote(.play); return }
        #if os(iOS)
        castCommand { $0.setPlaying(true) }
        #endif
        AppLogger.shared.log("▶️ play()")
        startStuckWatch()
        // It couldn't load while paused and still isn't on this device: said, and the next
        // song that is plays, as when its row is tapped.
        if playerNeedsRebuild, let song = currentSong, isUnavailable(song) { startPlayback(song); return }
        // If the session refuses us, say so instead of flipping the button to "playing"
        // over silence. A play that cannot happen is not a play.
        guard activateAudioSession() else {
            isPlaying = false
            publishPlaybackState()
            return
        }
        rebuildPlayerIfInterrupted()
        player?.play(); isPlaying = true; publishPlaybackState(); updateLiveActivity()
        confirmPlaybackStarted()
    }

    /// Builds a fresh player, at the same position, for the first play after an interruption.
    ///
    /// A call can leave the player unable to play in ways it does not report: paused and
    /// refusing, waiting for ever, or running in silence. Only the first of those can be
    /// seen from outside, and what cured all three was relaunching the app — that is, a
    /// new player. So the one an interruption leaves behind is never played again.
    private func rebuildPlayerIfInterrupted() {
        guard playerNeedsRebuild, let song = currentSong else { return }
        playerNeedsRebuild = false
        AppLogger.shared.log("🔁 First play after an interruption — fresh player at \(Int(currentTime))s")
        // Still pending when the song never loaded: its clock may read 0 by now.
        let resume = pendingSeekTime ?? currentTime
        preparePlayback(song)
        if resume > 1 { pendingSeekTime = resume }
    }

    /// Checks shortly after a play that sound is actually coming out, and rebuilds the
    /// item if it is not.
    ///
    /// Reclaiming the session is necessary but not sufficient: an interruption can leave
    /// the *item* dead too. The session comes back, `play()` returns without complaint,
    /// and the player simply sits at paused — which is why changing track appeared to fix
    /// it, since that is the one action that builds a fresh item. This does that itself,
    /// at the same position, rather than leaving the user to discover the workaround.
    private func confirmPlaybackStarted() {
        #if os(iOS)
        playbackWatchdog?.cancel()
        guard let song = currentSong else { return }
        playbackWatchdog = Task { @MainActor [weak self] in
            // Long enough that a slow start is not mistaken for a dead one; short enough
            // that the user has not yet reached for the button a second time.
            try? await Task.sleep(for: .milliseconds(700))
            guard let self, !Task.isCancelled,
                  self.isPlaying, self.currentSong?.id == song.id, self.startsWhenReady == nil else { return }
            // `paused` is the telling state. A player that is merely buffering reports
            // `waitingToPlayAtSpecifiedRate`, so this cannot mistake a slow network for a
            // dead item.
            let refused = self.player?.timeControlStatus == .paused
                || self.player?.currentItem?.status == .failed
            guard refused else { return }
            AppLogger.shared.log("⚠️ Playback never started — rebuilding the item at \(Int(self.currentTime))s")
            let resume = self.currentTime
            self.preparePlayback(song)
            if resume > 1 { self.pendingSeekTime = resume }
            _ = self.activateAudioSession()
            self.player?.play()
            self.isPlaying = true
        }
        #endif
    }

    /// Claims the audio session before playing.
    ///
    /// Anything that interrupts us — a call, a voice message in another app — leaves our
    /// session deactivated, and the system does not hand it back. `AVPlayer.play()` on a
    /// dead session fails silently, so playback would stop while `isPlaying` went on
    /// saying otherwise: the button read "playing", nothing came out, and every later tap
    /// did the same. Reclaiming here is idempotent and costs nothing when we already hold
    /// it, and it means no missed notification can strand playback for the whole session.
    @discardableResult
    private func activateAudioSession() -> Bool {
        #if os(iOS) || os(tvOS)
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            return true
        } catch {
            AppLogger.shared.log("❌ Could not claim the audio session: \(error.localizedDescription)")
        }
        // Once more from scratch: a session a call walked over sometimes only comes back
        // after its category is stated again.
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
            try AVAudioSession.sharedInstance().setActive(true)
            return true
        } catch {
            AppLogger.shared.log("❌ Still refused after restating the category: \(error.localizedDescription)")
            return false
        }
        #else
        return true
        #endif
    }
    func pause() {
        if let remote { remote(.pause); return }
        #if os(iOS)
        castCommand { $0.setPlaying(false) }
        #endif
        AppLogger.shared.log("⏸ pause()")
        playbackWatchdog?.cancel()
        interruptionRecovery?.cancel()
        interruptedWhilePlayingAt = nil
        endCrossfade()
        player?.pause(); isPlaying = false; publishPlaybackState(); updateLiveActivity()
        updateNowPlayingInfo()  // Paused before any sound, no clock has ticked to say so.
        // A pause is where a listener switches devices (#33): the other Aura picks the
        // queue up at this position on opening, without waiting for this one to close.
        saveQueueOnServer()
    }

    /// Tells the system whether we are playing.
    ///
    /// macOS will not treat an app as the Now Playing app at all until it publishes one, so
    /// without this the media keys, the Touch Bar and Control Centre go on addressing
    /// whatever was there before it. iOS can infer the state from the playback rate and so
    /// never strictly needed it — but the rate is ambiguous while paused with the session
    /// deactivated, which is exactly when Siri is asked to resume. Stated on both.
    func publishPlaybackState() {
        // A remote plays nothing here: saying it does makes the system pull the AirPods over
        // to this device, away from the one actually playing.
        let center = MPNowPlayingInfoCenter.default()
        center.playbackState = isPlaying && remote == nil ? .playing : .paused
        if var info = center.nowPlayingInfo {
            info[MPNowPlayingInfoPropertyPlaybackRate] = heardRate
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
            center.nowPlayingInfo = info
        }
    }

    /// Playback ended by itself: the queue is over, or its songs won't play. The clock no
    /// longer ticks, so nothing else would say so, and the Lock Screen and the car went on
    /// showing a song in progress.
    private func stoppedPlaying() {
        isPlaying = false
        publishPlaybackState()
        updateNowPlayingInfo()
    }

    /// How fast the song moves for the Lock Screen and the car. Waiting for the network, it
    /// stands still: a rate of 1 let the car's bar run on without the sound, then jump back.
    private var heardRate: Double {
        let heldUp = stuckSince != nil && player?.timeControlStatus != .playing
        return isPlaying && remote == nil && !heldUp ? Double(playRate) : 0
    }

    /// Whether sound is actually coming out within a few seconds. `isPlaying` only says a
    /// play was asked for, so Siri was told "now playing" over silence.
    @MainActor func soundStarted(within seconds: Double = 6) async -> Bool {
        if remote != nil { return true }
        for _ in 0..<Int(seconds * 4) {
            if player?.timeControlStatus == .playing { return true }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return false
    }

    func togglePlayPause() { if let remote { remote(.playPause); return }; if isPlaying { pause() } else { play() } }

    /// The next songs to fetch, as many as Settings asks for: the user queue first, then the
    /// main queue.
    private var songsAhead: [Song] {
        // Read ten times a second: never a copy of a queue of thousands.
        let count = AppSettings.shared.songsLoadedAhead
        var ahead = Array(userQueue.lazy.filter { !$0.isPreview }.prefix(count))
        ahead += queue.dropFirst(queueIndex + 1).lazy.filter { !$0.isPreview }.prefix(count - ahead.count)
        if ahead.isEmpty, count > 0, goesRound, let first = queue.first, !first.isPreview { ahead = [first] }
        return Self.fitting(ahead, cacheMB: AppSettings.shared.cacheMaxSize,
                            bitRate: AppSettings.shared.effectiveStreamingQuality.bitRate)
    }

    /// As many of these as half the cache holds, two at least: long lossless songs in a small
    /// one pushed out the very next to play.
    static func fitting(_ songs: [Song], cacheMB: Int, bitRate: Int?) -> [Song] {
        var room = cacheMB * 500_000
        return songs.enumerated().prefix { index, song in
            // kbps to bytes a second; the file as it is when nothing converts it.
            room -= bitRate.map { $0 * 125 * (song.duration ?? 240) } ?? song.size ?? 30_000_000
            return index < 2 || room >= 0
        }.map(\.element)
    }

    /// Begin caching the next track in queue when the current song is near completion
    private func prefetchNextTrack() {
        let songs = songsAhead
        AudioCacheManager.shared.keepCopies(of: ((currentSong.map { [$0] } ?? []) + songs).map(\.id))
        if let next = songs.first { fetchLyricsAhead(for: next) }
        guard let server = ServerManager.shared.currentServer else { return }
        let bitRate = AppSettings.shared.effectiveStreamingQuality.bitRate
        // The song playing last: the player has it already.
        for song in songs + [currentSong].compactMap({ $0 }) where !song.isPreview {
            AudioCacheManager.shared.prefetch(songId: song.id, server: server, bitRate: bitRate, songSuffix: song.suffix, songContentType: song.contentType)
        }
    }

    /// A song that isn't on the album Now Playing names was added after it — by autoplay,
    /// whatever the queue's bookkeeping says. It stops showing, and leading back to, an
    /// album it isn't on.
    private func leaveSourceIfForeign(_ song: Song) {
        if leaveReleaseIfForeign(song) { return }
        guard case .album(let id, _) = playbackSource, let albumId = song.albumId, albumId != id else { return }
        enterAutoplay()
    }

    /// Played from a release's page, the queue runs on into the radar's others: past the
    /// release it is the radar playing, and the first one's name stayed over all of them.
    private func leaveReleaseIfForeign(_ song: Song) -> Bool {
        let release: String
        switch playbackSource {
        case .mix(id: "radar", let name): release = name
        case .album(let id, let name) where song.albumId != id: release = name
        default: return false
        }
        guard Thread.isMainThread,
              MainActor.assumeIsolated({ RadarService.shared.lists(song, outside: release) }) else { return false }
        playbackSource = .mix(id: "radar", name: String(localized: "Radar"))
        return true
    }

    /// A station with no other station around it and nothing put up next: nowhere to skip
    /// to, and nothing to grow a queue of random songs from. The skip buttons are dimmed.
    var stationPlaysAlone: Bool { currentSong?.isStation == true && queue.count <= 1 && userQueue.isEmpty }

    /// A station, played with the server's others around it, so skipping goes from station to
    /// station — as a song played from a list has the list around it.
    func playStation(_ station: InternetRadioStation, from stations: [InternetRadioStation]) {
        let songs = stations.filter { URL(string: $0.streamUrl) != nil }.map(\.song)
        guard let index = songs.firstIndex(where: { $0.id == station.song.id }) else { return }
        playSong(songs[index], fromQueue: songs, startIndex: index)
    }

    func next() {
        if let remote { remote(.next); return }
        if stationPlaysAlone { AppLogger.shared.log("⏭ next() ignored: a station plays alone"); return }
        if isNonstop, currentTime < 30, let artist = currentSong?.artist {
            nonstopSkips[artist, default: 0] += 1
        }
        AppLogger.shared.log("⏭ next() request | queueCount: \(queue.count) | queueIdx: \(queueIndex) | current: \(currentSong?.title ?? "nil")")

        // Play from user queue first (songs added via "Add to Queue" / "Play Next")
        if !userQueue.isEmpty {
            playQueued(at: 0)
            return
        }

        // Restore original source when userQueue is exhausted
        if let saved = savedPlaybackSource {
            playbackSource = saved
            savedPlaybackSource = nil
        }

        guard !queue.isEmpty else { return }

        // The last song, and nothing is to follow it.
        if !Self.autoplays, queueIndex >= queue.count - 1, repeatMode != .all, !isRadioMode {
            AppLogger.shared.log("⏭ next() at the end of the queue: autoplay is off, stopping")
            stopAtEnd()
            return
        }

        // If we only have the current song, avoid replaying it in a loop while
        // random queue fill is still in flight.
        if queue.count == 1, let only = queue.first, only.id == currentSong?.id {
            AppLogger.shared.log("⏭ next() ignored: queue has only current song; waiting for random fill")
            Task { await fillQueueWithRandomSongs(around: only) }
            return
        }

        // At the end only repeat-all goes round: after a cleared queue, wrapping replayed the
        // songs already heard, from nowhere the queue showed. Autoplay is lined up instead.
        if queueIndex >= queue.count - 1, !goesRound, !isRadioMode, let current = currentSong {
            AppLogger.shared.log("⏭ next() at the end of the queue: lining up autoplay")
            lineUpAutoplay(current, afterClear: true)
            // Online the songs come a moment later: Next plays the first of them then.
            if queueIndex >= queue.count - 1 { advanceWhenLinedUp = true; return }
        }
        moveInQueue(to: (queueIndex + 1) % queue.count)
    }

    /// A song tapped in the queue: the queue stays as it is and moves to it. Played as a new
    /// queue it lost the songs added by hand and the line where autoplay begins, so autoplay's
    /// songs mixed into the album (#87).
    func playFromQueue(at index: Int) {
        guard queue.indices.contains(index) else { return }
        if remote != nil {
            playSong(queue[index], fromQueue: queue, startIndex: index, source: playbackSource)
            return
        }
        if let saved = savedPlaybackSource {
            playbackSource = saved
            savedPlaybackSource = nil
        }
        moveInQueue(to: index)
    }

    /// A song added by hand, played now: it leaves the list, the others stay in it.
    func playQueued(at index: Int) {
        guard userQueue.indices.contains(index) else { return }
        let song = userQueue.remove(at: index)
        if remote != nil {
            playSong(song, fromQueue: queue, startIndex: queueIndex, source: .queue)
            return
        }
        songChangeDirection = 1
        AppLogger.shared.log("⏭ → userQueue: \(song.title)")
        // Save original source before switching to queue display
        if savedPlaybackSource == nil { savedPlaybackSource = playbackSource }
        playbackSource = .queue
        currentSong = song
        startPlayback(song)
        saveLastPlayback()
    }

    /// One of `upNextSongs`, tapped on Home.
    func playUpNext(_ song: Song) {
        if let index = userQueue.firstIndex(where: { $0.id == song.id }) {
            playQueued(at: index)
        } else if let index = queue.indices.first(where: { $0 > queueIndex && queue[$0].id == song.id }) {
            playFromQueue(at: index)
        }
    }

    private func moveInQueue(to index: Int) {
        queueIndex = index
        songChangeDirection = 1
        if repeatMode == .all { applyRepeatMode() }
        if let from = autoplayFromIndex, index >= from { enterAutoplay() }
        leaveSourceIfForeign(queue[index])
        AppLogger.shared.log("⏭ → idx \(index): \(queue[index].title)")
        currentSong = queue[index]
        startPlayback(queue[index])
        saveLastPlayback()
    }

    /// Back a song — or, as the previous button does, to the start of this one once it's
    /// a few seconds in. A swipe across the cover always means the song before.
    func previous(restartsFirst: Bool = true) {
        if let remote { remote(.previous); return }
        if stationPlaysAlone { AppLogger.shared.log("⏮ previous() ignored: a station plays alone"); return }
        // A live station has no start to go back to: back is the station before.
        if restartsFirst, currentTime > 3, currentSong?.isStation != true {
            AppLogger.shared.log("⏮ previous() → restart"); seek(to: 0); return
        }
        guard !queue.isEmpty else { return }
        // The song really heard before this one comes first, wherever it was played from.
        let back = Self.heardBefore(currentSong?.id, in: heard) { song in
            failedSongIds.contains(song.id) || (isEffectivelyOffline && !isPlayableOffline(song))
                || (song.isStation && !queue.contains { $0.id == song.id })
        }
        if let back {
            heard = back.rest
            goBack(to: placeForReturn(of: back.song))
            return
        }
        // Wrap to the end, mirroring next(). Forward already loops via `% queue.count`;
        // going back from the first track dead-ended on a restart instead, so an album that
        // had just wrapped from its last track to its first could not be stepped back into.
        var targetIndex = queueIndex > 0 ? queueIndex - 1 : queue.count - 1
        // Over the songs that already failed, back to the one before them.
        while targetIndex > 0, failedSongIds.contains(queue[targetIndex].id) { targetIndex -= 1 }
        // Offline: walk further back past songs that can't play locally, so
        // "previous" never jumps forward via the startPlayback skip guard.
        if isEffectivelyOffline {
            while targetIndex >= 0 && !isPlayableOffline(queue[targetIndex]) {
                targetIndex -= 1
            }
            guard targetIndex >= 0 else {
                AppLogger.shared.log("⏮ previous(): no offline-playable song before current → restart")
                ToastManager.shared.show(String(localized: "Not available offline"), icon: "wifi.slash")
                seek(to: 0)
                return
            }
        }
        goBack(to: targetIndex)
    }

    /// The song heard before `current`, and the ones before it. Nil when none can play.
    static func heardBefore(_ current: String?, in heard: [Song],
                            skipping: (Song) -> Bool) -> (song: Song, rest: [Song])? {
        guard let index = heard.lastIndex(where: { $0.id != current && !skipping($0) }) else { return nil }
        return (heard[index], Array(heard[..<index]))
    }

    /// Where a song heard before sits behind the current one. Further on doesn't count: Next
    /// would go on from there and never come back to the song just left.
    static func place(of id: String, in queue: [Song], at index: Int) -> Int? {
        queue.prefix(index + 1).lastIndex { $0.id == id }
    }

    /// Its place in the queue, made just before the current song when it has none: Next then
    /// comes back to where the user was.
    private func placeForReturn(of song: Song) -> Int {
        // A song added by hand plays beside the queue: Next has to find it again too.
        let byHand = currentSong.flatMap { now in
            savedPlaybackSource != nil && queue[queueIndex].id != now.id ? now : nil
        }
        if let byHand { userQueue.insert(byHand, at: 0) }
        if let index = Self.place(of: song.id, in: queue, at: queueIndex) {
            if let saved = savedPlaybackSource { playbackSource = saved }
            savedPlaybackSource = nil
            return index
        }
        if savedPlaybackSource == nil { savedPlaybackSource = playbackSource }
        playbackSource = .queue
        // Autoplay had it lined up for later: heard now, it isn't played a second time.
        if let start = autoplayFromIndex,
           let later = queue.indices.first(where: { $0 >= max(start, queueIndex + 1) && queue[$0].id == song.id }) {
            queue.remove(at: later)
            if let twin = originalQueue.lastIndex(where: { $0.id == song.id }) { originalQueue.remove(at: twin) }
        }
        let index = byHand == nil ? queueIndex : queueIndex + 1
        originalQueue.insert(song, at: originalQueue.firstIndex { $0.id == queue[queueIndex].id } ?? 0)
        queue.insert(song, at: index)
        if let start = autoplayFromIndex, index <= start { autoplayFromIndex = start + 1 }
        return index
    }

    private func goBack(to index: Int) {
        queueIndex = index
        // Set only here — past every early return that restarts instead of moving,
        // so a no-op "previous" can't leave the next real change pointing backwards.
        songChangeDirection = -1
        leaveSourceIfForeign(queue[queueIndex])
        AppLogger.shared.log("⏮ previous() → idx \(queueIndex): \(queue[queueIndex].title)")
        currentSong = queue[queueIndex]
        startPlayback(queue[queueIndex])
        saveLastPlayback()
    }

    func skip(by seconds: TimeInterval) {
        seek(to: max(0, min(duration, currentTime + seconds)))
    }

    func seek(to time: TimeInterval) {
        if let remote { remote(.seek(time)); return }
        #if os(iOS)
        castCommand { $0.seek(to: time) }
        #endif
        guard let player = player else { return }
        endCrossfade()
        // Every seek gets an id, so a completion belonging to a superseded one can be
        // recognised and ignored.
        seekGeneration &+= 1
        seekCount &+= 1
        let generation = seekGeneration
        pendingSeekTime = nil
        // Still loading: AVPlayer drops a seek made now, and the song began at 0:00 instead.
        // Kept for the moment it is ready.
        let isLoading = player.currentItem?.status == .unknown
        if !isLoading, reopen(at: time) { return }
        isSeeking = true
        currentTime = time
        updateNowPlayingInfo()
        if isLoading {
            pendingSeekTime = time
            return
        }
        let target = CMTime(seconds: time - streamOffset, preferredTimescale: 600)
        let tolerance = CMTime(seconds: 0.1, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, generation == self.seekGeneration else { return }
                self.isSeeking = false
            }
        }
    }

    /// Asks again for a stream the server converts as it sends, from `time`, when that part of
    /// it hasn't arrived yet. False when the item can seek there itself.
    ///
    /// Such a stream states no length and answers no byte range, so the player can't seek
    /// past what it has brought: it stayed where it was and the bar jumped back to it. Asked
    /// to start converting at the moment wanted, the server plays from there after a moment's
    /// loading, the bar staying on it meanwhile. A song the phone holds whole by now — the
    /// cache fills alongside — reopens from there instead, where any seek works.
    private func reopen(at time: TimeInterval) -> Bool {
        guard playsLiveConversion, !hasLoaded(time), let song = currentSong,
              let server = ServerManager.shared.currentServer else { return false }
        let bitRate = AppSettings.shared.effectiveStreamingQuality.bitRate
        let offset = Int(max(0, time))
        let item: AVPlayerItem
        if let stream = AudioCacheManager.shared.streamItem(
            songId: song.id, server: server, bitRate: bitRate, songSuffix: song.suffix,
            songContentType: song.contentType, from: offset) {
            item = stream
            streamOffset = TimeInterval(offset)
            streamClockUnchecked = true
            isSeeking = false
        } else {
            item = makePlayerItem(for: song, server: server, bitRate: bitRate)
            streamOffset = 0
            streamClockUnchecked = false
            // Held on the moment wanted until the item is ready and seeks there.
            isSeeking = true
            pendingSeekTime = time
        }
        AppLogger.shared.log("⏩ Reopening \(song.title) at \(offset)s: not loaded yet")
        currentTime = time
        updateNowPlayingInfo()
        observePlayerItem(item, song: song)
        observeBuffer(item, songId: song.id)
        EqualizerManager.shared.attachToPlayerItem(item)
        watchEnd(of: item)
        player?.replaceCurrentItem(with: item)
        applyPitch()
        if isPlaying { player?.play() }
        return true
    }

    /// Whether the item plays a stream the server converts as it sends. Downloads play from
    /// files and the cache through its own scheme, and a stream of the file itself ("raw",
    /// or no format for a lossy file) answers byte ranges: all of those seek anywhere.
    private var playsLiveConversion: Bool {
        guard let url = (player?.currentItem?.asset as? AVURLAsset)?.url,
              url.scheme == "http" || url.scheme == "https", url.path.hasSuffix("/rest/stream"),
              let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        else { return false }
        return query.contains { $0.name == "format" && $0.value != "raw" }
    }

    /// Whether the item has already brought the part of the song at `time`.
    private func hasLoaded(_ time: TimeInterval) -> Bool {
        guard let item = player?.currentItem else { return false }
        let local = time - streamOffset
        guard local >= 0 else { return false }
        return item.loadedTimeRanges.contains { value in
            let range = value.timeRangeValue
            return local >= range.start.seconds && local <= range.end.seconds
        }
    }

    /// Follows `item`'s end and failures, and no earlier item's.
    private func watchEnd(of item: AVPlayerItem) {
        let center = NotificationCenter.default
        center.removeObserver(self, name: .AVPlayerItemDidPlayToEndTime, object: nil)
        center.removeObserver(self, name: .AVPlayerItemFailedToPlayToEndTime, object: nil)
        center.removeObserver(self, name: .AVPlayerItemNewErrorLogEntry, object: nil)
        center.removeObserver(self, name: .AVPlayerItemPlaybackStalled, object: nil)
        center.addObserver(self, selector: #selector(playerItemStalled),
                           name: .AVPlayerItemPlaybackStalled, object: item)
        center.addObserver(self, selector: #selector(playerDidFinish),
                           name: .AVPlayerItemDidPlayToEndTime, object: item)
        center.addObserver(self, selector: #selector(playerItemFailedToPlayToEnd(_:)),
                           name: .AVPlayerItemFailedToPlayToEndTime, object: item)
        center.addObserver(self, selector: #selector(playerItemNewErrorLogEntry(_:)),
                           name: .AVPlayerItemNewErrorLogEntry, object: item)
    }

    func toggleShuffle() {
        if let remote { remote(.shuffle); return }
        isShuffled.toggle()
        AppLogger.shared.log("🔀 shuffle: \(isShuffled)")
        if isShuffled {
            shuffleQueue(keepPlayed: true)
        } else {
            // Restore natural order. If the current song exists in the saved
            // original order, resume from its position; otherwise (e.g. a
            // radio-evolved queue whose current track isn't in originalQueue)
            // keep it playing at the front so unshuffled "next" stays deterministic.
            guard let current = currentSong, !originalQueue.isEmpty else { return }
            if let idx = originalQueue.firstIndex(where: { $0.id == current.id }) {
                queue = originalQueue
                queueIndex = idx
            } else {
                queue = [current] + originalQueue.filter { $0.id != current.id }
                queueIndex = 0
                autoplayFromIndex = autoplayFromIndex.map { $0 + 1 }
            }
        }
    }

    /// What autoplay added stays behind the album or playlist it follows: drawn together, its
    /// songs came up before the album's own.
    static func shuffled(_ queue: [Song], played: [Song], current: Song, autoplayFrom: Int?) -> (queue: [Song], autoplayFrom: Int) {
        let from = min(autoplayFrom ?? queue.count, queue.count)
        let heard = Set(played.map(\.id)).union([current.id])
        let own = queue[..<from].filter { !heard.contains($0.id) }.shuffled()
        let added = queue[from...].filter { !heard.contains($0.id) }.shuffled()
        let front = played + [current] + own
        return (front + added, played.count >= from ? from : front.count)
    }

    /// Where autoplay's part begins once songs have been dragged to `destination`: one dragged
    /// across the line changes sides.
    static func autoplayStart(_ from: Int, moving source: IndexSet, to destination: Int) -> Int {
        if destination > from { return from - source.count(in: 0..<from) }
        if destination < from { return from + source.count(in: from...) }
        return from
    }

    /// Shuffles what is still to come. Turned on mid-album (`keepPlayed`), the songs already
    /// heard stay behind the current one: they used to go back into the draw and came round
    /// again before songs not yet played.
    private func shuffleQueue(keepPlayed: Bool = false) {
        guard let current = currentSong else { return }
        let played = keepPlayed && queue.indices.contains(queueIndex) && queue[queueIndex].id == current.id
            ? Array(queue.prefix(queueIndex)) : []
        let drawn = Self.shuffled(queue, played: played, current: current, autoplayFrom: autoplayFromIndex)
        queue = drawn.queue
        if autoplayFromIndex != nil { autoplayFromIndex = drawn.autoplayFrom }
        queueIndex = played.count
        // Also shuffle the user queue (songs added via "Add to Queue")
        if !userQueue.isEmpty {
            userQueue.shuffle()
        }
    }

    func cycleRepeat() {
        if let remote { remote(.cycleRepeat); return }
        repeatMode = repeatMode.next
        applyRepeatMode()
        AppLogger.shared.log("🔁 repeat: \(repeatMode)")
        saveLastPlayback()
    }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return currentTime / duration
    }

    var hasQueue: Bool { !queue.isEmpty && currentSong != nil }

    var upNextSongs: [Song] {
        var result = Array(userQueue.prefix(10))
        // The next few only: copying the rest of a 22 000-song queue to keep ten was felt.
        if result.count < 10, queueIndex + 1 < queue.count {
            result += queue[(queueIndex + 1)...].prefix(10 - result.count)
        }
        return result
    }

    // MARK: - Queue Management

    func playNext(_ song: Song) {
        AppLogger.shared.log("➕ playNext: \(song.title)")
        userQueue.insert(song, at: 0)
        ToastManager.shared.show(String(localized: "Playing Next"), icon: "text.insert", title: song.title,
                                 coverArt: song.coverArt ?? song.albumId)
    }

    /// A whole album or playlist, in order, ahead of the rest of the queue.
    func playNext(_ songs: [Song], name: String) {
        guard !songs.isEmpty else { return }
        AppLogger.shared.log("➕ playNext: \(songs.count) songs")
        userQueue.insert(contentsOf: songs, at: 0)
        ToastManager.shared.show(String(localized: "Playing Next"), icon: "text.insert", title: name,
                                 coverArt: songs[0].coverArt ?? songs[0].albumId)
    }

    func addToQueue(_ song: Song) {
        AppLogger.shared.log("➕ addToQueue: \(song.title)")
        userQueue.append(song)
        ToastManager.shared.show(String(localized: "Added to Queue"), icon: "text.append", title: song.title,
                                 coverArt: song.coverArt ?? song.albumId)
    }

    func addToQueue(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        AppLogger.shared.log("➕ addToQueue: \(songs.count) songs")
        userQueue.append(contentsOf: songs)
        ToastManager.shared.show(String(localized: "Added \(songs.count) songs to queue"), icon: "text.append")
    }

    func removeFromQueue(at index: Int) {
        if let remote { remote(.removeFromQueue(index)); return }
        guard index >= 0 && index < queue.count else { return }
        AppLogger.shared.log("➖ removeFromQueue idx \(index): \(queue[index].title)")
        if let from = autoplayFromIndex, index < from { autoplayFromIndex = from - 1 }
        // Gone from the order shuffle goes back to as well: turning it off brought it back.
        let removed = queue[index].id
        if let index = originalQueue.firstIndex(where: { $0.id == removed }) { originalQueue.remove(at: index) }
        if index < queueIndex {
            queueIndex -= 1
        } else if index == queueIndex {
            // removing current song, skip to next
            queue.remove(at: index)
            if !queue.isEmpty {
                queueIndex = min(queueIndex, queue.count - 1)
                currentSong = queue[queueIndex]
                startPlayback(queue[queueIndex])
            } else {
                currentSong = nil
                isPlaying = false
            }
            saveLastPlayback()
            return
        }
        queue.remove(at: index)
        saveLastPlayback()
    }

    /// The three parts of Playing Next: what was put up next by hand, what's left of the
    /// source, and what autoplay added.
    enum QueuePart { case queued, source, autoplay }

    /// Where a row dropped at `position` of Playing Next lands, its first two parts showing
    /// `queued` and `source` rows and autoplay's heading standing after them. Above the heading
    /// a song joins the source's, so one of autoplay's can be brought up to play next.
    static func queueDrop(at position: Int, queued: Int, source: Int, byHand: Bool) -> (part: QueuePart, offset: Int) {
        if position < queued || (position == queued && byHand) { return (.queued, position) }
        if position <= queued + source { return (.source, position - queued) }
        return (.autoplay, position - queued - source - 1)
    }

    /// Moves a song of Playing Next to a place in any of its parts. `index`: in `userQueue` for
    /// a song queued by hand, in `queue` for the others.
    func moveUpcoming(_ part: QueuePart, at index: Int, to drop: (part: QueuePart, offset: Int)) {
        guard (part == .queued ? userQueue : queue).indices.contains(index) else { return }
        if part == .queued, drop.part == .queued {
            userQueue.move(fromOffsets: [index], toOffset: min(drop.offset, userQueue.count))
            saveLastPlayback()
            return
        }
        let boundary = max(queueIndex + 1, autoplayFromIndex ?? queue.count)
        let destination = min((drop.part == .autoplay ? boundary : queueIndex + 1) + drop.offset, queue.count)
        if part == .queued {
            let song = userQueue.remove(at: index)
            queue.insert(song, at: destination)
            originalQueue.append(song)
        } else if drop.part == .queued {
            let song = queue.remove(at: index)
            if let index = originalQueue.firstIndex(where: { $0.id == song.id }) { originalQueue.remove(at: index) }
            userQueue.insert(song, at: min(drop.offset, userQueue.count))
        } else {
            queue.move(fromOffsets: [index], toOffset: destination)
        }
        // The line between the source and autoplay follows a song that crossed it.
        if autoplayFromIndex != nil {
            autoplayFromIndex = boundary + (drop.part == .source ? 1 : 0) - (part == .source ? 1 : 0)
        }
        saveLastPlayback()
    }

    func moveInQueue(from source: IndexSet, to destination: Int) {
        queue.move(fromOffsets: source, toOffset: destination)
        autoplayFromIndex = autoplayFromIndex.map { Self.autoplayStart($0, moving: source, to: destination) }
        // Update queueIndex to track current song
        if let current = currentSong,
           let newIdx = queue.firstIndex(where: { $0.id == current.id }) {
            queueIndex = newIdx
        }
        saveLastPlayback()
    }

    func clearUpNext() {
        guard queueIndex < queue.count else { return }
        AppLogger.shared.log("🗑 clearUpNext: removing \(userQueue.count) user-queued + \(queue.count - queueIndex - 1) auto songs")
        userQueue = []
        queue = Array(queue.prefix(queueIndex + 1))
        autoplayFromIndex = nil
        saveLastPlayback()
        // As in the system's music app, autoplay goes on behind a cleared queue.
        if let song = currentSong { lineUpAutoplay(song, afterClear: true) }
    }

    /// Shuffle the upcoming songs in the queue, returning the old queue for undo
    func shuffleUpNext() -> [Song]? {
        guard queueIndex + 1 < queue.count else { return nil }
        let oldQueue = queue
        // Each part on its own: the album's songs stay ahead of the ones autoplay added.
        let next = queueIndex + 1
        let split = min(max(next, autoplayFromIndex ?? queue.count), queue.count)
        let upcoming = queue[next..<split].shuffled() + queue[split...].shuffled()
        queue = Array(queue.prefix(queueIndex + 1)) + upcoming
        AppLogger.shared.log("🔀 shuffleUpNext: reshuffled \(upcoming.count) upcoming songs")
        return oldQueue
    }

    /// Restore queue from a previous snapshot (for undo)
    func restoreQueue(_ savedQueue: [Song]) {
        queue = savedQueue
        if let current = currentSong,
           let idx = queue.firstIndex(where: { $0.id == current.id }) {
            queueIndex = idx
        }
    }

    // MARK: - Rating prompt

    /// Asks for a rating right after something went well (a song favourited, a Wrapped
    /// watched to the end), after 20 songs, at most every 120 days. It used to fire once per
    /// version when the app came to the front: with a release every few days iOS's own cap
    /// of three a year swallowed it, and a random moment rarely gets a rating anyway.
    @MainActor static func askForRatingAtGoodMoment() {
        #if os(iOS) && APPSTORE_BUILD
        let defaults = UserDefaults.standard
        let last = defaults.double(forKey: "reviewPromptDate")
        // Ten songs in, then every two months at most; iOS itself shows it three times a year.
        guard defaults.integer(forKey: "reviewPromptPlays") >= 10,
              Date().timeIntervalSince1970 - last > 60 * 86_400,
              !SupportPrompt.shared.askedThisLaunch,
              ServerManager.shared.currentServer?.url.contains("demo.navidrome.org") != true,
              let scene = UIApplication.shared.connectedScenes
                .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene
        else { return }
        defaults.set(Date().timeIntervalSince1970, forKey: "reviewPromptDate")
        SupportPrompt.shared.askedThisLaunch = true
        // A beat after the moment itself, so the heart or the last slide is seen first.
        Task { try? await Task.sleep(for: .seconds(1.5)); AppStore.requestReview(in: scene) }
        #endif
    }

    // MARK: - Favorite Toggle

    func toggleFavorite() {
        guard var song = currentSong, !song.isPreview,
              let server = ServerManager.shared.currentServer else { return }
        // Shown at once: a like the server can't take now is kept and sent later (`StarQueue`),
        // so there is nothing to wait for. The heart used to pulse until the server answered,
        // half a minute with no connection.
        let liked = !song.isStarred
        song.starred = liked ? ISO8601DateFormatter().string(from: Date()) : nil
        currentSong = song
        if let idx = queue.firstIndex(where: { $0.id == song.id }) { queue[idx] = song }
        if let idx = originalQueue.firstIndex(where: { $0.id == song.id }) { originalQueue[idx] = song }
        // The widget's heart follows, whichever side it was tapped from.
        updateWidget(song: song, artwork: nil)
        // Only celebrate the off → on direction.
        if liked {
            favoriteCelebration += 1
            Task { @MainActor in AudioPlayer.askForRatingAtGoodMoment() }
        }
        // One after the other: two quick taps must reach the server in the order they were made.
        let previous = favoriteRequest
        let id = song.id
        favoriteRequest = Task {
            await previous?.value
            do {
                if liked {
                    try await SubsonicClient.shared.star(server: server, id: id)
                } else {
                    try await SubsonicClient.shared.unstar(server: server, id: id)
                }
            } catch { AppLogger.shared.log("❌ Toggle favorite failed: \(error.localizedDescription)") }
        }
    }

    // MARK: - Radio Mode

    /// Toggle radio mode on/off. Does NOT auto-play — opens RadioPlaylistView for user to browse.
    func startRadioMode() {
        AppLogger.shared.log("📻 startRadioMode called")
        if let song = currentSong {
            beginNewRadio()
            radioPlaylistName = Self.radioName(song.title)
            radioPlaylistSongs = [song]
            radioPlaylistCoverArt = song.coverArt
            radioPlayedIds = [song.id]
            // Don't touch queue — user must explicitly play from RadioPlaylistView
            pendingRadioOpen = true
            startSmartRadioFetch(seed: song)
        }
    }

    /// Start radio from a specific song (e.g. from context menu)
    func startRadioFromSong(_ song: Song) {
        // If we already have a radio for this song and it's less than 5 min old, reuse it
        let expectedName = Self.radioName(song.title)
        if radioPlaylistName == expectedName,
           !radioPlaylistSongs.isEmpty,
           let ts = radioFetchTimestamp,
           Date().timeIntervalSince(ts) < 300 {
            AppLogger.shared.log("📻 Reusing cached radio for \(song.title) (\(radioPlaylistSongs.count) songs)")
            pendingRadioOpen = true
            return
        }

        beginNewRadio()
        radioPlaylistName = expectedName
        radioPlaylistSongs = [song]
        radioPlaylistCoverArt = song.coverArt
        radioPlayedIds = [song.id]
        // Don't touch queue — user must explicitly play from RadioPlaylistView
        pendingRadioOpen = true
        startSmartRadioFetch(seed: song)
    }

    /// Start an artist-based Instant Mix: blends artist's top songs with similar artists' top songs
    func startArtistInstantMix(artistId: String, artistName: String, topSongs: [Song]) {
        guard !topSongs.isEmpty else { return }
        let seed = topSongs.randomElement() ?? topSongs[0]

        // Build initial playlist with artist's own top songs
        var initialPlaylist = [seed]
        let otherTopSongs = topSongs.filter { $0.id != seed.id }.shuffled()
        initialPlaylist.append(contentsOf: otherTopSongs)

        beginNewRadio()
        radioPlaylistName = "Mix: \(artistName)"
        radioPlaylistSongs = initialPlaylist
        radioPlaylistCoverArt = seed.coverArt
        radioPlayedIds = Set(initialPlaylist.map { $0.id })
        isFetchingRadioSongs = true
        let generation = radioGeneration
        // Don't touch queue — user must explicitly play from RadioPlaylistView
        pendingRadioOpen = true

        Task {
            defer { Task { @MainActor in self.endRadioFetch(generation) } }
            guard let server = ServerManager.shared.currentServer else { return }
            var pool: [Song] = []

            // 1. Get similar artists and their top songs
            do {
                let artistInfo = try await SubsonicClient.shared.getArtistInfo2(server: server, id: artistId, count: 10)
                if let similarArtists = artistInfo.similarArtist, !similarArtists.isEmpty {
                    AppLogger.shared.log("📻 Instant Mix: found \(similarArtists.count) similar artists")
                    let artistsToFetch = Array(similarArtists.prefix(5))
                    for simArtist in artistsToFetch {
                        do {
                            let simTopSongs = try await SubsonicClient.shared.getTopSongs(server: server, artistName: simArtist.name, count: 10)
                            pool.append(contentsOf: simTopSongs)
                            AppLogger.shared.log("📻 Instant Mix: \(simArtist.name) → \(simTopSongs.count) songs")
                        } catch { continue }
                    }
                }
            } catch {
                AppLogger.shared.log("📻 ArtistInfo2 failed for instant mix: \(error.localizedDescription)")
            }

            // 2. Also try getSimilarSongs2 from the seed
            do {
                let similar = try await SubsonicClient.shared.getSimilarSongs2(server: server, id: seed.id, count: 20)
                pool.append(contentsOf: similar)
                AppLogger.shared.log("📻 Instant Mix: getSimilarSongs2 → \(similar.count) songs")
            } catch {
                AppLogger.shared.log("📻 Instant Mix: getSimilarSongs2 failed: \(error.localizedDescription)")
            }

            // Deduplicate
            let existing = await MainActor.run { Set(self.radioPlayedIds) }
            var seen = existing
            let unique = pool.filter { seen.insert($0.id).inserted }
            var shuffled = Array(unique)
            shuffled.shuffle()
            let toAdd = Array(shuffled.prefix(35))

            AppLogger.shared.log("📻 Instant Mix: adding \(toAdd.count) songs (pool had \(pool.count), \(unique.count) unique)")

            await MainActor.run {
                guard radioGeneration == generation else { return }
                radioPlaylistSongs.append(contentsOf: toAdd)
                radioPlayedIds.formUnion(toAdd.map { $0.id })
                // Played before the list was complete: the rest joins the queue.
                if isRadioMode {
                    queue.append(contentsOf: toAdd)
                    originalQueue.append(contentsOf: toAdd)
                }
            }
        }
    }

    /// Start radio from an album: seeds from multiple album songs for variety
    func startAlbumRadio(songs: [Song]) {
        guard !songs.isEmpty else { return }
        let seed = songs.randomElement()!
        let otherAlbumSongs = songs.filter { $0.id != seed.id }

        // Start with just the seed song; album songs will be mixed in with similar songs
        beginNewRadio()
        radioPlaylistName = Self.radioName(seed.album ?? "Album")
        radioPlaylistSongs = [seed]
        radioPlaylistCoverArt = seed.coverArt
        radioPlayedIds = Set(songs.map { $0.id })
        isFetchingRadioSongs = true
        let generation = radioGeneration
        // Don't touch queue — user must explicitly play from RadioPlaylistView
        pendingRadioOpen = true

        Task {
            defer { Task { @MainActor in self.endRadioFetch(generation) } }
            guard let server = ServerManager.shared.currentServer else { return }
            var pool: [Song] = []

            // Use up to 3 album songs as seeds for getSimilarSongs2
            let seeds = Array(songs.shuffled().prefix(3))
            for s in seeds {
                do {
                    let similar = try await SubsonicClient.shared.getSimilarSongs2(server: server, id: s.id, count: 20)
                    pool.append(contentsOf: similar)
                } catch { continue }
            }

            // Also get similar artists from the album's artist
            if let artistId = seed.artistId {
                do {
                    let artistInfo = try await SubsonicClient.shared.getArtistInfo2(server: server, id: artistId, count: 5)
                    if let similarArtists = artistInfo.similarArtist {
                        for simArtist in similarArtists.prefix(3) {
                            do {
                                let topSongs = try await SubsonicClient.shared.getTopSongs(server: server, artistName: simArtist.name, count: 8)
                                pool.append(contentsOf: topSongs)
                            } catch { continue }
                        }
                    }
                } catch { }
            }

            // Fallback: genre songs if pool is thin
            if pool.count < 10, let genre = seed.genre {
                do {
                    let genreSongs = try await SubsonicClient.shared.getSongsByGenre(server: server, genre: genre, count: 20)
                    pool.append(contentsOf: genreSongs)
                } catch { }
            }

            // Deduplicate against already-tracked IDs (includes all album songs)
            let existing = await MainActor.run { Set(self.radioPlayedIds) }
            var seen = existing
            let unique = pool.filter { seen.insert($0.id).inserted }
            var similarSongs = Array(unique.prefix(35))

            // Mix the remaining album songs in with the similar songs, then shuffle
            var mixed = otherAlbumSongs + similarSongs
            mixed.shuffle()

            await MainActor.run {
                guard radioGeneration == generation else { return }
                radioPlaylistSongs.append(contentsOf: mixed)
                radioPlayedIds.formUnion(mixed.map { $0.id })
                // Played before the list was complete: the rest joins the queue.
                if isRadioMode {
                    queue.append(contentsOf: mixed)
                    originalQueue.append(contentsOf: mixed)
                }
            }
        }
    }

    /// Saves the radio as a playlist — the one of the same name, if there is one. The id of
    /// the playlist saved, nil when it couldn't be.
    func saveRadioPlaylist() async -> Playlist? {
        guard !radioPlaylistSongs.isEmpty,
              let server = ServerManager.shared.currentServer else { return nil }
        do {
            let songIds = radioPlaylistSongs.map { $0.id }
            // Check if a playlist with the same name already exists to avoid duplicates
            let playlists = try await SubsonicClient.shared.getPlaylists(server: server)
            let existing = playlists.first(where: { Self.sameRadio($0.name, radioPlaylistName) })
            let saved = try await SubsonicClient.shared.createPlaylist(server: server, name: radioPlaylistName,
                                                                       songIds: songIds, playlistId: existing?.id)
            return existing ?? saved
        } catch {
            AppLogger.shared.log("❌ Failed to save radio playlist: \(error.localizedDescription)")
            return nil
        }
    }

    /// Refresh radio queue with a new rolling seed (called from QueueView refresh)
    func refreshRadioQueue() {
        AppLogger.shared.log("📻 refreshRadioQueue called | radioMode=\(isRadioMode) | fetching=\(isFetchingRadioSongs)")
        guard isRadioMode else { return }
        if isNonstop { refillNonstop(); return }
        // Use the last song in the radio playlist as the new seed (evolving taste)
        let seed = radioPlaylistSongs.last ?? currentSong
        guard let seed else {
            AppLogger.shared.log("📻 refreshRadioQueue: no seed found")
            return
        }
        AppLogger.shared.log("📻 refreshRadioQueue: seeding from \(seed.title)")
        startSmartRadioFetch(seed: seed)
    }

    /// Play from the radio temp playlist at a specific index
    /// The car's radio button: the song playing carries on, and the radio built from it
    /// follows instead of the rest of the queue. No page to play it from, as on the phone.
    func continueAsRadio() async {
        guard let seed = currentSong, !seed.isPreview else { return }
        startRadioFromSong(seed)
        pendingRadioOpen = false
        while isFetchingRadioSongs { try? await Task.sleep(for: .milliseconds(300)) }
        guard currentSong?.id == seed.id, radioPlaylistSongs.first?.id == seed.id,
              radioPlaylistSongs.count > 1 else { return }
        queue = radioPlaylistSongs
        originalQueue = radioPlaylistSongs
        queueIndex = 0
        isShuffled = false
        isRadioMode = true
        playbackSource = .radio(name: radioPlaylistName)
    }

    func playRadioPlaylistFromIndex(_ index: Int) {
        guard index < radioPlaylistSongs.count else { return }
        let song = radioPlaylistSongs[index]
        isRadioMode = true
        playbackSource = .radio(name: radioPlaylistName)
        playSong(song, fromQueue: radioPlaylistSongs, startIndex: index, source: .radio(name: radioPlaylistName))
    }

    /// Starts a smart-radio fetch unless one is already running — only one at a time.
    ///
    /// The slot is claimed right here, before the task starts, not from inside it. A radio
    /// that has just been opened has to read as loading from its very first frame: claimed
    /// from the task, there was a gap in which the radio page showed the seed song on its
    /// own, as if that were the whole radio, before the loader turned up.
    private func startSmartRadioFetch(seed: Song) {
        guard !isFetchingRadioSongs else {
            AppLogger.shared.log("📻 Skipping fetch — already in progress")
            return
        }
        isFetchingRadioSongs = true
        let generation = radioGeneration
        Task { await fetchSmartRadioSongs(seed: seed, generation: generation) }
    }

    /// Makes way for a new radio: whatever the previous one is still fetching goes stale,
    /// and the fetch slot is free for the new one.
    private func beginNewRadio() {
        radioGeneration += 1
        isFetchingRadioSongs = false
    }

    /// Releases the fetch slot — unless a newer radio has claimed it since.
    private func endRadioFetch(_ generation: Int) {
        guard radioGeneration == generation else { return }
        isFetchingRadioSongs = false
    }

    /// Smart radio: multi-strategy song fetching with evolving seeds.
    /// The caller claims `isFetchingRadioSongs` first; this releases it when done. Songs
    /// fetched for a radio that has since been replaced are dropped.
    private func fetchSmartRadioSongs(seed: Song, generation: Int) async {
        guard let server = ServerManager.shared.currentServer else {
            await MainActor.run { endRadioFetch(generation) }
            return
        }
        AppLogger.shared.log("📻 fetchSmartRadioSongs for: \(seed.title) by \(seed.artist ?? "?")")

        let minSongs = 30
        var pool: [Song] = []
        // Offline, or the server out of reach (a network switch, a VPN reconnecting): the
        // radio is made from the library this phone keeps instead of waiting on each request.
        var serverDown = await MainActor.run { !ServerManager.shared.isConnected || isEffectivelyOffline }

        // Strategy 1: getSimilarSongs2 from current seed (evolving)
        if !serverDown {
            do {
                let similar = try await SubsonicClient.shared.getSimilarSongs2(server: server, id: seed.id, count: 50)
                AppLogger.shared.log("📻 getSimilarSongs2 → \(similar.count) songs")
                pool.append(contentsOf: similar)
            } catch {
                AppLogger.shared.log("📻 getSimilarSongs2 failed: \(error.localizedDescription)")
                serverDown = error is URLError
            }
        }

        // Strategy 2: Similar artists via getArtistInfo2 → their top songs
        if !serverDown, let artistId = seed.artistId {
            do {
                let artistInfo = try await SubsonicClient.shared.getArtistInfo2(server: server, id: artistId, count: 12)
                if let similarArtists = artistInfo.similarArtist, !similarArtists.isEmpty {
                    AppLogger.shared.log("📻 getArtistInfo2 → \(similarArtists.count) similar artists")
                    // Fetch top songs from up to 5 similar artists
                    for simArtist in similarArtists.prefix(5) {
                        do {
                            let topSongs = try await SubsonicClient.shared.getTopSongs(server: server, artistName: simArtist.name, count: 10)
                            pool.append(contentsOf: topSongs)
                        } catch { continue }
                    }
                }
            } catch {
                AppLogger.shared.log("📻 getArtistInfo2 failed: \(error.localizedDescription)")
            }
        }

        // Strategy 3: Genre + era matching
        if !serverDown, let genre = seed.genre {
            do {
                let genreSongs = try await SubsonicClient.shared.getSongsByGenre(server: server, genre: genre, count: 50)
                // Prefer songs from similar era if seed has a year
                if let seedYear = seed.year, seedYear > 0 {
                    let eraMatched = genreSongs.filter { song in
                        guard let y = song.year, y > 0 else { return false }
                        return abs(y - seedYear) <= 8
                    }
                    pool.append(contentsOf: eraMatched)
                    let rest = genreSongs.filter { song in
                        guard let y = song.year, y > 0 else { return true }
                        return abs(y - seedYear) > 8
                    }
                    pool.append(contentsOf: rest)
                } else {
                    pool.append(contentsOf: genreSongs)
                }
            } catch {
                AppLogger.shared.log("📻 getSongsByGenre failed: \(error.localizedDescription)")
            }
        }

        // Strategy 4: Starred songs in same genre (user taste signal)
        if !serverDown, let genre = seed.genre {
            do {
                let starred = try await SubsonicClient.shared.getStarred2(server: server)
                let starredInGenre = (starred.song ?? []).filter { $0.genre?.lowercased() == genre.lowercased() }
                pool.append(contentsOf: starredInGenre)
            } catch { }
        }

        // Strategy 5: Random songs as last resort to reach minimum
        if !serverDown, pool.count < minSongs {
            do {
                let random = try await SubsonicClient.shared.getRandomSongs(server: server, size: 50)
                pool.append(contentsOf: random)
            } catch { }
        }

        if pool.count < minSongs {
            let local = await MainActor.run { [serverDown] in localRadioPicks(seed: seed, serverDown: serverDown) }
            AppLogger.shared.log("📻 Smart radio: \(local.count) songs from the local library")
            pool.append(contentsOf: local)
        }

        // Deduplicate against already-played radio songs
        let existingIds = await MainActor.run { radioPlayedIds }
        var seen = existingIds
        let unique = pool.filter { seen.insert($0.id).inserted }
        var shuffled = Array(unique)
        shuffled.shuffle()
        let toAdd = Array(shuffled.prefix(max(minSongs, 30)))

        AppLogger.shared.log("📻 Smart radio: adding \(toAdd.count) new songs (pool had \(pool.count), \(unique.count) unique)")

        await MainActor.run {
            guard radioGeneration == generation else {
                AppLogger.shared.log("📻 Dropping \(toAdd.count) songs fetched for a radio that was replaced")
                return
            }
            radioPlaylistSongs.append(contentsOf: toAdd)
            radioPlayedIds.formUnion(toAdd.map { $0.id })
            radioFetchTimestamp = Date()  // Cache timestamp for 5-min reuse
            // If currently playing from this radio, also update the live queue
            if isRadioMode {
                queue.append(contentsOf: toAdd)
                originalQueue.append(contentsOf: toAdd)
            }
            isFetchingRadioSongs = false
        }
    }

    /// A radio from the library index this phone keeps: the seed's artist, its genre near its
    /// year, then anything. Offline, only what is on the phone, since nothing else can play.
    @MainActor
    private func localRadioPicks(seed: Song, serverDown: Bool) -> [Song] {
        guard var songs = LibraryIndex.shared.songs, !songs.isEmpty else { return [] }
        // The server out of reach counts as offline too: a song it would have to stream can't play.
        if serverDown || isEffectivelyOffline { songs = songs.filter(isPlayableOffline) }
        let artist = songs.filter { $0.artistId != nil && $0.artistId == seed.artistId }.shuffled().prefix(8)
        let genre = seed.genre?.lowercased()
        let near = genre == nil ? [] : songs.filter { song in
            guard song.genre?.lowercased() == genre else { return false }
            guard let y = song.year, let sy = seed.year, y > 0, sy > 0 else { return true }
            return abs(y - sy) <= 8
        }.shuffled().prefix(30)
        let any = songs.isEmpty ? [] : (0..<30).compactMap { _ in songs.randomElement() }
        return Array(artist) + Array(near) + any
    }

    // MARK: - Previews becoming songs

    /// How far ahead of the preview the song is readied, and how long the two overlap.
    private static let handOverLead: TimeInterval = 1.5
    private static let crossover: TimeInterval = 0.25

    /// Songs a fetch just brought into the library take their previews' places, in the queue
    /// and in the player. A preview playing hands over to its song without a seam — see
    /// `handOver(from:to:)`; one paused gives way quietly, at the same point in the song.
    @MainActor
    func adoptLibrarySongs(_ replacement: @escaping (Song) -> Song?) async {
        let swap = { (song: Song) -> Song in song.isPreview ? replacement(song) ?? song : song }
        queue = queue.map(swap)
        originalQueue = originalQueue.map(swap)
        userQueue = userQueue.map(swap)
        guard let preview = currentSong, preview.isPreview, let full = replacement(preview) else {
            saveLastPlayback()
            return
        }
        #if os(iOS)
        if isPlaying, await handOver(from: preview, to: full) { return }
        #endif
        // It moved on while the song was being lined up: the queue is all that changes.
        guard currentSong?.id == preview.id else {
            saveLastPlayback()
            return
        }
        if isPlaying {
            // No seamless way in: the preview plays out, and its song follows from the top.
            if queue.indices.contains(queueIndex), queue[queueIndex].id == full.id {
                queue[queueIndex] = preview
                queue.insert(full, at: queueIndex + 1)
            }
            saveLastPlayback()
            return
        }
        let resume = await pausedPosition(in: full, from: preview)
        guard currentSong?.id == preview.id, !isPlaying else { return }
        songChangeDirection = 0
        currentSong = full
        currentTime = resume
        pendingSeekTime = resume > 1 ? resume : nil
        preparePlayback(full)
        loadLyrics(for: full)
        saveLastPlayback()
    }

    /// Where the song stands at the point a paused preview was left: its start when the
    /// preview had played out, or when the two can't be lined up.
    @MainActor
    private func pausedPosition(in full: Song, from preview: Song) async -> TimeInterval {
        #if os(iOS)
        let at = currentTime
        guard at > 1, let offset = await previewOffset(preview, in: full) else { return 0 }
        return offset + at
        #else
        return 0
        #endif
    }

    #if os(iOS)
    /// Seconds into `full` at which `preview` begins, from the song's own copy on disk —
    /// the copy the player then plays, so the two agree to the sample.
    @MainActor
    private func previewOffset(_ preview: Song, in full: Song) async -> TimeInterval? {
        guard let server = ServerManager.shared.currentServer,
              let address = preview.preview.flatMap(URL.init(string:)),
              let copy = await AudioCacheManager.shared.localCopy(
                  of: full, server: server, bitRate: AppSettings.shared.effectiveStreamingQuality.bitRate)
        else { return nil }
        defer { if copy.path.hasPrefix(FileManager.default.temporaryDirectory.path) { try? FileManager.default.removeItem(at: copy) } }
        return await PreviewAligner.offset(ofPreviewAt: address, inSongAt: copy)
    }

    /// A playing preview becomes its song mid-note.
    ///
    /// The song, lined up against the preview, is readied on a second player at the point
    /// the preview will reach a moment later, and started at exactly that moment by the host
    /// clock. The two then cross over in a quarter of a second — the same recording twice,
    /// in step, so nothing is heard change — and the song is simply what's playing: its
    /// clock, its length, its lyrics in time.
    @MainActor
    private func handOver(from preview: Song, to full: Song) async -> Bool {
        guard let offset = await previewOffset(preview, in: full),
              let server = ServerManager.shared.currentServer,
              currentSong?.id == preview.id, isPlaying,
              let outgoing = player, let timebase = outgoing.currentItem?.timebase
        else { return false }

        let item = makePlayerItem(for: full, server: server, bitRate: AppSettings.shared.effectiveStreamingQuality.bitRate)
        await EqualizerManager.shared.attach(to: item)
        let incoming = AVPlayer(playerItem: item)
        // Required for a start set by the host clock.
        incoming.automaticallyWaitsToMinimizeStalling = false
        incoming.volume = 0
        guard await Self.becomesReady(item) else { return false }

        let previewNow = CMSyncGetTime(timebase).seconds
        let previewLength = outgoing.currentItem?.duration.seconds ?? .nan
        let meet = previewNow + Self.handOverLead
        // Past the preview's closing fade, there's nothing left to cross over from.
        guard previewLength.isFinite, meet < previewLength - Self.previewFade - Self.crossover,
              meet + offset < Double(full.duration ?? .max) - 5
        else { return false }
        let songPoint = CMTime(seconds: meet + offset, preferredTimescale: 44_100)
        guard await incoming.seek(to: songPoint, toleranceBefore: .zero, toleranceAfter: .zero),
              await incoming.preroll(atRate: 1),
              currentSong?.id == preview.id, isPlaying, player === outgoing
        else { return false }

        let clock = CMClockGetHostTimeClock()
        let meetHost = CMSyncConvertTime(CMTime(seconds: meet, preferredTimescale: 44_100), from: timebase, to: clock)
        let wait = (meetHost - CMClockGetTime(clock)).seconds
        guard wait > 0.02 else { return false }
        incoming.setRate(1, time: .invalid, atHostTime: meetHost)
        try? await Task.sleep(for: .seconds(wait))

        let from = outgoing.volume
        let to = Float(volume * replayGainFactor(for: full))
        let steps = 12
        for step in 1...steps {
            let share = Float(step) / Float(steps)
            outgoing.volume = from * (1 - share)
            incoming.volume = to * share
            try? await Task.sleep(for: .seconds(Self.crossover / Double(steps)))
        }
        adopt(incoming, playing: item, as: full, replacing: outgoing)
        AppLogger.shared.log("🔀 Preview handed over to \(full.title) at \(meet + offset)s")
        return true
    }

    /// Whether the item can play, within a few seconds.
    @MainActor
    private static func becomesReady(_ item: AVPlayerItem) async -> Bool {
        for _ in 0..<80 {
            switch item.status {
            case .readyToPlay: return true
            case .failed: return false
            default: try? await Task.sleep(for: .milliseconds(100))
            }
        }
        return false
    }

    /// The second player becomes the player: the preview's is let go, and the song is
    /// watched, announced and saved like any song begun the usual way.
    @MainActor
    private func adopt(_ incoming: AVPlayer, playing item: AVPlayerItem, as full: Song, replacing outgoing: AVPlayer) {
        if let observer = timeObserver {
            outgoing.removeTimeObserver(observer)
            timeObserver = nil
        }
        playerItemStatusObservation?.invalidate()
        playerItemStatusObservation = nil
        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemDidPlayToEndTime, object: nil)
        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemFailedToPlayToEndTime, object: nil)
        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemNewErrorLogEntry, object: nil)
        outgoing.pause()
        outgoing.replaceCurrentItem(with: nil)

        hasPrefetchedNext = false
        resetScrobbleProgress()
        isSeeking = false
        streamOffset = 0
        streamClockUnchecked = false
        bufferProgress = 0
        incoming.automaticallyWaitsToMinimizeStalling = true
        player = incoming
        observePlayerItem(item, song: full)
        observeBuffer(item, songId: full.id)
        watchPlayback(of: item)
        if let length = full.duration, length > 0 { duration = Double(length) }
        currentTime = incoming.currentTime().seconds
        songChangeDirection = 0
        currentSong = full
        announce(full)
        saveLastPlayback()
    }
    #endif

    // MARK: - Lyrics

    func loadLyrics(for song: Song) {
        lyricsTask?.cancel()
        lyricsGeneration += 1
        let generation = lyricsGeneration
        // Looked for while the song before played out: shown the moment the song starts.
        let ahead = aheadLyrics?.songId == song.id && aheadLyrics?.done == true ? aheadLyrics : nil
        if aheadLyrics?.songId == song.id { aheadLyricsTask?.cancel(); aheadLyrics = nil }
        AppLogger.shared.log("🎤 loadLyrics: \(song.title) by \(song.artist ?? "?")"
                             + (ahead == nil ? "" : " — found ahead: \(ahead?.lines?.count ?? 0) lines"))
        if let lines = ahead?.lines {
            lyrics = lines
            Task { @MainActor in LyricsIndex.shared.add(song, lines: lines) }
            if let source = ahead?.source { lyricsSource = source }
            lyricsStatus = ""
            isLoadingLyrics = false
            lyricsTask = Task { await checkVersionIfNeeded(of: song, generation: generation) }
            return
        }
        lyrics = []
        // A radio station or a podcast episode is no song at all: there are no words to look for.
        if song.isStation || song.isPodcast {
            lyricsStatus = String(localized: "No lyrics found")
            isLoadingLyrics = false
            return
        }
        // None found ahead: say so at once, and look again behind it in case that was the network.
        lyricsStatus = ahead == nil ? String(localized: "Loading lyrics...") : String(localized: "No lyrics found")
        isLoadingLyrics = ahead == nil
        lyricsTask = Task {
            // A preview is thirty seconds from somewhere in the song, and nothing says where:
            // its words come from LRCLIB alone — the server doesn't hold the song — and as a
            // sheet, since timed lines would run out of step. The whole song, once it's in,
            // brings them back in time.
            let found = song.isPreview
                ? await tryLRCLIB(song: song, generation: generation, timed: false)
                : await resolveLyrics(for: song, generation: generation)
            await publishLyrics(generation) {
                if !found {
                    self.lyrics = []
                    self.lyricsStatus = String(localized: "No lyrics found")
                }
                self.isLoadingLyrics = false
            }
        }
    }

    /// Lyrics found by the fetch `generation`: on screen when it's the current one, kept for
    /// later when it's the fetch ahead for the next song, dropped otherwise.
    private func showFound(_ lines: [LyricsLine], source: LyricsSource?, generation: Int) async {
        await MainActor.run {
            if generation == self.lyricsGeneration {
                self.lyrics = lines
                if let song = self.currentSong { LyricsIndex.shared.add(song, lines: lines) }
                if let source { self.lyricsSource = source }
                self.lyricsStatus = ""
                // Shown now, whatever is still being checked behind them.
                self.isLoadingLyrics = false
            } else if generation == self.aheadLyrics?.generation {
                self.aheadLyrics?.lines = lines
                self.aheadLyrics?.source = source
            } else if self.watchLyrics[generation] != nil {
                self.watchLyrics[generation] = lines
            }
        }
    }

    /// Looks for the next song's lyrics near the end of this one, so they show as it starts.
    private func fetchLyricsAhead(for song: Song) {
        guard aheadLyrics?.songId != song.id, !song.isPreview else { return }
        aheadLyricsTask?.cancel()
        // Counted down from -1, apart from `lyricsGeneration`, so it never writes on screen.
        aheadGeneration -= 1
        let generation = aheadGeneration
        aheadLyrics = AheadLyrics(songId: song.id, generation: generation)
        aheadLyricsTask = Task {
            let found = await resolveLyrics(for: song, generation: generation)
            await MainActor.run {
                guard self.aheadLyrics?.generation == generation else { return }
                if !found { self.aheadLyrics?.lines = nil }
                self.aheadLyrics?.done = true
                AppLogger.shared.log("🎤 Lyrics ahead: \(song.title) — \(found ? "found" : "none")")
            }
        }
    }

    /// The words of any song, playing or not, for the watch to keep beside it.
    @MainActor
    func findLyricsForWatch(_ song: Song) async -> [LyricsLine] {
        if song.id == currentSong?.id, !lyrics.isEmpty { return lyrics }
        aheadGeneration -= 1
        let generation = aheadGeneration
        watchLyrics[generation] = []
        defer { watchLyrics[generation] = nil }
        return await resolveLyrics(for: song, generation: generation) ? watchLyrics[generation] ?? [] : []
    }

    private func lines(of generation: Int) -> [LyricsLine] {
        if generation == lyricsGeneration { return lyrics }
        return watchLyrics[generation] ?? aheadLyrics?.lines ?? []
    }

    /// Applies a lyrics update on the main actor — unless another fetch has started since
    /// `generation`, in which case the update belongs to a song no longer on screen.
    private func publishLyrics(_ generation: Int, _ update: @escaping () -> Void) async {
        await MainActor.run {
            guard self.lyricsGeneration == generation else { return }
            update()
        }
    }

    /// Finds the song's lyrics, then makes sure they are this version's: a duet or a remix
    /// named as such gets its own words even when every source hands back the original's.
    /// A verdict already reached for the song applies at once, network or not.
    private func resolveLyrics(for song: Song, generation: Int) async -> Bool {
        // Timed by hand on this device: nothing found anywhere else replaces that.
        if await tryOverride(for: song, generation: generation) { return true }
        if case .replaced(let synced, let plain)? = LyricsVersion.verdict(for: song.id) {
            if await applyLRCLIBResult(["syncedLyrics": synced ?? "", "plainLyrics": plain ?? ""],
                                       generation: generation) {
                return true
            }
            // A verdict that can't be shown would otherwise stop the song from being checked again.
            LyricsVersion.forget(song.id)
        }
        var found = await findLyrics(for: song, generation: generation)
        if !found { found = await tryLocalLyrics(for: song, generation: generation, plainToo: true) }
        guard found else { return false }
        await preferWrittenOutRepeats(for: song, generation: generation)
        await checkVersionIfNeeded(of: song, generation: generation)
        await MainActor.run {
            DownloadManager.shared.keepLyrics(self.lines(of: generation), for: song.id)
        }
        return true
    }

    /// A sheet that sums a repeat up as "x4" can only guess where the later passes fall:
    /// LRCLIB's, when it writes every pass out with its own time, is shown instead.
    private func preferWrittenOutRepeats(for song: Song, generation: Int) async {
        let lines = await MainActor.run { self.lines(of: generation) }
        guard !isEffectivelyOffline, lines.contains(where: { LyricWordTiming.repeated($0.text) != nil }),
              let artist = song.artist, !artist.isEmpty,
              let result = await lrclibExactMatch(artist: artist, title: song.title, album: song.album ?? "",
                                                  duration: song.duration ?? 0),
              let synced = result["syncedLyrics"] as? String, !synced.isEmpty,
              !synced.split(separator: "\n").contains(where: { LyricWordTiming.repeated(String($0)) != nil })
        else { return }
        AppLogger.shared.log("🎵 Lyrics: \(song.title) — the sheet found sums a repeat up; LRCLIB's writes it out")
        guard await applyLRCLIBResult(result, generation: generation) else { return }
        // The kept copy is the summed-up sheet: it gives way, so the one shown now is kept instead.
        await MainActor.run { DownloadManager.shared.forgetLyrics(for: song.id) }
    }

    /// Checks the version once a song, when its title names one and the network is there.
    private func checkVersionIfNeeded(of song: Song, generation: Int) async {
        if !isEffectivelyOffline, LyricsVersion.verdict(for: song.id) == nil,
           !LyricsVersion.markers(title: song.title, artist: song.artist).isEmpty {
            await checkVersion(of: song, generation: generation)
        }
    }

    /// Asks LRCLIB for the version's own sheets and, when most of them disagree with the
    /// lyrics on screen, shows theirs instead; then, in the sideload build, NetEase for the
    /// recording's timed sheet, shown when the lyrics found keep another recording's time.
    /// The verdict is kept, so this runs once a song — unless a source didn't answer.
    private func checkVersion(of song: Song, generation: Int) async {
        let current = await MainActor.run { () -> [LyricsLine]? in
            self.lyricsGeneration == generation ? self.lyrics : nil
        }
        guard let current, !current.isEmpty else { return }
        let candidates = await LyricsVersion.candidates(title: song.title, artist: song.artist, duration: song.duration)
        if let candidates,
           let pick = LyricsVersion.replacement(among: candidates, for: current.map(\.text), duration: song.duration) {
            AppLogger.shared.log("🎵 Lyrics version: \(song.title) — the lyrics found are another version's; "
                                 + "LRCLIB \(pick.id) (\(pick.artistName ?? "?")) replaces them")
            await replaceLyrics(of: song, synced: pick.syncedLyrics, plain: pick.plainLyrics, generation: generation)
            return
        }
        var settled = candidates != nil
        #if !APPSTORE_BUILD
        switch await LyricsVersion.recordingSheet(title: song.title, artist: song.artist, duration: song.duration) {
        case .found(let sheet) where !LyricsVersion.agrees(sheet, with: current):
            AppLogger.shared.log("🎵 Lyrics version: \(song.title) — the lyrics found keep another recording's time; "
                                 + "NetEase's replace them")
            await replaceLyrics(of: song, synced: sheet, plain: nil, generation: generation)
            return
        case .failed:
            settled = false
        default:
            break
        }
        #endif
        if settled { LyricsVersion.store(.kept, for: song.id) }
    }

    private func replaceLyrics(of song: Song, synced: String?, plain: String?, generation: Int) async {
        LyricsVersion.store(.replaced(synced: synced, plain: plain), for: song.id)
        _ = await applyLRCLIBResult(["syncedLyrics": synced ?? "", "plainLyrics": plain ?? ""], generation: generation)
    }

    /// Runs every lyrics source in order and reports whether ANY matched. Each `tryX`
    /// publishes its lyrics on success, so this only exists to let `loadLyrics` settle
    /// `isLoadingLyrics` on a single, well-defined completion point (the early `return`s
    /// used to make that impossible).
    private func findLyrics(for song: Song, generation: Int) async -> Bool {
        // 0. The copy already on this device, saved when the song was downloaded.
        //    It costs nothing, it cannot fail, and it is the only source that works with
        //    the network off — which is the whole point of having downloaded the song.
        //    Until now it was written at download time and never read again.
        if await tryLocalLyrics(for: song, generation: generation) {
            await refreshKeptLyrics(for: song, generation: generation)
            return true
        }
        // 1. Prefer the user's OWN server. This matches the privacy policy ("Aura
        //    queries LRCLIB only when your server does not provide lyrics") and avoids
        //    reaching a third-party, largely-unlicensed lyrics DB whenever the server
        //    already ships the .lrc.
        //    Gate on real reachability (network up & not offline), NOT `isConnected`:
        //    that flag only flips true after a successful ping test and is routinely
        //    still false at the instant a song starts — even though the server is plainly
        //    reachable (its audio is streaming). Gating on it skipped the server on
        //    auto-load, so lyrics only appeared after a manual "Try Again". `isEffectivelyOffline`
        //    is the honest signal, and the loading spinner covers the rare unreachable-server wait.
        // An imported song isn't on the server: asking it only cost the four seconds below.
        guard !song.isLocal, let server = ServerManager.shared.currentServer, !isEffectivelyOffline else {
            // 2. Fall back to LRCLIB community lyrics when the server has none / is offline.
            if await tryLRCLIB(song: song, generation: generation) { return true }
            // 3. Last: the lyrics an imported file carries in its own tags.
            return song.isLocal ? await embeddedLyrics(song: song, generation: generation) : false
        }
        // A server that looks lyrics up elsewhere on a first play can take twenty seconds
        // over it: past a few, LRCLIB is asked too, and the first to answer is shown.
        let fromServer = Task { await tryServerLyrics(server: server, song: song, generation: generation) }
        let quick = await withTaskGroup(of: Bool?.self) { group in
            group.addTask { await fromServer.value }
            group.addTask { try? await Task.sleep(for: .seconds(4)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        if let quick { return quick ? true : await tryLRCLIB(song: song, generation: generation) }
        if await tryLRCLIB(song: song, generation: generation) {
            fromServer.cancel()
            return true
        }
        return await fromServer.value
    }

    private func tryServerLyrics(server: ServerConfig, song: Song, generation: Int) async -> Bool {
        if lyricsSource == .structured {
            if await tryStructuredLyrics(server: server, song: song, generation: generation) { return true }
            return await tryLegacyLyrics(server: server, song: song, generation: generation)
        }
        if await tryLegacyLyrics(server: server, song: song, generation: generation) { return true }
        return await tryStructuredLyrics(server: server, song: song, generation: generation)
    }


    private func tryOverride(for song: Song, generation: Int) async -> Bool {
        guard let text = LyricsOverrides.lrc(for: song.id) else { return false }
        let parsed = LyricsOverrides.parse(text)
        guard !parsed.isEmpty else { return false }
        AppLogger.shared.log("🎵 Lyrics timed by hand: \(parsed.count) lines")
        await showFound(parsed, source: .structured, generation: generation)
        return true
    }

    /// Keeps lines timed by hand for the song, and shows them at once.
    func saveTimedLyrics(_ lines: [LyricsOverrides.Line], for song: Song) throws {
        try LyricsOverrides.save(lines, for: song.id)
        guard currentSong?.id == song.id else { return }
        // A fetch still under way would put back the lines just replaced.
        lyricsTask?.cancel()
        lyricsGeneration += 1
        lyrics = lines.map { LyricsLine(time: $0.time, text: $0.text, words: $0.words) }
        lyricsSource = .structured
        lyricsStatus = ""
        isLoadingLyrics = false
    }

    /// Back to the lyrics as found.
    func restoreFoundLyrics(for song: Song) {
        LyricsOverrides.remove(song.id)
        // The copy kept with a download would otherwise come straight back as "found".
        DownloadManager.shared.forgetLyrics(for: song.id)
        guard LyricsOnServer.isEnabled else {
            if currentSong?.id == song.id { refetchLyrics() }
            return
        }
        // The server's copy goes first, or the fetch would bring it straight back.
        Task {
            do {
                try await LyricsOnServer.remove(for: song)
            } catch {
                AppLogger.shared.log("🎵 Server lyrics timing not removed: \(error.localizedDescription)")
            }
            if currentSong?.id == song.id { refetchLyrics() }
        }
    }

    /// The kept copy shows at once; the server is asked behind it. Lyrics changed there since
    /// take its place: the copy, once kept, was never compared with them again (issue 76).
    private func refreshKeptLyrics(for song: Song, generation: Int) async {
        guard !song.isLocal, !isEffectivelyOffline, let server = ServerManager.shared.currentServer,
              let lines = try? await serverLines(server: server, song: song),
              lines.contains(where: { $0.time != nil }),
              // A sheet that sums a repeat up already gave way to one that writes it out.
              // ponytail: a change to such a sheet shows only after Refetch Lyrics.
              !lines.contains(where: { LyricWordTiming.repeated($0.text) != nil })
        else { return }
        let kept = await MainActor.run { DownloadManager.shared.localLyrics(for: song.id) }
        guard !Task.isCancelled, let kept,
              LyricsLine.differ(lines, parseLRC(kept)) || lines.contains(where: { $0.words != nil }) else { return }
        AppLogger.shared.log("🎵 Lyrics: \(song.title) — the server's replace the copy kept here")
        await showFound(lines, source: .structured, generation: generation)
        // Dropped, so the lines shown now are kept in its place.
        await MainActor.run { DownloadManager.shared.forgetLyrics(for: song.id) }
    }

    /// Reads the `.lrc` saved next to a downloaded song.
    private func tryLocalLyrics(for song: Song, generation: Int, plainToo: Bool = false) async -> Bool {
        guard let text = await MainActor.run(body: { DownloadManager.shared.localLyrics(for: song.id) })
        else { return false }
        let parsed = parseLRC(text)
        guard !parsed.isEmpty else { return false }
        // A copy kept without timing waits behind the sources that may have the timed sheet.
        guard plainToo || isEffectivelyOffline || parsed.contains(where: { $0.time != nil }) else { return false }
        AppLogger.shared.log("🎵 Lyrics from the downloaded copy: \(parsed.count) lines")
        // A `.lrc` carrying timestamps follows the song; one without them is a plain
        // sheet, and `legacy` is what this app calls that.
        await showFound(parsed, source: parsed.contains { $0.time != nil } ? .structured : .legacy,
                        generation: generation)
        return true
    }

    private func tryLRCLIB(song: Song, generation: Int, timed: Bool = true) async -> Bool {
        await publishLyrics(generation) { self.lyricsStatus = String(localized: "Trying LRCLIB...") }
        guard let artist = song.artist, !artist.isEmpty else { return false }

        // 1. Try exact match first via /api/get
        if let result = await lrclibExactMatch(artist: artist, title: song.title, album: song.album ?? "", duration: song.duration ?? 0) {
            return await applyLRCLIBResult(result, generation: generation, timed: timed)
        }

        // 2. Fall back to search endpoint with original terms
        if let result = await lrclibSearch(artist: artist, title: song.title, duration: song.duration,
                                           generation: generation) {
            return await applyLRCLIBResult(result, generation: generation, timed: timed)
        }

        // 3. Try with cleaned terms (strip feat., parenthetical, brackets)
        let cleanedArtist = cleanSearchTerm(artist)
        let cleanedTitle = cleanSearchTerm(song.title)
        if cleanedArtist != artist || cleanedTitle != song.title {
            if let result = await lrclibSearch(artist: cleanedArtist, title: cleanedTitle, duration: song.duration,
                                               generation: generation) {
                return await applyLRCLIBResult(result, generation: generation, timed: timed)
            }
        }

        // 4. Free-text search as final fallback
        if let result = await lrclibFreeTextSearch(query: "\(cleanedArtist) \(cleanedTitle)", duration: song.duration,
                                                   generation: generation) {
            return await applyLRCLIBResult(result, generation: generation, timed: timed)
        }

        return false
    }

    /// Strips parenthetical content, brackets, feat./ft. suffixes, and extra whitespace.
    private func cleanSearchTerm(_ term: String) -> String {
        var cleaned = term
        // Remove content in parentheses: (feat. X), (Remix), (Deluxe), etc.
        cleaned = cleaned.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression)
        // Remove content in brackets: [feat. X], [Remix], etc.
        cleaned = cleaned.replacingOccurrences(of: #"\s*\[[^\]]*\]"#, with: "", options: .regularExpression)
        // Remove "feat." / "ft." and everything after
        cleaned = cleaned.replacingOccurrences(of: #"\s*(feat\.?|ft\.?)\s+.*$"#, with: "", options: [.regularExpression, .caseInsensitive])
        // Collapse whitespace
        cleaned = cleaned.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return cleaned
    }

    private func lrclibExactMatch(artist: String, title: String, album: String, duration: Int) async -> [String: Any]? {
        var components = URLComponents(string: "https://lrclib.net/api/get")
        components?.queryItems = [
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "album_name", value: album),
            URLQueryItem(name: "duration", value: String(duration))
        ]
        guard let url = components?.url else { return nil }
        do {
            var request = URLRequest(url: url)
            request.setValue("Aura/1.0.0 (https://github.com/adrbn)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            return try JSONSerialization.jsonObject(with: data) as? [String: Any]
        } catch {
            AppLogger.shared.log("LRCLIB exact match error: \(error.localizedDescription)")
            return nil
        }
    }

    /// Picks the candidate that is actually the same *recording*.
    ///
    /// Both search endpoints were taking `results.first`, which is LRCLIB's own ordering and
    /// has nothing to do with which version you are playing. A title that exists as a single,
    /// a remix, a live cut and a cover returns all four, and the first one won — which is
    /// exactly how a song ends up showing somebody else's words.
    ///
    /// Duration is the one field that separates them reliably: two recordings of the same
    /// song rarely agree to within a few seconds unless they are the same recording. Where
    /// the track's length is known, anything more than 8s out is rejected outright rather
    /// than ranked, because a wrong lyric sheet is worse than none.
    private func bestLRCLIBMatch(_ results: [[String: Any]], duration: Int?) -> [String: Any]? {
        func hasLyrics(_ entry: [String: Any]) -> Bool {
            ((entry["syncedLyrics"] as? String)?.isEmpty == false)
                || ((entry["plainLyrics"] as? String)?.isEmpty == false)
        }
        func isSynced(_ entry: [String: Any]) -> Bool {
            (entry["syncedLyrics"] as? String)?.isEmpty == false
        }

        var candidates = results.filter(hasLyrics)
        guard !candidates.isEmpty else { return nil }

        if let duration, duration > 0 {
            let target = Double(duration)
            candidates = candidates.filter { entry in
                guard let length = entry["duration"] as? Double else { return false }
                return abs(length - target) <= 8
            }
            guard !candidates.isEmpty else {
                AppLogger.shared.log("🎵 LRCLIB: \(results.count) results, none within 8s of \(duration)s — rejected")
                return nil
            }
            // Closest length first, and among equally close ones prefer the synced sheet.
            candidates.sort { a, b in
                let da = abs((a["duration"] as? Double ?? .infinity) - target)
                let db = abs((b["duration"] as? Double ?? .infinity) - target)
                if abs(da - db) > 0.5 { return da < db }
                return isSynced(a) && !isSynced(b)
            }
            return candidates.first
        }

        return candidates.first(where: isSynced) ?? candidates.first
    }

    private func lrclibSearch(artist: String, title: String, duration: Int?, generation: Int) async -> [String: Any]? {
        await publishLyrics(generation) { self.lyricsStatus = String(localized: "Searching LRCLIB...") }
        var components = URLComponents(string: "https://lrclib.net/api/search")
        components?.queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist)
        ]
        guard let url = components?.url else { return nil }
        do {
            var request = URLRequest(url: url)
            request.setValue("Aura/1.0.0 (https://github.com/adrbn)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            guard let results = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
            if let best = bestLRCLIBMatch(results, duration: duration) {
                AppLogger.shared.log("🎵 LRCLIB search: matched 1 of \(results.count) results")
                return best
            }
        } catch {
            AppLogger.shared.log("LRCLIB search error: \(error.localizedDescription)")
        }
        return nil
    }

    private func lrclibFreeTextSearch(query: String, duration: Int?, generation: Int) async -> [String: Any]? {
        await publishLyrics(generation) { self.lyricsStatus = String(localized: "Searching LRCLIB (broad)...") }
        var components = URLComponents(string: "https://lrclib.net/api/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: query)
        ]
        guard let url = components?.url else { return nil }
        do {
            var request = URLRequest(url: url)
            request.setValue("Aura/1.0.0 (https://github.com/adrbn)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            guard let results = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
            if let best = bestLRCLIBMatch(results, duration: duration) {
                AppLogger.shared.log("🎵 LRCLIB free-text: matched 1 of \(results.count) results")
                return best
            }
        } catch {
            AppLogger.shared.log("LRCLIB free-text search error: \(error.localizedDescription)")
        }
        return nil
    }

    /// `timed: false` shows the words as a sheet even when they come timed — for a preview.
    /// An imported file's own lyrics tag (MP3 USLT, M4A ©lyr, FLAC LYRICS), synced when it's LRC.
    private func embeddedLyrics(song: Song, generation: Int) async -> Bool {
        guard let url = DownloadManager.shared.localURL(for: song.id),
              let text = try? await AVURLAsset(url: url).load(.lyrics),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let synced = text.range(of: #"\[\d{1,2}:\d{2}"#, options: .regularExpression) != nil
        return await applyLRCLIBResult(synced ? ["syncedLyrics": text] : ["plainLyrics": text], generation: generation)
    }

    private func applyLRCLIBResult(_ json: [String: Any], generation: Int, timed: Bool = true) async -> Bool {
        let plain = json["plainLyrics"] as? String ?? ""
        // Prefer synced lyrics
        if let syncedLyrics = json["syncedLyrics"] as? String, !syncedLyrics.isEmpty {
            let parsed = parseLRC(syncedLyrics)
            if !timed, plain.isEmpty {
                let lines = parsed.filter { !$0.text.isEmpty }.map { LyricsLine(time: nil, text: $0.text) }
                guard !lines.isEmpty else { return false }
                await showFound(lines, source: .legacy, generation: generation)
                return true
            }
            if !parsed.isEmpty, timed {
                AppLogger.shared.log("🎵 LRCLIB: Got \(parsed.count) synced lyrics lines")
                await showFound(parsed, source: .structured, generation: generation)
                return true
            }
        }
        // Fall back to plain lyrics
        if !plain.isEmpty {
            let lines = plain.components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .map { LyricsLine(time: nil, text: $0) }
            if !lines.isEmpty {
                await showFound(lines, source: .legacy, generation: generation)
                return true
            }
        }
        return false
    }

    /// The lines of the server's sheet for the song, the timed one when it has several.
    private func serverLines(server: ServerConfig, song: Song) async throws -> [LyricsLine] {
        let structured = try await SubsonicClient.shared.getLyricsBySongId(server: server, id: song.id)
        let synced = structured.first(where: { $0.synced == true }) ?? structured.first
        guard let synced, let lines = synced.line, !lines.isEmpty else { return [] }
        // v2 gives real word cues keyed by line index; v1 servers send none and
        // this map is simply empty, leaving `words` nil and the karaoke display to
        // interpolate as before.
        let cuesByIndex = Dictionary(
            (synced.cueLine ?? []).compactMap { cueLine -> (Int, [LyricWord])? in
                guard let index = cueLine.index, let cues = cueLine.cue else { return nil }
                let cueOffset = Double(synced.offset ?? 0) / 1000.0
                let words = cues.compactMap { cue -> LyricWord? in
                    guard let value = cue.value, let start = cue.start else { return nil }
                    return LyricWord(id: start, text: value, start: Double(start) / 1000.0 + cueOffset)
                }
                return words.isEmpty ? nil : (index, words)
            },
            uniquingKeysWith: { first, _ in first }
        )
        // `offset` is the correction the source itself declares, in milliseconds.
        // It was decoded and then ignored; a set of lyrics shipped with a non-zero
        // offset played early or late by exactly that amount.
        let offset = Double(synced.offset ?? 0) / 1000.0
        let parsed = lines.enumerated().compactMap { index, line -> LyricsLine? in
            guard let value = line.value, !value.isEmpty else { return nil }
            let time: TimeInterval? = line.start.map { Double($0) / 1000.0 + offset }
            return LyricsLine(time: time, text: value, words: cuesByIndex[index])
        }
        if !cuesByIndex.isEmpty {
            AppLogger.shared.log("🎤 Lyrics: server supplied word-level timing for \(cuesByIndex.count) line(s)")
        }
        return parsed
    }

    private func tryStructuredLyrics(server: ServerConfig, song: Song, generation: Int) async -> Bool {
        do {
            await publishLyrics(generation) { self.lyricsStatus = String(localized: "Trying synced lyrics...") }
            let lines = try await serverLines(server: server, song: song)
            if !lines.isEmpty {
                await showFound(lines, source: nil, generation: generation)
                return true
            }
            await publishLyrics(generation) { self.lyricsStatus = String(localized: "Synced lyrics empty") }
        } catch {
            await publishLyrics(generation) { self.lyricsStatus = String(localized: "Synced: \(error.localizedDescription)") }
        }
        return false
    }

    private func tryLegacyLyrics(server: ServerConfig, song: Song, generation: Int) async -> Bool {
        do {
            await publishLyrics(generation) { self.lyricsStatus = String(localized: "Trying legacy lyrics...") }
            let lrcText = try await SubsonicClient.shared.getLyrics(
                server: server, artist: song.artist ?? "", title: song.title
            )
            if !lrcText.isEmpty {
                let parsed = parseLRC(lrcText)
                if parsed.isEmpty {
                    let plainLines = lrcText.components(separatedBy: "\n")
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                        .map { LyricsLine(time: nil, text: $0) }
                    await showFound(plainLines, source: nil, generation: generation)
                } else {
                    await showFound(parsed, source: nil, generation: generation)
                }
                return true
            }
            await publishLyrics(generation) { self.lyricsStatus = String(localized: "Legacy lyrics empty") }
        } catch {
            await publishLyrics(generation) { self.lyricsStatus = String(localized: "Legacy: \(error.localizedDescription)") }
        }
        return false
    }

    func refetchLyrics() {
        guard let song = currentSong else { return }
        // A refetch asked for by hand checks the version afresh too.
        LyricsVersion.forget(song.id)
        // So does the copy kept here: found first, it came straight back.
        if !isEffectivelyOffline { DownloadManager.shared.forgetLyrics(for: song.id) }
        loadLyrics(for: song)
    }

    private func parseLRC(_ text: String) -> [LyricsLine] {
        var lines: [LyricsLine] = []
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            if let match = trimmed.range(of: #"\[(\d+):(\d+[\.\d]*)\]"#, options: .regularExpression) {
                let tag = String(trimmed[match])
                let content = String(trimmed[match.upperBound...]).trimmingCharacters(in: .whitespaces)
                if content.isEmpty { continue }
                let nums = tag.dropFirst().dropLast()
                let parts = nums.split(separator: ":")
                if parts.count == 2 {
                    let time = (Double(parts[0]) ?? 0) * 60 + (Double(parts[1]) ?? 0)
                    lines.append(LyricsLine(time: time, text: content))
                }
            } else if !trimmed.hasPrefix("[") {
                lines.append(LyricsLine(time: nil, text: trimmed))
            }
        }
        return lines.sorted { ($0.time ?? 0) < ($1.time ?? 0) }
    }

    // MARK: - Sleep Timer

    func startSleepTimer(minutes: Int) {
        cancelSleepTimer()
        sleepTimerEndOfSong = false
        sleepTimerRemaining = TimeInterval(minutes * 60)
        sleepTimerActive = true
        AppLogger.shared.log("😴 Sleep timer: \(minutes) min")
        sleepTimerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.sleepTimerRemaining -= 1
                if self.sleepTimerRemaining <= 0 {
                    self.pause()
                    self.cancelSleepTimer()
                    AppLogger.shared.log("😴 Sleep timer fired — paused")
                    return
                }
            }
        }
    }

    func startSleepTimerEndOfSong() {
        cancelSleepTimer()
        sleepTimerEndOfSong = true
        sleepTimerActive = true
        AppLogger.shared.log("😴 Sleep timer: end of current song")
    }

    func cancelSleepTimer() {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerActive = false
        sleepTimerRemaining = 0
        sleepTimerEndOfSong = false
    }

    var sleepTimerFormatted: String {
        let m = Int(sleepTimerRemaining) / 60
        let s = Int(sleepTimerRemaining) % 60
        return String(format: "%d:%02d", m, s)
    }

    // MARK: - Now Playing Info

    /// What the Lock Screen was last told: everything it shows but the clock, and where the
    /// clock stood.
    private var sentInfo: (key: String, time: TimeInterval, at: Date)?

    private var nowPlayingInfoKey: String {
        "\(currentSong?.id ?? "")|\(isPlaying)|\(heardRate)|\(playRate)|\(Int(duration))|\(currentSong?.isStarred == true)|\(queueIndex)|\(queue.count)"
    }

    /// The Lock Screen runs its clock on by itself, so a tick speaks up only when something
    /// changed. Sent whole on every tick, it was rebuilt ten times a second, screen off
    /// included, for as long as music played.
    private func refreshNowPlayingInfoIfDue() {
        if let sent = sentInfo, sent.key == nowPlayingInfoKey,
           !Self.clockNeedsSending(sent: sent.time, elapsed: Date().timeIntervalSince(sent.at),
                                   rate: heardRate, now: currentTime) { return }
        updateNowPlayingInfo()
    }

    /// Off by a second from where the system's own clock has it (a stall, a loop), or ten
    /// seconds old, which also asks again for a cover that didn't come.
    static func clockNeedsSending(sent: TimeInterval, elapsed: TimeInterval, rate: Double, now: TimeInterval) -> Bool {
        elapsed >= 10 || abs(now - (sent + elapsed * rate)) > 1
    }

    func updateNowPlayingInfo() {
        guard let song = currentSong else { return }
        sentInfo = (nowPlayingInfoKey, currentTime, Date())
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist?.displayCredit ?? String(localized: "Unknown"),
            MPMediaItemPropertyAlbumTitle: song.album ?? String(localized: "Unknown"),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyPlaybackRate: heardRate,
            // What the rate returns to after a pause, so a car's progress bar keeps moving
            // on its own between updates instead of waiting for the next one.
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(playRate),
            // Without a media type the system does not reliably classify this as music,
            // which is what decides whether it appears where music is expected. The content
            // identifier gives the item a stable name across processes, so anything that
            // wants to resume or re-target this exact song has something to hold on to.
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyExternalContentIdentifier: song.id
        ]

        // "4 of 20", where the screen has room for it. Not for a song from "Add to Queue",
        // which has no place in the queue: it showed the previous song's. A preview keeps its
        // place while the full song waits there to take over.
        if queue.indices.contains(queueIndex), queue[queueIndex].id == song.id || song.isPreview {
            info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = queueIndex
            info[MPNowPlayingInfoPropertyPlaybackQueueCount] = queue.count
        }

        // A station has no length and no album: told it's live, the Lock Screen, Control
        // Center and the car say so themselves and drop the scrubber there is nothing to seek in.
        if song.isStation {
            info[MPNowPlayingInfoPropertyIsLiveStream] = true
            info[MPMediaItemPropertyPlaybackDuration] = nil
            info[MPMediaItemPropertyAlbumTitle] = nil
        }

        #if os(iOS)
        // An animated cover, kept from song to song within an album.
        if #available(iOS 26.0, *) {
            let cover = song.albumId ?? song.coverArt
            if cover != lockScreenCoverId {
                lockScreenCoverId = cover
                lockScreenCover = [:]
                if let cover {
                    Task {
                        guard let made = await ArtworkCache.shared.lockScreenCover(forCoverArt: cover) else { return }
                        await MainActor.run {
                            guard self.lockScreenCoverId == cover else { return }
                            self.lockScreenCover = [made.key: made.artwork]
                            self.updateNowPlayingInfo()
                        }
                    }
                }
            }
            info.merge(lockScreenCover) { _, animated in animated }
        }
        #endif

        // Use cached artwork immediately if available for this song
        if let artwork = cachedArtwork, cachedArtworkSongId == song.id {
            let mpArtwork = MPMediaItemArtwork(boundsSize: artwork.size) { _ in artwork }
            info[MPMediaItemPropertyArtwork] = mpArtwork
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            updateLiveActivity()
            updateWidget(song: song, artwork: artwork)
            return
        }

        // No cached artwork yet — the album's cover when it's on screen already (the song's
        // own id names another copy of it), else none; then fetch.
        let interim = (song.coverArt ?? song.albumId).flatMap { ArtworkCache.shared.cachedImageAnySize(forCoverArt: $0) }
            ?? song.albumId.flatMap { ArtworkCache.shared.cachedImageAnySize(forCoverArt: $0) }
        if let interim {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: interim.size) { _ in interim }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        updateLiveActivity()
        updateWidget(song: song, artwork: interim)

        if let coverArt = song.coverArt ?? song.albumId {
            // Same bucket as the Now Playing hero, so the lock screen usually costs the
            // server nothing — the image is already cached by the time it's needed.
            let artSize = ArtworkCache.fullSize
            let cacheKey = "\(coverArt)_\(artSize)"
            // Check ArtworkCache first (memory + disk)
            if let cached = ArtworkCache.shared.image(for: cacheKey) {
                cachedArtwork = cached
                cachedArtworkSongId = song.id
                let mpArtwork = MPMediaItemArtwork(boundsSize: cached.size) { _ in cached }
                info[MPMediaItemPropertyArtwork] = mpArtwork
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
                updateWidget(song: song, artwork: cached)
                return
            }
            // Fetch through ArtworkCache, NOT URLSession.shared: this fires on every song
            // change and used to bypass the artwork throttle entirely, adding an ungated
            // request to an endpoint that was already being saturated.
            if ServerManager.shared.currentServer != nil {
                let songId = song.id
                let albumId = song.albumId
                Task {
                    // A song with no art of its own falls back to its album's, as Now Playing does.
                    var image = await ArtworkCache.shared.fetchImage(coverArt: coverArt, requestSize: artSize, key: cacheKey)
                    if image == nil, let albumId, albumId != coverArt {
                        image = await ArtworkCache.shared.fetchImage(coverArt: albumId, requestSize: artSize, key: "\(albumId)_\(artSize)")
                    }
                    if let image {
                        await MainActor.run {
                            guard self.currentSong?.id == songId else { return }
                            self.cachedArtwork = image
                            self.cachedArtworkSongId = songId
                            // Rebuild info with current time, not stale captured values
                            self.updateNowPlayingInfo()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Live Activity

    /// Aura uses the SYSTEM Now Playing presentation (Dynamic Island, Lock Screen,
    /// Control Center) driven by `MPNowPlayingInfoCenter` — the standard media UI
    /// that Apple Music/Spotify get automatically — rather than a custom ActivityKit
    /// Live Activity. This is intentionally a no-op; it also ends any lingering
    /// custom activity so the system UI takes over. (The `MusicLiveActivity` widget
    /// stays in the target, unused, so re-enabling is a one-line change.)
    private func startLiveActivity(for song: Song) {
        #if os(iOS)
        Task {
            for activity in Activity<MusicPlaybackAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        #endif
    }

    /// Hands the song to the Home Screen widget, only when what it shows changes: the song,
    /// play/pause, or the cover arriving. A new song without its cover yet drops the old
    /// one, so the widget never pairs a title with the previous song's cover.
    private func updateWidget(song: Song, artwork: PlatformImage?) {
        MPRemoteCommandCenter.shared().likeCommand.isActive = song.isStarred
        #if os(iOS)
        let snapshot = NowPlayingSnapshot(songId: song.id, title: song.title,
                                          artist: song.artist?.displayCredit ?? "", isPlaying: isPlaying,
                                          isFavorite: song.isStarred)
        let coverArrived = artwork != nil && widgetCoverSongId != song.id
        guard snapshot != lastWidgetSnapshot || coverArrived else { return }
        lastWidgetSnapshot = snapshot
        if let url = NowPlayingSnapshot.coverURL {
            if coverArrived, let artwork {
                widgetCoverSongId = song.id
                let scale = min(1, 400 / max(artwork.size.width, artwork.size.height, 1))
                let size = CGSize(width: artwork.size.width * scale, height: artwork.size.height * scale)
                let small = artwork.preparingThumbnail(of: size) ?? artwork
                try? small.jpegData(compressionQuality: 0.8)?.write(to: url, options: .atomic)
            } else if widgetCoverSongId != song.id {
                try? FileManager.default.removeItem(at: url)
            }
        }
        snapshot.save()
        NowPlayingSnapshot.saveAccent(.appAccent)
        WidgetCenter.shared.reloadTimelines(ofKind: NowPlayingSnapshot.widgetKind)
        #endif
    }

    private func updateLiveActivity() {
        #if os(iOS)
        guard let song = currentSong, let activity = currentActivity else { return }

        let now = Date()
        if lastActivityWasPlaying == isPlaying, now.timeIntervalSince(lastActivityUpdateTime) < 1.0 { return }
        lastActivityUpdateTime = now
        lastActivityWasPlaying = isPlaying

        let coverURLString = stableCoverArtURL

        let state = MusicPlaybackAttributes.ContentState(
            isPlaying: isPlaying,
            songTitle: song.title,
            artist: song.artist?.displayCredit ?? String(localized: "Unknown"),
            album: song.album ?? String(localized: "Unknown"),
            elapsed: currentTime,
            duration: duration,
            coverArtURL: coverURLString
        )

        Task {
            let content = ActivityContent(state: state, staleDate: nil)
            await activity.update(content)
        }
        #endif
    }

    private func endLiveActivity() {
        #if os(iOS)
        guard let activity = currentActivity else { return }
        Task {
            await activity.end(nil, dismissalPolicy: .immediate)
            await MainActor.run { self.currentActivity = nil }
        }
        #endif
    }
}

// MARK: - Stream Title

/// Hands on a station's "StreamTitle" each time its stream announces one: the line a
/// station sends between its audio to say what's on, usually "Artist - Title".
private final class StreamTitleReader: NSObject, AVPlayerItemMetadataOutputPushDelegate {
    let output = AVPlayerItemMetadataOutput(identifiers: [AVMetadataIdentifier.icyMetadataStreamTitle.rawValue])
    private let onTitle: (String?) -> Void

    init(onTitle: @escaping (String?) -> Void) {
        self.onTitle = onTitle
        super.init()
        output.setDelegate(self, queue: .main)
    }

    func metadataOutput(_ output: AVPlayerItemMetadataOutput,
                        didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
                        from track: AVPlayerItemTrack?) {
        guard let item = groups.last?.items.first else { return }
        Task { @MainActor in
            // A station between songs sends an empty line, or just its " - ": back to "Radio".
            let text = (try? await item.load(.stringValue))?.trimmingCharacters(in: .whitespacesAndNewlines)
            onTitle(text?.contains(where: { $0.isLetter || $0.isNumber }) == true ? text : nil)
        }
    }
}

/// Which song row shows the song playing, told to that row alone. Each row reading the
/// player's current song made every row ever drawn in a list redraw on each new song: a
/// second's freeze on tapping a song, once Songs had been run through.
final class CurrentSongRows: @unchecked Sendable {
    static let shared = CurrentSongRows()
    private var flags: [String: CurrentRowFlag] = [:]
    private var current: String?

    func isCurrent(_ id: String) -> Bool { flag(id).on }

    /// From the player, on any thread: the flags are only touched on the main one.
    func set(_ id: String?) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.set(id) }
            return
        }
        guard id != current else { return }
        if let current { flags[current]?.on = false }
        current = id
        if let id { flags[id]?.on = true }
    }

    // ponytail: one small flag per song row ever drawn, never dropped; a few hundred KB for a
    // 22 000-song library run through end to end.
    private func flag(_ id: String) -> CurrentRowFlag {
        if let flag = flags[id] { return flag }
        let flag = CurrentRowFlag()
        flag.on = id == current
        flags[id] = flag
        return flag
    }
}

@Observable final class CurrentRowFlag {
    var on = false
}
