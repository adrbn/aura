#if os(iOS)
import ActivityKit
import UIKit
#endif
import Foundation
import Observation

#if !APPSTORE_BUILD

/// A release on its way from Soulseek into the library — or one of its songs.
struct ReleaseFetch: Codable, Identifiable, Equatable {
    enum Stage: String, Codable {
        case searching, downloading, importing, ready, failed
    }

    let release: RadarRelease
    /// The one song asked for, when it isn't the whole release.
    let track: SoulseekPick.Track?
    /// The preview whose heart started it.
    let liked: String?
    var stage: Stage = .searching
    /// Copies of it Soulseek turned up.
    var found = 0
    /// The picked copy's format: "FLAC", "MP3 320".
    var format: String?
    /// Of the picked copy's files, how many are in — optional so fetches saved before it still load.
    var tracksDone: Int?
    /// Of each song, by its track id, how much is in: 1 once whole. Optional, as `tracksDone`.
    var parts: [Int: Double]?
    var progress: Double = 0
    var bytesPerSecond: Double = 0
    var queuePlace: Int?
    var downloaded: Date?
    var failure: String?
    var failedAt: Date?
    /// The peers already asked, so a second attempt goes to someone else.
    var tried: [String] = []
    /// The download under way — who from, and which file is which track — so a relaunch
    /// follows it rather than starting over.
    var peer: String?
    var wanted: [String: Int] = [:]
    var total: Int64 = 0
    var trackCount = 0
    /// The songs a library album is missing, when it's being completed rather than a release
    /// or one song got — and the album they're to join.
    var missing: [SoulseekPick.Track]? = nil
    var album: String? = nil
    /// Where it ended up in the library: the album's id, and its name.
    var landed: String? = nil
    var landedIn: String? = nil

    var id: String { missing != nil ? Self.restId(release.id) : Self.id(release.id, track: track?.id) }
    /// The song when only one is asked for, missing ones included; else the release.
    var title: String { track?.title ?? (missing?.count == 1 ? missing?.first?.title : nil) ?? release.title }
    var isActive: Bool { stage != .ready && stage != .failed }

    /// How much of one song is in, while the release downloads.
    func share(of track: Int) -> Double? {
        if parts?[track] == 1, isActive { return stage == .importing ? nil : 1 }
        return stage == .downloading ? parts?[track] ?? 0 : nil
    }

    /// Whether the song comes with it: an album is filed without the few nobody could send.
    func covers(_ track: Int) -> Bool {
        guard stage == .importing || stage == .ready, let parts else { return true }
        return parts[track] == 1
    }

    static func id(_ releaseId: String, track trackId: Int?) -> String {
        trackId.map { "\(releaseId)/\($0)" } ?? releaseId
    }

    /// The fetch of the songs a library album is missing from a release.
    static func restId(_ releaseId: String) -> String { "\(releaseId)/rest" }
}

/// Gets a radar release onto the server without anyone choosing files: searches Soulseek,
/// picks the best folder, downloads it — trying the next peer when one stalls — then waits
/// for the server to import it and nudges its scan, so it plays from the library as soon as
/// it can. Each step shows above the mini player and on the Lock Screen.
///
/// The server's import sets the pace: however often it sweeps its downloads folder, and how
/// old a file must be first. `ImportPace` learns it from the fetches that land.
@MainActor
@Observable
final class ReleaseFetcher {
    static let shared = ReleaseFetcher()

    private(set) var fetches: [ReleaseFetch] = []
    /// Releases the server has in part, from songs fetched one by one: the radar keeps
    /// listing them so the rest can be had, until the server has them whole.
    private(set) var picked: Set<String> = []
    /// Fetches whose card was put away: they carry on, out of sight.
    private(set) var hidden: Set<String> = []
    /// What came in, and what didn't, newest first: the Get It list still says so once the
    /// card has gone.
    private(set) var ended: [ReleaseFetch] = []
    @ObservationIgnored private var isSettling = false
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    /// The ended cards' time on screen, running out.
    @ObservationIgnored private var leaving: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private let activities = ReleaseFetchActivities()

    private static let storeKey = "release_fetches_v1"
    private static let pickedKey = "release_fetch_picked_v1"
    private static let hiddenKey = "release_fetch_hidden_v1"
    private static let endedKey = "release_fetch_ended_v1"
    private static let endedKept = 30
    /// Stop listening for more answers once a complete copy from a free peer is in hand.
    private static let searchWindow: TimeInterval = 25
    private static let earlyPick: TimeInterval = 6
    private static let maxAttempts = 3
    /// A peer that sends nothing for this long is passed over — unless it's the last one.
    private static let stallLimit: TimeInterval = 90
    private static let lastStallLimit: TimeInterval = 20 * 60
    /// Halfway there with nothing yet: time to ask the server to look — but never later than
    /// five minutes in. Tied to the estimate alone it fed itself: a long estimate put off the
    /// scan, the late scan made the import long, and that became the next estimate.
    private static var firstScan: TimeInterval { min(ImportPace.estimate / 2, 5 * 60) }
    private static let scanEvery: TimeInterval = 4 * 60
    private static let importLimit: TimeInterval = 90 * 60
    private static let readyShown: TimeInterval = 2 * 60
    // A failure is read once, then it is clutter: a day on the banner kept a card no one
    // could act on sitting above the player, back again at every launch.
    private static let failedKept: TimeInterval = 60

    /// Soulseek is the sideload build's, behind its beta switch.
    var isAvailable: Bool { AppSettings.shared.betaFeaturesEnabled }

    /// The fetches worth a banner: running ones first, then what just finished.
    var visible: [ReleaseFetch] {
        fetches.filter(\.isActive) + fetches.filter { !$0.isActive }
    }

