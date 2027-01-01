import SwiftUI
import AVKit
import MediaPlayer
import CoreImage
import UIKit

// MARK: - Dock

/// Where the mini player's cover sits on screen, so the big cover can leave from there and
/// come home to it while the page moves. Ported from Appy Music's `Dock`.
@MainActor final class AppyDock {
    static let shared = AppyDock()
    static let spring = Animation.spring(duration: 0.45, bounce: 0)
    var cover: CGRect?
    /// To the nearest point. Finer than that a moving page never measures the same twice,
    /// and every new answer would lay it out again.
    nonisolated static func settled(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX.rounded(), y: r.minY.rounded(), width: r.width.rounded(), height: r.height.rounded())
    }
}

// MARK: - Player

/// Aura's take on Appy Music's iPhone player: full-bleed cover with the artwork mirrored
/// beneath it, glass controls, centred elapsed / status / remaining line, the system volume
/// bar and AirPlay, and pages for lyrics and the queue under a shrinking header cover.
///
/// The layout and motion follow Appy Music's `NowPlaying.swift` (GPL-3.0); the data comes
/// from Aura's `AudioPlayer` instead of Appy's engine.
struct AppyPlayer: View {
    @Environment(AudioPlayer.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var appSettings = AppSettings.shared
    @State private var page = Page.cover
    /// How far down the page is: 0 open, 1 off the screen. One number for dragging and
    /// closing, so they never argue. The cover itself slides in with the system sheet.
    @State private var place = 0.0
    @State private var closing = false
    /// Where the mini player's cover is, read once as each movement starts. Watching it
    /// instead made the page measure itself without end.
    @State private var home = AppyDock.shared.cover
    @State private var showAddToPlaylist = false
    @State private var showCredits = false
    @State private var showEqualizer = false
    @State private var showShare = false
    enum Page { case cover, lyrics, queue }
    /// The big cover becomes the small one over the lyrics, and grows back out of it.
    @Namespace private var covers

    #if DEBUG
    init() {
        // `-shotPage lyrics|queue` opens the player on a page for screenshots.
        if UserDefaults.standard.string(forKey: "shotPage") == "lyrics" {
            _page = State(initialValue: .lyrics)
        } else if UserDefaults.standard.string(forKey: "shotPage") == "queue" {
            _page = State(initialValue: .queue)
        }
    }
    #endif

    var body: some View {
        GeometryReader { screen in
            let height = screen.size.height + screen.safeAreaInsets.top + screen.safeAreaInsets.bottom
            // Edge to edge only on a phone held upright; elsewhere it would push everything
            // off the page.
            let full = screen.size.width < height * 0.6
            // Wide enough that stacking the cover over the controls would push them off.
            let wide = !full && screen.size.width > height * 1.15
            let top = screen.safeAreaInsets.top
            let fly = AppyFly(place: place, travel: height, top: top, dock: home)
            ZStack(alignment: .top) {
                AppyBackdrop(song: player.currentSong, full: full, reading: page != .cover)
                    .clipShape(.rect(cornerRadius: place > 0 ? 40 : 0, style: .continuous))
                    .ignoresSafeArea()
                if full, page == .cover, let song = player.currentSong {
                    AppyCover(song: song, side: screen.size.width, corner: 0)
                        .matchedGeometryEffect(id: "cover", in: covers)
                        // The clock lies on the cover itself, and has to be seen on a white one too.
                        .overlay {
                            LinearGradient(stops: [
                                .init(color: .black.opacity(0.45 * (1 - place)), location: 0),
                                .init(color: .black.opacity(0.26 * (1 - place)), location: 0.08),
                                .init(color: .clear, location: 0.22)
                            ], startPoint: .top, endPoint: .bottom)
                        }
                        .mask {
                            LinearGradient(stops: AppyBackdrop.foot((1 - place * 2.5).clamped),
                                           startPoint: .top, endPoint: .bottom)
                        }
                        .modifier(fly)
                        .padding(.top, -top)
                        .allowsHitTesting(false)
                }
                content(width: screen.size.width, height: screen.size.height,
                        travel: height, top: top, full: full, wide: wide)
            }
            .coordinateSpace(.named("page"))
            .offset(y: place * height)
            .background { Color.black.opacity(0.45 * (1 - place)).ignoresSafeArea() }
            .foregroundStyle(.white)
            // The player is always dark, whatever the app appearance. Pinned on the content
            // so the sheets presented from it still follow the user's setting.
            .preferredColorScheme(.dark)
            .environment(\.colorScheme, .dark)
            .gesture(
                DragGesture(minimumDistance: 16)
                    .onChanged { value in
                        guard page == .cover, !closing else { return }
                        if place == 0 { home = AppyDock.shared.cover }
                        place = max(0, value.translation.height) / height
                    }
                    .onEnded { drag in
                        guard page == .cover, !closing else { return }
                        let speed = drag.velocity.height
                        if speed > 700 || (drag.translation.height > height * 0.22 && speed > -200) {
                            close(speed / height)
                        } else {
                            withAnimation(AppyDock.spring) { place = 0 }
                        }
                    }
            )
        }
        .onAppear {
            home = AppyDock.shared.cover
        }
        .onChange(of: player.currentSong == nil) { _, none in
            if none { close() }
        }
        .sheet(isPresented: $showAddToPlaylist) {
            if let song = player.currentSong { AddToPlaylistView(song: song) }
        }
        .sheet(isPresented: $showCredits) {
            if let song = player.currentSong { SongCreditsSheet(song: song) }
        }
        .sheet(isPresented: $showEqualizer) {
            EqualizerView()
        }
        .sheet(isPresented: $showShare) {
            if let song = player.currentSong { SongShareSheet(song: song) }
        }
        .presentationBackground(.clear)
    }

    /// Carries on at the finger's own speed until the page is off the screen, and only then
    /// lets it go.
    private func close(_ speed: Double = 0) {
        guard !closing else { return }
        closing = true
        if place == 0 { home = AppyDock.shared.cover }
        withAnimation(.interpolatingSpring(duration: 0.45, bounce: 0,
                                           initialVelocity: speed / max(0.2, 1 - place)),
                      completionCriteria: .logicallyComplete) {
            place = 1
        } completion: {
            dismiss()
        }
    }

    private func content(width: CGFloat, height: CGFloat, travel: Double,
                         top: Double, full: Bool, wide: Bool) -> some View {
        let fly = AppyFly(place: place, travel: travel, top: top, dock: home)
        return VStack(spacing: 0) {
            Capsule().fill(.white.opacity(0.4)).frame(width: 40, height: 5).padding(.top, 8).padding(.bottom, 10)
                .frame(maxWidth: .infinity).contentShape(.rect).onTapGesture { close() }
                .accessibilityLabel("Close").accessibilityAddTraits(.isButton).accessibilityIdentifier("close")
            if page == .cover {
                if wide {
                    wideCover(width: width, height: height, fly: fly)
                } else {
                    Spacer(minLength: 0)
                    // The full cover lies behind; this only keeps its room, so nothing below it moves.
                    if full {
                        Color.clear.aspectRatio(1, contentMode: .fit).frame(maxWidth: 420).padding(.horizontal, 28)
                    } else {
                        AppyCover(song: player.currentSong, side: min(420, width - 56), corner: 16)
                            .shadow(color: .black.opacity(0.35), radius: 24, y: 14)
                            .scaleEffect(player.isPlaying ? 1 : 0.84)
                            .animation(.spring(duration: 0.5, bounce: 0.3), value: player.isPlaying)
                            .matchedGeometryEffect(id: "cover", in: covers)
                            .modifier(fly)
                            .padding(.horizontal, 28)
                            .zIndex(1)
                    }
                    Spacer(minLength: 0)
                    heading.padding(.horizontal, 28)
                    controls
                }
            } else {
                HStack(spacing: 12) {
                    AppyCover(song: player.currentSong, side: 56, corner: 8)
                        .matchedGeometryEffect(id: "cover", in: covers)
                        .modifier(fly)
                        .zIndex(1)
                    heading
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 8)
                if page == .lyrics {
                    AppyLyricsPage().id(player.currentSong?.id)
                } else {
                    AppyQueuePage()
                }
                controls
            }
        }
        .foregroundStyle(.white)
        .animation(.smooth(duration: 0.35), value: page)
    }

    /// On a wide screen — an iPad on its side, a Duo — the cover sits beside the heading and
    /// controls rather than above them, which would push them off the short height.
    private func wideCover(width: CGFloat, height: CGFloat, fly: AppyFly) -> some View {
        HStack(spacing: 28) {
            AppyCover(song: player.currentSong, side: min(width * 0.42, height - 48), corner: 16)
                .shadow(color: .black.opacity(0.35), radius: 24, y: 14)
                .matchedGeometryEffect(id: "cover", in: covers)
                .modifier(fly)
                .zIndex(1)
            VStack(spacing: 0) {
                heading
                Spacer(minLength: 8)
                Group {
                    AppyScrubber().padding(.top, 18)
                    transport.padding(.vertical, 18)
                    AppyVolumeBar().frame(height: 34)
                    foot.padding(.top, 14).padding(.bottom, 8)
                }
                .padding(.horizontal, 4)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var controls: some View {
        Group {
            AppyScrubber().padding(.top, 18)
            transport.padding(.vertical, 18)
            AppyVolumeBar().frame(height: 34)
            foot.padding(.top, 14).padding(.bottom, 8)
        }
        .padding(.horizontal, 28)
    }

    private var heading: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(player.currentSong?.title ?? "")
                    .font(.title2.bold())
                    .lineLimit(1)
                    .accessibilityIdentifier("title")
                Button {
                    guard let id = player.currentSong?.artistId else { return }
                    player.pendingArtistId = id
                    player.isShowingNowPlaying = false
                } label: {
                    Text(player.currentSong?.artist ?? "")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .disabled(player.currentSong?.artistId == nil)
                .accessibilityIdentifier("artist")
            }
            .contentTransition(.opacity)
            .animation(.smooth, value: player.currentSong)
            Spacer(minLength: 0)
            if let song = player.currentSong {
                AppyRoundButton(symbol: song.isStarred ? "star.fill" : "star",
                                label: "Favourite", on: song.isStarred, size: 38) {
                    player.toggleFavorite()
                }
                Menu {
                    menu(for: song)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 38, height: 38)
                        .contentShape(.circle)
                }
                .auraGlass(in: Circle(), interactive: true)
                .accessibilityLabel("More")
            }
        }
    }

    @ViewBuilder private func menu(for song: Song) -> some View {
        ControlGroup {
            Button { player.playNext(song) } label: {
                Label("Play Next", systemImage: "text.insert")
            }
            Button { player.addToQueue(song) } label: {
                Label("Add to Queue", systemImage: "text.append")
            }
            Button { showAddToPlaylist = true } label: {
                Label("Add to Playlist", systemImage: "text.badge.plus")
            }
        }
        .controlGroupStyle(.compactMenu)

        Button { showCredits = true } label: {
            Label("Song Info", systemImage: "info.circle")
        }
        Button { showEqualizer = true } label: {
            Label("Equalizer", systemImage: "slider.vertical.3")
        }
        Button { showShare = true } label: {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        Menu("Sleep Timer", systemImage: "moon.zzz") {
            ForEach([15, 30, 45, 60], id: \.self) { minutes in
                Button("\(minutes) minutes") { player.startSleepTimer(minutes: minutes) }
            }
            Button("End of This Song") { player.startSleepTimerEndOfSong() }
            if player.sleepTimerActive {
                Button("Turn Off", role: .destructive) { player.cancelSleepTimer() }
            }
        }
        Divider()
        Button {
            appSettings.fullPlayerStyle = .aura
            appSettings.save()
        } label: {
            Label("Aura Player", systemImage: "arrow.left.arrow.right")
        }
    }

    private var transport: some View {
        HStack {
            Spacer()
            Button { player.previous() } label: {
                Image(systemName: "backward.fill").font(.system(size: 32))
            }
            .accessibilityLabel("Previous")
            Spacer()
            Button { player.togglePlayPause() } label: {
                ZStack {
                    if player.isBuffering {
                        ProgressView().controlSize(.large).tint(.white)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 46))
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: 70, height: 60)
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            Spacer()
            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.system(size: 32))
            }
            .accessibilityLabel("Next")
            Spacer()
        }
        .buttonStyle(.plain)
    }

