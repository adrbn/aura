import SwiftUI

/// The lyrics, on the page to the player's right, as the phone shows its lyrics: the line being
/// sung large and sharp in the middle, its neighbours small, faint and out of focus, the rest
/// gone — and word by word, when the phone has karaoke on.
///
/// The Crown walks the lines, each one sharpening as it passes the middle; a tap on the one
/// in the middle jumps the song to it. Left alone for a moment, the sheet returns to the song.
struct LyricsMode: View {
    let state: WatchNowPlaying
    /// The page on screen: only then does it take the Crown from the volume.
    let isCurrent: Bool
    @Environment(\.isLuminanceReduced) private var isDimmed
    /// The line the Crown has reached, while it's being turned.
    @State private var browsed: Int?
    @State private var crown = 0.0
    @State private var settle: Task<Void, Never>?

    var body: some View {
        if state.lyrics.isEmpty {
            Text("No lyrics available")
                .font(.system(size: 15))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.6))
                .padding(.horizontal, 16)
        } else {
            sheet
                // Under the clock, above the pages' dots.
                .padding(.top, 38)
                .padding(.bottom, 24)
        }
    }

    @ViewBuilder private var sheet: some View {
        let lines = state.lyrics.map(\.sheet)
        let isSynced = lines.contains { $0.time != nil }
        // Which line has the stage, asked as often as the phone asks it, and by the same rules
        // (`LyricWordTiming`): breaks, duets, the coming line. Dimmed, the lines still take their turn.
        TimelineView(LyricLooks(starts: lines.compactMap { $0.time.map(state.date(of:)) }, isPlaying: state.isPlaying)) { context in
            let elapsed = state.elapsed(at: context.date)
            let last = isSynced ? lines.lastIndex { ($0.time ?? .infinity) <= elapsed } : nil
            let current = LyricWordTiming.focusIndex(lines: lines, after: last, at: elapsed)
            let lit = current.map { LyricWordTiming.sungTogether(lines: lines, focus: $0, at: elapsed) }
            LyricSheet(state: state, lines: lines, last: last, focus: browsed ?? current ?? 0,
                       lit: browsed.map { $0...$0 } ?? lit, isSynced: isSynced, isBrowsing: browsed != nil)
                // Ten looks a second at the song, a new drawing only when a line moves: drawing
                // the whole song again each time left the watch no time to show it sliding.
                .equatable()
                // Dimmed, the looks are drawn ahead of the song: the Crown waits for the screen to light.
                .onChange(of: isDimmed ? nil : current, initial: true) { _, line in
                    if browsed == nil, let line { crown = Double(line) }
                }
        }
        .lyricCrown($crown, lines: state.lyrics.count, isActive: isCurrent) { value in
            let line = Int(value.rounded())
            guard line != browsed else { return }
            settle?.cancel()
            withAnimation(.spring(duration: 0.35, bounce: 0.1)) { browsed = line }
        } idle: {
            settle?.cancel()
            settle = Task {
                try? await Task.sleep(for: .seconds(2.5))
                guard !Task.isCancelled else { return }
                withAnimation(.smooth(duration: 0.45)) { browsed = nil }
            }
        }
        .onChange(of: state.songId) { _, _ in
            browsed = nil
            crown = 0
        }
    }
}

/// Every line at one size, stacked, and the stack slid so the line in focus sits in the
/// middle. Neighbours shrink by scale, never by font size, so no line ever re-wraps as the
/// song moves on — the rule the phone's sheet keeps.
private struct LyricSheet: View, Equatable {
    let state: WatchNowPlaying
    let lines: [LyricsLine]
    /// The line that started most recently.
    let last: Int?
    let focus: Int
    /// The lines lit: the one in focus, and those sung with it. None before the first word:
    /// the first line waits in the middle as a neighbour does, and sharpens when its turn comes.
    let lit: ClosedRange<Int>?
    let isSynced: Bool
    let isBrowsing: Bool
    @Environment(WatchModel.self) private var model
    @Environment(\.isLuminanceReduced) private var isDimmed

    static let font = Font.system(size: 21, weight: .bold)
    /// The phone's scroll: an even pace. A spring runs most of its way in a sixth of a second,
    /// and on so short a distance only the fade was seen.
    private static let slide = Animation.easeInOut(duration: 0.5)

