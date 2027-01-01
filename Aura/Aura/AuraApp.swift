import SwiftUI
import CarPlay
import Intents
import CoreSpotlight
import UserNotifications

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Stored when iOS relaunches us to deliver background download events;
    /// called by DownloadManager once the session has finished processing them.
    static var backgroundSessionCompletionHandler: (() -> Void)?

    /// Set before launch ends, or the tap that launched the app is lost.
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        application.shortcutItems = IconMenu.items
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        #if !APPSTORE_BUILD
        ArrivalNotice.shared.open(response.notification.request.content.userInfo)
        #endif
        done()
    }

    /// Vends the scene configuration. SwiftUI's generated Info.plist wipes the custom
    /// `UISceneConfigurations`, so the CarPlay scene must be registered here in code —
    /// otherwise CarPlay connects to an empty (black) scene. The phone window role falls
    /// through to a plain configuration that SwiftUI's `WindowGroup` drives as usual.
    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if connectingSceneSession.role == .carTemplateApplication {
            let config = UISceneConfiguration(name: "CarPlay", sessionRole: connectingSceneSession.role)
            config.delegateClass = CarPlaySceneDelegate.self
            return config
        }
        let config = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
        config.delegateClass = IconMenu.self
        return config
    }

    /// Upright on a phone screen. A wide screen — iPhone Duo open — turns with the device
    /// like any big display.
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        window?.traitCollection.horizontalSizeClass == .regular ? .allButUpsideDown : .portrait
    }

    /// "Joue du Kygo sur Aura". Asking for music by name is SiriKit's, not App Shortcuts':
    /// a shortcut phrase only matches values listed in advance, and nobody lists a library.
    func application(_ application: UIApplication, handlerFor intent: INIntent) -> Any? {
        intent is INPlayMediaIntent || intent is INUpdateMediaAffinityIntent ? SpokenRequestHandler() : nil
    }

    func application(_ application: UIApplication,
                     handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        #if !APPSTORE_BUILD
        if ArrivalNotice.owns(identifier) {
            ArrivalNotice.shared.woken(identifier, done: completionHandler)
            return
        }
        #endif
        AppDelegate.backgroundSessionCompletionHandler = completionHandler
        // Touching the singleton recreates the background session so the
        // pending delegate events (finished downloads) get delivered.
        _ = DownloadManager.shared
    }
}

/// The menu of the app's icon, held down on the Home Screen. Each line is one of our links.
final class IconMenu: NSObject, UIWindowSceneDelegate {
    static var items: [UIApplicationShortcutItem] {
        [("aura://resume", String(localized: "Resume"), "play.fill"),
         ("aura://favorites", String(localized: "Favorite Songs"), "heart.fill"),
         ("aura://search", String(localized: "Search"), "magnifyingglass"),
         ("aura://downloads", String(localized: "Downloads"), "arrow.down.circle")].map { link, title, symbol in
            UIApplicationShortcutItem(type: link, localizedTitle: title, localizedSubtitle: nil,
                                      icon: UIApplicationShortcutIcon(systemImageName: symbol))
        }
    }

    /// The app was closed: the line that opened it comes with the window.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let item = options.shortcutItem { open(item) }
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor item: UIApplicationShortcutItem,
                     completionHandler done: @escaping (Bool) -> Void) {
        open(item)
        done(true)
    }

    private func open(_ item: UIApplicationShortcutItem) {
        if let url = URL(string: item.type) { AuraURL.open(url) }
    }
}

