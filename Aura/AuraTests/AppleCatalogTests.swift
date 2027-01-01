import Foundation
import Testing
@testable import Aura

/// Apple's answers read as Deezer's, for the day Deezer stops answering.
struct AppleCatalogTests {
    private func release(_ id: Int, _ title: String, by artist: Int = 1, _ mark: String = "notExplicit",
                         out date: String = "2026-12-04T08:00:00Z") -> AppleCatalog.Item {
        .init(wrapperType: "collection", artistId: artist, artistName: "Kygo", collectionId: id, collectionName: title,
              collectionExplicitness: mark, collectionViewUrl: "https://music.apple.com/fr/album/x/\(id)",
              artworkUrl100: "https://is1-ssl.mzstatic.com/a/100x100bb.jpg", trackCount: 1, releaseDate: date)
    }

    @Test func releasesReadLikeDeezers() throws {
        let all = AppleCatalog.albums([release(10, "Say Say Say - Single"), release(11, "Golden Hour"),
                                       release(12, "Waves - EP")])
        #expect(all.map(\.id) == [-10, -11, -12])
        #expect(all.map(\.title) == ["Say Say Say", "Golden Hour", "Waves"])
        #expect(all.map(\.record_type) == ["single", "album", "ep"])
        #expect(all[0].release_date == "2026-12-04")
        let cover = try #require(all[0].cover_medium)
        #expect(cover.hasSuffix("/250x250bb.jpg"))
        #expect(RadarCatalog.enlarged(cover).hasSuffix("/1000x1000bb.jpg"))
    }

    @Test func oneEditionOfEachRelease() {
        let all = AppleCatalog.albums([release(1, "Fuel - Single", "cleaned"), release(2, "Fuel - Single", "explicit"),
                                       release(3, "Tomorrowland 2026 (DJ Mix)"), release(4, "Fuel - Single", "explicit")])
        #expect(all.map(\.id) == [-2])
        let score = AppleCatalog.albums([release(5, "Score (iTunes Exclusive)"), release(6, "Score"),
                                         release(7, "Alone (iTunes Exclusive)")])
        #expect(score.map(\.id) == [-6, -7])
    }

    @Test func eachArtistKeepsTheirReleases() {
        let first = AppleCatalog.Item(wrapperType: "artist", artistId: 1, artistName: "Kygo")
        let second = AppleCatalog.Item(wrapperType: "artist", artistId: 2, artistName: "Avicii")
        // The third one is filed under someone else: it still belongs to the artist asked for.
        let split = AppleCatalog.discographies([first, release(10, "A"), release(11, "B", by: 99), second, release(12, "C", by: 2)])
        #expect(split[1]?.compactMap(\.collectionId) == [10, 11])
        #expect(split[2]?.compactMap(\.collectionId) == [12])
    }

    @Test func songsKeepTheirPreview() throws {
        var song = release(10, "Say Say Say - Single")
        song.trackId = 77; song.trackName = "Say Say Say"; song.trackTimeMillis = 181_000
        song.previewUrl = "https://audio-ssl.itunes.apple.com/x.m4a"
        let hit = try #require(AppleCatalog.hit(song))
        #expect(hit.id == -77 && hit.duration == 181 && hit.album.id == -10)
        #expect(AppleCatalog.isApple(String(hit.id)))
        #expect(RadarCatalog.previewType(try #require(URL(string: hit.preview ?? ""))) == "audio/mp4")
        #expect(AppleCatalog.release(song)?.id == "-10")
    }

    @Test func deezersSearchFieldsAreLeftOut() {
        #expect(AppleCatalog.plain("artist:\"Kygo\" track:\"Firestone\"") == "Kygo Firestone")
        #expect(SongQuery.names(in: "Kygo, Flow Kingz & JMK") == ["Kygo", "Flow Kingz", "JMK"])
    }

    /// A list of previews asked for thirty covers at 1000 pixels: 5 MB to download, and the whole
    /// memory kept for covers once decoded.
    @Test func aThumbnailIsAskedSmall() {
        let server = ServerConfig(url: "https://music.example.com", username: "a", password: "b", friendlyName: "Home")
        func asked(_ cover: String, _ size: Int) -> String? {
            SubsonicClient.shared.coverArtURL(server: server, id: cover, size: size)?.absoluteString
        }
        let deezer = "https://cdn-images.dzcdn.net/images/cover/ab12/1000x1000-000000-80-0-0.jpg"
        let apple = "https://is1-ssl.mzstatic.com/image/thumb/Music/ab/cd/cover.jpg/1000x1000bb.jpg"
        #expect(asked(deezer, ArtworkCache.thumbSize) == deezer.replacingOccurrences(of: "1000x1000", with: "250x250"))
        #expect(asked(apple, ArtworkCache.thumbSize) == apple.replacingOccurrences(of: "1000x1000", with: "250x250"))
        #expect(asked(deezer, ArtworkCache.fullSize) == deezer)
        #expect(asked(deezer, ArtworkCache.heroSize) == deezer)
    }
}