    static func == (one: LyricSheet, other: LyricSheet) -> Bool {
        one.focus == other.focus && one.lit == other.lit && one.last == other.last
            && one.isBrowsing == other.isBrowsing && one.state == other.state
    }

    var body: some View {
        LyricRoll(focus: Double(focus)) {
            ForEach(lines.indices, id: \.self) { line($0) }
        }
        .padding(.horizontal, 16)
        .animation(isDimmed ? nil : Self.slide, value: focus)
        .animation(isDimmed ? nil : Self.slide, value: lit)
        .mask(edgeFade)
    }

    private func line(_ index: Int) -> some View {
        let lyric = lines[index]
        let distance = distance(index)
        // Dimmed, the screen is drawn about once a second: the line lights whole.
        let words = state.karaoke && isSynced && !isBrowsing && !isDimmed && distance == 0
            ? LyricWordTiming.timedWords(lines: lines, index: index) : nil
        // The coming line, brought in during a break: not to be read as already sung.
        let isComing = isSynced && !isBrowsing && distance == 0 && index > (last ?? -1)
        // One and the same text whether it's sung or not: as two views, the line taking its turn
        // was swapped for another, which faded in where it was due instead of sliding there.
        // Only the one being sung is drawn again between two looks at the song.
        return TimelineView(.animation(minimumInterval: 1.0 / 30, paused: words == nil || !state.isPlaying)) { context in
            (lyric.text.isEmpty ? Text("♪")
                : LyricWordTiming.text(lyric.text, words: words, at: state.elapsed(at: context.date)))
                .font(Self.font)
                .contentTransition(.identity)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white.opacity(isComing ? 0.45 : 1))
        .frame(maxWidth: .infinity, alignment: .leading)
        .scaleEffect(isSynced && distance > 0 ? 0.84 : 1, anchor: .leading)
        .blur(radius: blur(distance))
        .opacity(opacity(distance))
        // Only the line the Crown has brought to the middle is a place to go, and it is
        // nowhere near a button: a tap that missed one must never land on another line and
        // move the song.
        .contentShape(Rectangle())
        .allowsHitTesting(isBrowsing && distance == 0)
        .onTapGesture {
            if let time = lyric.time { model.send(.seek(time)) }
        }
        .accessibilityAddTraits(lit?.contains(index) == true ? .isSelected : [])
    }

    private func distance(_ index: Int) -> Int {
        guard let lit else { return abs(index - focus) + (isSynced ? 1 : 0) }
        return max(lit.lowerBound - index, index - lit.upperBound, 0)
    }

    private func opacity(_ distance: Int) -> Double {
        guard isSynced else { return distance == 0 ? 1 : 0.6 }
        switch distance {
        case 0: return 1
        case 1: return 0.3
        case 2: return 0.1
        default: return 0
        }
    }

    private func blur(_ distance: Int) -> CGFloat {
        guard isSynced, state.blursLines != false else { return 0 }
        switch distance {
        case 0: return 0
        case 1: return 2.5
        case 2, 3: return 5
        // Out of sight: nothing to blur.
        default: return 0
        }
    }

    /// The top and bottom dissolve instead of cutting off, the phone's eased mask.
    private var edgeFade: some View {
        LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .black.opacity(0.55), location: 0.1),
            .init(color: .black, location: 0.22),
            .init(color: .black, location: 0.8),
            .init(color: .black.opacity(0.55), location: 0.92),
            .init(color: .clear, location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }
}

/// The lines one under the other, the one in focus in the middle. While the song goes from a
/// line to the next, `focus` is a place between the two: the whole sheet travels, as a scroll.
private struct LyricRoll: Layout {
    var focus: Double

    var animatableData: Double {
        get { focus }
        set { focus = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // As tall as it's given, never as tall as the song: the mask takes what spills.
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let size = ProposedViewSize(width: bounds.width, height: nil)
        var top: CGFloat = 0
        let centers = subviews.map { line in
            let height = line.sizeThatFits(size).height
            defer { top += height + 12 }
            return top + height / 2
        }
        let place = min(max(focus, 0), Double(centers.count - 1))
        let line = Int(place), next = min(line + 1, centers.count - 1)
        let middle = centers[line] + (centers[next] - centers[line]) * (place - Double(line))
        for (subview, center) in zip(subviews, centers) {
            subview.place(at: CGPoint(x: bounds.minX, y: bounds.midY + center - middle), anchor: .leading, proposal: size)
        }
    }
}
