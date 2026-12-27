import SwiftUI
import Speech
import NaturalLanguage
import AVFoundation

/// Puts a song's lyrics in time by hand, over the same blurred cover as Now Playing. A dot
/// marks the line the next tap places; tap Now as it starts. Lyrics already timed need only a
/// line or two — each tap moves its line alone, its verse, or every line after it up to the
/// next tap, so a pause the lyrics didn't know about is one tap after it — and tapping a line
/// plays from just before it. The steps move what's heard now by 0.05 s. What's saved stays on this device
/// and comes before every other source; on the server too, when set up.
struct LyricsSyncView: View {
    let song: Song
    @Environment(AudioPlayer.self) private var player
    @Environment(\.dismiss) private var dismiss

    /// The lines as they were when this opened, blank ones left out: they have no start to
    /// tap, and the lyrics view skips them anyway.
    private let lines: [LyricsLine]
    @State private var retiming: LyricsRetiming
    /// The line the next tap places; nil once the last one is.
    @State private var armed: Int?
    /// Lines in the order they were tapped, for Undo, each with the timing from before its tap.
    @State private var tapped: [(line: Int, before: LyricsRetiming)] = []
    /// What a tap moves, for lyrics already timed.
    @State private var reach = LyricsRetiming.Reach.rest
    @State private var backdrop: UIImage?
    @State private var tone = BackdropTone.plain
    @State private var isSaving = false
    @State private var failure: String?
    /// Saved here, but the server's copy failed: closing follows the alert.
    @State private var savedLocally = false
    @State private var confirmRestore = false
    /// The song being listened to, to place the lines by ear.
    @State private var listening = false
    /// The language's speech model on its way, the first time that language is listened to.
    @State private var modelDownload: Progress?
    /// What listening found, said once it has.
    @State private var earResult: LyricsAutoSync.Placement?
    /// Each line's words as listening heard them, seconds after the line starts.
    @State private var heardWords: [Int: [TimeInterval?]] = [:]
    @State private var heardPasses: [Int: [TimeInterval]] = [:]
    @State private var earFailure: String?
    /// The how-to card, shown the first time this screen opens.
    @AppStorage("lyricsSyncTutorialSeen") private var tutorialSeen = false

    private static let step: TimeInterval = 0.05

    /// Starts listening as it opens, for Now Playing's Sync Automatically.
    private let listensOnOpen: Bool

    init(song: Song, lines: [LyricsLine], listensOnOpen: Bool = false) {
        self.song = song
        self.listensOnOpen = listensOnOpen
        let kept = lines.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        self.lines = kept
        var retiming = LyricsRetiming(found: kept.map(\.time))
        retiming.keepsLinesAbove = LyricsOverrides.has(song.id)
        _retiming = State(initialValue: retiming)
    }

    private var accent: Color { AppSettings.shared.activeTheme.accentColor }

