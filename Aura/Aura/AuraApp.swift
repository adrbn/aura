import SwiftUI
import CarPlay
import Intents

class AppDelegate: NSObject, UIApplicationDelegate {
    /// Stored when iOS relaunches us to deliver background download events;
    /// called by DownloadManager once the session has finished processing them.
    static var backgroundSessionCompletionHandler: (() -> Void)?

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
        return UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }

    /// Upright on a phone screen: the landscape clock turns its own content rather than the
    /// window. A wide screen — iPhone Duo open — turns with the device like any big display.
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
        AppDelegate.backgroundSessionCompletionHandler = completionHandler
        // Touching the singleton recreates the background session so the
        // pending delegate events (finished downloads) get delivered.
        _ = DownloadManager.shared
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
                    .environment(\.appAccentColor, appSettings.activeTheme.accentColor)
                    .onOpenURL { AuraURL.open($0) }
                    #if os(iOS)
                    .sheet(item: Bindable(AuraCompare.shared).friend) { AuraCompareView(theirs: $0) }
                    #endif
                    .onChange(of: scenePhase) { oldPhase, newPhase in
                        // No auto-open of NowPlayingView on return from background.
                        // Dynamic Island / Control Center / Lock Screen taps already
                        // trigger isShowingNowPlaying via remote command handlers.

                        // Persist the session (song + queue + live position) as soon as we
                        // leave the foreground, so a cold relaunch resumes where we were —
                        // iOS may terminate a backgrounded app with no further callback.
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
                        .transition(.opacity.animation(.easeOut(duration: 0.8)))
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
                if isFirstLaunchFlow || serverManager.currentServer == nil {
                    Task { await CoverWallStore.shared.load() }
                }
                // Pinned playlists follow you between devices; start listening for the
                // Mac's changes before anything can touch them here.
                PinSync.shared.start()
                // Looking for other Auras is what makes iOS ask for the local network: on a
                // first launch it waits for the onboarding, which explains it first.
                let onboarding = isFirstLaunchFlow || serverManager.currentServer == nil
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
                // The lockup settles at ~2.3s (glyph in by 0.5s, still until 1.5s, name out
                // over 0.8s); hold a beat past that, then fade.
                try? await Task.sleep(for: .seconds(2.8))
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

        // Display face for navigation titles.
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
    @State private var appeared = false
    @State private var revealed = false
    @State private var glyphScale: CGFloat = 1
    @State private var nameWidth: CGFloat = 0
    private static let gap: CGFloat = 12

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Drifting aurora blobs in the icon's pink, deliberately soft: pink is the
            // icon's ACCENT, never the field. A saturated pink background reads as a
            // different brand — and it is what the white wordmark would otherwise need.
            // These sit below the gold originals' opacities for that reason.
            TimelineView(.animation) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                ZStack {
                    // Top-left rose glow
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color(red: 1.0, green: 0.45, blue: 0.52).opacity(0.60),
                                    Color(red: 1.0, green: 0.25, blue: 0.31).opacity(0.28),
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
                        .scaleEffect(appeared ? 1.15 + CGFloat(sin(t * 0.5)) * 0.05 : 0.6)

                    // Center-right rose glow
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color(red: 1.0, green: 0.35, blue: 0.45).opacity(0.46),
                                    Color(red: 0.95, green: 0.20, blue: 0.35).opacity(0.20),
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
                        .scaleEffect(appeared ? 1.1 + CGFloat(cos(t * 0.4)) * 0.05 : 0.6)

                    // Bottom soft blush
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color(red: 1.0, green: 0.55, blue: 0.60).opacity(0.34),
                                    Color(red: 0.90, green: 0.30, blue: 0.40).opacity(0.14),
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
                        .scaleEffect(appeared ? 1.2 + CGFloat(sin(t * 0.3)) * 0.06 : 0.6)

                    // Extra subtle highlight glow — adds depth
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color(red: 1.0, green: 0.78, blue: 0.82).opacity(0.20),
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
                        .scaleEffect(appeared ? 1.0 : 0.4)
                }
                .blur(radius: 65)
            }
            .animation(.easeOut(duration: 1.8), value: appeared)

            // Film grain overlay
            GrainOverlay()
                .opacity(0.08)
                .blendMode(.overlay)
                .ignoresSafeArea()

            // The glyph is already in the middle (the launch screen draws it too), then slides left while the name comes
            // out of it to the right, ending as the ▶ Aura lockup.
            HStack(spacing: Self.gap) {
                AppIconGlyph().fill(.white).frame(width: 30.4, height: 34.8)
                    .scaleEffect(glyphScale)
                Text(verbatim: "Aura")
                    .font(AppTypography.display(45, relativeTo: .largeTitle))
                    .foregroundStyle(.white)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { nameWidth = $0 }
                    .offset(x: revealed ? 0 : -(nameWidth + Self.gap))
                    .opacity(revealed ? 1 : 0)
                    // Clipped at its own left edge, so it seems to leave the glyph.
                    .mask(Rectangle().padding(.trailing, -40))
            }
            .offset(x: revealed ? 0 : (nameWidth + Self.gap) / 2)
            // Hidden only until the name is measured, so the glyph's first frame is
            // already centred, right where the launch screen left it. No fade, no slide.
            .opacity(nameWidth > 0 ? 1 : 0)
            .animation(.timingCurve(0.65, 0, 0.35, 1, duration: 0.8), value: revealed)
        }
        .ignoresSafeArea()
        .onAppear { appeared = true }
        .task {
            // A tap on the glyph: it gives under the finger, comes back up past its size
            // with one small settle, holds, then shrinks back as the name comes out of it.
            try? await Task.sleep(for: .seconds(0.35))
            withAnimation(.easeIn(duration: 0.12)) { glyphScale = 0.9 }
            try? await Task.sleep(for: .seconds(0.12))
            withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { glyphScale = 1.16 }
            try? await Task.sleep(for: .seconds(0.95))
            withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: 0.8)) { glyphScale = 1 }
            revealed = true
        }
    }
}

