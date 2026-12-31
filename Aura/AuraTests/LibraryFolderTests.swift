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

    /// Without "Report Real Path", Navidrome's own API says where the files are (#99).
    @Test func navidromePathsAreMadeWhole() throws {
        let songs = try JSONDecoder().decode([NavidromeSongPath].self, from: Data("""
        [{"id":"1","path":"Rock/a.mp3","libraryPath":"/music"},
         {"id":"2","path":"Rock/b.mp3","libraryPath":"/music/"},
         {"id":"3","path":"Rock/c.mp3"}]
        """.utf8))
        #expect(songs.map(\.full) == ["/music/Rock/a.mp3", "/music/Rock/b.mp3", "/Rock/c.mp3"])
        let made = try JSONDecoder().decode(Song.self, from: Data(#"{"id":"1","title":"A","path":"Artist/Album/A.mp3"}"#.utf8))
        #expect(!LibraryFolderTree.hasRealPaths([made]))
        var real = made
        real.path = songs[0].full
        #expect(LibraryFolderTree.hasRealPaths([real]))
    }

    @Test func keptSongsComeBackWhole() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let one = try JSONDecoder().decode(Song.self, from: Data(#"{"id":"0","title":"Line\nbreak","path":"A/B.flac"}"#.utf8))
        let songs = (0..<1201).map { n in var song = one; song.path = "A/\(n).flac"; return song }
        #expect(KeptFolderSongs.read(from: file) == nil)
        for stamp in ["scan 1", nil] {
            try KeptFolderSongs.write(songs, stamp: stamp, to: file)
            let kept = try #require(KeptFolderSongs.read(from: file))
            #expect(kept.stamp == stamp)
            #expect(kept.songs.map(\.path) == songs.map(\.path))
            #expect(kept.songs.last?.title == "Line\nbreak")
        }
        // What an earlier build kept, in one piece, is read again from the server.
        try Data(#"{"stamp":"scan 1","songs":[]}"#.utf8).write(to: file)
        #expect(KeptFolderSongs.read(from: file) == nil)
    }
}
