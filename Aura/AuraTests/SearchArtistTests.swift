import Testing
import SwiftUI
import UIKit
import Foundation
@testable import Aura

/// Navidrome publishes every multi-artist credit as an artist of its own, so a library
/// with one Avicii record and three collaborations holds four "artists" whose names all
/// begin with the same word. `Fuzzy.score` gives a perfect 1.0 to any name that merely
/// *contains* the query, so all four tie — and picking the first of them narrowed the
/// song results to one duo. Searching "Avicii" returned nothing but "Avicii, someone".
@Suite("Search — principal artist")
struct SearchArtistTests {

    private func artist(_ name: String) throws -> Artist {
        try JSONDecoder().decode(
            Artist.self,
            from: Data(#"{"id":"\#(name)","name":"\#(name)"}"#.utf8))
    }

    @Test("the standalone artist wins over its collaborations")
    func standaloneBeatsCollaborations() throws {
        // Deliberately listed with the collaborations first — that ordering is the bug.
        let artists = try ["Avicii, CAZZETTE", "Avicii, Nicky Romero", "Avicii"].map(artist)
        #expect(SearchIndex.principalArtist(for: "Avicii", among: artists)?.name == "Avicii")
    }

    @Test("an exact name wins even when a shorter one also matches")
    func exactNameWins() throws {
        let artists = try ["Air", "Airbourne"].map(artist)
        #expect(SearchIndex.principalArtist(for: "Airbourne", among: artists)?.name == "Airbourne")
    }

    @Test("with no standalone entry the shortest credit is used")
    func fallsBackToShortestCredit() throws {
        let artists = try ["Avicii, Nicky Romero", "Avicii, CAZZETTE"].map(artist)
        #expect(SearchIndex.principalArtist(for: "Avicii", among: artists)?.name == "Avicii, CAZZETTE")
    }

    @Test("a query matching nothing well enough selects no one")
    func noWeakMatches() throws {
        let artists = try ["Daft Punk", "Justice"].map(artist)
        #expect(SearchIndex.principalArtist(for: "Avicii", among: artists) == nil)
    }

    @Test("case and surrounding spaces do not change the answer")
    func caseAndSpacingIgnored() throws {
        let artists = try ["Avicii, CAZZETTE", "avicii"].map(artist)
        #expect(SearchIndex.principalArtist(for: "  AVICII  ", among: artists)?.name == "avicii")
    }

    /// The premise the fix rests on: every collaboration really does score a perfect 1.0,
    /// so ordering — not scoring — was the only thing deciding the winner.
    @Test("collaborations score exactly as high as the standalone name")
    func collaborationsTieOnScore() {
        #expect(Fuzzy.score(query: "Avicii", target: "Avicii") == 1.0)
        #expect(Fuzzy.score(query: "Avicii", target: "Avicii, CAZZETTE") == 1.0)
    }
}

/// Which section leads the results page.
///
/// A single and the album built around it share a name, so searching "world away" matched
/// both — and the album took the lead, putting the record the user wanted to hear second.
@Suite("Search — section order")
struct SearchSectionOrderTests {

    private let none: [String] = []

    @Test("songs lead by default")
    func songsLead() {
        #expect(SearchSectionOrder.sections(query: "midnight", songTitles: ["Midnight City"],
                                            albumNames: none, artistNames: none, playlistNames: none)
                == SearchSectionOrder.base)
    }

    @Test("a song keeps the lead over an album of the same name")
    func songBeatsSameNamedAlbum() {
        let order = SearchSectionOrder.sections(query: "world away",
                                                songTitles: ["World Away"],
                                                albumNames: ["World Away", "A World Away"],
                                                artistNames: none, playlistNames: none)
        #expect(order.first == "songs")
    }

    @Test("an album still leads when no song is called that")
    func albumLeadsAlone() {
        let order = SearchSectionOrder.sections(query: "random access memories",
                                                songTitles: ["Get Lucky"],
                                                albumNames: ["Random Access Memories"],
                                                artistNames: none, playlistNames: none)
        #expect(order.first == "albums")
    }

    @Test("a playlist still leads when no song is called that")
    func playlistLeadsAlone() {
        let order = SearchSectionOrder.sections(query: "late night", songTitles: ["Drive"],
                                                albumNames: none, artistNames: none,
                                                playlistNames: ["Late Night"])
        #expect(order.first == "playlists")
    }

