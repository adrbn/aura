import Foundation
import Testing
@testable import Aura

struct WatchServerTests {
    private let server = WatchServer(address: "https://music.example/", auth: "u=me&t=ab&s=cd&v=1.16.1&c=Aura&f=json",
                                     headers: ["X-Key": "1"], bitRate: 192, format: "aac", ext: "aac")

    private func answer(_ json: String) -> WatchServer.Answer? {
        WatchServer.Answer(Data("{\"subsonic-response\":\(json)}".utf8))
    }

    @Test func addressesKeepWhatTheySearch() throws {
        let request = try #require(server.request("search3", [("query", "Simon & Garfunkel + é")]))
        #expect(request.url?.absoluteString == "https://music.example/rest/search3?" + server.auth
                + "&query=Simon%20%26%20Garfunkel%20%2B%20%C3%A9")
        #expect(request.value(forHTTPHeaderField: "X-Key") == "1")
        #expect(server.stream("so-1")?.url?.query()?.hasSuffix("&id=so-1&format=aac&maxBitRate=192") == true)
    }

    @Test func aPlaylistListsItsSongs() throws {
        let playlist = try #require(answer("""
        {"status":"ok","playlist":{"id":"p","name":"Mine","songCount":1,"entry":[
        {"id":"s","title":"One","artist":"A","album":"B","albumId":"b","artistId":"a","coverArt":"mf-s","duration":61}]}}
        """)?.playlist)
        #expect(playlist.item.kind == .playlist)
        let song = try #require(playlist.listing.songs.first)
        #expect(song == WatchItem(kind: .song, id: "s", title: "One", subtitle: "A", coverArt: "mf-s",
                                  albumId: "b", albumTitle: "B", artistId: "a"))
        #expect(playlist.listing.coverArt == "mf-s")
    }

    @Test func searchFindsEachKind() throws {
        let found = try #require(answer("""
        {"status":"ok","searchResult3":{"artist":[{"id":"a","name":"A"}],"album":[{"id":"b","name":"B","artist":"A"}]}}
        """)?.searchResult3?.results)
        #expect(found.artists.map(\.id) == ["a"] && found.albums.first?.subtitle == "A" && found.songs.isEmpty)
    }

    @Test func anErrorOrAnotherPageIsNoAnswer() {
        #expect(answer("{\"status\":\"failed\",\"error\":{\"code\":40,\"message\":\"Wrong\"}}") == nil)
        #expect(WatchServer.Answer(Data("<html>Sign in</html>".utf8)) == nil)
    }

    @Test func thePhonesServerReachesTheWatchWhole() throws {
        #expect(try JSONDecoder().decode(WatchServer.self, from: JSONEncoder().encode(server)) == server)
    }
}
