import SwiftUI

struct MiniPlayerView: View {
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    /// On an iPad it is the only bar at the foot of the screen, at the scale of the rest.
    private let pad = BottomChrome.isPad
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    /// How far the cover and title follow a sideways swipe before the song changes.
    @State private var dragX: CGFloat = 0

    var body: some View {
        if let song = player.currentSong {
            Button {
                player.isShowingNowPlaying = true
            } label: {
                HStack(spacing: 12) {
                    HStack(spacing: 12) {
                    // The list thumbnails' corner: ten cut into square frames near the
                    // artwork's edges, the hero's proportion (1.5) read as a sharp square.
                    CoverArtImage(coverArt: song.coverArt ?? song.albumId, size: pad ? 60 : 44, cornerRadius: pad ? 8 : 6,
                                  fallbackCoverArt: song.albumId,
                                  placeholderName: song.title, placeholderKind: song.isStation ? .station : .song)
                        .id("mini-\(song.id)-\(song.coverArt ?? "")")
                        .onGeometryChange(for: CGRect.self) { AppyDock.settled($0.frame(in: .global)) } action: {
                            AppyDock.shared.cover = $0
                        }

                    VStack(alignment: .leading, spacing: pad ? 3 : 2) {
                        // Held at its start while Now Playing covers it, so closing the
                        // player finds the title's first word, not the middle of a slide.
                        MarqueeText(text: song.displayTitle,
                                    font: pad ? .body.weight(.semibold) : .subheadline.weight(.semibold),
                                    color: .primary,
                                    alignment: .leading,
                                    isActive: !player.isShowingNowPlaying)
                        // While this plays on another device, or another plays on this one, the line says so.
                        if let band = RemoteLink.shared.bandText {
                            Label(band.text, systemImage: band.symbol)
                                .font((pad ? Font.subheadline : .caption).weight(.semibold))
                                .foregroundStyle(RemoteLink.shared.accent ?? accentColor)
                                .lineLimit(1)
                        } else {
                            Marquee(key: song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"), alignment: .leading,
                                    isActive: !player.isShowingNowPlaying) {
                                Text(song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"))
                                    .font(pad ? .subheadline : .caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    }
                    .offset(x: dragX * layoutDirection.sign)
                    .opacity(1 - min(abs(dragX) / 160, 0.8))

                    Spacer()

                    HStack(spacing: 12) {
                        if pad {
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred(); player.previous()
                            } label: {
                                Image(systemName: "backward.fill")
                                    .font(.title2)
                                    .foregroundStyle(player.stationPlaysAlone ? .tertiary : .primary)
                                    .frame(width: 48, height: 48)
                            }
                            .disabled(player.stationPlaysAlone)
                            .accessibilityLabel("Previous track")
                        }

                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred(); player.togglePlayPause()
                        } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(pad ? .title : .title2)
                                .foregroundStyle(.primary)
                                .frame(width: pad ? 48 : nil, height: pad ? 48 : nil)
                        }
                        .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred(); player.next()
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(pad ? .title2 : .title3)
                                .foregroundStyle(player.stationPlaysAlone ? .tertiary : .primary)
                                .frame(width: pad ? 48 : nil, height: pad ? 48 : nil)
                        }
                        .disabled(player.stationPlaysAlone)
                        .accessibilityLabel("Next track")
                    }
                    .environment(\.layoutDirection, .leftToRight)
                }
                .padding(.horizontal, pad ? 20 : 16)
                .padding(.vertical, pad ? 14 : 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .auraGlass(in: RoundedRectangle(cornerRadius: pad ? 28 : 22))
            .clipShape(RoundedRectangle(cornerRadius: pad ? 28 : 22))
            .padding(.horizontal, pad ? 24 : 16)
            .highPriorityGesture(
                DragGesture(minimumDistance: 20)
                    .onChanged { value in
                        // The cover and title follow the finger, sideways only.
                        guard !reduceMotion, abs(value.translation.width) > abs(value.translation.height) else { return }
                        // A tick where letting go starts to skip.
                        if (abs(dragX) < 50) != (abs(value.translation.width) < 50) {
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                        dragX = value.translation.width
                    }
                    .onEnded { value in
                        let forward = value.translation.width < -50 || value.predictedEndTranslation.width < -100
                        let back = value.translation.width > 50 || value.predictedEndTranslation.width > 100
                        guard forward || back else {
                            withAnimation(.spring(duration: 0.3, bounce: 0)) { dragX = 0 }
                            return
                        }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        let skip = { forward ? player.next() : player.previous(restartsFirst: false) }
                        guard !reduceMotion else { skip(); return }
                        // Out the side it was pushed, then the new song comes in from the other.
                        let out: CGFloat = forward ? -220 : 220
                        withAnimation(.easeIn(duration: 0.15)) { dragX = out } completion: {
                            skip()
                            dragX = -out
                            withAnimation(.spring(duration: 0.35, bounce: 0)) { dragX = 0 }
                        }
                    }
            )
        }
    }
}

/// Compact Player (beta): the mini player as the tab bar's own accessory — above the bar
/// with the artist and a skip, folded in beside the first tab and Search with just the
/// title and play once a list scrolls down.
@available(iOS 26.1, *)
private struct CompactMiniPlayer: View {
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    /// How far the cover and title follow a sideways swipe before the song changes.
    @State private var dragX: CGFloat = 0

    var body: some View {
        if let song = player.currentSong {
            let inline = placement == .inline
            // The cover sits as far in from the pill's end as from its top and bottom.
            let cover: CGFloat = inline ? 26 : 32
            HStack(spacing: inline ? 8 : 10) {
                HStack(spacing: inline ? 8 : 10) {
                    CoverArtImage(coverArt: song.coverArt ?? song.albumId, size: cover, cornerRadius: inline ? 6 : 7,
                                  fallbackCoverArt: song.albumId,
                                  placeholderName: song.title, placeholderKind: song.isStation ? .station : .song)
                        .id("compact-\(song.id)-\(song.coverArt ?? "")")
                    VStack(alignment: .leading, spacing: 1) {
                        // Scrolls rather than cut with "…", held at its start under Now Playing.
                        MarqueeText(text: song.displayTitle,
                                    font: inline ? .footnote.weight(.semibold) : .subheadline.weight(.semibold),
                                    color: .primary, alignment: .leading,
                                    isActive: !player.isShowingNowPlaying)
                        if !inline {
                            if let band = RemoteLink.shared.bandText {
                                Label(band.text, systemImage: band.symbol)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(RemoteLink.shared.accent ?? accentColor)
                                    .lineLimit(1)
                            } else {
                                Marquee(key: song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"), alignment: .leading,
                                    isActive: !player.isShowingNowPlaying) {
                                    Text(song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .offset(x: dragX * layoutDirection.sign)
                .opacity(1 - min(abs(dragX) / 120, 0.8))
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipped()

                HStack(spacing: inline ? 8 : 10) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred(); player.togglePlayPause()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(inline ? .body : .title3)
                            .frame(width: inline ? 34 : 40, height: inline ? 34 : 40)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                    if !inline {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred(); player.next()
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.body)
                                .foregroundStyle(player.stationPlaysAlone ? .tertiary : .primary)
                                .frame(width: 40, height: 40)
                                .contentShape(Rectangle())
                        }
                        .disabled(player.stationPlaysAlone)
                        .accessibilityLabel("Next track")
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            // The cover stands off the pill's round end: hugging it, its tighter corner
            // clashed with the curve beside it.
            .padding(.leading, inline ? 10 : 12)
            .padding(.trailing, inline ? 4 : 6)
            .contentShape(Rectangle())
            .onTapGesture { player.isShowingNowPlaying = true }
            .highPriorityGesture(swipe)
            // Only HidesWhenFolded reads the fold. Anything the tab view's parent reads
            // back loops: the bar folding re-lays the tabs, which re-report the fold, and
            // that froze the app at launch.
            .onChange(of: inline, initial: true) { _, folded in
                if CompactFold.shared.folded != folded { CompactFold.shared.folded = folded }
            }
            .onGeometryChange(for: CGRect.self) { inline ? .zero : $0.frame(in: .global) } action: {
                if $0.width > 0 { BottomChrome.shared.compactSpan = $0.minX ... $0.maxX }
            }
        }
    }

    /// The floating mini player's swipe: sideways skips, the cover and title following the
    /// finger out one side and the next song in from the other.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                guard !reduceMotion, abs(value.translation.width) > abs(value.translation.height) else { return }
                if (abs(dragX) < 50) != (abs(value.translation.width) < 50) {
                    UISelectionFeedbackGenerator().selectionChanged()
                }
                dragX = value.translation.width
            }
            .onEnded { value in
                let forward = value.translation.width < -50 || value.predictedEndTranslation.width < -100
                let back = value.translation.width > 50 || value.predictedEndTranslation.width > 100
                guard (forward || back), !player.stationPlaysAlone else {
                    withAnimation(.spring(duration: 0.3, bounce: 0)) { dragX = 0 }
                    return
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                let skip = { forward ? player.next() : player.previous(restartsFirst: false) }
                guard !reduceMotion else { skip(); return }
                let out: CGFloat = forward ? -160 : 160
                withAnimation(.easeIn(duration: 0.15)) { dragX = out } completion: {
                    skip()
                    dragX = -out
                    withAnimation(.spring(duration: 0.35, bounce: 0)) { dragX = 0 }
                }
            }
    }
}

/// Whether the tab bar has folded the compact player in. Read by HidesWhenFolded only.
@Observable final class CompactFold {
    static let shared = CompactFold()
    var folded = false
}

/// Compact player: the pills above it fade with the classic player as the bar folds, so
/// nothing is left hanging over a bar that has shrunk. Reads the fold itself, so
/// ContentView never does.
private struct HidesWhenFolded: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        let hidden = active && CompactFold.shared.folded
        content
            .opacity(hidden ? 0 : 1)
            .scaleEffect(hidden ? 0.9 : 1, anchor: .bottom)
            .allowsHitTesting(!hidden)
            .animation(.smooth(duration: 0.3), value: hidden)
    }
}

extension View {
    func hidesWhenFolded(_ active: Bool) -> some View { modifier(HidesWhenFolded(active: active)) }
}

extension View {
    /// Puts the compact player in the tab bar, which then folds as a list scrolls down.
    @ViewBuilder
    func compactMiniPlayer(_ on: Bool) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: on) { CompactMiniPlayer() }
                .tabBarMinimizeBehavior(on ? .onScrollDown : .never)
        } else {
            self
        }
    }
}