@main
struct AuraApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var serverManager = ServerManager.shared
    @State private var audioPlayer = AudioPlayer.shared
    @State private var appSettings = AppSettings.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var wasInBackground = false
    @State private var showSplash = true
    @State private var showOnboarding = false
    /// True during first-launch onboarding — keeps ContentView hidden behind splash
    @State private var isFirstLaunchFlow = !UserDefaults.standard.bool(forKey: "hasCompletedOnboarding")

    init() {
        UIScrollView.appearance().showsVerticalScrollIndicator = false
        UIScrollView.appearance().showsHorizontalScrollIndicator = false
        applyThemeAppearance()
        WatchLink.shared.start()
        #if os(iOS)
        MetalArchiveLock.dropEarly()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                OrientationRefresher()
                ContentView()
                    // An iPad is read from further away: text starts a size up, and a larger
                    // size picked in Settings still wins.
                    .dynamicTypeSize(BottomChrome.isPad ? .xLarge ... .accessibility5 : .xSmall ... .accessibility5)
                    .environment(serverManager)
                    .environment(audioPlayer)
                    .preferredColorScheme(appSettings.appearanceMode.colorScheme)
                    .tint(appSettings.activeTheme.accentColor)
                    .toggleStyle(AccentSwitchStyle())
                    .environment(\.appAccentColor, appSettings.activeTheme.accentColor)
                    .onOpenURL { AuraURL.open($0) }
                    .onContinueUserActivity(CSSearchableItemActionType) { SpokenRequestHandler.play($0) }
                    #if os(iOS)
                    // Hung outside the .tint above, these sheets get the accent from here.
                    .sheet(item: Bindable(AuraCompare.shared).friend) { AuraCompareView(theirs: $0).appAccented() }
                    #if os(iOS)
                    .sheet(isPresented: Bindable(ImportReview.shared).isPresented) { ImportReviewSheet().appAccented() }
                    .sheet(item: Bindable(SongInfoEdit.shared).song) { SongInfoEditor(song: $0).appAccented() }
                    #endif
                    #endif
                    #if os(iOS)
                    // On a cold launch the scene starts active and onChange never fires: the
                    // imports' review waits for the downloads list to be read, then opens.
                    .task {
                        try? await Task.sleep(for: .seconds(2))
                        DownloadManager.shared.completeImported()
                    }
                    #endif
                    .onChange(of: scenePhase) { oldPhase, newPhase in
                        // No auto-open of NowPlayingView on return from background.
                        // Dynamic Island / Control Center / Lock Screen taps already
                        // trigger isShowingNowPlaying via remote command handlers.

                        // Persist the session (song + queue + live position) as soon as we
                        // leave the foreground, so a cold relaunch resumes where we were —
                        // iOS may terminate a backgrounded app with no further callback.
                        #if os(iOS)
                        if newPhase == .active {
                            SharedFind.shared.takePending()
                            DownloadManager.shared.completeImported()
                        }
                        #endif
                        if newPhase == .inactive || newPhase == .background {
                            audioPlayer.persistPlaybackState()
                            // On the way out, while the app still counts as in front: a
                            // transfer started once it is in the background is left to
                            // iOS's discretion and can wait for hours.
                            DownloadManager.shared.handOffQueueForBackground()
                            #if os(iOS)
                            MetalArchiveLock.drop()
                            #endif
                        }
                        // Back in the app: online or offline is decided again, from the
                        // connection as it is now, not as it was when the app was left.
                        if newPhase == .background {
                            wasInBackground = true
                            audioPlayer.saveQueueOnServer()
                            RemoteLink.shared.pauseDiscovery()
                            #if os(iOS)
                            CastLink.shared.pauseDiscovery()
                            #endif
                        } else if newPhase == .active && wasInBackground {
                            wasInBackground = false
                            if !isFirstLaunchFlow, serverManager.currentServer != nil {
                                RemoteLink.shared.start()
                                #if os(iOS)
                                CastLink.shared.start()
                                #endif
                            }
                            Task {
                                await serverManager.settleModeOnOpen()
                                audioPlayer.resumeQueueFromServer()
                                await DownloadManager.shared.syncKeptPlaylists()
                            }
                        }
                    }
                    .onChange(of: appSettings.offlineMode) { _, offline in
                        if offline { audioPlayer.refillWithDownloadsIfNothingAhead() }
                    }
                    .onChange(of: appSettings.activeTheme) { _, _ in
                        applyThemeAppearance()
                        forceUIKitRefresh()
                    }
                    .onChange(of: appSettings.appAccentColor) { _, accent in
                        // Not for a custom colour: it's set from inside the colour picker,
                        // and re-mounting the window's views under it would close it.
                        if accent != .custom { forceUIKitRefresh() }
                    }

                if showSplash {
                    SplashScreen()
                        .transition(.opacity.animation(.easeOut(duration: 0.4)))
                        .zIndex(1)
                }
            }
            // Opens online if the server answers, offline if it doesn't — decided while the
            // splash is up, so the app usually appears in the right mode from the start.
            .task {
                await serverManager.settleModeOnOpen()
                audioPlayer.resumeQueueFromServer()
                // Ready before the first search, not started by it.
                LibraryIndex.shared.refreshIfNeeded()
                await DownloadManager.shared.syncKeptPlaylists()
                // The widget picker should have playlists even before Home or Playlists
                // has loaded its first server reply this launch.
                PlaylistWidgetStore.seedIfEmpty(from: OfflinePlaylistsStore.shared.playlists.map(\.asPlaylist))
            }
            .task { await SharePlay.shared.observeSessions() }
            .alert(SharePlay.shared.notice ?? "", isPresented: Binding(
                get: { SharePlay.shared.notice != nil },
                set: { if !$0 { SharePlay.shared.notice = nil } })) {}
            .task {
                // The welcome wall's covers load during the splash, so they are there when
                // the first screen appears.
                if isFirstLaunchFlow || !serverManager.hasLibrary {
                    Task { await CoverWallStore.shared.load() }
                }
                // Pinned playlists follow you between devices; start listening for the
                // Mac's changes before anything can touch them here.
                PinSync.shared.start()
                SettingsSync.shared.start()
                // Looking for other Auras is what makes iOS ask for the local network: on a
                // first launch it waits for the onboarding, which explains it first.
                let onboarding = isFirstLaunchFlow || !serverManager.hasLibrary
                if !onboarding {
                    RemoteLink.shared.start()
                    #if os(iOS)
                    CastLink.shared.start()
                    #endif
                }
                // Spoken shortcut phrases match a parameter only against values handed to
                // the system in advance, so the vocabulary has to be refreshed whenever the
                // library might have changed — a playlist made on the web will not be
                // sayable until this runs.
                AuraAppShortcuts.updateAppShortcutParameters()
                SpokenRequestHandler.prepare(ask: !onboarding)
                // The whole press (~1.15 s) only on a first launch. After that, only as long as
                // the app takes to start (#64): Home opens from its cached copy, so any longer
                // only delays it.
                try? await Task.sleep(for: .seconds(isFirstLaunchFlow ? 1.5 : 0.8))
                if isFirstLaunchFlow {
                    // First launch: show onboarding immediately, keep splash behind it
                    showOnboarding = true
                    // Small delay then fade splash so onboarding aurora is seamless
                    try? await Task.sleep(for: .seconds(0.3))
                    showSplash = false
                } else {
                    showSplash = false
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .replayWelcome)) { _ in showOnboarding = true }
            .fullScreenCover(isPresented: $showOnboarding) {
                OnboardingView {
                    UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
                    isFirstLaunchFlow = false
                    RemoteLink.shared.start()
                    #if os(iOS)
                    CastLink.shared.start()
                    #endif
                    SpokenRequestHandler.prepare(ask: false)
                }
                .environment(serverManager)
                .environment(audioPlayer)
                .interactiveDismissDisabled() // Prevent swipe-to-dismiss
            }
        }
    }

    private func applyThemeAppearance() {
        let theme = AppSettings.shared.activeTheme

        let displayLarge = AppTypography.uiDisplay(34)
        let displayInline = AppTypography.uiDisplay(17)

        if theme.usePureBlack {
            let black = UIColor.black
            UITableView.appearance().backgroundColor = black
            UICollectionView.appearance().backgroundColor = black
            UINavigationBar.appearance().barTintColor = black
            // Tab bar: no UIKit overrides — iOS 26 liquid glass handles it
            let navBarAppearance = UINavigationBarAppearance()
            navBarAppearance.configureWithOpaqueBackground()
            navBarAppearance.backgroundColor = black
            navBarAppearance.titleTextAttributes = [.foregroundColor: UIColor.white, .font: displayInline]
            navBarAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor.white, .font: displayLarge]
            UINavigationBar.appearance().standardAppearance = navBarAppearance
            let scrollEdge = UINavigationBarAppearance()
            scrollEdge.configureWithTransparentBackground()
            scrollEdge.titleTextAttributes = [.foregroundColor: UIColor.white, .font: displayInline]
            scrollEdge.largeTitleTextAttributes = [.foregroundColor: UIColor.white, .font: displayLarge]
            UINavigationBar.appearance().scrollEdgeAppearance = scrollEdge
        } else {
            UITableView.appearance().backgroundColor = nil
            UICollectionView.appearance().backgroundColor = nil
            UINavigationBar.appearance().barTintColor = nil
            let navBarAppearance = UINavigationBarAppearance()
            navBarAppearance.configureWithDefaultBackground()
            navBarAppearance.titleTextAttributes = [.font: displayInline]
            navBarAppearance.largeTitleTextAttributes = [.font: displayLarge]
            UINavigationBar.appearance().standardAppearance = navBarAppearance
            UINavigationBar.appearance().scrollEdgeAppearance = navBarAppearance
        }
    }

    private func forceUIKitRefresh() {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                for view in window.subviews {
                    view.removeFromSuperview()
                    window.addSubview(view)
                }
            }
        }
    }
}

