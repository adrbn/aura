import Foundation

/// Who an artist of the library is, told by their records. A server only has the name to go
/// by, and takes whoever answers to it: its "Céleste" was a Swedish band, photo and biography.
/// Deezer's artists of that name, and Wikidata's who go by it (Tim Bergling is Avicii), are
/// held against the library instead: the one who released the most of it is the one.
@MainActor
enum ArtistIdentity {
    struct Match: Equatable {
        let deezerId: String
        /// The artist anyone would find by the name alone: the server has the right one too.
        let isObvious: Bool
    }

    struct Biography: Equatable {
        let text: String
        let page: URL
    }

    struct Candidate: Equatable {
        let id: String, name: String, fans: Int
        var works: Set<String> = []
    }

    private static let matchesKey = "artist_identity_v1"
    /// Asked for in this launch without an answer: the page opened again doesn't ask again.
    private static var unknown: Set<String> = []
    /// Photos already put right in this launch, by cover id.
    private static var repaired: Set<String> = []

    // MARK: Who

    /// Who this name was found to be, kept between launches. ponytail: by name, so two servers
    /// whose namesakes differ share the first answer; key it by server if that ever shows.
    static func known(_ name: String) -> Match? {
        guard let kept = (UserDefaults.standard.dictionary(forKey: matchesKey) as? [String: String])?[name.lowercased()]
        else { return nil }
        return Match(deezerId: String(kept.drop { $0 == "?" }), isObvious: !kept.hasPrefix("?"))
    }

    /// Nil when no record of the library proves anyone, or when a call failed.
    static func match(name: String, titles: [String]) async -> Match? {
        if let kept = known(name) { return kept }
        let library = works(titles, by: name)
        guard !library.isEmpty, !unknown.contains(name),
              let namesakes = await RadarCatalog.artists(named: name) else { return nil }
        var candidates: [Candidate] = []
        for artist in namesakes.prefix(4) {
            guard let titles = await RadarCatalog.titles(artistId: artist.id) else { return nil }
            candidates.append(Candidate(id: artist.id, name: artist.name, fans: artist.fans,
                                        works: works(titles, by: name)))
        }
        if best(of: candidates, for: library) == nil {
            guard let others = await deezerIds(goingBy: name) else { return nil }
            for other in others where !candidates.contains(where: { $0.id == other }) {
                guard let titles = await RadarCatalog.titles(artistId: other) else { return nil }
                candidates.append(Candidate(id: other, name: "", fans: 0, works: works(titles, by: name)))
            }
        }
        guard !Task.isCancelled else { return nil }
        guard let found = best(of: candidates, for: library) else {
            unknown.insert(name)
            return nil
        }
        let match = Match(deezerId: found.id, isObvious: isObvious(found, among: candidates, name: name))
        var known = UserDefaults.standard.dictionary(forKey: matchesKey) as? [String: String] ?? [:]
        known[name.lowercased()] = (match.isObvious ? "" : "?") + match.deezerId
        UserDefaults.standard.set(known, forKey: matchesKey)
        AppLogger.shared.log("🪪 \(name) is Deezer artist \(match.deezerId)\(match.isObvious ? "" : ", not the first of that name")")
        return match
    }

    /// Titles as they compare: without their edition, their guests, nor a record named after
    /// its artist, which every namesake has.
    static func works(_ titles: [String], by name: String) -> Set<String> {
        Set(titles.map { SongQuery.plainWords(LyricsVersion.baseTitle(SongQuery.cleanTitle($0))) })
            .subtracting(["", SongQuery.plainWords(name)])
    }

    /// One title in common can be chance ("Home"): it is enough for the best-followed artist
    /// alone, whom the server would have taken too.
    static func best(of candidates: [Candidate], for library: Set<String>) -> Candidate? {
        let first = candidates.max { $0.fans < $1.fans }?.id
        return candidates.filter { $0.works.intersection(library).count >= ($0.id == first ? 1 : min(2, library.count)) }
            .max { ($0.works.intersection(library).count, $0.fans) < ($1.works.intersection(library).count, $1.fans) }
    }

    /// The best-followed artist of that name, accents included: "Céleste" isn't "Celeste" to
    /// a server, which then turns to someone else.
    static func isObvious(_ found: Candidate, among candidates: [Candidate], name: String) -> Bool {
        found.id == candidates.max { $0.fans < $1.fans }?.id
            && found.name.compare(name, options: .caseInsensitive) == .orderedSame
    }

    /// The proven artist's photo in the place of the server's, wherever the app shows it. False
    /// when the server has the right one, or Deezer none.
    static func repairPhoto(_ coverArt: String?, of name: String, _ match: Match) async -> Bool {
        guard let coverArt, !coverArt.isEmpty, !repaired.contains(coverArt),
              !match.isObvious || ArtworkCache.shared.hasNoArtwork(coverArt),
              let portrait = await FaceFraming.deezerPortrait(id: match.deezerId) else { return false }
        // The server's, still on its way for the header, would otherwise land on top.
        let hero = ArtworkCache.heroSize
        _ = await ArtworkCache.shared.fetchImage(coverArt: coverArt, requestSize: hero, key: "\(coverArt)_\(hero)")
        let framing = await FaceFraming.analyse(portrait, key: "deezer_\(match.deezerId)")
        for size in [ArtworkCache.thumbSize, ArtworkCache.fullSize, ArtworkCache.heroSize] {
            ArtworkCache.shared.store(portrait, for: "\(coverArt)_\(size)")
            FaceFraming.remember(framing, for: "\(coverArt)_\(size)")
        }
        ArtworkCache.shared.store(portrait, for: ArtistPhotos.key(name))
        repaired.insert(coverArt)
        return true
    }

