import SwiftUI

/// The phone on its side, in a car holder or on a desk: a large cover, the song and big
/// buttons to reach without looking, or the lyrics, big. A swipe anywhere changes song (#75).
///
/// The interface itself never rotates. The view turns its own content a quarter turn to
/// face the way the phone is held. Letting iOS rotate the window meant Now Playing was laid
/// out again in landscape under a cover sliding up from the bottom of a screen that was
/// turning at the same time, and closing it on its side left Now Playing squeezed into
/// landscape. Turned here, it comes and goes as a fade, and follows the phone from one side
/// to the other.
struct LandscapeClockView: View {
    /// Which side the phone lies on, to start with.
    let orientation: UIDeviceOrientation
    let lyricsMode: Bool
    /// Closes the view — without the slide a dismissal plays.
    let close: () -> Void

    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @State private var translator = LyricsTranslator.shared
    @State private var currentTime = Date()
    @State private var backgroundImage: UIImage?
    /// Quarter turns: +90° with the phone's top to the left, -90° with it to the right.
    @State private var angle: Double = 90
    @State private var showsLyrics = false
    /// The time large across the top, the cover and the song small at the foot (A), instead
    /// of the large cover and big buttons (B).
    @State private var bigClock = false
    @State private var isShown = false
    /// Set while a finger slides, so lifting it after a swipe isn't also read as a tap on
    /// the cover or the lyrics; cleared a moment after.
    @State private var swiping = false
    /// Set while a finger carries the song along the bar, so the swipe doesn't change song.
    @State private var scrubbing = false

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    /// The Dynamic Island's side needs more room than the other.
    private static let islandInset: CGFloat = 78
    private static let edgeInset: CGFloat = 44
    /// The island is on the left of the turned content with the phone's top to the left.
    private var leadingInset: CGFloat { angle > 0 ? Self.islandInset : Self.edgeInset }
    private var trailingInset: CGFloat { angle > 0 ? Self.edgeInset : Self.islandInset }
    private static let fade = Animation.easeOut(duration: 0.25)

    var body: some View {
        GeometryReader { geo in
            // The content laid out on its side: the screen's height across, its width down.
            let size = CGSize(width: geo.size.height, height: geo.size.width)
            ZStack {
                background
                    .frame(width: geo.size.width, height: geo.size.height)
                    // A double tap anywhere the content leaves empty closes it, as before.
                    .onTapGesture(count: 2) { leave() }
                content(size: size)
                    .frame(width: size.width, height: size.height)
                    .rotationEffect(.degrees(angle))
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
            // Read on the unturned screen: what the eye sees as a sideways swipe runs along
            // the screen's height, one way or the other depending on the side it lies on.
            .simultaneousGesture(
                DragGesture(minimumDistance: 15)
                    .onChanged { _ in swiping = true }
                    .onEnded { drag in
                        Task {
                            try? await Task.sleep(for: .milliseconds(350))
                            swiping = false
                        }
                        guard !scrubbing else { return }
                        let across = angle > 0 ? drag.translation.height : -drag.translation.height
                        let along = angle > 0 ? drag.translation.width : -drag.translation.width
                        guard abs(across) > 70, abs(across) > abs(along) * 1.5 else { return }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        if across < 0 { player.next() } else { player.previous() }
                    }
            )
        }
        .ignoresSafeArea()
        .environment(\.layoutDirection, .leftToRight)
        .opacity(isShown ? 1 : 0)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)   // nightstand clock: always dark
        .onReceive(timer) { currentTime = $0 }
        .onAppear {
            angle = Self.angle(for: orientation) ?? 90
            showsLyrics = lyricsMode && hasSyncedLyrics
            withAnimation(Self.fade) { isShown = true }
            keepAwake()
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            let now = UIDevice.current.orientation
            if now == .portrait {
                // Turning from one side to the other passes through upright: only a phone
                // still upright half a second later means it's over. Closing on the way
                // through also kept it shut on the new side.
                Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    if UIDevice.current.orientation == .portrait { leave() }
                }
            } else if let turned = Self.angle(for: now), turned != angle {
                withAnimation(.smooth(duration: 0.45)) { angle = turned }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in
            keepAwake()
        }
        .onChange(of: player.isPlaying) { _, _ in keepAwake() }
        .task(id: "\(player.currentSong?.coverArt ?? "")#\(ArtworkRetry.shared.generation)") { await loadBackground() }
    }