    private var foot: some View {
        HStack {
            AppyRoundButton(symbol: page == .lyrics ? "quote.bubble.fill" : "quote.bubble",
                            label: "Lyrics", on: page == .lyrics) {
                page = page == .lyrics ? .cover : .lyrics
            }
            Spacer()
            AppyRoundButton(symbol: "shuffle", label: "Shuffle", on: player.isShuffled) {
                player.toggleShuffle()
            }
            Spacer()
            AppyRoundButton(symbol: "list.bullet", label: "Queue", on: page == .queue) {
                page = page == .queue ? .cover : .queue
            }
        }
        .padding(.horizontal, 26)
    }
}

/// The full-screen player host: picks between Aura's own player and the Appy-style one, so
/// changing the setting while the player is open swaps it in place.
struct FullPlayerView: View {
    @State private var appSettings = AppSettings.shared

    var body: some View {
        if appSettings.fullPlayerStyle == .appy {
            AppyPlayer()
        } else {
            NowPlayingView()
        }
    }
}

// MARK: - Motion

/// Carries the player's cover between its own place and the mini player's while the page
/// moves under it.
struct AppyFly: ViewModifier {
    let place: Double, travel: Double, top: Double, dock: CGRect?
    @State private var here = CGRect.zero
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        let home = still ? nil : dock
        let small = home.map { here.width > 0 ? $0.width / here.width : 1 } ?? 1
        content
            .onGeometryChange(for: CGRect.self) { AppyDock.settled($0.frame(in: .named("page"))) } action: {
                if place == 0 || here == .zero { here = $0 }
            }
            .scaleEffect(1 + (small - 1) * place, anchor: .topLeading)
            // The page has already moved it down by its own travel; the rest of the way is
            // measured from there.
            .offset(x: home.map { ($0.minX - here.minX) * place } ?? 0,
                    y: home.map { ($0.minY - here.minY - top - travel) * place } ?? 0)
    }
}