    var body: some View {
        let times = retiming.times
        let sung = times.lastIndex { ($0 ?? .infinity) <= player.lyricsTime }
        VStack(spacing: 0) {
            header
            lyrics(sung: sung)
            controls(focus: sung ?? armed ?? 0, times: times)
        }
        .background { background }
        .overlay {
            if !tutorialSeen && !listensOnOpen {
                tutorial.transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            armFirst()
            if listensOnOpen, !player.isUnavailable(song) { syncByEar() }
        }
        #if os(macOS)
        // Space taps Now here, not play and pause.
        .onAppear { MacSpaceKey.tapNow = tap }
        .onDisappear { MacSpaceKey.tapNow = nil }
        #endif
        .task(id: song.coverArt) { await loadBackdrop() }
        // Another song's lyrics would be timed against this one's.
        .onChange(of: player.currentSong?.id) { _, id in
            if id != song.id { dismiss() }
        }
        .alert(savedLocally ? savedHereOnly : "Not saved",
               isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) { if savedLocally { dismiss() } }
        } message: {
            Text(failure ?? "")
        }
        .alert("Couldn’t Sync Automatically",
               isPresented: Binding(get: { earFailure != nil }, set: { if !$0 { earFailure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(earFailure ?? "")
        }
        .confirmationDialog("Restore the original timing?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Restore Original Timing", role: .destructive) {
                player.restoreFoundLyrics(for: song)
                dismiss()
            }
        } message: {
            Text("Your timing for this song is deleted and the lyrics are looked up again.")
        }
    }

    #if os(iOS)
    private let savedHereOnly: LocalizedStringKey = "Saved on this iPhone only"
    #else
    private let savedHereOnly: LocalizedStringKey = "Saved on this Mac only"
    #endif

    // MARK: Tutorial

    private var tutorial: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                Text("How syncing works")
                    .font(.title3.weight(.bold))
                tutorialStep("hand.tap.fill", "Tap Now as each marked line starts.")
                tutorialStep("arrow.uturn.backward", "Tap a line to hear it again from just before it.")
                tutorialStep("arrow.down.to.line", "Lyrics already timed? Tap only where they drift, and choose what moves: the line, its verse or all after it.")
                tutorialStep("waveform", "Or let Sync Automatically listen for you.")
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { tutorialSeen = true }
                } label: {
                    Text("Continue")
                        .font(.headline)
                        .foregroundStyle(accent.onFill)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(accent, in: Capsule())
                }
                .buttonStyle(PressScale())
                .padding(.top, 4)
            }
            .foregroundStyle(.white)
            .padding(24)
            .frame(maxWidth: 420)
            .auraGlass(in: RoundedRectangle(cornerRadius: 28))
            .padding(.horizontal, 20)
        }
    }

    private func tutorialStep(_ icon: String, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(accent)
                .frame(width: 24)
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 36, height: 36)
                    .auraGlass(in: Circle())
            }
            .buttonStyle(.plain)
            #if os(macOS)
            .keyboardShortcut(.cancelAction)
            #endif
            .accessibilityLabel("Cancel")
            CoverArtImage(coverArt: song.coverArt, size: 44, cornerRadius: 6, fallbackCoverArt: song.albumId,
                          placeholderName: song.title, placeholderKind: .album)
            VStack(alignment: .leading, spacing: 2) {
                MarqueeText(text: song.displayTitle, font: .system(size: 16, weight: .semibold),
                            color: .white, alignment: .leading)
                MarqueeText(text: song.displayArtist?.displayCredit ?? "", font: .system(size: 14),
                            color: .white.opacity(0.6), alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if LyricsOverrides.has(song.id) {
                Button { confirmRestore = true } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 36, height: 36)
                        .auraGlass(in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Restore Original Timing")
            }
            Button(action: save) {
                Group {
                    if isSaving {
                        ProgressView().tint(.white)
                    } else {
                        Text("Save")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white.opacity(retiming.hasChanges ? 1 : 0.3))
                            // The song's name gives way, never the button's word ("Enregistrer").
                            .fixedSize()
                    }
                }
                .padding(.horizontal, 18)
                .frame(height: 36)
                // Lit in the accent once there's something to keep, so the way out is plain.
                .auraGlass(in: Capsule(), tint: retiming.hasChanges ? accent : nil)
                .animation(.easeOut(duration: 0.25), value: retiming.hasChanges)
            }
            .buttonStyle(.plain)
            .disabled(!retiming.hasChanges || isSaving)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    // MARK: Lyrics

    private func lyrics(sung: Int?) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        row(line, index: index, isSung: index == sung,
                            words: index == sung ? shownWords(of: index, times: retiming.times) : nil)
                            .id(index)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 40)
            }
            .scrollIndicators(.hidden)
            .mask {
                // Lines fade in and out at the edges, as on Now Playing.
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08),
                                       .init(color: .black, location: 0.92), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .onChange(of: armed, initial: true) { _, line in
                guard let line else { return }
                withAnimation(.easeOut(duration: 0.3)) { reader.scrollTo(line, anchor: .center) }
            }
            // While the song plays the line heard stays in view, as on Now Playing; paused,
            // the page is left where it was scrolled, to pick a line.
            .onChange(of: sung) { _, line in
                guard let line, player.isPlaying else { return }
                withAnimation(.easeOut(duration: 0.3)) { reader.scrollTo(line, anchor: .center) }
            }
        }
    }

    /// The line sung now in white, the rest dimmed. In the margin, a dot in the accent for
    /// the line the next tap places, a small one for each line tapped.
    /// The line sung now lights word by word when its words are timed.
    private func row(_ line: LyricsLine, index: Int, isSung: Bool, words: [LyricWord]?) -> some View {
        let isArmed = index == armed
        let isTapped = retiming.anchors[index] != nil
        let now = player.lyricsTime
        let text = words.map { words in
            words.reduce(Text("")) { Text("\($0)\(Text($1.text).foregroundStyle(.white.opacity($1.start <= now ? 1 : 0.45)))") }
        } ?? Text(line.text)
        return text
            .font(.system(size: 26, weight: .bold))
            .foregroundStyle(.white.opacity(isSung ? 1 : 0.35))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topLeading) {
                if isArmed || isTapped {
                    Circle()
                        .fill(isArmed ? accent : .white.opacity(0.4))
                        .frame(width: isArmed ? 8 : 5, height: isArmed ? 8 : 5)
                        .frame(width: 8, height: 8)
                        .offset(x: -17, y: 12)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { arm(index) }
            .animation(.easeOut(duration: 0.2), value: isArmed)
            .animation(.easeOut(duration: 0.2), value: isSung)
            .accessibilityAddTraits(isArmed ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: Controls

    /// Three rows and no more: the page is for the lyrics, and the controls once left room
    /// for two lines of them.
    private func controls(focus: Int, times: [TimeInterval?]) -> some View {
        VStack(spacing: 14) {
            if let earResult {
                resultNote(earResult)
            }
            adjustments(focus: focus, times: times)

            HStack(spacing: 14) {
                Button { player.seek(to: max(0, player.currentTime - 5)) } label: {
                    Image(systemName: "gobackward.5").font(.title3)
                }
                .accessibilityLabel("Back 5 seconds")
                BufferedProgressBar(progress: player.progress, buffer: player.bufferProgress, accentColor: .white,
                                    onSeek: { player.seek(to: $0 * player.duration) }, loading: player.isBuffering)
                    .frame(height: 32)
                Button { player.seek(to: min(player.duration, player.currentTime + 5)) } label: {
                    Image(systemName: "goforward.5").font(.title3)
                }
                .accessibilityLabel("Forward 5 seconds")
            }
            .foregroundStyle(.white)
            .buttonStyle(.plain)

            HStack(spacing: 12) {
                Button(action: undo) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 60, height: 60)
                        .auraGlass(in: Circle())
                }
                .buttonStyle(PressScale())
                .disabled(tapped.isEmpty)
                .opacity(tapped.isEmpty ? 0.35 : 1)
                #if os(macOS)
                .keyboardShortcut("z", modifiers: .command)
                #endif
                .accessibilityLabel("Undo")

                Button(action: tap) {
                    Label("Now", systemImage: "hand.tap.fill")
                        .font(.system(size: 19, weight: .bold))
                        // On the Mono accent's white, white text vanished.
                        .foregroundStyle(armed == nil ? Color.white.opacity(0.6) : accent.onFill)
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(accent.opacity(armed == nil ? 0.35 : 1), in: Capsule())
                        .shadow(color: accent.opacity(armed == nil ? 0 : 0.5), radius: 16, y: 4)
                }
                .buttonStyle(PressScale())
                .disabled(armed == nil)
                #if os(macOS)
                // Return as well as Space (MacSpaceKey.tapNow).
                .keyboardShortcut(.defaultAction)
                #endif
                .sensoryFeedback(.impact(weight: .light), trigger: tapped.count)
                .accessibilityHint("Places the marked line where the song is now")

                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 60, height: 60)
                        .auraGlass(in: Circle())
                }
                .buttonStyle(PressScale())
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    /// One row: listening for the lines, the steps and what a tap moves, or, with nothing
    /// timed yet, the button that does the work for you.
    @ViewBuilder
    private func adjustments(focus: Int, times: [TimeInterval?]) -> some View {
        Group {
            if listening {
                listeningNote
            } else if retiming.isTimed || !tapped.isEmpty {
                HStack(spacing: 8) {
                    if heardWords.isEmpty { autoSyncButton(iconOnly: true) }
                    nudger(focus: focus, times: times)
                    if retiming.isTimed { reachMenu }
                }
            } else if heardWords.isEmpty {
                autoSyncButton(iconOnly: false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: listening)
    }

    private var reachMenu: some View {
        Menu {
            Picker("What a tap moves", selection: $reach) {
                Text("This line").tag(LyricsRetiming.Reach.line)
                Text("This verse").tag(LyricsRetiming.Reach.verse)
                Text("All after").tag(LyricsRetiming.Reach.rest)
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 5) {
                Text(reach == .line ? "This line" : reach == .verse ? "This verse" : "All after")
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .bold))
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .auraGlass(in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("What a tap moves")
    }

    /// How far the line heard now has moved, with steps of 0.05 s either way — for its
    /// section, or every line before any tap.
    private func nudger(focus: Int, times: [TimeInterval?]) -> some View {
        let moved: TimeInterval = if times.indices.contains(focus), let now = times[focus], let was = lines[focus].time {
            now - was
        } else {
            retiming.offset
        }
        return HStack(spacing: 0) {
            stepButton("chevron.left", by: -Self.step, label: "Earlier")
            Text(verbatim: moved.formatted(.number.precision(.fractionLength(2)).sign(strategy: .always())) + " s")
                .font(.system(size: 15, weight: .bold).monospacedDigit())
                .foregroundStyle(moved == 0 ? .white.opacity(0.6) : .white)
                .fixedSize()
                .contentTransition(.numericText())
            stepButton("chevron.right", by: Self.step, label: "Later")
        }
        .frame(height: 44)
        .auraGlass(in: Capsule())
    }

    private func stepButton(_ symbol: String, by step: TimeInterval, label: LocalizedStringKey) -> some View {
        Button {
            let focus = retiming.times.lastIndex { ($0 ?? .infinity) <= player.lyricsTime } ?? armed ?? 0
            retiming.nudge(by: step, at: focus)
            #if os(iOS)
            UISelectionFeedbackGenerator().selectionChanged()
            #endif
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .heavy))
                .foregroundStyle(.white.opacity(0.85))
                .frame(minWidth: 38, maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }

    private var listeningNote: some View {
        Label {
            if let modelDownload {
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    Text(verbatim: String(localized: "Downloading…") + " "
                         + modelDownload.fractionCompleted.formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit()
                }
            } else {
                Text("Listening to the song…")
            }
        } icon: {
            Image(systemName: "waveform")
                .symbolEffect(.variableColor.iterative, options: .repeating)
        }
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(accent.onFill)
        .frame(maxWidth: .infinity, minHeight: 44)
        .auraGlass(in: Capsule(), tint: accent.opacity(0.5))
    }

    /// What listening placed, long enough to read, then the lyrics get the room back.
    private func resultNote(_ placement: LyricsAutoSync.Placement) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(accent)
            Text(summary(of: placement))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(.white.opacity(0.85))
        .padding(14)
        .auraGlass(in: RoundedRectangle(cornerRadius: 20))
        .transition(.opacity)
        .task {
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { earResult = nil }
        }
    }

    /// Offline with the song not on the device it's greyed, and a tap says why.
    private func autoSyncButton(iconOnly: Bool) -> some View {
        let unavailable = player.isUnavailable(song)
        return Button {
            if unavailable {
                earFailure = LyricsAutoSync.Failure.noAudio.localizedDescription
            } else {
                syncByEar()
            }
        } label: {
            Group {
                if iconOnly {
                    Image(systemName: "waveform").frame(width: 44, height: 44)
                } else {
                    Label("Sync Automatically", systemImage: "waveform")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(accent.onFill)
            .auraGlass(in: Capsule(), tint: accent.opacity(0.7), interactive: true)
        }
        .buttonStyle(PressScale())
        .opacity(unavailable ? 0.4 : 1)
        .accessibilityLabel("Sync Automatically")
        #if os(iOS)
        .accessibilityHint("Listens to the song on this iPhone and places each line where it is sung")
        #else
        .accessibilityHint("Listens to the song on this Mac and places each line where it is sung")
        #endif
    }

    // MARK: Actions

    /// Places every line it can make out: Undo takes it all back, the steps move them, and
    /// nothing is kept until Save.
    private func syncByEar() {
        listening = true
        Task {
            defer { listening = false; modelDownload = nil }
            do {
                let placement = try await LyricsAutoSync.placement(for: song, lines: lines) { modelDownload = $0 }
                guard player.currentSong?.id == song.id else { return }
                tapped = [(placement.anchors.keys.min() ?? 0, retiming)]
                retiming.anchors = placement.anchors
                retiming.offset = 0
                heardWords = placement.words
                heardPasses = placement.passes
                armed = nil
                earResult = placement
                #if os(iOS)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                #endif
            } catch {
                AppLogger.shared.log("🎵 Auto sync failed: \(error)")
                // The speech model's own errors run to a file path and a stack trace: the
                // full text goes to the log, the alert gets one readable line.
                let text = error.localizedDescription
                earFailure = text.contains("No space left")
                    ? String(localized: "Not enough free storage")
                    : String(text.split(separator: "\n").first ?? "")
            }
        }
    }


    /// What listening changed, in a sentence: a shift, or nothing to shift.
    private func summary(of placement: LyricsAutoSync.Placement) -> String {
        let (heard, total) = (placement.heard, lines.count)
        guard let shift = placement.shift else {
            return String(localized: "Placed \(heard) of \(total) lines by ear, word by word. Play it through, then Save.")
        }
        if placement.anchors.count > 1 {
            return String(localized: "Heard \(heard) of \(total) lines. Different parts were off by different amounts: each is back in time, word by word.")
        }
        if abs(shift) < 0.15 {
            return String(localized: "Heard \(heard) of \(total) lines: they were already in time. Their words are timed now.")
        }
        let seconds = abs(shift).formatted(.number.precision(.fractionLength(1)))
        return shift < 0
            ? String(localized: "Heard \(heard) of \(total) lines. They now come \(seconds) s earlier, word by word.")
            : String(localized: "Heard \(heard) of \(total) lines. They now come \(seconds) s later, word by word.")
    }

    /// The line coming next in the song, or the first when the lyrics have no timing.
    private func armFirst() {
        guard armed == nil, tapped.isEmpty else { return }
        armed = lines.isEmpty ? nil
            : retiming.times.firstIndex { ($0 ?? -.infinity) > player.lyricsTime } ?? 0
    }

    /// Marks the line for the next tap, and plays from a little before where it's expected.
    private func arm(_ index: Int) {
        armed = index
        #if os(iOS)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
        guard let time = retiming.times[index] else { return }
        player.seek(to: max(0, time - AppSettings.shared.lyricsOffset - 3))
        if !player.isPlaying { player.play() }
    }

    private func tap() {
        guard let line = armed else { return }
        tapped.append((line, retiming))
        retiming.place(line, at: player.liveLyricsTime, moving: reach)
        armed = line + 1 < lines.count ? line + 1 : nil
    }

    /// Takes the last tap back, and the song to a little before it, to tap it again.
    private func undo() {
        guard let (line, before) = tapped.popLast() else { return }
        let mark = retiming.anchors[line] ?? 0
        retiming = before
        // Back to before the listening: what it heard goes with it.
        if tapped.isEmpty { (heardWords, heardPasses, earResult) = ([:], [:], nil) }
        armed = line
        player.seek(to: max(0, mark - AppSettings.shared.lyricsOffset - 3))
        if !player.isPlaying { player.play() }
    }

    /// Every line where it now starts, its words along with it.
    private var timedLines: [LyricsOverrides.Line] {
        zip(lines.indices, retiming.savedTimes).map { index, time in
            LyricsOverrides.Line(time: time, text: lines[index].text, words: words(of: index, at: time))
        }
    }

    /// The words lit on screen: timed ones, else spread over the line as Now Playing does, so
    /// the preview shows the same word-by-word light. Only timed ones are ever saved.
    private func shownWords(of index: Int, times: [TimeInterval?]) -> [LyricWord]? {
        if let time = times[index], let timed = words(of: index, at: time) { return timed }
        guard AppSettings.shared.betaKaraokeLyrics else { return nil }
        let placed = lines.indices.map { LyricsLine(time: times[$0], text: lines[$0].text) }
        return LyricWordTiming.timedWords(lines: placed, index: index)
    }

    /// A line's words where they now fall: as heard, or as the lyrics had them, moved with it.
    /// A word not made out takes its share of the time between the ones heard around it.
    private func words(of index: Int, at time: TimeInterval) -> [LyricWord]? {
        let line = lines[index]
        if let heard = heardWords[index] {
            let pieces = line.text.split(separator: " ", omittingEmptySubsequences: false)
            let next = retiming.times.dropFirst(index + 1).lazy.compactMap { $0 }.first
            let times = LyricsAutoSync.filled(heard, lengths: LyricsAutoSync.words(in: line.text).map(\.count),
                                              until: next.map { $0 - time })
            var (word, last): (Int, TimeInterval) = (0, 0)
            return pieces.enumerated().map { id, piece in
                if !LyricsAutoSync.words(in: String(piece)).isEmpty {
                    if word < times.count { last = times[word] }
                    word += 1
                }
                return LyricWord(id: id, text: id == pieces.count - 1 ? String(piece) : piece + " ", start: time + last)
            } + (heardPasses[index] ?? []).enumerated().map { n, offset in
                // A later pass of a "x4" line, as heard: a word with no text, kept in the file.
                LyricWord(id: pieces.count + n, text: "", start: time + offset)
            }
        }
        guard let was = line.time, let words = line.words else { return nil }
        return words.map { LyricWord(id: $0.id, text: $0.text, start: $0.start + time - was) }
    }

    private func save() {
        let timed = timedLines
        do {
            try player.saveTimedLyrics(timed, for: song)
        } catch {
            AppLogger.shared.log("🎵 Lyrics timing not saved: \(error.localizedDescription)")
            failure = error.localizedDescription
            return
        }
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
        guard LyricsOnServer.isEnabled else { return dismiss() }
        // No server to write to: kept here, and written when it's back.
        guard ServerManager.shared.isConnected, !AppSettings.shared.offlineMode else {
            LyricsOnServer.saveLater(song)
            return dismiss()
        }
        isSaving = true
        Task {
            do {
                try await LyricsOnServer.save(LyricsOverrides.lrc(timed), for: song)
                dismiss()
            } catch LyricsOnServer.Failure.unreachable {
                // The server went away while saving: the same as saving offline.
                LyricsOnServer.saveLater(song)
                dismiss()
            } catch {
                AppLogger.shared.log("🎵 Server lyrics timing not written: \(error.localizedDescription)")
                isSaving = false
                savedLocally = true
                failure = error.localizedDescription
            }
        }
    }

    // MARK: Backdrop

    /// Now Playing's backdrop: the cover blurred, deepened as much as white text needs.
    private var background: some View {
        Color.black
            .overlay {
                if let backdrop {
                    Image(uiImage: backdrop)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .blur(radius: 130)
                        .scaleEffect(1.5)
                        .saturation(tone.saturation)
                        .overlay(Color.black.opacity(tone.veil))
                    if let vibrant = tone.vibrant {
                        vibrant.opacity(0.4).blendMode(.screen)
                    }
                }
            }
            .drawingGroup()
            .ignoresSafeArea()
    }

    /// The cover Now Playing blurs, from the cache it already filled.
    private func loadBackdrop() async {
        guard let coverArt = song.coverArt else { return }
        let cached = ArtworkCache.shared.image(for: "\(coverArt)_bg")
            ?? ArtworkCache.shared.cachedImageAnySize(forCoverArt: coverArt)
        let fetched: UIImage? = cached == nil
            ? await ArtworkCache.shared.fetchImage(coverArt: coverArt, requestSize: ArtworkCache.thumbSize,
                                                   key: "\(coverArt)_\(ArtworkCache.thumbSize)")
            : nil
        guard let image = cached ?? fetched else { return }
        #if os(iOS)
        let found = await Task.detached(priority: .userInitiated) { NowPlayingView.analyseBackdrop(image) }.value
        backdrop = image
        tone = found
        #else
        backdrop = image
        #endif
    }
}

#if os(macOS)
/// The phone's Now Playing measures each cover; the Mac has no such screen, and keeps the
/// veil every mid-toned cover gets.
private struct BackdropTone {
    static let plain = BackdropTone()
    let veil = 0.22
    let vibrant: Color? = nil
    let saturation = 1.0
}

// ponytail: SkeletonView (the phone's shimmer) leans on UIKit's greys and isn't in the Mac
// target, so the progress bar's loading pulse is a plain dimming here; drop this if it joins.
extension View {
    func shimmering() -> some View { opacity(0.6) }
}
#endif

/// A press that answers at once: the button gives a little under the finger.
private struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Placing the lines by ear

/// Times a song's lyrics from the song itself: the singing is transcribed on the device,
/// each word with the moment it is heard, and the lines are found in what was heard. A line
/// found becomes a tap, as if made by hand at that moment — every line between two moves
/// with the one above it, so a version that drifts is followed, not just shifted.
enum LyricsAutoSync {
    enum Failure: LocalizedError {
        case language, noAudio, tooFew, unavailable

        var errorDescription: String? {
            switch self {
            case .unavailable: String(localized: "Listening to a song needs iOS 26 or later.")
            case .language: String(localized: "Aura can’t listen to songs in this language yet.")
            case .noAudio: AppSettings.shared.offlineMode || !ServerManager.shared.hasNetwork
                ? String(localized: "Offline, only a downloaded song can be listened to. Download it, or sync once you’re back online.")
                : String(localized: "The song couldn’t be read from your server.")
            case .tooFew: String(localized: "Apple’s speech recognition made out too little of the singing in this song: it hears speech better than singing, and some languages only get its older model. Time the lines by hand instead.")
            }
        }
    }

    /// A word as heard, and when.
    struct Heard { let word: String; let time: TimeInterval }

    /// What listening made of the lyrics.
    struct Placement {
        /// Taps, by line, in the audio's time.
        let anchors: [Int: TimeInterval]
        /// Each line heard's words, in seconds after the line starts; nil for a word not made out.
        let words: [Int: [TimeInterval?]]
        /// How many lines were heard.
        let heard: Int
        /// How far timed lyrics were off, at the top; nil when they had no timing.
        let shift: TimeInterval?
        /// For a "x4" line, where its later passes were heard, in seconds after its start.
        var passes: [Int: [TimeInterval]] = [:]
    }

    /// Where the lines start in the audio, and their words.
    /// `downloading` gets the language model's progress while iOS fetches it, then nil.
    static func placement(for song: Song, lines: [LyricsLine],
                          downloading: @escaping @MainActor (Progress?) -> Void) async throws -> Placement {
        guard #available(iOS 26.0, macOS 26.0, *) else { throw Failure.unavailable }
        let words = lines.map { Self.words(in: $0.text) }
        guard let locale = await locale(of: lines) else { throw Failure.language }
        guard let server = ServerManager.shared.currentServer,
              let url = await AudioCacheManager.shared.localCopy(
                  of: song, server: server, bitRate: AppSettings.shared.effectiveStreamingQuality.bitRate)
        else { throw Failure.noAudio }
        defer { if url.path.hasPrefix(FileManager.default.temporaryDirectory.path) { try? FileManager.default.removeItem(at: url) } }
        let hints = Array(Set(words.flatMap { $0 }))
        let heard: [Heard]
        do {
            heard = try await transcribe(url, locale: locale, hints: hints, downloading: downloading)
        } catch where SFSpeechRecognizer.authorizationStatus() == .notDetermined {
            // Asked only if the transcriber turns out to need it, then tried once more.
            AppLogger.shared.log("🎵 Auto sync asks for speech recognition after: \(error)")
            let granted = await withCheckedContinuation { done in
                SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
            }
            guard granted else { throw error }
            heard = try await transcribe(url, locale: locale, hints: hints, downloading: downloading)
        }
        AppLogger.shared.log("🎵 Auto sync heard \(heard.count) words of \(song.title) in \(locale.identifier): \(heard.prefix(40).map(\.word).joined(separator: " "))")
        // Everything in the song's own time, the lyrics offset taken out and put back after.
        let offset = AppSettings.shared.lyricsOffset
        let times = lines.map { $0.time.map { $0 - offset } }
        // Lyrics already timed are put right part by part first: each line is then looked for
        // where it should be, and more of their words are made out.
        let timed = times.compactMap { $0 }
        var right = LyricsRetiming(found: times)
        if timed.count == times.count { right.anchors = parts(words, found: timed, in: heard) }
        let found = place(words, found: right.times, in: heard)
        let worded = words.filter { $0.count >= 2 }.count
        guard found.count >= 3, Double(found.count) >= Double(worded) * 0.15 else { throw Failure.tooFew }
        let starts = found.mapValues(\.time)
        let wordTimes = found.mapValues(\.words)
        let passes = repeats(lines, starts: starts, found: right.times, in: heard)
        guard right.isTimed, let top = timed.first else {
            return Placement(anchors: starts.mapValues { $0 + offset }, words: wordTimes, heard: found.count,
                             shift: nil, passes: passes)
        }
        // The first line can be off on its own: moved alone, the second holds the rest.
        if let first = starts[0], let was = right.times[0], abs(first - was) > 1.5 {
            right.place(0, at: first, moving: .line)
        }
        // Too little agreed on to move anything: left as they were.
        if right.anchors.isEmpty { right.anchors[0] = top }
        return Placement(anchors: right.anchors.mapValues { $0 + offset }, words: wordTimes,
                         heard: found.count, shift: right.anchors[0].map { $0 - top }, passes: passes)
    }

    /// Where a "x4" line's phrase is heard again before the next line: each later pass's
    /// start, after the line's own, at most one fewer than the marker says.
    static func repeats(_ lines: [LyricsLine], starts: [Int: TimeInterval], found: [TimeInterval?],
                        in heard: [Heard]) -> [Int: [TimeInterval]] {
        var passes: [Int: [TimeInterval]] = [:]
        for (index, start) in starts {
            guard let marked = LyricWordTiming.repeated(lines[index].text) else { continue }
            let phrase = words(in: marked.phrase)
            guard phrase.count >= 2 else { continue }
            // The next line as heard, else as the lyrics time it, moved as this one was.
            let shift = found[index].map { start - $0 } ?? 0
            let end = starts.filter { $0.key > index }.min { $0.key < $1.key }?.value
                ?? found.dropFirst(index + 1).lazy.compactMap { $0 }.first.map { $0 + shift }
                ?? start + 90
            let needed = min(3, phrase.count)
            var at: [TimeInterval] = []
            var last = start
            for (i, word) in heard.enumerated() where word.time > last + 2 && word.time < end - 0.5 {
                guard at.count < marked.passes - 1, same(word.word, phrase[0]),
                      matched(Array(phrase.prefix(6)), from: i, in: heard) >= needed else { continue }
                at.append(word.time - start)
                last = word.time
            }
            if !at.isEmpty { passes[index] = at }
        }
        return passes
    }

    /// Timed lyrics are right, or off by one shift, or by a different one in each part of the
    /// song: a verse late, the next on time. Finds the parts and what each is off by — for every
    /// line the shift the words heard agree on, changing from one line to the next only where
    /// enough of what follows asks for it — and gives a tap at the top of each. The
    /// transcriber's own wobble, a few tenths of a second, moves nothing.
    static func parts(_ lines: [[String]], found: [TimeInterval], in heard: [Heard]) -> [Int: TimeInterval] {
        guard !found.isEmpty else { return [:] }
        let candidates = candidates(lines, in: heard)
        let (step, reach, width, change, wobble) = (0.1, 30.0, 0.7, 15.0, 0.2)
        let states = Int(2 * reach / step) + 1
        func shift(_ state: Int) -> TimeInterval { Double(state) * step - reach }

        // The best run of shifts, line after line: what each is worth, less what changes cost.
        var gains = [[Double]](repeating: [Double](repeating: 0, count: states), count: found.count)
        for heard in candidates {
            let off = heard.time - found[heard.line]
            guard abs(off) < reach - width else { continue }
            for state in Int((off - width + reach) / step)...Int((off + width + reach) / step) + 1 {
                gains[heard.line][state] = max(gains[heard.line][state],
                                               Double(heard.score) * (1 - abs(shift(state) - off) / width))
            }
        }
        var worth = gains[0]
        var cameFrom = [[Int]](repeating: Array(0..<states), count: found.count)
        for line in found.indices.dropFirst() {
            let top = worth.indices.max { worth[$0] < worth[$1] }!
            let changed = worth[top] - change
            for state in 0..<states {
                if changed > worth[state] { worth[state] = changed; cameFrom[line][state] = top }
                worth[state] += gains[line][state]
            }
        }
        var path = [worth.indices.max { worth[$0] < worth[$1] }!]
        for line in found.indices.dropFirst().reversed() { path.append(cameFrom[line][path.last!]) }
        path.reverse()

        // Each part off by the middle of what its own lines are; three heard at least.
        var parts: [(shift: TimeInterval, first: Int, last: Int)] = []
        for run in runs(of: path) {
            let near = shift(path[run.lowerBound])
            var offs: [(line: Int, off: TimeInterval)] = []
            for line in run {
                let all: [TimeInterval] = candidates.filter { $0.line == line }.map { $0.time - found[line] }
                let closest = all.min { abs($0 - near) < abs($1 - near) }
                if let closest, abs(closest - near) < width { offs.append((line, closest)) }
            }
            guard offs.count >= 3 else { continue }
            let middle = offs.map(\.off).sorted()[offs.count / 2]
            let moved = abs(middle) < wobble ? 0 : middle
            if let last = parts.last, abs(last.shift - moved) < wobble {
                parts[parts.count - 1].last = offs.last!.line
            } else {
                parts.append((moved, offs.first!.line, offs.last!.line))
            }
        }
        guard let top = parts.first else { return [:] }
        var anchors = [0: max(0, found[0] + top.shift)]
        for (before, after) in zip(parts, parts.dropFirst()) {
            // Between two parts, the change falls in the longest pause.
            let line = (before.last + 1...after.first).max { found[$0] - found[$0 - 1] < found[$1] - found[$1 - 1] }!
            anchors[line] = max(0, found[line] + after.shift)
        }
        return anchors
    }

    /// The stretches of lines where `path` stays the same.
    private static func runs(of path: [Int]) -> [Range<Int>] {
        var runs: [Range<Int>] = []
        for line in path.indices {
            if let last = runs.last, path[last.lowerBound] == path[line] {
                runs[runs.count - 1] = last.lowerBound..<line + 1
            } else {
                runs.append(line..<line + 1)
            }
        }
        return runs
    }

    /// The lyrics' language, or nil when it can't be told. With its main region ("en" becomes
    /// en-Latn-US): for a bare language iOS answers a region at random, each a model of its own.
    private static func locale(of lines: [LyricsLine]) async -> Locale? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(lines.map(\.text).joined(separator: "\n"))
        guard let language = recognizer.dominantLanguage, language != .undetermined else { return nil }
        return Locale(identifier: Locale.Language(identifier: language.rawValue).maximalIdentifier)
    }

    /// The newer transcriber first; for a language whose model it lacks or can't fetch
    /// (Russian, among others), the dictation one, which knows many more.
    @available(iOS 26.0, macOS 26.0, *)
    private static func transcribe(_ url: URL, locale language: Locale, hints: [String],
                                   downloading: @escaping @MainActor (Progress?) -> Void) async throws -> [Heard] {
        if let locale = await SpeechTranscriber.supportedLocale(equivalentTo: language) {
            await makeRoom(for: locale)
            let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [],
                                                attributeOptions: [.audioTimeRange])
            do {
                return try await analyze(url, with: transcriber, hints: hints, downloading: downloading) {
                    try await collect(transcriber.results.map(\.text))
                }
            } catch {
                AppLogger.shared.log("🎵 Auto sync falls back to dictation after: \(error)")
            }
        }
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: language) else {
            throw Failure.language
        }
        await makeRoom(for: locale)
        let dictation = DictationTranscriber(locale: locale, contentHints: [], transcriptionOptions: [],
                                             reportingOptions: [], attributeOptions: [.audioTimeRange])
        return try await analyze(url, with: dictation, hints: hints, downloading: downloading) {
            try await collect(dictation.results.map(\.text))
        }
    }

    /// An app holds five speech languages at most, and one more fails: all are given
    /// back then, and the ones used again are taken again.
    @available(iOS 26.0, macOS 26.0, *)
    private static func makeRoom(for locale: Locale) async {
        let held = await AssetInventory.reservedLocales
        guard held.count >= AssetInventory.maximumReservedLocales,
              !held.contains(where: { $0.identifier == locale.identifier }) else { return }
        for other in held { await AssetInventory.release(reservedLocale: other) }
    }

    @available(iOS 26.0, macOS 26.0, *)
    private static func analyze(_ url: URL, with module: any SpeechModule, hints: [String],
                                downloading: @MainActor (Progress?) -> Void,
                                collecting: @escaping @Sendable () async throws -> [Heard]) async throws -> [Heard] {
        // The language's model, the first time: a download iOS keeps for every app.
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            await downloading(install.progress)
            try await install.downloadAndInstall()
            await downloading(nil)
        }
        let file = try AVAudioFile(forReading: url)
        let analyzer = SpeechAnalyzer(modules: [module])
        // The lyrics' own words, so a sung word is read as the one written.
        let context = AnalysisContext()
        context.contextualStrings[.general] = Array(hints.prefix(200))
        try await analyzer.setContext(context)
        async let collected: [Heard] = collecting()
        if let end = try await analyzer.analyzeSequence(from: file) {
            try await analyzer.finalizeAndFinish(through: end)
        } else {
            await analyzer.cancelAndFinishNow()
        }
        return try await collected
    }

    @available(iOS 26.0, macOS 26.0, *)
    private static func collect(_ texts: some AsyncSequence<AttributedString, any Error>) async throws -> [Heard] {
        var heard: [Heard] = []
        for try await text in texts {
            for run in text.runs {
                guard let range = run[AttributeScopes.SpeechAttributes.TimeRangeAttribute.self] else { continue }
                let spoken = words(in: String(text[run.range].characters))
                // A run holding several words shares its time between them.
                let step = spoken.isEmpty ? 0 : range.duration.seconds / Double(spoken.count)
                for (index, word) in spoken.enumerated() {
                    heard.append(Heard(word: word, time: range.start.seconds + step * Double(index)))
                }
            }
        }
        return heard.sorted { $0.time < $1.time }
    }

    /// Lowercased, without accents or punctuation: "I'll" and "ill" are the same word here.
    static func words(in text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .components(separatedBy: .whitespacesAndNewlines)
            .map { $0.filter { $0.isLetter || $0.isNumber } }
            .filter { !$0.isEmpty }
    }

    /// Somewhere a line could have been heard: at `time`, `score` of its words in order.
    struct Candidate { let line: Int; let time: TimeInterval; let score: Int; let first: Int; let start: Int }

    /// Everywhere each line could have been heard: a chorus has several.
    private static func candidates(_ lines: [[String]], in heard: [Heard]) -> [Candidate] {
        var candidates: [Candidate] = []
        for (line, words) in lines.enumerated() where words.count >= 2 {
            let needed = min(3, words.count)
            for first in 0..<min(3, words.count) {
                for (start, word) in heard.enumerated() where same(word.word, words[first]) {
                    // The line's own start was heard just before: that's where it's timed from.
                    if first > 0, start > 0, same(heard[start - 1].word, words[first - 1]) { continue }
                    let score = matched(Array(words[first..<min(words.count, first + 6)]), from: start, in: heard)
                    guard score >= needed else { continue }
                    // A first word heard well before the second is a stray one: the line starts with the second.
                    var time = word.time - 0.3 * Double(first)
                    if first == 0, let next = nextHeard(words[1], from: start + 1, start: start, in: heard),
                       heard[next].time - word.time > maxLead {
                        time = heard[next].time - 0.3
                    }
                    candidates.append(Candidate(line: line, time: max(0, time), score: score,
                                                first: first, start: start))
                }
            }
        }
        return candidates
    }

    /// One start per line at most, in the lyrics' order and the song's: of every place a line
    /// could have been heard — a chorus, several — the set that agrees with itself the most.
    static func place(_ lines: [[String]], found: [TimeInterval?], in heard: [Heard])
        -> [Int: (time: TimeInterval, words: [TimeInterval?])] {
        var candidates = candidates(lines, in: heard)
        // Timed lyrics are off by one shift, give or take: the one most of the song agrees
        // on. A line heard far from it is a chorus heard at another of its repeats.
        let shifts = candidates.compactMap { c in found[c.line].map { (c.time - $0, c.score) } }
        if shifts.count >= 3 {
            // ponytail: quadratic over the candidates, a few hundred for a song.
            let agreed = shifts.max { a, b in
                shifts.reduce(0) { abs($1.0 - a.0) <= 1 ? $0 + $1.1 : $0 }
                    < shifts.reduce(0) { abs($1.0 - b.0) <= 1 ? $0 + $1.1 : $0 }
            }!.0
            // Not the first line: nothing comes before it to confuse it with, and it can be off alone.
            candidates.removeAll { c in c.line > 0 && (found[c.line].map { abs(c.time - $0 - agreed) > 2 } ?? false) }
        }
        candidates.sort { ($0.line, $0.time) < ($1.line, $1.time) }
        // ponytail: quadratic over the candidates, a few hundred for a song.
        var best = candidates.map(\.score)
        var previous = [Int?](repeating: nil, count: candidates.count)
        for b in candidates.indices {
            for a in 0..<b {
                let (x, y) = (candidates[a], candidates[b])
                guard x.line < y.line, y.time - x.time >= 0.3, best[a] + y.score > best[b] else { continue }
                // Timed lyrics drift, they don't jump: two lines found close by move alike.
                if x.line > 0, let was = found[x.line], let now = found[y.line], abs((y.time - now) - (x.time - was)) > 1.5 { continue }
                best[b] = best[a] + y.score
                previous[b] = a
            }
        }
        guard var at = best.indices.max(by: { best[$0] < best[$1] }) else { return [:] }
        var placed: [Int: (time: TimeInterval, words: [TimeInterval?])] = [:]
        while true {
            let c = candidates[at]
            placed[c.line] = (c.time, wordTimes(lines[c.line], first: c.first, start: c.start, in: heard, from: c.time))
            guard let before = previous[at] else { break }
            at = before
        }
        return placed
    }

    /// Every word of a line a time: between two heard, the words in between share the gap by
    /// length; after the last heard, they run on at a sung pace, stopping short of the next line.
    static func filled(_ heard: [TimeInterval?], lengths: [Int], until end: TimeInterval?) -> [TimeInterval] {
        guard heard.count == lengths.count, !heard.isEmpty else { return heard.compactMap { $0 } }
        var known: [Int] = [0]
        var times = heard.map { $0 ?? 0 }
        times[0] = heard[0] ?? 0
        for index in heard.indices.dropFirst() {
            if let time = heard[index], time > times[known.last!] {
                let from = known.last!
                spread(&times, from: from, to: index, over: time - times[from], lengths: lengths)
                times[index] = time
                known.append(index)
            }
        }
        let from = known.last!
        if from < heard.count - 1 {
            let weight = lengths[from...heard.count - 2].reduce(0) { $0 + Double($1 + 1) }
            var span = weight * LyricWordTiming.defaultPace
            if let end, end > times[from] { span = min(span, (end - times[from]) * 0.9) }
            spread(&times, from: from, to: heard.count, over: span, lengths: lengths)
        }
        return times
    }

    /// Times the words after `from` and before `to`, each after the one before by its length.
    private static func spread(_ times: inout [TimeInterval], from: Int, to: Int, over span: TimeInterval, lengths: [Int]) {
        let total = lengths[from..<to].reduce(0) { $0 + Double($1 + 1) }
        var at = times[from]
        for index in from..<(to - 1) {
            at += span * Double(lengths[index] + 1) / total
            times[index + 1] = at
        }
    }

    /// When each of a line's words is heard, after `lineStart`, the way `matched` finds them.
    private static func wordTimes(_ words: [String], first: Int, start: Int, in heard: [Heard],
                                  from lineStart: TimeInterval) -> [TimeInterval?] {
        var times = [TimeInterval?](repeating: nil, count: words.count)
        var at = start
        for index in first..<words.count {
            guard let next = nextHeard(words[index], from: at, start: start, in: heard) else { continue }
            times[index] = max(0, heard[next].time - lineStart)
            at = next + 1
        }
        return times
    }

    /// How many of `words` are heard in order from `start`, a word or two in between allowed.
    private static func matched(_ words: [String], from start: Int, in heard: [Heard]) -> Int {
        var count = 0
        var at = start
        for word in words {
            guard let next = nextHeard(word, from: at, start: start, in: heard) else { continue }
            count += 1
            at = next + 1
        }
        return count
    }

    /// The word among the next few heard, if it comes soon enough after the one before: words
    /// picked up seconds apart are two passages of the song, not one line.
    private static func nextHeard(_ word: String, from at: Int, start: Int, in heard: [Heard]) -> Int? {
        let previous = heard[max(start, at - 1)].time
        return (at..<min(heard.count, at + 3)).first {
            heard[$0].time - previous <= maxWordGap && same(heard[$0].word, word)
        }
    }

    private static let maxWordGap: TimeInterval = 4
    private static let maxLead: TimeInterval = 1

    /// The same word, or one letter off for a longer one: a sung word is heard a little wrong.
    private static func same(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        guard a.count >= 5, abs(a.count - b.count) <= 1 else { return false }
        let (x, y) = (Array(a), Array(b))
        var row = Array(0...y.count)
        for i in 1...x.count {
            var diagonal = row[0]
            row[0] = i
            for j in 1...y.count {
                let above = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, diagonal + (x[i - 1] == y[j - 1] ? 0 : 1))
                diagonal = above
            }
        }
        return row[y.count] <= 1
    }
}