struct SplashScreen: View {
    @State private var glyphScale: CGFloat = 1

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Drifting aurora blobs in the colour chosen in Settings, there from the first
            // frame (they used to grow in, leaving the screen black for half a second),
            // deliberately soft:
            // the accent is never the field, only a glow on black under the white wordmark.
            TimelineView(.animation) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                ZStack {
                    // Top-left rose glow
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color.appAccent.opacity(0.60),
                                    Color.appAccent.opacity(0.28),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 20,
                                endRadius: 220
                            )
                        )
                        .frame(width: 440, height: 440)
                        .offset(
                            x: -80 + CGFloat(sin(t * 0.4)) * 30,
                            y: -200 + CGFloat(cos(t * 0.3)) * 25
                        )
                        .scaleEffect(1.15 + CGFloat(sin(t * 0.5)) * 0.05)

                    // Center-right rose glow
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color.appAccent.opacity(0.46),
                                    Color.appAccent.opacity(0.20),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 30,
                                endRadius: 200
                            )
                        )
                        .frame(width: 380, height: 380)
                        .offset(
                            x: 100 + CGFloat(cos(t * 0.35)) * 25,
                            y: 50 + CGFloat(sin(t * 0.45)) * 30
                        )
                        .scaleEffect(1.1 + CGFloat(cos(t * 0.4)) * 0.05)

                    // Bottom soft blush
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color.appAccent.opacity(0.34),
                                    Color.appAccent.opacity(0.14),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: 180
                            )
                        )
                        .frame(width: 360, height: 360)
                        .offset(
                            x: -40 + CGFloat(sin(t * 0.5)) * 20,
                            y: 250 + CGFloat(cos(t * 0.35)) * 20
                        )
                        .scaleEffect(1.2 + CGFloat(sin(t * 0.3)) * 0.06)

                    // Extra subtle highlight glow — adds depth
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color.appAccent.opacity(0.20),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: 150
                            )
                        )
                        .frame(width: 300, height: 300)
                        .offset(
                            x: CGFloat(cos(t * 0.6)) * 60,
                            y: -50 + CGFloat(sin(t * 0.4)) * 50
                        )
                        .scaleEffect(1.0)
                }
                .blur(radius: 65)
            }

            // Film grain overlay
            GrainOverlay()
                .opacity(0.08)
                .blendMode(.overlay)
                .ignoresSafeArea()

            // The glyph alone, where the launch screen left it, pressed once like a button.
            AppIconGlyph().fill(.white).frame(width: 30.4, height: 34.8)
                .scaleEffect(glyphScale)
        }
        .ignoresSafeArea()
        .task {
            // One press, as a finger on a button: it gives (ease-in, 0.12 s, to 88 %), then
            // is let go on a spring — a damped oscillation, x(t) = e^(-ζωt)·cos(ωt), with
            // ζ ≈ 0.45 — that passes its size once, a little less the second time, and is
            // still by ~1.15 s. The screen holds it still until 1.5 s, then fades: the
            // motion is over well before Home shows.
            try? await Task.sleep(for: .seconds(0.15))
            withAnimation(.easeIn(duration: 0.12)) { glyphScale = 0.88 }
            try? await Task.sleep(for: .seconds(0.12))
            withAnimation(.spring(duration: 0.85, bounce: 0.45)) { glyphScale = 1 }
        }
    }
}

/// The app icon's play glyph, path for path from AppIcon.icon/Assets/play_glyph.svg,
/// scaled from its own bounds (x 400–704.9, y 337.3–686.7) into the frame.
struct AppIconGlyph: Shape {
    /// Play points the same way in every language.
    var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }

    func path(in r: CGRect) -> Path {
        let ox = 400.0, oy = 337.3, w = 304.9, h = 349.4
        func p(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: r.minX + (x - ox) / w * r.width, y: r.minY + (y - oy) / h * r.height)
        }
        var path = Path()
        path.move(to: p(494.2, 356.8))
        path.addQuadCurve(to: p(400, 410), control: p(400, 300))
        path.addLine(to: p(400, 614))
        path.addQuadCurve(to: p(494.2, 667.2), control: p(400, 724))
        path.addLine(to: p(657.8, 568.8))
        path.addQuadCurve(to: p(657.8, 455.2), control: p(752, 512))
        path.closeSubpath()
        return path
    }
}