    @Test("an artist outranks a song of the same name")
    func artistOutranksSong() {
        let order = SearchSectionOrder.sections(query: "gryffin", songTitles: ["Gryffin"],
                                                albumNames: none, artistNames: ["Gryffin"],
                                                playlistNames: none)
        #expect(order.first == "artists")
    }

    @Test("a mere substring promotes nothing")
    func substringDoesNotPromote() {
        let order = SearchSectionOrder.sections(query: "away", songTitles: none,
                                                albumNames: ["World Away"], artistNames: none,
                                                playlistNames: none)
        #expect(order == SearchSectionOrder.base)
    }

    @Test("two letters are too few to promote on a prefix", arguments: ["wo", "w"])
    func shortQueriesDoNotPromote(query: String) {
        let order = SearchSectionOrder.sections(query: query, songTitles: none,
                                                albumNames: ["World Away"], artistNames: none,
                                                playlistNames: none)
        #expect(order == SearchSectionOrder.base)
    }

    @Test("the query is matched case- and whitespace-insensitively")
    func trimsAndLowercases() {
        let order = SearchSectionOrder.sections(query: "  World Away  ",
                                                songTitles: ["World Away"],
                                                albumNames: ["World Away"],
                                                artistNames: none, playlistNames: none)
        #expect(order.first == "songs")
    }

    @Test("an empty query leaves the default order")
    func emptyQuery() {
        #expect(SearchSectionOrder.sections(query: "   ", songTitles: ["x"], albumNames: ["x"],
                                            artistNames: ["x"], playlistNames: ["x"])
                == SearchSectionOrder.base)
    }
}

/// "Joue Forever de Chris Brown sur Aura" reached Aura as an artist called "Chris Brown sur".
@Suite("Siri's leftover word")
struct SpokenNameTests {
    @Test func whatIsPlayedComesBeforeTheAlphabet() {
        let everyone = (0..<3000).map { "A\($0)" } + ["Chris Brown"]
        let names = SpokenRequestHandler.vocabulary([["Kygo"], ["Chris Brown", "Kygo", ""], everyone])
        #expect(names.prefix(3) == ["Kygo", "Chris Brown", "A0"])
        #expect(names.count == 1000)
    }

