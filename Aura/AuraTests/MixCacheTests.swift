import Testing
import Foundation
@testable import Aura

/// Aura keeps several servers side by side, and a mix is built entirely out of one
/// server's library — its song ids, stream URLs and cover art only resolve against the
/// server they came from. The mix cache used to live under a single global key with no
/// server in it, so switching servers left the previous library's songs sitting in
/// "Made For You" long after the rest of the app had moved on: `generateIfNeeded()` saw
/// a non-empty, still-fresh cache and did nothing.
///
/// These tests pin the per-server scoping that fixes it — and the switch-back behaviour
/// that clearing the cache wholesale on every switch would have thrown away.
@Suite("Mix cache")
@MainActor
struct MixCacheTests {

    private let serverA = UUID()
    private let serverB = UUID()

    // MARK: Fixtures

    /// Every field but `id`/`title` is optional, so a minimal payload is a valid `Song`.
    private func song(_ id: String) throws -> Song {
        try JSONDecoder().decode(Song.self, from: Data(#"{"id":"\#(id)","title":"Track \#(id)"}"#.utf8))
    }

    private func mix(id: String, songIds: [String]) throws -> Mix {
        Mix(id: id, title: id.capitalized, subtitle: "", songs: try songIds.map(song))
    }

    /// A throwaway defaults suite so tests never touch the real app's stored mixes
    /// and never see each other's writes.
    private func withDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
        let name = "MixCacheTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    // MARK: The reported bug

    @Test("switching servers stops showing the previous server's songs")
    func mixesDoNotSurviveAServerSwitch() throws {
        try withDefaults { defaults in
            let cache = MixCache(defaults: defaults)
            cache.save([try mix(id: "now", songIds: ["a1", "a2"])], for: serverA, bucket: "morning")

            let generator = MixGenerator(defaults: defaults)
            generator.restoreForServer(serverA)
            #expect(generator.mixes.flatMap { $0.songs.map(\.id) } == ["a1", "a2"])

            // The demo server has never generated a mix — the shelf must come up empty
            // and let `generateIfNeeded()` rebuild, not keep server A's songs on screen.
            generator.restoreForServer(serverB)
            #expect(generator.mixes.isEmpty)
        }
    }

    @Test("a mix cached for one server is invisible to another")
    func cacheIsScopedPerServer() throws {
        try withDefaults { defaults in
            let cache = MixCache(defaults: defaults)
            cache.save([try mix(id: "now", songIds: ["a1"])], for: serverA, bucket: "morning")

            #expect(cache.mixes(for: serverB).isEmpty)
            #expect(cache.mixes(for: nil).isEmpty)
            #expect(cache.mixes(for: serverA).count == 1)
        }
    }

    // MARK: Multi-server: switching back must not have lost anything

    @Test("switching back finds the earlier server's mixes still there")
    func switchingBackRestoresTheEarlierServersMixes() throws {
        try withDefaults { defaults in
            let cache = MixCache(defaults: defaults)
            cache.save([try mix(id: "now", songIds: ["a1"])], for: serverA, bucket: "morning")
            cache.save([try mix(id: "now", songIds: ["b1"])], for: serverB, bucket: "morning")

            let generator = MixGenerator(defaults: defaults)
            generator.restoreForServer(serverA)
            generator.restoreForServer(serverB)
            #expect(generator.mixes.flatMap { $0.songs.map(\.id) } == ["b1"])

            generator.restoreForServer(serverA)
            #expect(generator.mixes.flatMap { $0.songs.map(\.id) } == ["a1"],
                    "server A's mixes were cleared by the switch instead of being kept alongside B's")
        }
    }

    // MARK: Freshness — the gate that let the stale mixes through

    @Test("one server's fresh cache does not make another server look fresh")
    func freshnessIsPerServer() throws {
        try withDefaults { defaults in
            let cache = MixCache(defaults: defaults)
            cache.save([try mix(id: "now", songIds: ["a1"])], for: serverA, bucket: "morning", at: Date())

            // Both of these are what `generateIfNeeded()` consults. If either leaked
            // across servers, the new server would be told its mixes were up to date.
            #expect(cache.lastGenerated(for: serverA) != nil)
            #expect(cache.lastGenerated(for: serverB) == nil)
            #expect(cache.bucket(for: serverB) == nil)
        }
    }

    // MARK: The gate that let the stale mixes through

    @Test("a server that has never generated is told to generate, however fresh its neighbour is")
    func aNeverGeneratedServerMustGenerate() throws {
        try withDefaults { defaults in
            let cache = MixCache(defaults: defaults)
            cache.save([try mix(id: "now", songIds: ["a1"])], for: serverA, bucket: "morning", at: Date())

            // This is the reported bug in one line: server A generated a minute ago, and
            // the old global cache made that answer apply to server B as well.
            #expect(cache.needsRegeneration(for: serverB, hasMixes: true, bucket: "morning"))
            #expect(!cache.needsRegeneration(for: serverA, hasMixes: true, bucket: "morning"))
        }
    }

    @Test("mixes older than eight hours are rebuilt")
    func staleMixesAreRebuilt() throws {
        try withDefaults { defaults in
            let cache = MixCache(defaults: defaults)
            let now = Date()
            cache.save([try mix(id: "now", songIds: ["a1"])], for: serverA,
                       bucket: "morning", at: now.addingTimeInterval(-9 * 3600))

            #expect(cache.needsRegeneration(for: serverA, hasMixes: true, bucket: "morning", now: now))
        }
    }

    @Test("a new part of the day rebuilds that server's mixes")
    func aChangedTimeBucketRebuilds() throws {
        try withDefaults { defaults in
            let cache = MixCache(defaults: defaults)
            cache.save([try mix(id: "now", songIds: ["a1"])], for: serverA, bucket: "morning")

            #expect(cache.needsRegeneration(for: serverA, hasMixes: true, bucket: "evening"))
            #expect(!cache.needsRegeneration(for: serverA, hasMixes: true, bucket: "morning"))
        }
    }

    @Test("an empty shelf always rebuilds")
    func anEmptyShelfRebuilds() throws {
        try withDefaults { defaults in
            let cache = MixCache(defaults: defaults)
            cache.save([try mix(id: "now", songIds: ["a1"])], for: serverA, bucket: "morning")

            #expect(cache.needsRegeneration(for: serverA, hasMixes: false, bucket: "morning"))
        }
    }

    // MARK: Saved-as-playlist tracking

    @Test("each choice of folders keeps its own mixes, all dropped with the server")
    func foldersKeepTheirOwnMixes() throws {
        try withDefaults { defaults in
            var chosen: [Int] = []
            let cache = MixCache(defaults: defaults, folders: { _ in chosen })
            let server = UUID()
            cache.save([], for: server, bucket: "all")
            chosen = [2, 1]
            #expect(cache.bucket(for: server) == nil)
            cache.save([], for: server, bucket: "two")
            chosen = [1, 2]
            #expect(cache.bucket(for: server) == "two")
            cache.removeAll(for: server)
            #expect(cache.bucket(for: server) == nil)
            chosen = []
            #expect(cache.bucket(for: server) == nil)
        }
    }

    @Test("saving a mix as a playlist is recorded against its own server")
    func savedSignaturesAreScopedPerServer() throws {
        try withDefaults { defaults in
            let cache = MixCache(defaults: defaults)
            cache.setSavedSignature("sig-a", mixId: "now", for: serverA)

            #expect(cache.savedSignature(mixId: "now", for: serverA) == "sig-a")
            #expect(cache.savedSignature(mixId: "now", for: serverB) == nil)

            // Saving the same mix id on the other server must not overwrite A's record.
            cache.setSavedSignature("sig-b", mixId: "now", for: serverB)
            #expect(cache.savedSignature(mixId: "now", for: serverA) == "sig-a")
        }
    }

    @Test("a saved mix leads to its playlist, until that one is deleted")
    func savedMixFindsItsPlaylist() throws {
        try withDefaults { defaults in
            let cache = MixCache(defaults: defaults)
            cache.setSavedSignature("sig", playlistId: "p1", mixId: "now", for: serverA)
            #expect(cache.savedPlaylistId(mixId: "now", for: serverA) == "p1")
            #expect(cache.savedPlaylistId(mixId: "now", for: serverB) == nil)
            cache.removeAll(for: serverA)
            #expect(cache.savedPlaylistId(mixId: "now", for: serverA) == nil)
        }
        func playlist(_ id: String, _ name: String, _ changed: String) -> Playlist {
            Playlist(id: id, name: name, songCount: 1, duration: nil, coverArt: nil, owner: nil,
                     created: nil, changed: changed, comment: nil, public: nil)
        }
        let all = [playlist("p1", "Energy Mix, Dec 28", "2026-12-28"), playlist("p2", "Energy Mix, Dec 29", "2026-12-29"),
                   playlist("p3", "Energy Mix for Later", "2026-12-30")]
        #expect(MixGenerator.savedPlaylist(id: "p1", title: "Energy Mix", in: all)?.id == "p1")
        #expect(MixGenerator.savedPlaylist(id: "gone", title: "Energy Mix", in: all) == nil)
        // Saved before Aura kept the id: the latest one under the mix's name.
        #expect(MixGenerator.savedPlaylist(id: nil, title: "Energy Mix", in: all)?.id == "p2")
        #expect(MixGenerator.savedPlaylist(id: nil, title: "Chill Mix", in: all) == nil)
        let dotted = all + [playlist("p4", "Energy Mix · Dec 30", "2026-12-30")]
        #expect(MixGenerator.savedPlaylist(id: nil, title: "Energy Mix", in: dotted)?.id == "p4")
    }

    // MARK: Removing a server

    @Test("removing a server takes its mixes with it")
    func removingAServerPurgesOnlyItsOwnCache() throws {
        try withDefaults { defaults in
            let cache = MixCache(defaults: defaults)
            cache.save([try mix(id: "now", songIds: ["a1"])], for: serverA, bucket: "morning")
            cache.save([try mix(id: "now", songIds: ["b1"])], for: serverB, bucket: "morning")
            cache.setSavedSignature("sig-a", mixId: "now", for: serverA)

            cache.removeAll(for: serverA)

            // Gone entirely — contents, freshness and saved-playlist record alike, the
            // same way `removeServer` already drops the server's Keychain password.
            #expect(cache.mixes(for: serverA).isEmpty)
            #expect(cache.lastGenerated(for: serverA) == nil)
            #expect(cache.bucket(for: serverA) == nil)
            #expect(cache.savedSignature(mixId: "now", for: serverA) == nil)

            // The server that was left alone keeps everything.
            #expect(cache.mixes(for: serverB).flatMap { $0.songs.map(\.id) } == ["b1"])
            #expect(cache.lastGenerated(for: serverB) != nil)
        }
    }

    // MARK: Legacy

    @Test("the old global cache is not read back under any server")
    func legacyGlobalCacheIsIgnored() throws {
        try withDefaults { defaults in
            let stale = try JSONEncoder().encode([mix(id: "now", songIds: ["old"])])
            defaults.set(stale, forKey: "musika_auto_mixes_v5")

            // Those mixes were generated against a server nobody recorded, so they
            // cannot be attributed to one now — they must simply be regenerated.
            let cache = MixCache(defaults: defaults)
            #expect(cache.mixes(for: serverA).isEmpty)
            #expect(cache.mixes(for: nil).isEmpty)
        }
    }

    @Test("the old global cache is not left behind to rot")
    func legacyGlobalCacheIsPruned() throws {
        try withDefaults { defaults in
            // A full shelf of mixes is a few hundred KB of JSON; now that nothing can
            // ever read these keys again, leaving them in place is pure dead weight.
            defaults.set(try JSONEncoder().encode([mix(id: "now", songIds: ["old"])]),
                         forKey: "musika_auto_mixes_v5")
            defaults.set(Date(), forKey: "musika_auto_mixes_date_v5")
            defaults.set("morning", forKey: "musika_auto_mixes_bucket_v5")
            defaults.set(["now": "sig"], forKey: "musika_saved_mix_signatures_v1")

            MixCache(defaults: defaults).pruneLegacyKeys()

            for key in ["musika_auto_mixes_v5", "musika_auto_mixes_date_v5",
                        "musika_auto_mixes_bucket_v5", "musika_saved_mix_signatures_v1"] {
                #expect(defaults.object(forKey: key) == nil, "\(key) survived the prune")
            }
        }
    }

    @Test("pruning does not touch the per-server caches")
    func pruningLeavesLiveCachesAlone() throws {
        try withDefaults { defaults in
            let cache = MixCache(defaults: defaults)
            cache.save([try mix(id: "now", songIds: ["a1"])], for: serverA, bucket: "morning")

            cache.pruneLegacyKeys()

            #expect(cache.mixes(for: serverA).flatMap { $0.songs.map(\.id) } == ["a1"])
        }
    }
}

/// Previous goes to the song really heard before, not to the one above it in the queue.
@Suite("The way back")
struct WayBackTests {
    private func songs(_ ids: [String]) -> [Song] {
        ids.compactMap { try? JSONDecoder().decode(Song.self, from: Data(#"{"id":"\#($0)","title":"Track"}"#.utf8)) }
    }

    @Test("the last song heard comes first, over the current one and those that can't play")
    func lastHeard() {
        let heard = songs(["a", "b", "failed", "now"])
        let back = AudioPlayer.heardBefore("now", in: heard) { $0.id == "failed" }
        #expect(back?.song.id == "b")
        #expect(back?.rest.map(\.id) == ["a"])
        #expect(AudioPlayer.heardBefore("a", in: songs(["a"])) { _ in false } == nil)
    }

    @Test("a song is looked for behind the current one, never further on")
    func nearest() {
        let queue = songs(["a", "b", "a", "c", "a"])
        #expect(AudioPlayer.place(of: "a", in: queue, at: 3) == 2)
        #expect(AudioPlayer.place(of: "c", in: queue, at: 1) == nil)
        #expect(AudioPlayer.place(of: "elsewhere", in: queue, at: 1) == nil)
    }
}

/// Shuffle turned on while autoplay has already lined up songs behind the album.
@Suite("Shuffle and autoplay")
struct ShuffleAutoplayTests {
    private let queue: [Song] = (0..<20).compactMap {
        try? JSONDecoder().decode(Song.self, from: Data(#"{"id":"\#($0)","title":"Track"}"#.utf8))
    }

    @Test("the album's own songs all come before autoplay's")
    func albumFirst() {
        // 8 songs of an album, 12 from autoplay, the third playing.
        let drawn = AudioPlayer.shuffled(queue, played: Array(queue[..<2]), current: queue[2], autoplayFrom: 8)
        #expect(drawn.queue[..<3].map(\.id) == ["0", "1", "2"])
        #expect(Set(drawn.queue[..<8].map(\.id)) == Set(queue[..<8].map(\.id)))
        #expect(Set(drawn.queue.map(\.id)).count == 20 && drawn.queue.count == 20)
        #expect(drawn.autoplayFrom == 8)
    }

    @Test("already in autoplay's songs, or with none lined up, nothing is lost")
    func noneLost() {
        let inside = AudioPlayer.shuffled(queue, played: Array(queue[..<10]), current: queue[10], autoplayFrom: 8)
        #expect(inside.queue.count == 20 && inside.autoplayFrom == 8)
        let without = AudioPlayer.shuffled(queue, played: [], current: queue[5], autoplayFrom: nil)
        #expect(without.queue.count == 20 && without.queue[0].id == "5" && without.autoplayFrom == 20)
    }

    @Test("a song added by hand, playing over the album, leaves the album's last song its own")
    func songFromOutside() throws {
        let guest = try JSONDecoder().decode(Song.self, from: Data(#"{"id":"guest","title":"Track"}"#.utf8))
        let drawn = AudioPlayer.shuffled(queue, played: [], current: guest, autoplayFrom: 8)
        #expect(drawn.queue.count == 21 && drawn.autoplayFrom == 9)
        #expect(Set(drawn.queue[1..<9].map(\.id)) == Set(queue[..<8].map(\.id)))
    }

    @Test("songs dragged across the line change sides, the others don't move it")
    func dragged() {
        #expect(AudioPlayer.autoplayStart(8, moving: [2, 9], to: 12) == 7)
        #expect(AudioPlayer.autoplayStart(8, moving: [2, 9], to: 5) == 9)
        #expect(AudioPlayer.autoplayStart(8, moving: [2], to: 8) == 8)
        #expect(AudioPlayer.autoplayStart(8, moving: [12], to: 8) == 8)
    }

    @Test("Repeat goes round the playlist alone, without the songs autoplay added (#87)")
    func repeated() {
        #expect(AudioPlayer.repeatCut(autoplayFrom: 8, index: 2) == 8)
        // Among autoplay's songs: this one ends, the ones behind it leave.
        #expect(AudioPlayer.repeatCut(autoplayFrom: 8, index: 10) == 11)
        // A lone song has no playlist to go round, and a plain queue nothing to lose.
        #expect(AudioPlayer.repeatCut(autoplayFrom: 1, index: 0) == nil)
        #expect(AudioPlayer.repeatCut(autoplayFrom: nil, index: 3) == nil)
    }

    @Test("Repeat goes round an album, never round the songs autoplay found for a lone one")
    func round() {
        #expect(!AudioPlayer.goesRound(.all, autoplays: true, autoplayFrom: 1))
        #expect(AudioPlayer.goesRound(.all, autoplays: true, autoplayFrom: 8))
        #expect(AudioPlayer.goesRound(.all, autoplays: true, autoplayFrom: nil))
        #expect(AudioPlayer.goesRound(.all, autoplays: false, autoplayFrom: 1))
        #expect(!AudioPlayer.goesRound(.off, autoplays: true, autoplayFrom: nil))
    }

    @Test("a row dropped above autoplay's heading joins the source, under it autoplay, at the top the hand-queued")
    func dropped() {
        // Two queued by hand, three of the playlist, the heading, then autoplay.
        func drop(_ to: Int, byHand: Bool = false) -> String {
            let drop = AudioPlayer.queueDrop(at: to, queued: 2, source: 3, byHand: byHand)
            return "\(drop.part) \(drop.offset)"
        }
        #expect(drop(0) == "queued 0")
        #expect(drop(2) == "source 0" && drop(2, byHand: true) == "queued 2")
        #expect(drop(5) == "source 3")
        #expect(drop(6) == "autoplay 0" && drop(8) == "autoplay 2")
    }

    @Test("the playlist played last comes first, those never played after, the last edited first")
    func playlistsByLastPlay() {
        func playlist(_ id: String, _ changed: String) -> OfflinePlaylistSnapshot {
            OfflinePlaylistSnapshot(id: id, name: id, songCount: 0, coverArt: nil, songs: [], changed: changed)
        }
        func play(_ id: String, _ at: Double) -> PlayHistory.PlayRecord {
            PlayHistory.PlayRecord(songId: "s", title: "", artist: "", album: nil, genre: nil, coverArt: nil, durationSeconds: 1,
                                   playedAt: Date(timeIntervalSince1970: at), source: .playlist(id: id, name: id))
        }
        let sorted = OfflineLibrary.byLastPlay(
            [playlist("a", "2026-01"), playlist("b", "2026-03"), playlist("c", "2026-02"), playlist("d", "2026-01")],
            plays: [play("d", 1), play("a", 2), play("d", 3)])
        #expect(sorted.map(\.id) == ["d", "a", "b", "c"])
    }

    @Test("a cover that stops before its end is told apart from a whole one")
    func cutShortCover() {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data(repeating: 7, count: 200)
        #expect(ArtworkCache.isCutShort(jpeg))
        #expect(!ArtworkCache.isCutShort(jpeg + Data([0xFF, 0xD9])))
        let png = Data([0x89, 0x50, 0x4E, 0x47]) + Data(repeating: 7, count: 200)
        #expect(ArtworkCache.isCutShort(png))
        #expect(!ArtworkCache.isCutShort(png + Data("IEND".utf8) + Data(repeating: 1, count: 4)))
        #expect(!ArtworkCache.isCutShort(Data("not found".utf8)))
    }
}

/// A list keeps the copy of a song it loaded: its heart still follows what was just done to it.
@Suite("Hearts in lists")
struct SongStarsTests {
    @Test("the last change wins over the song's own copy")
    func lastChangeWins() throws {
        let song = try JSONDecoder().decode(Song.self, from: Data(#"{"id":"s","title":"T","starred":"2026-12-25T00:00:00Z"}"#.utf8))
        let stars = SongStars()
        #expect(stars.isStarred(song))
        stars.set("s", false)
        #expect(!stars.isStarred(song))
        stars.set("s", true)
        #expect(stars.isStarred(song))
    }
}

/// A genre left out of the mixes may still play in some months: Christmas in December.
@Suite("Genres left out")
struct LeftOutGenreTests {

    @Test("a genre with months is only out the rest of the year")
    func monthsLetItBackIn() {
        let raw = MixPreferences.raw([.init(genre: "Christmas", months: [12, 1]), .init(genre: "Podcast")])
        #expect(raw == "Christmas\t1,12\nPodcast")
        #expect(MixPreferences.excluded(raw, in: 12) == ["podcast"])
        #expect(MixPreferences.excluded(raw, in: 7) == ["christmas", "podcast"])
        #expect(MixPreferences.leftOut(raw).first?.months == [1, 12])
    }

    @Test("genres left out before months existed stay out all year")
    func oldListStillReads() {
        #expect((1...12).allSatisfy { MixPreferences.excluded("Christmas\nJazz", in: $0) == ["christmas", "jazz"] })
        #expect(MixPreferences.monthNames.count == 12)
    }
}

@Suite("Lock Screen clock")
struct LockScreenClockTests {
    private func due(_ sent: Double, _ elapsed: Double, _ rate: Double, _ now: Double) -> Bool {
        AudioPlayer.clockNeedsSending(sent: sent, elapsed: elapsed, rate: rate, now: now)
    }

    @Test("A song playing on says nothing until ten seconds have passed")
    func quietWhilePlaying() {
        #expect(!due(30, 0.1, 1, 30.1))
        #expect(!due(30, 6, 1.5, 39))
        #expect(due(30, 10, 1, 40))
    }

    @Test("A stall, a loop or a jump is told at once")
    func saysWhenOff() {
        #expect(due(30, 4, 1, 31))
        #expect(due(200, 0.1, 1, 0))
        #expect(due(30, 0.1, 0, 90))
    }
}

@Suite("Lyrics sent to the server", .serialized)
struct LyricsSentOnceTests {
    @Test("a run cut short goes on from there: nothing is written twice")
    func onceEach() async {
        let key = LyricsOnServer.sentKeptKey
        let before = UserDefaults.standard.stringArray(forKey: key)
        defer { UserDefaults.standard.set(before, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)

        var written: [String] = []
        let failed = await LyricsOnServer.sendUnsent(["a", "b", "c"]) { id in
            if id == "b" { throw URLError(.networkConnectionLost) }
            written.append(id)
        }
        #expect(failed == 1)
        #expect(await LyricsOnServer.sendUnsent(["a", "b", "c"]) { written.append($0) } == 0)
        #expect(written == ["a", "c", "b"])
    }
}

@Suite("Covers found elsewhere")
struct FoundCoverTests {
    @Test("a cover keeps its name when the server dates it again")
    func undated() {
        #expect(CoverFinder.undated("al-4GtoG1XuSpgCUpimNl7EqT_676c1a2b") == "al-4GtoG1XuSpgCUpimNl7EqT")
        #expect(CoverFinder.undated("mf-9_0") == "mf-9")
        // Other servers' ids are left whole: cut, they would all be the same cover.
        #expect(CoverFinder.undated("al_12") == "al_12")
    }

    @Test("found covers carry over, old misses don't")
    func carriedOver() {
        let old = ["al-1_a": CoverFinder.Entry(url: "old", checked: .distantPast),
                   "al-1_b": CoverFinder.Entry(url: "new", checked: .now),
                   "al-2_a": CoverFinder.Entry(url: nil, checked: .now)]
        #expect(CoverFinder.carriedOver(old).mapValues(\.url) == ["al-1": "new"])
    }
}
