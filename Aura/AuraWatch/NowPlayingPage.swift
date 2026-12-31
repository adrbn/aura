import SwiftUI
import WatchKit

/// Aura's screen on the wrist, and the only one at the root: four pages side by side, each
/// with one job, so none is crowded. The song playing is the one it opens on; its switches
/// wait on its left, its lyrics and what comes next on its right.
///
/// The cover's blur stays behind all four. The library waits in the player's corner.
struct NowPlayingPage: View {
    enum Page: Hashable { case switches, player, lyrics, queue }

    @Environment(WatchModel.self) private var model
    @State private var page = Page.player

    var body: some View {
        Group {
            if let state = model.state, state.songId != nil {
                pages(state)
            } else {
                IdlePage()
            }
        }
        .screenBackdrop()
        .task(id: "\(model.state?.artworkId ?? "") \(model.isReachable)") {
            // The phone sends its own a moment after the song: only for when it doesn't come.
            try? await Task.sleep(for: .seconds(2))
            if model.artwork == nil, let id = model.state?.artworkId { await model.loadCover(id) }
        }
        .libraryCorner(page == .player || model.state?.songId == nil) { model.path.append(.library) }
        .navigationDestination(for: WatchRoute.self) { $0.page }
    }

    private func pages(_ state: WatchNowPlaying) -> some View {
        TabView(selection: $page) {
            SwitchesPage(state: state).fillsDisplay().tag(Page.switches)
            PlayerPage(state: state).fillsDisplay().tag(Page.player)
            LyricsMode(state: state, isCurrent: page == .lyrics).fillsDisplay().tag(Page.lyrics)
            UpNextPage { withAnimation { page = .player } }.fillsDisplay().tag(Page.queue)
        }
        .tabViewStyle(.page)
        .ignoresSafeArea()
        // The Crown sets the volume on the player, and walks the lines or the list elsewhere.
        .volumeCorner(page == .player, tint: model.accent, local: model.isLocal)
    }
}

private extension View {
    /// A page is offered less than the display on a small watch (184 of 224 points on the
    /// 44mm Series 6: the top bar's room, taken off the foot). It takes all of it.
    func fillsDisplay() -> some View {
        frame(width: WKInterfaceDevice.current().screenBounds.width,
              height: WKInterfaceDevice.current().screenBounds.height)
            .ignoresSafeArea()
    }
}

/// The song and its transport, nothing else. The cover opens large, under the Crown; the
/// title opens what the song leads to, where the music comes from first.
struct PlayerPage: View {
    let state: WatchNowPlaying
    @Environment(WatchModel.self) private var model
    @Environment(\.isLuminanceReduced) private var isDimmed

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Button { model.path.append(.cover) } label: {
                    // 70 points on a 46mm watch, less on the small ones: the title keeps its room.
                    Cover(side: min(70, WKInterfaceDevice.current().screenBounds.width * 0.34), radius: 11)
                }
                .buttonStyle(Pressable(scale: 0.96))
                .accessibilityLabel("Cover Art")
                Button(action: openSong) { SongTitle(state: state, direction: model.songDirection) }
                    .buttonStyle(Pressable(scale: 0.97))
            }
            .padding(.horizontal, 16)
            Transport(state: state)
                .padding(.horizontal, 18)
                .opacity(isDimmed ? 0.5 : 1)
        }
        // The clock's room, so the group stands in the middle of what's left.
        .padding(.top, 36)
    }

    /// An extract from the radar isn't a song of the library: it only leads back to its page.
    private func openSong() {
        if let song = state.song {
            model.path.append(.options(song))
        } else if let source = state.source {
            model.path.append(.item(source))
        }
    }
}