/// Procedural film grain using a Canvas
struct GrainOverlay: View {
    @State private var seed: UInt64 = 0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 8.0)) { timeline in
            Canvas { context, size in
                let w = Int(size.width)
                let h = Int(size.height)
                let step = 4 // pixel step for performance
                var rng = SplitMix64(state: UInt64(timeline.date.timeIntervalSince1970 * 1000))
                for y in stride(from: 0, to: h, by: step) {
                    for x in stride(from: 0, to: w, by: step) {
                        let brightness = Double(rng.next() % 256) / 255.0
                        context.fill(
                            Path(CGRect(x: x, y: y, width: step, height: step)),
                            with: .color(.white.opacity(brightness))
                        )
                    }
                }
            }
        }
    }
}

/// Fast PRNG for grain noise
struct SplitMix64 {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        z = z ^ (z >> 31)
        return z
    }
}

// MARK: - Music asked for by name

/// Answers what is asked of Aura out loud by name: "play Kygo", "play some jazz", "play
/// this album next", "I like this song". The request is searched on the server as said.
final class SpokenRequestHandler: NSObject, INPlayMediaIntentHandling, INUpdateMediaAffinityIntentHandling {
    private enum Kind: String { case artist, album, song, playlist, genre, favourites, resume }
    private static let vocabularyLimit = 1000

    /// Asks once for Siri, then tells it what it cannot guess: the names in this library,
    /// which it would otherwise mishear, and what gets played here, which it then offers.
    /// Without `ask`, a Siri never asked about stays unasked: the onboarding asks for it.
    /// Sideloaded builds have no Siri entitlement, and even reading the status aborts iOS,
    /// so the whole integration is left to the App Store build and to Debug builds signed with it.
    static func prepare(ask: Bool = true) {
#if APPSTORE_BUILD || DEBUG
        AudioPlayer.shared.sourceStarted = donate
        AudioPlayer.shared.songStarted = donate
        guard ask || INPreferences.siriAuthorizationStatus() != .notDetermined else { return }
        INPreferences.requestSiriAuthorization { status in
            guard status == .authorized else { return }
            Task {
                guard let server = ServerManager.shared.currentServer else { return }
                let client = SubsonicClient.shared
                let artists = (try? await client.getArtists(server: server)) ?? []
                let playlists = (try? await client.getPlaylists(server: server)) ?? []
                let favourites = (try? await client.getStarred2(server: server))?.artist ?? []
                let frequent = (try? await client.getAlbumList2(server: server, type: "frequent", size: 500)) ?? []
                let recent = (try? await client.getAlbumList2(server: server, type: "recent", size: 500)) ?? []
                // The library on the phone knows who sings each song; it takes a moment to load.
                for _ in 0..<40 where !LibraryIndex.shared.isReady { try? await Task.sleep(for: .seconds(0.5)) }
                let songs = LibraryIndex.shared.songs ?? []
                // The songs of "Play … on Aura" come from it: on a first launch it was empty.
                AuraAppShortcuts.updateAppShortcutParameters()
                let likeliest = await Task.detached(priority: .utility) { Self.likeliest(songs) }.value
                let names = vocabulary([
                    favourites.map(\.name),
                    likeliest,
                    (frequent + recent).flatMap { SongQuery.artistNames($0.artist ?? "") },
                    artists.sorted { ($0.albumCount ?? 0) > ($1.albumCount ?? 0) }.map(\.name),
                ])
                AppLogger.shared.log("🗣 Siri knows \(names.count) artists, from \(names.prefix(5).joined(separator: ", "))")
                INVocabulary.shared().setVocabularyStrings(NSOrderedSet(array: names), of: .mediaMusicArtistName)
                // How much music is here: one of the things Siri goes by to pick an app.
                if let count = (try? await client.getScanStatus(server: server))?.count {
                    let context = INMediaUserContext()
                    context.numberOfLibraryItems = count
                    context.becomeCurrent()
                }
                INVocabulary.shared().setVocabularyStrings(
                    NSOrderedSet(array: Array(playlists.map(\.name).prefix(vocabularyLimit))),
                    of: .mediaPlaylistTitle)
                await index(songs, of: server)
            }
        }
#endif
    }

    /// Who sings the songs played most, then the songs just added. Albums alone miss them:
    /// a "Forever" on a compilation, added this week and never played, names no one.
    static func likeliest(_ songs: [Song]) -> [String] {
        let played = songs.filter { ($0.playCount ?? 0) > 0 }
            .sorted { ($0.playCount ?? 0) > ($1.playCount ?? 0) }.prefix(500)
        let added = songs.sorted { ($0.created ?? "") > ($1.created ?? "") }.prefix(1000)
        return (played + added).flatMap { SongQuery.artistNames($0.artist ?? "") }
    }

    /// Names for Siri, the likeliest to be asked for first. It weighs them by their order and
    /// may not read a long list to the end: cut from an alphabetical one, a large library's
    /// "Chris Brown" was never among them.
    static func vocabulary(_ lists: [[String]]) -> [String] {
        var seen = Set<String>()
        return Array(lists.joined().filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(vocabularyLimit))
    }