    private init() {
        fetches = Self.load(Self.storeKey)
        ended = Self.load(Self.endedKey)
        // Cards left on the Lock Screen by an earlier run — a fetch since finished, failed
        // or forgotten — have nobody left to end them.
        activities.endAll(except: Set(fetches.filter(\.isActive).map(\.id)))
        picked = Set(UserDefaults.standard.stringArray(forKey: Self.pickedKey) ?? [])
        hidden = Set(UserDefaults.standard.stringArray(forKey: Self.hiddenKey) ?? [])
            .intersection(fetches.map(\.id))
        // Whatever was under way when the app last quit picks up where it was.
        for fetch in fetches where fetch.isActive { start(fetch.id) }
        recheckArrived()
        // A finished card restored here lost the timer that would have let it go.
        for fetch in fetches where !fetch.isActive { letGo(fetch.id) }
        #if os(iOS)
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                               object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ReleaseFetcher.shared.wentAway() }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification,
                                               object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                if ReleaseFetcher.shared.fetches.contains(where: \.isActive) { ArrivalNotice.shared.plan() }
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification,
                                               object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ReleaseFetcher.shared.returning() }
        }
        #endif
    }

    func fetch(for id: String) -> ReleaseFetch? { fetches.first { $0.id == id } }

    // MARK: Commands

    /// Starts fetching a release, or one of its songs — or does nothing if it is already on
    /// its way, the song included when the whole release is.
    func get(_ release: RadarRelease, track: SoulseekPick.Track? = nil, liking title: String? = nil) {
        guard isAvailable else { return }
        let fetch = ReleaseFetch(release: release, track: track, liked: title)
        if let existing = self.fetch(for: fetch.id), existing.stage != .failed { return }
        if track != nil, let whole = self.fetch(for: release.id), whole.stage != .failed { return }
        begin(fetch)
        #if os(macOS)
        // The Mac has no Live Activity: a toast says it's under way, the card follows it.
        ToastManager.shared.show(String(localized: "On its way"), icon: "arrow.down.circle.fill")
        #endif
    }

    /// Starts fetching the songs a library album is missing, as the release it's a copy of —
    /// or does nothing if they're already on their way.
    func complete(_ release: RadarRelease, missing tracks: [SoulseekPick.Track], album albumId: String) {
        guard isAvailable, !tracks.isEmpty else { return }
        let fetch = ReleaseFetch(release: release, track: nil, liked: nil, missing: tracks, album: albumId)
        // A finished one may have left some out: asking again goes for what's still missing.
        if let existing = self.fetch(for: fetch.id), existing.isActive { return }
        begin(fetch)
    }

    /// Asked for again, it starts over in full view, even if its last card was put away.
    private func begin(_ fetch: ReleaseFetch) {
        fetches.removeAll { $0.id == fetch.id }
        ended.removeAll { $0.id == fetch.id }
        hidden.remove(fetch.id)
        fetches.insert(fetch, at: 0)
        save()
        start(fetch.id)
        #if os(iOS)
        ArrivalNotice.shared.ask()
        #endif
    }

    /// Lets go of the picked releases the server now has whole — however the rest came —
    /// and of those the radar no longer lists. A song fetched on its own used to keep its
    /// release listed as missing for good, a one-song single included.
    func settlePicked() async {
        guard !isSettling, !picked.isEmpty, let radar = RadarService.shared.current else { return }
        isSettling = true
        defer { isSettling = false }
        for id in picked where !fetches.contains(where: { $0.release.id == id && $0.isActive }) {
            guard let release = radar.releases.first(where: { $0.id == id }) else {
                picked.remove(id)
                continue
            }
            if await RadarService.shared.settle(release) { picked.remove(id) }
        }
        savePicked()
    }

    /// The song a preview plays, fetched.
    func get(preview song: Song) {
        if let release = RadarService.shared.release(of: song) {
            get(release, track: Self.track(of: song, in: release), liking: song.title)
            return
        }
        // Not from the radar or a search of this session — a Discover Daily song: its release
        // is asked of Deezer by the track. Turned away before, the heart did nothing.
        Task {
            guard let release = await RadarCatalog.release(ofTrack: song.id.replacingOccurrences(of: "deezer-", with: ""), like: song)
            else {
                ToastManager.shared.show(String(localized: "Deezer couldn't be reached"), icon: "exclamationmark.triangle")
                return
            }
            RadarService.shared.remember([release])
            get(release, track: Self.track(of: song, in: release), liking: song.title)
        }
    }

    /// What's under way for a preview's song: its own fetch, or its whole release's.
    func fetch(covering song: Song) -> ReleaseFetch? {
        guard let release = RadarService.shared.release(of: song) else { return nil }
        let own = Self.track(of: song, in: release).flatMap { fetch(for: ReleaseFetch.id(release.id, track: $0.id)) }
        let whole = fetch(for: release.id)
        if let whole, whole.stage != .failed { return whole }
        return own ?? whole
    }

    /// A preview's song as Deezer lists it — with its real length, when the release's track
    /// list is at hand, since the preview only runs thirty seconds.
    private static func track(of song: Song, in release: RadarRelease) -> SoulseekPick.Track? {
        guard let id = Int(song.id.replacingOccurrences(of: "deezer-", with: "")) else { return nil }
        if let listed = RadarService.shared.trackLists[release.id]?.tracks.first(where: { $0.id == id }) {
            return SoulseekPick.Track(listed)
        }
        return SoulseekPick.Track(id: id, title: song.title, seconds: nil, position: song.track)
    }

    func retry(_ id: String) {
        guard let fetch = all.first(where: { $0.id == id }), fetch.stage == .failed else { return }
        bringBack(fetch)
        // Failed after the download: only the wait for the server needs doing again. Before
        // it, every peer gets asked afresh — the one that couldn't send may be back.
        update(id) {
            $0.stage = $0.downloaded == nil ? .searching : .importing
            $0.failure = nil
            if $0.downloaded != nil { $0.downloaded = Date() } else { $0.tried = [] }
        }
        start(id)
    }

    /// Downloaded but given up on: the server may have added it since, filed under another
    /// album than the one fetched. One look each, when the list is opened or the app starts.
    func recheckArrived() {
        for fetch in all where fetch.stage == .failed && fetch.downloaded != nil {
            Task { [weak self] in
                guard let self, let songs = await self.songs(of: fetch) else { return }
                self.bringBack(fetch)
                await self.finish(fetch.id, songs: songs)
            }
        }
    }

    /// The Get It list: on its way first, card put away or not, then what has ended.
    var all: [ReleaseFetch] { visible + Self.recent(ended).filter { fetch(for: $0.id) == nil } }

    /// What landed leaves the list after a day: it is in the library. What failed stays a
    /// week, to be tried again.
    nonisolated static func recent(_ ended: [ReleaseFetch], now: Date = Date()) -> [ReleaseFetch] {
        ended.filter { fetch in
            let failed = fetch.stage == .failed
            guard let end = failed ? fetch.failedAt : fetch.downloaded else { return false }
            return now.timeIntervalSince(end) < (failed ? 7 : 1) * 86_400
        }
    }

    /// An ended fetch, back among the live ones to be tried again.
    private func bringBack(_ fetch: ReleaseFetch) {
        if self.fetch(for: fetch.id) == nil { fetches.insert(fetch, at: 0) }
    }

    /// The fetches whose card is still up.
    var shown: [ReleaseFetch] { fetches.filter { !hidden.contains($0.id) } }

    /// Puts the card away; the fetch goes on.
    func hide(_ id: String) {
        hidden.insert(id)
        save()
    }

    /// Off the Get It list too.
    func forget(_ id: String) {
        ended.removeAll { $0.id == id }
        dismiss(id)
    }

    func dismiss(_ id: String) {
        tasks[id]?.cancel()
        tasks[id] = nil
        activities.end(id)
        fetches.removeAll { $0.id == id }
        save()
    }

    // MARK: Pipeline

    private func start(_ id: String) {
        tasks[id]?.cancel()
        tasks[id] = Task { [weak self] in
            await self?.run(id)
            self?.tasks[id] = nil
        }
    }

    private func run(_ id: String) async {
        guard let fetch = fetch(for: id) else { return }
        if fetch.stage == .searching || fetch.stage == .downloading {
            guard await obtain(id) else { return }
        }
        guard !Task.isCancelled, self.fetch(for: id)?.stage == .importing else { return }
        await awaitImport(id)
    }

    /// Search, pick, download. True once enough of the release is on the server's disk.
    private func obtain(_ id: String) async -> Bool {
        guard let fetch = fetch(for: id) else { return false }
        var arrived = Set<Int>()
        var askedAgain = false
        // Back from a relaunch mid-download: that download is still running on the server.
        if fetch.stage == .downloading, let peer = fetch.peer, !fetch.wanted.isEmpty {
            arrived = await follow(id, peer: peer, wanted: fetch.wanted, total: fetch.total, isLast: false)
            if Task.isCancelled { return false }
            if arrived.count >= SoulseekPick.required(of: fetch.trackCount) { return imported(id) }
        }

        update(id) { $0.stage = .searching; $0.progress = 0; $0.found = 0; $0.peer = nil; $0.wanted = [:]
            $0.parts = Dictionary(uniqueKeysWithValues: arrived.map { ($0, 1) }) }
        let tracks: [SoulseekPick.Track]
        if let track = fetch.track {
            tracks = [track]
        } else if let missing = fetch.missing {
            tracks = missing
        } else {
            var listed = await RadarService.shared.tracks(of: fetch.release)
            while listed == nil, await asksAgain(&askedAgain) {
                listed = await RadarService.shared.tracks(of: fetch.release)
            }
            if Task.isCancelled { return false }
            guard let deezer = listed else {
                fail(id, String(localized: "Deezer couldn't be reached"))
                return false
            }
            tracks = deezer.map(SoulseekPick.Track.init)
        }
        guard !tracks.isEmpty else {
            fail(id, String(localized: "Deezer lists no tracks for it"))
            return false
        }
        update(id) { $0.trackCount = tracks.count }
        // Last, two of its songs with the album title but no artist: Soulseek's server drops any
        // search naming some artists ("adele" alone comes back empty, "hello 25" finds
        // library\Adele\25). The folders found are still matched on the artist.
        let album = SoulseekPick.words(SongQuery.cleanTitle(fetch.release.title))
        let songs = tracks.map { SoulseekPick.words(SongQuery.cleanTitle($0.title)) }
        // Every song, as a search finds only the files it names: the same folder answering
        // several of them is pooled back into the album.
        let bySong = songs.prefix(12)
            .map { song in (song + album.filter { !song.contains($0) }).joined(separator: " ") }
            .filter { $0.split(separator: " ").count >= 2 }
            .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        // A one-word single ("Forever") has no two-word query without the artist: its year.
        let year = String(fetch.release.released.prefix(4))
        let bare = bySong.isEmpty && songs.count == 1 && year.count == 4 ? [(songs[0] + [year]).joined(separator: " ")] : []
        var queries = (SoulseekPick.queries(artist: fetch.release.artist.name, title: fetch.title) + bySong + bare)[...]
        var candidates: [SoulseekPick.Candidate] = []
        var reachable = false
        // Why nothing came, said as it is: copies too incomplete to take, or searches slskd
        // itself failed, rather than "nobody shares it" for both.
        var mostHeld = 0
        var searchFailed = false

        for attempt in 0..<Self.maxAttempts {
            let tried = Set(self.fetch(for: id)?.tried ?? [])
            let isOpen = { (candidate: SoulseekPick.Candidate) in
                !tried.contains(candidate.username) && candidate.files.keys.contains { !arrived.contains($0) }
            }
            // Down to one peer left to ask, or none: the queries not asked yet may turn up
            // others — and whether anyone's left decides how long the next one is waited on.
            while candidates.filter(isOpen).count < 2, !queries.isEmpty {
                do {
                    let result = try await search(fetch.release, queries: queries, tracks: tracks,
                                                  besides: Set(candidates.map(\.username)), id: id)
                    candidates += result.found
                    queries = result.rest
                    mostHeld = max(mostHeld, result.mostHeld)
                    searchFailed = searchFailed || result.failed
                    reachable = true
                } catch {
                    if Task.isCancelled { return false }
                    if !reachable, error is URLError, await asksAgain(&askedAgain) { continue }
                    if Task.isCancelled { return false }
                    guard reachable else {
                        AppLogger.shared.log("⬇️ slskd search failed: \(error)")
                        // Answering but refusing the sign-in isn't "unreachable": that sent people
                        // checking an address that was right all along.
                        if case SlskdError.authFailedDetail(_, 401) = error {
                            fail(id, String(localized: "slskd refused the sign-in — check the username and password in Settings"))
                            return false
                        }
                        fail(id, String(localized: "Soulseek isn't reachable — check it in Settings"))
                        return false
                    }
                    queries = []
                }
            }
            if Task.isCancelled { return false }
            let open = candidates.filter(isOpen)
            guard let pick = open.first else { break }
            let files = pick.files.filter { !arrived.contains($0.key) }
            let isLast = attempt == Self.maxAttempts - 1 || open.count == 1
            arrived.formUnion(await download(files, from: pick, id: id, isLast: isLast))
            if Task.isCancelled { return false }
            if arrived.count >= SoulseekPick.required(of: tracks.count) { break }
        }
        guard !arrived.isEmpty else {
            if !candidates.isEmpty {
                fail(id, String(localized: "No one could send it — try again later"))
            } else if mostHeld >= 2 {
                fail(id, String(localized: "Only partial copies on Soulseek (\(mostHeld)/\(tracks.count))"))
            } else if searchFailed {
                fail(id, String(localized: "Soulseek's search failed — try again"))
            } else {
                fail(id, String(localized: "Nobody on Soulseek shares it yet"))
            }
            return false
        }
        return imported(id)
    }

    /// Enough is on the server's disk: from here its import takes over.
    private func imported(_ id: String) -> Bool {
        update(id) { $0.stage = .importing; $0.downloaded = Date(); $0.progress = 1; $0.peer = nil; $0.wanted = [:] }
        return true
    }

    /// Asks Soulseek, one query after another, until a query turns up a copy from someone not
    /// among `known` — returning those copies and the queries left to ask.
    /// A search by a song's title returns that one file per folder; the folders it found are
    /// opened, a few of them, and taken whole if they hold the release.
    private func browsed(_ responses: [SlskdSearchResponse], release: RadarRelease,
                         tracks: [SoulseekPick.Track]) async -> [SoulseekPick.Candidate] {
        let folders = SoulseekPick.partial(of: tracks, artist: release.artist.name, album: release.title,
                                           in: responses).prefix(4)
        var opened: [SlskdSearchResponse] = []
        for (response, directory) in folders {
            // The server's lookup of the peer's address gives up after 5 s when it's busy: once more.
            var files = try? await SlskdClient.shared.browse(username: response.username, directory: directory)
            if files == nil {
                files = try? await SlskdClient.shared.browse(username: response.username, directory: directory)
            }
            guard let files else { continue }
            opened.append(SlskdSearchResponse(
                username: response.username, fileCount: files.count, lockedFileCount: 0,
                uploadSpeed: response.uploadSpeed, hasFreeUploadSlot: response.hasFreeUploadSlot,
                queueLength: response.queueLength, files: files, lockedFiles: nil))
        }
        return SoulseekPick.candidates(for: tracks, artist: release.artist.name, album: release.title, in: opened)
    }

    private func search(_ release: RadarRelease, queries: ArraySlice<String>, tracks: [SoulseekPick.Track],
                        besides known: Set<String>,
                        id: String) async throws -> (found: [SoulseekPick.Candidate], rest: ArraySlice<String>,
                                                     mostHeld: Int, failed: Bool) {
        let client = SlskdClient.shared
        var rest = queries
        var retried = Set<String>()
        var mostHeld = 0
        var errored = false
        var answered = false
        update(id) { $0.stage = .searching }
        var pool: [String: SlskdSearchResponse] = [:]
        while let query = rest.popFirst() {
            let search: SlskdSearch
            do {
                search = try await client.search(query: query)
            } catch SlskdError.requestFailed {
                // slskd is there but turned this one away: it takes one request at a time, and two
                // releases on their way can ask at the same moment. Asked once more, a little later.
                if retried.insert(query).inserted {
                    try await Task.sleep(for: .seconds(3))
                    rest.insert(query, at: rest.startIndex)
                } else {
                    errored = true
                }
                continue
            }
            defer { Task { try? await client.deleteSearch(id: search.id) } }
            let began = Date()
            var best: [SoulseekPick.Candidate] = []
            var last: [SlskdSearchResponse] = []
            while Date().timeIntervalSince(began) < Self.searchWindow {
                try await Task.sleep(for: .seconds(1.5))
                guard let status = try? await client.getSearch(id: search.id) else { continue }
                // Failed inside slskd rather than found nothing: asked once more, a little later.
                if status.hasErrored, status.responseCount == 0 {
                    if retried.insert(query).inserted {
                        try await Task.sleep(for: .seconds(3))
                        rest.insert(query, at: rest.startIndex)
                    } else {
                        errored = true
                    }
                    break
                }
                guard let responses = try? await client.getSearchResponses(id: search.id) else { continue }
                last = responses
                best = SoulseekPick.candidates(for: tracks, artist: release.artist.name,
                                               album: release.title, in: responses)
                    .filter { !known.contains($0.username) }
                let found = known.count + best.count
                update(id) { $0.found = found }
                if status.isFinished {
                    answered = true
                    if best.isEmpty {
                        mostHeld = max(mostHeld, SoulseekPick.mostHeld(of: tracks, artist: release.artist.name,
                                                                       album: release.title, in: responses))
                    }
                    break
                }
                if let top = best.first, top.files.count == tracks.count, top.hasFreeSlot,
                   Date().timeIntervalSince(began) > Self.earlyPick { break }
            }
            if best.isEmpty, !last.isEmpty {
                for response in last {
                    let had = pool[response.username]?.files ?? []
                    let seen = Set(had.map(\.filename))
                    pool[response.username] = SlskdSearchResponse(
                        username: response.username, fileCount: 0, lockedFileCount: 0,
                        uploadSpeed: response.uploadSpeed, hasFreeUploadSlot: response.hasFreeUploadSlot,
                        queueLength: response.queueLength,
                        files: had + response.files.filter { !seen.contains($0.filename) }, lockedFiles: nil)
                }
                best = SoulseekPick.candidates(for: tracks, artist: release.artist.name, album: release.title,
                                               in: Array(pool.values)).filter { !known.contains($0.username) }
            }
            if best.isEmpty, !last.isEmpty {
                best = await browsed(last, release: release, tracks: tracks).filter { !known.contains($0.username) }
            }
            if !best.isEmpty { return (best, rest, mostHeld, false) }
        }
        return ([], rest, mostHeld, errored && !answered)
    }

    /// Downloads a pick's files and follows them until they settle or stall. Returns the
    /// tracks that arrived.
    private func download(_ files: [Int: SlskdFile], from pick: SoulseekPick.Candidate,
                          id: String, isLast: Bool) async -> Set<Int> {
        let wanted = Dictionary(uniqueKeysWithValues: files.map { ($0.value.filename, $0.key) })
        let total = files.values.reduce(Int64(0)) { $0 + $1.size }
        update(id) {
            $0.stage = .downloading
            $0.tried.append(pick.username)
            $0.format = pick.format
            $0.tracksDone = 0
            $0.progress = 0
            $0.bytesPerSecond = 0
            $0.queuePlace = nil
            $0.peer = pick.username
            $0.wanted = wanted
            $0.total = total
        }
        let requests = files.values.map { SlskdDownloadRequest(filename: $0.filename, size: $0.size) }
        guard let response = try? await SlskdClient.shared.download(username: pick.username, files: requests)
        else { return [] }
        if (response.enqueued ?? []).isEmpty && !(response.failed ?? []).isEmpty { return [] }
        return await follow(id, peer: pick.username, wanted: wanted, total: total, isLast: isLast)
    }

    /// Follows a peer's transfers until they all settle, or stop moving for too long — then
    /// they're cancelled so the next peer can be asked.
    private func follow(_ id: String, peer: String, wanted: [String: Int], total: Int64,
                        isLast: Bool) async -> Set<Int> {
        let client = SlskdClient.shared
        var moved: Int64 = -1
        var lastMove = Date()
        let limit = isLast ? Self.lastStallLimit : Self.stallLimit
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            guard let groups = try? await client.getDownloads() else { continue }
            let transfers = Self.latest(groups, username: peer, files: Set(wanted.keys))
            let bytes = transfers.reduce(Int64(0)) { $0 + ($1.bytesTransferred ?? 0) }
            let speed = transfers.filter(\.isInProgress).reduce(0) { $0 + ($1.averageSpeed ?? 0) }
            let place = transfers.compactMap(\.placeInQueue).filter { $0 > 0 }.min()
            let arrived = Set(transfers.filter(\.isCompleted).compactMap { wanted[$0.filename] })
            update(id) {
                $0.progress = Double(bytes) / Double(max(total, 1))
                $0.bytesPerSecond = speed
                $0.queuePlace = bytes > 0 ? nil : place
                $0.tracksDone = arrived.count
                $0.parts = Self.parts(of: transfers, wanted: wanted, after: $0.parts)
            }
            if bytes > moved { moved = bytes; lastMove = Date() }

            let settled = transfers.count == wanted.count && transfers.allSatisfy { $0.isCompleted || $0.isFailed }
            if settled { return arrived }
            if Date().timeIntervalSince(lastMove) > limit {
                for transfer in transfers where !transfer.isCompleted && !transfer.isFailed {
                    try? await client.deleteTransfer(username: peer, id: transfer.id)
                }
                return arrived
            }
        }
        return []
    }

    /// How much of each song is in: what this peer has sent, and the songs an earlier one
    /// already sent whole.
    nonisolated static func parts(of transfers: [SlskdTransfer], wanted: [String: Int], after earlier: [Int: Double]?) -> [Int: Double] {
        transfers.reduce(into: (earlier ?? [:]).filter { $0.value == 1 }) { parts, file in
            guard let track = wanted[file.filename], parts[track] != 1 else { return }
            parts[track] = file.isCompleted ? 1 : file.isFailed ? 0
                : min(0.99, Double(file.bytesTransferred ?? 0) / Double(max(file.size, 1)))
        }
    }

    /// The newest transfer for each file: an earlier failed try may still be listed.
    private static func latest(_ groups: [SlskdTransferGroup], username: String,
                               files: Set<String>) -> [SlskdTransfer] {
        let all = groups.filter { $0.username == username }
            .flatMap { $0.directories ?? [] }
            .flatMap { $0.files ?? [] }
            .filter { files.contains($0.filename) }
        return Dictionary(grouping: all, by: \.filename).values.compactMap { copies in
            copies.max { ($0.startedAt ?? "", $0.isFailed ? 0 : 1) < ($1.startedAt ?? "", $1.isFailed ? 0 : 1) }
        }
    }

    /// Waits for the server to have the release, asking it to scan once its import has had
    /// time to run, rather than leaving it to the hourly scan.
    private func awaitImport(_ id: String) async {
        guard let fetch = fetch(for: id) else { return }
        let downloaded = fetch.downloaded ?? Date()
        var lastScan: Date?
        while !Task.isCancelled {
            if let songs = await songs(of: fetch) {
                if let added = ImportPace.added(songs) { ImportPace.note(added.timeIntervalSince(downloaded)) }
                await finish(id, songs: songs)
                return
            }
            let waited = Date().timeIntervalSince(downloaded)
            if waited > Self.importLimit {
                fail(id, String(localized: "Downloaded, but your server hasn't added it yet"))
                return
            }
            if waited > Self.firstScan, lastScan.map({ Date().timeIntervalSince($0) > Self.scanEvery }) ?? true,
               let server = ServerManager.shared.currentServer {
                _ = try? await SubsonicClient.shared.startScan(server: server)
                lastScan = Date()
            }
            update(id) { _ in }
            // One search a fetch: cheap enough that the card goes the moment the song is in.
            try? await Task.sleep(for: .seconds(10))
        }
    }

    /// What the server has of a fetch: the release, or the one song. Nil until it's there.
    func songs(of fetch: ReleaseFetch) async -> [Song]? {
        if fetch.missing != nil { return await filed(fetch) }
        guard let track = fetch.track else { return await RadarService.shared.lookUp(fetch.release) }
        return await RadarService.shared.lookUp(song: track.title, of: fetch.release)
    }

    /// A library album's missing songs, once the server has enough of them: filed in the
    /// album, or beside it — songs added since the download, before the server has made the
    /// two one album.
    private func filed(_ fetch: ReleaseFetch) async -> [Song]? {
        guard let missing = fetch.missing, let albumId = fetch.album, let server = ServerManager.shared.currentServer
        else { return nil }
        // The album's id can change once the new songs join it (Light Year waited all night
        // on an id the server no longer had): then each song is looked for by its title.
        let album = try? await SubsonicClient.shared.getAlbum(server: server, id: albumId)
        let required = SoulseekPick.required(of: missing.count)
        var songs = (album?.song ?? []).filter { song in missing.contains { RadarRules.sameTitle($0.title, song.title) } }
        if songs.count < required, let downloaded = fetch.downloaded {
            // A copy the library already had elsewhere, a single say, isn't the one fetched.
            let since = String(ISO8601DateFormatter().string(from: downloaded.addingTimeInterval(-60)).prefix(19))
            for track in missing where !songs.contains(where: { RadarRules.sameTitle($0.title, track.title) }) {
                guard let song = await RadarService.shared.lookUp(song: track.title, of: fetch.release)?.first,
                      let created = song.created, String(created.prefix(19)) >= since else { continue }
                songs.append(song)
            }
        }
        return songs.count >= required ? songs : nil
    }

    private func finish(_ id: String, songs: [Song]) async {
        // Two looks for the same songs can both find them.
        guard let fetched = fetch(for: id), fetched.stage != .ready else { return }
        update(id) {
            $0.stage = .ready
            $0.downloaded = $0.downloaded ?? Date()
            $0.landed = songs.first?.albumId
            $0.landedIn = songs.first?.album
        }
        noteEnd(of: id)
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
        // A heart on a preview asks for the song, not for a favourite: nothing is starred.
        let arrived = songs
        // Its previews, queued or playing, become the song itself.
        if let release = fetch(for: id)?.release {
            let (album, artistId) = (release.title, release.artist.libraryId)
            Task {
                await AudioPlayer.shared.adoptLibrarySongs { preview in
                    guard preview.album == album, preview.artistId == artistId else { return nil }
                    return arrived.first { RadarRules.sameTitle($0.title, preview.title) }
                }
            }
        }
        // A song leaves its release in part on the server — unless it was the last one
        // missing, when the release moves into the radar's playlist whole.
        if let fetch = fetch(for: id) {
            if fetch.track != nil, !(await RadarService.shared.settle(fetch.release)) {
                picked.insert(fetch.release.id)
            } else {
                picked.remove(fetch.release.id)
            }
            savePicked()
        }
    }

    /// How it ended is news, even for a card put away: it comes back to say so, then goes.
    private func noteEnd(of id: String) {
        guard let fetch = fetch(for: id) else { return }
        hidden.remove(id)
        ended = Self.noting(fetch, in: ended)
        save()
        letGo(id)
        #if os(iOS)
        if !Self.isOnScreen { ArrivalNotice.shared.post(fetch) }
        if !fetches.contains(where: \.isActive) { ArrivalNotice.shared.cancel() }
        #endif
    }

    nonisolated static func noting(_ fetch: ReleaseFetch, in ended: [ReleaseFetch]) -> [ReleaseFetch] {
        Array(([fetch] + ended.filter { $0.id != fetch.id }).prefix(endedKept))
    }

    /// The card of a fetch that has ended goes after a while on screen. Time spent away
    /// doesn't count: a song that came in overnight used to be gone by the time Aura opened.
    private func letGo(_ id: String) {
        leaving[id]?.cancel()
        let ready = fetch(for: id)?.stage == .ready
        leaving[id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(ready ? Self.readyShown : Self.failedKept))
            guard let self, !Task.isCancelled, Self.isOnScreen, self.fetch(for: id)?.isActive == false else { return }
            self.fetches.removeAll { $0.id == id }
            self.save()
        }
    }

    private static var isOnScreen: Bool {
        #if os(iOS)
        UIApplication.shared.applicationState != .background
        #else
        true
        #endif
    }

    /// Asleep in a pocket, the iPhone reaches nothing, and that's nobody's fault: a request that
    /// got no answer is asked again for as long as Aura is away, then once more on screen.
    private func asksAgain(_ askedAgain: inout Bool) async -> Bool {
        let onScreen = Self.isOnScreen
        guard !onScreen || !askedAgain else { return false }
        askedAgain = onScreen
        try? await Task.sleep(for: .seconds(onScreen ? 3 : 60))
        return !Task.isCancelled
    }

    private func fail(_ id: String, _ reason: String) {
        update(id) { $0.stage = .failed; $0.failure = reason; $0.failedAt = Date() }
        AppLogger.shared.log("⬇️ Fetch of \(id) failed: \(reason)")
        noteEnd(of: id)
    }

    // MARK: State

    private func update(_ id: String, _ change: (inout ReleaseFetch) -> Void) {
        guard let index = fetches.firstIndex(where: { $0.id == id }) else { return }
        var fetch = fetches[index]
        change(&fetch)
        fetches[index] = fetch
        save()
        activities.show(fetch)
    }

    private func save() {
        for (list, key) in [(fetches, Self.storeKey), (ended, Self.endedKey)] {
            if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: key) }
        }
        UserDefaults.standard.set(Array(hidden), forKey: Self.hiddenKey)
        savePicked()
    }

    private func savePicked() {
        UserDefaults.standard.set(Array(picked), forKey: Self.pickedKey)
    }

    #if os(iOS)
    /// The app going to the background: the Lock Screen gets the latest — the download's
    /// expected end included, which its bar runs to on its own once the app is asleep — and
    /// the fetch a few more seconds to move before iOS suspends it.
    private func wentAway() {
        // A failure is read once: it doesn't wait above the player for the next visit.
        fetches.removeAll { $0.stage == .failed }
        let running = fetches.filter(\.isActive)
        guard !running.isEmpty else { return }
        for fetch in running { activities.show(fetch, force: true) }
        BackgroundGrace().hold(for: 25)
        // Asleep, the app can't move the cards on: each goes once its step should be over,
        // rather than saying "Adding to your library" for hours.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(24))
            // Playing music, the app isn't suspended: the fetch keeps going, the Lock
            // Screen with it. It hands over only when nothing keeps it awake.
            guard let self, UIApplication.shared.applicationState == .background,
                  !AudioPlayer.shared.isPlaying else { return }
            for fetch in self.fetches where fetch.isActive { self.activities.letGo(fetch) }
        }
    }

    /// Back on screen: whatever iOS suspended mid-step stalls there for good — a search
    /// cut off in the background never asks again, and its card kept saying it was looking.
    /// Each one picks up afresh; a download in flight is followed, not asked for twice.
    private func returning() {
        activities.isAsleep = false
        for fetch in fetches { fetch.isActive ? start(fetch.id) : letGo(fetch.id) }
    }

    /// Woken in the background: every request picks up where it was, for as long as iOS allows.
    func look(for seconds: TimeInterval) async {
        for fetch in fetches where fetch.isActive { start(fetch.id) }
        let end = Date().addingTimeInterval(seconds)
        while fetches.contains(where: \.isActive), Date() < end { try? await Task.sleep(for: .seconds(1)) }
    }

    #endif

    private static func load(_ key: String) -> [ReleaseFetch] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([ReleaseFetch].self, from: data)) ?? []
    }
}