/// Dips under a finger, and springs back.
struct AppyPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.2), value: configuration.isPressed)
    }
}

// MARK: - Buttons & cover

struct AppyRoundButton: View {
    let symbol: String, label: String
    var on = false
    var size: CGFloat = 44
    let action: () -> Void
    @Environment(\.appAccentColor) private var accentColor

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(on ? accentColor : .white)
                .frame(width: size, height: size)
                .contentShape(.circle)
        }
        .buttonStyle(AppyPress())
        .auraGlass(in: Circle(), interactive: true)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Square cover art, sized to the side it is given. Uses Aura's artwork cache and generated
/// placeholders so a song without art still looks finished.
struct AppyCover: View {
    let song: Song?
    let side: CGFloat
    var corner: CGFloat = 0

    var body: some View {
        CoverArtImage(coverArt: song?.displayCoverArt, size: side, cornerRadius: corner,
                      fallbackCoverArt: song?.albumId,
                      placeholderName: song?.title, placeholderKind: .song)
            .accessibilityHidden(true)
    }
}

// MARK: - Backdrop

struct AppyBackdrop: View {
    @Environment(AudioPlayer.self) private var player
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    let song: Song?
    /// Under an edge-to-edge cover: the same picture, blurred, just behind it and mirrored
    /// from its foot down.
    var full = false
    var reading = false
    @State private var image: UIImage?