    // MARK: Wikipedia

    /// Wikipedia's introduction, in the app's language or in English. Its text is free to
    /// show with its page linked.
    static func biography(deezerId: String) async -> Biography? {
        guard let item = await items("haswbstatement:P2722=\(deezerId)").first,
              let links = await entities([item], "sitelinks")?[item]?.sitelinks else { return nil }
        let app = Bundle.main.preferredLocalizations.first ?? "en"
        for wiki in [wikipedia(for: app), "en"] {
            guard let title = links["\(wiki)wiki"]?.title,
                  let answer: Extracts = await ask("\(wiki).wikipedia.org", [
                    "action": "query", "prop": "extracts", "exintro": "1", "explaintext": "1", "redirects": "1",
                    "formatversion": "2", "titles": title, "variant": wiki == "zh" ? app.lowercased() : nil]),
                  let text = answer.query?.pages?.first?.extract?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { continue }
            var page = URLComponents()
            page.scheme = "https"
            page.host = "\(wiki).wikipedia.org"
            page.path = "/wiki/" + title.replacingOccurrences(of: " ", with: "_")
            if let url = page.url { return Biography(text: text, page: url) }
        }
        return nil
    }

    /// "pt-BR" reads Wikipedia's "pt", and Norwegian Bokmål is its "no".
    static func wikipedia(for language: String) -> String {
        let code = language.split(separator: "-").first.map(String.init) ?? "en"
        return code == "nb" ? "no" : code
    }

    private struct Found: Decodable {
        struct Query: Decodable { let search: [Hit]? }
        struct Hit: Decodable { let title: String }
        let query: Query?
    }

    private struct Names: Decodable {
        struct Hit: Decodable {
            struct Match: Decodable { let text: String }
            let id: String, match: Match
        }
        let search: [Hit]?
    }

    private struct Entities: Decodable {
        struct Entity: Decodable {
            struct Link: Decodable { let title: String }
            struct Claim: Decodable { let mainsnak: Snak }
            struct Snak: Decodable { let datavalue: Value? }
            struct Value: Decodable { let value: String }
            struct Claims: Decodable { let P2722: [Claim]? }
            let sitelinks: [String: Link]?, claims: Claims?

            enum CodingKeys: CodingKey { case sitelinks, claims }
            /// Without any, Wikidata answers an empty list where an object goes.
            init(from decoder: Decoder) throws {
                let answer = try decoder.container(keyedBy: CodingKeys.self)
                sitelinks = try? answer.decode([String: Link].self, forKey: .sitelinks)
                claims = try? answer.decode(Claims.self, forKey: .claims)
            }
        }
        let entities: [String: Entity]?
    }

    private struct Extracts: Decodable {
        struct Query: Decodable { let pages: [Page]? }
        struct Page: Decodable { let extract: String? }
        let query: Query?
    }

    /// Deezer ids of whoever has this for a name, a real name or an old one. Nil when the
    /// call failed.
    private static func deezerIds(goingBy name: String) async -> [String]? {
        guard let hits: Names = await ask("www.wikidata.org", [
            "action": "wbsearchentities", "type": "item", "language": "en", "limit": "7", "search": name]) else { return nil }
        let ids = (hits.search ?? []).filter { SongQuery.fold($0.match.text) == SongQuery.fold(name) }.map(\.id)
        guard !ids.isEmpty else { return [] }
        guard let entities = await entities(ids, "claims") else { return nil }
        return ids.flatMap { entities[$0]?.claims?.P2722 ?? [] }.compactMap(\.mainsnak.datavalue?.value)
    }

    private static func items(_ search: String) async -> [String] {
        let found: Found? = await ask("www.wikidata.org", [
            "action": "query", "list": "search", "srlimit": "1", "srsearch": search])
        return found?.query?.search?.map(\.title) ?? []
    }

    private static func entities(_ ids: [String], _ props: String) async -> [String: Entities.Entity]? {
        let answer: Entities? = await ask("www.wikidata.org", [
            "action": "wbgetentities", "props": props, "ids": ids.joined(separator: "|")])
        return answer?.entities
    }

    /// Answers may be a week old: the system's own cache then serves the page opened again.
    private static func ask<T: Decodable>(_ host: String, _ parameters: [String: String?]) async -> T? {
        var url = URLComponents()
        url.scheme = "https"
        url.host = host
        url.path = "/w/api.php"
        url.queryItems = parameters.compactMap { key, value in value.map { URLQueryItem(name: key, value: $0) } }
            .sorted { $0.name < $1.name }
            + ["maxage", "smaxage"].map { URLQueryItem(name: $0, value: "604800") }
            + [URLQueryItem(name: "format", value: "json")]
        guard let address = url.url else { return nil }
        var request = URLRequest(url: address, timeoutInterval: 10)
        request.setValue("Aura/1.0.0 (https://github.com/adrbn)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                AppLogger.shared.log("🪪 \(host) answered \((response as? HTTPURLResponse)?.statusCode ?? 0)", level: .warning)
                return nil
            }
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            AppLogger.shared.log("🪪 \(host): \(error.localizedDescription)", level: .debug)
            return nil
        }
    }
}
