import Foundation
import Testing
@testable import Aura

/// The language of a song: from its words, then its artist, then its title.
@Suite("Song language")
struct SongLanguageTests {
    private static let czech = "[00:01.00]Dnes ráno jsem vstal a šel jsem do města koupit čerstvý chléb\n"
        + "[00:05.00]Potom jsem potkal starého kamaráda a povídali jsme si celé odpoledne"

    private func song(_ id: String, _ title: String, _ artist: String, album: String = "") throws -> Song {
        try JSONDecoder().decode(Song.self, from: JSONSerialization.data(withJSONObject:
            ["id": id, "title": title, "artist": artist, "album": album]))
    }

    @Test("the words tell it, whatever the title")
    func words() {
        #expect(SongLanguage.sung(Self.czech) == "cs")
        #expect(SongLanguage.sung("La la la") == nil)
    }

    @Test("a short Latin title tells nothing, a script of its own does")
    func titles() {
        #expect(SongLanguage.titled("Cesta", album: "Inzerát") == nil)
        #expect(SongLanguage.titled("夜に駆ける", album: "THE BOOK") == "ja")
    }

    @Test("a song without words follows its artist, not a title in another script")
    func artist() throws {
        var kept = SongLanguages.Kept()
        kept.hear(try song("1", "Dobrý den", "Kryštof"), words: Self.czech)
        let others = [try song("2", "Cesta", "Kryštof feat. Tomáš Klus"), try song("3", "夜に駆ける", "Kryštof"), try song("4", "Cesta", "Nobody")]
        kept.guess(others)
        #expect(others.map { kept.codes[$0.id] } == ["cs", "ja", ""])
        // One song is enough for the menu when its words told it; a guess has to come back.
        #expect(kept.languages(of: others) == [])
        #expect(kept.languages(of: others + [try song("1", "Dobrý den", "Kryštof")]) == ["cs"])
    }

    @Test("a song not told at first is told once its words show")
    func later() throws {
        var kept = SongLanguages.Kept()
        let cesta = try song("2", "Cesta", "Kryštof")
        kept.guess([cesta])
        #expect(kept.codes["2"] == "")
        kept.hear(cesta, words: Self.czech)
        #expect(kept.codes["2"] == "cs")
    }

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("an update keeps the languages told before it")
    func update() throws {
        let folder = try folder()
        try JSONEncoder().encode(["1": "it", "2": ""]).write(to: folder.appendingPathComponent("SongLanguages.json"))
        #expect(SongLanguages(folder: folder).kept.codes == ["1": "it", "2": ""])
    }

    @Test("a large library shows as it goes, and nothing asked meanwhile is lost")
    @MainActor func together() async throws {
        let languages = SongLanguages(folder: try folder())
        let many = try (0..<4500).map { try song("m\($0)", "夜に駆ける", "A") }
        let others = try (0..<10).map { try song("o\($0)", "Сегодня хорошая погода в Москве", "B") }
        languages.detect(many)
        languages.detect(others)
        languages.detect([try song("one", "안녕하세요", "C")])
        var steps: Set<Int> = []
        // Two minutes at most: thirty seconds fell short with another build on the Mac.
        for _ in 0..<2400 where languages.kept.codes.count < 4511 {
            steps.insert(languages.kept.codes.count)
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(languages.kept.codes["one"] == "ko")
        #expect(languages.kept.codes["o9"] == "ru")
        #expect(languages.kept.codes["m4499"] == "ja")
        #expect(steps.contains { $0 > 1 && $0 < 4500 })
    }
}
