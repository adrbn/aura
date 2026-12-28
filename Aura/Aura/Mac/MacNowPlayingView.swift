import SwiftUI

/// The full-window Now Playing screen: artwork on the left, lyrics on the right.
///
/// The Mac's own answer to the phone's sheet. Where the phone has to swap the artwork *for*
/// the lyrics because there is only one column, a window has room for both at once — which
/// is the whole reason to want this on a desktop.
struct MacNowPlayingView: View {
    @State private var player = AudioPlayer.shared
    @State private var translator = LyricsTranslator.shared
    @State private var settings = AppSettings.shared
    @Environment(\.openSettings) private var openSettings
    let close: () -> Void

    var body: some View {
        ZStack {
            background
            // The cover grows with the window, as the lyrics do: fixed sizes left both small
            // in a full-screen window.
            GeometryReader { geo in
                let cover = min(geo.size.width * 0.36, geo.size.height * 0.52)
                // One margin on each side of the cover, and the words start that same margin
                // past it: the gap to the lyrics reads as the gap to the window's edge.
                let side = max(48, (geo.size.width * 0.45 - cover) / 2)
                HStack(spacing: 0) {
                    artworkPane(cover: cover, width: cover + side * 2)
                    lyricsPane
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            Button(action: close) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(.white.opacity(0.10)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Close (esc)")
            // Clear of the window's drag region. With the title bar hidden, the top ~28pt
            // still belongs to the window: it swallows mouse-down, which is why this button
            // did nothing while the escape shortcut worked perfectly.
            .padding(.top, 46)
            .padding(.trailing, 22)
            .keyboardShortcut(.escape, modifiers: [])
        }
        .ignoresSafeArea()
    }

    /// The artwork itself, blown up and blurred past recognition. It gives the screen the
    /// record's own colours without any palette extraction, and it changes with the song.
    private var background: some View {
        ZStack {
            Color.black
            // The player bar's size, so it is already loaded: blurred this far, a bigger one
            // looks the same and kept the screen on a placeholder while the server resized it.
            CoverArtImage(coverArt: player.currentSong?.coverArt, size: 60, cornerRadius: 0)
                .blur(radius: 6)
                .opacity(0.55)
                .scaleEffect(21)
            LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.75)],
                           startPoint: .top, endPoint: .bottom)
        }
        .clipped()
    }