    private static func angle(for orientation: UIDeviceOrientation) -> Double? {
        switch orientation {
        case .landscapeLeft: return 90
        case .landscapeRight: return -90
        default: return nil
        }
    }

    private func leave() {
        withAnimation(Self.fade) { isShown = false }
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            close()
        }
    }

    /// Lit while the music plays, as in a car, or on a charger; paused on battery, it
    /// sleeps as it always does.
    private func keepAwake() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let state = UIDevice.current.batteryState
        UIApplication.shared.isIdleTimerDisabled = player.isPlaying || state == .charging || state == .full
    }

    // MARK: - Layout

    private var background: some View {
        Color.themeBg
            .overlay {
                if let img = backgroundImage {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .blur(radius: 100)
                        .scaleEffect(1.4)
                        .overlay(Color.themeBg.opacity(0.55))
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.6), value: backgroundImage)
            .clipped()
    }

    private func content(size: CGSize) -> some View {
        ZStack {
            if showsLyrics && hasSyncedLyrics {
                // A tap anywhere goes back to the clock.
                // Rebuilt for each song: lines of the last one, animating out, read past
                // the end of the next one's shorter list.
                lyricsPanel
                    .padding(.leading, leadingInset)
                    .padding(.trailing, trailingInset)
                    .transition(.opacity)
            } else {
                // A large cover to the left, the song, the time and big buttons to the right.
                carPanel(size: size)
                    .padding(.leading, leadingInset)
                    .padding(.trailing, trailingInset)
                    .transition(.opacity)
            }
        }
        .animation(Self.fade, value: showsLyrics)
    }

    /// One line at a time needs to know which line: lyrics without timing stay off.
    private var hasSyncedLyrics: Bool { player.lyrics.contains { $0.time != nil } }

    /// The song small at the top, the time to its right, the sung line big below and the
    /// next one quieter under it, the bar at the foot.
    private var lyricsPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let song = player.currentSong {
                HStack(spacing: 10) {
                    CoverArtAsyncImage(coverArt: song.coverArt, size: 38)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    VStack(alignment: .leading, spacing: 1) {
                        MarqueeText(text: song.displayTitle, font: .subheadline.weight(.semibold),
                                    color: .white, alignment: .leading)
                        MarqueeText(text: song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"),
                                    font: .caption, color: .white.opacity(0.65), alignment: .leading)
                    }
                    Spacer(minLength: 16)
                    clock(size: 28)
                }
            }
            // A tap on the lines goes back to the cover.
            LandscapeLyricLines()
                .id(player.currentSong?.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { if !swiping { showsLyrics = false } }
            progress
        }
        .padding(.vertical, 22)
    }

    private func clock(size: CGFloat) -> some View {
        Text(currentTime, format: .dateTime.hour().minute())
            .font(.system(size: size, weight: .regular))
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
    }

    /// One set of pieces in two arrangements: a tap on the time makes it grow across the top
    /// while the cover shrinks to the foot with the song beside it, and back.
    private func carPanel(size: CGSize) -> some View {
        let width = size.width - Self.islandInset - Self.edgeInset
        // Half the width at most: on the closed Duo, nearly square, a cover as tall as the
        // screen ran under the camera and squeezed the song into a narrow column.
        let art = min(size.height - 72, width / 2)
        let side = bigClock ? Self.smallArt : art
        let column = art + 28
        // As tall as the screen allows; "11:46 AM" is held by the width instead.
        let digits = CGFloat(currentTime.formatted(.dateTime.hour().minute()).count)
        let large = min(size.height * 0.42, width / (digits * 0.56))
        // The large time, the date under it and the small cover each need their own height.
        let height = bigClock ? max(art, large * 0.86 + 44 + Self.smallArt) : art
        return ZStack(alignment: .topLeading) {
            if let song = player.currentSong {
                // The cover opens the lyrics. A real button: a tap gesture on the cover
                // went unanswered inside the turned content.
                Button { if !swiping { showsLyrics = true } } label: {
                    CoverArtAsyncImage(coverArt: song.coverArt, size: art)
                        .clipShape(RoundedRectangle(cornerRadius: bigClock ? 10 * art / Self.smallArt : 12))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // Not `.disabled`: a plain button greys its label, here the cover itself.
                .allowsHitTesting(hasSyncedLyrics)
                .accessibilityHidden(!hasSyncedLyrics)
                .accessibilityLabel("Show Lyrics")
                .shadow(color: .black.opacity(0.45), radius: 20, y: 8)
                .scaleEffect(player.isPlaying || bigClock ? 1.0 : 0.95)
                .animation(.spring(response: 0.5, dampingFraction: 0.8), value: player.isPlaying)
                .scaleEffect(side / art, anchor: .bottomLeading)
                .frame(maxHeight: .infinity, alignment: .bottom)

                VStack(alignment: .leading, spacing: 0) {
                    MarqueeText(text: song.displayTitle, font: .title2.weight(.bold), color: .white, alignment: .leading)
                    MarqueeText(text: song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"),
                                font: .title3, color: .white.opacity(0.65), alignment: .leading)
                        .padding(.top, 2)
                    progress.padding(.top, bigClock ? 4 : 18)
                }
                .padding(.leading, bigClock ? side + 18 : column)
                .frame(maxHeight: .infinity, alignment: bigClock ? .bottom : .center)

                Text(currentTime, format: .dateTime.weekday(.wide).month().day())
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    // Beside the small time, it stops before the digits.
                    .frame(width: bigClock ? width / 1.35 : width - column - digits * 18 - 12, alignment: .leading)
                    .scaleEffect(bigClock ? 1.35 : 1, anchor: .topLeading)
                    .offset(x: bigClock ? 0 : column, y: bigClock ? large * 0.86 : 5)

                growingClock(large: large)

                transport
                    .padding(.leading, column)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .opacity(bigClock ? 0 : 1)
                    .allowsHitTesting(!bigClock)
                    .accessibilityHidden(bigClock)
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private static let smallArt: CGFloat = 92

    /// Drawn at its large size and scaled down in the corner, so it grows without its digits
    /// being laid out again on the way.
    private func growingClock(large: CGFloat) -> some View {
        Button {
            guard !swiping else { return }
            withAnimation(.smooth(duration: 0.5)) { bigClock.toggle() }
        } label: {
            clock(size: large)
                .fixedSize()
                // The line's empty top, so the digits themselves meet the cover's top edge.
                .padding(.top, -large * 0.24)
                // Small, it takes ten points more on each side: easier to hit in a car.
                .contentShape(Rectangle().inset(by: bigClock ? 0 : -large / 3))
        }
        .buttonStyle(.plain)
        .scaleEffect(bigClock ? 1 : 30 / large, anchor: bigClock ? .topLeading : .topTrailing)
        .frame(maxWidth: .infinity, alignment: bigClock ? .leading : .trailing)
    }

    /// Big enough to hit in a car holder without looking.
    private var transport: some View {
        let skips = AppSettings.shared.playerSkip && player.currentSong?.isStation != true
        return HStack {
            Spacer()
            Button { if skips { player.skip(by: -Double(AppSettings.shared.skipBack)) } else { player.previous() } } label: {
                Image(systemName: skips ? "gobackward.\(AppSettings.shared.skipBack)" : "backward.fill").font(.system(size: 30))
            }
            .accessibilityLabel(skips ? Text(verbatim: "− \(AppSettings.shared.skipBack) s") : Text("Previous"))
            Spacer()
            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 44))
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            Spacer()
            Button { if skips { player.skip(by: Double(AppSettings.shared.skipForward)) } else { player.next() } } label: {
                Image(systemName: skips ? "goforward.\(AppSettings.shared.skipForward)" : "forward.fill").font(.system(size: 30))
            }
            .accessibilityLabel(skips ? Text(verbatim: "+ \(AppSettings.shared.skipForward) s") : Text("Next"))
            Spacer()
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .frame(height: 56)
    }

    /// The same bar as Now Playing: a finger slid along it carries the song from where it is.
    private var progress: some View {
        PlayerProgressBar { place in
            if place != nil {
                scrubbing = true
            } else {
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    scrubbing = false
                }
            }
        }
    }

    /// The cover for the blurred background, from the artwork cache — so it's there offline
    /// too, which the direct download it used to make never was.
    private func loadBackground() async {
        guard let coverArt = player.currentSong?.coverArt else {
            backgroundImage = nil
            return
        }
        if let cached = ArtworkCache.shared.cachedImageAnySize(forCoverArt: coverArt) {
            backgroundImage = cached
            return
        }
        let image = await ArtworkCache.shared.backdropImage(coverArt: coverArt)
        if !Task.isCancelled { backgroundImage = image }
    }
}

// MARK: - Lyrics, on its side

/// The line sung in the middle, the one before and the one after smaller either side of it,
/// by Now Playing's rules: which line has the focus, one text size so a line never wraps
/// again as it arrives, the words lighting one by one, the blur, the translation.
private struct LandscapeLyricLines: View {
    @Environment(AudioPlayer.self) private var player
    @State private var translator = LyricsTranslator.shared
    @State private var appSettings = AppSettings.shared
    /// The Now Playing switch: off for those who sing along and want the next line sharp.
    @AppStorage("lyricsBlurNeighbours") private var blurNeighbours = true
    @AppStorage(LyricsSize.key) private var lyricsScale = LyricsSize.normal

    private static let motion = Animation.smooth(duration: 0.5)
    private static let edgeFade: CGFloat = 22

    var body: some View {
        let lines = player.lyrics
        let sung = LyricWordTiming.sungTogether(
            lines: lines, focus: LyricWordTiming.heldIndex(lines: lines, at: player.lyricsTime), at: player.lyricsTime)
        // Two either side, the outer ones unseen: a line comes into view and leaves it by
        // moving, never by being added or taken away.
        let shown = lines.indices.clamped(to: sung.lowerBound - 2 ..< sung.upperBound + 3)
        SungLineStack(sung: sung.lowerBound - shown.lowerBound ... sung.upperBound - shown.lowerBound) {
            ForEach(shown, id: \.self) { index in
                line(index, of: lines, distance: min(index - sung.lowerBound, 0) + max(index - sung.upperBound, 0))
                    .transition(.opacity)
            }
        }
        .animation(Self.motion, value: sung)
        .animation(Self.motion, value: translator.lines.count)
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .white], startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.edgeFade)
                Color.white
                LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.edgeFade)
            }
            .padding(.horizontal, -16)   // room for the blur
        }
    }

    private func line(_ index: Int, of lines: [LyricsLine], distance: Int) -> some View {
        let line = lines[index]
        let isSung = distance == 0
        // Has the focus but hasn't begun: the coming line in a break, or the first one.
        let isAnticipated = isSung && (line.time ?? 0) > player.lyricsTime
        return VStack(alignment: .leading, spacing: 6) {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isSung || !player.isPlaying)) { _ in
                LyricWordTiming.text(
                    line.text,
                    words: isSung && appSettings.betaKaraokeLyrics
                        ? LyricWordTiming.timedWords(lines: lines, index: index) : nil,
                    at: player.liveLyricsTime)
                    .font(.system(size: 42 * lyricsScale, weight: .bold))
                    .minimumScaleFactor(0.5)   // only a line taller than the screen shrinks
            }
            if appSettings.translateLyrics, let translation = translator.lines[line.text], !translation.isEmpty {
                Text(translation)
                    .font(.system(size: 22 * lyricsScale, weight: .semibold))
                    .opacity(0.6)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white.opacity(isSung ? (isAnticipated ? 0.45 : 1) : abs(distance) == 1 ? 0.28 : 0))
        .blur(radius: isSung || !blurNeighbours ? 0 : 5)
        // Smaller towards the sung line, so its neighbours stay close to it.
        .scaleEffect(isSung ? 1 : 0.72,
                     anchor: isSung ? .leading : distance < 0 ? .bottomLeading : .topLeading)
    }
}

/// Lines stacked with those being sung in the middle of the room there is; the others run
/// out from them either side.
private struct SungLineStack: Layout {
    /// The sung lines' places among the subviews.
    let sung: ClosedRange<Int>
    private let spacing: CGFloat = 14

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.indices.contains(sung.upperBound) else { return }
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(bounds.size)).height }
        let lit = heights[sung].reduce(-spacing) { $0 + $1 + spacing }
        var y = bounds.midY - lit / 2 - heights[..<sung.lowerBound].reduce(0) { $0 + $1 + spacing }
        for (line, height) in zip(subviews, heights) {
            line.place(at: CGPoint(x: bounds.minX, y: y),
                       proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height + spacing
        }
    }
}