// MARK: - Wording

extension ReleaseFetch {
    /// The step it's at, in a few words.
    /// Where it's at in a word, for a button or a row with no room for the headline.
    var shortStatus: String {
        switch stage {
        case .searching: return String(localized: "Searching…")
        case .downloading where progress > 0:
            return "\(String(localized: "Downloading…")) \(progress.formatted(.percent.precision(.fractionLength(0))))"
        case .downloading: return String(localized: "Downloading…")
        case .importing: return String(localized: "Adding…")
        default: return headline
        }
    }

    var headline: String {
        switch stage {
        case .searching:
            return found > 0 ? String(localized: "Picking the best copy") : String(localized: "Looking on Soulseek")
        case .downloading:
            return queuePlace != nil ? String(localized: "Waiting for the peer") : String(localized: "Downloading")
        case .importing:
            return String(localized: "Adding to your library")
        case .ready:
            return String(localized: "In your library")
        case .failed:
            return failure ?? String(localized: "Couldn't get it")
        }
    }

    /// The step's numbers.
    var detail: String {
        switch stage {
        case .searching:
            return found > 0 ? String(localized: "\(found) copies found") : ""
        case .downloading:
            if let queuePlace { return String(localized: "Place \(queuePlace) in their queue") }
            // "3/12 tracks": how far through the copy, not how many copies there were.
            let tracks = wanted.count < 2 ? nil : String(localized: "\(tracksDone ?? 0)/\(wanted.count) tracks")
            let parts = [format, tracks,
                         progress > 0 ? progress.formatted(.percent.precision(.fractionLength(0))) : nil,
                         bytesPerSecond > 0 ? "\(Int64(bytesPerSecond).formatted(.byteCount(style: .file)))/s" : nil]
            return parts.compactMap { $0 }.joined(separator: ", ")
        case .importing:
            // No countdown: the minutes were a median of past imports, so every fetch showed
            // the same number and it never matched the server's sweep.
            return String(localized: "Ready soon")
        case .ready:
            return String(localized: "Tap to play")
        case .failed:
            return downloaded == nil ? "" : String(localized: "The download itself went through")
        }
    }

