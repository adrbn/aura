import Foundation
import SwiftUI
import Testing
@testable import Aura

/// Guests read out of a title's "(feat. …)" for the artist line.
@Suite("Guests in a title")
struct FeatCreditTests {
    private func line(_ title: String, by artist: String) throws -> String? {
        try JSONDecoder().decode(Song.self, from: JSONSerialization.data(withJSONObject:
            ["id": "1", "title": title, "artist": artist])).displayArtist
    }

    @Test("each guest is named on its own")
    func guestsAreSplit() throws {
        #expect(try line("Song (feat. A, B & C)", by: "X") == "X • A • B • C")
    }

    @Test("a name with \"the\" in it stays whole")
    func bandsStayWhole() throws {
        #expect(try line("Song (feat. SZA & King Gizzard & the Lizard Wizard)", by: "Justice")
                == "Justice • SZA • King Gizzard & the Lizard Wizard")
        #expect(try line("Song (feat. Tyler, the Creator)", by: "X") == "X • Tyler, the Creator")
    }

    @Test("a guest named in the middle of a title is credited, and the rest of the title kept")
    func guestInTheMiddle() throws {
        let song = try JSONDecoder().decode(Song.self, from: JSONSerialization.data(withJSONObject:
            ["id": "1", "title": "Song (feat. A) - Live", "artist": "X"]))
        #expect(song.displayTitle == "Song - Live")
        #expect(song.displayArtist == "X • A")
    }

    @Test("without brackets, the title keeps its remix and never loses its name", arguments: [
        ("Song ft. A", "Song", ["A"]),
        ("Song ft. A (B Remix)", "Song (B Remix)", ["A"]),
        ("X feat. A - Song (B Remix)", "X feat. A - Song (B Remix)", []),
        ("Song (Remix; feat. A)", "Song (Remix; feat. A)", []),
        ("Song (Inspired by X Ft. A)", "Song (Inspired by X Ft. A)", []),
    ])
    func withoutBrackets(title: String, shown: String, guests: [String]) throws {
        let song = try JSONDecoder().decode(Song.self, from: JSONSerialization.data(withJSONObject:
            ["id": "1", "title": title, "artist": "X"]))
        #expect(song.displayTitle == shown)
        #expect(song.titleGuests == guests)
    }

    @Test("a guest already credited isn't repeated, one whose name is inside another's is")
    func wholeNames() throws {
        #expect(try line("Song (feat. Ann)", by: "X • Ann") == "X • Ann")
        #expect(try line("Song (feat. Ann)", by: "Joanne") == "Joanne • Ann")
    }
}

/// Which way a long title scrolls: its own writing's, whatever the app's language.
@Suite("Writing direction")
struct WritingDirectionTests {
    @Test("read from the first letter", arguments: [
        ("Acid Jazz", LayoutDirection.leftToRight),
        ("24 حبيبي", .rightToLeft),
        ("\"שלום\" (Live)", .rightToLeft),
        ("Habibi حبيبي", .leftToRight),
        ("1999", .leftToRight),
    ])
    func firstLetter(_ text: String, _ direction: LayoutDirection) {
        #expect(text.writingDirection == direction)
    }
}
