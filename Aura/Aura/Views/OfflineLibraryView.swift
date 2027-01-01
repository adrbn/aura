import SwiftUI

// MARK: - Offline grouping models

/// An album reconstructed purely from locally-available songs (downloads + cache).
struct OfflineAlbum: Identifiable {
    let id: String
    let name: String
    let artist: String
    let coverArt: String?
    let songs: [Song]
    /// Whose album it is, each with their id: the album's artists, not one song's guests.
    var artists: [ArtistRef]? = nil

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
            let sorted = items.sorted { ($0.discNumber ?? 1, $0.track ?? 0) < ($1.discNumber ?? 1, $1.track ?? 0) }
            let credit = items.lazy.compactMap(\.albumArtists).first { !$0.isEmpty }
            return OfflineAlbum(
                id: key,
                name: items.first?.album ?? String(localized: "Unknown Album"),
                artist: credit.map { $0.map(\.name).joined(separator: " • ") }
                    ?? items.first?.artist ?? String(localized: "Unknown Artist"),
                coverArt: items.first?.coverArt,
                songs: sorted,
                artists: credit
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
    /// Their own photo's id, when the saved library knows it. It may not be on this iPhone:
    /// `coverArt`, a song's cover, stands in for it.
    var portrait: String? = nil

    var albumCount: Int { Set(songs.map(OfflineAlbum.key(of:))).count }

    /// Each song under everyone credited on it, guests included, as the server lists them.
    static func group(_ songs: [Song], portraits: [String: String] = [:]) -> [OfflineArtist] {
        var order: [String] = []
        var map: [String: [Song]] = [:]
        for song in songs {
            let main = song.artistId ?? song.artist ?? "unknown"
            for key in [main] + ArtistRef.openable(song.artists).map(\.id).filter({ $0 != main }) {
                if map[key] == nil { order.append(key) }
                map[key, default: []].append(song)
            }
        }
        return order.map { key in
            let items = map[key]!
            return OfflineArtist(
                id: key,
                // The artist's own name, not the first song's whole credit ("A · B").
                name: items.lazy.compactMap { $0.artists?.first { $0.id == key }?.name }.first
                    ?? items.compactMap(\.artist).min { $0.count < $1.count }
                    ?? String(localized: "Unknown Artist"),
                coverArt: items.first?.coverArt,
                songs: items,
                portrait: portraits[key]
            )
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

#if os(iOS)
/// The songs imported onto this iPhone, as the albums and artists the server's lists
/// don't have, so they sit among the rest in Albums and Artists. Their pages are the
/// iPhone's own, those of the offline Library.
enum ImportedLibrary {
    static let albumPrefix = "local:album:"
    static let artistPrefix = "local:artist:"

    static func album(_ id: String) -> OfflineAlbum? {
        guard id.hasPrefix(albumPrefix) else { return nil }
        let key = String(id.dropFirst(albumPrefix.count))
        return OfflineAlbum.group(DownloadManager.shared.importedSongs).first { $0.id == key }
    }

    static func artist(_ id: String) -> OfflineArtist? {
        guard id.hasPrefix(artistPrefix) else { return nil }
        let key = String(id.dropFirst(artistPrefix.count))
        return OfflineArtist.group(DownloadManager.shared.importedSongs).first { $0.id == key }
    }

    /// The server's albums with the imported ones the server doesn't have, each where the
    /// sort puts it (name, artist, date added); at the end for sorts only the server knows.
    @MainActor static func albums(_ server: [Album], sortedBy sort: String) -> [Album] {
        let known = Set(server.map { "\($0.name)\u{1}\($0.artist ?? "")".lowercased() })
        var out = server
        for item in OfflineAlbum.group(DownloadManager.shared.importedSongs)
        where !known.contains("\(item.name)\u{1}\(item.artist)".lowercased()) {
            let album = Album(id: albumPrefix + item.id, name: item.name, artist: item.artist, artistId: nil,
                              coverArt: item.coverArt, songCount: item.songs.count,
                              duration: item.songs.compactMap(\.duration).reduce(0, +),
                              year: item.songs.first?.year, genre: item.songs.first?.genre,
                              starred: nil, created: item.songs.compactMap(\.created).max(), playCount: nil)
            let index: Int?
            switch sort {
            case "alphabeticalByName":
                index = out.firstIndex { $0.sortKey.localizedStandardCompare(album.name) == .orderedDescending }
            case "alphabeticalByArtist":
                let keys = LibraryIndex.shared.artistSortKeys
                index = out.firstIndex { $0.artistSortKey(keys).localizedStandardCompare(album.artist ?? "") == .orderedDescending }
            case "newest":
                index = out.firstIndex { ($0.created ?? "") < (album.created ?? "") }
            default:
                index = nil
            }
            out.insert(album, at: index ?? out.count)
        }
        return out
    }

    /// The imported artists the server doesn't list, by name.
    static func artists(besides server: [Artist]) -> [Artist] {
        let known = Set(server.map { $0.name.lowercased() })
        return OfflineArtist.group(DownloadManager.shared.importedSongs)
            .filter { !known.contains($0.name.lowercased()) }
            .map { Artist(id: artistPrefix + $0.id, name: $0.name, coverArt: $0.coverArt,
                          albumCount: $0.albumCount, starred: nil, artistImageUrl: nil, playCount: nil) }
    }
}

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
            case .radar, .radio, .folders, .wrapped: return false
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
                // The online tiles, counting what this iPhone holds.
                LibraryTileGrid(categories: categories, rows: 3,
                                open: { if let route = Self.route(for: $0) { navPath.append(route) } },
                                openAlbum: { _ in },
                                offlineCounts: offlineCounts)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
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

    private var offlineCounts: [LibraryCategory: Int] {
        let songs = library.songs
        return [.albums: library.albums.count, .songs: songs.count,
                .favourites: songs.filter { $0.starred != nil }.count,
                .artists: library.artists.count, .albumArtists: library.artists.count,
                .genres: library.genres.count,
                .downloaded: DownloadManager.shared.downloadedSongs.count]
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
        case .onThisIPhone: return .songs(.imported)
        case .recentlyPlayed: return .songs(.history)
        case .frequentlyPlayed: return .songs(.frequent)
        case .podcasts: return .podcasts
        case .stats: return .stats
        case .radar, .radio, .folders, .wrapped: return nil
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

/// On This iPhone: the songs imported from Files, to play, tick and delete. Every other
/// offline list is the online page (`SongsListView`).
struct OfflineSongsPage: View {
    private let list = OfflineSongList.imported
    @AppStorage("imported_sort") private var sort: SongSortOrder = .title
    @AppStorage("imported_sort_reversed") private var reversed = false
    @State private var library = OfflineLibrary.shared
    @State private var query = ""
    @State private var searchOpen = false
    @State private var importing = false
    /// On This iPhone: songs ticked to be deleted together.
    @State private var selecting = false
    @State private var selected: Set<String> = []
    @State private var confirmingDelete = false
    @Environment(AudioPlayer.self) private var player

    private var sorted: [Song] {
        // By title from the library; newest first is the order they were imported in, turned round.
        let songs: [Song] = switch sort {
        case .recentlyAdded: DownloadManager.shared.importedSongs.reversed()
        case .artist: library.songs(of: list).sorted {
            ($0.artist ?? "").localizedStandardCompare($1.artist ?? "") == .orderedAscending }
        case .album: library.songs(of: list).sorted {
            ($0.album ?? "").localizedStandardCompare($1.album ?? "") == .orderedAscending }
        default: library.songs(of: list)
        }
        return reversed ? songs.reversed() : songs
    }

    var body: some View {
        let songs = sorted
        List {
            if songs.isEmpty {
                ContentUnavailableView {
                    Label("No Songs Imported", systemImage: "iphone")
                } description: {
                    Text("Import songs from the Files app and play them on this iPhone.")
                } actions: {
                    Button("Import from Files") { importing = true }.buttonStyle(.borderedProminent)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 60)
                .clearRow()
            } else {
                // The online lists' head: name, count, Shuffle and Play.
                ListPageHeader(Text(verbatim: list.title), count: OfflineLibraryView.count(songs.count, "song")) {
                    CoverHeroKit.circle("shuffle", tint: .primary) {
                        player.playShuffled(songs, source: list.source)
                    }
                    CoverHeroKit.play(page: Color.themeBg) {
                        guard let first = songs.first else { return }
                        player.playSong(first, fromQueue: songs, startIndex: 0, source: list.source)
                    }
                } chips: {
                    ForEach([SongSortOrder.title, .artist, .album, .recentlyAdded], id: \.self) { order in
                        SortChip(label: Text(LocalizedStringKey(order.rawValue)), order: order,
                                 current: $sort, reversed: $reversed)
                    }
                }
                .listHeaderRow()
                ImportedSongRows(songs: songs, query: query, selecting: selecting, selected: $selected)
                if !query.isEmpty, FindInSongs.matches(songs, query).isEmpty {
                    FindInSongsEmpty(query: query)
                }
            }
            ListEndSpacer().clearRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        #if os(iOS)
        .tabRootCanvas()
        #else
        .background(Color.themeBg)
        #endif
        .scrollIndicators(.hidden)
        .toolbar {
            if songs.count >= FindInSongs.minimum {
                ToolbarItem(placement: .topBarTrailing) {
                    BarSearchField(text: $query, open: $searchOpen, prompt: "Search these songs")
                }
            }
            if !songs.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        selecting.toggle()
                        selected = []
                    } label: {
                        Label(selecting ? "Done" : "Select",
                              systemImage: selecting ? "checkmark.circle.fill" : "checkmark.circle")
                    }
                    .tint(.primary)
                }
                if !selecting {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { importing = true } label: {
                            Label("Import from Files", systemImage: "square.and.arrow.down")
                        }
                        .tint(.primary)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selecting {
                HStack(spacing: 12) {
                    Button(selected.count == songs.count ? "Deselect All" : "Select All") {
                        selected = selected.count == songs.count ? [] : Set(songs.map(\.id))
                    }
                    .buttonStyle(.bordered)
                    Button(role: .destructive) { confirmingDelete = true } label: {
                        Text("Delete (\(selected.count))").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(selected.isEmpty)
                }
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
        }
        .confirmationDialog("Delete \(selected.count) songs from this iPhone?", isPresented: $confirmingDelete,
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                selected.forEach { DownloadManager.shared.deleteSong($0) }
                selected = []
                selecting = false
                library.refresh()
            }
        } message: {
            Text("The files are removed from Aura. The originals in Files stay where they are.")
        }
        .musicFileImporter(isPresented: $importing)
        .listPageBar(Text(verbatim: list.title))
        .onAppear { library.refresh() }
    }
}

/// On This iPhone's rows: swipe to delete, or tick several in Select.
private struct ImportedSongRows: View {
    let songs: [Song]
    let query: String
    let selecting: Bool
    @Binding var selected: Set<String>
    @Environment(AudioPlayer.self) private var player

    var body: some View {
        ForEach(FindInSongs.matches(songs, query), id: \.index) { found in
            let index = found.index, song = found.song
            HStack(spacing: 12) {
                if selecting {
                    Image(systemName: selected.contains(song.id) ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(selected.contains(song.id) ? Color.appAccent : .secondary)
                }
                SongRowView(song: song, disableSwipeActions: true, scrollsTitle: true) {
                    if selecting {
                        if selected.contains(song.id) { selected.remove(song.id) } else { selected.insert(song.id) }
                    } else {
                        player.playSong(song, fromQueue: songs, startIndex: index, source: .songs)
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding, leading: 16,
                                      bottom: AppSettings.shared.listDensity.verticalPadding, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                if !selecting {
                    Button(role: .destructive) { DownloadManager.shared.deleteSong(song.id) } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
    }
}

/// Every album with songs here, in the online Albums grid.
struct OfflineAlbumsPage: View {
    /// Opened from Home's Recently Downloaded: that name, and that order alone.
    var recent = false
    @State private var library = OfflineLibrary.shared
    /// The online orders, told from the downloads' dates and this iPhone's own play log.
    @AppStorage("offline_albums_sort") private var chosen = "newest"
    @AppStorage("offline_albums_reversed") private var reversed = false
    @State private var position = RailPosition()
    private let orders: [(type: String, label: LocalizedStringKey)] = [
        ("alphabeticalByName", "Name"),
        ("alphabeticalByArtist", "Artist"),
        ("newest", "Recently Downloaded"),
        ("frequent", "Most Played"),
        ("recent", "Recently Played"),
    ]
    private let columns = [GridItem(.adaptive(minimum: 160 * Pad.scale), spacing: 16)]

    private var sort: String { recent ? "newest" : chosen }
    private var title: Text { recent ? Text("Recently Downloaded") : Text("Albums") }

    private var albums: [OfflineAlbum] {
        let albums: [OfflineAlbum]
        switch sort {
        case "newest": albums = library.recentAlbums
        case "alphabeticalByArtist":
            albums = library.albums.sorted { $0.artist.localizedCaseInsensitiveCompare($1.artist) == .orderedAscending }
        case "frequent":
            let plays = library.plays
            albums = library.albums.map { ($0, $0.songs.reduce(0) { $0 + (plays[$1.id]?.count ?? 0) }) }
                .sorted { $0.1 > $1.1 }.map(\.0)
        case "recent":
            let plays = library.plays
            albums = library.albums.map { ($0, $0.songs.compactMap { plays[$0.id]?.last }.max() ?? .distantPast) }
                .sorted { $0.1 > $1.1 }.map(\.0)
        default: albums = library.albums
        }
        return reversed && !recent ? albums.reversed() : albums
    }

    var body: some View {
        let albums = albums
        let marks = switch sort {
        case "alphabeticalByName": RailMarks(albums.map { AlphabetIndex.key(for: $0.name) })
        case "alphabeticalByArtist": RailMarks(albums.map { AlphabetIndex.key(for: $0.artist) })
        default: RailMarks()
        }
        return ScrollViewReader { proxy in grid(albums)
            .listRail(marks, position: position, hiddenRows: 4) { proxy.scrollTo(albums[$0].id, anchor: .top) }
        }
        .listPageBar(title)
        .onAppear { library.refresh() }
    }

    private func grid(_ albums: [OfflineAlbum]) -> some View {
        ScrollView {
            ListPageHeader(title, count: OfflineLibraryView.count(albums.count, "album")) {
            } chips: {
                ForEach(recent ? [] : orders, id: \.type) { order in
                    SortChip(label: Text(order.label), order: order.type, current: $chosen, reversed: $reversed)
                }
            }
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(Array(albums.enumerated()), id: \.element.id) { index, album in
                    OfflineAlbumCard(album: album)
                        .onAppear { position.appeared(index) }
                        .onDisappear { position.disappeared(index) }
                }
            }
            .padding()
            ListEndSpacer()
        }
        .scrollIndicators(.hidden)
        #if os(iOS)
        .tabRootCanvas()
        #else
        .background(Color.themeBg)
        #endif
    }
}

/// Every artist with songs here.
struct OfflineArtistsPage: View {
    @State private var library = OfflineLibrary.shared
    /// What the songs on the phone and its play log can tell.
    @AppStorage("offline_artists_order") private var sort = "Name"
    @AppStorage("offline_artists_reversed") private var reversed = false
    @State private var query = ""
    @State private var searchOpen = false
    @State private var position = RailPosition()

    private var artists: [OfflineArtist] {
        var artists = library.artists
        switch sort {
        case "Most Played":
            let plays = library.plays
            artists = artists.map { ($0, $0.songs.reduce(0) { $0 + (plays[$1.id]?.count ?? 0) }) }
                .sorted { $0.1 > $1.1 }.map(\.0)
        case "Album Count": artists = artists.map { ($0, $0.albumCount) }.sorted { $0.1 > $1.1 }.map(\.0)
        case "Song Count": artists.sort { $0.songs.count > $1.songs.count }
        default: break
        }
        let typed = SongQuery.fold(query)
        if !typed.isEmpty { artists = artists.filter { SongQuery.fold($0.name).contains(typed) } }
        return reversed ? artists.reversed() : artists
    }

    var body: some View {
        let artists = artists
        let marks = sort == "Name" ? RailMarks(artists.map { AlphabetIndex.key(for: $0.name) }) : RailMarks()
        return ScrollViewReader { proxy in list(artists)
            .listRail(marks, position: position) { proxy.scrollTo(artists[$0].id, anchor: .top) }
        }
        .toolbar {
            if library.artists.count >= FindInSongs.minimum {
                ToolbarItem(placement: .topBarTrailing) {
                    BarSearchField(text: $query, open: $searchOpen, prompt: "Search artists")
                }
            }
        }
        .listPageBar(Text("Artists"))
        .onAppear { library.refresh() }
    }

    private func list(_ artists: [OfflineArtist]) -> some View {
        List {
            ListPageHeader(Text("Artists"), count: String(localized: "\(artists.count) artists")) {
            } chips: {
                ForEach(["Name", "Most Played", "Album Count", "Song Count"], id: \.self) { order in
                    SortChip(label: Text(LocalizedStringKey(order)), order: order, current: $sort, reversed: $reversed)
                }
            }
            .listHeaderRow()
            ForEach(Array(artists.enumerated()), id: \.element.id) { index, artist in
                NavigationLink(value: OfflineRoute.artist(artist.id)) {
                    OfflineRow(title: artist.name,
                               detail: OfflineLibraryView.count(artist.albumCount, "album") + ", "
                                   + OfflineLibraryView.count(artist.songs.count, "song")) {
                        CoverArtImage(coverArt: artist.portrait ?? artist.coverArt, size: 44, cornerRadius: 22,
                                      fallbackCoverArt: artist.coverArt,
                                      placeholderName: artist.name, placeholderKind: .artist)
                    }
                }
                .offlineRowStyle()
                .navigationLinkIndicatorVisibility(.hidden)  // the letter rail runs over that edge
                .onAppear { position.appeared(index) }
                .onDisappear { position.disappeared(index) }
            }
            ListEndSpacer().clearRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        #if os(iOS)
        .tabRootCanvas()
        #else
        .background(Color.themeBg)
        #endif
        .scrollIndicators(.hidden)
    }
}

/// The genres of the songs here, as the online list shows them.
struct OfflineGenresPage: View {
    @State private var library = OfflineLibrary.shared

    @AppStorage("genres_sort") private var sort = "Song Count"
    @AppStorage("genres_reversed") private var reversed = false

    private var genres: [(name: String, songs: [Song])] {
        let genres = sort == "Name" ? library.genres : library.genres.sorted { $0.songs.count > $1.songs.count }
        return reversed ? genres.reversed() : genres
    }

    var body: some View {
        List {
            ListPageHeader(Text("Genres")) {
            } chips: {
                ForEach(["Song Count", "Name"], id: \.self) { order in
                    SortChip(label: Text(LocalizedStringKey(order)), order: order, current: $sort, reversed: $reversed)
                }
            }
            .listHeaderRow()
            ForEach(genres, id: \.name) { genre in
                NavigationLink(value: OfflineRoute.songs(.genre(genre.name))) {
                    HStack {
                        Text(genre.name)
                        Spacer()
                        Text(OfflineLibraryView.count(genre.songs.count, "song"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .scrollEnter()
                .listRowBackground(Color.clear)
            }
            ListEndSpacer().clearRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        #if os(iOS)
        .tabRootCanvas()
        #else
        .background(Color.themeBg)
        #endif
        .scrollIndicators(.hidden)
        .listPageBar(Text("Genres"))
        .onAppear { library.refresh() }
    }
}

/// A Made For You mix, reduced to its songs on this iPhone.
// MARK: - Shared pieces

/// Play Next and Add to Queue for a whole album or playlist, from the page's top bar.
struct QueueAllMenu: ViewModifier {
    let songs: [Song]
    let name: String
    /// Under a cover: on the dark disc the online cover pages use.
    var cover = false
    /// A playlist's order, kept between visits and shared with its online page.
    var sort: (order: Binding<SongSortOrder>, ascending: Binding<Bool>)? = nil
    /// The playlist this page shows, to pin it from here as online.
    var pinId: String? = nil
    @Environment(AudioPlayer.self) private var player

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if let pinId {
                        let pinned = AppSettings.shared.isPinned(pinId)
                        Button { AppSettings.shared.togglePin(playlistId: pinId) } label: {
                            Label(pinned ? "Unpin" : "Pin", systemImage: pinned ? "pin.slash" : "pin")
                        }
                    }
                    Button { player.playNext(songs, name: name) } label: {
                        Label("Play Next", systemImage: "text.insert")
                    }
                    Button { player.addToQueue(songs) } label: {
                        Label("Add to Queue", systemImage: "text.append")
                    }
                    if let sort, songs.count > 1 {
                        Menu {
                            SongSortMenu(songs: songs, order: sort.order, ascending: sort.ascending)
                        } label: {
                            Label("Sort By", systemImage: "arrow.up.arrow.down")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis").rotationEffect(.degrees(90))
                }
                .tint(.primary)
                .disabled(songs.isEmpty)
                .coverDisc(cover)
            }
            .coverGlass(cover)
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
                Marquee(key: title, alignment: .leading) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                }
                Marquee(key: detail, alignment: .leading) {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
        }
        .contentShape(Rectangle())
        .scrollEnter()
    }
}

extension View {
    func offlineRowStyle() -> some View {
        // On the whole row, so its arrow fades with it.
        scrollEnter()
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

/// The long press of an album, a playlist, a mix or an artist: play it, or slot its songs
/// into the queue.
struct OfflineMenu: View {
    let songs: [Song]
    let name: String
    let source: PlaybackSource
    @Environment(AudioPlayer.self) private var player

    var body: some View {
        Button {
            if let first = songs.first { player.playSong(first, fromQueue: songs, startIndex: 0, source: source) }
        } label: { Label("Play", systemImage: "play.fill") }
        Button { player.playShuffled(songs, source: source) } label: { Label("Shuffle", systemImage: "shuffle") }
        Divider()
        Button { player.playNext(songs, name: name) } label: { Label("Play Next", systemImage: "text.insert") }
        Button { player.addToQueue(songs) } label: { Label("Add to Queue", systemImage: "text.append") }
    }
}

/// An album as the grids draw it, opening its offline page.
struct OfflineAlbumCard: View {
    let album: OfflineAlbum
    var size: CGFloat = 160
    /// On an artist's page the year, as online: the artist is known there.
    var showsYear = false
    private var detail: String {
        showsYear ? album.songs.lazy.compactMap(\.year).first.map(String.init) ?? " " : album.artist.displayCredit
    }

    var body: some View {
        NavigationLink(value: OfflineRoute.album(album.id)) {
            VStack(alignment: .leading, spacing: 4) {
                CoverArtImage(coverArt: album.coverArt, size: size, cornerRadius: 10,
                              placeholderName: album.name, placeholderKind: .album)
                Marquee(key: album.name, alignment: .leading) {
                    Text(album.name)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                }
                Marquee(key: detail, alignment: .leading) {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: size)
        }
        .buttonStyle(.plain)
        .contextMenu {
            OfflineMenu(songs: album.songs, name: album.name, source: .album(id: album.id, name: album.name))
        }
        .scrollEnter()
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
        // An album's rows: each disc of a multi-disc release under its own heading.
        let multiDisc = showTrackNumber && Set(songs.compactMap(\.discNumber)).count > 1
        ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
            if multiDisc, let disc = song.discNumber, index == 0 || songs[index - 1].discNumber != disc {
                Text("Disc \(disc)")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .padding(.top, index == 0 ? 0 : 12)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            SongRowView(song: song, showArt: showArt, showArtist: !(showTrackNumber && songs.count == 1),
                        showTrackNumber: showTrackNumber, scrollsTitle: songs.count <= 300,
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

// MARK: - Offline Album Detail

struct OfflineAlbumDetailView: View {
    let album: OfflineAlbum

    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @State private var heroScroll = CoverHeroScroll()
    @State private var footTint: (key: String, color: UIColor)?
    @Environment(\.horizontalSizeClass) private var widthClass
    private var source: PlaybackSource { .album(id: album.id, name: album.name) }

    /// The album's artists, when each has a page here for its name to open.
    private var links: [ArtistRef]? {
        let refs = ArtistRef.openable(album.artists)
        let here = Set(album.songs.flatMap { [$0.artistId].compactMap { $0 } + ArtistRef.openable($0.artists).map(\.id) })
        return !refs.isEmpty && refs.allSatisfy { here.contains($0.id) } ? refs : nil
    }

    var body: some View {
        // The online album's opening, offline too: the same page whether or not the
        // server answers.
        List {
            CoverHero(page: pageColor, scroll: heroScroll) { side in
                CoverArtAsyncImage(coverArt: album.coverArt, size: side,
                                   placeholderName: album.name, placeholderKind: .album, cornerRadius: 0)
            } titles: {
                CoverHeroKit.name(album.name)
                TappableArtistText(
                    artistString: album.artist,
                    primaryArtistId: links?.first?.id ?? album.songs.first { $0.artist == album.artist }?.artistId,
                    font: .title3,
                    foregroundStyle: AnyShapeStyle(.white.opacity(0.92)),
                    tappableStyle: AnyShapeStyle(.white.opacity(0.92)),
                    scrolls: true,
                    scrollAlignment: widthClass == .regular ? .leading : .center,
                    credits: links
                )
                AlbumDetailView.facts(genre: nil, year: nil, songs: album.songs)
                    .padding(.top, 2)
            } buttons: {
                HStack(spacing: 16) {
                    CoverHeroKit.circle("shuffle") { player.playShuffled(album.songs, source: source) }
                    CoverHeroKit.play(page: pageColor) {
                        guard let first = album.songs.first else { return }
                        player.playSong(first, fromQueue: album.songs, startIndex: 0, source: source)
                    }
                    CoverHeroKit.circle("text.append") { player.addToQueue(album.songs) }
                        .accessibilityLabel(Text("Add to Queue"))
                }
                .disabled(album.songs.isEmpty)
            }
            .clearRow()
            rows
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .modifier(AlbumPageChrome(title: album.name,
                                  page: pageColor, scroll: heroScroll))
        .environment(\.appAccentColor, CoverHeroKit.highlight(on: footColor) ?? accentColor)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(QueueAllMenu(songs: album.songs, name: album.name, cover: true))
        .task(id: album.coverArt) {
            guard let key = album.coverArt, footColor == nil,
                  let color = await PageTint.foot(key, size: ArtworkCache.displayRequestSize(pointSize: PlatformScreen.width))
            else { return }
            withAnimation(.easeOut(duration: 0.3)) { footTint = (key, color) }
        }
    }

    @ViewBuilder private var rows: some View {
        OfflineSongRows(songs: album.songs, showArt: false, showTrackNumber: true, source: source)
        ListSummaryRow(text: ListSummaryRow.text(year: album.songs.first?.year, songs: album.songs))
        ListEndSpacer().clearRow()
    }

    private var footColor: UIColor? {
        guard let key = album.coverArt else { return nil }
        if let tint = footTint, tint.key == key { return tint.color }
        return PageTint.footNow(key)
    }

    private var pageColor: Color { footColor.map { Color(uiColor: $0) } ?? Color.themeBg }
}

// MARK: - Offline Playlist Detail

/// The locally-playable subset of a snapshotted playlist.
struct OfflinePlaylistDetailView: View {
    let snapshot: OfflinePlaylistSnapshot
    let allSongs: [Song]
    /// Taken out here: the edit waits for the server, and the saved copy drops them at once.
    @State private var removed: Set<String> = []
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @State private var heroScroll = CoverHeroScroll()
    @State private var footTint: (key: String, color: UIColor)?
    /// Saved from a mix or a radio: its photo, without the words of its cover.
    @State private var mixPhoto: MixCoverArt?
    private var mixArt: MixCoverArt? { mixPhoto ?? MixCoverArt.savedNow(snapshot.id, coverArt: snapshot.coverArt) }
    private var source: PlaybackSource { .playlist(id: snapshot.id, name: snapshot.name) }

    init(snapshot: OfflinePlaylistSnapshot, availableSongs: [Song]) {
        self.snapshot = snapshot
        self.allSongs = availableSongs
        // The online page's own keys: one order for the playlist, wherever it opens.
        _sortOrder = AppStorage(wrappedValue: .none, "playlistSort.\(snapshot.id)")
        _sortAscending = AppStorage(wrappedValue: true, "playlistSortAscending.\(snapshot.id)")
    }

    @AppStorage private var sortOrder: SongSortOrder
    @AppStorage private var sortAscending: Bool

    private var sortedSongs: [Song] {
        SongSortOrder.rows(allSongs.filter { !removed.contains($0.id) }, by: sortOrder, ascending: sortAscending).map(\.element)
    }

    private func remove(_ song: Song) {
        removed.insert(song.id)
        Task { _ = try? await PlaylistEditQueue.shared.remove([song.id], from: snapshot.id) }
    }

    var body: some View {
        let availableSongs = sortedSongs
        // The online playlist's opening, offline too.
        return List {
            CoverHero(page: pageColor, scroll: heroScroll) { side in
                if let art = mixArt {
                    FaceFilledPhoto(image: art.duotone ?? art.portrait.image, face: art.portrait.face, side: side)
                } else {
                    PlaylistCoverView(playlistId: snapshot.id, coverArt: snapshot.coverArt, size: side,
                                      cornerRadius: 0, placeholderName: snapshot.name, photoOnly: true)
                }
            } titles: {
                CoverHeroKit.name(snapshot.name)
                if let comment = snapshot.comment?.trimmingCharacters(in: .whitespacesAndNewlines), !comment.isEmpty {
                    Text(comment).font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(3)
                } else if let owner = snapshot.asPlaylist.owner ?? PlaylistOwners.owner(of: snapshot.id) {
                    Text(owner).font(.title3).foregroundStyle(.white.opacity(0.92)).lineLimit(1)
                }
            } buttons: {
                HStack(spacing: 16) {
                    CoverHeroKit.circle("shuffle") { player.playShuffled(availableSongs, source: source) }
                    CoverHeroKit.play(page: pageColor) {
                        guard let first = availableSongs.first else { return }
                        player.playSong(first, fromQueue: availableSongs, startIndex: 0, source: source)
                    }
                    // As online; Add to Queue is in the menu.
                    let pinned = AppSettings.shared.isPinned(snapshot.id)
                    CoverHeroKit.circle(pinned ? "pin.fill" : "pin") { AppSettings.shared.togglePin(playlistId: snapshot.id) }
                        .accessibilityLabel(pinned ? "Unpin" : "Pin")
                }
                .disabled(availableSongs.isEmpty)
            }
            .clearRow()
            rows(availableSongs)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .modifier(AlbumPageChrome(title: snapshot.name,
                                  page: pageColor, scroll: heroScroll))
        .environment(\.appAccentColor, CoverHeroKit.highlight(on: footColor) ?? accentColor)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(QueueAllMenu(songs: availableSongs, name: snapshot.name, cover: true, sort: ($sortOrder, $sortAscending),
                               pinId: snapshot.id))
        .task(id: snapshot.coverArt) {
            guard let key = snapshot.coverArt else { return }
            let art = await MixCoverArt.saved(snapshot.id, name: snapshot.name, coverArt: key, songs: allSongs)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { mixPhoto = art }
        }
        .task(id: snapshot.coverArt) {
            guard let key = snapshot.coverArt, footColor == nil,
                  let color = await PageTint.foot(key, size: ArtworkCache.displayRequestSize(pointSize: PlatformScreen.width))
            else { return }
            withAnimation(.easeOut(duration: 0.3)) { footTint = (key, color) }
        }
    }

    @ViewBuilder private func rows(_ availableSongs: [Song]) -> some View {
        OfflineSongRows(songs: availableSongs, source: source, onRemove: remove)
        ListSummaryRow(text: ListSummaryRow.text(songs: availableSongs))
        ListEndSpacer().clearRow()
    }

    private var footColor: UIColor? {
        guard let key = snapshot.coverArt else { return nil }
        if let mixArt { return PageTint.mixFoot(mixArt, key: "saved:\(snapshot.id):\(key)") }
        if let tint = footTint, tint.key == key { return tint.color }
        return PageTint.footNow(key)
    }

    private var pageColor: Color { footColor.map { Color(uiColor: $0) } ?? Color.themeBg }
}

// MARK: - Offline Artist Detail

struct OfflineArtistDetailView: View {
    let artist: OfflineArtist
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @AppStorage(ArtistSection.key) private var sectionOrder = ""
    @State private var heroScroll = ArtistHeroScroll()
    @State private var pageTint: UIColor?
    /// Their own photo when it is on this iPhone, else a song's cover.
    private let photo: String?
    /// Which of the albums are singles or EPs, told by the saved library: the songs here
    /// may only be a part of a release.
    private let shortPlays: Set<String>

    init(artist: OfflineArtist) {
        self.artist = artist
        let known = LibraryIndex.shared.artist(artist.id)
        shortPlays = Set((known?.albums ?? []).filter(\.isSingleOrEP).map(\.id))
        let portrait = known?.artist.coverArt
        photo = portrait.flatMap { ArtworkCache.shared.cachedImage(forCoverArt: $0, atLeast: 0) } != nil ? portrait : artist.coverArt
    }

    /// Newest first, as online.
    private var albums: [OfflineAlbum] {
        OfflineAlbum.group(artist.songs).sorted { ($0.songs.first?.year ?? 0) > ($1.songs.first?.year ?? 0) }
    }

    /// One of their songs is on: a guest's own id is not the song's.
    private var isCurrent: Bool { artist.songs.contains { $0.id == player.currentSong?.id } }

    /// Most played first, as online.
    private var topSongs: [Song] {
        artist.songs.enumerated()
            .sorted { a, b in
                let pa = a.element.playCount ?? 0, pb = b.element.playCount ?? 0
                return pa == pb ? a.offset < b.offset : pa > pb
            }
            .map(\.element)
    }

    var body: some View {
        List {
            // The online page's head: the portrait in the photo's colour, its name and a
            // round Play on it, Shuffle under it.
            ArtistHero(coverArt: photo, artistImageURL: nil, name: artist.name,
                       stretch: heroScroll.stretch, page: pageColor,
                       onPlay: topSongs.isEmpty ? nil : {
                           if isCurrent {
                               player.togglePlayPause()
                           } else {
                               player.playSong(topSongs[0], fromQueue: topSongs, startIndex: 0,
                                               source: .artist(id: artist.id, name: artist.name))
                           }
                       },
                       isPlaying: player.isPlaying && isCurrent,
                       onImage: readTint,
                       actions: AnyView(shufflePill))
            .frame(maxWidth: .infinity)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            ForEach(ArtistSection.shown(sectionOrder)) { section($0) }
            ListEndSpacer().clearRow()
        }
        .artistHeroPage($heroScroll, title: artist.name, page: pageColor, tinted: pageTint != nil)
        .environment(\.appAccentColor, CoverHeroKit.highlight(on: pageTint) ?? accentColor)
    }

    /// The online page's sections that can be made from what's on this iPhone, in its order.
    @ViewBuilder private func section(_ section: ArtistSection) -> some View {
        switch section {
        case .topSongs: topSongsList
        case .albums: shelf("Albums", albums.filter { !shortPlays.contains($0.id) })
        case .singles: shelf("Singles & EPs", albums.filter { shortPlays.contains($0.id) })
        case .concerts, .latestRelease, .about, .similar: EmptyView()
        }
    }

    @ViewBuilder private var topSongsList: some View {
        // "Top Songs ›", the whole list a tap away, as online.
        HStack(spacing: 4) {
            Text("Top Songs").font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.7)
            if topSongs.count > 5 {
                Image(systemName: "chevron.right").font(.headline).foregroundStyle(.secondary)
            }
        }
        .background {
            if topSongs.count > 5 {
                auraNavigationLink {
                    ArtistAllSongsView(artistName: artist.name, songs: topSongs)
                } label: { EmptyView() }
                .opacity(0)
            }
        }
        .scrollEnter()
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 22, leading: 16, bottom: 8, trailing: 16))
        ForEach(Array(topSongs.prefix(5).enumerated()), id: \.element.id) { index, song in
            SongRowView(song: song, showArtist: false, scrollsTitle: true) {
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
    }

    @ViewBuilder private func shelf(_ title: LocalizedStringKey, _ albums: [OfflineAlbum]) -> some View {
        if !albums.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 16)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(albums) { OfflineAlbumCard(album: $0, size: 150 * Pad.scale, showsYear: true) }
                    }
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.hidden)
            }
            // A List row holding links gets the list's disclosure arrow beside the covers.
            .navigationLinkIndicatorVisibility(.hidden)
            .padding(.top, 22)
            .scrollEnter()
            .clearRow()
        }
    }

    // MARK: Page colour, as online

    private var pageColor: Color { pageTint.map { Color(uiColor: $0) } ?? Color.themeBg }

    private func readTint(_ image: UIImage) {
        guard pageTint == nil else { return }
        Task {
            let color = await Task.detached(priority: .userInitiated) {
                FaceFraming.upright(image).map { PageTint.underWhite(PageTint.pageColor(in: $0)) }
            }.value
            guard let color else { return }
            withAnimation(.easeOut(duration: 0.35)) { pageTint = color }
        }
    }

    private var shufflePill: some View {
        Button {
            player.playShuffled(topSongs, source: .artist(id: artist.id, name: artist.name))
        } label: {
            Label("Shuffle", systemImage: "shuffle")
                .lineLimit(1).minimumScaleFactor(0.75)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(.white.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.borderless)
        .disabled(topSongs.isEmpty)
    }
}
#endif
