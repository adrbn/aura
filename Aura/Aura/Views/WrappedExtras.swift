#if os(iOS)
import SwiftUI
import CoreMotion

/// What the story looks up while it plays: the least known of the artists the listener
/// played most, by their fans on Deezer. `nil` while looking.
@Observable @MainActor
final class WrappedExtras {
    struct Confidential { let name: String; let fans: Int; let plays: Int; let picture: URL? }

    /// Looked up and none found: the slide is stepped over.
    var confidentialDone = false
    var confidential: Confidential?

    func load(stats: ListeningStats) async {
        // Not the number one: this slide comes first and would give them away.
        let candidates = stats.topArtists.prefix(15).dropFirst().filter { $0.plays >= 5 }
        var found: [Confidential] = []
        await withTaskGroup(of: Confidential?.self) { group in
            for artist in candidates {
                group.addTask { await Self.deezer(artist.name).map { Confidential(name: artist.name, fans: $0.fans, plays: artist.plays, picture: $0.picture) } }
            }
            for await c in group { if let c { found.append(c) } }
        }
        // The least followed, and only when it is a real secret next to the rest.
        if let least = found.min(by: { $0.fans < $1.fans }), let most = found.max(by: { $0.fans < $1.fans }),
           found.count >= 3, least.fans * 10 <= most.fans {
            confidential = least
        }
        confidentialDone = true
    }

    private struct DeezerSearch: Decodable {
        struct Artist: Decodable { let name: String; let nb_fan: Int?; let picture_xl: String? }
        let data: [Artist]?
    }

    /// Fans of the artist with exactly this name on Deezer.
    nonisolated private static func deezer(_ name: String) async -> (fans: Int, picture: URL?)? {
        var parts = URLComponents(string: "https://api.deezer.com/search/artist")!
        parts.queryItems = [URLQueryItem(name: "q", value: name), URLQueryItem(name: "limit", value: "5")]
        guard let url = parts.url, let (data, _) = try? await URLSession.shared.data(from: url),
              let hit = (try? JSONDecoder().decode(DeezerSearch.self, from: data))?.data?
                .first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }),
              let fans = hit.nb_fan else { return nil }
        return (fans, hit.picture_xl.flatMap(URL.init(string:)))
    }
}

/// The phone's tilt, read sixty times a second while something shows it.
@Observable @MainActor
final class TiltReader {
    var x: Double = 0
    var y: Double = 0
    private let manager = CMMotionManager()

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1 / 60
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let g = motion?.gravity else { return }
            // Held upright the phone reads gravity y near -1: that pose is the rest point.
            self.x = max(-1, min(1, g.x * 1.6))
            self.y = max(-1, min(1, (g.y + 0.75) * 1.6))
        }
    }

    func stop() { manager.stopDeviceMotionUpdates() }
}

/// A card that leans a few degrees with the phone, light sliding across it like a print.
private struct TiltShine: ViewModifier {
    let cornerRadius: CGFloat
    @State private var tilt = TiltReader()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let x = reduceMotion ? 0 : tilt.x, y = reduceMotion ? 0 : tilt.y
        content
            .overlay {
                // A thin rainbow film, like a holographic print, sliding the other way.
                LinearGradient(stops: [.init(color: .clear, location: 0.3),
                                       .init(color: Color(red: 1, green: 0.44, blue: 0.85), location: 0.39),
                                       .init(color: Color(red: 0.5, green: 0.9, blue: 1), location: 0.45),
                                       .init(color: Color(red: 0.66, green: 1, blue: 0.54), location: 0.51),
                                       .init(color: Color(red: 1, green: 0.88, blue: 0.48), location: 0.57),
                                       .init(color: .clear, location: 0.66)],
                               startPoint: UnitPoint(x: -0.8 - x * 0.9, y: -0.8 - y * 0.9),
                               endPoint: UnitPoint(x: 1.8 - x * 0.9, y: 1.8 - y * 0.9))
                    .blendMode(.colorDodge)
                    .opacity(0.2)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                    .allowsHitTesting(false)
            }
            .overlay {
                // A soft band of light that crosses as the phone turns.
                LinearGradient(stops: [.init(color: .clear, location: 0.3),
                                       .init(color: .white.opacity(0.22), location: 0.5),
                                       .init(color: .clear, location: 0.7)],
                               startPoint: UnitPoint(x: -0.6 + x * 0.8, y: -0.6 + y * 0.8),
                               endPoint: UnitPoint(x: 1.6 + x * 0.8, y: 1.6 + y * 0.8))
                    .blendMode(.plusLighter)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                    .allowsHitTesting(false)
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.05)],
                                                 startPoint: UnitPoint(x: 0.5 - x, y: -y), endPoint: UnitPoint(x: 0.5 + x, y: 1 + y)),
                                  lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .rotation3DEffect(.degrees(y * -7), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
            .rotation3DEffect(.degrees(x * 7), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            .animation(.interactiveSpring(response: 0.25, dampingFraction: 0.9), value: x)
            .animation(.interactiveSpring(response: 0.25, dampingFraction: 0.9), value: y)
            .onAppear { tilt.start() }
            .onDisappear { tilt.stop() }
    }
}

extension View {
    func tiltShine(cornerRadius: CGFloat) -> some View { modifier(TiltShine(cornerRadius: cornerRadius)) }
}
#endif