    /// Tells the system an album, a playlist or an artist was just played, so that it can
    /// offer it again on the Lock Screen, in Spotlight and in CarPlay — and so that a
    /// name asked for later leans towards what is actually listened to here.
    private static func donate(_ source: PlaybackSource) {
        let container: INMediaItem
        switch source {
        case .album(let id, let name) where !id.isEmpty: container = item(.album, id: id, title: name)
        case .playlist(let id, let name) where !id.isEmpty: container = item(.playlist, id: id, title: name)
        case .artist(let id, let name) where !id.isEmpty: container = item(.artist, id: id, title: name)
        case .genre(let name): container = item(.genre, id: name, title: name)
        default: return
        }
        let intent = INPlayMediaIntent(
            mediaItems: nil, mediaContainer: container, playShuffled: nil,
            playbackRepeatMode: .unknown, resumePlayback: nil,
            playbackQueueLocation: .unknown, playbackSpeed: nil, mediaSearch: nil)
        INInteraction(intent: intent, response: nil).donate(completion: nil)
    }

    /// Each song heard, with who sings it. Siri asked "which video?" for "Forever by Chris
    /// Brown on Aura": nothing had ever told it that Aura has that song.
    private static func donate(_ song: Song) {
        let intent = INPlayMediaIntent(
            mediaItems: [INMediaItem(identifier: "song:\(song.id)", title: song.title, type: .song,
                                     artwork: nil, artist: song.artist)],
            mediaContainer: nil, playShuffled: nil, playbackRepeatMode: .unknown, resumePlayback: nil,
            playbackQueueLocation: .unknown, playbackSpeed: nil, mediaSearch: nil)
        INInteraction(intent: intent, response: nil).donate(completion: nil)
    }

    // MARK: Spotlight

    private static let spotlight = CSSearchableIndex(name: "songs", protectionClass: .completeUntilFirstUserAuthentication)
    private static let spotlightKey = "spotlightSongs"

    /// Every song in the iPhone's own search, where Siri looks up a title before it picks an
    /// app; and where a song can be found and played without opening Aura first. Written
    /// again only when the library has changed.
    private static func index(_ songs: [Song], of server: ServerConfig) async {
        let key = "\(server.id) \(songs.count) \(songs.compactMap(\.created).max() ?? "")"
        guard !songs.isEmpty, UserDefaults.standard.string(forKey: spotlightKey) != key else { return }
        do {
            try await spotlight.deleteSearchableItems(withDomainIdentifiers: ["songs"])
            for start in stride(from: 0, to: songs.count, by: 1000) {
                try await spotlight.indexSearchableItems(songs[start..<min(start + 1000, songs.count)].map(searchable))
            }
            UserDefaults.standard.set(key, forKey: spotlightKey)
            AppLogger.shared.log("🗣 \(songs.count) songs in the iPhone's search")
        } catch {
            AppLogger.shared.log("🗣 The iPhone's search took no songs: \(error.localizedDescription)")
        }
    }

    private static func searchable(_ song: Song) -> CSSearchableItem {
        let about = CSSearchableItemAttributeSet(contentType: .audio)
        about.title = song.title
        about.artist = song.artist
        about.album = song.album
        about.musicalGenre = song.genre
        about.contentDescription = [song.artist, song.album].compactMap { $0 }.joined(separator: " · ")
        about.playCount = song.playCount.map { NSNumber(value: $0) }
        about.duration = song.duration.map { NSNumber(value: $0) }
        let item = CSSearchableItem(uniqueIdentifier: "song:\(song.id)", domainIdentifier: "songs", attributeSet: about)
        item.expirationDate = .distantFuture
        return item
    }

    /// A song tapped in the iPhone's search.
    static func play(_ activity: NSUserActivity) {
        guard let found = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
              found.hasPrefix("song:"), let server = ServerManager.shared.currentServer else { return }
        let id = String(found.dropFirst("song:".count))
        Task {
            var song = await LibraryIndex.shared.songs?.first { $0.id == id }
            if song == nil { song = try? await SubsonicClient.shared.getSong(server: server, id: id) }
            guard let song else { return AppLogger.shared.log("🔎 \(found): nothing to play") }
            AudioPlayer.shared.playSong(song, source: .search(query: song.title))
        }
    }

    // MARK: Play

    func resolveMediaItems(for intent: INPlayMediaIntent) async -> [INPlayMediaMediaItemResolutionResult] {
        guard let found = await Self.find(intent.mediaSearch) else { return [.unsupported()] }
        return [.success(with: found)]
    }

    /// What was asked for, in the library.
    static func find(_ search: INMediaSearch?) async -> INMediaItem? {
        let genre = search?.genreNames?.first
        let named = search?.mediaName ?? search?.albumName
        let said = [named, search?.artistName, genre].compactMap { $0 }.first { !$0.isEmpty }
        AppLogger.shared.log("🗣 Siri asked for title: \(search?.mediaName ?? "none"), artist: \(search?.artistName ?? "none"), album: \(search?.albumName ?? "none"), type: \(search?.mediaType.rawValue ?? 0)")
        // Nothing named: "play Aura", "play my music on Aura".
        guard let said else {
            let mine = search?.reference == .my
            return Self.item(mine ? .favourites : .resume, id: "", title: "Aura")
        }
        guard let server = ServerManager.shared.currentServer else { return nil }
        let client = SubsonicClient.shared
        // "Carry On by Kygo": the song and its artist go to the search together, which
        // is what tells that song from every other one of the same name.
        let both = [named, search?.artistName].compactMap { $0 }.filter { !$0.isEmpty }
        let query = both.count == 2 ? both.joined(separator: " ") : said
        // Asked for together with the search: Siri gives up on an answer that takes too long.
        async let everyPlaylist = try? client.getPlaylists(server: server)
        async let everyGenre = try? client.getGenres(server: server)
        // The phone's own copy of the library answers first: a server that was asleep took
        // eight seconds, and Siri gives up after ten.
        if let mine = await onPhone(search) { return mine }
        // "Miss Rachel" for "Ms. Rachel": as said, then spelled the way libraries write it,
        // then without the "on" of "on Aura".
        var found: SearchResult3?
        for attempt in [query, Self.key(query), Self.withoutOn(query)] where found.map(Self.isEmpty) ?? true {
            found = try? await client.search3(
                server: server, query: attempt, artistCount: 5, albumCount: 5, songCount: 5)
        }
        guard let found else { return nil }
        let playlists = (await everyPlaylist ?? []).filter { Self.same($0.name, said) || Self.same($0.name, Self.withoutOn(said)) }
        let style = genre ?? said
        let genres = (await everyGenre ?? []).filter { Self.same($0.value, style) || Self.same($0.value, Self.withoutOn(style)) }

        let artists = (found.artist ?? []).map { Self.item(.artist, id: $0.id, title: $0.name) }
        let albums = (found.album ?? []).map { Self.item(.album, id: $0.id, title: $0.name, artist: $0.artist) }
        let songs = (found.song ?? []).map { Self.item(.song, id: $0.id, title: $0.title, artist: $0.artist) }
        let lists = playlists.map { Self.item(.playlist, id: $0.id, title: $0.name) }
        let styles = genres.map { Self.item(.genre, id: $0.value, title: $0.value) }

        // What Siri understood the request to be comes first; then whatever carries the
        // exact name said; then the likeliest thing meant by a bare name, the artist.
        let typed: [INMediaItem]
        switch search?.mediaType {
        case .artist: typed = artists
        case .album: typed = albums
        case .song: typed = songs
        case .playlist: typed = lists
        case .genre: typed = styles
        default: typed = genre != nil ? styles : []
        }
        // With an artist given alongside a title, the title is what was asked for.
        let all = both.count == 2 ? songs + albums + artists : artists + lists + albums + songs + styles
        let title = named ?? said
        let exact = all.first { Self.same($0.title ?? "", title) }
            ?? all.first { Self.same($0.title ?? "", Self.withoutOn(title)) }
        guard let pick = typed.first ?? exact ?? all.first else {
            AppLogger.shared.log("🗣 Siri: nothing found for \(query)")
            return nil
        }
        return pick
    }

