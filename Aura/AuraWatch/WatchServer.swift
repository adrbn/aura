import Foundation

/// The server as the watch reaches it by itself, over Wi-Fi or its own mobile plan, when the
/// iPhone isn't there to ask. The phone hands it over each time the watch opens in its reach.
///
/// ponytail: no certificate chosen by hand (self-signed, or the client's own) — those servers
/// are reached through the phone only, until the phone sends its certificates too.
struct WatchServer: Codable, Equatable, Sendable {
    /// The public address: away from the phone is mostly away from home.
    let address: String
    /// The signed query of `SubsonicClient.authQuery`, so the password stays on the phone.
    let auth: String
    var headers: [String: String] = [:]
    var bitRate = 320
    var format = "mp3"
    var ext = "mp3"

    func request(_ endpoint: String, _ values: [(String, String)] = []) -> URLRequest? {
        var query = auth
        for (name, value) in values {
            guard let value = value.addingPercentEncoding(withAllowedCharacters: Self.plain) else { return nil }
            query += "&\(name)=\(value)"
        }
        let base = address.hasSuffix("/") ? String(address.dropLast()) : address
        guard let url = URL(string: "\(base)/rest/\(endpoint)?\(query)") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        return request
    }

    private static let plain = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+@;"))

    // MARK: - What the phone answers otherwise

    /// The playlists alone: the mixes are made on the phone. `order` is the one they last had there.
    func shelf(order: [String]) async -> WatchShelf? {
        guard let found = await ask("getPlaylists")?.playlists?.playlist else { return nil }
        let place = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let sorted = found.map(\.item).enumerated().sorted {
            (place[$0.element.id] ?? .max, $0.offset) < (place[$1.element.id] ?? .max, $1.offset)
        }
        return WatchShelf(playlists: [Self.favorites] + sorted.map(\.element))
    }

    func listing(of item: WatchItem) async -> WatchListing? {
        let id = [("id", item.id)]
        switch item.kind {
        case .playlist: return await ask("getPlaylist", id)?.playlist?.listing
        case .album: return await ask("getAlbum", id)?.album?.listing
        case .favorites:
            guard let starred = await ask("getStarred2")?.starred2 else { return nil }
            return WatchListing(songs: (starred.song ?? []).prefix(Self.listed).map(\.item))
        case .artist:
            async let songs = ask("getTopSongs", [("artist", item.title), ("count", "50")])?.topSongs?.song
            guard let artist = await ask("getArtist", id)?.artist else { return nil }
            var listing = Self.listing(await songs)
            listing.albums = (artist.album ?? []).map(\.item)
            listing.coverArt = artist.coverArt
            return listing
        case .mix, .song: return nil
        }
    }

