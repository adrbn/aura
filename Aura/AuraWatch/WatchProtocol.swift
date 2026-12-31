import Foundation

/// What the iPhone tells the watch, and what the watch asks of it, over WatchConnectivity.
///
/// Compiled into both apps, so the two sides can't drift apart. Everything travels as JSON
/// inside the dictionaries WatchConnectivity carries, under these keys.
enum WatchLinkKey {
    static let state = "state"
    static let artwork = "artwork"
    /// How the cover is laid behind the pages (`WatchTone`), measured on the phone with the
    /// same reading its own Now Playing makes. Sent with the artwork.
    static let tone = "tone"
    static let command = "command"
    /// Sent by the watch when it opens: the reply is the current state.
    static let hello = "hello"
    /// The phone's server, as a `WatchServer`, beside that reply; empty without one.
    static let server = "server"
    /// A `WatchRequest` from the watch's library; the answer comes back under `reply`, or
    /// for covers under `covers`, as small JPEGs by cover id.
    static let request = "request"
    static let reply = "reply"
    static let covers = "covers"
    /// The bytes a `WatchPiece` asked for, beside their `WatchPiece.Answer` under `reply`.
    static let sound = "sound"
    /// What the watch plays by itself, as a `WatchNowPlaying` without a song when it's
    /// nothing; and what the phone, its remote then, asks of it: a `WatchOrder`, with the
    /// time it was `sent`.
    static let here = "here"
    static let order = "order"
    static let sent = "sent"
    /// Songs played on the watch away from the phone (`WatchOffline.Play`), queued with
    /// transferUserInfo so they reach the phone whenever it's next in range.
    static let plays = "plays"
    /// The id of a song asked for that the phone couldn't send, and why under `reason`.
    static let unsent = "unsent"
    static let reason = "reason"
}

/// Something in the library the watch can list, open or play: a mix, a playlist, an album,
/// an artist or a song, named as the phone names it.
struct WatchItem: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        case mix, playlist, favorites, album, artist, song
    }

    let kind: Kind
    let id: String
    let title: String
    let subtitle: String
    /// The cover's id on the server, or an address for a release not on it yet; a mix's is
    /// the name of the cover the phone draws for it.
    let coverArt: String?
    /// A song's album and first artist, for the options a long press opens.
    var albumId: String? = nil
    var albumTitle: String? = nil
    var artistId: String? = nil
}

/// The library's front page: what the phone's Home makes for you, and the playlists.
struct WatchShelf: Codable, Equatable, Sendable {
    var mixes: [WatchItem] = []
    var playlists: [WatchItem] = []
    /// What was on last, to take up again; nil from a phone that doesn't send it.
    var resume: WatchResume?
}

/// A mix, a playlist, an album or an artist that was playing, and the song it stopped on.
struct WatchResume: Codable, Equatable, Sendable {
    let item: WatchItem
    let songId: String
    let songTitle: String

    /// The last two, the latest first: one more than is shown, so that while one plays the
    /// other can be offered.
    static func noting(_ new: WatchResume, in past: [WatchResume]) -> [WatchResume] {
        Array(([new] + past.filter { !$0.isSame(as: new.item) }).prefix(2))
    }

    /// The latest one not playing right now.
    static func offered(from past: [WatchResume], playing: WatchItem?) -> WatchResume? {
        past.first { resume in playing.map { !resume.isSame(as: $0) } ?? true }
    }

    /// By name rather than whole: a mix's subtitle changes as it's made again.
    func isSame(as other: WatchItem) -> Bool { item.kind == other.kind && item.id == other.id }
}

/// How long until the music stops.
enum WatchSleep: Codable, Equatable, Hashable, Sendable {
    case off, endOfSong
    case minutes(Int)
}

/// What's in a mix, a playlist, an album or an artist: its songs, and an artist's albums.
struct WatchListing: Codable, Equatable, Sendable {
    var songs: [WatchItem] = []
    var albums: [WatchItem] = []
    /// An artist's picture, for a page opened from a song, which knows the artist but not
    /// the picture.
    var coverArt: String?
}

struct WatchSearchResults: Codable, Equatable, Sendable {
    var songs: [WatchItem] = []
    var albums: [WatchItem] = []
    var artists: [WatchItem] = []