    static func foot(_ share: Double) -> [Gradient.Stop] {
        (0...8).map { i in
            let t = Double(i) / 8
            return .init(color: .black.opacity(1 - share * t * t * t * (t * (t * 6 - 15) + 10)),
                         location: i == 0 ? 0.54 : 0.54 + 0.46 * t)
        }
    }

    var body: some View {
        ZStack {
            Color.black
            Group {
                if let image, full {
                    GeometryReader { g in
                        VStack(spacing: 0) {
                            Image(uiImage: image).resizable().interpolation(.high)
                                .frame(width: g.size.width, height: g.size.width)
                            Image(uiImage: image).resizable().interpolation(.high).scaleEffect(y: -1)
                                .frame(width: g.size.width, height: max(0, g.size.height - g.size.width))
                        }
                    }
                    .overlay {
                        LinearGradient(stops: [
                            .init(color: .black.opacity(0.2), location: 0),
                            .init(color: .clear, location: 0.12),
                            .init(color: .clear, location: 0.36),
                            .init(color: .black.opacity(0.18), location: 0.56),
                            .init(color: .black.opacity(0.36), location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                    }
                    .overlay { Color.black.opacity(reading ? 0.48 : 0).animation(.smooth, value: reading) }
                } else if let image {
                    // Blurred once, when it was made, so drawing it costs next to nothing
                    // however it moves.
                    TimelineView(.animation(minimumInterval: 1 / 20,
                                            paused: !player.isPlaying || scenePhase != .active
                                                || reduceMotion || lowPower)) { time in
                        let t = time.date.timeIntervalSinceReferenceDate
                        GeometryReader { g in
                            let side = max(g.size.width, g.size.height)
                            ZStack {
                                Image(uiImage: image).resizable().interpolation(.high)
                                    .frame(width: side * 1.7, height: side * 1.7)
                                    .rotationEffect(.degrees(t * 2.2))
                                Image(uiImage: image).resizable().interpolation(.high)
                                    .frame(width: side * 1.7, height: side * 1.7)
                                    .rotationEffect(.degrees(120 - t * 3.1))
                                    .opacity(0.5)
                            }
                            .position(x: g.size.width / 2, y: g.size.height / 2)
                        }
                        // The turning copies are far bigger than the screen: uncut, they show
                        // as tilted sheets once the page moves.
                        .clipped()
                    }
                    .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
                        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
                    }
                    .onAppear { lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
                } else {
                    LinearGradient(colors: AppyCoverPalette.colours(song),
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .overlay(.black.opacity(full ? 0.06 : 0.42))
        }
        .animation(.smooth(duration: 1), value: image)
        .task(id: song?.id) {
            guard let song else {
                image = nil
                return
            }
            let loaded = await AppyArtwork.load(song)
            guard !Task.isCancelled else { return }
            image = loaded.flatMap(AppyArtwork.blurred)
        }
    }
}

enum AppyArtwork {
    private static let context = CIContext()

    /// The song's artwork from Aura's cache, falling back to the album cover when the
    /// track's own id has none.
    static func load(_ song: Song) async -> UIImage? {
        guard let art = song.displayCoverArt else { return nil }
        let size = ArtworkCache.heroSize
        let key = "\(art)_\(size)"
        if let hit = ArtworkCache.shared.image(for: key) { return hit }
        if let image = await ArtworkCache.shared.fetchImage(coverArt: art, requestSize: size, key: key) {
            return image
        }
        if let album = song.albumId, album != art {
            let fallbackKey = "\(album)_\(size)"
            if let hit = ArtworkCache.shared.image(for: fallbackKey) { return hit }
            return await ArtworkCache.shared.fetchImage(coverArt: album, requestSize: size, key: fallbackKey)
        }
        return nil
    }

    /// A small, heavily blurred, richer copy, with its edges carried outwards so none of
    /// them show. Ported from Appy Music's `Backdrop.blurred`.
    static func blurred(_ image: UIImage) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let from = CIImage(cgImage: cg)
        let size = 160.0
        let small = from.transformed(by: CGAffineTransform(scaleX: size / from.extent.width,
                                                             y: size / from.extent.height))
        let soft = small.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 22])
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.5])
        return context.createCGImage(soft, from: CGRect(x: 0, y: 0, width: size, height: size))
            .map { UIImage(cgImage: $0) }
    }
}

/// The same two colours every time for the same album, for the placeholder backdrop.
enum AppyCoverPalette {
    static func colours(_ song: Song?) -> [Color] {
        guard let song else { return [Color(white: 0.35), Color(white: 0.18)] }
        let name = song.album.flatMap { $0.isEmpty ? nil : $0 } ?? song.title
        let seed = name.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        let hue = Double(seed % 360) / 360
        return [
            Color(hue: hue, saturation: 0.55, brightness: 0.85),
            Color(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.75, brightness: 0.45)
        ]
    }
}

// MARK: - Scrubber

struct AppyScrubber: View {
    @Environment(AudioPlayer.self) private var player
    @State private var dragging: Double?

