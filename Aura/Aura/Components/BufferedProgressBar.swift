import SwiftUI

// MARK: - Buffered Progress Bar

struct BufferedProgressBar: View {
    let progress: Double
    let buffer: Double
    var accentColor: Color = .white
    let onSeek: (Double) -> Void
    /// While true (track loading, not started), the track pulses like a skeleton.
    var loading: Bool = false
    /// Told where a finger carries the song, from 0 to 1, then nil once it lets go: for the
    /// times beside the bar, and for a screen whose own swipe must leave the bar alone.
    var onScrub: ((Double?) -> Void)? = nil

    @State private var isDragging = false
    @State private var dragValue: Double = 0
    /// Where the song was when the finger came down: the drag moves it from there.
    @State private var dragStart: Double?

    private let barHeight: CGFloat = 7
    private let thumbSize: CGFloat = 22
    private let thumbSizeDragging: CGFloat = 32
    var displayProgress: Double { isDragging ? dragValue : progress }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let currentThumb = isDragging ? thumbSizeDragging : thumbSize
            ZStack(alignment: .leading) {
                // Track background — a neutral light grey (matches the other translucent
                // UI elements), not the near-black glass it used to be.
                Capsule()
                    .fill(.white.opacity(0.22))
                    .frame(height: barHeight)
                    .overlay {
                        if loading && !isDragging { LoadingWave(color: accentColor) }
                    }
                    .clipShape(Capsule())
                // Buffer indicator — brighter than the track so it stays readable
                Capsule()
                    .fill(.white.opacity(0.38))
                    .frame(width: capped(w * min(max(buffer, 0), 1.0)), height: barHeight)
                    .animation(.linear(duration: 0.3), value: buffer)
                // Progress fill
                Capsule()
                    .fill(accentColor)
                    .frame(width: fillWidth(in: w), height: barHeight)
                // Thumb — Liquid Glass. Hidden at rest; only appears while the user is
                // actively scrubbing, so the bar reads as a clean line the rest of the time.
                Circle()
                    .fill(.clear)
                    .frame(width: currentThumb, height: currentThumb)
                    .auraGlass(in: Circle())
                    .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                    .overlay(
                        Circle().fill(accentColor.opacity(0.6))
                            .frame(width: currentThumb * 0.4, height: currentThumb * 0.4)
                    )
                    .offset(x: max(0, w * min(displayProgress, 1.0) - currentThumb / 2))
                    .opacity(isDragging ? 1 : 0)
                    .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isDragging)
            }
            .frame(height: max(barHeight, thumbSizeDragging))
            .contentShape(Rectangle())
            .gesture(
                // A touch anywhere on the bar, moved, carries the song by as much as the
                // finger, from where it was: a tap never jumps it, and the playing point
                // needn't be aimed at (a stray touch used to jump the song there).
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let start = dragStart ?? progress
                        dragStart = start
                        guard isDragging || abs(value.translation.width) > 3 else { return }
                        isDragging = true
                        dragValue = max(0, min(1, start + value.translation.width / max(w, 1)))
                    }
                    .onEnded { _ in
                        if isDragging { onSeek(dragValue) }
                        dragStart = nil
                        isDragging = false
                    }
            )
        }
        .frame(height: thumbSizeDragging)
        // Time runs left to right in every language, and so does the finger that drags it.
        .environment(\.layoutDirection, .leftToRight)
        // A light tap on grabbing the bar, then a tick at every tenth of the song.
        .sensoryFeedback(.impact(weight: .light), trigger: isDragging) { _, new in new }
        .onChange(of: isDragging ? dragValue : nil) { _, place in onScrub?(place) }
        .sensoryFeedback(.selection, trigger: Int(dragValue * 10)) { _, _ in isDragging }
    }

    /// Width of the progress fill, never narrower than the bar is tall.
    ///
    /// A Capsule rounds by half its smallest side, so below that the rounding falls under a
    /// pixel and the fill reads as a square nub for the first seconds of a track — only
    /// looking properly capped once it grows past its own height.
    private func fillWidth(in w: CGFloat) -> CGFloat {
        capped(w * min(max(displayProgress, 0), 1))
    }

    /// The buffer too: a sliver of it at the start read as a square nub.
    private func capped(_ raw: CGFloat) -> CGFloat {
        raw > 0 ? max(raw, barHeight) : 0
    }
}

/// While a song loads: a band of light crossing the bar from left to right, again and again.
private struct LoadingWave: View {
    let color: Color
    @State private var phase: CGFloat = -0.35
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let band = geo.size.width * 0.35
            LinearGradient(colors: [color.opacity(0), color.opacity(0.75), color.opacity(0)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: band)
                .offset(x: phase * geo.size.width)
                .opacity(reduceMotion ? 0 : 1)
        }
        .background(color.opacity(reduceMotion ? 0.3 : 0.08))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: false)) { phase = 1 }
        }
    }
}
