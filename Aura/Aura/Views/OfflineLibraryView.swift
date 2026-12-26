import SwiftUI

// MARK: - Offline grouping models

/// An album reconstructed purely from locally-available songs (downloads + cache).
struct OfflineAlbum: Identifiable {
    let id: String
    let name: String
    let artist: String
    let coverArt: String?
    let songs: [Song]

    /// The album a song is grouped under.
    static func key(of song: Song) -> String { song.albumId ?? song.album ?? "unknown" }

    static func group(_ songs: [Song]) -> [OfflineAlbum] {
        var order: [String] = []
        var map: [String: [Song]] = [:]
        for song in songs {
            let key = key(of: song)
            if map[key] == nil { order.append(key) }
            map[key, default: []].append(song)
        }
        return order.map { key in
            let items = map[key]!
            let sorted = items.sorted { ($0.track ?? 0) < ($1.track ?? 0) }
            return OfflineAlbum(
                id: key,
                name: items.first?.album ?? String(localized: "Unknown Album"),
                artist: items.first?.artist ?? String(localized: "Unknown Artist"),
                coverArt: items.first?.coverArt,
                songs: sorted
            )
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// An artist reconstructed from locally-available songs.
struct OfflineArtist: Identifiable {
    let id: String
    let name: String
    let coverArt: String?
    let songs: [Song]

    var albumCount: Int { Set(songs.map(OfflineAlbum.key(of:))).count }

    static func group(_ songs: [Song]) -> [OfflineArtist] {
        var order: [String] = []
        var map: [String: [Song]] = [:]
        for song in songs {
            let key = song.artistId ?? song.artist ?? "unknown"
            if map[key] == nil { order.append(key) }
            map[key, default: []].append(song)
        }
        return order.map { key in
            let items = map[key]!
            return OfflineArtist(
                id: key,
                name: items.first?.artist ?? String(localized: "Unknown Artist"),
                coverArt: items.first?.coverArt,
                songs: items
            )
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

#if os(iOS)
// MARK: - Library, offline

/// The Library tab as online — the big title, the reader's own categories as a list —
/// keeping the categories that can be answered from this iPhone.
struct OfflineLibraryView: View {
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @Environment(\.scenePhase) private var scenePhase
    @State private var appSettings = AppSettings.shared
    @State private var library = OfflineLibrary.shared
    @State private var navPath = NavigationPath()
    @State private var scrollY: CGFloat = 0

    /// The enabled categories that open something offline, each once.
    private var categories: [LibraryCategory] {
        let enabled = appSettings.enabledLibraryCategories
        return enabled.filter { category in
            switch category {
            case .recentlyPlayed, .frequentlyPlayed, .radar, .radio, .folders, .stats: return false
            // Offline, both are the artists of the songs here: one row is enough.
            case .albumArtists: return !enabled.contains(.artists)
            default: return true
            }
        }
    }

    var body: some View {
        NavigationStack(path: $navPath) {
            List {
                TabTitleRow("library").clearRow()
                OfflineStatusLine()
                    .padding(.bottom, 10)
                    .clearRow()
                ForEach(categories) { category in
                    if let route = Self.route(for: category) {
                        NavigationLink(value: route) {
                            Label {
                                Text(LocalizedStringKey(category.rawValue)).foregroundStyle(.primary)
                            } icon: {
                                Image(systemName: category.icon).foregroundStyle(accentColor)
                            }
                        }
                        .listRowBackground(Color.clear)
                    }
                }
                Text("Downloads stay until you remove them. Streamed songs are kept too, but iOS may clear them when storage runs low.")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 32)
                    .padding(.top, 24)
                    .clearRow()
                ListEndSpacer().clearRow()
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .tabRootGlass(scrollY: $scrollY)
            .offlineDestinations()
            .opensLinks($navPath, offline: true)
        }
        .onAppear {
            library.refresh()
            consumePending()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { library.refresh() }
        }
        .onChange(of: player.pendingFavoritesOpen) { _, _ in consumePending() }
    }

    static func route(for category: LibraryCategory) -> OfflineRoute? {
        switch category {
        case .songs: return .songs(.all)
        case .albums: return .albums
        case .favourites: return .songs(.favourites)
        case .random: return .songs(.random)
        case .genres: return .genres
        case .artists, .albumArtists: return .artists
        case .downloaded: return .downloads
        case .recentlyPlayed, .frequentlyPlayed, .radar, .radio, .folders, .stats: return nil
        }
    }

    /// Now Playing's favourites link, opened here. Its artist, album and genre links open
    /// in the tab on screen (`opensLinks`).
    private func consumePending() {
        if player.pendingFavoritesOpen {
            player.pendingFavoritesOpen = false
            navPath.append(OfflineRoute.songs(.favourites))
        }
    }

    static func count(_ n: Int, _ noun: String) -> String {
        noun == "album" ? String(localized: "\(n) albums") : String(localized: "\(n) songs")
    }
}

// MARK: - Library pages

/// Songs, Favorite Songs, Random or a genre: Shuffle and Play, then the songs.
struct OfflineSongsPage: View {
    let list: OfflineSongList
    @State private var library = OfflineLibrary.shared

    var body: some View {
        let songs = library.songs(of: list)
        List {
            if songs.isEmpty {
                ContentUnavailableView(emptyTitle, systemImage: "music.note",
                                       description: Text("Download songs while you're online, and they'll be here."))
                    .padding(.top, 60)
                    .clearRow()
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(OfflineLibraryView.count(songs.count, "song"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    OfflinePlayButtons(songs: songs, source: list.source)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 8)
                .clearRow()
                OfflineSongRows(songs: songs, source: list.source)
            }
            ListEndSpacer(height: 60).clearRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.themeBg)
        .scrollIndicators(.hidden)
        .alphabetIndex(list == .all ? songs.enumerated().map { ($0.offset, $0.element.title) } : [])
        .navigationTitle(list.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { library.refresh() }
    }

    private var emptyTitle: LocalizedStringKey {
        switch list {
        case .favourites: return "No Favorite Songs Here"
        default: return "No Songs Here"
        }
    }
}

/// Every album with songs here, in the online Albums grid.
struct OfflineAlbumsPage: View {
    @State private var library = OfflineLibrary.shared
    /// Name or artist: the other online orders need the server's play counts and dates.
    @AppStorage("offline_albums_by_artist") private var byArtist = false
    private let columns = [GridItem(.adaptive(minimum: 160 * Pad.scale), spacing: 16)]

    private var albums: [OfflineAlbum] {
        guard byArtist else { return library.albums }
        return library.albums.sorted {
            let order = $0.artist.localizedCaseInsensitiveCompare($1.artist)
            return order == .orderedSame
                ? $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                : order == .orderedAscending
        }
    }

    var body: some View {
        let albums = albums
        ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(albums) { album in
                    OfflineAlbumCard(album: album)
                }
            }
            .padding()
            ListEndSpacer()
        }
        .scrollIndicators(.hidden)
        .background(Color.themeBg)
        .alphabetIndex(albums.map { ($0.id, byArtist ? $0.artist : $0.name) })
        .navigationTitle("albums")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort By", selection: $byArtist) {
                        Text("Name").tag(false)
                        Text("Artist").tag(true)
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
            }
        }
        .onAppear { library.refresh() }
    }
}

/// Every artist with songs here.
struct OfflineArtistsPage: View {
    @State private var library = OfflineLibrary.shared
    /// 0 name, 1 album count, 2 song count: what the songs on the phone can tell.
    @AppStorage("offline_artists_sort") private var sort = 0

    private var artists: [OfflineArtist] {
        switch sort {
        case 1: return library.artists.sorted { $0.albumCount > $1.albumCount }
        case 2: return library.artists.sorted { $0.songs.count > $1.songs.count }
        default: return library.artists
        }
    }

    var body: some View {
        let artists = artists
        List {
            ForEach(artists) { artist in
                NavigationLink(value: OfflineRoute.artist(artist.id)) {
                    OfflineRow(title: artist.name,
                               detail: OfflineLibraryView.count(artist.albumCount, "album") + " · "
                                   + OfflineLibraryView.count(artist.songs.count, "song")) {
                        CoverArtImage(coverArt: artist.coverArt, size: 44, cornerRadius: 22,
                                      placeholderName: artist.name, placeholderKind: .artist)
                    }
                }
                .offlineRowStyle()
            }
            ListEndSpacer(height: 60).clearRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.themeBg)
        .scrollIndicators(.hidden)
        .alphabetIndex(sort == 0 ? artists.map { ($0.id, $0.name) } : [])
        .navigationTitle("Artists")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort By", selection: $sort) {
                        Text("Name").tag(0)
                        Text("Album Count").tag(1)
                        Text("Song Count").tag(2)
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
            }
        }
        .onAppear { library.refresh() }
    }
}

/// The genres of the songs here, as the online list shows them.
struct OfflineGenresPage: View {
    @State private var library = OfflineLibrary.shared

    var body: some View {
        List {
            ForEach(library.genres, id: \.name) { genre in
                NavigationLink(value: OfflineRoute.songs(.genre(genre.name))) {
                    HStack {
                        Text(genre.name)
                        Spacer()
                        Text(OfflineLibraryView.count(genre.songs.count, "song"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .listRowBackground(Color.clear)
            }
            ListEndSpacer(height: 60).clearRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.themeBg)
        .scrollIndicators(.hidden)
        .navigationTitle("Genres")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { library.refresh() }
    }
}

/// A Made For You mix, reduced to its songs on this iPhone.
struct OfflineMixDetailView: View {
    let mix: Mix

    var body: some View {
        List {
            OfflinePageHeader(title: mix.title, subtitle: mix.subtitle,
                              songs: mix.songs, source: .mix(id: mix.id, name: mix.title)) {
                EditorialMixCover(mix: mix, size: 260, cornerRadius: 12)
            }
            .clearRow()
            OfflineSongRows(songs: mix.songs, source: .mix(id: mix.id, name: mix.title))
            ListSummaryRow(text: ListSummaryRow.text(songs: mix.songs))
            ListEndSpacer().clearRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .background(Color.themeBg)
        .navigationTitle(mix.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Shared pieces

/// Shuffle beside a wide Play, as on the online album pages.
struct OfflinePlayButtons: View {
    let songs: [Song]
    var source: PlaybackSource = .unknown
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor

    var body: some View {
        // The online pages' pair: Play and Shuffle, side by side, the same width.
        HStack(spacing: 12) {
            Button {
                guard let first = songs.first else { return }
                player.playSong(first, fromQueue: songs, startIndex: 0, source: source)
            } label: {
                Label("Play", systemImage: "play.fill")
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 11)
                    .background(accentColor).foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.borderless)
            Button { player.playShuffled(songs, source: source) } label: {
                Label("Shuffle", systemImage: "shuffle")
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 11)
                    .background(Color.primary.opacity(0.08)).foregroundStyle(.primary)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.borderless)
        }
        .disabled(songs.isEmpty)
    }
}

/// Play Next and Add to Queue for a whole album or playlist, from the page's top bar.
struct QueueAllMenu: ViewModifier {
    let songs: [Song]
    let name: String
    @Environment(AudioPlayer.self) private var player

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { player.playNext(songs, name: name) } label: {
                        Label("Play Next", systemImage: "text.insert")
                    }
                    Button { player.addToQueue(songs) } label: {
                        Label("Add to Queue", systemImage: "text.append")
                    }
                } label: {
                    Image(systemName: "ellipsis").rotationEffect(.degrees(90))
                }
                .tint(.primary)
                .disabled(songs.isEmpty)
            }
        }
        .auraSettleTopBar()
    }
}

/// A cover, a name and what's held of it — the list layout's row, offline.
struct OfflineRow<Cover: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var cover: () -> Cover

    var body: some View {
        HStack(spacing: 12) {
            cover()
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
        }
        .contentShape(Rectangle())
        .scrollEnter()
    }
}

extension View {
    func offlineRowStyle() -> some View {
        listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

/// An album as the grids draw it, opening its offline page.
struct OfflineAlbumCard: View {
    let album: OfflineAlbum
    var size: CGFloat = 160
    @Environment(AudioPlayer.self) private var player

    var body: some View {
        NavigationLink(value: OfflineRoute.album(album.id)) {
            VStack(alignment: .leading, spacing: 4) {
                CoverArtImage(coverArt: album.coverArt, size: size, cornerRadius: 10,
                              placeholderName: album.name, placeholderKind: .album)
                Text(album.name)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .foregroundStyle(.primary)
                Text(album.artist)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: size)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                if let first = album.songs.first {
                    player.playSong(first, fromQueue: album.songs, startIndex: 0, source: .album(id: album.id, name: album.name))
                }
            } label: { Label("Play", systemImage: "play.fill") }
            Button { player.playShuffled(album.songs, source: .album(id: album.id, name: album.name)) } label: {
                Label("Shuffle", systemImage: "shuffle")
            }
            Button { player.addToQueue(album.songs) } label: {
                Label("Add to Queue", systemImage: "text.append")
            }
        }
        .scrollEnter()
    }
}

/// The head of an offline album, playlist, artist or mix page, in the online pages'
/// layout: the cover, the name, Shuffle and Play, then what's held.
private struct OfflinePageHeader<Cover: View>: View {
    let title: String
    var subtitle: String?
    /// A line under the buttons, for a page with no song list to close with one.
    var detail: String?
    let songs: [Song]
    var source: PlaybackSource = .unknown
    @ViewBuilder var cover: () -> Cover

    var body: some View {
        // The online album header's rhythm, space for space.
        VStack(spacing: 12) {
            Spacer().frame(height: 0)
            cover()
                .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
            Text(title)
                .font(.title2.bold())
                .scrollEnter()
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .padding(.horizontal, 24)
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            OfflinePlayButtons(songs: songs, source: source)
                .padding(.horizontal, 16)
                .padding(.top, 8)
            if let detail {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.down.circle.fill")
                    Text(detail)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, DetailListLayout.gap)
    }
}

/// A page's songs, as rows the way the online pages list them, with the same swipes and
/// menu: a favourite made offline waits in `StarQueue` until the server is back.
private struct OfflineSongRows: View {
    let songs: [Song]
    var showArt = true
    var showTrackNumber = false
    var source: PlaybackSource = .unknown
    /// A playlist's rows: a song can be taken out of it offline too.
    var onRemove: ((Song) -> Void)? = nil
    @Environment(AudioPlayer.self) private var player

    var body: some View {
        ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
            SongRowView(song: song, showArt: showArt, showTrackNumber: showTrackNumber,
                        onRemove: onRemove.map { remove in { remove(song) } }) {
                player.playSong(song, fromQueue: songs, startIndex: index, source: source)
            }
            .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding,
                                      leading: 16,
                                      bottom: AppSettings.shared.listDensity.verticalPadding,
                                      trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
    }
}

private extension View {
    /// An offline page: a plain list on its cover's colour, its bar bare like the online
    /// pages' — the name is under the cover already.
    func offlinePage(title: String, coverArt: String?) -> some View {
        listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .background(ArtworkCanvas(coverArt: coverArt))
            .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Offline Album Detail

struct OfflineAlbumDetailView: View {
    let album: OfflineAlbum

    var body: some View {
        List {
            OfflinePageHeader(title: album.name, subtitle: album.artist,
                              songs: album.songs, source: .album(id: album.id, name: album.name)) {
                CoverArtAsyncImage(coverArt: album.coverArt, size: 260)
            }
            .clearRow()
            OfflineSongRows(songs: album.songs, showArt: false, showTrackNumber: true,
                            source: .album(id: album.id, name: album.name))
            ListSummaryRow(text: ListSummaryRow.text(year: album.songs.first?.year, songs: album.songs))
            ListEndSpacer().clearRow()
        }
        .offlinePage(title: album.name, coverArt: album.coverArt)
        .modifier(QueueAllMenu(songs: album.songs, name: album.name))
    }
}

// MARK: - Offline Playlist Detail

/// The locally-playable subset of a snapshotted playlist.
struct OfflinePlaylistDetailView: View {
    let snapshot: OfflinePlaylistSnapshot
    let allSongs: [Song]
    /// Taken out here: the edit waits for the server, and the saved copy drops them at once.
    @State private var removed: Set<String> = []

    init(snapshot: OfflinePlaylistSnapshot, availableSongs: [Song]) {
        self.snapshot = snapshot
        self.allSongs = availableSongs
    }

    private var availableSongs: [Song] { allSongs.filter { !removed.contains($0.id) } }

    private func remove(_ song: Song) {
        removed.insert(song.id)
        Task { _ = try? await PlaylistEditQueue.shared.remove([song.id], from: snapshot.id) }
    }

    var body: some View {
        List {
            OfflinePageHeader(title: snapshot.name,
                              songs: availableSongs, source: .playlist(id: snapshot.id, name: snapshot.name)) {
                if let period = WrappedCovers.period(for: snapshot.id) {
                    GeneratedCoverView(nature: .retrospective(period.coverLabel), size: 200, cornerRadius: 12)
                } else {
                    PlaylistCoverView(playlistId: snapshot.id, coverArt: snapshot.coverArt, size: 200,
                                      cornerRadius: 12, placeholderName: snapshot.name)
                }
            }
            .clearRow()
            OfflineSongRows(songs: availableSongs, source: .playlist(id: snapshot.id, name: snapshot.name),
                            onRemove: remove)
            ListSummaryRow(text: ListSummaryRow.text(songs: availableSongs))
            ListEndSpacer().clearRow()
        }
        .offlinePage(title: snapshot.name, coverArt: snapshot.coverArt)
        .modifier(QueueAllMenu(songs: availableSongs, name: snapshot.name))
    }
}

// MARK: - Offline Artist Detail

struct OfflineArtistDetailView: View {
    let artist: OfflineArtist
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @State private var layoutWidth: CGFloat = 0
    @State private var heroScroll = ArtistHeroScroll()

    private var albums: [OfflineAlbum] { OfflineAlbum.group(artist.songs) }

    /// Most played first, as online.
    private var topSongs: [Song] {
        artist.songs.enumerated()
            .sorted { a, b in
                let pa = a.element.playCount ?? 0, pb = b.element.playCount ?? 0
                return pa == pb ? a.offset < b.offset : pa > pb
            }
            .map(\.element)
    }

    /// Two covers across, as the artist pages online.
    private var cardSize: CGFloat {
        guard layoutWidth > 0 else { return 160 }
        return max((layoutWidth - 32 - 16) / 2, 100)
    }

    var body: some View {
        List {
            // The online page's head: the portrait across the screen, the actions under it.
            VStack(spacing: 6) {
                ArtistHero(coverArt: artist.coverArt, artistImageURL: nil, name: artist.name,
                           plays: artist.songs.compactMap(\.playCount).reduce(0, +),
                           isLoading: false, stretch: heroScroll.stretch)
                HStack(spacing: 10) {
                    Button {
                        guard let first = topSongs.first else { return }
                        player.playSong(first, fromQueue: topSongs, startIndex: 0,
                                        source: .artist(id: artist.id, name: artist.name))
                    } label: {
                        Label("Play", systemImage: "play.fill")
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(accentColor)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.borderless)
                    Button {
                        player.playShuffled(topSongs, source: .artist(id: artist.id, name: artist.name))
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Color.primary.opacity(0.08))
                            .foregroundStyle(accentColor)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.borderless)
                }
                .lineLimit(1)
                .padding(.horizontal, 16)
            }
            .frame(maxWidth: .infinity)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            // The online page's songs: the same rows, swipes and menu, and the rest one tap away.
            Text("Top Songs")
                .font(.title2.bold())
                .scrollEnter()
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 4, trailing: 16))
            ForEach(Array(topSongs.prefix(5).enumerated()), id: \.element.id) { index, song in
                SongRowView(song: song, showArtist: false) {
                    player.playSong(song, fromQueue: topSongs, startIndex: index,
                                    source: .artist(id: artist.id, name: artist.name))
                }
                .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding,
                                          leading: 16,
                                          bottom: AppSettings.shared.listDensity.verticalPadding,
                                          trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            if topSongs.count > 5 {
                auraNavigationLink {
                    ArtistAllSongsView(artistName: artist.name, songs: topSongs)
                } label: {
                    Text("See All Songs")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(accentColor)
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            Text("Albums")
                .font(.title2.bold())
                .scrollEnter()
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 4, trailing: 16))
            // Fixed columns rather than adaptive ones: each card is laid out at the width
            // it's given, so the covers can't overhang their cells.
            LazyVGrid(columns: [GridItem(.fixed(cardSize), spacing: 16), GridItem(.fixed(cardSize))],
                      alignment: .leading, spacing: 16) {
                ForEach(albums) { album in OfflineAlbumCard(album: album, size: cardSize) }
            }
            // A List row holding links gets the list's disclosure arrow, which sat beside
            // the right-hand cover.
            .navigationLinkIndicatorVisibility(.hidden)
            .padding(.horizontal, 16)
            .clearRow()
            ListEndSpacer().clearRow()
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { layoutWidth = $0 }
        .artistHeroPage($heroScroll, title: artist.name)
    }
}
#endif