    var body: some View {
        let fallback = Double(player.currentSong?.duration ?? 0)
        let length = max(player.duration > 0 ? player.duration : fallback, 1)
        let at = min(dragging ?? player.currentTime, length)
        VStack(spacing: 8) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25))
                    Rectangle().fill(.white.opacity(0.9))
                        .frame(width: g.size.width * min(1, at / length))
                }
                .clipShape(.capsule)
                .frame(height: dragging == nil ? 7 : 12)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            dragging = min(1, max(0, value.location.x / g.size.width)) * length
                        }
                        .onEnded { _ in
                            if let to = dragging { player.seek(to: to) }
                            dragging = nil
                        }
                )
                .animation(.snappy, value: dragging == nil)
            }
            .frame(height: 24)
            .accessibilityElement()
            .accessibilityLabel("Position")
            .accessibilityValue(AppyClock.string(at))
            .accessibilityIdentifier("scrubber")
            .accessibilityAdjustableAction { direction in
                let delta = direction == .increment ? 15.0 : -15.0
                player.seek(to: min(length, max(0, at + delta)))
            }
            ZStack {
                HStack {
                    Text(AppyClock.string(at)).accessibilityIdentifier("elapsed")
                    Spacer()
                    Text("-" + AppyClock.string(length - at))
                }
                Text(status).lineLimit(1).padding(.horizontal, 60)
                    .accessibilityIdentifier("status")
            }
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.6))
        }
    }

    private var status: String {
        if player.isBuffering { return String(localized: "Loading…") }
        if let song = player.currentSong {
            if song.isPreview { return String(localized: "Preview") }
            var parts: [String] = []
            if let suffix = song.suffix, !suffix.isEmpty {
                parts.append(suffix.uppercased().replacingOccurrences(of: "M4A", with: "AAC"))
            }
            if let rate = song.bitRate, rate > 0 {
                parts.append("\(rate) kbps")
            }
            if !parts.isEmpty { return parts.joined(separator: "  ·  ") }
        }
        return player.playbackSource == .unknown ? "" : player.playbackSource.displayName
    }
}

