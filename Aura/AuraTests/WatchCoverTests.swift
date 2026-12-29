import Testing
import UIKit
@testable import Aura

/// The watch gets the covers the phone already has, with the server out of reach.
@MainActor struct WatchCoverTests {
    private static let picture = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 800)).image { context in
        UIColor.red.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 800, height: 800))
    }

    @Test func givesThePhonesOwnCopy() async throws {
        let id = "mf-\(UUID().uuidString)_1"
        ArtworkCache.shared.store(Self.picture, for: "\(id)_800")
        let cover = try #require(await LibraryCatalog.cover(id, side: 120))
        #expect(cover.size.width * cover.scale == 120)
    }

    /// A song has a cover id of its own, which the phone never asked for when it shows the album's.
    @Test func givesTheAlbumsWhenTheSongsIsNotThere() async throws {
        let album = UUID().uuidString
        ArtworkCache.shared.store(Self.picture, for: "al-\(album)_1_800")
        _ = ArtworkCache.shared.image(for: "al-\(album)_1_800")
        #expect(await LibraryCatalog.cover("mf-\(UUID().uuidString)_1", albumId: album, side: 120) != nil)
    }
}