    private func artworkPane(cover: CGFloat, width: CGFloat) -> some View {
        VStack(spacing: 26) {
            Spacer()
            CoverArtImage(coverArt: player.currentSong?.coverArt, size: cover, cornerRadius: 16)
                .shadow(color: .black.opacity(0.5), radius: 30, y: 14)
                // The player bar's song menu, sleep timer included.
                .overlay { MacRightClick { player.currentSong.map(MacCurrentSongMenu.make) } }
            VStack(spacing: 6) {
                Text(player.currentSong?.displayTitle ?? String(localized: "Nothing playing"))
                    .auraDisplay(cover > 460 ? 38 : 30)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Text(player.currentSong?.displayArtist?.displayCredit ?? "")
                    .font(.system(size: cover > 460 ? 17 : 14))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .frame(width: cover)
            .overlay { MacRightClick { player.currentSong.map(MacCurrentSongMenu.make) } }
            Spacer()
        }
        .frame(width: width)
        .frame(maxHeight: .infinity)
    }

    private var refetchButton: some View {
        Button { player.refetchLyrics() } label: {
            Label("Reload", systemImage: "arrow.clockwise")
                .font(.system(size: 11))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(.white.opacity(0.10)))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.6))
        .padding(24)
        .help("Fetch these lyrics again")
    }

    /// Shows or hides a translation under each line, as the phone's button does. Without a
    /// key it opens the settings where one is pasted.
    private var translateButton: some View {
        let on = settings.translateLyrics && !translator.needsKey
            && (translator.hasTranslation || translator.isWorking)
        return Button {
            guard !translator.needsKey else { openSettings(); return }
            settings.translateLyrics = !on
            settings.save()
            if !on { translator.translateMissing() }
        } label: {
            Image(systemName: "translate")
                .font(.system(size: 11))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(.white.opacity(on ? 0.22 : 0.10)))
                .symbolEffect(.pulse, isActive: on && translator.isWorking)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(on ? 0.9 : 0.6))
        .padding(24)
        .help(translator.failure ?? String(localized: on ? "Hide translation" : "Translate lyrics"))
    }

    private var lyricsPane: some View {
        Group {
            if player.isLoadingLyrics {
                MacLoadingState()
            } else if player.lyrics.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 26))
                        .foregroundStyle(.white.opacity(0.35))
                    Text(player.lyricsStatus.isEmpty ? String(localized: "No lyrics for this song") : player.lyricsStatus)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.55))
                    Button("Try again") { player.refetchLyrics() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.appAccent)
                        .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                MacLyricsSheet()
                    .frame(maxWidth: 860)
                    // The sheet pads its lines by 52 for the blur around them; taken back here,
                    // and 4 more for the side bearing of a big bold first letter, so the words
                    // start where the eye measures the gap from.
                    .padding(.leading, -56)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Matching is a guess when the server has no sheet of its own, and a
                    // guess needs a way out. Discards what was found and asks again.
                    .overlay(alignment: .bottomTrailing) {
                        HStack(spacing: 0) {
                            if translator.isAvailable { translateButton.padding(.trailing, -16) }
                            refetchButton
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Each sheet is looked at for its language, so the button is ready; a song is only
        // sent to Gemini when the button is clicked for it.
        .task(id: player.lyrics.map(\.text)) {
            await translator.show(songId: player.currentSong?.id,
                                  song: LyricsSong(title: player.currentSong?.title,
                                                   artist: player.currentSong?.artist),
                                  texts: player.lyrics.map(\.text))
        }
    }
}

/// The scrolling lyric sheet, with the word-by-word highlight.
///
/// Same model as the phone — the server's own word timings when it publishes them
/// (OpenSubsonic `songLyrics` v2), and `LyricWordTiming`'s interpolation when it doesn't —
/// but laid out for a wide pane rather than a phone's column.
struct MacLyricsSheet: View {
    @AppStorage("lyricsBlurNeighbours") private var blurNeighbours = true
    @AppStorage(LyricsSize.key) private var lyricsScale = LyricsSize.normal
    @State private var player = AudioPlayer.shared
    @State private var translator = LyricsTranslator.shared
    @State private var settings = AppSettings.shared
    @State private var currentIndex: Int?
    /// The current line and those sung over it.
    @State private var lit = 0...0
    /// Half the pane, so line one can sit in the middle like every other line.
    @State private var paneHeight: CGFloat = 600
    /// Set while the sheet is being scrolled by hand, and for a moment afterwards.
    @State private var browsing = false
    @State private var browsingTimeout: Task<Void, Never>?

    /// The sung line's size, with the pane's height: 48pt in a small window, up to 80.
    private var lineSize: CGFloat { min(80, max(48, paneHeight * 0.085)) * lyricsScale }

