import Foundation
import Testing
import UIKit
@testable import Aura

struct RailMarksTests {
    @Test func datesGoByMonthThenByYear() {
        let few = RailMarks.dates(["2026-12-20T10:00:00Z", "2025-12-01T10:00:00Z", nil])
        #expect(few == ["2026-12", "2025-12", "#"])
        let many = (0..<40).map { String(format: "%04d-%02d-01", 2020 + $0 / 12, $0 % 12 + 1) }
        #expect(Set(RailMarks.dates(many)) == ["2020", "2021", "2022", "2023"])
    }

    @Test func eachMarkStartsAtItsFirstRow() {
        let rail = RailMarks(["2026-12", "2026-12", "2025-12", "A"], minimum: 0)
        #expect(rail.starts == [0, 2, 3])
        // Two Decembers read the same: the rail tells them apart by place.
        #expect(rail.titles[0] == rail.titles[1] && rail.titles[2] == "A")
        #expect(RailMarks(["A", "B"]).titles.isEmpty)
    }

    /// The server's sort names decide, for the album and for its artist (#93).
    @Test func albumsSortOnTheServersNames() throws {
        let albums = try [#"{"id":"1","name":"The Wall","sortName":"wall","artist":"The Zombies","artistId":"z"}"#,
                          #"{"id":"2","name":"Thriller","artist":"Abba","artistId":"a"}"#,
                          #"{"id":"3","name":"Zoo","sortName":"","artist":"The Beatles","artistId":"b"}"#]
            .map { try JSONDecoder().decode(Album.self, from: Data($0.utf8)) }
        let keys = ["z": "zombies", "a": "Abba", "b": "beatles"]
        #expect(LibraryIndex.sorted(albums, by: "alphabeticalByName").map(\.id) == ["2", "1", "3"])
        #expect(LibraryIndex.sorted(albums, by: "alphabeticalByArtist", artists: keys).map(\.id) == ["2", "3", "1"])
        #expect(AlphabetIndex.key(for: albums[0].sortKey) == "W")
    }
}

struct PlaylistSortTests {
    private func song(_ id: String, _ title: String) throws -> Song {
        try JSONDecoder().decode(Song.self, from: Data(#"{"id":"\#(id)","title":"\#(title)"}"#.utf8))
    }

    @Test func sortedRowsKeepTheirPlaceInThePlaylist() throws {
        // "b" is in it twice: each copy keeps its own place, or removing one takes the other.
        let songs = [try song("c", "Cedar"), try song("b", "Birch"), try song("a", "Alder"), try song("b", "Birch")]
        let byTitle = SongSortOrder.rows(songs, by: .title, ascending: true)
        #expect(byTitle.map(\.element.id) == ["a", "b", "b", "c"])
        #expect(byTitle.first?.offset == 2 && byTitle.last?.offset == 0)
        #expect(Set(byTitle.map(\.offset)) == [0, 1, 2, 3])
        #expect(byTitle.allSatisfy { songs[$0.offset].id == $0.element.id })
        #expect(SongSortOrder.rows(songs, by: .none, ascending: true).map(\.offset) == [0, 1, 2, 3])
        #expect(SongSortOrder.rows(songs, by: .none, ascending: false).map(\.offset).first == 3)
    }
}

struct OfflineLibraryTests {
    private func song(_ json: String) throws -> Song { try JSONDecoder().decode(Song.self, from: Data(json.utf8)) }

    private func songs() throws -> [Song] {
        [try song(#"{"id":"1","title":"Second Disc Opener","album":"Kepler","albumId":"al","artist":"Beyoncé","artistId":"b","track":1,"discNumber":2}"#),
         try song(#"{"id":"2","title":"Orbit","album":"Kepler","albumId":"al","artist":"Beyoncé • Tellier","artistId":"b","track":2,"discNumber":1,"artists":[{"id":"b","name":"Beyoncé"},{"id":"t","name":"Tellier"}],"albumArtists":[{"id":"b","name":"Beyoncé"}]}"#)]
    }

    @Test func albumsGoDiscByDiscUnderTheirOwnArtist() throws {
        let album = try #require(OfflineAlbum.group(songs()).first)
        #expect(album.songs.map(\.id) == ["2", "1"])
        #expect(album.artist == "Beyoncé" && album.artists?.map(\.id) == ["b"])
    }

    @Test func guestsGetTheirSongsOnce() throws {
        let artists = OfflineArtist.group(try songs(), portraits: ["t": "ar-t"])
        #expect(artists.map(\.name) == ["Beyoncé", "Tellier"])
        #expect(artists.map(\.songs.count) == [2, 1])
        #expect(artists.map(\.portrait) == [nil, "ar-t"])
    }

    @Test func searchForgivesAccentsTyposAndReadsAcrossFields() throws {
        let corpus = OfflineSearchCorpus(songs: try songs())
        #expect(corpus.search("beyonce").artists.map(\.id) == ["b"])
        #expect(corpus.search("orbit beyonce").songs.map(\.id) == ["2"])
        #expect(corpus.search("telier").artists.map(\.id) == ["t"])
        #expect(corpus.search("zzzzqq").isEmpty)
    }
}

struct LogoLettersTests {
    /// Opacity, 0 to 1, of the one-colour mark at a point of a 400 × 155 logo.
    private func mark(at point: CGPoint, _ draw: @escaping (CGContext) -> Void) -> Double {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let logo = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 155), format: format).image { draw($0.cgContext) }
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(ArtistLogo.lettersOnly(logo).cgImage!, in: CGRect(x: -point.x, y: point.y - 154, width: 400, height: 155))
        return Double(px[3]) / 255
    }

    @Test func whiteLettersOnTheirShadowKeepTheLetters() {
        let draw: (CGContext) -> Void = { c in
            for x in [60.0, 180, 300] {
                c.setFillColor(UIColor.black.cgColor); c.fill(CGRect(x: x - 15, y: 25, width: 60, height: 110))
                c.setFillColor(UIColor.white.cgColor); c.fill(CGRect(x: x, y: 10, width: 60, height: 110))
            }
        }
        #expect(mark(at: CGPoint(x: 90, y: 60), draw) > 0.9)
        #expect(mark(at: CGPoint(x: 52, y: 80), draw) < 0.1)
    }

    @Test func darkLettersOnABadgeKeepTheLetters() {
        let draw: (CGContext) -> Void = { c in
            c.setFillColor(UIColor.white.cgColor); c.fill(CGRect(x: 10, y: 10, width: 380, height: 135))
            c.setFillColor(UIColor.black.cgColor)
            for x in [60.0, 180, 300] { c.fill(CGRect(x: x, y: 40, width: 50, height: 80)) }
        }
        #expect(mark(at: CGPoint(x: 85, y: 80), draw) > 0.9)
        #expect(mark(at: CGPoint(x: 30, y: 80), draw) < 0.1)
    }
}

/// The large cover at the top of a page: square on every tall iPhone, shorter on a closed
/// iPhone Duo, where the square hid the buttons and the songs.
@MainActor
struct CoverHeightTests {
    @Test(arguments: [CGSize(width: 402, height: 874), CGSize(width: 393, height: 852),
                      CGSize(width: 440, height: 956), CGSize(width: 375, height: 812)])
    func aTallPhoneKeepsTheSquare(screen: CGSize) {
        #expect(CoverHeroKit.phoneHeight(1, on: screen) == screen.width)
    }

    @Test func aWideShortScreenLeavesRoomForTheSongs() {
        let duo = CGSize(width: 905, height: 1316)
        #expect(CoverHeroKit.phoneHeight(1, on: duo) < duo.height / 2)
        #expect(CoverHeroKit.phoneHeight(CoverHeroKit.drawingRatio, on: duo) == duo.width * CoverHeroKit.drawingRatio)
    }
}
