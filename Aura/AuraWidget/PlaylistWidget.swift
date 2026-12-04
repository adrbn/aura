import AppIntents
import SwiftUI
import WidgetKit

/// Home Screen widget: one playlist of your choosing, ready to play. The app writes the
/// playlist list to the App Group; the extension never holds server credentials.
struct PlaylistWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: PlaylistWidgetStore.widgetKind,
            intent: PlaylistWidgetConfigurationIntent.self,
            provider: PlaylistWidgetProvider()
        ) { entry in
            PlaylistWidgetView(entry: entry)
        }
        .configurationDisplayName("Playlist")
        .description("One of your playlists, ready to play.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct PlaylistWidgetEntry: TimelineEntry {
    let date: Date
    let configuration: PlaylistWidgetConfigurationIntent
    let playlist: PlaylistWidgetItem?
}

struct PlaylistWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PlaylistWidgetEntry {
        PlaylistWidgetEntry(date: .now, configuration: PlaylistWidgetConfigurationIntent(), playlist: .sample)
    }

    func snapshot(for configuration: PlaylistWidgetConfigurationIntent, in context: Context) async -> PlaylistWidgetEntry {
        if context.isPreview {
            return PlaylistWidgetEntry(date: .now, configuration: configuration, playlist: .sample)
        }
        return entry(for: configuration)
    }

    func timeline(for configuration: PlaylistWidgetConfigurationIntent, in context: Context) async -> Timeline<PlaylistWidgetEntry> {
        Timeline(entries: [entry(for: configuration)], policy: .never)
    }

    private func entry(for configuration: PlaylistWidgetConfigurationIntent) -> PlaylistWidgetEntry {
        let playlist: PlaylistWidgetItem?
        if let chosen = configuration.playlist {
            let cached = PlaylistWidgetStore.load()
            if let current = cached.first(where: { $0.id == chosen.id }) {
                playlist = current
            } else if !PlaylistWidgetStore.hasCache {
                // Before the app has written its list, the configuration still carries
                // enough to draw the widget.
                playlist = PlaylistWidgetItem(id: chosen.id, name: chosen.name, songCount: chosen.songCount)
            } else {
                // Deleted from the server since it was chosen.
                playlist = nil
            }
        } else {
            playlist = nil
        }
        return PlaylistWidgetEntry(date: .now, configuration: configuration, playlist: playlist)
    }
}

struct PlaylistWidgetView: View {
    let entry: PlaylistWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let playlist = entry.playlist {
                if family == .systemMedium {
                    medium(playlist)
                } else {
                    small(playlist)
                }
            } else {
                emptyState
            }
        }
        .containerBackground(for: .widget) {
            PlaylistWidgetBackground(name: entry.playlist?.name)
        }
    }

    private func small(_ playlist: PlaylistWidgetItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                PlaylistWidgetCover(name: playlist.name, size: 54)
                Spacer(minLength: 0)
                PlaylistPlayButton(playlist: playlist, style: .circle)
            }
            Spacer(minLength: 6)
            Text(playlist.name)
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Text(playlist.detail)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func medium(_ playlist: PlaylistWidgetItem) -> some View {
        HStack(spacing: 14) {
            PlaylistWidgetCover(name: playlist.name, size: 96)
            VStack(alignment: .leading, spacing: 3) {
                Text("Playlist")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.55))
                Text(playlist.name)
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                Text(playlist.detail)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                Spacer(minLength: 4)
                PlaylistPlayButton(playlist: playlist, style: .capsule)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "music.note.list")
                .font(.title2)
                .foregroundStyle(NowPlayingSnapshot.accent)
            Spacer(minLength: 0)
            Text(entry.configuration.playlist == nil ? "Choose a playlist" : "Playlist unavailable")
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .lineLimit(2)
            Text(entry.configuration.playlist == nil
                 ? "Edit this widget to pick one."
                 : "Open Aura to refresh your playlists.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct PlaylistPlayButton: View {
    enum Style {
        case circle
        case capsule
    }

    let playlist: PlaylistWidgetItem
    let style: Style

    var body: some View {
        Button(intent: PlayPlaylistWidgetIntent(playlistID: playlist.id, playlistName: playlist.name)) {
            switch style {
            case .circle:
                Image(systemName: "play.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(NowPlayingSnapshot.accent, in: Circle())
            case .capsule:
                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 12, weight: .bold))
                    Text("Play")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(NowPlayingSnapshot.accent, in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play \(playlist.name)")
    }
}

private struct PlaylistWidgetCover: View {
    let name: String
    let size: CGFloat

    var body: some View {
        ZStack {
            LinearGradient(
                colors: PlaylistWidgetPalette.colors(for: name),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Image(systemName: "music.note.list")
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(.white.opacity(0.28))
                .rotationEffect(.degrees(-10))
                .offset(x: size * 0.10, y: -size * 0.08)

            LinearGradient(
                colors: [.clear, .black.opacity(0.38)],
                startPoint: .center,
                endPoint: .bottom
            )

            VStack {
                Spacer(minLength: 0)
                HStack {
                    Text(monogram)
                        .font(.system(size: size * 0.15, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                }
            }
            .padding(size * 0.09)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.12, style: .continuous))
    }

    private var monogram: String {
        let initials = name.split(separator: " ").prefix(2).map { String($0.prefix(1)) }.joined()
        return initials.isEmpty ? "♪" : initials.uppercased()
    }
}

private struct PlaylistWidgetBackground: View {
    let name: String?

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07)
            if let name {
                let colors = PlaylistWidgetPalette.colors(for: name)
                LinearGradient(
                    colors: [colors[0].opacity(0.30), colors[1].opacity(0.16), .clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Circle()
                    .fill(colors[0].opacity(0.28))
                    .frame(width: 170, height: 170)
                    .blur(radius: 55)
                    .offset(x: 65, y: -55)
            }
        }
    }
}

/// The same name-seeded gradient Aura uses for playlists without server artwork, so the
/// widget's cover matches the one in the app.
enum PlaylistWidgetPalette {
    static func colors(for seed: String) -> [Color] {
        let hue = Double(stableHash(seed) % 360) / 360.0
        return [
            Color(hue: hue, saturation: 0.72, brightness: 0.82),
            Color(hue: (hue + 0.09).truncatingRemainder(dividingBy: 1), saturation: 0.85, brightness: 0.62)
        ]
    }

    private static func stableHash(_ s: String) -> Int {
        var h = 5381
        for b in s.lowercased().utf8 { h = ((h &* 33) &+ Int(b)) & 0x7fffffff }
        return h
    }
}

#Preview(as: .systemSmall) {
    PlaylistWidget()
} timeline: {
    PlaylistWidgetEntry(date: .now, configuration: PlaylistWidgetConfigurationIntent(), playlist: .sample)
    PlaylistWidgetEntry(date: .now, configuration: PlaylistWidgetConfigurationIntent(), playlist: nil)
}

#Preview(as: .systemMedium) {
    PlaylistWidget()
} timeline: {
    PlaylistWidgetEntry(date: .now, configuration: PlaylistWidgetConfigurationIntent(), playlist: .sample)
}
