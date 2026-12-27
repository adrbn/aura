import SwiftUI

/// A song Deezer's search turned up, with the release it's from as the radar would hold it.
struct DeezerFind: Identifiable, Hashable {
    let hit: DeezerHit
    let release: RadarRelease

    var id: Int { hit.id }
    var preview: Song? { hit.track.previewSong(of: release) }
}

/// What Deezer has for a search that the library's own results don't: songs to preview and
/// get, and releases to open like the radar's.
struct DeezerFinds: Equatable {
    var query = ""
    var songs: [DeezerFind] = []
    var releases: [RadarRelease] = []
    /// Releases the library holds only in part, by id: how many of Deezer's songs it lacks.
    var missing: [String: Int] = [:]

    var isEmpty: Bool { songs.isEmpty && releases.isEmpty }
    /// Found in Apple's catalogue, Deezer having stopped answering.
    var isApple: Bool { (songs.first?.id ?? releases.first.flatMap { Int($0.id) } ?? 0) < 0 }

    init() {}

    /// Deezer's answer, less what the library's results already hold. An artist the library
    /// knows keeps their id, so their page is a tap away.
    init(query: String, songs: [DeezerHit], albums: [DeezerAlbumHit], library: SearchResults) {
        func artist(_ credit: DeezerHit.Artist) -> ArtistRef {
            let folded = SongQuery.fold(credit.name)
            let known = library.artists.first { SongQuery.fold($0.name) == folded }
            return ArtistRef(id: known?.id ?? "", name: credit.name)
        }
        var seen = Set<Int>()
        self.query = query
        self.songs = songs
            .filter { hit in
                seen.insert(hit.id).inserted && !library.songs.contains {
                    RadarRules.sameTitle($0.title, hit.title) && RadarRules.credits($0.artist, hit.artist.name)
                }
            }
            .map { hit in
                DeezerFind(hit: hit, release: RadarRelease(
                    id: String(hit.album.id), title: hit.album.title, artist: artist(hit.artist),
                    released: "", type: "album", cover: hit.album.cover_medium, link: nil))
            }
        // One the library holds whole goes; one it holds in part stays, to be completed.
        self.releases = albums
            .filter { hit in
                guard let owned = library.albums.first(where: {
                    RadarRules.sameTitle($0.name, hit.title) && RadarRules.credits($0.artist, hit.artist.name)
                }) else { return true }
                // Held whole by the track count: gone. Otherwise its songs are matched after.
                return (hit.nb_tracks ?? 0) > (owned.songCount ?? 0)
            }
            .map { hit in
                RadarRelease(id: String(hit.id), title: hit.title, artist: artist(hit.artist), released: "",
                             type: hit.record_type ?? "album", cover: hit.cover_medium, link: hit.link)
            }
        // Albums lead, then EPs, then singles, each kept in Deezer's own order.
        let weight = ["album": 0, "compile": 0, "ep": 1]
        self.releases = releases.enumerated()
            .sorted { (weight[$0.element.type] ?? 2, $0.offset) < (weight[$1.element.type] ?? 2, $1.offset) }
            .map(\.element)
    }
}

/// Search's "On Deezer" rows, under the library's: a song plays its preview, on into the
/// others found; a release opens its page, to preview and get its songs.
struct DeezerSearchRows: View {
    let finds: DeezerFinds
    @Binding var navPath: NavigationPath

    @Environment(AudioPlayer.self) private var player
    @State private var showsAllSongs = false
    @State private var showsAllReleases = false

    private let collapsedLimit = 4
    private var density: CGFloat { AppSettings.shared.listDensity.verticalPadding }

