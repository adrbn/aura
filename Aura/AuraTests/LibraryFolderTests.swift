import Foundation
import Testing
@testable import Aura

/// The folder tree built from the songs' paths.
@Suite("Library folders")
struct LibraryFolderTests {
    private func contents(_ paths: [String]) throws -> LibraryFolderContents {
        var tree = LibraryFolderTree()
        for path in paths {
            try tree.insert(JSONDecoder().decode(Song.self, from: JSONSerialization.data(withJSONObject:
                ["id": path, "title": path, "path": path])))
        }
        return tree.top.contents(sourceID: 1)
    }

    @Test("the folders every song shares are passed over")
    func startsAtTheTop() throws {
        let top = try contents(["/mnt/music/B/1.flac", "/mnt/music/A/Album/2.flac"])
        #expect(top.folders.map(\.name) == ["A", "B"])
        #expect(top.songs.isEmpty)
    }

    @Test("a folder with songs of its own is not passed over")
    func stopsAtSongs() throws {
        let top = try contents(["/music/loose.flac", "/music/A/1.flac"])
        #expect(top.folders.map(\.name) == ["A"])
        #expect(top.songs.count == 1)
    }

    @Test("a library in one folder opens on its songs")
    func oneFolder() throws {
        let top = try contents(["/music/1.flac", "/music/2.flac"])
        #expect(top.folders.isEmpty)
        #expect(top.songs.count == 2)
    }
}
