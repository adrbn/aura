import Foundation

extension Dictionary where Key == String {
    /// The same entries under their songs' new ids; one already under the new id stays.
    func renumbered(_ ids: [String: String]) -> Self {
        reduce(into: filter { ids[$0.key] == nil }) { kept, old in
            if let id = ids[old.key], kept[id] == nil { kept[id] = old.value }
        }
    }
}

/// Navidrome gives its songs new ids from 0.65 on (the albums keep theirs), so everything this
/// device keeps by song id — downloads, the queue, the history — pointed at songs that were no
/// longer there after the server's update. Each time the library is read again, the kept songs
/// it no longer lists are looked for under another id, and their new one takes its place.
enum SongNumbers {
    private struct Place: Hashable {
        let album: String, disc: Int, track: Int, title: String

        init?(_ song: Song) {
            guard let album = song.albumId, !song.isLocal, !song.isPreview else { return nil }
            (self.album, disc, track, title) = (album, song.discNumber ?? 1, song.track ?? 0, song.title)
        }
    }

    /// Old id → the song as the server lists it now: same album, disc, track and title, and the
    /// same size when several are. Checked on a library of 23,000 songs: none mixed up.
    static func moved(_ kept: [Song], to songs: [Song]) -> [String: Song] {
        let listed = Set(songs.map(\.id))
        let lost = kept.filter { !listed.contains($0.id) }
        guard !lost.isEmpty else { return [:] }
        let places = Dictionary(grouping: songs, by: Place.init)
        var moved: [String: Song] = [:]
        for song in lost where moved[song.id] == nil {
            guard let place = Place(song), let there = places[place] else { continue }
            moved[song.id] = there.count == 1 ? there[0] : there.first { $0.size != nil && $0.size == song.size }
        }
        return moved
    }

    /// Every song this device keeps for itself, outside the library's index.
    @MainActor static var kept: [Song] {
        DownloadManager.shared.downloadedSongs.map(\.song) + DownloadManager.shared.queueItems.map(\.song)
            + AudioCacheManager.shared.cachedSongs + OfflinePlaylistsStore.shared.playlists.flatMap(\.songs)
            + AudioPlayer.shared.queue + AudioPlayer.shared.userQueue
    }

    @MainActor static func apply(_ moved: [String: Song]) {
        guard !moved.isEmpty else { return }
        let ids = moved.mapValues(\.id)
        DownloadManager.shared.renumber(moved)
        AudioCacheManager.shared.renumber(moved)
        OfflinePlaylistsStore.shared.renumber(moved)
        AudioPlayer.shared.renumber(moved)
        LyricsOverrides.renumber(ids)
        LyricsIndex.shared.renumber(moved)
        LyricsOnServer.renumber(moved)
        PlayHistory.shared.renumber(ids)
        ScrobbleQueue.shared.renumber(ids)
        StarQueue.shared.renumber(ids)
        SongRatings.shared.renumber(ids)
        PlaylistEditQueue.shared.renumber(ids)
        AppLogger.shared.log("🔢 The server gave \(moved.count) songs new ids: followed")
    }
}
