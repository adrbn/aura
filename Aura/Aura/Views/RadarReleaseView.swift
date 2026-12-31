import SwiftUI

/// A radar release opened like an album: every song Deezer lists for it, those the server has
/// marked and played from it, the rest playing their preview — and, in the sideload build, to
/// be had one by one or all at once.
struct RadarReleaseView: View {
    let release: RadarRelease

    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @Environment(\.openURL) private var openURL
    @State private var radarService = RadarService.shared
    @State private var tracks: [DeezerTrack]?
    @State private var unreachable = false
    /// The colour of the cover's foot, which the whole page takes on the iPhone.
    @State private var footTint: (key: String, color: UIColor)?
    @State private var footMissing: String?
    @State private var heroScroll = CoverHeroScroll()
    /// The release's songs on the server, looked up in full once the page opens.
    @State private var held: [Song]?
    /// The date Deezer gives on the release's own page, for one opened from search (issue: no year).
    @State private var fetchedDate: Date?
    private var date: Date? { release.releaseDate ?? fetchedDate }

    /// Named after the release, never "Release Radar": it is also opened from search and
    /// from a partly owned album. Its album on the server when the songs held are all filed
    /// in one, so the source opens that album.
    private var source: PlaybackSource {
        let albums = Set(onServer.compactMap(\.albumId))
        if albums.count == 1, let id = albums.first { return .album(id: id, name: release.title) }
        return .mix(id: "radar", name: release.title)
    }
    /// The release in its own order: the server's copy of each song it has, the preview of
    /// the rest.
    private var songs: [Song] {
        tracks?.compactMap { librarySong(for: $0) ?? $0.previewSong(of: release) } ?? []
    }

    /// The release's songs the server has, wherever they're filed — a single that came out
    /// ahead of it, songs fetched one by one. The radar's few until the full look-up lands.
    private var onServer: [Song] { held ?? radarService.current?.inLibrary[release.id] ?? [] }

    private var canFetch: Bool {
        #if APPSTORE_BUILD
        return false
        #else
        return ReleaseFetcher.shared.isAvailable
        #endif
    }

    /// The server has every song of the release: there is nothing left to get.
    private var isWhole: Bool {
        guard let tracks, !tracks.isEmpty else { return false }
        return tracks.allSatisfy { librarySong(for: $0) != nil }
    }

