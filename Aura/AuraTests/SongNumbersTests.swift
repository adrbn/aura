import Foundation
import Testing
@testable import Aura

/// Navidrome 0.65 gives the songs new ids: the ones this device keeps have to follow.
@Suite("Songs under new ids")
struct SongNumbersTests {
    private func song(_ id: String, album: String = "a", track: Int = 1, title: String = "Song", size: Int = 10) throws -> Song {
        try JSONDecoder().decode(Song.self, from: JSONSerialization.data(withJSONObject:
            ["id": id, "title": title, "albumId": album, "track": track, "size": size] as [String: Any]))
    }

    @Test("a song is found again by its place on its album")
    func follows() throws {
        let moved = SongNumbers.moved([try song("old")], to: [try song("new"), try song("other", track: 2)])
        #expect(moved.mapValues(\.id) == ["old": "new"])
    }

    @Test("two songs at the same place are told apart by their size")
    func sameplace() throws {
        let there = [try song("x", size: 1), try song("y", size: 2)]
        #expect(SongNumbers.moved([try song("old", size: 2)], to: there)["old"]?.id == "y")
        #expect(SongNumbers.moved([try song("old", size: 3)], to: there).isEmpty)
    }

    @Test("a song still listed, imported or from another album is left alone")
    func untouched() throws {
        #expect(SongNumbers.moved([try song("new")], to: [try song("new")]).isEmpty)
        #expect(SongNumbers.moved([try song("local:1")], to: [try song("new")]).isEmpty)
        #expect(SongNumbers.moved([try song("old", album: "b")], to: [try song("new")]).isEmpty)
    }

    @Test("what is already kept under the new id wins")
    func renumbered() {
        #expect(["old": 1, "same": 2].renumbered(["old": "new"]) == ["new": 1, "same": 2])
        #expect(["old": 1, "new": 3].renumbered(["old": "new"]) == ["new": 3])
    }
}