/// The app icon's play glyph, path for path from AppIcon.icon/Assets/play_glyph.svg,
/// scaled from its own bounds (x 400–704.9, y 337.3–686.7) into the frame.
struct AppIconGlyph: Shape {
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
        guard ask || INPreferences.siriAuthorizationStatus() != .notDetermined else { return }
        INPreferences.requestSiriAuthorization { status in
            guard status == .authorized else { return }
            Task {
                guard let server = ServerManager.shared.currentServer else { return }
                let client = SubsonicClient.shared
                let artists = (try? await client.getArtists(server: server)) ?? []
                let playlists = (try? await client.getPlaylists(server: server)) ?? []
                // The system weighs the list by its order and may not read a long one to
                // the end, so favourites lead and a large library is cut where it stops
                // being a vocabulary. A name left out can still be asked for — it is only
                // less likely to be heard right.
                let favourites = (try? await client.getStarred2(server: server))?.artist ?? []
                let names = (favourites + artists).map(\.name).prefix(vocabularyLimit)
                INVocabulary.shared().setVocabularyStrings(
                    NSOrderedSet(array: Array(names)), of: .mediaMusicArtistName)
                INVocabulary.shared().setVocabularyStrings(
                    NSOrderedSet(array: Array(playlists.map(\.name).prefix(vocabularyLimit))),
                    of: .mediaPlaylistTitle)
            }
        }
#endif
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

    // MARK: Play

    func resolveMediaItems(for intent: INPlayMediaIntent) async -> [INPlayMediaMediaItemResolutionResult] {
        let search = intent.mediaSearch
        let genre = search?.genreNames?.first
        let named = search?.mediaName ?? search?.albumName
        let said = [named, search?.artistName, genre].compactMap { $0 }.first { !$0.isEmpty }
        AppLogger.shared.log("🗣 Siri asked for \(said ?? "music") (type \(search?.mediaType.rawValue ?? 0))")
        // Nothing named: "play Aura", "play my music on Aura".
        guard let said else {
            let mine = search?.reference == .my
            return [.success(with: Self.item(mine ? .favourites : .resume, id: "", title: "Aura"))]
        }
        guard let server = ServerManager.shared.currentServer else { return [.unsupported()] }
        let client = SubsonicClient.shared
        // "Carry On by Kygo": the song and its artist go to the search together, which
        // is what tells that song from every other one of the same name.
        let both = [named, search?.artistName].compactMap { $0 }.filter { !$0.isEmpty }
        let query = both.count == 2 ? both.joined(separator: " ") : said
        // "Miss Rachel" for "Ms. Rachel": as said, then spelled the way libraries write it.
        var found: SearchResult3?
        for attempt in [query, Self.key(query)] where found.map(Self.isEmpty) ?? true {
            found = try? await client.search3(
                server: server, query: attempt, artistCount: 5, albumCount: 5, songCount: 5)
        }
        guard let found else { return [.unsupported()] }
        let playlists = ((try? await client.getPlaylists(server: server)) ?? [])
            .filter { Self.same($0.name, said) }
        let genres = ((try? await client.getGenres(server: server)) ?? [])
            .filter { Self.same($0.value, genre ?? said) }

        let artists = (found.artist ?? []).map { Self.item(.artist, id: $0.id, title: $0.name) }
        let albums = (found.album ?? []).map { Self.item(.album, id: $0.id, title: $0.name) }
        let songs = (found.song ?? []).map { Self.item(.song, id: $0.id, title: $0.title) }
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
        let exact = all.filter { Self.same($0.title ?? "", named ?? said) }
        guard let pick = typed.first ?? exact.first ?? all.first else { return [.unsupported()] }
        return [.success(with: pick)]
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
            let rest = ((try? await client.search3(server: server, query: name, artistCount: 0,
                                                   albumCount: 0, songCount: 100))?.song ?? [])
                .filter { ($0.artist ?? "").localizedCaseInsensitiveContains(name) }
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
            songs = ((try? await client.search3(server: server, query: name, artistCount: 0,
                                                albumCount: 0, songCount: 20))?.song ?? [])
                .filter { $0.id == id }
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

    private static func item(_ kind: Kind, id: String, title: String) -> INMediaItem {
        let type: INMediaItemType
        switch kind {
        case .artist: type = .artist
        case .album: type = .album
        case .song: type = .song
        case .playlist: type = .playlist
        case .genre: type = .genre
        case .favourites, .resume: type = .music
        }
        return INMediaItem(identifier: "\(kind.rawValue):\(id)", title: title, type: type, artwork: nil)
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