enum AppyClock {
    static func string(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.isFinite ? seconds : 0))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Volume

/// The phone's own volume. Apple gives apps no other way to it.
struct AppyVolumeBar: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill")
            #if targetEnvironment(simulator)
            Capsule().fill(.white.opacity(0.25))
                .overlay(alignment: .leading) {
                    GeometryReader { g in
                        Capsule().fill(.white.opacity(0.9)).frame(width: g.size.width * 0.7)
                    }
                }
                .frame(height: 7)
            #else
            AppySystemVolume().frame(height: 22)
            #endif
            Image(systemName: "speaker.wave.3.fill")
            AppyRoutePicker().frame(width: 30, height: 30)
        }
        .font(.footnote)
        .foregroundStyle(.white.opacity(0.6))
    }

    private struct AppySystemVolume: UIViewRepresentable {
        func makeUIView(context: Context) -> MPVolumeView {
            let view = MPVolumeView()
            view.showsRouteButton = false
            view.tintColor = .white
            return view
        }
        func updateUIView(_ view: MPVolumeView, context: Context) {}
    }

    private struct AppyRoutePicker: UIViewRepresentable {
        func makeUIView(context: Context) -> UIView {
            let view = AVRoutePickerView()
            view.tintColor = UIColor.white.withAlphaComponent(0.7)
            view.activeTintColor = .white
            return view
        }
        func updateUIView(_ view: UIView, context: Context) {}
    }
}

// MARK: - Queue page

struct AppyQueuePage: View {
    @Environment(AudioPlayer.self) private var player
    @State private var appSettings = AppSettings.shared

    private struct Row: Identifiable {
        enum Source { case user(Int), auto(Int) }
        let id: String
        let song: Song
        let source: Source
    }

    /// Matches Aura's play order: songs queued by hand play first, then the rest of the
    /// queue after the current track.
    private var rows: [Row] {
        var out: [Row] = []
        for (i, song) in player.userQueue.enumerated() {
            out.append(Row(id: "user-\(i)-\(song.id)", song: song, source: .user(i)))
        }
        let start = player.queueIndex + 1
        guard start < player.queue.count else { return out }
        for i in start..<player.queue.count {
            let song = player.queue[i]
            out.append(Row(id: "queue-\(i)-\(song.id)", song: song, source: .auto(i)))
        }
        return out
    }

    var body: some View {
        List {
            HStack(spacing: 10) {
                toggle("shuffle", "Shuffle", player.isShuffled) { player.toggleShuffle() }
                toggle(player.repeatMode == .one ? "repeat.1" : "repeat", "Repeat", player.repeatMode != .off) {
                    player.cycleRepeat()
                }
                toggle("arrow.left.arrow.right", "Crossfade", appSettings.crossfadeSeconds > 0) {
                    appSettings.crossfadeSeconds = appSettings.crossfadeSeconds > 0 ? 0 : 6
                    appSettings.save()
                }
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 24, bottom: 8, trailing: 24))

            Section {
                ForEach(rows) { row in
                    Button { jump(row) } label: {
                        HStack(spacing: 12) {
                            CoverArtImage(coverArt: row.song.displayCoverArt, size: 44, cornerRadius: 6,
                                          fallbackCoverArt: row.song.albumId,
                                          placeholderName: row.song.title, placeholderKind: .song)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.song.title).lineLimit(1)
                                Text(row.song.artist ?? String(localized: "Unknown Artist"))
                                    .font(.subheadline)
                                    .foregroundStyle(.white.opacity(0.6))
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(.white.opacity(0.15))
                }
                .onDelete { offsets in delete(offsets) }
                .onMove { source, destination in move(source, destination) }
            } header: {
                Text(rows.isEmpty ? "Nothing after this" : "Playing Next")
                    .font(.headline)
                    .foregroundStyle(.white)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 56)
    }

    private func toggle(_ symbol: String, _ label: String, _ on: Bool,
                        _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: symbol)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity, minHeight: 38)
                .foregroundStyle(on ? Color.black : Color.white)
                .background(.white.opacity(on ? 0.9 : 0.15), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func jump(_ row: Row) {
        switch row.source {
        case .user(let i):
            guard i < player.userQueue.count else { return }
            let song = player.userQueue.remove(at: i)
            player.playSong(song, fromQueue: player.queue, startIndex: player.queueIndex, source: .queue)
        case .auto(let i):
            guard i < player.queue.count else { return }
            player.playSong(row.song, fromQueue: player.queue, startIndex: i, source: .autoplay)
        }
    }

    private func delete(_ offsets: IndexSet) {
        let snapshot = rows
        for offset in offsets.sorted(by: >) where snapshot.indices.contains(offset) {
            switch snapshot[offset].source {
            case .user(let i):
                guard i < player.userQueue.count else { continue }
                player.userQueue.remove(at: i)
            case .auto(let i):
                player.removeFromQueue(at: i)
            }
        }
    }

    private func move(_ source: IndexSet, _ destination: Int) {
        let userCount = player.userQueue.count
        let start = player.queueIndex + 1
        if source.allSatisfy({ $0 < userCount }), destination <= userCount {
            player.userQueue.move(fromOffsets: source, toOffset: destination)
        } else if source.allSatisfy({ $0 >= userCount }), destination >= userCount {
            let adjustedSource = IndexSet(source.map { $0 - userCount + start })
            let adjustedDest = destination - userCount + start
            player.moveInQueue(from: adjustedSource, to: adjustedDest)
        }
    }
}

// MARK: - Lyrics page

struct AppyLyricsPage: View {
    @Environment(AudioPlayer.self) private var player
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var appSettings = AppSettings.shared
    /// Following the song, until the listener scrolls by hand.
    @State private var following = true
    /// The line being sung. Kept here so the page is only drawn again when it changes,
    /// not at every report of the position.
    @State private var now = -1