    var isEmpty: Bool { songs.isEmpty && albums.isEmpty && artists.isEmpty }
}

/// Where the phone can play: itself, another Aura, a Cast speaker.
struct WatchDevice: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case phone, aura, cast }

    let kind: Kind
    let name: String
    let symbol: String
    var isPlaying: Bool
}

/// What the watch asks of the phone, answered in the reply.
enum WatchRequest: Codable, Sendable {
    case shelf
    case open(WatchItem)
    case search(String)
    /// At most a handful at a time, so the reply stays well under WatchConnectivity's limit.
    case covers([String])
    case devices
    case piece(WatchPiece)
}

/// A stretch of a song's file, fetched by the watch while it plays what came before.
struct WatchPiece: Codable, Sendable {
    let songId: String
    /// Where in the song to begin, for the first one; the next ones say from which byte.
    var at: TimeInterval = 0
    var offset: Int?

    struct Answer: Codable, Sendable {
        let offset: Int
        /// The second the first piece begins at; nil for a file that only plays whole.
        let start: TimeInterval?
        /// The second the file goes up to with this piece.
        let end: TimeInterval
        /// The file's size, once the phone has all of it.
        let total: Int?
        let ext: String
        let duration: TimeInterval
        let song: WatchItem
    }
}

/// A song on its way to the watch, playable before it's whole: the pieces from the second it
/// was asked from, then the ones before them.
struct WatchSound {
    /// As much sound as this is here before a song starts.
    static let enough = 6.0

    let id = UUID()
    let from: TimeInterval
    private(set) var ext = "mp3"
    private(set) var duration: TimeInterval = 0
    /// The file up to `cut`, and from there on.
    private(set) var head = Data()
    private(set) var tail = Data()
    private(set) var cut = 0
    /// The seconds `tail` goes from and up to.
    private(set) var start: TimeInterval = 0
    private(set) var end: TimeInterval = 0
    private var total: Int?

    init(from: TimeInterval) { self.from = from }

    /// Everything from `start` on is here.
    var hasEnd: Bool { total.map { cut + tail.count >= $0 } ?? false }
    var isWhole: Bool { hasEnd && head.count >= cut }

    func plays(from position: TimeInterval) -> Bool {
        !tail.isEmpty && start <= position + 0.1 && (hasEnd || end - position >= Self.enough - 0.1)
    }

    /// Where to take over from the phone, which plays on meanwhile: where it is, or a little
    /// before when the pieces come hardly faster than it plays.
    func takeover(at position: TimeInterval) -> TimeInterval? {
        let from = hasEnd ? position : max(start, min(position, end - Self.enough))
        return plays(from: from) ? from : nil
    }

    /// Whether what comes next leads to this second soon, rather than asking again from there.
    func isNear(_ position: TimeInterval) -> Bool {
        tail.isEmpty ? abs(position - from) < 20 : position >= start - 0.1 && (hasEnd || position < end + 20)
    }

    func next(_ songId: String) -> WatchPiece {
        if tail.isEmpty { return WatchPiece(songId: songId, at: from) }
        return WatchPiece(songId: songId, offset: hasEnd ? head.count : cut + tail.count)
    }

    mutating func add(_ piece: WatchPiece.Answer, _ bytes: Data) {
        total = piece.total ?? total
        ext = piece.ext
        duration = piece.duration
        if tail.isEmpty {
            cut = piece.offset
            start = piece.start ?? 0
        }
        if piece.offset == cut + tail.count {
            tail.append(bytes)
            end = piece.end
        } else if piece.offset == head.count {
            head.append(bytes.prefix(cut - head.count))
        }
    }
}

/// The player as the watch shows it.
///
/// The position isn't streamed: the phone sends where it was and when, and the watch
/// counts on from there while it plays. A new snapshot comes when anything else changes,
/// or when the two clocks drift apart — a seek, a stall.
struct WatchNowPlaying: Codable, Equatable {
    struct Line: Codable, Equatable {
        /// Already shifted by the lyrics offset set on the phone: compare to `elapsed`.
        let time: TimeInterval?
        let text: String
        /// The words measured one by one, when the phone has them: each one's text and start.
        var pieces: [String]? = nil
        var cues: [TimeInterval]? = nil
    }