    func search(_ query: String) async -> WatchSearchResults? {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return WatchSearchResults() }
        return await ask("search3", [("query", words), ("artistCount", "5"), ("albumCount", "8"), ("songCount", "20")])?
            .searchResult3?.results
    }

    /// Small, as the phone sends them. A mix's cover is drawn on the phone.
    func covers(_ ids: [String]) async -> [String: Data] {
        await withTaskGroup(of: (String, Data?).self) { group in
            for id in ids where !id.hasPrefix("mix-") && !id.contains("://") {
                group.addTask {
                    guard let request = request("getCoverArt", [("id", id), ("size", "160")]),
                          let (data, response) = try? await URLSession.shared.data(for: request),
                          response.mimeType?.hasPrefix("image") == true else { return (id, nil) }
                    return (id, data)
                }
            }
            var found: [String: Data] = [:]
            for await (id, data) in group { found[id] = data }
            return found
        }
    }

    func song(_ id: String) async -> (item: WatchItem, duration: TimeInterval)? {
        await ask("getSong", [("id", id)])?.song.map { ($0.item, $0.duration ?? 0) }
    }

    func stream(_ id: String) -> URLRequest? {
        request("stream", [("id", id), ("format", format), ("maxBitRate", String(bitRate))])
    }

    private func ask(_ endpoint: String, _ values: [(String, String)] = []) async -> Answer? {
        guard let request = request(endpoint, values),
              let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return Answer(data)
    }

    // MARK: - Its answers

    struct Answer: Decodable {
        struct Song: Decodable {
            let id: String
            let title: String
            var artist, album, albumId, artistId, coverArt: String?
            var duration: TimeInterval?

            var item: WatchItem {
                WatchItem(kind: .song, id: id, title: title, subtitle: artist ?? "", coverArt: coverArt,
                          albumId: albumId, albumTitle: album, artistId: artistId)
            }
        }

        struct Album: Decodable {
            let id: String
            let name: String
            var artist, coverArt: String?
            var song: [Song]?

            var item: WatchItem {
                WatchItem(kind: .album, id: id, title: name, subtitle: artist ?? "", coverArt: coverArt)
            }
            var listing: WatchListing { WatchServer.listing(song, cover: coverArt) }
        }

        struct Artist: Decodable {
            let id: String
            let name: String
            var coverArt: String?
            var album: [Album]?

            var item: WatchItem {
                WatchItem(kind: .artist, id: id, title: name, subtitle: String(localized: "Artist"), coverArt: coverArt)
            }
        }

        struct Playlist: Decodable {
            let id: String
            let name: String
            var songCount: Int?
            var coverArt: String?
            var entry: [Song]?

            var item: WatchItem {
                WatchItem(kind: .playlist, id: id, title: name,
                          subtitle: songCount.map { String(localized: "\($0) songs") } ?? "", coverArt: coverArt)
            }
            var listing: WatchListing { WatchServer.listing(entry, cover: coverArt) }
        }

        struct Playlists: Decodable { var playlist: [Playlist]? }
        struct Songs: Decodable { var song: [Song]? }
        struct Found: Decodable {
            var song: [Song]?
            var album: [Album]?
            var artist: [Artist]?

            var results: WatchSearchResults {
                WatchSearchResults(songs: (song ?? []).map(\.item), albums: (album ?? []).map(\.item),
                                   artists: (artist ?? []).map(\.item))
            }
        }

        let status: String
        var playlists: Playlists?
        var playlist: Playlist?
        var album: Album?
        var artist: Artist?
        var topSongs, starred2: Songs?
        var searchResult3: Found?
        var song: Song?

        /// Nil for an error, which the server sends with a status of 200, and for a page that
        /// isn't its own: a hotel's Wi-Fi asking to sign in.
        init?(_ data: Data) {
            guard let answer = try? JSONDecoder().decode([String: Answer].self, from: data)["subsonic-response"],
                  answer.status == "ok" else { return nil }
            self = answer
        }
    }

    private static func listing(_ songs: [Answer.Song]?, cover: String? = nil) -> WatchListing {
        let songs = (songs ?? []).prefix(listed)
        return WatchListing(songs: songs.map(\.item), coverArt: cover ?? songs.first?.coverArt)
    }

    /// As many as the phone sends of a list.
    private static let listed = 100

    private static let favorites = WatchItem(kind: .favorites, id: "favorites", title: String(localized: "Favorites"),
                                             subtitle: String(localized: "Your starred songs"), coverArt: nil)
}

#if os(watchOS)
/// Kept in the watch's Keychain: it opens the server as the password would.
extension WatchServer {
    private static let place: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.adrbn.aura.watch.server",
        kSecAttrAccount as String: "server",
    ]

    static func load() -> WatchServer? {
        var found: CFTypeRef?
        let query = place.merging([kSecReturnData as String: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(WatchServer.self, from: data)
    }

    /// Empty data, from a phone without a server, forgets it.
    static func save(_ data: Data) {
        SecItemDelete(place as CFDictionary)
        guard !data.isEmpty else { return }
        SecItemAdd(place.merging([
            kSecValueData as String: data,
            // Readable with the wrist down, while a song plays.
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 } as CFDictionary, nil)
    }
}
#endif
