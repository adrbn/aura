import SwiftUI

struct LibraryView: View {
    @Environment(ServerManager.self) private var serverManager
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @State private var appSettings = AppSettings.shared
    @State private var navPath = NavigationPath()
    /// The Wrapped being told over Library.
    @State private var storyPeriod: WrappedPeriod?
    /// Redraws the page when the developer off-season preview is switched.
    @AppStorage(WrappedAvailability.offSeasonPreviewKey) private var offSeasonPreview = false
    @State private var scrollY: CGFloat = 0
    @State private var showCategoriesEditor = false
    @AppStorage(WrappedAvailability.libraryHiddenSeasonKey) private var hiddenWrappedSeason = ""
    @AppStorage(WrappedAvailability.openedSeasonKey) private var openedWrappedSeason = ""

    var body: some View {
        NavigationStack(path: $navPath) {
            List {
                TabTitleRow("library") {
                    HStack(spacing: 22) {
                        LibrarySwitchMenu()
                        Button {
                            showCategoriesEditor = true
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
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

                // A tile per category, in the order chosen in the editor: its own covers or
                // faces in the corner, its name and count bottom-left, the same in every tile.
                // The Wrapped tile stands down while the season's banner is up above it.
                let season = WrappedAvailability.season()
                let bannerShown = season != nil && hiddenWrappedSeason != season?.title
                LibraryTileGrid(categories: appSettings.enabledLibraryCategories.filter { !(bannerShown && $0 == .wrapped) },
                                // Without the banner, a third row takes its room: closer to the thumb.
                                rows: bannerShown ? 2 : 3,
                                open: { category in
                                    if category == .wrapped { storyPeriod = WrappedAvailability.defaultYear } else { navPath.append(category) }
                                },
                                openAlbum: { navPath.append($0) })
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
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
                case .recentlyPlayed: HistoryView()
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
                case .onThisIPhone:
                    #if os(iOS)
                    OfflineSongsPage()
                    #else
                    EmptyView()
                    #endif
                case .radar: MixDetailView(mix: RadarService.shared.current?.mix ?? Radar.emptyMix)
                case .radio: RadioStationsView()
                case .podcasts: PodcastsView()
                case .wrapped: EmptyView()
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
                HistoryView()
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
        .onChange(of: player.pendingLibraryPage) { _, _ in consumePendingLibraryPage() }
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
        consumePendingLibraryPage()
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

    /// A Library page asked for from Now Playing. Songs keeps its sort, so it opens on the
    /// order the song was played from.
    private func consumePendingLibraryPage() {
        guard let page = player.pendingLibraryPage else { return }
        player.pendingLibraryPage = nil
        navPath.append(page)
    }
}

struct DeepLinkArtist: Hashable { let id: String }
struct DeepLinkAlbum: Hashable { let id: String }
/// Not the release itself: Search already opens a bare `RadarRelease` on its own path.
struct DeepLinkRelease: Hashable { let release: RadarRelease }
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
                    .foregroundStyle(on ? accentColor.onFill : .white)
                    .frame(width: 30, height: 30)
                    .background(on ? accentColor : Color.gray.opacity(0.45),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(LocalizedStringKey(category.title))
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
                                .foregroundStyle(accentColor.onFill)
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
        .navigationTitle("Library Categories")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Albums Grid

struct AlbumsGridView: View {
    @Environment(ServerManager.self) private var serverManager
    @State private var albums: [Album] = []
    @State private var isLoading = true
    @State private var loadFailed = false
    // What arrived last first, as Apple Music opens its albums; a pick sticks.
    @AppStorage("albums_sort") private var sortType = "newest"
    @AppStorage("albums_reversed") private var reversed = false
    @State private var marks = RailMarks()
    @State private var position = RailPosition()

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

    /// On the iPhone, cards as wide as their column, so the gaps beside and between them
    /// match: a 160-point card in a 177-point column left 25 points at the edges, 33 between.
    static var phoneGrid: (columns: [GridItem], card: CGFloat)? {
        guard !BottomChrome.isPad else { return nil }
        let gap: CGFloat = 16, width = PlatformScreen.contentWidth - 2 * gap
        let count = max(2, Int((width + gap) / (160 + gap)))
        let card = floor((width - CGFloat(count - 1) * gap) / CGFloat(count))
        return (Array(repeating: GridItem(.fixed(card), spacing: gap), count: count), card)
    }

    var body: some View {
        ScrollViewReader { proxy in
            grid.listRail(marks, position: position, hiddenRows: 4) { proxy.scrollTo(albums[$0].id, anchor: .top) }
        }
        .listPageBar(Text("Albums"))
        .task(id: "\(sortType)\(reversed)") { await loadAlbums() }
    }

    private var grid: some View {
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
                ListPageHeader(Text("Albums"),
                               count: albums.isEmpty || sortType == "random" ? nil : String(localized: "\(albums.count) albums")) {
                } chips: {
                    ForEach(orders, id: \.type) { order in
                        SortChip(label: Text(order.label), order: order.type, current: $sortType, reversed: $reversed)
                    }
                }
                LazyVGrid(columns: Self.phoneGrid?.columns ?? columns, spacing: 16) {
                    ForEach(Array(albums.enumerated()), id: \.element.id) { index, album in
                        AlbumCardView(album: album, size: Self.phoneGrid?.card ?? 160)
                            .onDisappear { position.disappeared(index) }
                            .onAppear {
                                position.appeared(index)
                                // The covers of the next rows load before they scroll in.
                                if index % 12 == 0 {
                                    let ahead = albums.dropFirst(index + 1).prefix(24).compactMap(\.coverArt)
                                    ArtworkCache.shared.prefetch(coverArtIds: ahead, pointSize: Self.phoneGrid?.card ?? 160)
                                }
                            }
                    }
                }
                .padding()
            }

            ListEndSpacer()
        }
        .scrollIndicators(.hidden)
        #if os(iOS)
        .tabRootCanvas()
        #else
        .background(Color.themeBg)
        #endif
        .followsFetchCard()
    }

    /// The songs imported onto this iPhone are albums too, among the server's.
    private static func withImported(_ albums: [Album], _ sort: String) -> [Album] {
        #if os(iOS)
        ImportedLibrary.albums(albums, sortedBy: sort)
        #else
        albums
        #endif
    }

    /// The albums as the chips ask, with the rail's marks: letters, or the months they came in.
    private func show(_ list: [Album]) {
        let list = Self.withImported(list, sortType)
        albums = reversed ? list.reversed() : list
        marks = switch sortType {
        case "alphabeticalByName": RailMarks(albums.map { AlphabetIndex.key(for: $0.sortKey) })
        case "alphabeticalByArtist":
            RailMarks(albums.map { [keys = LibraryIndex.shared.artistSortKeys] in AlphabetIndex.key(for: $0.artistSortKey(keys)) })
        case "newest": RailMarks(RailMarks.dates(albums.map(\.created)))
        default: RailMarks()
        }
        isLoading = false
    }

    private func loadAlbums() async {
        guard let server = serverManager.currentServer else { return }
        // Drawn from the phone at once; the server's list below replaces it.
        if let all = LibraryIndex.shared.allAlbums, !all.isEmpty {
            let type = sortType, keys = LibraryIndex.shared.artistSortKeys
            let local = await Task.detached(priority: .userInitiated) { LibraryIndex.sorted(all, by: type, artists: keys) }.value
            guard type == sortType else { return }
            show(local)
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
            // A to Z in the phone's own order: the server's files "The" elsewhere, which moved
            // the list once it answered and broke the rail's letters.
            show(sortType.hasPrefix("alphabetical") ? LibraryIndex.sorted(result, by: sortType, artists: LibraryIndex.shared.artistSortKeys) : result)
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
    @AppStorage("genres_sort") private var sort = "Song Count"
    @AppStorage("genres_reversed") private var reversed = false

    /// As they came, the most songs first, or A to Z.
    private var shown: [GenreEntry] {
        let shown = sort == "Name"
            ? genres.sorted { $0.value.localizedCaseInsensitiveCompare($1.value) == .orderedAscending } : genres
        return reversed ? shown.reversed() : shown
    }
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
                #if os(iOS)
        .tabRootCanvas()
        #else
        .background(Color.themeBg)
        #endif
                .scrollIndicators(.hidden)
            } else if loadFailed && genres.isEmpty {
                LoadErrorView {
                    isLoading = true
                    loadFailed = false
                    Task { await loadGenres() }
                }
            } else {
                List {
                  ListPageHeader(Text("Genres")) {
                  } chips: {
                      ForEach(["Song Count", "Name"], id: \.self) { order in
                          SortChip(label: Text(LocalizedStringKey(order)), order: order, current: $sort, reversed: $reversed)
                      }
                  }
                  .listHeaderRow()
                  ForEach(shown, id: \.value) { genre in
                    // By value: built with its row, the page looked its songs up in the whole
                    // library, once per genre on every scroll and sort.
                    NavigationLink(value: DeepLinkGenre(name: genre.value)) {
                        HStack {
                            Text(genre.value)
                            Spacer()
                            if let count = genre.songCount {
                                Text("\(count) songs").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .contextMenu { LibraryRowMenu.genre(genre.value) }
                    .scrollEnter()
                    .listRowBackground(Color.clear)
                  }
                  ListEndSpacer()
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                #if os(iOS)
        .tabRootCanvas()
        #else
        .background(Color.themeBg)
        #endif
                .scrollIndicators(.hidden)
                .followsFetchCard()
            }
        }
        .listPageBar(Text("Genres"))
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
                #if os(iOS)
        .tabRootCanvas()
        #else
        .background(Color.themeBg)
        #endif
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
                List {
                  ListPageHeader(Text("Radio Stations")).listHeaderRow()
                  ForEach(stations) { station in
                    let isCurrent = player.currentSong?.id == station.song.id
                    Button {
                        player.playStation(station, from: stations)
                    } label: {
                        // As a song row: the picture uploaded for the station on the server,
                        // or a cover drawn from its name when it has none.
                        HStack(spacing: 12) {
                            CoverArtImage(coverArt: station.stationArt, size: 50 * Pad.scale, cornerRadius: 6,
                                          placeholderName: station.name, placeholderKind: .station)
                                .overlay { PlayingCover(id: station.song.id) }
                            Marquee(key: station.name, alignment: .leading) {
                                Text(station.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(isCurrent ? accentColor.playing : .primary)
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Double tap to play")
                    .scrollEnter()
                    .listRowBackground(Color.clear)
                  }
                  ListEndSpacer()
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                #if os(iOS)
        .tabRootCanvas()
        #else
        .background(Color.themeBg)
        #endif
                .scrollIndicators(.hidden)
                .followsFetchCard()
            }
        }
        .listPageBar(Text("Radio Stations"))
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

// MARK: - Artists Full List

struct ArtistsFullListView: View {
    @Environment(ServerManager.self) private var serverManager
    @State private var artists: [Artist] = []
    @State private var allArtists: [Artist] = []
    @State private var isLoading = true
    @State private var loadFailed = false
    @State private var appSettings = AppSettings.shared
    @AppStorage("artists_sort") private var sortOrder: ArtistSortOrder = .name
    @AppStorage("artists_reversed") private var reversed = false
    @State private var marks = RailMarks()
    @State private var position = RailPosition()
    @State private var searchText = ""
    @State private var searchOpen = false
    /// Plays per artist, summed from their albums: the server's artist list carries no
    /// play count, so Most Played sorted every artist as zero and kept the A–Z order.
    @State private var plays: [String: Int] = [:]
    var albumArtistsOnly: Bool = false

    /// The rows as shown, sorted once per change rather than on every redraw: ten thousand
    /// names compared by locale, on each frame and on each row that scrolled in, made the
    /// list stutter.
    @State private var filteredArtists: [Artist] = []
    /// Where each row sits in `filteredArtists`, for the photo prefetch.
    @State private var rowIndex: [String: Int] = [:]

    @State private var resortTask: Task<Void, Never>?

    /// Sorted away from the screen, on names folded once: twelve thousand artists compared
    /// by locale on the main thread held each tap on a sort chip for a moment.
    private func resort() {
        #if os(iOS)
        // The artists only this iPhone has, from imported songs, among the server's.
        let all = allArtists + ImportedLibrary.artists(besides: allArtists)
        #else
        let all = allArtists
        #endif
        let (query, order, plays, reversed) = (searchText, sortOrder, plays, reversed)
        resortTask?.cancel()
        resortTask = Task {
            let sorted = await Task.detached(priority: .userInitiated) {
                let sorted = Self.arrange(all, query: query, order: order, plays: plays)
                return reversed ? sorted.reversed() : sorted
            }.value
            guard !Task.isCancelled else { return }
            filteredArtists = sorted
            marks = order == .name ? RailMarks(sorted.map { AlphabetIndex.key(for: $0.sortKey) }) : RailMarks()
            rowIndex = Dictionary(sorted.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        }
    }

    private nonisolated static func arrange(_ all: [Artist], query: String, order: ArtistSortOrder,
                                            plays: [String: Int]) -> [Artist] {
        let q = SongQuery.fold(query)
        let keyed = all.map { (key: SongQuery.fold($0.sortKey), artist: $0) }
            .filter { q.isEmpty || $0.key.contains(q) || SongQuery.fold($0.artist.name).contains(q) }
        let byName: ((key: String, artist: Artist), (key: String, artist: Artist)) -> Bool = { $0.key < $1.key }
        switch order {
        case .name:
            return keyed.sorted(by: byName).map(\.artist)
        case .mostPlayed:
            return keyed.sorted {
                let (a, b) = (plays[$0.artist.id] ?? 0, plays[$1.artist.id] ?? 0)
                return a != b ? a > b : byName($0, $1)
            }.map(\.artist)
        case .albumCount:
            return keyed.sorted {
                let (a, b) = ($0.artist.albumCount ?? 0, $1.artist.albumCount ?? 0)
                return a != b ? a > b : byName($0, $1)
            }.map(\.artist)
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
                #if os(iOS)
        .tabRootCanvas()
        #else
        .background(Color.themeBg)
        #endif
                .scrollIndicators(.hidden)
            } else if loadFailed && allArtists.isEmpty {
                LoadErrorView {
                    isLoading = true
                    loadFailed = false
                    Task { await loadArtists() }
                }
            } else {
                ScrollViewReader { proxy in
                List {
                  ListPageHeader(Text(pageTitle),
                                 count: allArtists.isEmpty ? nil : String(localized: "\(allArtists.count) artists")) {
                  } chips: {
                      ForEach(ArtistSortOrder.allCases, id: \.self) { order in
                          SortChip(label: Text(LocalizedStringKey(order.rawValue)), order: order,
                                   current: $sortOrder, reversed: $reversed)
                      }
                  }
                  .listHeaderRow()
                  ForEach(filteredArtists) { artist in
                    NavigationLink(value: artist) {
                        HStack(spacing: 12) {
                            // As the artist page: the server's picture, else the artist's own
                            // image address. The cover id alone left many rows on a placeholder.
                            ArtistImageView(coverArt: artist.coverArt,
                                            artistImageURL: artist.artistImageUrl.flatMap(URL.init(string:)),
                                            size: 44 * Pad.scale)
                                .allowsHitTesting(false)  // the row opens the artist, not the picture
                                .onAppear {
                                    // The next rows' photos load before they scroll in.
                                    guard let i = rowIndex[artist.id], i % 10 == 0 else { return }
                                    let ahead = filteredArtists.dropFirst(i + 1).prefix(30).compactMap(\.coverArt)
                                    ArtworkCache.shared.prefetch(coverArtIds: ahead, pointSize: 44 * Pad.scale)
                                }
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text(artist.name).font(.subheadline.weight(.medium))
                                    if artist.isImported { ImportedMark() }
                                }
                                let pc = appSettings.showPlayCounts ? (plays[artist.id] ?? artist.playCount).flatMap { $0 > 0 ? $0 : nil } : nil
                                let line = [artist.albumCount.map { String(localized: "\($0) albums") },
                                            pc.map { String(localized: "\($0) plays") }].compactMap { $0 }
                                if !line.isEmpty {
                                    Text(line.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .navigationLinkIndicatorVisibility(.hidden)  // the letter rail runs over that edge
                    .onAppear { rowIndex[artist.id].map(position.appeared) }
                    .onDisappear { rowIndex[artist.id].map(position.disappeared) }
                    .contextMenu { LibraryRowMenu.artist(artist) }
                    .scrollEnter()
                    .listRowBackground(Color.clear)
                  }
                  ListEndSpacer()
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                #if os(iOS)
        .tabRootCanvas()
        #else
        .background(Color.themeBg)
        #endif
                .scrollIndicators(.hidden)
                .followsFetchCard()
                .listRail(marks, position: position) { proxy.scrollTo(filteredArtists[$0].id, anchor: .top) }
                }
            }
        }
        .listPageBar(Text(pageTitle))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                BarSearchField(text: $searchText, open: $searchOpen, prompt: "Search artists")
            }
        }
        .task { await loadArtists() }
        .task(id: sortOrder) {
            if sortOrder == .mostPlayed && plays.isEmpty { await loadPlays() }
            resort()
        }
        .onChange(of: reversed) { resort() }
        .onChange(of: allArtists) { resort() }
        .onChange(of: searchText) { resort() }
        .onChange(of: plays) { resort() }
    }

    private var pageTitle: LocalizedStringKey { albumArtistsOnly ? "Album Artists" : "Artists" }

    /// Last time's plays, so Most Played opens in its order instead of A to Z first.
    private static let playsKey = "artists_plays_v1"

    /// The most played albums, a thousand at most, their plays added up by artist.
    private func loadPlays() async {
        guard let server = serverManager.currentServer else { return }
        let key = "\(Self.playsKey)_\(server.id.uuidString)"
        restoreKeptPlays()
        var totals: [String: Int] = [:]
        for offset in stride(from: 0, to: 1000, by: 500) {
            guard let page = try? await SubsonicClient.shared.getAlbumList2(server: server, type: "frequent",
                                                                             size: 500, offset: offset) else { break }
            for album in page { if let id = album.artistId { totals[id, default: 0] += album.playCount ?? 0 } }
            if page.count < 500 { break }
        }
        guard !totals.isEmpty, totals != plays else { return }
        UserDefaults.standard.set(totals, forKey: key)
        // Fresh plays reorder the list under the finger: they wait for the next visit,
        // unless there was no order to keep.
        if plays.isEmpty { plays = totals }
    }

    /// Last visit's plays, before the first rows are drawn, so Most Played opens in its order.
    private func restoreKeptPlays() {
        guard plays.isEmpty, let server = serverManager.currentServer,
              let kept = UserDefaults.standard.dictionary(forKey: "\(Self.playsKey)_\(server.id.uuidString)") as? [String: Int]
        else { return }
        plays = kept
    }

    private func loadArtists() async {
        guard let server = serverManager.currentServer else { return }
        if sortOrder == .mostPlayed { restoreKeptPlays() }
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
                // The same artists as the phone's copy: kept as they are, so nothing on
                // screen moves or reloads. A new or removed artist brings the server's list in.
                if Set(fetched.map(\.id)) != Set(allArtists.map(\.id)) { allArtists = fetched }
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
            .auraSettledNavigationDestination(for: DeepLinkRelease.self) { RadarReleaseView(release: $0.release) }
            .auraSettledNavigationDestination(for: DeepLinkGenre.self) {
                SongsListView(Text(verbatim: $0.name), fetchType: .genre($0.name))
            }
            .onAppear(perform: consume)
            .onChange(of: selected) { consume() }
            .onChange(of: player.pendingArtistId) { consume() }
            .onChange(of: player.pendingAlbumId) { consume() }
            .onChange(of: player.pendingRelease) { consume() }
            .onChange(of: player.pendingGenreName) { consume() }
    }

    private func consume() {
        guard selected else { return }
        if let id = player.pendingArtistId {
            player.pendingArtistId = nil
            if offline { push(OfflineRoute.artist(id)) } else { push(DeepLinkArtist(id: id)) }
        }
        if let id = player.pendingAlbumId {
            player.pendingAlbumId = nil
            if offline { push(OfflineRoute.album(id)) } else { push(DeepLinkAlbum(id: id)) }
        }
        if let release = player.pendingRelease {
            player.pendingRelease = nil
            // A preview's page needs the network: offline it isn't opened.
            if !offline { push(DeepLinkRelease(release: release)) }
        }
        if let name = player.pendingGenreName {
            player.pendingGenreName = nil
            if offline { push(OfflineRoute.songs(.genre(name))) } else { push(DeepLinkGenre(name: name)) }
        }
    }

    /// Pushed on the next turn of the run loop: appended while SwiftUI was still applying
    /// the tap that asked for it (an artist's name on an album), the page appeared at once
    /// instead of sliding in.
    private func push<V: Hashable>(_ value: V) {
        DispatchQueue.main.async { path.append(value) }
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
                .tint(.primary)
            }
        }
    }
}


/// Long-press actions for Library rows that aren't songs: what the row stands for, played
/// as its songs would be from its own page.
enum LibraryRowMenu {
    @MainActor @ViewBuilder
    static func artist(_ artist: Artist) -> some View {
        let player = AudioPlayer.shared
        let source = PlaybackSource.artist(id: artist.id, name: artist.name)
        Button { Task { if let s = await topSongs(artist) { player.playShuffled(s, source: source) } } } label: {
            Label("Shuffle", systemImage: "shuffle")
        }
        ControlGroup {
            Button { Task { if let s = await topSongs(artist) { player.playNext(s, name: artist.name) } } } label: {
                Label("Play Next", systemImage: "text.insert")
            }
            Button { Task { if let s = await topSongs(artist) { player.addToQueue(s) } } } label: {
                Label("Add to Queue", systemImage: "text.append")
            }
        }
    }

    @MainActor @ViewBuilder
    static func genre(_ name: String) -> some View {
        let player = AudioPlayer.shared
        Button {
            Task {
                guard let server = ServerManager.shared.currentServer,
                      let songs = try? await SubsonicClient.shared.getSongsByGenre(server: server, genre: name, count: 200),
                      !songs.isEmpty else { return }
                player.playShuffled(songs, source: .genre(name: name))
            }
        } label: { Label("Shuffle", systemImage: "shuffle") }
    }

    private static func topSongs(_ artist: Artist) async -> [Song]? {
        guard let server = ServerManager.shared.currentServer,
              let songs = try? await SubsonicClient.shared.getTopSongs(server: server, artistName: artist.name),
              !songs.isEmpty else { return nil }
        return songs
    }
}

// MARK: - Library tiles

/// Library's categories as tiles, two to a row: the covers, faces or symbol of each in its
/// top corner, its name and count at the foot. Every name sits on the same line, the count
/// line kept even where there's no count, so a row of tiles reads straight across.
struct LibraryTileGrid: View {
    let categories: [LibraryCategory]
    var rows = 2
    let open: (LibraryCategory) -> Void
    let openAlbum: (Album) -> Void
    /// Offline, the counts of what is on this iPhone, and no server shelf under the tiles.
    var offlineCounts: [LibraryCategory: Int]? = nil

    @Environment(\.appAccentColor) private var accent
    @Environment(\.colorScheme) private var scheme
    @State private var counts: [LibraryCategory: Int] = [:]
    @State private var newest: [Album] = []
    @State private var frequent: [String] = []
    @State private var faces: [String] = []
    @State private var heard: [String] = []
    @State private var folderCount: Int?

    /// The mock-up's tile, 129 by 92 on a 300-point phone, at the phone's own scale: a tile
    /// 1.4 times as wide as it is tall, everything in it grown by the same factor.
    /// Wider than tall by 1.6: two rows and Recently Added stay above the mini player.
    private static let ratio: CGFloat = 1.6
    private static let radius: CGFloat = 22
    /// Glass over the page's tint rather than a grey card: the colour of the page shows through.
    private var tileFill: Color { .primary.opacity(0.07) }
    /// The ring between overlapping covers or faces. Drawn behind each, never on it: over a
    /// white cover it read as a grey frame.
    private var ring: Color { .black.opacity(0.35) }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            pages
            if !newest.isEmpty { recentlyAdded }
        }
        .task(id: offlineCounts) { await load() }
        .onChange(of: AppSettings.shared.libraryKey) {
            // Another library's numbers and covers: none until its own are read.
            UserDefaults.standard.removeObject(forKey: Self.keptKey)
            counts = [:]; newest = []; frequent = []; faces = []
            Task { await load() }
        }
        .onReceive(NotificationCenter.default.publisher(for: PlayHistory.didRecord)) { _ in loadHistory() }
    }

    // MARK: Pages

    /// As many as keep a tile near its phone size: two across an unfolded iPhone Duo, or three
    /// across an iPad on its side, were great empty cards with a symbol in the corner.
    private var columns: Int {
        BottomChrome.isPad ? max(3, Int(width / 220)) : max(2, Int(width / 190))
    }
    @State private var width: CGFloat = 0
    /// The Wrapped banner's height with its row's insets: what a third row has to share.
    private static let bannerRoom: CGFloat = 88
    private var tileWidth: CGFloat { max(0, (width - 10 * CGFloat(columns - 1)) / CGFloat(columns)) }

    /// The line under a tile's name: its count, or what it opens on.
    /// Nil for a tile with nothing to count; a blank while a count is still on its way, so
    /// the name doesn't jump when it lands.
    private func subtitle(_ category: LibraryCategory) -> String? {
        switch category {
        case .wrapped: return WrappedAvailability.offeredPeriods().first?.title ?? WrappedPeriod.currentYear.title
        case .folders: return folderCount.map { $0.formatted() } ?? " "
        #if os(iOS)
        case .onThisIPhone: return DownloadManager.shared.importedSongs.count.formatted()
        #endif
        case .albums, .songs, .favourites, .artists, .albumArtists, .genres, .downloaded:
            return counts[category].map { $0.formatted() } ?? " "
        default: return nil
        }
    }

    private var tileHeight: CGFloat {
        let tile = (width - 10 * CGFloat(columns - 1)) / CGFloat(columns)
        let two = max(0, tile / Self.ratio)
        guard rows == 3 else { return two }
        // Three rows in two rows' and the banner's height, so Recently Added lands where it
        // does with the banner: above the mini player.
        return max(0, (2 * two + 10 + Self.bannerRoom - 20) / 3)
    }
    /// Two rows (three without the banner), so the page never has to scroll for them: past
    /// that, the next tiles are a swipe to the side.
    private var perPage: Int { columns * rows }

    private var chunks: [[LibraryCategory]] {
        stride(from: 0, to: categories.count, by: perPage).map {
            Array(categories[$0..<min($0 + perPage, categories.count)])
        }
    }

    private var pages: some View {
        let chunks = chunks
        return VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(Array(chunks.enumerated()), id: \.offset) { index, chunk in
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns),
                                  spacing: 10) {
                            ForEach(chunk) { tile($0).frame(height: tileHeight).scrollEnter() }
                        }
                        .containerRelativeFrame(.horizontal)
                        .id(index)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            // The next page's edge shows in the margin: there's more to the side.
            .scrollClipDisabled()
            .scrollDisabled(chunks.count < 2)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
    }

    // MARK: Tile

    private func tile(_ category: LibraryCategory) -> some View {
        Button { open(category) } label: {
            ZStack(alignment: .topTrailing) {
                tileFill
                corner(category)
                VStack(alignment: .leading, spacing: 2) {
                    // A long name takes a second line, kept to the tile's left so it never
                    // runs over the covers or the symbol in the corner. Never shrunk or cut.
                    Text(LocalizedStringKey(category.title))
                        .font(.headline)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: tileWidth * 0.6, alignment: .leading)
                    // Only the tiles that have a line under their name keep room for it: an
                    // empty line held the others' names up off the tile's foot.
                    if let line = subtitle(category) {
                        Text(verbatim: line)
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(13)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
            .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                .strokeBorder(.primary.opacity(0.10), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func corner(_ category: LibraryCategory) -> some View {
        switch category {
        case .albums where newest.count >= 4: mosaic(newest.prefix(4).compactMap(\.coverArt))
        case .frequentlyPlayed where frequent.count >= 4: mosaic(frequent)
        case .artists where faces.count >= 3, .albumArtists where faces.count >= 3: faceRow
        case .recentlyPlayed where !heard.isEmpty: heardRow
        case .wrapped where frequent.count >= 3: fan(frequent)
        default: glyph(category.icon)
        }
    }

    /// Four covers, squared off and tilted, running off the tile's corner.
    private func mosaic(_ covers: [String]) -> some View {
        // Smaller and further off the corner than before, so a two-line name stays clear of it.
        let columns = [GridItem(.fixed(34), spacing: 4), GridItem(.fixed(34), spacing: 4)]
        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(Array(covers.prefix(4).enumerated()), id: \.offset) { _, art in
                CoverArtImage(coverArt: art, size: 34, cornerRadius: 5)
            }
        }
        .frame(width: 72)
        .rotationEffect(.degrees(8))
        .offset(x: 14, y: -14)
    }

    /// Three artists, each face overlapping the one before.
    private var faceRow: some View {
        HStack(spacing: -11) {
            ForEach(faces.prefix(3), id: \.self) { art in
                CoverArtImage(coverArt: art, size: 40, cornerRadius: 20)
                    .background(Circle().fill(ring).padding(-1.5))
            }
        }
        .padding(13)
    }

    /// The last songs heard, oldest at the back, the latest in front.
    private var heardRow: some View { fan(heard) }

    /// Three covers fanned, the first in front.
    private func fan(_ covers: [String]) -> some View {
        // Tight in the corner: at the old size and inset it sat on "Listening".
        HStack(spacing: -12) {
            ForEach(Array(covers.prefix(3).reversed().enumerated()), id: \.offset) { _, art in
                CoverArtImage(coverArt: art, size: 36, cornerRadius: 6)
                    .background(RoundedRectangle(cornerRadius: 7.5).fill(ring).padding(-1.5))
            }
        }
        .padding(.top, 9)
        .padding(.trailing, 7)
    }

    /// The category's symbol, large and tilted, running off the tile's corner like the
    /// covers do: no box around it.
    private func glyph(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 56, weight: .bold))
            .foregroundStyle(accent)
            .rotationEffect(.degrees(-12))
            .offset(x: 12, y: -8)
    }

    // MARK: Recently Added

    private var recentlyAdded: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recently Added").font(.title3.weight(.bold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(newest.prefix(12)) { album in
                        Button { openAlbum(album) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                CoverArtImage(coverArt: album.coverArt, size: 132, cornerRadius: 8)
                                // One size, never cut: a long name scrolls to its end and back.
                                MarqueeText(text: album.name, font: .footnote.weight(.medium), alignment: .leading)
                                MarqueeText(text: album.artist?.displayCredit ?? "", font: .caption,
                                            color: .secondary, alignment: .leading)
                            }
                            .frame(width: 132)
                        }
                        .buttonStyle(.plain)
                        // Only the card lifts: inside the Library list the whole row did.
                        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 8))
                        // The same long-press menu as an album anywhere else; offline, the
                        // server it asks for the songs isn't there.
                        .contextMenu {
                            if offlineCounts == nil { AlbumMenu(album: album) }
                        } preview: {
                            CoverArtImage(coverArt: album.coverArt, size: 260, cornerRadius: 12)
                        }
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    // MARK: Data

    /// What the tiles showed last time, so they open full rather than filling in.
    private struct Kept: Codable {
        var counts: [String: Int]
        var newest: [Album]
        var frequent: [String]
        var faces: [String]
    }
    private static let keptKey = "library_tiles_v1"

    /// Last launch's tiles at once, then the phone's copy of the library once it's read:
    /// no call to the server.
    private func load() async {
        loadHistory()
        if counts.isEmpty, let data = UserDefaults.standard.data(forKey: Self.keptKey),
           let kept = try? JSONDecoder().decode(Kept.self, from: data) {
            counts = Dictionary(uniqueKeysWithValues: kept.counts.compactMap { key, value in
                LibraryCategory(rawValue: key).map { ($0, value) }
            })
            newest = kept.newest
            frequent = kept.frequent
            faces = kept.faces
        }
        if let offlineCounts { counts = offlineCounts; newest = []; return }
        let index = LibraryIndex.shared
        for _ in 0..<120 where !index.isReady {
            try? await Task.sleep(for: .milliseconds(500))
        }
        guard index.isReady else { return }
        let albums = index.albums(sortedBy: "newest") ?? []
        let songs = index.songs ?? []
        let artists = index.artists ?? []
        newest = Array(albums.filter { $0.coverArt != nil }.prefix(12))
        frequent = (index.albums(sortedBy: "frequent") ?? []).prefix(4).compactMap(\.coverArt)
        // The artists you starred, as Home's Favorite Artists shows them: the ones with the
        // most albums often had no photo on the server, and showed as a blank note.
        let liked = artists.filter { $0.isStarred && $0.coverArt != nil }
        faces = (liked.count >= 3 ? liked : artists.filter { $0.coverArt != nil })
            .sorted { ($0.albumCount ?? 0) > ($1.albumCount ?? 0) }
            .prefix(3).compactMap(\.coverArt)
        if let server = ServerManager.shared.currentServer {
            folderCount = (try? await SubsonicClient.shared.getMusicFolders(server: server))?.count
        }
        let starred = songs.filter(\.isStarred)
        counts = [
            .albums: albums.count,
            .songs: songs.count,
            .favourites: starred.count,
            .artists: artists.count,
            .albumArtists: artists.filter { ($0.albumCount ?? 0) > 0 }.count,
            .genres: index.genres?.count ?? 0,
            .downloaded: DownloadManager.shared.downloadedSongs.count,
        ]
        let kept = Kept(counts: Dictionary(uniqueKeysWithValues: counts.map { ($0.key.rawValue, $0.value) }),
                        newest: newest, frequent: frequent, faces: faces)
        UserDefaults.standard.set(try? JSONEncoder().encode(kept), forKey: Self.keptKey)
    }

    private func loadHistory() {
        var seen = Set<String>()
        heard = PlayHistory.shared.allPlays(serverId: ServerManager.shared.currentServer?.id.uuidString)
            .sorted { $0.playedAt > $1.playedAt }
            .compactMap(\.coverArt)
            .filter { seen.insert($0).inserted }
            .prefix(3).map { $0 }
    }
}

/// Another library of the server in one touch, when it has several. Two or more at once are
/// chosen in Settings.
private struct LibrarySwitchMenu: View {
    @State private var settings = AppSettings.shared
    @State private var serverManager = ServerManager.shared
    @State private var folders: [MusicFolder] = []

    var body: some View {
        ZStack {
            if folders.count > 1 {
                Menu {
                    row(String(localized: "All Folders"), ids: [], on: settings.selectedMusicFolderIds.isEmpty)
                    ForEach(folders) { folder in
                        row(folder.name ?? String(localized: "Folder \(folder.id)"), ids: [folder.id],
                            on: settings.selectedMusicFolderIds.contains(folder.id))
                    }
                } label: {
                    Image(systemName: "books.vertical")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Music Folders")
            }
        }
        .task(id: serverManager.currentServer?.id) {
            folders = []
            guard let server = serverManager.currentServer else { return }
            let found = (try? await SubsonicClient.shared.getMusicFolders(server: server)) ?? []
            if !Task.isCancelled { folders = found }
        }
    }

    private func row(_ name: String, ids: [Int], on: Bool) -> some View {
        Toggle(isOn: Binding(get: { on }, set: { _ in settings.selectedMusicFolderIds = ids })) {
            Text(verbatim: name)
        }
    }
}
