import Foundation

/// Lyrics timed by hand on this device, one `.lrc` per song. They come before every other
/// source, so a song synced once stays synced; going back to the original is removing it.
enum LyricsOverrides {
    struct Line {
        let time: TimeInterval
        let text: String
        /// Each word's start, when the lyrics had them: kept, moved with their line.
        var words: [LyricWord]? = nil
    }

    private static var folder: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        let folder = base.appendingPathComponent("LyricsOverrides", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func file(_ songId: String) -> URL? {
        // An id can hold characters a file name can't.
        let name = songId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? songId
        return folder?.appendingPathComponent(name).appendingPathExtension("lrc")
    }

    static func lrc(for songId: String) -> String? {
        file(songId).flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    /// Every song with a timing kept on this device.
    static var songIds: [String] {
        guard let folder, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return names.filter { $0.hasSuffix(".lrc") }
            .compactMap { ($0 as NSString).deletingPathExtension.removingPercentEncoding }
    }

    static func has(_ songId: String) -> Bool {
        file(songId).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    static func save(_ lines: [Line], for songId: String) throws {
        guard let url = file(songId) else { throw CocoaError(.fileNoSuchFile) }
        try lrc(lines).write(to: url, atomically: true, encoding: .utf8)
    }

    static func renumber(_ ids: [String: String]) {
        for id in songIds {
            guard let now = ids[id], let old = file(id), let new = file(now) else { continue }
            try? FileManager.default.moveItem(at: old, to: new)
        }
    }

    static func remove(_ songId: String) {
        guard let url = file(songId) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// "[01:23.45]words", a line each — Enhanced LRC, "<01:23.45>word", where the words are
    /// timed, which Navidrome reads as well.
    static func lrc(_ lines: [Line]) -> String {
        lines.map { line in
            guard let words = line.words, !words.isEmpty else { return "[\(stamp(line.time))]\(line.text)" }
            return "[\(stamp(line.time))]" + words.map { "<\(stamp($0.start))>\($0.text)" }.joined()
        }
        .joined(separator: "\n")
    }

    /// Reads back what `lrc(_:)` writes.
    static func parse(_ lrc: String) -> [LyricsLine] {
        lrc.components(separatedBy: .newlines).compactMap { row -> LyricsLine? in
            guard let tag = row.firstMatch(of: lineTag), let time = seconds(tag.1, tag.2) else { return nil }
            let body = row[tag.range.upperBound...]
            let marks = body.matches(of: wordTag)
            guard !marks.isEmpty else {
                let text = body.trimmingCharacters(in: .whitespaces)
                return text.isEmpty ? nil : LyricsLine(time: time, text: text)
            }
            let words = marks.enumerated().compactMap { index, mark -> LyricWord? in
                let end = index + 1 < marks.count ? marks[index + 1].range.lowerBound : body.endIndex
                guard let start = seconds(mark.1, mark.2) else { return nil }
                return LyricWord(id: index, text: String(body[mark.range.upperBound..<end]), start: start)
            }
            let text = words.map(\.text).joined().trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? nil : LyricsLine(time: time, text: text, words: words)
        }
    }

    private nonisolated(unsafe) static let lineTag = /^\[(\d+):(\d+(?:\.\d+)?)\]/
    private nonisolated(unsafe) static let wordTag = /<(\d+):(\d+(?:\.\d+)?)>/

    private static func seconds(_ minutes: Substring, _ seconds: Substring) -> TimeInterval? {
        guard let minutes = Double(minutes), let seconds = Double(seconds) else { return nil }
        return minutes * 60 + seconds
    }

    static func stamp(_ time: TimeInterval) -> String {
        let hundredths = Int((max(0, time) * 100).rounded())
        return String(format: "%02d:%02d.%02d", hundredths / 6000, hundredths / 100 % 60, hundredths % 100)
    }
}

/// Where each line starts once some have been tapped. Lyrics already timed keep their own
/// rhythm in sections: a tapped line moves by what it measured, and so does every line after
/// it up to the next tap — a pause the lyrics didn't know about is one more tap, after it,
/// and what came before stays put. Lines above the first tap follow it too, unless they were
/// timed by hand already. Lyrics with no timing get it from the taps alone, the lines between
/// two taps spread evenly.
struct LyricsRetiming {
    let found: [TimeInterval?]
    /// Lines above the first tap keep their time: they were put right by hand before.
    var keepsLinesAbove = false
    var anchors: [Int: TimeInterval] = [:]
    /// Moves the lines no tap moves — all of them before the first — and, with no timing, the
    /// taps along with them.
    var offset: TimeInterval = 0

    var isTimed: Bool { !found.isEmpty && found.allSatisfy { $0 != nil } }

    var times: [TimeInterval?] {
        let marks = anchors.keys.sorted()
        var floor: TimeInterval = 0
        return found.indices.map { index -> TimeInterval? in
            guard let time = isTimed ? moved(index) : spread(index, marks: marks) else { return nil }
            // Never a line starting before the one above it.
            floor = max(floor, time)
            return floor
        }
    }

    /// Whether there's anything to save: lyrics with no timing need one line placed, and
    /// `savedTimes` places the rest.
    var hasChanges: Bool { isTimed ? !anchors.isEmpty || offset != 0 : !anchors.isEmpty }

    /// Every line's start, for saving. Lines no tap reached, above the first or below the
    /// last, carry on at the pace of the placed ones, so a sync by ear that made out 21
    /// lines of 34 still saves all 34.
    var savedTimes: [TimeInterval] {
        let times = self.times
        let placed = times.indices.filter { times[$0] != nil }
        guard let first = placed.first, let last = placed.last,
              let start = times[first], let end = times[last] else { return [] }
        // A typical line's length, in seconds, kept to what a sung line can be.
        let pace = min(max(last > first ? (end - start) / Double(last - first) : 3, 1.5), 6)
        return times.indices.map { index in
            if let time = times[index] { return time }
            return index < first ? max(0, start - pace * Double(first - index)) : end + pace * Double(index - last)
        }
    }

    /// How much of the song a tap moves: its line, its verse, or every line after it.
    enum Reach: Hashable { case line, verse, rest }

    /// Places a line. The lines its tap leaves alone, above it and after its reach, are held
    /// where they are.
    mutating func place(_ line: Int, at time: TimeInterval, moving reach: Reach) {
        if isTimed, reach != .rest {
            let now = times
            if line > 0, !anchors.keys.contains(where: { $0 < line }) { anchors[0] = now[0] }
            let end = reach == .line ? line + 1 : verseEnd(after: line)
            if end < found.count, !anchors.keys.contains(where: { $0 > line && $0 <= end }) { anchors[end] = now[end] }
        }
        anchors[line] = time
    }

    /// The first line of the verse after this one's. Lyrics don't mark their verses here: one
    /// ends where the pause is much longer than between most lines.
    func verseEnd(after line: Int) -> Int {
        let starts = found.compactMap { $0 }
        guard starts.count == found.count, starts.count > 2 else { return found.count }
        let pauses = zip(starts.dropFirst(), starts).map { $0 - $1 }
        let long = pauses.sorted()[pauses.count / 2] * 1.6
        return pauses.indices.dropFirst(line).first { pauses[$0] > long }.map { $0 + 1 } ?? found.count
    }

    /// The tap a line moves with: the last one at or above it, or the first below.
    func section(of index: Int) -> Int? {
        let marks = anchors.keys.sorted()
        if let above = marks.last(where: { $0 <= index }) { return above }
        return keepsLinesAbove ? nil : marks.first
    }

    /// Moves the line's section — every line, before any tap or with no timing — by `step`.
    mutating func nudge(by step: TimeInterval, at index: Int) {
        if isTimed, let mark = section(of: index), let time = anchors[mark] {
            anchors[mark] = max(0, time + step)
        } else {
            offset += step
        }
    }

    private func moved(_ index: Int) -> TimeInterval? {
        guard let time = found[index] else { return nil }
        if let tapped = anchors[index] { return tapped }
        if let mark = section(of: index), let tapped = anchors[mark], let start = found[mark] {
            return time + tapped - start
        }
        return time + offset
    }

    private func spread(_ index: Int, marks: [Int]) -> TimeInterval? {
        if let tapped = anchors[index] { return tapped + offset }
        guard let after = marks.firstIndex(where: { $0 > index }), after > 0 else { return nil }
        let (a, b) = (marks[after - 1], marks[after])
        let (start, end) = (anchors[a] ?? 0, anchors[b] ?? 0)
        return start + (end - start) * Double(index - a) / Double(b - a) + offset
    }
}

/// The words of every song whose lyrics have shown here, so Search can find a song by a
/// line of it. It only knows songs played on this device: the server can't be searched by
/// lyrics, and fetching every song's words up front would be thousands of requests.
@MainActor
final class LyricsIndex {
    static let shared = LyricsIndex()

    private struct Entry: Codable { let song: Song; let lines: [String] }
    private lazy var entries: [String: Entry] = Self.load()

    private nonisolated static var file: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("lyrics-index.json")
    }

    private nonisolated static func load() -> [String: Entry] {
        guard let file, let data = try? Data(contentsOf: file) else { return [:] }
        return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }

    func add(_ song: Song, lines: [LyricsLine]) {
        guard !song.isPreview else { return }
        let texts = lines.map(\.text).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        #if os(iOS)
        SongLanguages.shared.learn(song, words: texts.joined(separator: "\n"))
        #endif
        guard !texts.isEmpty, entries[song.id]?.lines != texts else { return }
        entries[song.id] = Entry(song: song, lines: texts)
        save()
    }

    /// Every song kept here with its words, read off the main thread.
    nonisolated static func keptWords() -> [(song: Song, words: String)] {
        load().values.map { ($0.song, $0.lines.joined(separator: "\n")) }
    }

    func renumber(_ moved: [String: Song]) {
        entries = entries.renumbered(moved.mapValues(\.id))
        for song in moved.values { if let entry = entries[song.id] { entries[song.id] = Entry(song: song, lines: entry.lines) } }
        save()
    }

    // ponytail: rewrites the whole file per new song; split it if it ever grows past a few MB.
    private func save() {
        if let file = Self.file, let data = try? JSONEncoder().encode(entries) { try? data.write(to: file, options: .atomic) }
    }

    /// Songs with a line holding the query, accents and case aside, and that line.
    func search(_ query: String, limit: Int = 20) -> [(song: Song, line: String)] {
        let q = SongQuery.fold(query)
        guard q.count >= 3 else { return [] }
        var out: [(song: Song, line: String)] = []
        for entry in entries.values {
            if let line = entry.lines.first(where: { SongQuery.fold($0).contains(q) }) {
                out.append((entry.song, line))
                if out.count == limit { break }
            }
        }
        return out.sorted { $0.song.title < $1.song.title }
    }
}
