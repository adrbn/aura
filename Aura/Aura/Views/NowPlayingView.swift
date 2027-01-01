import SwiftUI
import AVKit
import AVFoundation

struct NowPlayingView: View {
    @Environment(AudioPlayer.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var appSettings = AppSettings.shared
    @AppStorage(PlayerButton.key) private var playerButtons = ""
    /// Off for those who sing along and want the next line sharp (#64).
    @AppStorage("lyricsBlurNeighbours") private var blurNeighbours = true
    @AppStorage(LyricsSize.key) private var lyricsScale = LyricsSize.normal
    @State private var serverManager = ServerManager.shared
    @State private var translator = LyricsTranslator.shared
    /// `-queueInline YES` opens on the queue under the artwork header, for checking the layout.
    @State private var showLyrics = UserDefaults.standard.bool(forKey: "queueInline")
    /// With `showLyrics`, the queue takes the lyrics' place under the small artwork header,
    /// rather than opening in a sheet over the player.
    @State private var queueInline = UserDefaults.standard.bool(forKey: "queueInline")
    /// The lyrics were showing when the queue opened over them.
    @State private var queueCoveredLyrics = false
    /// On a Duo's wide screen, the queue in place of the lyrics beside the player.
    /// `-duoQueue YES` opens on it, for checking the layout.
    @State private var besideQueue = UserDefaults.standard.bool(forKey: "duoQueue")
    /// Beside the player, the queue takes over a few seconds after a song turns out to have
    /// no words to show; the lyrics button brings the empty column back.
    @State private var wordlessQueue = false
    /// Opens on the backdrop it last showed, when the song is the same: starting empty, the
    /// player came up black and coloured itself a moment later, each time it opened.
    @State private var backgroundImage: UIImage? = NowPlayingView.lastBackdrop?.image
    /// How the blurred cover behind everything is corrected: a vibrant tint for dark covers,
    /// a deeper veil for light ones.
    @State private var backdropTone = NowPlayingView.lastBackdrop?.tone ?? BackdropTone.plain
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var screenWidth: CGFloat = 0
    @State private var screenHeight: CGFloat = 0
    @State private var showLandscape = false
    @State private var landscapeOrientation: UIDeviceOrientation = .landscapeLeft
    /// Closed by hand while still on its side: it stays closed until the phone is upright
    /// again, rather than coming straight back at the next sensor wobble.
    @State private var landscapeDismissed = false
    @State private var showAddToPlaylist = false
    @State private var showEqualizer = false
    @State private var navAlbumId: String?
    @State private var trackedLyricId: UUID?
    @State private var dragOffset: CGFloat = 0
    @State private var isUserScrolling = false
    @State private var scrollReturnTask: Task<Void, Never>?
    @State private var previousSongId: String?
    @State private var coverDragOffset: CGFloat = 0
    @State private var showSleepTimerSheet = false
    @State private var selectedSleepMinutes: Int = 15
    @State private var coverDragAxis: CoverDragAxis = .undecided
    @State private var showCredits = false
    /// Setting up a Gemini key, from the translate button.
    @State private var showTranslationSetup = false
    @State private var showShareSheet = false
    @State private var currentLineIndex: Int?
    /// The focused line and those sung over it.
    @State private var litLines: ClosedRange<Int>?
    @State private var nearestLineIndex: Int?
    @State private var dismissTask: Task<Void, Never>?
    /// ALPHA auto-hide toolbar: whether the options bar is currently revealed, and the
    /// timer that retracts it again.
    @State private var toolbarRevealed = false
    @State private var toolbarHideTask: Task<Void, Never>?
    /// Height of the artwork-plus-title region, captured from the normal state and then held
    /// constant so switching to lyrics cannot move anything above or below it.
    @State private var mediaRegionHeight: CGFloat?
    /// The inline queue scrolled down: the timeline and transport fold away to show more of it.
    @State private var queueScrolled = false
    @State private var yearRowHeight: CGFloat = 0
    @State private var transportHeight: CGFloat = 0
    private var controlsHeight: CGFloat { yearRowHeight + transportHeight }
    private var hideControls: Bool { showLyrics && queueInline && queueScrolled }
    /// The Duo's gap above the playback source with the artwork showing, kept with lyrics open.
    @State private var duoSourceGap: CGFloat = 0
    /// The Duo's gap above the toolbar with the artwork showing, kept with lyrics open.
    @State private var duoToolbarGap: CGFloat = 0
    /// Natural height of the title block, so collapsing it for the lyrics can animate.
    @State private var songInfoHeight: CGFloat?

    /// Side inset shared by the artwork, the title block, the transport row and the
    /// options bar — they must stay on the same vertical guides.
    private let horizontalPadding: CGFloat = 30
    /// The player keeps a phone's width on a wide screen (iPhone Duo open): a cover the
    /// width of the display would push the controls off the bottom. The blur still fills it.
    private static let columnWidth: CGFloat = 440
    /// Lyric lines stay a readable length however wide the screen gets.
    private static let lyricsColumnWidth: CGFloat = 560
    private static let minLyricsWidth: CGFloat = 360
    /// The phone the player is designed on (iPhone 17 Pro), its reference on a Duo.
    private static let phoneSize = CGSize(width: 402, height: 874)
    private static let minDuoScale: CGFloat = 0.88
    /// The player's own elements in height — source, title block, year row, timeline and
    /// transport, toolbar — without the artwork or any gap. Checked on the Duo simulator.
    private static let duoChromeHeight: CGFloat = 300
    /// Source → art, art → title, transport → toolbar, tightened on a Duo's short screens.
    private static let duoGaps = (title: CGFloat(14), toolbar: CGFloat(12))

    /// The artwork once it has shrunk into the lyrics header, and the gap to the title
    /// beside it.
    private static let lyricsArtSize: CGFloat = 44
    private static let lyricsTitleGap: CGFloat = 12
    /// What the translate button takes from the end of the lyrics header.
    private static let translateButtonRoom: CGFloat = 44

    private enum CoverDragAxis { case undecided, horizontal, vertical }

    private var accentColor: Color { appSettings.activeTheme.accentColor }

    /// The sides' safe insets: the folded Duo keeps its status bar in a column on one side.
    private var safeSides: EdgeInsets { PlatformScreen.Window.shared.sides }

    private var safeTop: CGFloat {
        (UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets.top) ?? 59
    }

    private var safeBottom: CGFloat {
        (UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets.bottom) ?? 34
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                if let song = player.currentSong {
                    ZStack {
                        cachedBackground(for: song, in: geo)
                        if lyricsBeside {
                            // iPhone Duo open: the player keeps its column on the left and the
                            // lyrics stay up on the right, rather than taking turns.
                            HStack(spacing: 0) {
                                fittedPlayer(song: song, size: geo.size)
                                    .frame(maxWidth: .infinity)
                                Group {
                                    if queueBeside { besideQueueList } else { besideLyrics }
                                }
                                .transition(.opacity)
                                .frame(maxWidth: Self.lyricsColumnWidth)
                                    .frame(maxWidth: .infinity)
                            }
                        } else {
                            // Centred between the side insets, clear of a side status bar.
                            fittedPlayer(song: song, size: geo.size)
                                .padding(.leading, safeSides.leading)
                                .padding(.trailing, safeSides.trailing)
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { screenWidth = $0.width; screenHeight = $0.height }
                    // Under the action row, in the room it leaves above the home indicator.
                    .overlay(alignment: .bottom) {
                        if let band = RemoteLink.shared.bandText {
                            RemoteBand(text: band.text, systemImage: band.symbol, bottomInset: safeBottom)
                                .transition(.move(edge: .bottom))
                        }
                    }
                    .animation(.smooth(duration: 0.35), value: RemoteLink.shared.bandText?.text)
                    .cornerRadius(dragOffset > 0 ? min(dragOffset / 3, 30) : 0)
                    .offset(y: dragOffset)
                    // Immersive artwork canvas: always dark, whatever the app appearance.
                    // Pinned here (not on the NavigationStack) so the sheets presented from
                    // this screen — queue, info, credits, EQ — still follow the user's setting.
                    .preferredColorScheme(.dark)
                }
            }
            .ignoresSafeArea()
            .toolbar(.hidden, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .gesture(
                DragGesture(minimumDistance: 30, coordinateSpace: .global)
                    .onChanged { value in
                        guard coverDragAxis == .undecided else { return }
                        if value.translation.height > 0 {
                            dragOffset = value.translation.height
                        }
                    }
                    .onEnded { value in
                        guard coverDragAxis == .undecided else { return }
                        if value.translation.height > 150 || value.predictedEndTranslation.height > 300 {
                            withAnimation(.easeOut(duration: 0.25)) { dragOffset = 1000 }
                            scheduleDragDismiss()
                        } else {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { dragOffset = 0 }
                        }
                    }
            )
            .auraSettledNavigationDestination(item: $navAlbumId) { albumId in
                AlbumDetailView(albumId: albumId)
            }
            .onAppear {
                #if DEBUG
                // After the cover's layout is measured: the lyrics take their height from it, and
                // had no room at all when they were up from the first frame.
                if Shot.name == "lyrics" {
                    Task { try? await Task.sleep(for: .seconds(1)); showLyrics = true }
                }
                #endif
                // Start preloading song links for the current song (which playlists hold it is looked up when Add to Playlist opens)
                if let song = player.currentSong {
                    SongLinkService.shared.preloadLinks(title: song.title, artist: song.artist ?? "")
                }
            }
            .onDisappear {
                scrollReturnTask?.cancel()
                dismissTask?.cancel()
            }
        }
        .presentationBackground(.clear)
        // Every sheet that arrives is looked at for its language, so the translate button is
        // ready, and a song translated before shows its translation — but a song is only sent
        // to Gemini when the reader taps the button for it. Each translation is a request on
        // the reader's own quota, and most songs played are songs nobody reads along with.
        .task(id: player.lyrics.map(\.text)) {
            await translator.show(songId: player.currentSong?.id,
                                  song: LyricsSong(title: player.currentSong?.title,
                                                   artist: player.currentSong?.artist),
                                  texts: player.lyrics.map(\.text))
        }
        // Without a key, the translate button leads here; a key saved, translation starts.
        .sheet(isPresented: $showTranslationSetup, onDismiss: {
            guard !translator.needsKey else { return }
            appSettings.translateLyrics = true
            appSettings.save()
            translator.translateMissing()
        }) {
            NavigationStack {
                LyricsTranslationSettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showTranslationSetup = false }
                        }
                    }
            }
        }
        // On its side, the phone shows the car view, which turns itself: the interface stays
        // upright, so Now Playing is never laid out again in landscape underneath.
        .fullScreenCover(isPresented: $showLandscape) {
            LandscapeClockView(orientation: landscapeOrientation, lyricsMode: showLyrics && !queueInline) {
                landscapeDismissed = UIDevice.current.orientation.isLandscape
                var quiet = Transaction(); quiet.disablesAnimations = true
                withTransaction(quiet) { showLandscape = false }
            }
            .environment(player)
            .presentationBackground(.clear)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            let orientation = UIDevice.current.orientation
            if orientation == .portrait { landscapeDismissed = false }
            // A wide screen (iPad, open Duo) turns the whole interface already.
            guard horizontalSizeClass != .regular, AppSettings.shared.landscapeClockEnabled,
                  !showLandscape, !landscapeDismissed,
                  orientation == .landscapeLeft || orientation == .landscapeRight else { return }
            landscapeOrientation = orientation
            var quiet = Transaction(); quiet.disablesAnimations = true
            withTransaction(quiet) { showLandscape = true }
        }
        // Opening the Duo with the phone's lyrics up would show them twice.
        .onChange(of: queueInline) { _, open in if !open { queueScrolled = false } }
        .onChange(of: lyricsBeside) { _, beside in
            if beside { showLyrics = false }
        }
        // Words found after all, by the second look: they take the column back.
        .onChange(of: player.lyrics.isEmpty || player.lyricsAreInstrumental) { _, wordless in
            if !wordless { wordlessQueue = false }
        }
        .onChange(of: player.currentSong?.id) { oldId, newId in
            previousSongId = oldId
            wordlessQueue = false
            if showLyrics && !queueInline {
                Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    if player.lyrics.isEmpty {
                        withAnimation(.easeInOut(duration: 0.35)) { showLyrics = false }
                    }
                }
            }
            // Pre-fetch song links for the new song in background
            if newId != nil, let song = player.currentSong {
                SongLinkService.shared.preloadLinks(title: song.title, artist: song.artist ?? "")
                SongLinkService.shared.trimCache(keeping: song.title, artist: song.artist ?? "")
            }
        }
        .sheet(isPresented: Binding(
            get: { player.isShowingQueue },
            set: { player.isShowingQueue = $0 }
        )) {
            QueueView().coverSheet(backgroundImage, backdropTone)
        }
        .sheet(isPresented: $showAddToPlaylist) {
            if let song = player.currentSong {
                AddToPlaylistView(song: song).coverSheet(backgroundImage, backdropTone)
            }
        }
        .sheet(isPresented: $showCredits) {
            if let song = player.currentSong {
                SongCreditsSheet(song: song).coverSheet(backgroundImage, backdropTone)
            }
        }
        .sheet(isPresented: $showShareSheet) {
            if let song = player.currentSong {
                SongShareSheet(song: song)
            }
        }
        .sheet(isPresented: $showEqualizer) {
            EqualizerView()
        }
        .sheet(isPresented: $showSleepTimerSheet) {
            sleepTimerPickerSheet
                .presentationDetents([.height(320)])
                .presentationDragIndicator(.visible)
                .presentationBackground(.ultraThinMaterial)
        }
    }

    /// True on a wide screen (iPhone Duo open, on its side), where the lyrics sit beside the
    /// player. Open and upright the Duo is 669 points wide: the lyrics would get barely 230
    /// of them, so it keeps the phone layout.
    /// An iPad upright keeps the single view, the queue and lyrics in the artwork's place as on
    /// a phone; on its side it splits like the Duo.
    private var lyricsBeside: Bool {
        (!BottomChrome.isPad || screenWidth > screenHeight) && horizontalSizeClass == .regular && screenWidth >= Self.columnWidth + Self.minLyricsWidth
    }

    /// The queue stands beside the player when asked for, or when the song has no lyrics.
    private var queueBeside: Bool {
        besideQueue || wordlessQueue
    }

    /// The lyrics, fading out at both edges.
    private var fadedLyrics: some View {
        lyricsScrollView
            .frame(maxHeight: .infinity)
            // Long eased dissolves at both ends, not the old 16pt hairline. Lines
            // don't stop at an edge, they thin out into the background — which is
            // what keeps a dense lyric sheet from feeling like a wall of text.
            .mask(edgeFade)
            .padding(.horizontal, horizontalPadding)
    }

    private var edgeFade: some View {
        // On a short sheet (the folded Duo leaves ~195pt) two full-height fades meet in the
        // middle and swallow the sung line; there each takes a fifth of the height at most.
        GeometryReader { geo in
            let fade = min(Self.lyricsEdgeFadeHeight, geo.size.height * 0.2)
            VStack(spacing: 0) {
                LinearGradient(gradient: Self.lyricsEdgeFade,
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: fade)
                Color.white
                // Same curve, read from the other end — so both edges fall off
                // identically and can't drift apart when the curve is retuned.
                LinearGradient(gradient: Self.lyricsEdgeFade,
                               startPoint: .bottom, endPoint: .top)
                    .frame(height: fade)
            }
        }
    }

    /// The right-hand column of the wide layout: the lyrics from the top of the screen to
    /// the bottom, with the translate button the lyrics header carries on a phone.
    private var besideLyrics: some View {
        fadedLyrics
            .padding(.top, max(safeTop, 20))
            .padding(.bottom, 20)
            .overlay(alignment: .topTrailing) {
                if translator.isAvailable {
                    translateButton
                        .padding(.top, max(safeTop, 20))
                        .padding(.trailing, horizontalPadding)
                }
            }
    }

    /// The queue under the artwork header, where the lyrics go, its rows lined up with the art.
    private var inlineQueueList: some View {
        QueueView(embedded: true) { down in
            guard down != queueScrolled else { return }
            withAnimation(.smooth(duration: 0.3)) { queueScrolled = down }
        }
            .frame(maxHeight: .infinity)
            .mask(queueFootFade)
            .padding(.horizontal, horizontalPadding)
    }

    /// Only the foot fades: at the top it would dim the fixed "Playing Next" head.
    private var queueFootFade: some View {
        VStack(spacing: 0) {
            Color.white
            LinearGradient(gradient: Self.lyricsEdgeFade, startPoint: .bottom, endPoint: .top)
                .frame(height: 48)
        }
    }

    /// The queue in the right-hand column, on the player's own background, as the lyrics are.
    private var besideQueueList: some View {
        QueueView(embedded: true)
            .mask(queueFootFade)
            .padding(.leading, 8)
            // The open Duo keeps its clock and Wi-Fi in a column at the right edge: stop short of it.
            .padding(.trailing, max(horizontalPadding, safeSides.trailing + 8))
            .padding(.top, max(safeTop, 20) + 6)
            .padding(.bottom, 20)
    }

    // MARK: - Player View

    /// The player on a Duo screen, which is wider than any phone but no taller (669 points
    /// on its side, 678 folded). Text and controls stay close to their phone size — scaled
    /// down to 88% at most — and the artwork, with the column it sets, gives up the height
    /// the screen lacks.
    @ViewBuilder
    private func fittedPlayer(song: Song, size: CGSize) -> some View {
        if size.width > Self.columnWidth && size.height < Self.phoneSize.height {
            let insets = (top: max(safeTop, 12) + 8, bottom: max(safeBottom, 12) + 8)
            // The gap under the playback source matches the one above it.
            let gaps = insets.top + Self.duoGaps.title + Self.duoGaps.toolbar
            let chrome = Self.duoChromeHeight + gaps + insets.top + insets.bottom
            let fullArt = Self.columnWidth - horizontalPadding * 2
            // The largest scale at which a full column still fits the height, never under 88%:
            // the artwork, and the timeline it matches, take whatever the gaps gave back.
            let scale = min(1, max(Self.minDuoScale, size.height / (chrome + fullArt)))
            let height = size.height / scale
            let w = min(Self.columnWidth, height - chrome + horizontalPadding * 2)
            playerView(song: song, width: w, artSize: w - horizontalPadding * 2, duoInsets: insets)
                .frame(height: height)
                .scaleEffect(scale)
                .frame(width: w * scale, height: size.height)
        } else if BottomChrome.isPad {
            // iPad: the whole player a third larger, text and controls with the artwork, in
            // a column that grows with the height, centred in its half beside the lyrics. A
            // narrow window (split screen) brings the scale back toward a phone's.
            let scale = min(Pad.scale, max(1, size.width / Self.phoneSize.width))
            let room = (lyricsBeside ? size.width * 0.45 : size.width) / scale
            let height = size.height / scale
            let w = min(room, Self.columnWidth * height / Self.phoneSize.height)
            playerView(song: song, width: w, artSize: w - horizontalPadding * 2)
                .frame(height: height)
                .scaleEffect(scale)
                .frame(width: w * scale, height: size.height)
        } else {
            let w = min(size.width, Self.columnWidth)
            playerView(song: song, width: w, artSize: w - horizontalPadding * 2)
        }
    }

    @ViewBuilder
    private func playerView(song: Song, width w: CGFloat, artSize: CGFloat,
                            duoInsets: (top: CGFloat, bottom: CGFloat)? = nil) -> some View {
        let duo = duoInsets != nil

        VStack(spacing: 0) {
            if let duoInsets {
                // As much room above the playback source as under it — and as much with the
                // lyrics or queue open as with the artwork, which otherwise take the gaps.
                Spacer(minLength: showLyrics ? max(duoInsets.top, duoSourceGap) : duoInsets.top)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        if !showLyrics, height > 0 { duoSourceGap = height }
                    }
            } else {
                Spacer().frame(height: max(safeTop, 20) + 24)
            }

            // Playing from source indicator (above cover art)
            if player.isNonstop {
                // Nonstop has no page of its own: its sign alone, and a tap shows what comes next.
                Button { showQueue() } label: {
                    Image(systemName: "infinity")
                        .font(.footnote.weight(.regular))
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(minWidth: 44, minHeight: 20)
                }
                .accessibilityLabel(Text("Nonstop"))
                .padding(.bottom, duo ? 0 : 4)
            } else if player.playbackSource != .unknown {
                Button {
                    handlePlaybackSourceTap(player.playbackSource)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: player.playbackSource.systemImage)
                            .font(.caption2)
                        Marquee(key: player.playbackSource.displayName, alignment: .leading) {
                            Text(player.playbackSource.displayName)
                                .font(.caption)
                        }
                    }
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: w - 80)
                }
                .disabled(!player.playbackSource.isNavigable)
                .padding(.bottom, duo ? 0 : 4)
            }

            Spacer(minLength: duoInsets.map { showLyrics ? max($0.top, duoSourceGap) : $0.top } ?? 4)

            // Everything from the artwork down to the title sits in a container of FIXED
            // height, measured once from the normal state. Opening lyrics rearranges what is
            // inside it — the artwork shrinks into a header, the title block fades out, the
            // lyrics take the space both vacate — but the container's own height never moves,
            // so the playback source above and the transport controls below stay put.
            VStack(spacing: 0) {
            // ONE artwork view for both states. It stays at the same place in the tree and
            // only its SIZE changes, so SwiftUI animates the frame and the picture genuinely
            // contracts on its way to the corner.
            //
            // This replaced a matchedGeometryEffect between two separate views. That only
            // hands a view a new frame, and CoverArtAsyncImage fixes its own dimensions
            // internally — so the frame travelled while the picture stayed hero-sized, and
            // the already-small copy simply appeared at the destination. It read as a jump.
            //
            // The small title of the lyrics header lives inside artworkView, underneath the
            // cover — see there for why.
            artworkView(song: song, size: showLyrics ? Self.lyricsArtSize : artSize, slideWidth: w)
                .frame(maxWidth: .infinity, alignment: showLyrics ? .leading : .center)
                // Facing the small title, at the far end of the header.
                .overlay(alignment: .trailing) {
                    if showLyrics && !queueInline && translator.isAvailable {
                        translateButton
                            // A quick fade on close, done before the cover grows back over this
                            // corner: the slower one let it visibly slide underneath.
                            .transition(.asymmetric(
                                insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.15)),
                                removal: .opacity.animation(.easeOut(duration: 0.1))))
                    }
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.bottom, showLyrics ? 14 : 0)
                .offset(x: showLyrics ? 0 : coverDragOffset * layoutDirection.sign)
                .gesture(showLyrics ? nil : coverDragGesture)
                // In front of the queue or lyrics while it shrinks over where they land.
                .zIndex(1)

            if showLyrics {
                // Takes whatever the artwork and the title block give up. The container
                // is height-locked, so this expands into exactly the space they vacate.
                // Fading in once the cover has mostly shrunk, so the first rows don't show
                // around it on the way.
                Group {
                    if queueInline { inlineQueueList } else { fadedLyrics }
                }
                .transition(.asymmetric(
                    insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.22)),
                    removal: .opacity.animation(.easeOut(duration: 0.12))))
            }

            Spacer().frame(height: duo ? Self.duoGaps.title : 20)

            // Song info — hidden while lyrics are open, where the header already shows the
            // title and artist. Its height is what lets the lyrics breathe.
            // Deliberately always in the tree, never behind `if !showLyrics`. Presence is
            // what makes SwiftUI choose a transition, and this block already owns one for
            // song changes; a second reason to appear made the two fight, and the
            // directional slide won — so closing the lyrics replayed a track-change
            // animation and the title flew in from the right for a song that never changed.
            // Wrapping it in a `Group` did not help: `Group` is a passthrough that hands the
            // modifier to its child, putting both transitions back on one view. Collapsing
            // it keeps a single stable identity instead. The opacity is the fade; the height
            // is what gives the lyrics their room.
            VStack(spacing: 4) {
                if let albumId = song.albumId ?? song.importedAlbumId {
                    Button {
                        player.pendingAlbumId = albumId
                        player.isShowingNowPlaying = false
                    } label: {
                        MarqueeText(text: song.displayTitle,
                                    font: .title2.bold(),
                                    color: .white,
                                    isActive: !showLyrics)
                    }
                } else if song.isPreview, !song.isStation, !song.isPodcast {
                    // A preview's title opens its release: the other songs, to hear and get.
                    Button { openRelease(of: song) } label: {
                        MarqueeText(text: song.displayTitle,
                                    font: .title2.bold(),
                                    color: .white,
                                    isActive: !showLyrics)
                    }
                } else {
                    MarqueeText(text: song.displayTitle,
                                font: .title2.bold(),
                                color: .white,
                                isActive: !showLyrics)
                }
                if song.isStation || song.isPodcast {
                    // What the station says it's playing, or the show's author: words to read,
                    // not an artist to open.
                    MarqueeText(text: song.artist?.displayCredit ?? String(localized: "Radio"),
                                font: .body,
                                color: .white.opacity(0.7),
                                isActive: !showLyrics)
                } else {
                    TappableArtistText(
                        artistString: song.displayArtist ?? String(localized: "Unknown Artist"),
                        primaryArtistId: song.isPreview ? libraryArtistId(of: song)
                            : song.isLocal ? libraryArtistId(of: song) ?? song.importedArtistId : song.artistId,
                        font: .body,
                        foregroundStyle: AnyShapeStyle(.white.opacity(0.7)),
                        tappableStyle: AnyShapeStyle(.white.opacity(0.7)),
                        onNavigate: { artistId in
                            player.pendingArtistId = artistId
                            player.isShowingNowPlaying = false
                        },
                        scrolls: true,
                        scrollsNow: !showLyrics,
                        credits: song.artists
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .multilineTextAlignment(.center)
            .padding(.horizontal, horizontalPadding)
            .id("songinfo-\(song.id)")
            // Same travel and same drag rate as the artwork above: title and cover are
            // one object as far as the eye is concerned, and the old 80 pt / half-speed
            // parallax made them visibly drift apart mid-swipe.
            // Same reasoning as the artwork above: directional in, plain fade out.
            .transition(.asymmetric(
                insertion: .offset(x: CGFloat(player.songChangeDirection.signum()) * w * layoutDirection.sign).combined(with: .opacity),
                removal: .opacity
            ))
            .animation(.spring(response: 0.45, dampingFraction: 0.85), value: song.id)
            .offset(x: showLyrics ? 0 : coverDragOffset * layoutDirection.sign)
            // Measured before the collapsing frame below, and only while open, so the frame
            // has a real number to animate to and from rather than `nil`.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                if !showLyrics, height > 0 { songInfoHeight = height }
            }
            .frame(height: showLyrics ? 0 : songInfoHeight, alignment: .top)
            // Unclipped on purpose: the title rides the collapsing frame down as it fades,
            // and back up as it returns — the move is the transition. Clipped to the frame
            // once, it was wiped away top to bottom like a blind instead.
            // Blurred as it fades, so the title passing over the year row on its way down
            // reads as dissolving rather than as sharp text sliding across other text.
            .blur(radius: showLyrics ? 12 : 0)
            .opacity(showLyrics ? 0 : 1)
            // It still owns a coordinate space once collapsed, it just has no height —
            // so make sure nothing invisible can be tapped.
            .allowsHitTesting(!showLyrics)
            }
            // Locked *only* while the lyrics are open. That is the only thing the lock is
            // for — stopping the HUD below from moving when the artwork shrinks and the
            // title block collapses. With the lyrics closed the region should simply be its
            // natural size, and constraining it then bought nothing.
            //
            // It used to be locked at all times, with the measurement taken outside the
            // lock, so the value could only ever confirm itself: a single transient
            // under-measurement — the sheet mid-presentation, artwork not yet sized —
            // latched permanently. `.frame(height:)` does not clip, so the region went on
            // drawing content taller than the box it claimed, and the year row, scrubber and
            // transport rode up over the artwork. Reopening the view or switching tabs only
            // appeared to fix it: it discarded the state and re-measured from scratch.
            //
            // `.frame(height:)` also centres its content unless told otherwise, which pushed
            // the header down the locked box instead of pinning it to the top.
            .frame(height: showLyrics && !duo ? mediaRegionHeight.map { $0 + (hideControls ? controlsHeight : 0) } : nil,
                   alignment: .top)
            // On the Duo's short screens the column is a fixed height already, so the lyrics
            // take whatever the gaps around them don't need, rather than a height measured
            // from the other state that left them a sliver between two stretched gaps.
            .frame(maxHeight: showLyrics && duo ? .infinity : nil, alignment: .top)
            .layoutPriority(showLyrics && duo ? 1 : 0)
            // Recorded only in the normal state — that layout is the reference the lyrics
            // state has to match — which is now also the only state where nothing is
            // constraining it, so this reads the true natural height.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                if !showLyrics, height > 0 { mediaRegionHeight = height }
            }

            // Year + genre + favourite + menu row
            HStack {
                if song.year != nil || song.genre != nil {
                    HStack(spacing: 4) {
                        if let year = song.year {
                            Text(String(year)).font(.caption).foregroundStyle(.white.opacity(0.5))
                        }
                        if song.year != nil && song.genre != nil {
                            Text(verbatim: "·").font(.caption).foregroundStyle(.white.opacity(0.5))
                        }
                        if let genre = song.genre {
                            Button {
                                player.pendingGenreName = genre
                                player.isShowingNowPlaying = false
                            } label: {
                                Text(genre).font(.caption).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                            }
                        }
                    }
                }
                Spacer()
                SongActionsRow(
                    song: song,
                    showLyrics: showLyrics && !queueInline,
                    accentColor: accentColor,
                    showAddToPlaylist: $showAddToPlaylist,
                    showCredits: $showCredits,
                    showEqualizer: $showEqualizer
                )
                .equatable()
            }
            // Centred on the year's line, over it: the row keeps a library song's layout.
            .overlay { if song.isPreview, !song.isStation, !song.isPodcast { PreviewBadge(song: song) } }
            .padding(.horizontal, horizontalPadding)
            .padding(.top, 2)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if !hideControls { yearRowHeight = $0 } }
            .modifier(FoldAway(hidden: hideControls))

            progressAndControls
                .padding(.horizontal, horizontalPadding)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if !hideControls { transportHeight = $0 } }
                .modifier(FoldAway(hidden: hideControls))

            // Held at its artwork-mode height with lyrics open, which otherwise take it and
            // drop the timeline and transport towards the toolbar.
            Spacer(minLength: duo ? (showLyrics ? max(Self.duoGaps.toolbar, duoToolbarGap) : Self.duoGaps.toolbar) : nil)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    if duo, !showLyrics, height > 0 { duoToolbarGap = height }
                }

            // Bottom toolbar. Under the alpha auto-hide setting it collapses to a small
            // glass handle and expands from the centre on demand.
            //
            // The bar keeps its layout height either way, and the handle is stacked on top
            // of it rather than replacing it — so the handle sits exactly where the icons
            // are and nothing above it shifts when the bar comes and goes.
            ZStack {
                optionsBar
                    .scaleEffect(x: optionsBarShown ? 1 : 0.02, anchor: .center)
                    .opacity(optionsBarShown ? 1 : 0)
                    .allowsHitTesting(optionsBarShown)
                if appSettings.alphaAutoHideToolbar && !toolbarRevealed {
                    optionsHandle
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .padding(.bottom, duoInsets?.bottom ?? max(safeBottom, 20) + 40)
        }
        .frame(width: w)
    }

    /// Shown when the bar is collapsed. Its width matches the span between the midpoint of
    /// the previous/play gap and the midpoint of the play/next gap, so it reads as part of
    /// the transport row rather than a stray pill.
    private var optionsHandle: some View {
        Capsule(style: .continuous)
            .fill(.clear)
            .auraGlass(in: Capsule(style: .continuous))
            .frame(width: 80, height: 26)
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
            )
            .contentShape(Capsule(style: .continuous))
            .onTapGesture { revealOptionsBar() }
            .accessibilityLabel("Show player options")
            .accessibilityAddTraits(.isButton)
    }

    /// True when the bar should be on screen: always, unless the alpha setting is on and
    /// the bar hasn't been revealed.
    private var optionsBarShown: Bool {
        !appSettings.alphaAutoHideToolbar || toolbarRevealed
    }

    private func revealOptionsBar() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        toolbarHideTask?.cancel()
        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { toolbarRevealed = true }
        toolbarHideTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.38, dampingFraction: 0.9)) { toolbarRevealed = false }
        }
    }

    /// The queue beside the player when there is room for it, in its sheet otherwise.
    private func showQueue() {
        if lyricsBeside {
            withAnimation(.smooth(duration: 0.3)) { besideQueue.toggle() }
        } else {
            let open = !(showLyrics && queueInline)
            // Closing goes back to what the queue covered: the lyrics if they were up.
            if open { queueCoveredLyrics = showLyrics }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                showLyrics = open || queueCoveredLyrics
                queueInline = open
            }
        }
    }

    /// Offline the radio is made from the songs on the phone; none for a preview.
    private var radioUnavailable: Bool {
        player.currentSong?.isPreview == true
    }

    /// Lyrics, radio, queue, sleep timer, output and sharing, each a tap away, in the
    /// order chosen in Settings and without the ones switched off there.
    private var optionsBar: some View {
            HStack {
                Spacer()
                ForEach(PlayerButton.shown(playerButtons)) { button in
                    optionsButton(button)
                    Spacer()
                }
            }
            .padding(.horizontal, horizontalPadding)
    }

    @ViewBuilder private func optionsButton(_ button: PlayerButton) -> some View {
        // Beside the player the right-hand column shows either the lyrics or the
        // queue, and these two buttons pick which.
        let lyricsUp = lyricsBeside ? !queueBeside : showLyrics && !queueInline
        switch button {
        case .lyrics:
            Button {
                if lyricsBeside {
                    withAnimation(.smooth(duration: 0.3)) { besideQueue = false; wordlessQueue = false }
                } else {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                        showLyrics = !lyricsUp
                        queueInline = false
                    }
                }
            } label: {
                Image(systemName: lyricsUp ? "quote.bubble.fill" : "quote.bubble")
                    .font(.title2)
                    .foregroundStyle(lyricsUp ? accentColor : .white.opacity(isStation ? 0.25 : 0.6))
            }
            .disabled(isStation && !lyricsUp)
            .accessibilityLabel(lyricsUp ? "Hide lyrics" : "Show lyrics")
        case .radio:
            Button {
                if let current = player.currentSong {
                    player.startRadioFromSong(current)
                    player.isShowingNowPlaying = false
                }
            } label: {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.title2)
                    .foregroundStyle(.white.opacity(radioUnavailable ? 0.25 : 0.6))
            }
            .disabled(radioUnavailable)
            .accessibilityLabel("Start radio from this song")
        case .queue:
            Button { showQueue() } label: {
                Image(systemName: "list.bullet")
                    .font(.title2)
                    .foregroundStyle((lyricsBeside ? queueBeside : showLyrics && queueInline) ? accentColor : .white.opacity(0.6))
            }
            .accessibilityLabel("Show queue")
        case .sleep:
            Button {
                showSleepTimerSheet = true
            } label: {
                Image(systemName: player.sleepTimerActive ? "moon.fill" : "moon.zzz")
                    .font(.title2)
                    .foregroundStyle(player.sleepTimerActive ? accentColor : .white.opacity(0.6))
            }
            .accessibilityLabel(player.sleepTimerActive ? "Sleep timer active" : "Sleep timer")
        case .output:
            AudioOutputButtonWrapper(accentColor: accentColor)
        case .share:
            Button { showShareSheet = true } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.title2)
                    .foregroundStyle(.white.opacity(isStation ? 0.25 : 0.6))
            }
            .disabled(isStation)
            .accessibilityLabel("Share song")
        }
    }

    /// A lyric line, word-highlighted when karaoke mode is on and this is the line being sung.
    ///
    /// Only the *current* line is broken into words — every other line stays a single `Text`,
    /// so a 60-line lyric sheet costs no more to render than before.
    private func lyricLineText(line: LyricsLine, index: Int, isCurrent: Bool) -> Text {
        // The same words `LyricWordTiming.focusIndex` judges the line's end by.
        let words = appSettings.betaKaraokeLyrics && isCurrent && areLyricsSynced
            ? LyricWordTiming.timedWords(lines: player.lyrics, index: index) : nil
        return LyricWordTiming.text(line.text, words: words, at: player.liveLyricsTime)
    }

    /// The artwork, at whatever size the current state asks for.
    ///
    /// Deliberately NOT two views swapped by a transition: keeping one identity is what lets
    /// the frame animate between hero and header, and it also preserves the song-change
    /// slide, which a geometry match would have suppressed.
    private func artworkView(song: Song, size: CGFloat, slideWidth w: CGFloat) -> some View {
        let heroSize = w - horizontalPadding * 2   // the full-size artwork, as in playerView

        return ZStack {
            // The corner scales with the cover: a fixed 12 points rounded the 44-point
            // header copy far more than the hero, eating into square-framed artwork.
            // A song or station without a picture gets the cover its row has, drawn from its name.
            CoverArtAsyncImage(coverArt: song.coverArt ?? song.albumId, size: size,
                               fallbackCoverArt: song.albumId,
                               placeholderName: song.title,
                               placeholderKind: song.isStation ? .station : .song,
                               cornerRadius: 12 * size / max(heroSize, 1))
                .overlay {
                    // The song's own cover when it moves (#73), else the album's: most embedded art is a still.
                    AnimatedCoverOverlay(coverArt: song.coverArt, otherwise: song.albumId)
                        .clipShape(RoundedRectangle(cornerRadius: 12 * size / max(heroSize, 1)))
                }
                .shadow(color: .black.opacity(showLyrics ? 0.35 : 0.4),
                        radius: showLyrics ? 6 : 20,
                        y: showLyrics ? 3 : 10)
                .id(song.id)
                // Only the INCOMING view is directional. `removal` belongs to the outgoing
                // view, which SwiftUI built during an earlier body pass — so it carries the
                // direction as it was THEN. Go back a track, then let the next one end on
                // its own, and the stale removal slid the old cover the same way the new one
                // arrived: both from the right, which read as the wrong direction. A plain
                // fade out cannot contradict the slide in.
                .transition(.asymmetric(
                    insertion: .offset(x: CGFloat(player.songChangeDirection.signum()) * w * layoutDirection.sign).combined(with: .opacity),
                    removal: .opacity
                ))
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: song.id)
        // The lyrics header's title, drawn BEHIND the cover and pinned from its first frame
        // to where it ends up. The cover's top-left corner never moves — it shrinks into
        // it — so while the cover is large this spot is under it, and as the cover
        // contracts its trailing edge sweeps left and uncovers the title, which reads as
        // having been waiting underneath the whole time. Closing is the exact mirror.
        //
        // It used to be a column beside the cover whose width grew from zero, clipped. That
        // made the title ride the cover's edge in from the right, cut off by an invisible
        // line at the far edge of the screen — it read as a shutter opening, not as
        // something the artwork had been hiding.
        //
        // Still only built while lyrics are open, so no marquee keeps scrolling out of sight.
        .background(alignment: .topLeading) {
            if showLyrics {
                lyricsHeaderText(song: song)
                    .frame(width: max(0, heroSize - Self.lyricsArtSize - Self.lyricsTitleGap
                                          - (translator.isAvailable ? Self.translateButtonRoom : 0)),
                           height: Self.lyricsArtSize, alignment: .leading)
                    .padding(.leading, Self.lyricsArtSize + Self.lyricsTitleGap)
                    .transition(UncoveredByArtwork(coveredEdge: heroSize,
                                                   uncoveredEdge: Self.lyricsArtSize))
            }
        }
        // The paused-state shrink is a hero gesture; at 44pt it would just look like a
        // glitch, so it only applies at full size. It scales the title underneath too: the
        // title only stays hidden if it shrinks with the cover. Opened while paused, the
        // cover starts at 85% and an unscaled title would already poke out above it.
        .scaleEffect(showLyrics || player.isPlaying ? 1.0 : 0.85)
        .animation(.spring(response: 0.5, dampingFraction: 0.7), value: player.isPlaying)
    }

    /// Shows or hides a translation under each line. Only there when the lyrics are in
    /// another language than the reader's, and one the device can translate.
    private var translateButton: some View {
        // On when this song's translation shows, or is on its way: a song not asked for yet
        // shows the button off, and a tap asks for it.
        let on = appSettings.translateLyrics && !translator.needsKey
            && (translator.hasTranslation || translator.isWorking)
        return Button {
            // No key, no translation: the button sets one up rather than doing nothing.
            guard !translator.needsKey else {
                showTranslationSetup = true
                return
            }
            appSettings.translateLyrics = !on
            appSettings.save()
            // A failed attempt is retried by the same tap.
            if !on { translator.translateMissing() }
        } label: {
            // Quiet, like the artist line beside it rather than the title: a reader who
            // doesn't want translations shouldn't have their eye pulled to the corner. No
            // accent (it clashed with every cover's colour up there), and no disc behind it.
            Image(systemName: "translate")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(.white.opacity(on ? 0.7 : 0.32))
                .frame(width: 34, height: 34)
                .symbolEffect(.pulse, isActive: on && translator.isWorking)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.2), value: on)
        .accessibilityLabel(on ? "Hide translation" : "Translate lyrics")
    }

    /// Title and artist beside the shrunken artwork once lyrics are open, so the song stays
    /// identifiable while reading.
    private func lyricsHeaderText(song: Song) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            MarqueeText(text: song.displayTitle,
                        font: .subheadline.weight(.semibold),
                        color: .white,
                        alignment: .leading)
            // Why the translation isn't there, in place of the artist, until a tap on the
            // translate button tries again.
            if appSettings.translateLyrics, let failure = translator.failure {
                Text(failure)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            } else {
                MarqueeText(text: song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"),
                            font: .caption,
                            color: .white.opacity(0.6),
                            alignment: .leading)
            }
        }
    }

    /// Swipe the artwork to change track, or pull down to dismiss.
    private var coverDragGesture: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .global)
            .onChanged { value in
                let dx = abs(value.translation.width)
                let dy = abs(value.translation.height)
                if coverDragAxis == .undecided && (dx + dy) > 15 {
                    coverDragAxis = dx >= dy ? .horizontal : .vertical
                }
                switch coverDragAxis {
                case .horizontal:
                    coverDragOffset = value.translation.width
                case .vertical:
                    if value.translation.height > 0 { dragOffset = value.translation.height }
                case .undecided:
                    break
                }
            }
            .onEnded { value in
                switch coverDragAxis {
                case .horizontal:
                    let threshold: CGFloat = 60
                    if value.translation.width < -threshold || value.predictedEndTranslation.width < -threshold * 2 {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred(); player.next()
                    } else if value.translation.width > threshold || value.predictedEndTranslation.width > threshold * 2 {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred(); player.previous(restartsFirst: false)
                    }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { coverDragOffset = 0 }
                case .vertical:
                    if value.translation.height > 150 || value.predictedEndTranslation.height > 300 {
                        withAnimation(.easeOut(duration: 0.25)) { dragOffset = 1000 }
                        scheduleDragDismiss()
                    } else {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { dragOffset = 0 }
                    }
                case .undecided:
                    break
                }
                coverDragAxis = .undecided
            }
    }

    /// One size for every line, deliberately.
    ///
    /// Sizing the current line larger meant its wrapping was recomputed the instant it
    /// became current, so the words visibly redistributed themselves as the line arrived —
    /// the most distracting moment possible. Focus is carried by brightness and blur, which
    /// change nothing about layout.
    /// One size for every line, always. The neighbours are made smaller with `scaleEffect`
    /// instead — a smaller *font* would re-wrap them and reshuffle the words mid-phrase.
    private func lyricFont(isCurrent: Bool) -> Font {
        // Beside the player the lyrics get a column wider than a phone: bigger lines keep
        // the share of it they have on an iPhone.
        .system(size: (lyricsBeside ? 40 : 30) * lyricsScale, weight: .bold, design: .default)
    }

    private func scheduleDragDismiss() {
        dismissTask?.cancel()
        dismissTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            dismiss()
        }
    }

    private func handlePlaybackSourceTap(_ source: PlaybackSource) {
        switch source {
        case .album(let id, _):
            navAlbumId = id
        case .artist(let id, _):
            player.pendingArtistId = id
            player.isShowingNowPlaying = false
        case .playlist(let id, _):
            player.isShowingNowPlaying = false
            player.pendingPlaylistId = id
        case .mix(let id, _):
            player.isShowingNowPlaying = false
            player.pendingMixId = id
        case .wrapped(let period):
            player.isShowingNowPlaying = false
            player.pendingWrappedPeriod = period
        case .radio(let name):
            // Dismiss NowPlaying first, THEN navigate after animation completes
            player.isShowingNowPlaying = false
            if AudioPlayer.sameRadio(player.radioPlaylistName, name) {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    player.pendingRadioOpen = true
                }
            } else {
                // In-memory radio was overwritten — search for saved playlist with this name
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    if let server = ServerManager.shared.currentServer,
                       let playlists = try? await SubsonicClient.shared.getPlaylists(server: server),
                       let saved = playlists.first(where: { AudioPlayer.sameRadio($0.name, name) }) {
                        await MainActor.run {
                            player.pendingPlaylistId = saved.id
                        }
                    } else {
                        await MainActor.run {
                            player.pendingRadioOpen = true
                        }
                    }
                }
            }
        case .favorites:
            player.isShowingNowPlaying = false
            player.pendingFavoritesOpen = true
        case .genre(let name):
            player.isShowingNowPlaying = false
            player.pendingGenreName = name
        case .recentlyPlayed:
            player.isShowingNowPlaying = false
            player.pendingRecentlyPlayedOpen = true
        case .frequentlyPlayed:
            player.isShowingNowPlaying = false
            player.pendingFrequentlyPlayedOpen = true
        case .songs:
            player.isShowingNowPlaying = false
            player.pendingLibraryPage = .songs
        case .queue, .autoplay:
            showQueue()
        case .search, .unknown:
            break
        }
    }

    // MARK: - Lyrics Scroll View

    /// A song with no words to show steps aside after 2s: the phone goes back to the
    /// artwork, the open Duo shows the queue beside the player.
    private func leaveWordless() async {
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled, !player.isLoadingLyrics,
              player.lyrics.isEmpty || player.lyricsAreInstrumental else { return }
        withAnimation(.easeInOut(duration: 0.35)) {
            if lyricsBeside { wordlessQueue = true } else { showLyrics = false }
        }
    }

    private var lyricsScrollView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if player.lyrics.isEmpty && player.isLoadingLyrics {
                    // Still searching every source — don't claim "no lyrics" yet.
                    VStack(spacing: 14) {
                        BouncingDotsLoader(color: .white)
                        // Only the live status survives — it names the source being tried,
                        // which the dots can't convey. The generic "Searching…" placeholder
                        // said nothing the animation doesn't already say.
                        if !player.lyricsStatus.isEmpty {
                            Text(player.lyricsStatus)
                                .font(.callout)
                                .foregroundStyle(.white.opacity(0.45))
                                .multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .containerRelativeFrame(.vertical) { h, _ in h }
                    .padding(.horizontal, 16)
                } else if player.lyricsAreInstrumental {
                    // Not words to sing: a lyric line's size and place, greyed so it doesn't read as one.
                    Text(String(localized: "Instrumental"))
                        .font(lyricFont(isCurrent: true))
                        .foregroundStyle(.white.opacity(0.35))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .containerRelativeFrame(.vertical) { h, _ in h }
                        .padding(.horizontal, 10)
                        .task(id: player.currentSong?.id) { await leaveWordless() }
                } else if player.lyrics.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "text.quote").font(.system(size: 40))
                            .foregroundStyle(.white.opacity(0.3))
                        Text("No lyrics available")
                            .font(.title3)
                            .foregroundStyle(.white.opacity(0.5))
                        if !player.lyricsStatus.isEmpty {
                            Text(player.lyricsStatus)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.35))
                                .multilineTextAlignment(.center)
                        }
                        Button { player.refetchLyrics() } label: {
                            Label("Try Again", systemImage: "arrow.clockwise")
                                .font(.callout).foregroundStyle(accentColor)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .containerRelativeFrame(.vertical) { h, _ in h }
                    .padding(.horizontal, 16)
                    .task(id: player.currentSong?.id) { await leaveWordless() }
                } else {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        Spacer().frame(height: 120)
                            .id("lyrics-top-spacer")
                        ForEach(Array(player.lyrics.enumerated()), id: \.element.id) { index, line in
                            let isCurrent = litLines?.contains(index) == true
                            let distance = distanceFromCurrentLine(index: index)
                            // Focused but not yet begun — the anticipated line during an
                            // instrumental. Word highlighting already greys it out cue by
                            // cue, but with that turned off it would sit there in full
                            // white as though it had been sung.
                            let isAnticipated = isCurrent && index > (nearestLineIndex ?? -1)
                            // Only the line being sung redraws on the display link, and
                            // only while the song is actually moving. Every other line is
                            // paused, so it draws once and costs nothing — which is what
                            // makes a per-frame fade affordable inside a scrolling list.
                            VStack(alignment: .leading, spacing: 6) {
                                TimelineView(.animation(minimumInterval: 1.0 / 60.0,
                                                        paused: !isCurrent || !player.isPlaying)) { _ in
                                    lyricLineText(line: line, index: index, isCurrent: isCurrent)
                                        .font(lyricFont(isCurrent: isCurrent))
                                }
                                // Small and dimmer than the words sung, so the eye stays on
                                // the song and drops to the meaning when it wants it. It
                                // takes the line's own fade, blur and scale.
                                if appSettings.translateLyrics,
                                   let translation = translator.lines[line.text], !translation.isEmpty {
                                    Text(translation)
                                        .font(.system(size: (lyricsBeside ? 22 : 17) * lyricsScale, weight: .semibold))
                                        .opacity(0.6)
                                        // Gone at once when hidden, so the next line never
                                        // slides over a fading one; shown once there's room.
                                        .transition(.asymmetric(
                                            insertion: .opacity.animation(.easeOut(duration: 0.3).delay(0.15)),
                                            removal: .opacity.animation(.easeOut(duration: 0.12))))
                                }
                            }
                                .animation(Self.translationMotion, value: translator.lines[line.text])
                                .animation(Self.translationMotion, value: appSettings.translateLyrics)
                                .foregroundStyle(.white.opacity(
                                    isUserScrolling ? 0.8
                                    : opacityForDistance(distance) * (isAnticipated ? 0.45 : 1)
                                ))
                                .blur(radius: isUserScrolling ? 0 : blurForDistance(distance))
                                .scaleEffect(scaleForDistance(distance), anchor: .leading)
                                .id(line.id)
                                .onTapGesture {
                                    if let time = line.time {
                                        player.seek(to: time)
                                    }
                                }
                                .animation(.spring(duration: 0.5, bounce: 0.15), value: isCurrent)
                                .animation(.easeOut(duration: 0.4), value: distance)
                        }
                        Spacer().frame(height: 120)
                    }
                    .padding(.horizontal, 10)
                }
            }
            .scrollIndicators(.hidden)
            .onScrollPhaseChange { _, newPhase in
                if newPhase == .interacting || newPhase == .decelerating {
                    isUserScrolling = true
                    scrollReturnTask?.cancel()
                } else if newPhase == .idle && isUserScrolling {
                    scrollReturnTask?.cancel()
                    scrollReturnTask = Task {
                        try? await Task.sleep(for: .seconds(1))
                        guard !Task.isCancelled else { return }
                        await MainActor.run {
                            isUserScrolling = false
                            withAnimation(.easeInOut(duration: 0.4)) { scrollToSungLine(proxy) }
                        }
                    }
                }
            }
            .onAppear {
                // Immediately scroll to current lyric when lyrics view appears
                updateLyricIndices()
                scrollToSungLine(proxy)
            }
            .background { LyricsClock(tick: updateLyricIndices) }
            .onChange(of: player.lyrics.count) { _, _ in
                updateLyricIndices()
            }
            .onChange(of: currentLyricId) { _, newId in
                guard newId != nil, !isUserScrolling else { return }
                withAnimation(.easeInOut(duration: 0.4)) { scrollToSungLine(proxy) }
            }
            // The first line beginning takes the sheet from its top to the centre.
            .onChange(of: nearestLineIndex == nil) { _, _ in
                guard !isUserScrolling else { return }
                withAnimation(.easeInOut(duration: 0.4)) { scrollToSungLine(proxy) }
            }
            // A new song's words: the list keeps its offset, which is the end of the song before.
            .onChange(of: player.lyrics.first?.id) { _, _ in
                Task { @MainActor in
                    await Task.yield()  // the new lines have to be laid out to be scrolled to
                    guard !isUserScrolling else { return }
                    updateLyricIndices()
                    if currentLyricId == nil {
                        proxy.scrollTo("lyrics-top-spacer", anchor: .top)
                    } else {
                        scrollToSungLine(proxy)
                    }
                }
            }
            // Translations shown, hidden or arriving change every line's height, and the
            // list keeps its offset: the line being sung drifted off the centre, then was
            // brought back in a second movement.
            .onChange(of: appSettings.translateLyrics) { _, _ in recenterLyrics(proxy) }
            .onChange(of: translator.lines.count) { _, _ in
                if appSettings.translateLyrics { recenterLyrics(proxy) }
            }
        }
    }

    /// How lines grow and shrink as translations come and go — and how the list follows.
    private static let translationMotion = Animation.smooth(duration: 0.45)

    /// Keeps the line being sung centred while the lines change height, in the same motion
    /// as they do: one glide, rather than the list jumping and then scrolling back.
    private func recenterLyrics(_ proxy: ScrollViewProxy) {
        guard !isUserScrolling else { return }
        withAnimation(Self.translationMotion) { scrollToSungLine(proxy) }
    }

    /// The line being sung, centred. Before the first one begins, the open Duo keeps the
    /// sheet at its top instead, the first line just clear of the top fade.
    private func scrollToSungLine(_ proxy: ScrollViewProxy) {
        if lyricsBeside && nearestLineIndex == nil {
            proxy.scrollTo("lyrics-top-spacer", anchor: .top)
        } else if let id = currentLyricId {
            proxy.scrollTo(id, anchor: .center)
        } else if areLyricsSynced {
            // Before the first line: from the top, not where the song before left the list.
            proxy.scrollTo("lyrics-top-spacer", anchor: .top)
        }
    }

    @ViewBuilder
    // MARK: - Progress + Controls

    /// A skip back and forward in place of ⏮ / ⏭, when Settings says so. A station has nowhere to go.
    private var skips: Bool { AppSettings.shared.playerSkip && !isStation }

    private var progressAndControls: some View {
        VStack(spacing: 8) {
            if isStation {
                liveBadge
                // A station has no length to count down: its line keeps its room, blank.
                PlayerTimes().opacity(0).accessibilityHidden(true)
            } else {
                PlayerTimeline()
            }

            HStack(spacing: 36) {
                Button { UIImpactFeedbackGenerator(style: .light).impactOccurred(); player.toggleShuffle() } label: {
                    Image(systemName: "shuffle").font(.title3)
                        .frame(minWidth: 32, minHeight: 32)
                        .foregroundStyle(player.isShuffled ? accentColor : .white.opacity(0.7))
                }
                .accessibilityLabel("Shuffle \(player.isShuffled ? "on" : "off")")
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    if skips { player.skip(by: -Double(AppSettings.shared.skipBack)) } else { player.previous() }
                } label: {
                    Image(systemName: skips ? "gobackward.\(AppSettings.shared.skipBack)" : "backward.fill").font(.title)
                        .foregroundStyle(.white.opacity(player.stationPlaysAlone ? 0.25 : 1))
                }
                .disabled(player.stationPlaysAlone)
                .accessibilityLabel(skips ? Text(verbatim: "− \(AppSettings.shared.skipBack) s") : Text("Previous track"))
                Button { UIImpactFeedbackGenerator(style: .medium).impactOccurred(); player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 50)).foregroundStyle(.white)
                }
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    if skips { player.skip(by: Double(AppSettings.shared.skipForward)) } else { player.next() }
                } label: {
                    Image(systemName: skips ? "goforward.\(AppSettings.shared.skipForward)" : "forward.fill").font(.title)
                        .foregroundStyle(.white.opacity(player.stationPlaysAlone ? 0.25 : 1))
                }
                .disabled(player.stationPlaysAlone)
                .accessibilityLabel(skips ? Text(verbatim: "+ \(AppSettings.shared.skipForward) s") : Text("Next track"))
                Button { UIImpactFeedbackGenerator(style: .light).impactOccurred(); player.cycleRepeat() } label: {
                    Image(systemName: player.repeatMode.systemImage).font(.title3)
                        .frame(minWidth: 32, minHeight: 32)
                        .foregroundStyle(isStation ? .white.opacity(0.25)
                                         : player.repeatMode == .off ? .white.opacity(0.7) : accentColor)
                }
                .disabled(isStation)
                .accessibilityLabel("Repeat \(player.repeatMode == .off ? "off" : player.repeatMode == .all ? "all" : "one")")
            }
            .padding(.top, 8)
        }
        // A player runs left to right in every language, as on a real deck.
        .environment(\.layoutDirection, .leftToRight)
    }

    /// A live station: no length to show or seek in, no end to repeat from, no words, no
    /// link to share.
    private var isStation: Bool { player.currentSong?.isStation == true }

    /// In the bar's place for a station: it's on air, and there is nothing to seek in. As
    /// tall as the bar with its thumb.
    private var liveBadge: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(.red)
                .frame(width: 7, height: 7)
            Text("Live")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.85))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.white.opacity(0.15), in: Capsule())
        .frame(maxWidth: .infinity)
        .frame(height: 32)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Sleep Timer Sheet

    private var sleepTimerPickerSheet: some View {
        VStack(spacing: 16) {
            Text("Sleep Timer")
                .font(.headline)
                .padding(.top, 20)

            if player.sleepTimerActive {
                // Active timer: show remaining time and cancel button
                VStack(spacing: 12) {
                    if player.sleepTimerEndOfSong {
                        Image(systemName: "moon.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(accentColor)
                            .padding(.top, 20)
                        Text("End of current song")
                            .font(.title3.weight(.medium))
                            .foregroundStyle(.primary)
                    } else {
                        Text(player.sleepTimerFormatted)
                            .font(.system(size: 56, weight: .light))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .padding(.top, 20)
                        Text("remaining")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(height: 150)

                Button {
                    player.cancelSleepTimer()
                    showSleepTimerSheet = false
                } label: {
                    Text("Cancel Timer")
                        .font(.callout.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(.red.opacity(0.8))
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            } else {
                // No active timer: show picker
                Picker("Minutes", selection: $selectedSleepMinutes) {
                    ForEach([5, 10, 15, 20, 30, 45, 60, 90, 120], id: \.self) { min in
                        Text(min < 60 ? "\(min) min" : "\(min / 60)h\(min % 60 > 0 ? " \(min % 60)m" : "")")
                            .tag(min)
                    }
                }
                .pickerStyle(.wheel)
                .frame(height: 150)

                HStack(spacing: 16) {
                    Button {
                        player.startSleepTimerEndOfSong()
                        showSleepTimerSheet = false
                    } label: {
                        Text("End of Song")
                            .font(.callout.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(.ultraThinMaterial)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }

                    Button {
                        player.startSleepTimer(minutes: selectedSleepMinutes)
                        showSleepTimerSheet = false
                    } label: {
                        Text("Start Timer")
                            .font(.callout.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(accentColor)
                            .foregroundStyle(accentColor.onFill)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
        }
    }

    // MARK: - Helpers

    /// Recomputes the current and nearest lyric line indices once per time change,
    /// so each row only does O(1) index arithmetic.
    private func updateLyricIndices() {
        guard !player.lyrics.isEmpty else {
            currentLineIndex = nil
            litLines = nil
            nearestLineIndex = nil
            return
        }
        // The heard position, not the decoder's — see AudioPlayer.lyricsTime. The line and
        // the word highlight must use the same clock or they'd drift apart from each other.
        let time = player.lyricsTime
        var last: Int?
        for (i, line) in player.lyrics.enumerated() {
            guard let t = line.time else { continue }
            if t <= time {
                last = i
            } else {
                break
            }
        }
        nearestLineIndex = last
        // Karaoke logic: once the sung line is spent, move the focus to the one COMING, not
        // nowhere. It renders unlit — for a line whose cues are all in the future, no word
        // passes the "already sung" test, so the whole line comes out grey — and lights up
        // word by word when it starts. Clearing the focus instead, as this used to, left no
        // current line at all, so every line went dim and blurred during the instrumental.
        currentLineIndex = LyricWordTiming.focusIndex(lines: player.lyrics, after: last, at: time)
        litLines = currentLineIndex.map { LyricWordTiming.sungTogether(lines: player.lyrics, focus: $0, at: time) }
    }

    private var currentLyricId: UUID? {
        guard let index = currentLineIndex, index < player.lyrics.count else { return nil }
        return player.lyrics[index].id
    }

    private func lineProgress(for line: LyricsLine) -> Double {
        guard let time = line.time else { return 0 }
        let nextTime = player.lyrics.first(where: { ($0.time ?? 0) > time })?.time ?? player.duration
        let lineDuration = nextTime - time
        guard lineDuration > 0 else { return 1 }
        let elapsed = player.currentTime - time
        if elapsed < 0 { return 0 }
        if elapsed >= lineDuration { return 1 }
        return elapsed / lineDuration
    }

    private func distanceFromCurrentLine(index: Int) -> Int {
        if let lit = litLines {
            return max(lit.lowerBound - index, index - lit.upperBound, 0)
        }
        // During instrumental gaps, measure from the nearest (anchor) line
        if let anchor = nearestLineIndex {
            return abs(index - anchor)
        }
        return 0
    }

    /// True when at least one lyric line has a timestamp.
    private var areLyricsSynced: Bool {
        player.lyrics.contains { $0.time != nil }
    }

    private func blurForDistance(_ distance: Int) -> CGFloat {
        guard areLyricsSynced, blurNeighbours else { return 0 }   // Unsynced or turned off → no blur
        guard currentLineIndex != nil else {
            // Instrumental gap: blur nearby lines, hide the rest
            if distance == 0 { return 3 }
            if distance == 1 { return 5 }
            return 8
        }
        if distance == 0 { return 0 }
        // Harder falloff than before: the neighbours are context, not something to read, and
        // a long lyric sheet reads as calmer when only the sung line is sharp.
        if distance == 1 { return 5.0 }
        return 11
    }

    /// Size of a line relative to the one being sung.
    ///
    /// Applied as `scaleEffect`, never as a font size. The sheet draws every line at one
    /// size precisely so that wrapping is decided once; handing the neighbours a smaller
    /// font would re-wrap them, and the words would reshuffle inside the phrase on every
    /// line change — the exact thing that was taken out in 0f56a16. Scaling the rendered
    /// result moves the whole line as one block, however many rows it wraps onto, and it is
    /// invisible to layout, so nothing above or below shifts as the song moves on.
    ///
    /// It animates for free: the value is keyed on `distance`, which already carries an
    /// `.easeOut` on this view.
    private func scaleForDistance(_ distance: Int) -> CGFloat {
        // Full size while the sheet is being browsed by hand — every line is a candidate
        // then, so none of them should be demoted.
        guard areLyricsSynced, !isUserScrolling else { return 1 }
        return distance == 0 ? 1 : 0.84
    }

    private func opacityForDistance(_ distance: Int) -> Double {
        guard areLyricsSynced else { return 0.8 }        // Unsynced → all visible
        guard currentLineIndex != nil else {
            // Instrumental gap: only show 3 lines (anchor ± 1), all dimmed
            if distance <= 1 { return 0.3 }
            return 0.0
        }
        if distance == 0 { return 1.0 }
        // Deliberately faint. Blurring the neighbour alone wasn't enough — a blurred line
        // at 0.45 still carries enough ink to pull the eye off the line being sung. It only
        // has to say "there is more text here", so it sits at roughly a quarter, and the
        // edge mask thins it further still the closer it is to the top or bottom.
        if distance == 1 { return 0.28 }
        // Beside the player the column runs the screen's full height, so a few more lines
        // thin out below and above instead of leaving it empty under the sung one.
        if lyricsBeside { return max(0, 0.28 - 0.06 * Double(distance - 1)) }
        return 0.0
    }

    /// How far the lyric sheet dissolves into the background at each end, in points.
    ///
    /// Sized against what has to stay legible in the middle: at ~355pt of lyric area on a
    /// 16 Pro this leaves a ~170pt clear band, enough for a three-row line at the 30pt
    /// lyric size. Growing this much further would start eating the line being sung.
    private static let lyricsEdgeFadeHeight: CGFloat = 92

    /// Eased, not linear. A straight ramp still hands the outermost line half its opacity;
    /// front-loading the falloff means the outer half of the zone is all but gone, so the
    /// sheet reads as fading out rather than as being cut off.
    private static let lyricsEdgeFade = Gradient(stops: [
        .init(color: .clear,               location: 0.00),
        .init(color: .white.opacity(0.06), location: 0.25),
        .init(color: .white.opacity(0.22), location: 0.50),
        .init(color: .white.opacity(0.55), location: 0.75),
        .init(color: .white,               location: 1.00),
    ])

    private func cachedBackground(for song: Song, in geo: GeometryProxy) -> some View {
        Color.black
            .overlay {
                if let img = backgroundImage {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .blur(radius: 130)
                        .scaleEffect(1.5)
                        // Darkening alone turns a pastel into a dusty grey; the cover's
                        // colour is lifted by as much as it's deepened.
                        .saturation(backdropTone.saturation)
                        .overlay(Color.black.opacity(backdropTone.veil))
                    // If cover is too dark, blend in the most vibrant color
                    if let vibrant = backdropTone.vibrant {
                        vibrant.opacity(0.4)
                            .blendMode(.screen)
                    }
                } else {
                    // The same gradient as the placeholder cover in front: black behind a
                    // song with no artwork read as a page that failed to load.
                    LinearGradient(colors: GeneratedCoverView.hashedPalette(song.isStation ? song.title : song.coverArt ?? song.albumId ?? "music"),
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay(Color.black.opacity(0.35))
                }
            }
            .drawingGroup() // Flatten to bitmap — prevents per-frame recomposite flicker
            .ignoresSafeArea(.all)
            // No crossfade when the cover changes. Scoped to the image: a blanket nil animation
            // also stripped the dismiss slide, so a quick swipe down dropped the backdrop at
            // once and left the player floating over Home.
            .animation(nil, value: backgroundImage)
            .task(id: "\(song.coverArt ?? "")#\(ArtworkRetry.shared.generation)") {
                await loadBackgroundImage(for: song)
            }
    }

    /// Each cover's veil and tint, worked out once a session: a reopened player shows its
    /// backdrop at once rather than after the pixels are read again.
    @MainActor private static var tones: [String: BackdropTone] = [:]

    /// The backdrop on screen last, kept for the next opening while its song still plays.
    @MainActor private static var shownBackdrop: (coverArt: String, image: UIImage, tone: BackdropTone)?
    @MainActor static var lastBackdrop: (image: UIImage, tone: BackdropTone)? {
        guard let shown = shownBackdrop, shown.coverArt == AudioPlayer.shared.currentSong?.coverArt else { return nil }
        return (shown.image, shown.tone)
    }

    /// The image straight away, with its tone if already known; the tone otherwise follows.
    private func showBackground(_ image: UIImage, coverArt: String) async {
        backgroundImage = image
        if let tone = Self.tones[coverArt] {
            backdropTone = tone
            Self.shownBackdrop = (coverArt, image, tone)
            return
        }
        let tone = await Self.backdropTone(of: image)
        Self.tones[coverArt] = tone
        backdropTone = tone
        Self.shownBackdrop = (coverArt, image, tone)
    }

    private func loadBackgroundImage(for song: Song) async {
        guard let coverArt = song.coverArt, ServerManager.shared.currentServer != nil else {
            backgroundImage = nil
            backdropTone = .plain
            return
        }
        if let cached = ArtworkCache.shared.image(for: "\(coverArt)_bg") {
            await showBackground(cached, coverArt: coverArt)
            return
        }
        // Show ANY already-cached size of this cover immediately (it's heavily blurred
        // anyway) so the background never flashes empty while the dedicated bitmap loads —
        // the same progressive trick the foreground cover uses.
        if let anySize = ArtworkCache.shared.cachedImageAnySize(forCoverArt: coverArt)
            ?? song.albumId.flatMap({ ArtworkCache.shared.cachedImageAnySize(forCoverArt: $0) }) {
            await showBackground(anySize, coverArt: coverArt)
        }
        // Reuse the ordinary thumbnail rather than downloading a second bitmap: it is
        // blurred beyond recognition, and ArtworkCache throttles and caches the fetch.
        let found = await ArtworkCache.shared.backdropImage(coverArt: coverArt)
        guard !Task.isCancelled else { return }
        guard let img = found else {
            // Nothing to show at all, a file imported without its cover say: the placeholder's
            // colours rather than the last song's backdrop or black.
            if ArtworkCache.shared.cachedImageAnySize(forCoverArt: coverArt) == nil {
                backgroundImage = nil
                backdropTone = .plain
            }
            return
        }
        if img !== backgroundImage { await showBackground(img, coverArt: coverArt) }
    }

    /// Runs the pixel analysis off the main thread.
    private static func backdropTone(of image: UIImage) async -> BackdropTone {
        await Task.detached(priority: .userInitiated) {
            analyseBackdrop(image)
        }.value
    }

    /// The veil and tint the blurred cover needs so white text and controls stay readable:
    /// a light cover (a grey sleeve, a white one) used to blur into a pale grey page under
    /// white controls. The veil darkens it until its brightness is at most
    /// `BackdropTone.brightest` — the cover's own hue kept, only deeper, as Apple Music does.
    /// A very dark cover instead gets its most vibrant colour blended in.
    nonisolated static func analyseBackdrop(_ image: UIImage) -> BackdropTone {
        let (brightness, vibrant) = extractBrightnessAndVibrant(from: image)
        guard let brightness else { return .plain }
        let veil = brightness > 0 ? max(BackdropTone.plain.veil, 1 - BackdropTone.brightest / brightness) : BackdropTone.plain.veil
        return BackdropTone(veil: min(veil, BackdropTone.deepestVeil), vibrant: vibrant)
    }

    /// The image's mean brightness, and — for a dark one (mean under 0.2) — its most vibrant
    /// colour, brightened. Nil brightness when the image can't be read.
    private nonisolated static func extractBrightnessAndVibrant(from image: UIImage) -> (Double?, Color?) {
        guard let cgImage = image.cgImage else { return (nil, nil) }
        let width = min(cgImage.width, 50)
        let height = min(cgImage.height, 50)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var pixelData = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixelData, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return (nil, nil) }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var totalBrightness: Double = 0
        var bestSaturation: Double = 0
        var bestColor: (r: Double, g: Double, b: Double)?
        let pixelCount = width * height

        for i in 0..<pixelCount {
            let offset = i * 4
            let r = Double(pixelData[offset]) / 255.0
            let g = Double(pixelData[offset + 1]) / 255.0
            let b = Double(pixelData[offset + 2]) / 255.0

            // Perceived brightness (ITU-R BT.601)
            let brightness = 0.299 * r + 0.587 * g + 0.114 * b
            totalBrightness += brightness

            // HSB saturation
            let maxC = max(r, g, b)
            let minC = min(r, g, b)
            let saturation = maxC > 0 ? (maxC - minC) / maxC : 0

            // We want the most saturated, not-too-dark pixel
            if saturation > bestSaturation && brightness > 0.1 {
                bestSaturation = saturation
                bestColor = (r, g, b)
            }
        }

        let avgBrightness = totalBrightness / Double(pixelCount)

        // Only apply vibrant color correction for dark covers (avg brightness < 0.2)
        guard avgBrightness < 0.2, let color = bestColor, bestSaturation > 0.15 else { return (avgBrightness, nil) }

        // Boost the vibrant color's brightness for a more visible effect
        let boostFactor = 1.5
        return (avgBrightness, Color(
            red: min(color.r * boostFactor, 1.0),
            green: min(color.g * boostFactor, 1.0),
            blue: min(color.b * boostFactor, 1.0)
        ))
    }

    /// The release a preview is from, asked of Deezer when it wasn't met on the radar or in
    /// a search, opened in the tab on screen.
    private func openRelease(of song: Song) {
        Task {
            let found: RadarRelease?
            if let known = RadarService.shared.release(of: song) {
                found = known
            } else {
                found = await RadarCatalog.release(ofTrack: song.id.replacingOccurrences(of: "deezer-", with: ""), like: song)
            }
            guard let release = found else {
                ToastManager.shared.show(String(localized: "Deezer couldn't be reached"), icon: "exclamationmark.triangle")
                return
            }
            RadarService.shared.remember([release])
            player.pendingRelease = release
            player.isShowingNowPlaying = false
        }
    }

    /// A preview's artist as the library knows them, or nil — then the name isn't a link.
    private func libraryArtistId(of song: Song) -> String? {
        if let id = song.artistId, ArtistRef(id: id, name: "").libraryId != nil { return id }
        guard let name = song.artist.map(SongQuery.fold) else { return nil }
        return LibraryIndex.shared.artists?.first { SongQuery.fold($0.name) == name }?.id
    }

}

// MARK: - What follows the clock

// Ten times a second. Each in its own view: read from the page itself, the clock had the
// whole page worked out again with it. In the background they stop where they are: nobody
// sees them, and the screen locked over Now Playing kept them drawing all along.

/// The bar and its times, which follow the finger while it carries the song.
private struct PlayerTimeline: View {
    @State private var scrub: Double?

    var body: some View {
        VStack(spacing: 8) {
            PlayerProgressBar { scrub = $0 }
            PlayerTimes(scrub: scrub)
        }
    }
}

/// Shared with the landscape page.
struct PlayerProgressBar: View {
    var onScrub: ((Double?) -> Void)? = nil
    @Environment(AudioPlayer.self) private var player
    @Environment(\.scenePhase) private var phase
    @State private var held: Double = 0

    var body: some View {
        BufferedProgressBar(
            progress: phase == .background ? held : player.progress,
            buffer: phase == .background ? 0 : player.bufferProgress,
            accentColor: .white,
            onSeek: { player.seek(to: $0 * player.duration) },
            loading: player.isBuffering,
            onScrub: onScrub
        )
        .onChange(of: phase) { _, now in if now == .background { held = player.progress } }
    }
}

/// The song's quality between the two times. A view of its own, so the clock doesn't redo it.
private struct PlayerQuality: View {
    let song: Song?

    var body: some View {
        // Another device plays its own copy: its quality isn't known here.
        if AppSettings.shared.showSongQuality, !CastLink.shared.isActive,
           let song, let quality = AudioCacheManager.shared.playedFormat(of: song) {
            Text(quality).font(.caption2).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
        }
    }
}

private struct PlayerTimes: View {
    var scrub: Double? = nil
    @Environment(AudioPlayer.self) private var player
    @Environment(\.scenePhase) private var phase
    @State private var held: Double = 0

    var body: some View {
        let time = scrub.map { $0 * player.duration } ?? (phase == .background ? held : player.currentTime)
        HStack {
            Text(formatTime(time))
                .font(.caption2).foregroundStyle(.white.opacity(0.5))
            Spacer()
            Text("-\(formatTime(max(0, player.duration - time)))")
                .font(.caption2).foregroundStyle(.white.opacity(0.5))
        }
        .overlay { PlayerQuality(song: player.remote == nil ? player.currentSong : nil) }
        .onChange(of: phase) { _, now in if now == .background { held = player.currentTime } }
    }

    private func formatTime(_ time: TimeInterval) -> String {
        guard !time.isNaN && !time.isInfinite else { return "0:00" }
        let t = max(0, time)
        return String(format: "%d:%02d", Int(t) / 60, Int(t) % 60)
    }
}

private struct LyricsClock: View {
    let tick: () -> Void
    @Environment(AudioPlayer.self) private var player
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Color.clear.onChange(of: phase == .background ? 0 : player.lyricsTime) { _, _ in tick() }
    }
}

// MARK: - Lyrics header title reveal

/// Shows the lyrics header's title only where the artwork has already moved off it.
///
/// The mask's edge travels with the cover's trailing edge — same start, same end, same
/// animation, since both ride the transaction that toggles the lyrics — so each part of the
/// title appears the instant the cover uncovers it, and goes the instant the cover slides
/// back over it. It has to be a transition: a mask laid out inside a freshly inserted view
/// has no earlier frame to animate from and would sit at its final size from the start.
///
/// Lying under the cover isn't enough on its own. A cover that isn't square is fitted with
/// transparent bands above and below it, and the title would show through them.
private struct UncoveredByArtwork: Transition {
    /// The cover's trailing edge, from its leading edge: at full size, and in the header.
    let coveredEdge: CGFloat
    let uncoveredEdge: CGFloat

    func body(content: Content, phase: TransitionPhase) -> some View {
        content.mask(alignment: .leading) {
            Rectangle().offset(x: phase.isIdentity ? uncoveredEdge : coveredEdge)
        }
    }
}

// MARK: - Song Actions Row (isolated from progress re-renders)

/// Extracted view so the Menu doesn't re-render on every progress tick.
/// Only reads `currentSong` and `lyricsSource` from AudioPlayer — NOT progress/currentTime.
/// Equatable, and `.equatable()` where it is placed: Now Playing redraws each time the
/// elapsed time moves, and a fresh row every second made an open menu blink. Its own
/// reads of the player still refresh it; the bindings always point at the same state.
struct SongActionsRow: View, Equatable {
    static func == (a: Self, b: Self) -> Bool {
        a.song == b.song && a.showLyrics == b.showLyrics && a.accentColor == b.accentColor
    }

    let song: Song
    let showLyrics: Bool
    let accentColor: Color
    @Binding var showAddToPlaylist: Bool
    @Binding var showCredits: Bool
    @Binding var showEqualizer: Bool

    @Environment(AudioPlayer.self) private var player
    @State private var heartPop = false
    @State private var showSync = false
    @State private var syncByEar = false

    private var isStarred: Bool { player.currentSong?.isStarred ?? false }

    /// The heart: it fills the moment it's tapped, with a short burst, and the server is told
    /// behind it.
    private var favoriteButton: some View {
        Image(systemName: isStarred ? "heart.fill" : "heart")
        .font(.title3)
        .foregroundStyle(isStarred ? accentColor : .white.opacity(0.7))
        .scaleEffect(heartPop ? 1.35 : 1)
        .frame(width: 36, height: 36)
        .contentShape(Rectangle())
        .onTapGesture {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if isStarred {
                // Already favorited → open Add to Playlist
                showAddToPlaylist = true
            } else {
                // Not favorited → add to favorites
                player.toggleFavorite()
            }
        }
        .onLongPressGesture(minimumDuration: 0.5) {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            showAddToPlaylist = true
        }
        .accessibilityLabel(isStarred ? "Remove from favourites" : "Add to favourites")
        .onChange(of: player.favoriteCelebration) { _, _ in
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation(.spring(response: 0.28, dampingFraction: 0.45)) { heartPop = true }
            Task {
                try? await Task.sleep(for: .milliseconds(220))
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { heartPop = false }
            }
        }
    }

    var body: some View {
        if song.isStation || song.isPodcast {
            // A live station or a podcast episode: nothing the server could star, rate or add to a playlist. Kept
            // in place, dimmed, so the page is laid out as it is for a song.
            actions
                .disabled(true)
                .allowsHitTesting(false)
                .opacity(0.35)
        } else if song.isPreview {
            // Where a library song has its heart and menu; the badge is under the timeline.
            HStack(spacing: 2) {
                #if !APPSTORE_BUILD
                if ReleaseFetcher.shared.isAvailable { getButton } else { wishButton }
                #else
                wishButton
                #endif
                previewMenu
            }
        } else {
            actions
        }
    }

    /// Liking a preview where nothing here can fetch it: kept in the wishlist, to get from a
    /// store or from Lidarr, and starred once the server has it.
    private var wishButton: some View {
        let isOn = Wishlist.shared.contains(song)
        return Image(systemName: isOn ? "heart.fill" : "heart")
            .font(.title3)
            .foregroundStyle(isOn ? accentColor : .white.opacity(0.7))
            .scaleEffect(heartPop ? 1.35 : 1)
            .frame(width: 36, height: 36)
            .contentShape(Rectangle())
            .onTapGesture {
                if isOn {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    Wishlist.shared.remove(song)
                    return
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Wishlist.shared.like(song, keep: true)
                withAnimation(.spring(response: 0.28, dampingFraction: 0.45)) { heartPop = true }
                Task {
                    try? await Task.sleep(for: .milliseconds(220))
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { heartPop = false }
                }
            }
            .accessibilityLabel(isOn ? "Remove from your wishlist" : "Add to your wishlist")
    }

    /// Where else the preview's song can be had, and the way to turn its artist down.
    private var previewMenu: some View {
        Menu {
            WishlistStoreButtons(song: song)
            Button(role: .destructive) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                Wishlist.shared.dislike(song)
                player.next()
            } label: {
                Label("Not for me", systemImage: "hand.thumbsdown")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
    }

    #if !APPSTORE_BUILD
    private var releaseFetch: ReleaseFetch? { ReleaseFetcher.shared.fetch(covering: song) }

    /// Liking a preview gets the song: found on Soulseek, downloaded, added to the server —
    /// and starred once it's there. The whole release is had from its page.
    private var getButton: some View {
        let fetch = releaseFetch
        let isOn = fetch != nil && fetch?.stage != .failed
        return Image(systemName: isOn ? "heart.fill" : "heart")
            .font(.title3)
            .foregroundStyle(isOn ? accentColor : .white.opacity(0.7))
            .symbolEffect(.pulse, options: .repeating, isActive: fetch?.isActive == true)
            .scaleEffect(heartPop ? 1.35 : 1)
            .frame(width: 36, height: 36)
            .contentShape(Rectangle())
            .onTapGesture {
                guard !isOn else { return }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                ReleaseFetcher.shared.get(preview: song)
                Wishlist.shared.like(song, keep: false)
                withAnimation(.spring(response: 0.28, dampingFraction: 0.45)) { heartPop = true }
                Task {
                    try? await Task.sleep(for: .milliseconds(220))
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { heartPop = false }
                }
            }
            .accessibilityLabel(isOn ? "Getting this song" : "Like, and get this song")
    }
    #endif

    private var actions: some View {
        HStack(spacing: 2) {
            favoriteButton
            Menu {
                // In the menu rather than beside the heart, where it weighed on the row.
                if player.isNonstop {
                    Button(role: .destructive) {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        player.dislikeNonstopSong()
                    } label: {
                        Label("Not for me", systemImage: "hand.thumbsdown")
                    }
                }
                ControlGroup {
                    Button { player.playNext(song) } label: {
                        Label("Play Next", systemImage: "text.insert")
                    }
                    Button { player.addToQueue(song) } label: {
                        Label("Add to Queue", systemImage: "text.append")
                    }
                }
                .controlGroupStyle(.compactMenu)
                // A line of its own, not a third icon in the row above, where it went unseen (#52).
                Button { showAddToPlaylist = true } label: {
                    Label("Add to Playlist", systemImage: "text.badge.plus")
                }
                // Kept once downloaded: it opens what the phone holds, where this song is.
                if DownloadManager.shared.isDownloaded(song.id) {
                    Button {
                        player.isShowingNowPlaying = false
                        player.pendingLibraryPage = .downloaded
                    } label: {
                        Label("Downloaded", systemImage: "checkmark.circle.fill")
                    }
                    .tint(accentColor)
                } else {
                    Button {
                        Task { await DownloadManager.shared.downloadSong(song) }
                    } label: {
                        Label("Download", systemImage: "arrow.down.circle")
                    }
                }

                Divider()
                if !song.isPreview { SongRatingMenu(songs: [song]) }
                Button { showCredits = true } label: {
                    Label("Song Info", systemImage: "info.circle")
                }

                // The rarer tools, one row each, so the menu fits without scrolling.
                Divider()
                if showLyrics {
                    Menu {
                        // Lyrics with no timing at all: the phone can time them by listening.
                        if !player.lyrics.isEmpty, player.lyrics.allSatisfy({ $0.time == nil }) {
                            Button {
                                syncByEar = true
                                showSync = true
                            } label: {
                                Label("Sync Automatically", systemImage: "waveform")
                            }
                        }
                        Button {
                            syncByEar = false
                            showSync = true
                        } label: {
                            Label("Sync Lyrics", systemImage: "timer")
                        }
                        .disabled(player.lyrics.isEmpty)
                        Button { player.refetchLyrics() } label: {
                            Label("Refetch Lyrics", systemImage: "arrow.clockwise")
                        }
                    } label: {
                        Label("Lyrics", systemImage: "quote.bubble")
                    }
                }
                Menu {
                    Button { showEqualizer = true } label: {
                        Label("Equalizer", systemImage: "slider.vertical.3")
                    }
                    // A semitone at a time, speed and all, as on a turntable.
                    ControlGroup {
                        Button { player.pitchSemitones -= 1 } label: {
                            Label("Down", systemImage: "minus")
                        }
                        .disabled(player.pitchSemitones <= -6)
                        Button { player.pitchSemitones = 0 } label: {
                            if player.pitchSemitones == 0 {
                                Text("Pitch")
                            } else {
                                Text(player.pitchSemitones.formatted(.number.sign(strategy: .always())))
                            }
                        }
                        Button { player.pitchSemitones += 1 } label: {
                            Label("Up", systemImage: "plus")
                        }
                        .disabled(player.pitchSemitones >= 6)
                    }
                    .menuActionDismissBehavior(.disabled)
                    // Speed keeps the voice's pitch, for podcasts and audiobooks: 5 % at a time
                    // here, the usual ones just below.
                    ControlGroup {
                        Button { player.playbackSpeed = AudioPlayer.speed(player.playbackSpeed, steps: -1) } label: {
                            Label("Down", systemImage: "minus")
                        }
                        .disabled(player.playbackSpeed <= 0.5)
                        Button { player.playbackSpeed = 1 } label: {
                            if player.playbackSpeed == 1 {
                                Text("Speed")
                            } else {
                                Text(player.playbackSpeed.formatted(.number.precision(.fractionLength(0...2))) + "×")
                            }
                        }
                        Button { player.playbackSpeed = AudioPlayer.speed(player.playbackSpeed, steps: 1) } label: {
                            Label("Up", systemImage: "plus")
                        }
                        .disabled(player.playbackSpeed >= 3)
                    }
                    .menuActionDismissBehavior(.disabled)
                    Picker(selection: Binding(get: { player.playbackSpeed }, set: { player.playbackSpeed = $0 })) {
                        ForEach(AudioPlayer.speeds, id: \.self) { speed in
                            Text(speed.formatted(.number.precision(.fractionLength(0...2))) + "×").tag(speed)
                        }
                    } label: {
                        Label("Speed", systemImage: "gauge.with.dots.needle.67percent")
                    }
                    .pickerStyle(.menu)
                } label: {
                    Label("Sound", systemImage: "dial.medium")
                }
                if SharePlay.shared.isActive {
                    Button { SharePlay.shared.leave() } label: {
                        Label("Leave SharePlay", systemImage: "shareplay.slash")
                    }
                } else {
                    ShareLink(item: ListenTogetherInvite(),
                              preview: SharePreview("Listen Together on Aura")) {
                        Label("SharePlay", systemImage: "shareplay")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
        }
        .fullScreenCover(isPresented: $showSync) {
            LyricsSyncView(song: song, lines: player.lyrics, listensOnOpen: syncByEar)
        }
    }
}

// MARK: - Backdrop tone

/// How Now Playing's blurred-cover backdrop is corrected for the cover it comes from.
struct BackdropTone: Equatable {
    /// Black laid over the blurred cover, 0…1.
    let veil: Double
    /// A dark cover's most vibrant colour, screened over it; nil for any other cover.
    let vibrant: Color?

    /// Every cover gets at least this: it's what a mid-toned cover always had.
    static let plain = BackdropTone(veil: 0.22, vibrant: nil)
    /// The brightest the backdrop may stay under white text, as mean perceived brightness.
    static let brightest: Double = 0.38
    /// The deepest veil, for a white sleeve: deep enough for white text, still the
    /// cover's grey or pastel rather than a near-black.
    static let deepestVeil: Double = 0.52
    /// How much colour comes back per unit of veil beyond `plain`'s.
    private static let saturationPerVeil: Double = 1.2

    /// A grey cover stays grey; a pastel one keeps its hue as it darkens.
    var saturation: Double { 1 + max(0, veil - Self.plain.veil) * Self.saturationPerVeil }
}

/// Folds a row of the player to nothing while the inline queue is scrolled down.
private struct FoldAway: ViewModifier {
    let hidden: Bool
    func body(content: Content) -> some View {
        content
            .frame(height: hidden ? 0 : nil, alignment: .top)
            .clipped()
            .opacity(hidden ? 0 : 1)
            .allowsHitTesting(!hidden)
    }
}

/// A preview's mark, between the timecodes: thirty seconds of a song the server doesn't
/// have — or, in the sideload build, how far its fetch has got.
struct PreviewBadge: View {
    let song: Song

    var body: some View {
        Text(badgeText)
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.white.opacity(0.15), in: Capsule())
            .contentTransition(.numericText())
            .animation(.easeInOut, value: badgeText)
            .accessibilityLabel(badgeText == String(localized: "Preview") ? String(localized: "Thirty-second preview") : badgeText)
    }

    private var badgeText: String {
        #if !APPSTORE_BUILD
        if let fetch = ReleaseFetcher.shared.fetch(covering: song) {
            switch fetch.stage {
            case .searching: return String(localized: "Searching…")
            case .downloading:
                return fetch.progress > 0
                    ? fetch.progress.formatted(.percent.precision(.fractionLength(0)))
                    : String(localized: "Queued…")
            case .importing: return String(localized: "Adding…")
            case .ready: return String(localized: "In your library")
            case .failed: break
            }
        }
        #endif
        return String(localized: "Preview")
    }
}

extension View {
    /// A sheet opened from the player sits on the player's own colours, deeper, so it reads
    /// as the player's next layer rather than another screen.
    func coverSheet(_ image: UIImage?, _ tone: BackdropTone) -> some View {
        environment(\.coverSheet, true)
            .background { CoverSheetBackdrop(image: image, tone: tone) }
            .presentationBackground(Color.themeBg)
    }
}

private struct CoverSheetBackdrop: View {
    let image: UIImage?
    let tone: BackdropTone

    var body: some View {
        Color.black.overlay {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: 130)
                    .scaleEffect(1.5)
                    .saturation(tone.saturation)
                    // A step darker than the player: rows and text sit on it.
                    .overlay(Color.black.opacity(min(tone.veil + 0.25, 0.85)))
            } else {
                Color.themeBg
            }
        }
        .clipped()
        // Not flattened with `drawingGroup`: at half height iOS shrinks the sheet to 96 %, and
        // a flattened picture came out shrunk twice, bare on the right and at the bottom.
        .ignoresSafeArea()
    }
}