    var body: some View {
        List {
            Group {
                // The library album's opening on the iPhone: a release from Deezer reads as
                // one of the albums it may become.
                coverHero
            }
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            if let tracks {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                    RadarTrackRow(track: track, number: track.track_position ?? index + 1, release: release,
                                  librarySong: librarySong(for: track), canFetch: canFetch) {
                        play(track)
                    }
                    .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding, leading: 16,
                                              bottom: AppSettings.shared.listDensity.verticalPadding, trailing: 16))
                    .listRowBackground(Color.clear)
                }
                // Closes the list as it does an album's.
                ListSummaryRow(text: meta)
            } else if unreachable {
                ContentUnavailableView {
                    Label("Deezer couldn't be reached", systemImage: "wifi.exclamationmark")
                } actions: {
                    Button("Retry") { Task { await load() } }
                        .buttonStyle(.bordered)
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            } else {
                SkeletonSongList(count: 6, showsArt: false)
                    .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding, leading: 16,
                                              bottom: AppSettings.shared.listDensity.verticalPadding, trailing: 16))
            }

            ListEndSpacer()
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
        .followsFetchCard()
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .modifier(AlbumPageChrome(title: release.title,
                                  page: pageColor, scroll: heroScroll))
        .environment(\.appAccentColor, CoverHeroKit.highlight(on: footColor) ?? accentColor)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if let link = release.link.flatMap(URL.init(string:)) {
                        Button { openURL(link) } label: { Label(String(localized: release.linkTitle), systemImage: "arrow.up.right") }
                    }
                    if let artistId = release.artist.libraryId {
                        Button { player.pendingArtistId = artistId } label: {
                            Label("Go to Artist", systemImage: "person")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis").rotationEffect(.degrees(90))
                }
                .tint(.primary)
                .accessibilityLabel("More")
                .coverDisc(true)
            }
            .coverGlass(true)
        }
        .task { await load() }
        .task(id: release.largeCover) {
            guard let key = release.largeCover, footColor == nil else { return }
            let color = await PageTint.foot(key, size: ArtworkCache.displayRequestSize(pointSize: PlatformScreen.width))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) {
                if let color { footTint = (key, color) } else { footMissing = key }
            }
        }
    }

    // MARK: Cover hero

    private var footColor: UIColor? {
        guard let key = release.largeCover else { return nil }
        if let tint = footTint, tint.key == key { return tint.color }
        return PageTint.footNow(key)
    }

    private var pageColor: Color { footColor.map { Color(uiColor: $0) } ?? Color.themeBg }

    private var coverReady: Bool {
        guard let key = release.largeCover else { return true }
        return footColor != nil || footMissing == key
    }

    private var coverHero: some View {
        CoverHero(page: pageColor, scroll: heroScroll, ready: coverReady) { side in
            CoverArtAsyncImage(coverArt: release.largeCover, size: side, cornerRadius: 0)
        } titles: {
            CoverHeroKit.name(release.title)
            if let artistId = release.artist.libraryId {
                Button { player.pendingArtistId = artistId } label: {
                    MarqueeText(text: release.byline, font: .title3, color: .white.opacity(0.92), alignment: .leading)
                }
                .buttonStyle(.borderless)
            } else {
                MarqueeText(text: release.byline, font: .title3, color: .white.opacity(0.92), alignment: .leading)
            }
            Text(verbatim: [release.typeLabel, date.map { String(Calendar.current.component(.year, from: $0)) }]
                    .compactMap { $0 }.joined(separator: " · "))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            #if !APPSTORE_BUILD
            if let fetch = wholeFetch, fetch.isActive {
                MarqueeText(text: [fetch.headline, fetch.detail].filter { !$0.isEmpty }.joined(separator: " · "),
                            font: .caption, color: .secondary)
            }
            #endif
        } buttons: {
            HStack(spacing: 16) {
                CoverHeroKit.circle("shuffle") { player.playShuffled(songs, source: source) }
                    .disabled(songs.isEmpty)
                CoverHeroKit.play(page: pageColor) { play(nil) }
                    .disabled(songs.isEmpty)
                if isWhole { inLibraryCircle } else if canFetch { getCircle } else {
                    // The App Store build has no Get It.
                    CoverHeroKit.circle("text.append") { player.addToQueue(songs) }
                        .disabled(songs.isEmpty)
                        .accessibilityLabel(Text("Add to Queue"))
                }
            }
        }
    }

    /// Get It's place once the server holds every song, checked against its tracks: a tick
    /// that says it's done, and opens the album when the songs sit in one.
    private var inLibraryCircle: some View {
        let albums = Set(onServer.compactMap(\.albumId))
        return CoverHeroKit.circle("checkmark") {
            if albums.count == 1, let id = albums.first { player.pendingAlbumId = id }
        }
        .accessibilityLabel(Text("In your library"))
    }

    /// Get It as the hero's third circle, where the album page has its heart: the whole
    /// release, or what the server lacks of it. Its progress shows in the card at the foot.
    @ViewBuilder
    private var getCircle: some View {
        #if !APPSTORE_BUILD
        let fetch = wholeFetch
        CoverHeroKit.circle(getAllIcon(fetch), tint: fetch?.stage == .failed ? .orange : .white) { getAll() }
            .disabled(fetch.map { $0.isActive || $0.stage == .ready } ?? false)
            .accessibilityLabel(getAllTitle(fetch))
        #endif
    }

    /// "Single · 25 Sept 2026 · 12 songs · 41 min"
    private var meta: String {
        var parts = [release.typeLabel]
        if let date { parts.append(date.formatted(date: .abbreviated, time: .omitted)) }
        if let tracks {
            parts.append(String(localized: "\(tracks.count) songs"))
            let seconds = tracks.compactMap(\.duration).reduce(0, +)
            if seconds > 0 { parts.append(String(localized: "\(max(1, seconds / 60)) min")) }
        }
        return parts.joined(separator: " · ")
    }

    #if !APPSTORE_BUILD
    private var wholeFetch: ReleaseFetch? {
        ReleaseFetcher.shared.fetch(for: gapsToFill == nil ? release.id : ReleaseFetch.restId(release.id))
    }

    private func getAll() {
        // Part of it already on the server: only the songs it lacks, filed into that album.
        if let gaps = gapsToFill { ReleaseFetcher.shared.complete(release, missing: gaps.tracks, album: gaps.album) }
        else { ReleaseFetcher.shared.get(release) }
    }

    /// The release's songs the server lacks and the library album they belong in, when the
    /// server already holds some of it; nil when it holds none.
    private var gapsToFill: (tracks: [SoulseekPick.Track], album: String)? {
        guard let tracks, !onServer.isEmpty else { return nil }
        let missing = tracks.filter { librarySong(for: $0) == nil }
        let albums = Dictionary(grouping: onServer.compactMap(\.albumId), by: { $0 })
        guard !missing.isEmpty, let album = albums.max(by: { $0.value.count < $1.value.count })?.key else { return nil }
        return (missing.map(SoulseekPick.Track.init), album)
    }

    private func getAllTitle(_ fetch: ReleaseFetch?) -> String {
        switch fetch?.stage {
        case nil:
            if let count = gapsToFill?.tracks.count { return String(localized: "Get \(count) Missing") }
            return String(localized: "Get \(release.typeLabel)")
        case .failed?: return String(localized: "Try Again")
        case .ready?: return String(localized: "In Your Library")
        default: return fetch!.shortStatus
        }
    }

    private func getAllIcon(_ fetch: ReleaseFetch?) -> String {
        switch fetch?.stage {
        case nil: return "arrow.down.circle"
        case .failed?: return "arrow.clockwise"
        case .ready?: return "checkmark.circle.fill"
        default: return "arrow.down.circle.dotted"
        }
    }
    #endif

    // MARK: Playing

    private func librarySong(for track: DeezerTrack) -> Song? {
        onServer.first { RadarRules.sameTitle($0.title, track.title) }
    }

    /// From the top, or from one song, through the release in its own order — the server's
    /// copies and the previews of the rest — then on into the rest of the radar, as its
    /// playlist would.
    private func play(_ track: DeezerTrack?) {
        let songs = songs
        let song: Song?
        if let track {
            let id = librarySong(for: track)?.id ?? "deezer-\(track.id)"
            song = songs.first { $0.id == id }
        } else {
            song = songs.first
        }
        guard let song else {
            ToastManager.shared.show(track == nil ? String(localized: "No previews for this release")
                                                  : String(localized: "No preview for this song"),
                                     icon: "speaker.slash")
            return
        }
        start(song, of: songs)
    }

    private func start(_ song: Song, of songs: [Song]) {
        let queue = radarService.queue(playing: songs, of: release)
        let index = queue.firstIndex { $0.id == song.id } ?? 0
        player.playSong(song, fromQueue: queue, startIndex: index, source: source)
    }

    private func load() async {
        // The list already held shows at once, however old; the fresh one replaces it.
        if tracks == nil, let kept = radarService.trackLists[release.id] { tracks = kept.tracks }
        let loaded = await radarService.tracks(of: release)
        if let loaded { tracks = loaded }
        unreachable = loaded == nil && tracks == nil
        held = await radarService.held(release)
        if release.releaseDate == nil, fetchedDate == nil,
           let text = await RadarCatalog.releaseDate(albumId: release.id) {
            fetchedDate = RadarWindow.formatter.date(from: text)
        }
    }
}