    struct Upcoming: Codable, Equatable, Identifiable {
        let songId: String
        let title: String
        let artist: String
        /// Where it sits, so the phone can check it's still the same song before playing it.
        let slot: Int
        /// Added with Play Next, rather than the rest of the queue.
        let isQueued: Bool
        var albumId: String? = nil
        var artistId: String? = nil
        var id: String { "\(isQueued ? "q" : "a")\(slot)-\(songId)" }
    }

    var songId: String?
    var title = ""
    var artist = ""
    /// Where the song's title and artist lead: its album and its first credited artist, as
    /// the phone knows them. Nil for a song that is on neither (a preview).
    var albumId: String?
    var albumTitle: String?
    var artistId: String?
    /// Where the music was started, as the phone's player names it, and the page that opens
    /// from it: nil for a queue, a search or a station.
    var sourceName: String?
    var source: WatchItem?
    var artworkId: String?
    var isPlaying = false
    var position: TimeInterval = 0
    var positionDate = Date()
    /// The playback speed; nil from a phone that doesn't send it.
    var rate: Double?
    var duration: TimeInterval = 0
    var isFavorite = false
    /// No longer used: a watch app not yet updated can't read a message without it.
    var isSavingFavorite = false
    /// A preview can't be starred: it isn't on the server.
    var canFavorite = false
    var lyrics: [Line] = []
    var upNext: [Upcoming] = []
    /// The app's accent, as red, green and blue.
    var accent: [Double] = [1, 1, 1]
    /// Word-by-word lyrics, as set on the phone (a beta there).
    var karaoke = false
    /// "Blur Other Lines", as set on the phone; nil from a phone that doesn't send it.
    var blursLines: Bool?
    /// Shuffle, repeat and the sleep timer as set on the phone; nil from a phone that
    /// doesn't send them, and for songs the watch plays itself.
    var shuffled: Bool?
    var repeats: String?
    var sleepEnds: Date?
    var sleepAtSongEnd: Bool?

    /// Whether the phone can be told to shuffle, repeat or stop later.
    var hasModes: Bool { shuffled != nil }
    var sleeps: Bool { sleepEnds != nil || sleepAtSongEnd == true }

    /// The rate of a song the watch still waits for the sound of: it stands still, and never
    /// quite, as times are divided by it.
    static let waiting = 0.001
    /// Heard right now, not only asked for.
    var sounds: Bool { isPlaying && rate != Self.waiting }

    /// Whether what the watch last said it plays still holds. It says each song and each
    /// pause: a song long over means it's closed or out of reach, a long pause that it's done.
    func isLive(at date: Date) -> Bool {
        let left = sounds ? (duration > 0 ? duration - position + 60 : 900) : 120
        return songId != nil && date < positionDate.addingTimeInterval(left)
    }

    /// Paused, what the watch played by itself leaves its screen to the phone once that one
    /// plays. An older word doesn't count: the phone's, from before the watch took over.
    func givesWay(to phone: WatchNowPlaying) -> Bool {
        !isPlaying && phone.isPlaying && phone.positionDate > positionDate
    }

    func elapsed(at date: Date) -> TimeInterval {
        guard isPlaying else { return position }
        let moved = position + date.timeIntervalSince(positionDate) * (rate ?? 1)
        return duration > 0 ? min(moved, duration) : moved
    }

    /// The other way round: when the song reaches `time`, playing on as it is.
    func date(of time: TimeInterval) -> Date {
        positionDate.addingTimeInterval((time - position) / (rate ?? 1))
    }

    /// The same apart from where it is in the song.
    func matches(_ other: WatchNowPlaying) -> Bool {
        var mine = self, theirs = other
        mine.position = 0; mine.positionDate = .distantPast
        theirs.position = 0; theirs.positionDate = .distantPast
        // Worked out from the time left at each message, so never twice the very same.
        if let my = mine.sleepEnds, let their = theirs.sleepEnds, abs(my.timeIntervalSince(their)) < 3 {
            mine.sleepEnds = their
        }
        return mine == theirs
    }
}

/// The blurred cover's treatment: black laid over it so white text reads on a pale cover,
/// and for a very dark one its liveliest colour, screened back in — the phone's
/// `BackdropTone`, carried over.
struct WatchTone: Codable, Equatable {
    var veil = 0.22
    /// Red, green and blue; nil for any cover but a dark one.
    var vibrant: [Double]?

