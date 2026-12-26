import SwiftUI

struct LibraryView: View {
    @Environment(ServerManager.self) private var serverManager
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @State private var appSettings = AppSettings.shared
    @State private var navPath = NavigationPath()
    /// The Wrapped being told over Library.
    @State private var storyPeriod: WrappedPeriod?
    @State private var scrollY: CGFloat = 0
    @State private var showCategoriesEditor = false
    @AppStorage(WrappedAvailability.libraryHiddenSeasonKey) private var hiddenWrappedSeason = ""
    @AppStorage(WrappedAvailability.openedSeasonKey) private var openedWrappedSeason = ""

    var body: some View {
        NavigationStack(path: $navPath) {
            List {
                TabTitleRow("library") {
                    Button {
                        showCategoriesEditor = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

                // The year's Wrapped, through its season, unless taken out (long press, or the
                // Library options).
                if let season = WrappedAvailability.season(), hiddenWrappedSeason != season.title {
                    Button {
                        openedWrappedSeason = season.title
                        storyPeriod = season
                    } label: {
                        WrappedLibraryRow(period: season)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Hide", systemImage: "eye.slash") { hiddenWrappedSeason = season.title }
                    }
                    // Before the row's own settings, as the rows below have it: after them,
                    // the clear background no longer reached the List, which painted it black.
                    .scrollEnter()
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 12, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }

                // A menu of destinations, so it reads as one card rather than a run of
                // full-bleed rows: inset and rounded, the shape iOS gives this exact
                // pattern everywhere else — Settings included, two screens away.
                //
                // Left alone a `List` paints each row with `systemBackground`, which is
                // pure black: a slab below the canvas rather than rows on it.
                ForEach(appSettings.enabledLibraryCategories) { category in
                    NavigationLink(value: category) {
                        // The icon carries the accent, the label stays white. Colouring
                        // both meant every row was accent-coloured, and a colour that
                        // applies to everything ranks nothing — it stops reading as
                        // emphasis and starts reading as the text colour.
                        Label {
                            Text(LocalizedStringKey(category.rawValue)).foregroundStyle(.primary)
                        } icon: {
                            Image(systemName: category.icon).foregroundStyle(accentColor)
                        }
                        // An iPad's rows read at the size of its larger covers and headers.
                        .font(BottomChrome.isPad ? .title2 : .body)
                        .padding(.vertical, BottomChrome.isPad ? 10 : 0)
                    }
                    .scrollEnter()
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .endsAboveBottomChrome()
            // Paints the page itself, with the glow at its top.
            .tabRootGlass(scrollY: $scrollY)
            .sheet(isPresented: $showCategoriesEditor) {
                NavigationStack { LibraryCategoriesEditor() }
            }
            .auraSettledNavigationDestination(for: LibraryCategory.self) { category in
                switch category {
                case .songs: SongsListView(title: "Songs", fetchType: .all)
                case .recentlyPlayed: SongsListView(title: "Recently Played", fetchType: .recentSongs)
                case .albums: AlbumsGridView()
                case .folders: folderBrowser()
                case .favourites: SongsListView(title: "Favorite Songs", fetchType: .starred)
                case .frequentlyPlayed: FrequentlyPlayedView()
                case .stats: WrappedView(statsMode: true)
                case .random: SongsListView(title: "Random", fetchType: .random)
                case .genres: GenresListView()
                case .artists: ArtistsFullListView()
                case .albumArtists: ArtistsFullListView(albumArtistsOnly: true)
                case .downloaded: DownloadManagerView()
                case .radar: MixDetailView(mix: RadarService.shared.current?.mix ?? Radar.emptyMix)
                case .radio: RadioStationsView()
                }
            }
            .auraSettledNavigationDestination(for: LibraryFolder.self) { folder in
                folderBrowser(folder)
            }
            .auraSettledNavigationDestination(for: Album.self) { album in
                AlbumDetailView(albumId: album.id)
            }
            .auraSettledNavigationDestination(for: WrappedPeriod.self) { WrappedView(initialPeriod: $0) }
            .wrappedStory($storyPeriod)
            .auraSettledNavigationDestination(for: Artist.self) { artist in
                ArtistDetailView(artistId: artist.id, artistName: artist.name, coverArt: artist.coverArt)
            }
            .auraSettledNavigationDestination(for: DeepLinkFavorites.self) { _ in
                SongsListView(title: "Favorite Songs", fetchType: .starred)
            }
            .opensLinks($navPath)
            .auraSettledNavigationDestination(for: DeepLinkRecentlyPlayed.self) { _ in
                RecentlyPlayedSongsView()
            }
            .auraSettledNavigationDestination(for: DeepLinkFrequentlyPlayed.self) { _ in
                SongsListView(title: "Frequently Played", fetchType: .frequentSongs)
            }
        }
        .onAppear {
            consumeAllPending()
            #if DEBUG
            if Shot.name == "downloads", navPath.isEmpty { navPath.append(LibraryCategory.downloaded) }
            #endif
        }
        .onChange(of: player.pendingFavoritesOpen) { _, _ in consumePendingFavorites() }
        .onChange(of: player.pendingRecentlyPlayedOpen) { _, _ in consumePendingRecentlyPlayed() }
        .onChange(of: player.pendingFrequentlyPlayedOpen) { _, _ in consumePendingFrequentlyPlayed() }
    }

    private struct FolderScope: Hashable {
        let serverId: UUID?
        let musicFolderIds: [Int]
    }

    private func folderBrowser(_ folder: LibraryFolder? = nil) -> some View {
        let server = serverManager.currentServer
        let scope = FolderScope(serverId: server?.id, musicFolderIds: appSettings.selectedMusicFolderIds)
        return LibraryFoldersView(
            folder: folder,
            server: server,
            selectedMusicFolderIds: scope.musicFolderIds,
            client: .shared,
            player: player,
            accentColor: accentColor
        )
        .id(scope)
        .onChange(of: scope) { _, _ in
            navPath = NavigationPath([LibraryCategory.folders])
        }
    }

    // MARK: - Pending deep-link consumption
    // Each flag is consumed at most once: handlers read the LIVE value and clear it
    // before pushing, so onAppear and onChange can never both push for one flag.

    private func consumeAllPending() {
        consumePendingFavorites()
        consumePendingRecentlyPlayed()
        consumePendingFrequentlyPlayed()
    }

    private func consumePendingFavorites() {
        guard player.pendingFavoritesOpen else { return }
        player.pendingFavoritesOpen = false
        navPath.append(DeepLinkFavorites())
    }

    private func consumePendingRecentlyPlayed() {
        guard player.pendingRecentlyPlayedOpen else { return }
        player.pendingRecentlyPlayedOpen = false
        navPath.append(DeepLinkRecentlyPlayed())
    }

    private func consumePendingFrequentlyPlayed() {
        guard player.pendingFrequentlyPlayedOpen else { return }
        player.pendingFrequentlyPlayedOpen = false
        navPath.append(DeepLinkFrequentlyPlayed())
    }
}

struct DeepLinkArtist: Hashable { let id: String }
struct DeepLinkAlbum: Hashable { let id: String }
struct DeepLinkFavorites: Hashable { let id = UUID() }
struct DeepLinkGenre: Hashable { let name: String }
struct DeepLinkRecentlyPlayed: Hashable { let id = UUID() }
struct DeepLinkFrequentlyPlayed: Hashable { let id = UUID() }

// MARK: - Library Categories Editor

struct LibraryCategoriesEditor: View {
    @Environment(\.appAccentColor) private var accentColor
    @State private var appSettings = AppSettings.shared

    var disabledCategories: [LibraryCategory] {
        LibraryCategory.allCases.filter { !appSettings.enabledLibraryCategories.contains($0) }
    }

    @AppStorage(WrappedAvailability.libraryHiddenSeasonKey) private var hiddenWrappedSeason = ""

    /// A switch per row, as in Settings: on rows sit in their order up top and move with a
    /// touch and hold, off rows wait below.
    private func row(_ category: LibraryCategory, on: Bool) -> some View {
        Toggle(isOn: Binding(get: { on }, set: { set(category, on: $0) })) {
            HStack(spacing: 14) {
                Image(systemName: category.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(on ? accentColor : Color.gray.opacity(0.45),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(LocalizedStringKey(category.rawValue))
                    .foregroundStyle(on ? .primary : .secondary)
            }
        }
        .tint(accentColor)
    }

    private func set(_ category: LibraryCategory, on: Bool) {
        withAnimation(.snappy) {
            if on {
                if !appSettings.enabledLibraryCategories.contains(category) {
                    appSettings.enabledLibraryCategories.append(category)
                }
            } else {
                appSettings.enabledLibraryCategories.removeAll { $0 == category }
            }
        }
        appSettings.save()
    }

    var body: some View {
        List {
            if let season = WrappedAvailability.season() {
                Section {
                    Toggle(isOn: Binding(get: { hiddenWrappedSeason != season.title },
                                         set: { hiddenWrappedSeason = $0 ? "" : season.title })) {
                        HStack(spacing: 14) {
                            Image(systemName: "gift.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(accentColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            Text("Your \(season.title) Wrapped")
                        }
                    }
                    .tint(accentColor)
                }
            }
            Section {
                ForEach(appSettings.enabledLibraryCategories) { row($0, on: true) }
                    .onMove { source, dest in
                        appSettings.enabledLibraryCategories.move(fromOffsets: source, toOffset: dest)
                        appSettings.save()
                    }
            } header: {
                Text("Enabled")
            } footer: {
                Text("Touch and hold a row to move it.")
            }
            if !disabledCategories.isEmpty {
                Section("Available") {
                    ForEach(disabledCategories) { row($0, on: false) }
                }
            }
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            ListEndSpacer()
        }
        .navigationTitle("library categories")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Albums Grid

struct AlbumsGridView: View {
    @Environment(ServerManager.self) private var serverManager
    @State private var albums: [Album] = []
    @State private var isLoading = true
    @State private var loadFailed = false
    @AppStorage("albums_sort") private var sortType = "alphabeticalByName"

    /// The server's own album list orders, so a sort is one request per page and covers
    /// the whole library, not just what's loaded.
    private let orders: [(type: String, label: LocalizedStringKey)] = [
        ("alphabeticalByName", "Name"),
        ("alphabeticalByArtist", "Artist"),
        ("newest", "Recently Added"),
        ("frequent", "Most Played"),
        ("recent", "Recently Played"),
        ("random", "Random"),
    ]

    let columns = [
        GridItem(.adaptive(minimum: 160 * Pad.scale), spacing: 16)
    ]

    /// By name or artist, the letters of the names the server sorts on: "The Wall" is under W.
    private var indexRows: [(id: String, key: String)] {
        switch sortType {
        case "alphabeticalByName": return albums.map { ($0.id, $0.sortKey) }
        // An artist's sort name comes from the index: without it, "The" artists would be
        // looked for under T.
        case "alphabeticalByArtist":
            guard let sortKeys = LibraryIndex.shared.artistSortKeys else { return [] }
            return albums.map { ($0.id, sortKeys[$0.artistId ?? ""] ?? $0.artist ?? "") }
        default: return []
        }
    }

    var body: some View {
        ScrollView {
            if isLoading {
                SkeletonAlbumGrid(count: 8)
                    .padding(.top, 16)
            } else if loadFailed && albums.isEmpty {
                LoadErrorView {
                    isLoading = true
                    loadFailed = false
                    Task { await loadAlbums() }
                }
                .padding(.top, 100)
            } else {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(albums) { album in
                        AlbumCardView(album: album)
                    }
                }
                .padding()
            }

            ListEndSpacer()
        }
        .scrollIndicators(.hidden)
        .alphabetIndex(indexRows)
        .navigationTitle("albums")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort By", selection: $sortType) {
                        ForEach(orders, id: \.type) { Text($0.label).tag($0.type) }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
            }
        }
        .task(id: sortType) { await loadAlbums() }
    }

    private func loadAlbums() async {
        guard let server = serverManager.currentServer else { return }
        // Drawn from the phone at once; the server's list below replaces it.
        if let local = LibraryIndex.shared.albums(sortedBy: sortType), !local.isEmpty {
            albums = local
            isLoading = false
        }
        do {
            // Page by 500, the most a server sends at once, so a large library isn't cut
            // off at its first 500 albums. Random is one page: more of it is just more random.
            var result: [Album] = []
            while true {
                let page = try await SubsonicClient.shared.getAlbumList2(
                    server: server, type: sortType, size: 500, offset: result.count
                )
                result += page
                if page.count < 500 || sortType == "random" { break }
            }
            await MainActor.run {
                albums = result
                isLoading = false
            }
        } catch {
            AppLogger.shared.log("❌ Albums load error: \(error.localizedDescription)")
            await MainActor.run {
                isLoading = false
                loadFailed = true
            }
        }
    }
}

// MARK: - Genres List

struct GenresListView: View {
    @Environment(ServerManager.self) private var serverManager
    @State private var genres: [GenreEntry] = []
    @State private var isLoading = true
    @State private var loadFailed = false

    var body: some View {
        Group {
            if isLoading {
                List {
                    ForEach(0..<12, id: \.self) { _ in
                        SkeletonGenreRow()
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Color.themeBg)
                .scrollIndicators(.hidden)
            } else if loadFailed && genres.isEmpty {
                LoadErrorView {
                    isLoading = true
                    loadFailed = false
                    Task { await loadGenres() }
                }
            } else {
                List(genres, id: \.value) { genre in
                    auraNavigationLink {
                        GenreSongsView(genre: genre)
                    } label: {
                        HStack {
                            Text(genre.value)
                            Spacer()
                            if let count = genre.songCount {
                                Text("\(count) songs").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .scrollEnter()
                    .listRowBackground(Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Color.themeBg)
                .scrollIndicators(.hidden)
                .endsAboveBottomChrome()
            }
        }
        .navigationTitle("Genres")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadGenres() }
    }

    private func loadGenres() async {
        guard let server = serverManager.currentServer else { return }
        if let local = LibraryIndex.shared.genres, !local.isEmpty {
            genres = local.sorted { ($0.songCount ?? 0) > ($1.songCount ?? 0) }
            isLoading = false
        }
        if let result = try? await SubsonicClient.shared.getGenres(server: server) {
            await MainActor.run {
                genres = result.sorted { ($0.songCount ?? 0) > ($1.songCount ?? 0) }
                isLoading = false
            }
        } else {
            await MainActor.run {
                isLoading = false
                loadFailed = true
            }
        }
    }
}

// MARK: - Radio Stations

/// The server's internet radio stations, as CarPlay lists them: a tap plays the station with
/// the others around it, to skip through, and the one playing is marked in the accent.
/// They're added in the server's own web page; the app only plays them.
struct RadioStationsView: View {
    @Environment(ServerManager.self) private var serverManager
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @State private var stations: [InternetRadioStation] = []
    @State private var isLoading = true
    @State private var loadFailed = false

    var body: some View {
        Group {
            if isLoading {
                List {
                    ForEach(0..<8, id: \.self) { _ in
                        SkeletonGenreRow()
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Color.themeBg)
                .scrollIndicators(.hidden)
            } else if loadFailed && stations.isEmpty {
                LoadErrorView {
                    isLoading = true
                    loadFailed = false
                    Task { await loadStations() }
                }
            } else if stations.isEmpty {
                ContentUnavailableView("No radio stations on your server",
                                       systemImage: "radio")
            } else {
                List(stations) { station in
                    let isCurrent = player.currentSong?.id == station.song.id
                    Button {
                        player.playStation(station, from: stations)
                    } label: {
                        // As a song row: the picture uploaded for the station on the server,
                        // or a cover drawn from its name when it has none.
                        HStack(spacing: 12) {
                            CoverArtImage(coverArt: station.stationArt, size: 50 * Pad.scale, cornerRadius: 6,
                                          placeholderName: station.name, placeholderKind: .station)
                            Text(station.name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(isCurrent ? accentColor : .primary)
                                .lineLimit(1)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Double tap to play")
                    .scrollEnter()
                    .listRowBackground(Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Color.themeBg)
                .scrollIndicators(.hidden)
                .endsAboveBottomChrome()
            }
        }
        .navigationTitle("Radio Stations")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadStations() }
    }

    private func loadStations() async {
        guard let server = serverManager.currentServer else { return }
        do {
            let result = try await SubsonicClient.shared.getInternetRadioStations(server: server)
            await MainActor.run {
                stations = result
                isLoading = false
            }
        } catch {
            AppLogger.shared.log("❌ Radio stations load error: \(error.localizedDescription)")
            await MainActor.run {
                isLoading = false
                loadFailed = true
            }
        }
    }
}

// MARK: - Genre Songs View

struct GenreSongsView: View {
    let genre: GenreEntry
    @Environment(ServerManager.self) private var serverManager
    @Environment(AudioPlayer.self) private var player
    @State private var songs: [Song] = []
    @State private var isLoading = true
    @State private var offset = 0
    @State private var hasMore = true
    private let pageSize = 50

    var body: some View {
        Group {
            if isLoading && songs.isEmpty {
                List {
                    SkeletonSongList(count: 12)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Color.themeBg)
                .scrollIndicators(.hidden)
            } else {
                List {
                    ForEach(songs) { song in
                        SongRowView(song: song) {
                            if let idx = songs.firstIndex(where: { $0.id == song.id }) {
                                player.playSong(song, fromQueue: songs, startIndex: idx, source: .genre(name: genre.value))
                            }
                        }
                        .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding,
                                                  leading: 16,
                                                  bottom: AppSettings.shared.listDensity.verticalPadding,
                                                  trailing: 16))
                        .onAppear {
                            if song.id == songs.last?.id && hasMore {
                                Task { await loadMore() }
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Color.themeBg)
                .scrollIndicators(.hidden)
                .endsAboveBottomChrome()
            }
        }
        .navigationTitle(genre.value)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    guard !songs.isEmpty else { return }
                    player.playSong(songs[0], fromQueue: songs, startIndex: 0, source: .genre(name: genre.value))
                } label: {
                    Image(systemName: "play.fill")
                }
                .disabled(songs.isEmpty)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    guard !songs.isEmpty else { return }
                    player.playShuffled(songs, source: .genre(name: genre.value))
                } label: {
                    Image(systemName: "shuffle")
                }
                .disabled(songs.isEmpty)
            }
        }
        .task { await loadSongs() }
    }

    private func loadSongs() async {
        guard let server = serverManager.currentServer else { return }
        // The whole genre is on the phone: no pages to fetch.
        if let local = LibraryIndex.shared.songs(genre: genre.value), !local.isEmpty {
            songs = local
            hasMore = false
            isLoading = false
            return
        }
        do {
            let result = try await SubsonicClient.shared.getSongsByGenre(server: server, genre: genre.value, count: pageSize, offset: 0)
            await MainActor.run {
                songs = result
                offset = result.count
                hasMore = result.count >= pageSize
                isLoading = false
            }
        } catch {
            await MainActor.run { isLoading = false }
        }
    }

    private func loadMore() async {
        guard let server = serverManager.currentServer, hasMore else { return }
        do {
            let result = try await SubsonicClient.shared.getSongsByGenre(server: server, genre: genre.value, count: pageSize, offset: offset)
            await MainActor.run {
                songs.append(contentsOf: result)
                offset += result.count
                hasMore = result.count >= pageSize
            }
        } catch {
            AppLogger.shared.log("Failed to load more genre songs: \(error.localizedDescription)")
        }
    }
}

// MARK: - Artists Full List

struct ArtistsFullListView: View {
    @Environment(ServerManager.self) private var serverManager
    @State private var artists: [Artist] = []
    @State private var allArtists: [Artist] = []
    @State private var isLoading = true
    @State private var loadFailed = false
    @State private var appSettings = AppSettings.shared
    @AppStorage("artists_sort") private var sortOrder: ArtistSortOrder = .name
    @State private var searchText = ""
    var albumArtistsOnly: Bool = false

    private var filteredArtists: [Artist] {
        let base = searchText.isEmpty ? allArtists : allArtists.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
        switch sortOrder {
        case .name:
            return base.sorted { $0.sortKey.localizedCompare($1.sortKey) == .orderedAscending }
        case .mostPlayed:
            return base.sorted { ($0.playCount ?? 0) > ($1.playCount ?? 0) }
        case .albumCount:
            return base.sorted { ($0.albumCount ?? 0) > ($1.albumCount ?? 0) }
        }
    }

    var body: some View {
        Group {
            if isLoading {
                List {
                    ForEach(0..<15, id: \.self) { _ in
                        SkeletonArtistRow()
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Color.themeBg)
                .scrollIndicators(.hidden)
            } else if loadFailed && allArtists.isEmpty {
                LoadErrorView {
                    isLoading = true
                    loadFailed = false
                    Task { await loadArtists() }
                }
            } else {
                let artists = filteredArtists
                List(artists) { artist in
                    NavigationLink(value: artist) {
                        HStack(spacing: 12) {
                            // As the artist page: the server's picture, else the artist's own
                            // image address. The cover id alone left many rows on a placeholder.
                            ArtistImageView(coverArt: artist.coverArt,
                                            artistImageURL: artist.artistImageUrl.flatMap(URL.init(string:)),
                                            size: 44 * Pad.scale)
                                .allowsHitTesting(false)  // the row opens the artist, not the picture
                            VStack(alignment: .leading, spacing: 2) {
                                Text(artist.name).font(.subheadline.weight(.medium))
                                HStack(spacing: 4) {
                                    if let count = artist.albumCount {
                                        Text("\(count) albums").font(.caption).foregroundStyle(.secondary)
                                    }
                                    if appSettings.showPlayCounts, let pc = artist.playCount, pc > 0 {
                                        Text("· \(pc) plays").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    .scrollEnter()
                    .listRowBackground(Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Color.themeBg)
                .scrollIndicators(.hidden)
                .endsAboveBottomChrome()
                .alphabetIndex(sortOrder == .name && searchText.isEmpty ? artists.map { ($0.id, $0.sortKey) } : [])
                .searchable(text: $searchText, prompt: "Search artists")
            }
        }
        .navigationTitle(albumArtistsOnly ? "Album Artists" : "Artists")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(ArtistSortOrder.allCases, id: \.self) { order in
                        Button {
                            sortOrder = order
                        } label: {
                            Label(LocalizedStringKey(order.rawValue), systemImage: sortOrder == order ? "checkmark" : order.icon)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
            }
        }
        .task { await loadArtists() }
    }

    private func loadArtists() async {
        guard let server = serverManager.currentServer else { return }
        if allArtists.isEmpty, let local = LibraryIndex.shared.artists, !local.isEmpty {
            allArtists = albumArtistsOnly ? local.filter { ($0.albumCount ?? 0) > 0 } : local
            isLoading = false
        }
        if let result = try? await SubsonicClient.shared.getArtists(server: server) {
            await MainActor.run {
                var fetched = result
                if albumArtistsOnly {
                    fetched = fetched.filter { ($0.albumCount ?? 0) > 0 }
                }
                allArtists = fetched
                isLoading = false
            }
        } else {
            await MainActor.run {
                isLoading = false
                loadFailed = true
            }
        }
    }
}

extension EnvironmentValues {
    /// Whether this view's tab is the one on screen.
    @Entry var isSelectedTab = true
}

/// Artist, album and genre links (Now Playing, Wrapped, context menus) open in the tab on
/// screen, on top of where the user was, so back returns there.
struct OpensLinks: ViewModifier {
    @Binding var path: NavigationPath
    /// Offline, the links open the pages of what this iPhone holds.
    var offline = false
    @Environment(AudioPlayer.self) private var player
    @Environment(\.isSelectedTab) private var selected

    func body(content: Content) -> some View {
        content
            .auraSettledNavigationDestination(for: DeepLinkArtist.self) { ArtistDetailView(artistId: $0.id) }
            .auraSettledNavigationDestination(for: DeepLinkAlbum.self) { AlbumDetailView(albumId: $0.id) }
            .auraSettledNavigationDestination(for: DeepLinkGenre.self) {
                GenreSongsView(genre: GenreEntry(songCount: nil, albumCount: nil, value: $0.name))
            }
            .onAppear(perform: consume)
            .onChange(of: selected) { consume() }
            .onChange(of: player.pendingArtistId) { consume() }
            .onChange(of: player.pendingAlbumId) { consume() }
            .onChange(of: player.pendingGenreName) { consume() }
    }

    private func consume() {
        guard selected else { return }
        if let id = player.pendingArtistId {
            player.pendingArtistId = nil
            if offline { path.append(OfflineRoute.artist(id)) } else { path.append(DeepLinkArtist(id: id)) }
        }
        if let id = player.pendingAlbumId {
            player.pendingAlbumId = nil
            if offline { path.append(OfflineRoute.album(id)) } else { path.append(DeepLinkAlbum(id: id)) }
        }
        if let name = player.pendingGenreName {
            player.pendingGenreName = nil
            if offline { path.append(OfflineRoute.songs(.genre(name))) } else { path.append(DeepLinkGenre(name: name)) }
        }
    }
}

extension View {
    func opensLinks(_ path: Binding<NavigationPath>, offline: Bool = false) -> some View {
        modifier(OpensLinks(path: path, offline: offline))
    }
}

/// The year's Wrapped at the top of Library, in the colours of its share card — the accent
/// running into black — with a light passing over it now and then.
private struct WrappedLibraryRow: View {
    let period: WrappedPeriod
    @Environment(\.appAccentColor) private var accentColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "gift.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 2) {
                Text("Your \(period.title) Wrapped")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text("Your top songs, artists & genres")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.subheadline.bold())
                .foregroundStyle(.white.opacity(0.7))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background {
            LinearGradient(colors: [accentColor, accentColor.mix(with: .black, by: 0.6), Color(white: 0.05)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay { if !reduceMotion { sheen } }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// A band of light crossing the card every few seconds.
    private var sheen: some View {
        GeometryReader { geo in
            LinearGradient(colors: [.clear, .white.opacity(0.18), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: geo.size.width * 0.35)
                .rotationEffect(.degrees(18))
                .keyframeAnimator(initialValue: -0.5, repeating: true) { band, x in
                    band.offset(x: x * geo.size.width)
                } keyframes: { _ in
                    LinearKeyframe(-0.5, duration: 2.6)
                    CubicKeyframe(1.2, duration: 1.1)
                }
        }
        .allowsHitTesting(false)
    }
}

/// Frequently Played as albums by default, so one album heard through is one cover rather
/// than a screen of its songs (issue 46); the songs stay a tap away in the toolbar.
private struct FrequentlyPlayedView: View {
    @AppStorage("aura_frequent_as_albums") private var asAlbums = true

    var body: some View {
        Group {
            if asAlbums {
                AlbumsFullListView(title: "Frequently Played", listType: "frequent")
            } else {
                SongsListView(title: "Frequently Played", fetchType: .frequentSongs)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { asAlbums.toggle() } label: {
                    Image(systemName: asAlbums ? "music.note.list" : "square.grid.2x2")
                }
                .accessibilityLabel(Text(LocalizedStringKey(asAlbums ? "Songs" : "Albums")))
            }
        }
    }
}
