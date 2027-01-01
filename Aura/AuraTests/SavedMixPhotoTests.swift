import SwiftUI
import Testing
import UIKit
@testable import Aura

/// The photo of a playlist saved from a mix: recognised on the cover drawn from it.
@Suite("Saved mix photo")
@MainActor
struct SavedMixPhotoTests {
    /// A "photo": blobs placed by the seed, and a face to frame on.
    private func portrait(_ seed: Int) -> CoverPortrait {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 500, height: 500)).image { context in
            UIColor(hue: CGFloat(seed % 10) / 10, saturation: 0.5, brightness: 0.5, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 500, height: 500))
            for i in 0..<14 {
                UIColor(white: CGFloat((i * 37 + seed * 53) % 100) / 100, alpha: 1).setFill()
                context.cgContext.fillEllipse(in: CGRect(x: (i * 97 + seed * 151) % 420, y: (i * 61 + seed * 83) % 420,
                                                         width: 90 + i * 5, height: 90 + i * 5))
            }
        }
        return CoverPortrait(artistId: "\(seed)", image: image, face: CGRect(x: 0.4, y: 0.25, width: 0.2, height: 0.2),
                             subject: nil, headTop: 0, topColor: .gray, band: nil)
    }

    @Test func theCoverIsRecognisedByItsOwnPhotoOnly() throws {
        let (mine, other) = (portrait(3), portrait(8))
        let data = try #require(CoverRendering.jpeg(FadeCoverTemplate(portrait: mine, kicker: "Mix", title: "Energy",
                                                                      field: .gray, s: CoverRendering.side)))
        let cover = try #require(UIImage(data: data))
        #expect(MixCoverArt.likeness(mine, cover) > 0.95)
        #expect(MixCoverArt.likeness(other, cover) < 0.7)
    }

    @Test func aTwoColourCoverIsRecognisedToo() throws {
        let mine = portrait(3)
        let two = try #require(CoverImaging.duotone(mine.image, dark: .purple, light: .yellow))
        let data = try #require(CoverRendering.jpeg(FadeCoverTemplate(portrait: mine, image: two, kicker: "Mix",
                                                                      title: "Rock", field: .purple,
                                                                      s: CoverRendering.side)))
        #expect(MixCoverArt.likeness(mine, try #require(UIImage(data: data))) > 0.9)
    }

    @Test func onlyTheNamesGivenOnSaving() {
        for name in ["Energy Mix · Dec 29", "Mix Énergie · déc. 29", "Energy Mix, Dec 29", "Mix Énergie, déc. 29", "エナジー, 12月 29", "Radio: Hold On", "Mix: Drake"] {
            #expect(MixCoverArt.isSavedName(name), "\(name)")
        }
        for name in ["Summer", "Rock · Pop", "Rock, Pop", "Best of, 2024", "Road trip"] {
            #expect(!MixCoverArt.isSavedName(name), "\(name)")
        }
    }

    /// The name a radio is saved under, and the one it was given before the dot: still a radio.
    @Test func aRadioIsKnownByBothItsNames() {
        #expect(AudioPlayer.radioName("Hold On") == "Radio · Hold On")
        for name in ["Radio · True: Avicii", "Radio: True: Avicii"] {
            #expect(AudioPlayer.radioSeed(name) == "True: Avicii")
            #expect(MixCoverArt.isSavedName(name))
        }
        for name in ["Radio Disco", "Radiohead", "Mix: Adele", "Radio"] { #expect(AudioPlayer.radioSeed(name) == nil) }
        #expect(AudioPlayer.sameRadio("Radio: Hold On", "Radio · Hold On"))
        #expect(!AudioPlayer.sameRadio("Radio · Hold On", "Radio · Hold On Me"))
        #expect(AudioPlayer.sameRadio("Nonstop", "Nonstop") && !AudioPlayer.sameRadio("Nonstop", "Mix: Adele"))
    }

    @Test func theFiltersKnowTheSavedNames() {
        let context = PlaylistFilterContext(username: nil, pinned: [], downloaded: [])
        func matches(_ name: String, _ filter: PlaylistFilter) -> Bool {
            context.matches(Playlist(id: name, name: name, songCount: nil, duration: nil, coverArt: nil, owner: nil,
                                     created: nil, changed: nil, comment: nil, public: nil), filter)
        }
        for name in ["Radio · Hold On", "Radio: Hold On", "Radio · Dec 29"] {
            #expect(matches(name, .radios) && !matches(name, .mixes), "\(name)")
        }
        for name in ["Energy Mix · Dec 29", "Energy Mix, Dec 29", "Chill • Dec 17", "Mix Énergie · 29 déc."] {
            #expect(matches(name, .mixes) && !matches(name, .radios), "\(name)")
        }
        for name in ["Radio Disco", "Summer", "Rock · Pop"] {
            #expect(!matches(name, .mixes) && !matches(name, .radios), "\(name)")
        }
    }

    /// iOS empties its caches when the app leaves the screen: a page open then lost its colour,
    /// and with it the cover it holds back until that colour is known.
    @Test func thePageColourOutlivesTheBackground() {
        let key = UUID().uuidString
        let art = MixCoverArt(portrait: portrait(3), duotone: nil)
        #expect(PageTint.mixFoot(art, key: key) != nil)
        #expect(PageTint.cachedFoot("mix:\(key)") != nil)
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: UIApplication.shared)
        #expect(PageTint.cachedFoot("mix:\(key)") != nil)
    }
}
