#if os(iOS)
import SwiftUI
import CoreMotion

/// What the story looks up while it plays: the playlists the period's plays came from,
/// and where the top artists come from. `nil` while looking, empty when there is nothing.
@Observable @MainActor
final class WrappedExtras {
    struct PlaylistPlays: Identifiable { let id: String; let name: String; let plays: Int; let songId: String? }
    struct Country: Identifiable { var id: String { code }; let code: String; let artists: [String] }

    var playlists: [PlaylistPlays]?
    var countries: [Country]?

    func load(stats: ListeningStats) async {
        let plays = PlayHistory.shared.allPlays(serverId: ServerManager.shared.currentServer?.id.uuidString).filter { stats.period.contains($0.playedAt) }
        var count: [String: Int] = [:]
        for p in plays { count[p.songId, default: 0] += 1 }
        async let lists: Void = loadPlaylists(count: count)
        async let places: Void = loadCountries(artists: stats.topArtists.prefix(10).map(\.name))
        _ = await (lists, places)
    }

    /// Each playlist scored by the plays of its songs this period: the ones you lived in.
    private func loadPlaylists(count: [String: Int]) async {
        guard let server = ServerManager.shared.currentServer,
              let all = try? await SubsonicClient.shared.getPlaylists(server: server) else { playlists = []; return }
        // ponytail: 40 most recently changed, one request each; enough for a top three.
        let recent = all.sorted { ($0.changed ?? "") > ($1.changed ?? "") }.prefix(40)
        var scored: [PlaylistPlays] = []
        for list in recent {
            guard let full = try? await SubsonicClient.shared.getPlaylist(server: server, id: list.id) else { continue }
            let songs = full.entry ?? []
            let total = songs.reduce(0) { $0 + (count[$1.id] ?? 0) }
            let top = songs.max { (count[$0.id] ?? 0) < (count[$1.id] ?? 0) }?.id
            if total >= 5 { scored.append(.init(id: list.id, name: list.name, plays: total, songId: top)) }
        }
        playlists = Array(scored.sorted { $0.plays > $1.plays }.prefix(3))
    }

    /// MusicBrainz asks for a second between calls; the phone keeps each answer.
    private func loadCountries(artists: [String]) async {
        var byCode: [String: [String]] = [:]
        for name in artists {
            let cached = UserDefaults.standard.string(forKey: "mbCountry." + name.lowercased()) != nil
            if let code = await MusicBrainzService.shared.artistCountry(name: name),
               code.count == 2, !code.hasPrefix("X") {
                byCode[code, default: []].append(name)
            }
            if !cached { try? await Task.sleep(for: .milliseconds(1100)) }
        }
        countries = byCode.map { Country(code: $0.key, artists: $0.value) }
            .sorted { $0.artists.count > $1.artists.count }
    }

    static func flag(_ code: String) -> String {
        String(String.UnicodeScalarView(code.uppercased().unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }))
    }
}

/// Where the top artists come from, one line per country with its flag.
struct PassportView: View {
    let countries: [WrappedExtras.Country]
    var onPick: (WrappedExtras.Country) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(countries.prefix(6).enumerated()), id: \.element.id) { i, c in
                HStack(alignment: .top, spacing: 14) {
                    Text(verbatim: WrappedExtras.flag(c.code)).font(.system(size: 40))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: Locale.current.localizedString(forRegionCode: c.code) ?? c.code)
                            .font(.title3.weight(.bold))
                        Text(verbatim: c.artists.formatted(.list(type: .and))).font(.subheadline)
                            .foregroundStyle(.white.opacity(0.7)).lineLimit(2)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    UISelectionFeedbackGenerator().selectionChanged()
                    onPick(c)
                }
                .riseIn(0.3 + Double(i) * 0.25)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