    /// iOS 27 hands over what was said in one piece, "Forever de Chris Brown". A name that is
    /// exactly that comes first ("Cœur de pirate"), then a title and its artist, then the nearest.
    static func find(said: String) async -> INMediaItem? {
        AppLogger.shared.log("🗣 Siri (iOS 27) asked for \(said)")
        let said = withoutApp(said)
        let whole = await find(INMediaSearch(mediaName: said))
        if let whole, same(whole.title ?? "", said) { return whole }
        for (title, artist) in readings(said) {
            if let found = await find(INMediaSearch(mediaName: title, artistName: artist)) { return found }
        }
        return whole
    }

    /// Every way to read "Forever de Chris Brown" as a title and its artist.
    /// ponytail: needs spaces and the title first, so not Japanese or Chinese; those go as one piece.
    static func readings(_ said: String) -> [(title: String, artist: String)] {
        let words = said.components(separatedBy: " ").filter { !$0.isEmpty }
        return words.indices.dropFirst().dropLast().filter { byWords.contains(words[$0].lowercased()) }.map {
            (words[..<$0].joined(separator: " "), words[($0 + 1)...].joined(separator: " "))
        }
    }

    private static let byWords: Set<String> = [
        "by", "de", "du", "des", "par", "von", "di", "dei", "del", "da", "do", "dos", "por", "per", "van",
        "door", "av", "af", "fra", "od", "przez", "от", "від", "của", "oleh", "dari", "من", "של", "โดย",
    ]

    /// "Forever sur Aura" is a request for "Forever", should the app's name be left on it.
    static func withoutApp(_ said: String) -> String {
        let words = said.components(separatedBy: " ").filter { !$0.isEmpty }
        guard words.count > 2, ["aura", "ora"].contains(words[words.count - 1].lowercased()),
              linking.contains(words[words.count - 2].lowercased()) else { return said }
        return words.dropLast(2).joined(separator: " ")
    }

    /// Something Siri was given before, by its identifier: a saved shortcut keeps only that.
    static func item(identifier: String) async -> INMediaItem? {
        guard let colon = identifier.firstIndex(of: ":"), let kind = Kind(rawValue: String(identifier[..<colon])) else { return nil }
        let id = String(identifier[identifier.index(after: colon)...])
        if kind == .genre { return item(kind, id: id, title: id) }
        if kind == .favourites || kind == .resume { return item(kind, id: "", title: "Aura") }
        guard let server = ServerManager.shared.currentServer else { return nil }
        let client = SubsonicClient.shared
        switch kind {
        case .artist: return (try? await client.getArtist(server: server, id: id)).map { item(kind, id: id, title: $0.name) }
        case .album: return (try? await client.getAlbum(server: server, id: id)).map { item(kind, id: id, title: $0.name, artist: $0.artist) }
        case .playlist: return (try? await client.getPlaylist(server: server, id: id)).map { item(kind, id: id, title: $0.name) }
        default: return (try? await client.getSong(server: server, id: id)).map { item(kind, id: id, title: $0.title, artist: $0.artist) }
        }
    }

