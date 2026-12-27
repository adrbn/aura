import Foundation

/// Reads an AutoEq "ParametricEQ.txt" (the Equalizer APO format):
///
///     Preamp: -6.2 dB
///     Filter 1: ON LSC Fc 105 Hz Gain -2.3 dB Q 0.70
///     Filter 2: ON PK Fc 300 Hz Gain 1.5 dB Q 1.41
///
/// The preamp becomes the curve's preamp; filters switched OFF, or of a type the
/// equalizer can't play, are left out.
enum AutoEqParser {
    /// nil when the text holds no filter to play.
    static func parse(_ text: String) -> EQCurve? {
        var preamp: Float = 0
        var bands: [EQBand] = []
        for line in text.components(separatedBy: .newlines) {
            let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let first = words.first?.lowercased() else { continue }
            if first == "preamp:", let value = words.dropFirst().first.flatMap({ Float($0) }) {
                preamp = value
            } else if first.hasPrefix("filter"), let band = band(from: words) {
                bands.append(band)
            }
        }
        return bands.isEmpty ? nil : EQCurve(preamp: preamp, bands: bands)
    }

    /// A file's text and a name for its profile: the file name less AutoEq's suffix.
    static func read(_ url: URL) -> (name: String, text: String)? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let name = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "ParametricEQ", with: "")
            .trimmingCharacters(in: .whitespaces)
        return (name, text)
    }

    private static func band(from words: [String]) -> EQBand? {
        let upper = words.map { $0.uppercased() }
        guard upper.contains("ON") else { return nil }
        let kind: EQBand.Kind
        if upper.contains(where: { ["PK", "PEQ"].contains($0) }) {
            kind = .peak
        } else if upper.contains(where: { ["LSC", "LS", "LSQ"].contains($0) }) {
            kind = .lowShelf
        } else if upper.contains(where: { ["HSC", "HS", "HSQ"].contains($0) }) {
            kind = .highShelf
        } else {
            return nil
        }
        func value(after key: String) -> Float? {
            guard let i = upper.firstIndex(of: key), i + 1 < words.count else { return nil }
            return Float(words[i + 1])
        }
        guard let frequency = value(after: "FC"), frequency > 0,
              let gain = value(after: "GAIN") else { return nil }
        // A shelf given by slope rather than Q plays at the usual 0.71.
        let q = value(after: "Q").flatMap { $0 > 0 ? $0 : nil } ?? (kind == .peak ? 1.41 : 0.71)
        return EQBand(kind: kind, frequency: frequency, gain: gain, q: q)
    }
}

/// AutoEq's own list of measured headphones, from its repository, so a profile is picked by
/// name in the app instead of fetched by hand from autoeq.app.
enum AutoEqCatalog {
    struct Entry: Identifiable, Hashable {
        let name: String
        /// Who measured it, as the list words it ("crinacle on 711").
        let source: String
        /// The result's folder, relative to `results/`, already percent-encoded.
        let path: String
        var id: String { path }
    }

    private static let base = "https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results/"
    private static var cacheURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("autoeq-index.md")
    }

    /// The whole list: read from the cache when it is under a week old, else fetched again.
    static func entries() async throws -> [Entry] {
        if let url = cacheURL,
           let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
           Date().timeIntervalSince(date) < 7 * 86_400,
           let text = try? String(contentsOf: url, encoding: .utf8) {
            return parseIndex(text)
        }
        let (data, _) = try await URLSession.shared.data(from: URL(string: base + "INDEX.md")!)
        if let url = cacheURL { try? data.write(to: url, options: .atomic) }
        return parseIndex(String(decoding: data, as: UTF8.self))
    }

    /// Lines of the form `- [Name](./source/rig/Name) by crinacle on 711`.
    static func parseIndex(_ text: String) -> [Entry] {
        text.split(separator: "\n").compactMap { line in
            guard line.hasPrefix("- ["),
                  let close = line.range(of: "]("),
                  let end = line.range(of: ")", range: close.upperBound..<line.endIndex) else { return nil }
            let name = String(line[line.index(line.startIndex, offsetBy: 3)..<close.lowerBound])
            var path = String(line[close.upperBound..<end.lowerBound])
            if path.hasPrefix("./") { path.removeFirst(2) }
            var source = line[end.upperBound...].trimmingCharacters(in: .whitespaces)
            if source.hasPrefix("by ") { source.removeFirst(3) }
            return Entry(name: name, source: source, path: path)
        }
    }

    /// The entry's ParametricEQ.txt, read into a curve.
    static func curve(for entry: Entry) async throws -> EQCurve? {
        let file = (entry.path.split(separator: "/").last.map(String.init) ?? "") + "%20ParametricEQ.txt"
        guard let url = URL(string: base + entry.path + "/" + file) else { return nil }
        let (data, _) = try await URLSession.shared.data(from: url)
        return AutoEqParser.parse(String(decoding: data, as: UTF8.self))
    }

    #if DEBUG
    static func selfTest() {
        let e = parseIndex("# Index\n- [Apple Airpods Pro 2](./Harpo/in-ear/Apple%20Airpods%20Pro%202) by Harpo\n")
        assert(e.count == 1 && e[0].name == "Apple Airpods Pro 2" && e[0].source == "Harpo"
               && e[0].path == "Harpo/in-ear/Apple%20Airpods%20Pro%202")
    }
    #endif
}