    /// 0–3 through the four steps; -1 once it failed.
    var step: Int {
        switch stage {
        case .searching: 0
        case .downloading: 1
        case .importing: 2
        case .ready: 3
        case .failed: -1
        }
    }

    /// When the server's import should be done.
    var importEnd: Date? { downloaded.map { $0.addingTimeInterval(ImportPace.estimate) } }

    /// The download's expected run, from its share so far and its speed, placed so that the
    /// bar stands where the download is now: the Lock Screen runs it to the end on its own
    /// while the app sleeps.
    var downloadWindow: ClosedRange<Date>? {
        guard stage == .downloading, queuePlace == nil, bytesPerSecond > 0, progress > 0.01, progress < 1 else { return nil }
        let left = Double(total) * (1 - progress) / bytesPerSecond
        let now = Date()
        return now.addingTimeInterval(-left * progress / (1 - progress))...now.addingTimeInterval(left)
    }
}

#if os(iOS)
/// A few seconds of background time, ended once — when they run out, or when iOS wants them
/// back, whichever comes first.
@MainActor
private final class BackgroundGrace {
    private var id = UIBackgroundTaskIdentifier.invalid

    func hold(for seconds: Double) {
        id = UIApplication.shared.beginBackgroundTask(withName: "Release fetch") {
            MainActor.assumeIsolated { self.end() }
        }
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            end()
        }
    }

    private func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