    private var timed: Bool {
        player.lyrics.contains { $0.time != nil }
    }

    var body: some View {
        Group {
            if player.isLoadingLyrics && player.lyrics.isEmpty {
                ProgressView().tint(.white).frame(maxHeight: .infinity)
            } else if player.lyricsAreInstrumental && !player.lyrics.isEmpty {
                ContentUnavailableView("Instrumental", systemImage: "waveform").frame(maxHeight: .infinity)
            } else if !player.lyrics.isEmpty {
                lyricsView
            } else {
                ContentUnavailableView("No lyrics found", systemImage: "quote.bubble").frame(maxHeight: .infinity)
            }
        }
        .onChange(of: player.currentSong?.id) { _, _ in
            following = true
            now = -1
        }
    }

    private var lyricsView: some View {
        ScrollViewReader { scroll in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 24) {
                    ForEach(Array(player.lyrics.enumerated()), id: \.element.id) { index, line in
                        let on = !timed || index == now
                        let away = timed ? index - now : 0
                        let words = on && timed && appSettings.betaKaraokeLyrics ? timedWords(for: index) : []
                        AppyLyricRow(text: line.text, on: on, away: away, timed: timed,
                                     blurred: following, words: words, lift: !still)
                            .id(line.id)
                            .onTapGesture {
                                if let time = line.time {
                                    player.seek(to: time)
                                    following = true
                                }
                            }
                    }
                    Text("Lyrics from \(player.lyricsSource.rawValue)")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.4))
                        .padding(.top, 10)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 60)
            }
            .accessibilityIdentifier("lyrics")
            .simultaneousGesture(DragGesture().onChanged { _ in
                if following { following = false }
            })
            .onChange(of: now, initial: true) { _, line in
                guard following, line >= 0, line < player.lyrics.count else { return }
                withAnimation(.spring(duration: 0.65, bounce: 0.08)) {
                    scroll.scrollTo(player.lyrics[line].id, anchor: UnitPoint(x: 0, y: 0.28))
                }
            }
            .task(id: following) {
                if !following {
                    try? await Task.sleep(for: .seconds(4))
                    if !Task.isCancelled { following = true }
                }
            }
        }
        .background {
            AppyLyricFollow(timed: timed, times: player.lyrics.map(\.time), now: $now)
        }
        .mask(LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .black, location: 0.08),
            .init(color: .black, location: 0.9),
            .init(color: .clear, location: 1)
        ], startPoint: .top, endPoint: .bottom))
    }

    /// The words of the line at `index` with their slice of its duration. Repeated lines
    /// ("… x4") cycle their timings per pass and are left to plain text here.
    private func timedWords(for index: Int) -> [AppyTimedWord] {
        guard let words = LyricWordTiming.timedWords(lines: player.lyrics, index: index),
              !words.isEmpty, !words.contains(where: { $0.cycle != nil }) else { return [] }
        let lineEnd = LyricWordTiming.lineEnd(lines: player.lyrics, index: index)
        return words.enumerated().map { i, word in
            let next = i + 1 < words.count ? words[i + 1].start : (lineEnd ?? word.start + 0.4)
            return AppyTimedWord(text: word.text, start: word.start, end: max(next, word.start + 0.08))
        }
    }

    /// Reads the position by itself, so nothing around it has to.
    private struct AppyLyricFollow: View {
        let timed: Bool
        let times: [TimeInterval?]
        @Binding var now: Int
        @Environment(AudioPlayer.self) private var player

        var body: some View {
            Color.clear
                .onChange(of: player.lyricsTime, initial: true) { _, at in follow(at) }
                .onChange(of: times) { _, _ in follow(player.lyricsTime) }
                .onChange(of: timed) { _, _ in follow(player.lyricsTime) }
        }

        /// Chooses the line being sung. Called with the current time whenever the lyrics
        /// themselves arrive too, so a paused song still finds its place as soon as they do.
        private func follow(_ at: TimeInterval) {
            let line = timed ? (times.lastIndex { ($0 ?? .infinity) <= at + 0.15 } ?? -1) : -1
            if line != now {
                withAnimation(.smooth(duration: 0.45)) { now = line }
            }
        }
    }
}