    private var synced: Bool { player.lyrics.contains { $0.time != nil } }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                // Not lazy: a lazy stack only estimates the heights of lines it hasn't drawn,
                // so scrollTo aimed at a guess and corrected itself mid-move, a visible hitch.
                VStack(alignment: .leading, spacing: 30) {
                    Spacer().frame(height: paneHeight * 0.42)
                    ForEach(Array(player.lyrics.enumerated()), id: \.element.id) { index, line in
                        // Only the line being sung redraws on the display link, and only
                        // while playback is moving. Every other line is paused, so it draws
                        // once and costs nothing.
                        // 120 a second for ProMotion screens, and still while scrolling by hand,
                        // so the scroll gets the frames.
                        TimelineView(.animation(minimumInterval: 1.0 / 120.0,
                                                paused: !lit.contains(index) || !player.isPlaying || browsing)) { _ in
                            lineView(line: line, index: index)
                        }
                        .id(index)
                    }
                    Spacer().frame(height: paneHeight * 0.55)
                }
                .padding(.horizontal, 52)
            }
            // Long eased dissolves at both ends, so the sheet thins out into the background
            // rather than being cut off by the edge of the pane.
            .mask(
                VStack(spacing: 0) {
                    LinearGradient(gradient: Self.edgeFade, startPoint: .top, endPoint: .bottom)
                        .frame(height: 110)
                    Color.white
                    LinearGradient(gradient: Self.edgeFade, startPoint: .bottom, endPoint: .top)
                        .frame(height: 110)
                }
            )
            // Scrolling by hand suspends the follow. Without this the next playback tick
            // would yank the sheet straight back to the sung line, making it impossible to
            // read ahead or look back.
            // While browsing, every line shows plainly, as on the iPhone; two seconds after
            // the scroll stops the sheet goes back to the sung line.
            .onScrollPhaseChange { _, phase in
                browsingTimeout?.cancel()
                if phase == .interacting || phase == .decelerating {
                    withAnimation(.easeOut(duration: 0.2)) { browsing = true }
                } else if phase == .idle, browsing {
                    browsingTimeout = Task {
                        try? await Task.sleep(for: .seconds(2))
                        guard !Task.isCancelled else { return }
                        withAnimation(Self.lineChange) {
                            browsing = false
                            if let currentIndex { proxy.scrollTo(currentIndex, anchor: .center) }
                        }
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                if height > 0 { paneHeight = height }
            }
            .onChange(of: player.currentTime) { _, _ in track(proxy: proxy) }
            .onChange(of: player.currentSong?.id) { _, _ in currentIndex = nil; lit = 0...0 }
            // A new song's words: the list keeps its offset, which is the end of the song before.
            .onChange(of: player.lyrics.first?.id) { _, _ in
                DispatchQueue.main.async {
                    guard currentIndex == nil, !browsing else { return }
                    proxy.scrollTo(0, anchor: .top)
                }
            }
            // Translations make every line taller, so the sung line slid down the pane until
            // the next line change scrolled again. Re-centre as soon as they show, hide or land.
            .onChange(of: settings.translateLyrics) { _, _ in recenter(proxy: proxy) }
            .onChange(of: translator.lines.count) { _, _ in recenter(proxy: proxy) }
        }
    }

    private func recenter(proxy: ScrollViewProxy) {
        // Next turn of the run loop: the taller lines have to be laid out before the
        // scroll can aim at the new centre.
        DispatchQueue.main.async {
            guard let currentIndex, !browsing else { return }
            withAnimation(Self.lineChange) { proxy.scrollTo(currentIndex, anchor: .center) }
        }
    }

    private func lineView(line: LyricsLine, index: Int) -> some View {
        // Before the song reaches its first line there is no current index. Measuring from
        // zero then made *every* line distance 0 — full white, unblurred, all at once — so
        // the sheet opened as a wall of text and only sorted itself out once singing began.
        // Measuring from the top instead shows the first line waiting, and nothing else.
        // Before the song reaches its first line there is no current index. The first line
        // is the one you are waiting on, so it takes the focus: full size, but unfilled,
        // because none of its words has been sung. Treating it as "not current" made it
        // small and solid white — the opposite of both.
        let distance = max(lit.lowerBound - index, index - lit.upperBound, 0)
        let isCurrent = distance == 0
        return VStack(alignment: .leading, spacing: 8) {
            text(for: line, isCurrent: isCurrent)
                .font(.system(size: lineSize, weight: .bold))
            if settings.translateLyrics, let translation = translator.lines[line.text], !translation.isEmpty {
                Text(translation)
                    .font(.system(size: lineSize * 0.6, weight: .semibold))
                    .opacity(0.6)
            }
        }
            .foregroundStyle(.white.opacity(synced && !browsing ? opacity(distance) : 0.8))
            .blur(radius: synced && !browsing && blurNeighbours ? blur(distance) : 0)
            // Flattened into one GPU layer before the scale, so the line change animates a
            // texture instead of laying out and blurring 80pt text again on every frame.
            .drawingGroup()
            // The sung line at full size and the rest at two thirds. A big delta on purpose:
            // it is what lets you find your place across a room without reading anything.
            .scaleEffect(isCurrent || !synced ? 1 : 0.66, anchor: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { if let time = line.time { player.seek(to: time) } }
            .animation(Self.lineChange, value: distance)
    }

    /// Sung words go solid, the rest stay dim but legible so the eye can read ahead. Drawn
    /// per frame by the `TimelineView` above, so the ramp is smooth rather than sampled at
    /// the playback tick.
    private func text(for line: LyricsLine, isCurrent: Bool) -> Text {
        guard isCurrent, synced,
              let words = karaokeWords(line: line),
              !words.isEmpty
        else { return Text(line.text) }
        let time = player.liveLyricsTime
        return words.reduce(Text("")) { partial, word in
            partial + Text(word.text)
                .foregroundColor(.white.opacity(LyricWordTiming.brightness(of: word, at: time)))
        }
    }

    private func karaokeWords(line: LyricsLine) -> [LyricWord]? {
        guard AppSettings.shared.betaKaraokeLyrics,
              let index = player.lyrics.firstIndex(where: { $0.id == line.id })
        else { return nil }
        return LyricWordTiming.timedWords(lines: player.lyrics, index: index)
    }

    private func opacity(_ distance: Int) -> Double {
        switch distance {
        // Waiting for its first word, a line that doesn't light word by word is dimmed whole.
        case 0: return currentIndex == nil && !settings.betaKaraokeLyrics ? 0.3 : 1
        case 1: return 0.28
        default: return 0
        }
    }

    private func blur(_ distance: Int) -> CGFloat {
        switch distance {
        // Before the first word is sung, the first line is out of focus too, as on the phone.
        case 0: return currentIndex == nil ? 3 : 0
        case 1: return 5
        // Anything further is drawn at zero opacity, and blurring an invisible view still
        // costs a full filter pass — on every line, on every change.
        default: return 0
        }
    }

    /// Follows the song, and scrolls only when the line actually changes — not on every
    /// playback tick, which would fight any manual scrolling continuously.
    private func track(proxy: ScrollViewProxy) {
        guard synced else { return }
        let time = player.lyricsTime
        let index = player.lyrics.lastIndex { ($0.time ?? .infinity) <= time }
        let together = LyricWordTiming.sungTogether(lines: player.lyrics, focus: index ?? 0, at: time)
        if together != lit { lit = together }
        guard index != currentIndex else { return }
        currentIndex = index
        guard let index, !browsing else { return }
        withAnimation(Self.lineChange) {
            proxy.scrollTo(index, anchor: .center)
        }
    }

    /// Shared by the scroll and by every line's own styling, so the sheet moves as one
    /// object. A spring rather than an ease: the distance travelled varies with how long the
    /// previous line was, and a fixed-duration ease has to cover a short hop and a long one
    /// in the same time, which is exactly when it reads as a jerk.
    private static let lineChange = Animation.spring(response: 0.42, dampingFraction: 0.92)

    private static let edgeFade = Gradient(stops: [
        .init(color: .clear, location: 0.00),
        .init(color: .white.opacity(0.06), location: 0.25),
        .init(color: .white.opacity(0.22), location: 0.50),
        .init(color: .white.opacity(0.55), location: 0.75),
        .init(color: .white, location: 1.00),
    ])
}