    /// Colour comes back as the veil deepens, so a darkened cover isn't a greyed one.
    var saturation: Double { 1 + max(0, veil - 0.22) * 1.2 }
}

enum WatchCommand: Codable, Equatable {
    case playOn(WatchDevice)
    case addToPlaylist(WatchItem, WatchItem)
    case playPause
    case next
    case previous
    case favorite
    case playSomething
    case seek(TimeInterval)
    case play(WatchNowPlaying.Upcoming)
    /// A mix, a playlist, an album or an artist's top songs, from the song at `index`, or
    /// shuffled; a song on its own, as the phone plays a search result.
    case playItem(WatchItem, index: Int, shuffled: Bool)
    /// A song or a whole collection, after the song playing or at the end of the queue.
    case playNext(WatchItem)
    case addToQueue(WatchItem)
    /// Takes up what was playing before, from the song it stopped on.
    case resume(WatchResume)
    case shuffle
    /// Off, all, one, as the phone's button turns.
    case nextRepeat
    case sleep(WatchSleep)
    /// The songs of a mix, a playlist, an album or an artist, sent as files to keep on the
    /// watch — at most `WatchOffline.songLimit`, as the watch lists them — but the ones it
    /// already `has`.
    /// `sheets`: the songs whose cover and words the watch already keeps.
    case sendToWatch(WatchItem, has: [String], sheets: [String]? = nil)
}

/// What the phone asks of the watch while the watch plays by itself.
enum WatchOrder: Codable, Equatable, Sendable {
    case play(Bool)
    case next, previous, seek(TimeInterval)
    case start([WatchItem], source: WatchItem?, at: TimeInterval)
    /// The rest of the queue, as long as the song it follows is still on.
    case upNext([WatchItem], after: String)
    case stop
    /// The most songs an order or the watch's own word carries: a message holds 64 KB.
    static let most = 100
}

/// What the watch keeps to play on its own, without the phone.
enum WatchOffline {
    /// As many songs of a collection as the watch lists.
    static let songLimit = 100
    /// A transferred file's metadata: which song it is, and the extension it plays by.
    static let songKey = "songId"
    static let extensionKey = "ext"
    /// The extension of a `Sheet`, sent and kept beside the song's own file.
    static let sheetExtension = "sheet"

    /// What a kept song shows when it plays without the phone: its cover and its words.
    struct Sheet: Codable, Sendable {
        var cover: Data?
        var tone: WatchTone?
        var lines: [WatchNowPlaying.Line] = []
        var karaoke = false
        var blursLines: Bool?
    }

    /// A collection kept on the watch: the songs it listed when it was kept, and which of
    /// them have arrived.
    /// A song heard on the watch, for the phone to scrobble at the time it was played.
    struct Play: Codable, Sendable {
        let songId: String
        let at: Date
    }

    struct Collection: Codable, Identifiable, Sendable {
        let item: WatchItem
        let songs: [WatchItem]
        var id: WatchItem { item }
    }
}

extension WatchNowPlaying.Line {
    init(_ line: LyricsLine, offset: TimeInterval) {
        // To the hundredth: a message holds 64 KB, and an unrounded time takes twenty characters.
        func shifted(_ time: TimeInterval) -> TimeInterval { ((time - offset) * 100).rounded() / 100 }
        time = line.time.map(shifted)
        text = line.text
        pieces = line.words?.map(\.text)
        cues = line.words?.map { shifted($0.start) }
    }

    /// The line as `LyricWordTiming` reads it, on the phone and on the watch alike.
    var sheet: LyricsLine {
        let words = pieces.flatMap { pieces in
            cues.map { zip(pieces, $0).enumerated().map { LyricWord(id: $0.offset, text: $0.element.0, start: $0.element.1) } }
        }
        return LyricsLine(time: time, text: text, words: words)
    }
}

extension WatchNowPlaying {
    /// Whether white stops reading on this accent, by the phone's own measure (`Color.isPale`).
    static func isPale(_ rgb: [Double]) -> Bool {
        guard rgb.count == 3 else { return true }
        let linear = rgb.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2] > 0.75
    }
}
