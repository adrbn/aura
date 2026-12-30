import Testing
import UIKit
@testable import Aura

/// A logo the listener picks: cut out of a plain background, refused when it is a photo.
struct ArtistLogoTests {
    private func picture(_ ground: UIColor?, letters: UIColor = .black, gradient: Bool = false) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = ground != nil
        return UIGraphicsImageRenderer(size: CGSize(width: 400, height: 200), format: format).image { ctx in
            if let ground { ground.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 200)) }
            if gradient {
                for x in 0..<400 {
                    UIColor(white: CGFloat(x) / 400, alpha: 1).setFill()
                    ctx.fill(CGRect(x: x, y: 0, width: 1, height: 200))
                }
            }
            letters.setFill()
            ctx.fill(CGRect(x: 100, y: 80, width: 200, height: 40))
        }
    }

    @Test(arguments: [(UIColor?.none, UIColor.white), (.white, .black), (.black, .white)])
    func keepsTheMarkAlone(ground: UIColor?, letters: UIColor) throws {
        let mark = try #require(ArtistLogo.mark(from: picture(ground, letters: letters)))
        #expect(abs(mark.size.width - 200) <= 2 && abs(mark.size.height - 40) <= 2)
    }

    @Test func refusesAPhoto() {
        #expect(ArtistLogo.mark(from: picture(.white, gradient: true)) == nil)
    }

    @Test func choosingAndRemoving() throws {
        let name = "Test artist \(UUID().uuidString)"
        #expect(ArtistLogo.choose(try #require(picture(.white).pngData()), for: name))
        #expect(ArtistLogo.isChosen(for: name) && ArtistLogo.cached(for: name) != nil)
        ArtistLogo.removeChosen(for: name)
        #expect(!ArtistLogo.isChosen(for: name) && ArtistLogo.cached(for: name) == nil)
    }
}