struct AppyTimedWord: Equatable {
    let text: String
    let start: Double
    let end: Double
}

/// One line of lyrics, dimmed and softened when it isn't the one being sung.
struct AppyLyricRow: View {
    let text: String
    let on: Bool
    /// Lines from the one being sung: 0 is that one.
    let away: Int
    let timed: Bool
    let blurred: Bool
    let words: [AppyTimedWord]
    let lift: Bool

    var body: some View {
        Group {
            if on, timed, !words.isEmpty {
                AppySung(words: words, lift: lift)
                    .font(.system(size: 30, weight: .bold))
            } else {
                Text(text.isEmpty ? " " : text)
                    .font(.system(size: timed ? 30 : 22, weight: .bold))
            }
        }
        .opacity(on ? 1 : 0.38)
        .blur(radius: timed && blurred && !on ? min(4, Double(abs(away)) * 0.8) : 0)
        .scaleEffect(on ? 1 : 0.96, anchor: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}

// MARK: - Sung words

struct AppySungWord: TextAttribute {
    let start: Double
    let end: Double
}

/// Lit from left to right as it is sung. The text is laid out once; only its light moves.
struct AppySung: View {
    let words: [AppyTimedWord]
    let lift: Bool
    @Environment(AudioPlayer.self) private var player
    @Environment(\.accessibilityReduceMotion) private var still
    /// The player reports its place a few times a second; between reports the clock
    /// carries on.
    @State private var anchor = (at: 0.0, date: Date.now)

    var body: some View {
        let text = words.reduce(Text("")) { partial, word in
            Text("\(partial)\(Text(word.text).customAttribute(AppySungWord(start: word.start, end: word.end)))")
        }
        TimelineView(.animation(paused: !player.isPlaying)) { time in
            let at = anchor.at + (player.isPlaying
                ? min(0.6, time.date.timeIntervalSince(anchor.date))
                : 0)
            text.textRenderer(AppySweep(at: at, lift: lift && !still))
        }
        .onChange(of: player.lyricsTime, initial: true) { _, at in
            anchor = (at, .now)
        }
    }
}

struct AppySweep: TextRenderer {
    let at: Double
    let lift: Bool
    var displayPadding: EdgeInsets { EdgeInsets(top: 4, leading: 2, bottom: 4, trailing: 2) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                guard let word = run[AppySungWord.self] else {
                    context.draw(run)
                    continue
                }
                let part = min(1, max(0, (at - word.start) / max(0.08, word.end - word.start)))
                var here = context
                // Rises as it is sung and stays up with the rest of the line.
                if lift {
                    let t = min(1, max(0, (at - word.start) / max(0.25, word.end - word.start)))
                    here.translateBy(x: 0, y: -2 * t * t * (3 - 2 * t))
                }
                if part >= 1 {
                    here.draw(run)
                    continue
                }
                var dim = here
                dim.opacity = 0.4
                dim.draw(run)
                guard part > 0 else { continue }
                let box = run.typographicBounds.rect.insetBy(dx: -1, dy: -4)
                let soft = min(14, box.width * 0.5)
                let edge = box.minX + (box.width + soft) * part
                here.clipToLayer { mask in
                    mask.fill(Path(box), with: .linearGradient(
                        Gradient(colors: [.white, .clear]),
                        startPoint: CGPoint(x: edge - soft, y: 0),
                        endPoint: CGPoint(x: edge, y: 0)))
                }
                here.draw(run)
            }
        }
    }
}

private extension Double {
    var clamped: Double { min(1, max(0, self)) }
}
