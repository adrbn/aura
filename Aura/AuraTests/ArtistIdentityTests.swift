import Testing
import Foundation
@testable import Aura

/// Which of several artists of one name is the library's own.
@MainActor
@Suite("Artist identity")
struct ArtistIdentityTests {

    private func artist(_ id: String, _ name: String, fans: Int, _ titles: [String]) -> ArtistIdentity.Candidate {
        .init(id: id, name: name, fans: fans, works: ArtistIdentity.works(titles, by: name))
    }

    @Test("The records decide, not the following")
    func recordsDecide() {
        let library = ArtistIdentity.works(["Stop This Flame (Remix)", "Strange - Live", "Home"], by: "Céleste")
        let famous = artist("1", "Celeste", fans: 900_000, ["Home", "Other"])
        let right = artist("2", "Celeste", fans: 90_000, ["Stop This Flame", "Strange"])
        #expect(ArtistIdentity.best(of: [famous, right], for: library) == right)
        #expect(!ArtistIdentity.isObvious(right, among: [famous, right], name: "Celeste"))
    }

    @Test("No record in common proves no one, nor does one named after the artist")
    func noProof() {
        let library = ArtistIdentity.works(["Adele", "Hello"], by: "Adele")
        #expect(library == ["hello"])
        #expect(ArtistIdentity.best(of: [artist("1", "Adele", fans: 10, ["Adele"])], for: library) == nil)
    }

    @Test("One title in common proves the best-followed artist only")
    func chance() {
        let library = ArtistIdentity.works(["Home", "Strange", "Father's Son"], by: "Celeste")
        let famous = artist("1", "Celeste", fans: 900_000, ["Other"])
        let namesake = artist("2", "Celeste", fans: 10, ["Home"])
        #expect(ArtistIdentity.best(of: [famous, namesake], for: library) == nil)
        #expect(ArtistIdentity.best(of: [namesake], for: library) == namesake)
    }

    @Test("A server that reads accents misses the unaccented name")
    func accents() {
        let found = artist("1", "Celeste", fans: 10, ["Strange"])
        #expect(!ArtistIdentity.isObvious(found, among: [found], name: "Céleste"))
        #expect(ArtistIdentity.isObvious(found, among: [found], name: "celeste"))
    }

    @Test("Wikipedia's edition for the app's language")
    func editions() {
        #expect(["fr", "pt-BR", "zh-Hant", "nb"].map(ArtistIdentity.wikipedia) == ["fr", "pt", "zh", "no"])
    }
}