// MARK: - Live Activity

/// One Live Activity per fetch, updated as it moves and ended when it's done.
@MainActor
private final class ReleaseFetchActivities {
    private var running: [String: Activity<ReleaseFetchAttributes>] = [:]
    private var shown: [String: (state: ReleaseFetchAttributes.ContentState, at: Date)] = [:]
    /// Set once the cards are let go for the night: nothing starts a new one until the app
    /// is back on screen.
    var isAsleep = false

    func show(_ fetch: ReleaseFetch, force: Bool = false) {
        guard !isAsleep else { return }
        let window = fetch.downloadWindow
        let state = ReleaseFetchAttributes.ContentState(
            step: fetch.step, headline: fetch.headline, detail: fetch.detail,
            progress: fetch.stage == .downloading ? fetch.progress : nil,
            waitStart: fetch.stage == .importing ? fetch.downloaded : window?.lowerBound,
            waitEnd: fetch.stage == .importing ? fetch.importEnd : window?.upperBound)
        // The download ticks every two seconds; the Lock Screen needs far fewer.
        if !force, let last = shown[fetch.id], last.state.step == state.step,
           last.state == state || Date().timeIntervalSince(last.at) < 5 { return }
        shown[fetch.id] = (state, Date())

        let activity = running[fetch.id] ?? Activity<ReleaseFetchAttributes>.activities
            .first { $0.attributes.releaseId == fetch.id && $0.activityState == .active }
        // Past its expected end with no word from the app, the card says it may be behind.
        let stale = fetch.isActive ? state.waitEnd?.addingTimeInterval(5 * 60) : nil
        let content = ActivityContent(state: state, staleDate: stale)
        if !fetch.isActive {
            if let activity {
                // A failure is told on the card in the app, with its retry; the Lock Screen
                // keeps only good news, and not for long.
                let policy: ActivityUIDismissalPolicy = fetch.stage == .ready ? .after(.now + 5 * 60) : .immediate
                Task { await activity.end(content, dismissalPolicy: policy) }
            }
            running[fetch.id] = nil
            shown[fetch.id] = nil
            return
        }
        if let activity {
            running[fetch.id] = activity
            Task { await activity.update(content) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            // The card let go while the app slept is ended but still on the Lock Screen
            // until its countdown runs out; the new one replaces it rather than joining it.
            for old in Activity<ReleaseFetchAttributes>.activities where old.attributes.releaseId == fetch.id {
                Task { await old.end(nil, dismissalPolicy: .immediate) }
            }
            let attributes = ReleaseFetchAttributes(releaseId: fetch.id, title: fetch.title,
                                                    artist: fetch.release.artist.name)
            NowPlayingSnapshot.saveAccent(.appAccent)
            running[fetch.id] = try? Activity.request(attributes: attributes, content: content, pushType: nil)
            if let cover = fetch.release.cover.flatMap(URL.init(string:)),
               let file = NowPlayingSnapshot.fetchCoverURL(fetch.id) {
                Task.detached {
                    guard let (data, _) = try? await URLSession.shared.data(from: cover) else { return }
                    try? data.write(to: file)
                }
            }
        }
    }

    /// Ends the card with what it shows now, left up until the step should be over — the
    /// countdown runs out on its own — and a few minutes past it.
    func letGo(_ fetch: ReleaseFetch) {
        isAsleep = true
        guard let activity = running[fetch.id] ?? Activity<ReleaseFetchAttributes>.activities
            .first(where: { $0.attributes.releaseId == fetch.id && $0.activityState == .active }) else { return }
        let until = max(shown[fetch.id]?.state.waitEnd ?? .now, .now).addingTimeInterval(5 * 60)
        // Asleep, the app can't tell what happens next: the step it was on stops being
        // shown as if it were still true, and the card says where to look instead.
        var last = shown[fetch.id]?.state
        last?.headline = String(localized: "Open Aura")
        running[fetch.id] = nil
        shown[fetch.id] = nil
        let content = last.map { ActivityContent(state: $0, staleDate: nil) }
        Task { await activity.end(content, dismissalPolicy: .after(until)) }
    }

    func endAll(except kept: Set<String>) {
        for activity in Activity<ReleaseFetchAttributes>.activities where !kept.contains(activity.attributes.releaseId) {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func end(_ id: String) {
        let activity = running[id] ?? Activity<ReleaseFetchAttributes>.activities.first { $0.attributes.releaseId == id }
        running[id] = nil
        shown[id] = nil
        guard let activity else { return }
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}

#else
/// No Live Activities on the Mac: the release card in the app is the only progress shown.
@MainActor
private final class ReleaseFetchActivities {
    var isAsleep = false
    func show(_ fetch: ReleaseFetch, force: Bool = false) {}
    func letGo(_ fetch: ReleaseFetch) {}
    func endAll(except kept: Set<String>) {}
    func end(_ id: String) {}
}
#endif

/// How long the server takes to add a download to the library, from the last few measured.
///
/// It is the server's alone — how often its import runs, how old a file must be first — so
/// any fixed figure was wrong for every server but one. The countdown on the card and the
/// Lock Screen, and when the app first asks for a scan, follow what was measured instead.
enum ImportPace {
    /// v1 held how long the app took to notice, which counted every hour it spent asleep.
    private static let key = "release_fetch_import_pace_v2"
    private static let kept = 5
    /// Before anything is measured: a sweep every ten minutes, of files ten minutes old.
    private static let assumed: TimeInterval = 20 * 60

    static var estimate: TimeInterval {
        let recent = UserDefaults.standard.array(forKey: key) as? [Double] ?? []
        guard !recent.isEmpty else { return assumed }
        let sorted = recent.sorted()
        let mid = sorted.count / 2
        // A true median: with two measures, the upper one alone set the countdown.
        let median = sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
        return max(median, 60)
    }

    /// When the server added these songs, by its own clock — not when the app happened to
    /// look, which is as late as the phone stayed asleep. Nil when the server doesn't say.
    static func added(_ songs: [Song]) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        return songs.compactMap { song in
            song.created.flatMap { withFraction.date(from: $0) ?? plain.date(from: $0) }
        }.max()
    }

    /// A release found on the server this long after its download finished. Anything under
    /// half a minute was there already, and says nothing about the import.
    static func note(_ seconds: TimeInterval) {
        guard seconds >= 30, seconds < 3 * 60 * 60 else { return }
        let recent = (UserDefaults.standard.array(forKey: key) as? [Double] ?? []) + [seconds]
        UserDefaults.standard.set(Array(recent.suffix(kept)), forKey: key)
    }
}

#endif
