import SwiftUI
import WidgetKit

/// Aura on the watch face and in the Smart Stack. A tap opens the player.
@main
struct AuraWatchFace: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AuraWatchFace", provider: FaceProvider()) { entry in
            FaceView(face: entry.face)
                .containerBackground(Color(white: 0.07), for: .widget)
        }
        .configurationDisplayName("Now Playing")
        .description("The song playing in Aura.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

struct FaceEntry: TimelineEntry {
    let date: Date
    var face: WatchFace?
    /// Playing brings the card up in the Smart Stack.
    var relevance: TimelineEntryRelevance? { .init(score: face?.isPlaying == true ? 10 : 0) }
}

struct FaceProvider: TimelineProvider {
    func placeholder(in context: Context) -> FaceEntry { FaceEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (FaceEntry) -> Void) {
        completion(entries().first ?? FaceEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FaceEntry>) -> Void) {
        // The watch app asks for a new one with each song: nothing to come back for.
        completion(Timeline(entries: entries(), policy: .never))
    }

    private func entries() -> [FaceEntry] {
        guard let face = WatchFace.current, face.expires > .now else { return [FaceEntry(date: .now)] }
        return [FaceEntry(date: .now, face: face), FaceEntry(date: face.expires)]
    }
}

private struct FaceView: View {
    @Environment(\.widgetFamily) private var family
    let face: WatchFace?

    var body: some View {
        switch family {
        case .accessoryRectangular:
            FaceCard(face: face)
        case .accessoryInline:
            Label { Text(verbatim: face?.title ?? "Aura") } icon: { Image(systemName: "music.note") }
        case .accessoryCorner:
            FaceCover(face: nil)
                .widgetAccentable()
                .widgetLabel { Text(verbatim: face?.title ?? "Aura") }
        default:
            ZStack {
                AccessoryWidgetBackground()
                FaceRound(face: face).widgetAccentable(face == nil)
            }
        }
    }
}