    func handle(intent: INPlayMediaIntent) async -> INPlayMediaIntentResponse {
        // Asked for by voice it arrives as an item; offered back by the system from
        // something played before, as the container that was donated.
        guard let item = intent.mediaItems?.first ?? intent.mediaContainer,
              let identifier = item.identifier, let colon = identifier.firstIndex(of: ":"),
              let kind = Kind(rawValue: String(identifier[..<colon])) else {
            // "Resume on Aura" names nothing at all.
            await AudioPlayer.shared.playSomething()
            return await Self.outcome()
        }
        let id = String(identifier[identifier.index(after: colon)...])
        let name = item.title ?? ""
        if kind == .resume {
            await AudioPlayer.shared.playSomething()
            return await Self.outcome()
        }
        guard let server = ServerManager.shared.currentServer else {
            return INPlayMediaIntentResponse(code: .failureNoUnplayedContent, userActivity: nil)
        }
        let client = SubsonicClient.shared
        var songs: [Song] = []
        var source = PlaybackSource.unknown
        // An artist, a genre and one's favourites are always shuffled: none has an order.
        var shuffle = intent.playShuffled ?? false
        switch kind {
        case .artist:
            let top = (try? await client.getTopSongs(server: server, artistName: name)) ?? []
            let names = await LibraryIndex.shared.artistNames
            let rest = ((try? await client.search3(server: server, query: name, artistCount: 0,
                                                   albumCount: 0, songCount: 100))?.song ?? [])
                .filter { credits($0.artist, name, known: names) }
            let known = Set(top.map(\.id))
            songs = top + rest.filter { !known.contains($0.id) }
            source = .artist(id: id, name: name)
            shuffle = true
        case .album:
            songs = (try? await client.getAlbum(server: server, id: id))?.song ?? []
            source = .album(id: id, name: name)
        case .playlist:
            songs = (try? await client.getPlaylist(server: server, id: id))?.entry ?? []
            source = .playlist(id: id, name: name)
        case .song:
            // By id: a search for the bare title ("Forever") can miss the one Siri picked.
            if let mine = await LibraryIndex.shared.songs(ids: [id])[id] {
                songs = [mine]
            } else {
                songs = (try? await client.getSong(server: server, id: id)).map { [$0] } ?? []
            }
            source = .search(query: name)
        case .genre:
            songs = (try? await client.getSongsByGenre(server: server, genre: id, count: 100)) ?? []
            source = .genre(name: id)
            shuffle = true
        case .favourites:
            songs = (try? await client.getStarred2(server: server))?.song ?? []
            source = .favorites
            shuffle = true
        case .resume:
            break
        }
        guard !songs.isEmpty else {
            AppLogger.shared.log("🗣 Nothing to play for \(identifier)")
            return INPlayMediaIntentResponse(code: .failureNoUnplayedContent, userActivity: nil)
        }
        let queue = songs, from = source, mixed = shuffle, place = intent.playbackQueueLocation
        await MainActor.run {
            let player = AudioPlayer.shared
            switch place {
            // "Play this next", "add this to the queue": what is playing is left alone.
            case .next where player.currentSong != nil:
                queue.prefix(50).reversed().forEach { player.playNext($0) }
            case .later where player.currentSong != nil:
                player.addToQueue(queue)
            default:
                if mixed {
                    player.playShuffled(queue, source: from)
                } else {
                    player.playSong(queue[0], fromQueue: queue, startIndex: 0, source: from)
                }
            }
        }
        if place == .next || place == .later { return INPlayMediaIntentResponse(code: .success, userActivity: nil) }
        return await Self.outcome()
    }

    /// "Now playing" only once sound comes out; otherwise Siri says it could not.
    private static func outcome() async -> INPlayMediaIntentResponse {
        let started = await AudioPlayer.shared.soundStarted()
        if !started { AppLogger.shared.log("🗣 Siri: playback never started") }
        return INPlayMediaIntentResponse(code: started ? .success : .failure, userActivity: nil)
    }

    // MARK: Like

    /// "I like this song" always means the one playing: nothing else can be pointed at
    /// by voice.
    func resolveMediaItems(for intent: INUpdateMediaAffinityIntent) async -> [INUpdateMediaAffinityMediaItemResolutionResult] {
        guard let song = await MainActor.run(body: { AudioPlayer.shared.currentSong }) else {
            return [.unsupported()]
        }
        return [.success(with: Self.item(.song, id: song.id, title: song.title))]
    }

    func handle(intent: INUpdateMediaAffinityIntent) async -> INUpdateMediaAffinityIntentResponse {
        let done = await MainActor.run { () -> Bool in
            let player = AudioPlayer.shared
            guard let song = player.currentSong else { return false }
            // The player only toggles, so it is asked to only when that changes something.
            if (intent.affinityType == .like) != song.isStarred { player.toggleFavorite() }
            return true
        }
        return INUpdateMediaAffinityIntentResponse(code: done ? .success : .failure, userActivity: nil)
    }

    private static func item(_ kind: Kind, id: String, title: String, artist: String? = nil) -> INMediaItem {
        let type: INMediaItemType
        switch kind {
        case .artist: type = .artist
        case .album: type = .album
        case .song: type = .song
        case .playlist: type = .playlist
        case .genre: type = .genre
        case .favourites, .resume: type = .music
        }
        return INMediaItem(identifier: "\(kind.rawValue):\(id)", title: title, type: type, artwork: nil, artist: artist)
    }

    /// "kygo" is "Kygo", and "beyonce" is "Beyoncé".
    private static func same(_ a: String, _ b: String) -> Bool { key(a) == key(b) }

    private static let spoken = ["miss": "ms", "mister": "mr", "missus": "mrs", "doctor": "dr",
                                 "saint": "st", "and": "&", "n": "&"]

