import Testing
import Foundation
@testable import Aura

/// A small feed with what real ones throw at the parser: the itunes namespace, HTML show
/// notes in CDATA, three ways of writing a length, a nested <image> title, and an item
/// with nothing to play.
struct PodcastFeedParserTests {
    let feed = """
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
      <channel>
        <title>The Show</title>
        <itunes:author>Jane Host</itunes:author>
        <image><url>https://example.com/old.jpg</url><title>Not the title</title></image>
        <itunes:image href="http://example.com/art.jpg"/>
        <item>
          <title>Older</title>
          <guid>ep-1</guid>
          <pubDate>Tue, 01 Dec 2026 08:00:00 +0000</pubDate>
          <itunes:duration>62:03</itunes:duration>
          <enclosure url="https://example.com/1.mp3" type="audio/mpeg" length="1"/>
          <description><![CDATA[<p>Hello &amp; welcome</p><p>Second</p>]]></description>
        </item>
        <item>
          <title>Newer</title>
          <pubDate>Wed, 9 Dec 2026 08:00:00 GMT</pubDate>
          <itunes:duration>3723</itunes:duration>
          <enclosure url="https://example.com/2.mp3" type="audio/mpeg" length="1"/>
          <itunes:summary>Plain notes</itunes:summary>
        </item>
        <item><title>Text only</title><guid>ep-3</guid></item>
      </channel>
    </rss>
    """

    @Test func readsChannelAndEpisodes() throws {
        let podcast = try #require(PodcastFeedParser.parse(Data(feed.utf8), feedURL: "https://example.com/feed"))
        #expect(podcast.title == "The Show")
        #expect(podcast.author == "Jane Host")
        #expect(podcast.artworkURL == "https://example.com/art.jpg")
        #expect(podcast.episodes.map(\.title) == ["Newer", "Older"])

        let newer = podcast.episodes[0], older = podcast.episodes[1]
        #expect(newer.guid == "https://example.com/2.mp3")
        #expect(newer.duration == 3723)
        #expect(newer.summary == "Plain notes")
        #expect(older.guid == "ep-1")
        #expect(older.duration == 3723)
        #expect(older.enclosureURL == "https://example.com/1.mp3")
        #expect(older.summary == "Hello & welcome\nSecond")
        #expect(older.date != nil && newer.date != nil)
        #expect(older.id != newer.id)
    }

    @Test func lengths() {
        #expect(PodcastFeedParser.seconds("1:02:03") == 3723)
        #expect(PodcastFeedParser.seconds("45.5") == 45)
        #expect(PodcastFeedParser.seconds("") == nil)
        #expect(PodcastFeedParser.seconds("abc") == nil)
    }

    @Test func notAFeed() {
        #expect(PodcastFeedParser.parse(Data("<html><body>Hi</body></html>".utf8), feedURL: "x") == nil)
    }
}