/// The player's switches, each named, on the page to its left.
struct SwitchesPage: View {
    let state: WatchNowPlaying
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(spacing: 9) {
            HStack(alignment: .top, spacing: 0) {
                RoundSwitch(symbol: state.isFavorite ? "heart.fill" : "heart", name: "Favourite",
                            color: state.isFavorite ? model.accent : .white,
                            isEnabled: state.canFavorite) { model.send(.favorite) }
                RoundSwitch(symbol: "shuffle", name: "Shuffle", isOn: state.shuffled == true,
                            isEnabled: state.hasModes) { model.send(.shuffle) }
                RoundSwitch(symbol: state.repeats == "one" ? "repeat.1" : "repeat", name: "Repeat",
                            isOn: state.hasModes && state.repeats != "off",
                            isEnabled: state.hasModes) { model.send(.nextRepeat) }
            }
            HStack(alignment: .top, spacing: 0) {
                RoundSwitch(symbol: "moon.fill", name: "Sleep Timer", isOn: state.sleeps,
                            isEnabled: state.hasModes) { model.path.append(.sleep) }
                RoundSwitch(symbol: "airplayaudio", name: "Play on") { model.path.append(.devices) }
                RoundSwitch(symbol: "ellipsis", name: "More", isEnabled: state.song != nil) {
                    if let song = state.song { model.path.append(.options(song)) }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 30)
    }
}

/// A round button and its name: filled white while it's on.
private struct RoundSwitch: View {
    let symbol: String
    let name: LocalizedStringKey
    var isOn = false
    var color: Color = .white
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        let side = min(52, WKInterfaceDevice.current().screenBounds.width * 0.25)
        Button {
            WKInterfaceDevice.current().play(.click)
            action()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(isOn ? .black : color)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: side, height: side)
                    .background(.white.opacity(isOn ? 1 : 0.14), in: .circle)
                Text(name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(Pressable(scale: 0.92))
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The song's cover.
private struct Cover: View {
    let side: CGFloat
    let radius: CGFloat
    @Environment(WatchModel.self) private var model
    @Environment(\.isLuminanceReduced) private var isDimmed

    var body: some View {
        ZStack {
            if let artwork = model.artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                Color.white.opacity(0.06)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        // Always On: a rich image is dimmed, as the system asks.
        .opacity(isDimmed ? 0.45 : 1)
        .animation(.easeInOut(duration: 0.5), value: model.state?.artworkId)
        .animation(.easeOut(duration: 0.3), value: model.artwork == nil)
    }
}

/// The cover, large, and the song under the Crown: each notch moves it five seconds, and the
/// player follows once the Crown rests.
struct CoverPage: View {
    @Environment(WatchModel.self) private var model
    @State private var crown = 0.0
    /// Where the Crown has taken the song, until the player goes there.
    @State private var aim: TimeInterval?

    private static let notch: TimeInterval = 5

    var body: some View {
        if let state = model.state {
            GeometryReader { proxy in
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let time = aim ?? state.elapsed(at: context.date)
                    VStack(spacing: 7) {
                        Cover(side: min(proxy.size.width * 0.63, proxy.size.height - 116), radius: 14)
                        ZStack {
                            if aim != nil {
                                Text(verbatim: clock(time))
                                    .font(.system(size: 19, weight: .semibold).monospacedDigit())
                            } else {
                                MarqueeText(text: state.title, font: .system(size: 15, weight: .semibold),
                                            color: .white, alignment: .center)
                            }
                        }
                        .frame(height: 22)
                        VStack(spacing: 3) {
                            Capsule()
                                .fill(.white.opacity(0.25))
                                .overlay(alignment: .leading) {
                                    GeometryReader { bar in
                                        Capsule().fill(.white)
                                            .frame(width: bar.size.width * min(1, time / max(state.duration, 1)))
                                    }
                                }
                                .frame(height: 4)
                            HStack {
                                Text(verbatim: clock(time))
                                Spacer()
                                Text(verbatim: clock(state.duration))
                            }
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.6))
                        }
                        .padding(.horizontal, 22)
                    }
                    .foregroundStyle(.white)
                    .padding(.bottom, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .onChange(of: Int(time), initial: true) { _, _ in
                        if aim == nil { crown = time / Self.notch }
                    }
                }
            }
            .ignoresSafeArea()
            .lyricCrown($crown, lines: Int(state.duration / Self.notch) + 1) { value in
                aim = min(value * Self.notch, max(state.duration - 1, 0))
            } idle: {
                guard let time = aim else { return }
                model.send(.seek(time))
                aim = nil
            }
            .onChange(of: state.songId) { _, _ in aim = nil }
            .screenBackdrop()
        }
    }

    private func clock(_ time: TimeInterval) -> String {
        Duration.seconds(time).formatted(.time(pattern: time >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

private struct SongTitle: View {
    let state: WatchNowPlaying
    let direction: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            MarqueeText(text: state.title, font: .system(size: 21, weight: .bold), color: .white, alignment: .leading)
            MarqueeText(text: state.artist, font: .system(size: 15), color: .white.opacity(0.75), alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .id(state.songId)
        .transition(.asymmetric(
            insertion: .offset(x: CGFloat(direction) * 60).combined(with: .opacity),
            removal: .opacity))
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: state.songId)
    }
}

private struct Transport: View {
    let state: WatchNowPlaying
    @Environment(WatchModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            skip("backward.fill", label: "Previous") { model.send(.previous) }
            Spacer(minLength: 0)
            PlayButton(state: state, side: 52)
            Spacer(minLength: 0)
            skip("forward.fill", label: "Next") { model.send(.next) }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func skip(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 22))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(Pressable(scale: 0.82))
        .accessibilityLabel(label)
    }
}

/// Play and pause, in glass, carrying the song's progress as a ring — the watch's own idiom
/// for it. The one a double tap presses: there is only ever one on screen.
private struct PlayButton: View {
    let state: WatchNowPlaying
    let side: CGFloat
    @Environment(WatchModel.self) private var model

    var body: some View {
        let glyph = side * 0.42
        Button { model.send(.playPause) } label: {
            ZStack {
                ProgressRing(state: state, lineWidth: side > 40 ? 3 : 2.5)
                Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: glyph))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: side, height: side)
            .watchGlass(in: .circle)
        }
        .buttonStyle(Pressable(scale: 0.9))
        .primaryAction()
        .sensoryFeedback(.selection, trigger: state.isPlaying)
        .accessibilityLabel(state.isPlaying ? "Pause" : "Play")
    }
}

/// How far into the song: a faint track and the elapsed part in white, as the phone's
/// progress bar is.
private struct ProgressRing: View {
    let state: WatchNowPlaying
    let lineWidth: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = state.elapsed(at: context.date)
            let fraction = state.duration > 0 ? min(1, elapsed / state.duration) : 0
            ZStack {
                Circle().stroke(.white.opacity(0.16), lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(.white, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: fraction)
            }
            .padding(lineWidth / 2)
        }
        .accessibilityHidden(true)
    }
}

/// Nothing playing: the phone's time-of-day glow, and one thing to do about it.
private struct IdlePage: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(spacing: 6) {
            Spacer(minLength: 0)
            // The phone's lockup, as its opening screen ends: the icon's glyph, then the name.
            HStack(spacing: 10) {
                WatchGlyph().fill(.white).frame(width: 27, height: 31)
                Text(verbatim: "Aura")
                    .font(.custom("VavinCondensed-Bold", size: 40))
                    .foregroundStyle(.white)
                    .fixedSize()
            }
            Text(model.isReachable || model.isAlone ? "Nothing playing" : "Open Aura on your iPhone")
                .font(.system(size: 15))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.7))
            Spacer(minLength: 10)
            if model.isReachable {
                Button { model.send(.playSomething) } label: {
                    Label("Play Something", systemImage: "play.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(model.accentInk)
                        .frame(maxWidth: .infinity)
                }
                .watchGlassButton(.prominent, tint: model.accent)
                .tint(model.accent)
                // Clear of the display's rounded foot.
                .padding(.bottom, 4)
            }
        }
        .padding(.horizontal, 14)
    }
}

/// Answers the press itself, before the tap lands: a quick give under the finger.
struct Pressable: ButtonStyle {
    var scale: CGFloat = 0.94

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.9), value: configuration.isPressed)
    }
}