    /// "Forever" by Chris Brown: on a compilation, just added, never played.
    @Test func whoWasJustAddedIsKnownToo() throws {
        func song(_ id: Int, _ artist: String, added: String, plays: Int = 0) throws -> Song {
            try JSONDecoder().decode(Song.self, from: Data(
                #"{"id":"\#(id)","title":"T","artist":"\#(artist)","created":"\#(added)","playCount":\#(plays)}"#.utf8))
        }
        let old = try (0..<2000).map { try song($0, "Old \($0)", added: "2025-01-01T00:00:00Z") }
        let songs = old + [try song(2001, "Kygo", added: "2024-01-01T00:00:00Z", plays: 9),
                           try song(2002, "Chris Brown", added: "2026-12-20T09:20:20Z")]
        #expect(SpokenRequestHandler.likeliest(songs).prefix(2) == ["Kygo", "Chris Brown"])
    }

    @Test func dropsOnlyALinkingWordAtTheEnd() {
        #expect(SpokenRequestHandler.withoutOn("Forever Chris Brown sur") == "forever chris brown")
        #expect(SpokenRequestHandler.withoutOn("Kygo on") == "kygo")
        #expect(SpokenRequestHandler.withoutOn("Kygo på") == "kygo")
        #expect(SpokenRequestHandler.withoutOn("Chris Brown") == "chris brown")
        #expect(SpokenRequestHandler.withoutOn("On") == "on")
    }

    /// iOS 27 passes the request in one piece.
    @Test func oneSentenceIsATitleAndItsArtist() {
        func read(_ said: String) -> [[String]] { SpokenRequestHandler.readings(said).map { [$0.title, $0.artist] } }
        #expect(read("Forever de Chris Brown") == [["Forever", "Chris Brown"]])
        #expect(read("Stand by Me by Ben E. King") == [["Stand", "Me by Ben E. King"], ["Stand by Me", "Ben E. King"]])
        #expect(read("Forever").isEmpty)
        #expect(read("de Chris Brown").isEmpty)
        #expect(SpokenRequestHandler.withoutApp("Forever de Chris Brown sur Aura") == "Forever de Chris Brown")
        #expect(SpokenRequestHandler.withoutApp("Sur Aura") == "Sur Aura")
        #expect(SpokenRequestHandler.withoutApp("Kygo") == "Kygo")
    }

    /// Siri wrote "sur Aura" as the end of the artist's name: "Chris Brown Aurora", "Kygo CORA".
    @Test func theAppHeardAsTheEndOfANameIsDropped() {
        #expect(SpokenRequestHandler.withoutOn("Forever Chris Brown Aurora") == "forever chris brown")
        #expect(SpokenRequestHandler.withoutOn("Kygo CORA") == "kygo")
        #expect(SpokenRequestHandler.withoutOn("Kygo sur Ora") == "kygo")
        #expect(SpokenRequestHandler.withoutOn("Aurora") == "aurora")
    }

    /// What Siri heard on an iPhone in French, against the songs those artists have.
    @Test func aSongIsFoundByTheEarAmongItsArtistsOwn() {
        func song(_ id: Int, _ title: String, _ artist: String, plays: Int = 0) -> Song {
            let json = #"{"id":"\#(id)","title":"\#(title)","artist":"\#(artist)","playCount":\#(plays)}"#
            return try! JSONDecoder().decode(Song.self, from: Data(json.utf8))
        }
        let songs = [
            song(1, "Forever", "Chris Brown"), song(2, "Forever", "Drake", plays: 90),
            song(3, "Five More Hours", "Deorro, Chris Brown"),
            song(4, "Firestone (feat. Conrad Sewell)", "Kygo"), song(5, "First Time", "Kygo", plays: 50),
            song(6, "Levels - Radio Edit", "Avicii"), song(7, "Levels", "Avicii", plays: 12),
            song(8, "The Nights", "Avicii", plays: 80), song(9, "SOS", "Avicii"),
            song(10, "Runaway", "AURORA"),
        ]
        func pick(_ title: String, _ artist: String) -> String? {
            SpokenRequestHandler.pick(title, by: artist, among: songs)?.id
        }
        #expect(pick("Forever", "Chris Brown") == "1")
        #expect(pick("Forever", "Chris Brown Aurora") == "1")
        #expect(pick("for ever", "chris brown sur aura") == "1")
        #expect(pick("Firestone", "Kygo CORA") == "4")
        #expect(pick("fire stone", "Kygo") == "4")
        #expect(pick("valse", "Avicii") == "7")
        #expect(pick("Runaway", "Aurora") == "10")
        // Not one of theirs: better nothing here than another song.
        #expect(pick("Blinding Lights", "Avicii") == nil)
        #expect(pick("Bohemian Rhapsody", "Kygo") == nil)
        #expect(pick("Forever", "Chris Rea") == nil)
    }
}

/// The watch counts on from the phone's last word: at the speed set there, never past the end.
@Suite struct WatchClockTests {
    @Test func countsAtThePlaybackSpeed() {
        let now = Date()
        var state = WatchNowPlaying(isPlaying: true, position: 10, positionDate: now, duration: 100)
        #expect(state.elapsed(at: now.addingTimeInterval(4)) == 14)
        state.rate = 1.5
        #expect(state.elapsed(at: now.addingTimeInterval(4)) == 16)
        #expect(state.elapsed(at: now.addingTimeInterval(400)) == 100)
        state.isPlaying = false
        #expect(state.elapsed(at: now.addingTimeInterval(4)) == 10)
    }

    /// A message from a phone or a watch still on the version before must stay readable.
    @Test func readsAMessageWithoutTheNewFields() throws {
        let data = try JSONEncoder().encode(WatchNowPlaying(songId: "a", title: "A"))
        let old = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            .filter { !["rate", "source", "sourceName"].contains($0.key) }
        let read = try JSONDecoder().decode(WatchNowPlaying.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(read.title == "A" && read.source == nil && read.rate == nil)
    }

    @Test func offersWhatIsNotPlaying() {
        func resume(_ id: String) -> WatchResume {
            WatchResume(item: WatchItem(kind: .mix, id: id, title: id, subtitle: "", coverArt: nil), songId: "s", songTitle: "S")
        }
        var past = WatchResume.noting(resume("a"), in: [])
        past = WatchResume.noting(resume("b"), in: past)
        past = WatchResume.noting(resume("b"), in: past)
        #expect(past.map(\.item.id) == ["b", "a"])
        #expect(WatchResume.offered(from: past, playing: resume("b").item)?.item.id == "a")
        #expect(WatchResume.offered(from: past, playing: nil)?.item.id == "b")
        #expect(WatchResume.noting(resume("c"), in: past).map(\.item.id) == ["c", "b"])
    }

    /// The timer's end is worked out anew for each message: that alone sends nothing.
    @Test func aTimerThatStraysIsTheSame() {
        let end = Date()
        let state = WatchNowPlaying(songId: "a", sleepEnds: end)
        #expect(state.matches(WatchNowPlaying(songId: "a", sleepEnds: end.addingTimeInterval(1))))
        #expect(!state.matches(WatchNowPlaying(songId: "a", sleepEnds: end.addingTimeInterval(60))))
        #expect(!state.matches(WatchNowPlaying(songId: "a")))
    }

    @Test func theFaceIsRedrawnOnlyWhenItLooksDifferent() {
        let now = Date()
        let face = WatchFace(songId: "a", title: "A", artist: "B", isPlaying: true,
                             start: now.addingTimeInterval(-30), end: now.addingTimeInterval(70), at: now)
        #expect(face.fraction == 0.3)
        #expect(face.expires == face.end)
        var other = face
        other.start += 1; other.end += 1; other.at += 10
        #expect(face.looksLike(other))
        other.end += 30
        #expect(!face.looksLike(other))
        other = face
        other.cover = Data([1])
        #expect(!face.looksLike(other))
        other = face
        other.isPlaying = false
        #expect(!face.looksLike(other) && other.expires > face.end)
    }
}

/// What the phone hands the watch: its playlists in its own order, and no cover that came
/// out black.
@Suite @MainActor struct WatchShelfTests {
    private func playlist(_ id: String, _ name: String, songs: Int, changed: String) -> Playlist {
        Playlist(id: id, name: name, songCount: songs, duration: nil, coverArt: nil, owner: nil,
                 created: nil, changed: changed, comment: nil, public: nil)
    }

    @Test func playlistsFollowThePhonesSort() {
        let list = [playlist("1", "Zoo", songs: 7, changed: "2026-01-01"),
                    playlist("2", "abc", songs: 9, changed: "2026-03-01"),
                    playlist("3", "Mid", songs: 5, changed: "2026-02-01")]
        #expect(PlaylistSortOrder.recentlyChanged.sorted(list).map(\.id) == ["2", "3", "1"])
        #expect(PlaylistSortOrder.name.sorted(list).map(\.id) == ["2", "3", "1"])
        #expect(PlaylistSortOrder.songCount.sorted(list).map(\.id) == ["2", "1", "3"])
    }

    @Test func blackCoverIsCaught() {
        func square(_ color: UIColor, spot: UIColor? = nil) -> UIImage {
            UIGraphicsImageRenderer(size: CGSize(width: 120, height: 120)).image { context in
                color.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 120, height: 120))
                spot?.setFill()
                if spot != nil { context.fill(CGRect(x: 20, y: 20, width: 40, height: 40)) }
            }
        }
        #expect(CarPlayArtwork.isBlack(square(.black)))
        #expect(!CarPlayArtwork.isBlack(square(.black, spot: .white)))
        #expect(!CarPlayArtwork.isBlack(square(UIColor(white: 0.07, alpha: 1))))
    }

    /// On the watch, Dance once wore Electro's cover, and others came without their name.
    @MainActor
    @Test func eachMixHasItsOwnCover() throws {
        let covers = try ["Electro", "Dance"].map { genre in
            let mix = Mix(id: "genre_\(genre)", title: genre, subtitle: "", songs: [], kind: .genre, templateSeed: genre)
            return try #require(CarPlayArtwork.draw(MixCoverSpec(mix), nil, side: 176, scale: 1)?.pngData())
        }
        #expect(covers[0] != covers[1])
    }

    /// In Arabic and Hebrew, faces were pushed out of the frame.
    @MainActor
    @Test func aPhotoSitsAtTheSamePlaceRightToLeft() throws {
        let wide = CGSize(width: 300, height: 100)
        let photo = UIGraphicsImageRenderer(size: wide).image { ctx in
            UIColor.black.setFill(); ctx.fill(CGRect(origin: .zero, size: wide))
            UIColor.white.setFill(); ctx.fill(CGRect(x: 135, y: 25, width: 30, height: 30))
        }
        func drawn(_ direction: LayoutDirection) throws -> Data {
            let face = CGRect(x: 0.45, y: 0.25, width: 0.1, height: 0.3)
            let renderer = ImageRenderer(content: FaceFilledPhoto(image: photo, face: face, side: 100)
                .environment(\.layoutDirection, direction))
            return try #require(renderer.uiImage?.pngData())
        }
        #expect(try drawn(.leftToRight) == drawn(.rightToLeft))
    }
}