    /// A name the way it is said and the way it is written meet here: "Miss Rachel" and
    /// "Ms. Rachel", "Guns and Roses" and "Guns N' Roses", "The Weeknd" and "Weeknd".
    static func key(_ name: String) -> String {
        let words = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.union(["&"]).inverted)
            .filter { !$0.isEmpty }.map { spoken[$0] ?? $0 }
        return (words.first == "the" && words.count > 1 ? words.dropFirst() : words[...]).joined(separator: " ")
    }

    /// "Joue Forever de Chris Brown sur Aura": Siri takes "Aura" away and can leave the word
    /// before it on the name, so the artist asked for is "Chris Brown sur"; or it hears both
    /// as one more name, "Chris Brown Aurora", "Kygo CORA". Tried only once the name as said
    /// finds nothing: "Carry On" and "Come With" are real titles, and Aurora sings.
    static func withoutOn(_ name: String) -> String {
        var words = key(name).components(separatedBy: " ")
        if words.count > 1, let last = words.last, last.count <= 6, last.hasSuffix("ora") || last.hasSuffix("ura") {
            words.removeLast()
        }
        if words.count > 1, let last = words.last, linking.contains(last) { words.removeLast() }
        return words.joined(separator: " ")
    }

    // MARK: Found on the phone

    /// A song and who sings it, or an artist alone, in the library the phone holds.
    private static func onPhone(_ search: INMediaSearch?) async -> INMediaItem? {
        let type = search?.mediaType ?? .unknown
        guard [.unknown, .music, .song, .artist].contains(type), search?.genreNames?.first == nil,
              (search?.albumName ?? "").isEmpty else { return nil }
        let title = search?.mediaName ?? "", artist = search?.artistName ?? ""
        let songs = await LibraryIndex.shared.loadedSongs()
        guard !songs.isEmpty else { return nil }
        if !title.isEmpty, !artist.isEmpty {
            // Off the main thread: a large library takes a moment to go through.
            guard let song = await Task.detached(priority: .userInitiated, operation: {
                pick(title, by: artist, among: songs)
            }).value else { return nil }
            AppLogger.shared.log("🗣 Siri: \(song.title) by \(song.artist ?? "?"), found on the phone")
            return item(.song, id: song.id, title: song.title, artist: song.artist)
        }
        guard type != .song else { return nil }
        let name = title.isEmpty ? artist : title
        let artists = await LibraryIndex.shared.artists ?? []
        // Said alone, "Carry On" may be a title: only a name Siri gave as an artist's is cut.
        guard let one = artists.first(where: { same($0.name, name) })
                ?? artists.first(where: { title.isEmpty && same($0.name, withoutOn(name)) }) else { return nil }
        AppLogger.shared.log("🗣 Siri: \(one.name), found on the phone")
        return item(.artist, id: one.id, title: one.name)
    }

    /// The song Siri means by a title and an artist: of that artist's `songs`, the one with
    /// that title, or else the one that sounds most like it. It wrote "valse" for "Levels".
    static func pick(_ title: String, by artist: String, among songs: [Song]) -> Song? {
        // Thousands of songs share far fewer credits: each is read once.
        var read: [String: Set<String>] = [:]
        func names(_ credit: String) -> Set<String> {
            if let known = read[credit] { return known }
            let names = Set((SongQuery.artistNames(credit) + [credit]).map(key))
            read[credit] = names
            return names
        }
        for name in [key(artist), withoutOn(artist)] where !name.isEmpty {
            let theirs = songs.filter { names($0.artist ?? "").contains(name) }
            guard !theirs.isEmpty else { continue }
            let heard = theirs.map { song in
                let whole = distance(title, song.title)
                return (song: song, near: min(whole, distance(title, LyricsVersion.baseTitle(song.title))), whole: whole)
            }
            // On 1,500 titles an artist does not have, this limit takes 1 in 45 for another song.
            return heard.filter { $0.near <= 0.36 }.min {
                ($0.near, $0.whole, -($0.song.playCount ?? 0)) < ($1.near, $1.whole, -($1.song.playCount ?? 0))
            }?.song
        }
        return nil
    }

    /// How far two titles are from sounding alike: 0 the same, 1 nothing in common. The
    /// consonants count for three quarters: hearing English as French, Siri keeps them and
    /// makes up the vowels.
    private static func distance(_ a: String, _ b: String) -> Double {
        func far(_ a: String, _ b: String) -> Double {
            Double(Fuzzy.levenshtein(a, b)) / Double(max(a.count, b.count, 1))
        }
        let a = key(a).replacingOccurrences(of: " ", with: ""), b = key(b).replacingOccurrences(of: " ", with: "")
        guard !a.isEmpty, !b.isEmpty else { return 1 }
        let x = consonants(a), y = consonants(b)
        // No Latin consonant to go by, as in a Japanese title: the letters alone.
        guard !x.isEmpty, !y.isEmpty else { return far(a, b) }
        return (far(a, b) + 3 * far(x, y)) / 4
    }

    /// "levels" is "lvls", "valse" is "vls": one letter for each family of sounds.
    private static func consonants(_ word: String) -> String {
        let families: [Character: Character] = [
            "b": "p", "p": "p", "d": "t", "t": "t", "g": "k", "k": "k", "c": "k", "q": "k", "x": "k",
            "f": "v", "v": "v", "w": "v", "s": "s", "z": "s", "j": "j", "l": "l", "r": "r", "m": "m", "n": "m",
        ]
        let sounds = word.replacingOccurrences(of: "ph", with: "f")
            .replacingOccurrences(of: "ch", with: "j").replacingOccurrences(of: "sh", with: "j")
        return String(sounds.compactMap { families[$0] }.reduce(into: [Character]()) { if $0.last != $1 { $0.append($1) } })
    }

    /// Folded the way `key` folds: no accents, no capitals.
    private static let linking: Set<String> = [
        "on", "in", "with", "using", "from", "sur", "dans", "avec", "depuis", "auf", "mit", "bei",
        "en", "con", "desde", "su", "da", "op", "met", "no", "na", "em", "com", "pa", "i", "med",
        "a", "amb", "в", "на", "через", "على", "في",
    ]

    private static func isEmpty(_ r: SearchResult3) -> Bool {
        (r.artist ?? []).isEmpty && (r.album ?? []).isEmpty && (r.song ?? []).isEmpty
    }
}

/// UIKit keeps the orientations it was last given: folding an iPhone Duo shut while it lies
/// on its side must ask again, or the narrow outer screen stays in landscape.
private struct OrientationRefresher: View {
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .onChange(of: sizeClass) {
                for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                    scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
                }
            }
    }
}

private extension View {
    func appAccented() -> some View {
        let accent = AppSettings.shared.activeTheme.accentColor
        return tint(accent).environment(\.appAccentColor, accent)
            .environment(AudioPlayer.shared).environment(ServerManager.shared)
    }
}
