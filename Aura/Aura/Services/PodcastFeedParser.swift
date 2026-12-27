import Foundation
import CryptoKit

/// Reads a podcast's RSS 2.0 feed, with Apple's `itunes:` tags, into a `Podcast`: the
/// channel's title, author and artwork, and each episode that has something to play.
/// Navidrome has no podcasts of its own to offer, so the app reads the feeds itself.
final class PodcastFeedParser: NSObject, XMLParserDelegate {
    /// The feed, or nil when the data isn't one (an HTML page, an empty answer).
    static func parse(_ data: Data, feedURL: String) -> Podcast? {
        let reader = PodcastFeedParser(feedURL: feedURL)
        let parser = XMLParser(data: data)
        parser.delegate = reader
        // A feed broken near its end still gave its channel and the episodes before it.
        _ = parser.parse()
        guard !reader.title.isEmpty else { return nil }
        let episodes = reader.episodes.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        return Podcast(feedURL: feedURL, title: reader.title, author: reader.author,
                       artworkURL: reader.artwork.map(secure), episodes: episodes)
    }

    /// An `http` picture never shows (covers load over https only): most hosts serve both.
    static func secure(_ address: String) -> String {
        address.hasPrefix("http://") ? "https://" + address.dropFirst("http://".count) : address
    }

    /// One id per episode of one feed, short enough for the player's song id.
    static func episodeId(feedURL: String, guid: String) -> String {
        SHA256.hash(data: Data("\(feedURL)\n\(guid)".utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
    }

    /// "1:02:03", "62:03" or "3723" (seconds, sometimes with a fraction).
    static func seconds(_ text: String) -> Int? {
        let parts = text.split(separator: ":").map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        let total = parts.reduce(0.0) { $0 * 60 + ($1 ?? 0) }
        return total > 0 ? Int(total) : nil
    }

    /// RSS dates are RFC 822, written every which way.
    private static let dateFormatters: [DateFormatter] = [
        "EEE, d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm:ss zzz", "EEE, d MMM yyyy HH:mm Z",
        "d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm:ss zzz", "EEE, d MMM yyyy",
    ].map { format in
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }

    static func date(_ text: String) -> Date? {
        for formatter in dateFormatters { if let date = formatter.date(from: text) { return date } }
        return ISO8601DateFormatter().date(from: text)
    }

    /// The show notes as plain text: tags out, paragraphs kept as line breaks.
    static func plainText(_ html: String) -> String {
        var text = html.replacingOccurrences(of: #"<\s*(br|/p|/li|/div)[^>]*>"#, with: "\n",
                                             options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        for (entity, character) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""),
                                    ("&#39;", "'"), ("&apos;", "'"), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        text = text.replacingOccurrences(of: #"\n\s*\n+"#, with: "\n\n", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Reading

    private struct Draft {
        var guid: String?, title: String?, pubDate: String?, duration: String?
        var enclosure: String?, description: String?, summary: String?
    }

    private let feedURL: String
    private var stack: [String] = []
    private var text = ""
    private var title = ""
    private var author: String?
    private var artwork: String?
    private var draft: Draft?
    private var episodes: [PodcastEpisode] = []

    private init(feedURL: String) { self.feedURL = feedURL }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        let parent = stack.last
        stack.append(name)
        text = ""
        switch name {
        case "item": draft = Draft()
        case "enclosure": draft?.enclosure = attributes["url"]
        // The channel's own square picture wins over the older <image><url>.
        case "itunes:image" where parent == "channel": if let href = attributes["href"] { artwork = href }
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, foundCDATA block: Data) { text += String(decoding: block, as: UTF8.self) }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        stack.removeLast()
        let parent = stack.last
        if parent == "item", draft != nil {
            switch name {
            case "guid": draft?.guid = value
            case "title": draft?.title = value
            case "pubDate": draft?.pubDate = value
            case "itunes:duration": draft?.duration = value
            case "description": draft?.description = value
            case "itunes:summary": draft?.summary = value
            default: break
            }
        } else if name == "item" {
            finishEpisode()
        } else if parent == "channel" {
            switch name {
            case "title": title = value
            case "itunes:author": author = value.isEmpty ? nil : value
            default: break
            }
        } else if name == "url", parent == "image", stack.dropLast().last == "channel", artwork == nil, !value.isEmpty {
            artwork = value
        }
    }

    private func finishEpisode() {
        defer { draft = nil }
        guard let draft, let enclosure = draft.enclosure, !enclosure.isEmpty else { return }
        let guid = draft.guid.flatMap { $0.isEmpty ? nil : $0 } ?? enclosure
        let notes = draft.description.flatMap { $0.isEmpty ? nil : $0 } ?? draft.summary ?? ""
        episodes.append(PodcastEpisode(
            id: Self.episodeId(feedURL: feedURL, guid: guid),
            guid: guid,
            title: draft.title.flatMap { $0.isEmpty ? nil : $0 } ?? guid,
            date: draft.pubDate.flatMap(Self.date),
            duration: draft.duration.flatMap(Self.seconds),
            enclosureURL: enclosure,
            summary: Self.plainText(notes)))
    }
}
