import SwiftUI

/// The equalizer of the song playing: four bars out of step, that drop to dots on a pause.
struct PlayingSign: View {
    var height: CGFloat = 14
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How fast each bar goes, and where it starts: no two alike, so none follows its neighbour.
    private static let bars: [(speed: Double, start: Double, still: Double)] =
        [(4.2, 0, 0.42), (5.7, 1.7, 0.8), (3.5, 3.9, 0.55), (5, 5.1, 0.95)]

    var body: some View {
        let playing = AudioPlayer.shared.isPlaying
        let width = height * 0.19
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !playing || reduceMotion)) { context in
            let now = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: height * 0.115) {
                ForEach(0..<4, id: \.self) { bar in
                    Capsule().frame(width: width,
                                    height: playing ? width + (height - width) * level(bar, at: now) : width)
                }
            }
            .frame(height: height, alignment: .bottom)
        }
        .animation(.easeOut(duration: 0.2), value: playing)
        .accessibilityHidden(true)
    }

    private func level(_ bar: Int, at now: TimeInterval) -> Double {
        let bar = Self.bars[bar]
        guard !reduceMotion else { return bar.still }
        return 0.5 + 0.31 * sin(now * bar.speed + bar.start) + 0.19 * sin(now * bar.speed * 1.73 + bar.start * 2.1)
    }
}

/// Laid over a cover when its song is the one playing. The title's colour alone didn't always
/// say it: white on a grey cover's page, as on every other row. Its own view, so a new song
/// redraws two covers and not the page around them.
struct PlayingCover: View {
    let id: String
    var cornerRadius: CGFloat = 6

    var body: some View {
        if CurrentSongRows.shared.isCurrent(id) {
            GeometryReader { cover in
                RoundedRectangle(cornerRadius: CoverArtImage.radius(cornerRadius, on: cover.size.width), style: .continuous)
                    .fill(.black.opacity(0.5))
                    .overlay { PlayingSign(height: 19).foregroundStyle(.white) }
            }
            .allowsHitTesting(false)
        }
    }
}

/// A song's title on a card, in the accent colour while it plays.
struct PlayingTitle: View {
    let song: Song
    var font: Font = .subheadline.weight(.medium)
    @Environment(\.appAccentColor) private var accentColor

    var body: some View {
        MarqueeText(text: song.displayTitle, font: font,
                    color: CurrentSongRows.shared.isCurrent(song.id) ? accentColor.playing : .primary, alignment: .leading)
    }
}