/// One song of a radar release: its number, title and length — its preview on a tap, and
/// what the sideload build can do to get it.
private struct RadarTrackRow: View {
    let track: DeezerTrack
    let number: Int
    let release: RadarRelease
    let librarySong: Song?
    let canFetch: Bool
    let play: () -> Void

    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @State private var showAddToPlaylist = false
    @State private var showShare = false

    private var isCurrent: Bool {
        guard let current = player.currentSong?.id else { return false }
        return current == "deezer-\(track.id)" || current == librarySong?.id
    }

    /// What the queue gets: the server's copy, or the preview.
    private var song: Song? { librarySong ?? track.previewSong(of: release) }

    private var subtitle: String {
        var parts: [String] = []
        if let name = track.artist?.name, !release.isBy(name) { parts.append(name) }
        if let seconds = track.duration, seconds > 0 {
            parts.append(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Text("\(number)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .opacity(isCurrent ? 0 : 1)
                .overlay { if isCurrent { PlayingSign().foregroundStyle(accentColor.playing) } }
                .frame(minWidth: 22)
            VStack(alignment: .leading, spacing: 2) {
                Marquee(key: track.title, alignment: .leading) {
                    Text(track.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(isCurrent ? AnyShapeStyle(accentColor.playing) : AnyShapeStyle(.primary))
                }
                if !subtitle.isEmpty {
                    Marquee(key: subtitle, alignment: .leading) {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 8)
            trailing
                .frame(width: 32)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: play)
        .opacity(track.previewURL == nil && librarySong == nil ? 0.5 : 1)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if let song {
                Button { player.addToQueue(song) } label: { Image(systemName: "text.append") }
                    .accessibilityLabel("Add to Queue").tint(.orange)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if let song {
                Button { player.playNext(song) } label: { Image(systemName: "text.insert") }
                    .accessibilityLabel("Play Next").tint(.blue)
            }
            #if !APPSTORE_BUILD
            if canFetch && librarySong == nil {
                Button { ReleaseFetcher.shared.get(release, track: SoulseekPick.Track(track)) } label: {
                    Image(systemName: "arrow.down.circle")
                }
                .accessibilityLabel("Get This Song").tint(accentColor)
            }
            #endif
        }
        // The library's song menu, in its order; a preview keeps what a preview can do.
        .contextMenu {
            if let song {
                Button { player.playNext(song) } label: { Label("Play Next", systemImage: "text.insert") }
                Button { player.addToQueue(song) } label: { Label("Add to Queue", systemImage: "text.append") }
                Divider()
            }
            Button(action: play) {
                Label(librarySong == nil ? "Play Preview" : "Play", systemImage: "play.circle")
            }
            if let librarySong {
                Button { showAddToPlaylist = true } label: {
                    Label("Add to Playlist", systemImage: "text.badge.plus")
                }
                Divider()
                Button { showShare = true } label: { Label("Share", systemImage: "square.and.arrow.up") }
                Button { player.startRadioFromSong(librarySong) } label: {
                    Label("Start Radio", systemImage: "antenna.radiowaves.left.and.right")
                }
                if let albumId = librarySong.albumId {
                    Divider()
                    Button { player.pendingAlbumId = albumId } label: {
                        Label("Go to Album", systemImage: "square.stack")
                    }
                }
            }
            if let artistId = librarySong?.artistId ?? release.artist.libraryId {
                Button { player.pendingArtistId = artistId } label: { Label("Go to Artist", systemImage: "person") }
            }
            #if !APPSTORE_BUILD
            if canFetch && librarySong == nil {
                Button { ReleaseFetcher.shared.get(release, track: SoulseekPick.Track(track)) } label: {
                    Label("Get This Song", systemImage: "arrow.down.circle")
                }
            }
            #endif
        }
        .accessibilityElement(children: .combine)
        .sheet(isPresented: $showAddToPlaylist) {
            if let librarySong { AddToPlaylistView(song: librarySong) }
        }
        .sheet(isPresented: $showShare) {
            if let librarySong { SongShareSheet(song: librarySong) }
        }
        .accessibilityLabel("\(number). \(track.title)")
        .accessibilityHint(librarySong == nil ? "Plays its preview" : "Plays it from your library")
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var trailing: some View {
        if librarySong != nil {
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(accentColor)
                .accessibilityLabel("In your library")
        } else if canFetch {
            #if !APPSTORE_BUILD
            getControl
            #endif
        }
    }

    #if !APPSTORE_BUILD
    private var getControl: some View {
        SongGetControl(release: release, track: SoulseekPick.Track(track))
    }
    #endif
}

#if !APPSTORE_BUILD
/// A song's Get button, then how far along it is: its own fetch — or its whole release's,
/// which covers it.
struct SongGetControl: View {
    let release: RadarRelease
    let track: SoulseekPick.Track

    @Environment(\.appAccentColor) private var accentColor

    var body: some View {
        let fetcher = ReleaseFetcher.shared
        let own = fetcher.fetch(for: ReleaseFetch.id(release.id, track: track.id))
        let whole = fetcher.fetch(for: release.id)
        // An album being completed: its fetch covers the song when the song is among those missing.
        let rest = fetcher.fetch(for: ReleaseFetch.restId(release.id)).flatMap { $0.missing?.contains(track) == true ? $0 : nil }
        let shown = [whole, rest].compactMap { $0 }.first { $0.stage != .failed && $0.covers(track.id) } ?? own
        switch shown?.stage {
        case .searching?, .downloading?, .importing?:
            FetchRing(fetch: shown!, share: shown!.share(of: track.id))
        case .ready?:
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(accentColor)
                .accessibilityLabel("In your library")
        default:
            Button { fetcher.get(release, track: track) } label: {
                Image(systemName: own?.stage == .failed ? "arrow.clockwise.circle" : "arrow.down.circle")
                    .font(.title3)
                    .foregroundStyle(own?.stage == .failed ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Get This Song")
        }
    }
}
#endif