    var body: some View {
        // Two sections, each under its own title, as the library's are: under one "On
        // Deezer" the albums ran straight on from the songs, and the songs' See All sat
        // between the two as if it belonged to either.
        if !finds.songs.isEmpty {
            SearchSectionHeader(title: finds.isApple ? "Songs on Apple Music" : "Songs on Deezer", hidden: finds.songs.count - collapsedLimit,
                                isExpanded: showsAllSongs) { showsAllSongs.toggle() }
            ForEach(showsAllSongs ? finds.songs : Array(finds.songs.prefix(collapsedLimit))) { find in
                DeezerSongRow(find: find, openAlbum: { navPath.append(find.release) }) { play(find) }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: density, leading: 16, bottom: density, trailing: 16))
            }
        }
        if !finds.releases.isEmpty {
            SearchSectionHeader(title: finds.isApple ? "Albums on Apple Music" : "Albums on Deezer", hidden: finds.releases.count - collapsedLimit,
                                isExpanded: showsAllReleases) { showsAllReleases.toggle() }
            ForEach(showsAllReleases ? finds.releases : Array(finds.releases.prefix(collapsedLimit))) { release in
                Button { navPath.append(release) } label: { DeezerReleaseRow(release: release, missing: finds.missing[release.id]) }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: density + 2, leading: 16, bottom: density + 2, trailing: 16))
            }
        }
    }

    private func play(_ find: DeezerFind) {
        let queue = finds.songs.compactMap(\.preview)
        guard let song = find.preview, let index = queue.firstIndex(where: { $0.id == song.id }) else {
            ToastManager.shared.show(String(localized: "No preview for this song"), icon: "speaker.slash")
            return
        }
        player.playSong(song, fromQueue: queue, startIndex: index, source: .search(query: finds.query))
    }
}

/// A song on Deezer: its cover, title and release — its preview on a tap, and in the sideload
/// build, a button to get it.
private struct DeezerSongRow: View {
    let find: DeezerFind
    let openAlbum: () -> Void
    let play: () -> Void

    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor

    private var isCurrent: Bool { player.currentSong?.id == "deezer-\(find.hit.id)" }

    private var canFetch: Bool {
        #if APPSTORE_BUILD
        return false
        #else
        return ReleaseFetcher.shared.isAvailable
        #endif
    }

    var body: some View {
        HStack(spacing: 12) {
            CoverArtImage(coverArt: find.release.cover, size: 44, cornerRadius: 6, placeholderName: find.hit.title)
                .overlay { PlayingCover(id: "deezer-\(find.hit.id)") }
            VStack(alignment: .leading, spacing: 2) {
                Marquee(key: find.hit.title, alignment: .leading) {
                    Text(find.hit.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(isCurrent ? AnyShapeStyle(accentColor.playing) : AnyShapeStyle(.primary))
                }
                Marquee(key: "\(find.hit.artist.name), \(find.release.title)", alignment: .leading) {
                    Text("\(find.hit.artist.name), \(find.release.title)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            trailing
                .frame(width: 32)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: play)
        .opacity(find.preview == nil ? 0.5 : 1)
        .contextMenu {
            Button(action: play) { Label("Play Preview", systemImage: "play.circle") }
            Button(action: openAlbum) { Label("Go to Album", systemImage: "square.stack") }
            #if !APPSTORE_BUILD
            if canFetch {
                Button { ReleaseFetcher.shared.get(find.release, track: SoulseekPick.Track(find.hit.track)) } label: {
                    Label("Get This Song", systemImage: "arrow.down.circle")
                }
            }
            #endif
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(find.hit.title), \(find.hit.artist.name)")
        .accessibilityHint("Plays its preview")
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var trailing: some View {
        if canFetch {
            #if !APPSTORE_BUILD
            SongGetControl(release: find.release, track: SoulseekPick.Track(find.hit.track))
            #endif
        } else {
            Image(systemName: "play.circle")
                .font(.title3)
                .foregroundStyle(.tertiary)
        }
    }
}

/// A release on Deezer, opening its page.
private struct DeezerReleaseRow: View {
    let release: RadarRelease
    /// Songs of it the library lacks, when it holds the rest.
    let missing: Int?
    @Environment(\.appAccentColor) private var accentColor

    var body: some View {
        HStack(spacing: 12) {
            CoverArtImage(coverArt: release.cover, size: 44, cornerRadius: 6, placeholderName: release.title)
            VStack(alignment: .leading, spacing: 2) {
                MarqueeText(text: release.title, font: .subheadline.weight(.medium), alignment: .leading)
                if let missing {
                    (Text("\(release.artist.name), ") + Text("\(missing) missing").foregroundStyle(accentColor)
                        + fetching)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text("\(release.artist.name), \(release.typeLabel)")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    /// The missing songs on their way, once their Get is tapped.
    private var fetching: Text {
        #if os(iOS) && !APPSTORE_BUILD
        if let fetch = ReleaseFetcher.shared.fetch(for: ReleaseFetch.restId(release.id)), fetch.isActive {
            return Text("  \(Image(systemName: "arrow.down.circle.fill")) \(fetch.shortStatus)")
        }
        #endif
        return Text("")
    }
}
