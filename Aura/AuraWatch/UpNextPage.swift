import SwiftUI

/// What plays after this song, on the last of the player's pages. The song playing leads, with
/// its cover; then Play Next, marked in the accent, then the rest of the queue. Rows are plain
/// on the blurred cover, as the phone's lists are, and run on under the display's foot. A tap
/// plays one and goes back to watch it start; a long press opens its options.
struct UpNextPage: View {
    @Environment(WatchModel.self) private var model
    /// A song was started from here.
    let onPlay: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                if let state = model.state, state.songId != nil {
                    playing(state)
                    if state.upNext.isEmpty {
                        Text("Nothing after this song")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.5))
                            .padding(.horizontal, 12)
                            .padding(.top, 8)
                    }
                    if !state.upNext.isEmpty { SectionTitle(text: "Up Next") }
                    ForEach(state.upNext) { song in row(song) }
                } else {
                    Text("Nothing playing")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.horizontal, 12)
                }
            }
            .padding(.bottom, 28)
        }
        // The first row right under the clock, and the list running on behind it.
        .safeAreaPadding(.top, 40)
        // The rows dissolve above the pages' dots, before the display's round corners cut them.
        .mask {
            LinearGradient(stops: [.init(color: .black, location: 0.76), .init(color: .clear, location: 0.93)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
    }

    private func playing(_ state: WatchNowPlaying) -> some View {
        HStack(spacing: 9) {
            Group {
                if let artwork = model.artwork {
                    Image(uiImage: artwork).resizable().scaledToFill()
                } else {
                    Color.white.opacity(0.08)
                }
            }
            .frame(width: 36, height: 36)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                MarqueeText(text: state.title, font: .system(size: 15, weight: .semibold), color: model.accent, alignment: .leading)
                MarqueeText(text: state.artist, font: .system(size: 13), color: .white.opacity(0.6), alignment: .leading)
            }
            Spacer(minLength: 0)
            Image(systemName: "waveform")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(model.accent)
                .symbolEffect(.variableColor.iterative, isActive: state.isPlaying)
        }
        .padding(.horizontal, 12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Now playing: \(state.title), \(state.artist)")
    }

    private func row(_ song: WatchNowPlaying.Upcoming) -> some View {
        RowButton(item: song.item) {
            model.send(.play(song))
            onPlay()
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    MarqueeText(text: song.title, font: .system(size: 15, weight: .medium), color: .white, alignment: .leading)
                    MarqueeText(text: song.artist, font: .system(size: 13), color: .white.opacity(0.6), alignment: .leading)
                }
                Spacer(minLength: 0)
                if song.isQueued {
                    Image(systemName: "text.line.first.and.arrowtriangle.forward")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(model.accent)
                        .accessibilityLabel("Play Next")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
    }
}
