import ActivityKit
import SwiftUI
import WidgetKit

/// A tap opens Aura on the list of what is on its way and what came in.
private let downloadsURL = URL(string: "aura://downloads")

/// A release being fetched: which step it's at, and how far along — on the Lock Screen and in
/// the Dynamic Island.
struct ReleaseFetchLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ReleaseFetchAttributes.self) { context in
            // A material showed as plain black, and no tint at all too: a light see-through
            // tint lets the wallpaper through, as the player above it does.
            lockScreen(context)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .activityBackgroundTint(Color.white.opacity(0.1))
                .widgetURL(downloadsURL)
        } dynamicIsland: { context in
            // Opened, the island reads like the Lock Screen: the cover, the song, the step
            // on the right and the four white bars under it.
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    cover(context)
                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(context.attributes.title)
                                .font(.subheadline.bold())
                            Text(context.attributes.artist)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        // No scrolling in a Live Activity: long names shrink rather than end in "…".
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .layoutPriority(1)
                        Spacer(minLength: 6)
                        stepLabel(context.state)
                    }
                    .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    steps(context.state)
                        .tint(.white)
                        .padding(.horizontal, 6)
                        .padding(.top, 4)
                        .padding(.bottom, 6)
                }
            } compactLeading: {
                stepIcon(context.state.step)
            } compactTrailing: {
                compactValue(context.state)
            } minimal: {
                stepIcon(context.state.step)
            }
            .widgetURL(downloadsURL)
        }
    }

    private func lockScreen(_ context: ActivityViewContext<ReleaseFetchAttributes>) -> some View {
        let state = context.state
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                cover(context)
                VStack(alignment: .leading, spacing: 1) {
                    Text(context.attributes.title)
                        .font(.subheadline.bold())
                        .lineLimit(1)
                    Text(context.attributes.artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                stepLabel(state)
            }
            steps(state)
        }
        .tint(.white)
    }

    /// Only the download's own window counts down; the server's import has no real clock,
    /// so the step's name stands alone there.
    private func stepLabel(_ state: ReleaseFetchAttributes.ContentState) -> some View {
        Group {
            if state.step == 1, let end = state.waitEnd, end > .now {
                Text(timerInterval: Date.now...end, countsDown: true)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 56, alignment: .trailing)
            } else {
                Text(state.headline)
            }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    /// The release's cover, saved by the app; the step's icon until it's there.
    @ViewBuilder
    private func cover(_ context: ActivityViewContext<ReleaseFetchAttributes>) -> some View {
        if let url = NowPlayingSnapshot.fetchCoverURL(context.attributes.releaseId),
           let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 7))
        } else {
            stepIcon(context.state.step)
                .font(.title2)
                .frame(width: 36, height: 36)
        }
    }

    /// The four steps as a segmented bar: done ones full, the current one filling. While the
    /// server adds it, one bar runs over the rest, so the wait never sits at half.
    @ViewBuilder
    private func steps(_ state: ReleaseFetchAttributes.ContentState) -> some View {
        if state.step == 2, state.waitStart != nil {
            GeometryReader { geo in
                let segment = (geo.size.width - 12) / 4
                HStack(spacing: 4) {
                    Capsule().fill(Color.white).frame(width: segment)
                    Capsule().fill(Color.white).frame(width: segment)
                    progress(state)
                }
            }
            .frame(height: 5)
        } else {
            segments(state)
        }
    }

    private func segments(_ state: ReleaseFetchAttributes.ContentState) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<ReleaseFetchAttributes.steps, id: \.self) { index in
                Group {
                    if state.step < 0 {
                        Capsule().fill(Color.red.opacity(index == 0 ? 0.8 : 0.25))
                    } else if index < state.step || state.step == ReleaseFetchAttributes.steps - 1 {
                        Capsule().fill(Color.white)
                    } else if index == state.step {
                        progress(state)
                    } else {
                        Capsule().fill(Color.white.opacity(0.25))
                    }
                }
                .frame(height: 5)
            }
        }
    }

    /// The current step's own bar: the download's share, or the server's expected wait —
    /// which runs on by itself, so it keeps moving while the app sleeps.
    @ViewBuilder
    private func progress(_ state: ReleaseFetchAttributes.ContentState) -> some View {
        if let start = state.waitStart, let end = state.waitEnd, end > start {
            ProgressView(timerInterval: start...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .progressViewStyle(.linear)
                .tint(Color.white)
        } else if let value = state.progress {
            ProgressView(value: min(max(value, 0), 1))
                .progressViewStyle(.linear)
                .tint(Color.white)
        } else {
            Capsule().fill(Color.white.opacity(0.45))
        }
    }

    /// Time left while there's an estimate, since it keeps running with the app asleep; the
    /// download's share when there isn't one yet.
    @ViewBuilder
    private func compactValue(_ state: ReleaseFetchAttributes.ContentState) -> some View {
        // The percentage once it's known: the time estimate ran out at 0:00 between updates.
        if state.step == 1, let value = state.progress {
            Text(value, format: .percent.precision(.fractionLength(0)))
                .font(.caption2.monospacedDigit())
        } else if state.step == 1, let end = state.waitEnd, end > .now {
            Text(timerInterval: Date.now...end, countsDown: true)
                .font(.caption2.monospacedDigit())
                .frame(maxWidth: 44)
        } else {
            Image(systemName: state.step == 3 ? "checkmark" : "ellipsis")
                .font(.caption2)
        }
    }

    private func stepIcon(_ step: Int) -> some View {
        let name: String = switch step {
        case 0: "magnifyingglass"
        case 1: "arrow.down.circle"
        case 2: "tray.and.arrow.down"
        case 3: "checkmark.circle.fill"
        default: "exclamationmark.triangle"
        }
        return Image(systemName: name)
            // White like the system's own, green once it's in, orange when it failed.
            .foregroundStyle(step < 0 ? Color.orange : step == 3 ? Color.green : Color.white)
    }
}

/// Songs downloading in a batch: what is being saved and how many are in.
struct DownloadBatchLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DownloadBatchAttributes.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    icon.font(.title2)
                    Text(context.state.title).font(.subheadline.bold()).lineLimit(1)
                    Spacer(minLength: 8)
                    count(context.state).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
                bar(context.state)
            }
            .padding(16)
            .background(.ultraThinMaterial)
            .widgetURL(downloadsURL)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { icon.font(.title2).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.title).font(.subheadline.bold()).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    count(context.state).font(.subheadline.monospacedDigit()).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    bar(context.state).padding(.horizontal, 8).padding(.bottom, 4)
                }
            } compactLeading: {
                icon
            } compactTrailing: {
                count(context.state).font(.caption2.monospacedDigit())
            } minimal: {
                icon
            }
            .widgetURL(downloadsURL)
        }
    }

    private var icon: some View {
        Image(systemName: "arrow.down.circle").foregroundStyle(NowPlayingSnapshot.accent)
    }

    private func count(_ state: DownloadBatchAttributes.ContentState) -> some View {
        Text(verbatim: "\(state.done)/\(state.total)")
    }

    private func bar(_ state: DownloadBatchAttributes.ContentState) -> some View {
        ProgressView(value: Double(state.done), total: Double(max(state.total, 1)))
            .progressViewStyle(.linear)
            .tint(NowPlayingSnapshot.accent)
    }
}
