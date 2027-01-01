import SwiftUI

// MARK: - Home Data Cache

private struct HomeDataCache: Codable {
    let recentSongs: [Song]
    let frequentAlbums: [Album]
    let newestAlbums: [Album]
    let randomAlbums: [Album]
    let starredSongs: [Song]
    let starredArtists: [Artist]
    let songCount: Int
    let albumCount: Int
    let playlistCount: Int
    let timestamp: Date

    /// Cache is keyed per server so switching never surfaces another server's data.
    private static func cacheKey(for serverId: String?) -> String {
        "musika_home_data_cache_\(serverId ?? "none")"
    }

    static func load(serverId: String?) -> HomeDataCache? {
        guard let data = BlobStore.data(forKey: cacheKey(for: serverId)),
              let cache = try? JSONDecoder().decode(HomeDataCache.self, from: data) else { return nil }
        return cache
    }

    func save(serverId: String?) {
        if let data = try? JSONEncoder().encode(self) {
            BlobStore.set(data, forKey: Self.cacheKey(for: serverId))
        }
    }
}

// MARK: - Home Navigation Routes

enum HomeRoute: Hashable {
    case albumList(title: String, listType: String)
    case starredSongs
    case favouriteArtists
    case recentlyPlayedSongs
    case recentlyAddedSongs
    case wrapped(WrappedPeriod)
}

struct HomeView: View {
    @Environment(ServerManager.self) private var serverManager
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor

    @State private var recentSongs: [Song] = []
    @State private var addingToPlaylist: Song?
    @State private var frequentAlbums: [Album] = []
    @State private var newestAlbums: [Album] = []
    @State private var randomAlbums: [Album] = []
    @State private var starredSongs: [Song] = []
    @State private var starredArtists: [Artist] = []
    @State private var isLoading = true
    @State private var appSettings = AppSettings.shared
    @State private var mixGenerator = MixGenerator.shared
    @State private var radarService = RadarService.shared
    @State private var discoverDailyService = DiscoverDailyService.shared
    @State private var navPath = NavigationPath()
    /// The season whose Wrapped has been announced, once, on the first launch it is out.
    @AppStorage(WrappedAvailability.openedSeasonKey) private var openedSeason = ""
    @AppStorage("wrappedBannerHiddenSeason") private var bannerHiddenSeason = ""
    /// The Wrapped being told over Home.
    @State private var storyPeriod: WrappedPeriod?
    @State private var songCount: Int = 0
    @State private var albumCount: Int = 0
    @State private var playlistCount: Int = 0
    @State private var hasLoadedOnce = false
    @State private var lastLoadedAt: Date?
    /// A row of songs, the shorter Home; the button turns it into a list.
    @State private var loadError: String?
    /// Measured content width (replaces UIScreen.main.bounds for layout math).
    @State private var layoutWidth: CGFloat = 0

    private var hasHomeContent: Bool {
        !recentSongs.isEmpty || !frequentAlbums.isEmpty || !newestAlbums.isEmpty
            || !randomAlbums.isEmpty || songCount > 0
    }

    private var homeTitle: String {
        #if DEBUG
        // A screenshot doesn't name the server.
        if Shot.name != nil { return String(localized: "Home") }
        #endif
        switch appSettings.homeTitleStyle {
        case .none:
            return ""
        case .custom:
            let text = appSettings.homeCustomTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? String(localized: "Home") : text
        case .server:
            let name = serverManager.currentServer?.friendlyName ?? ""
            if !name.isEmpty && name != serverManager.currentServer?.username {
                return name
            }
            return String(localized: "Home")
        case .home:
            return String(localized: "Home")
        }
    }

    var body: some View {
        NavigationStack(path: $navPath) {
            Group {
                    if let loadError, !hasHomeContent, !isLoading {
                        ContentUnavailableView {
                            Label(loadError, systemImage: serverManager.hasNetwork ? "exclamationmark.icloud" : "wifi.slash")
                        } description: {
                            Text("Check your connection or server, then try again.")
                        } actions: {
                            Button("Retry") {
                                Task { await loadData(force: true) }
                            }
                            .buttonStyle(.borderedProminent)
                            .foregroundStyle(Color.appAccent.onFill)
                        }
                        .frame(maxHeight: .infinity)
                    } else {
                        ScrollView {
                            homeContent
                        }
                        .followsFetchCard()
                        .scrollIndicators(.hidden)
                        .refreshable { await refreshTabContent { await loadData(force: true) } }
                        // Content scrolls UNDER the status bar / island; the inset keeps it
                        // resting below them at the top.
                        .ignoresSafeArea(.container, edges: .top)
                        .contentMargins(.top, TabChrome.contentTop, for: .scrollContent)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                            layoutWidth = width
                        }
                    }
                }
            // The page, the glow at its top, and the cutting mat drawn over both.
            .tabRootCanvas(grid: true)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $addingToPlaylist) { AddToPlaylistView(song: $0) }
            .auraSettledNavigationDestination(for: Album.self) { AlbumDetailView(albumId: $0.id) }
            .auraSettledNavigationDestination(for: Artist.self) { ArtistDetailView(artistId: $0.id, artistName: $0.name, coverArt: $0.coverArt) }
            .auraSettledNavigationDestination(for: Playlist.self) { PlaylistDetailView(playlistId: $0.id, seed: $0) }
            .auraSettledNavigationDestination(for: Mix.self) { MixDetailView(mix: $0) }
            .auraSettledNavigationDestination(for: RadioNavLink.self) { _ in RadioPlaylistView() }
            .onChange(of: player.pendingNonstopOpen, initial: true) { _, open in
                guard open else { return }
                player.pendingNonstopOpen = false
                if !navPath.isEmpty { navPath = NavigationPath() }
                navPath.append(RadioNavLink())
            }
            .opensLinks($navPath)
            .environment(\.homeAtRoot, navPath.isEmpty)
            .wrappedStory($storyPeriod)
            .auraSettledNavigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .albumList(let title, let listType):
                    AlbumsFullListView(title: title, listType: listType)
                case .starredSongs:
                    SongsListView(title: "Favorite Songs", fetchType: .starred)
                case .recentlyPlayedSongs:
                    HistoryView()
                case .recentlyAddedSongs:
                    SongsListView(title: "Recently Added", fetchType: .newestSongs)
                case .favouriteArtists:
                    ArtistsListView()
                case .wrapped(let period):
                    WrappedView(initialPeriod: period)
                }
            }
            .sheet(isPresented: Binding(
                get: { player.isShowingQueue && !player.isShowingNowPlaying },
                set: { player.isShowingQueue = $0 }
            )) {
                QueueView()
            }
        }
        // An unfavourited song or artist leaves its shelf at once, faded out, rather than
        // staying until Home next reloads.
        .onReceive(NotificationCenter.default.publisher(for: .unstarred)) { note in
            guard let id = note.object as? String else { return }
            withAnimation(Self.shelfMotion) {
                starredSongs.removeAll { $0.id == id }
                starredArtists.removeAll { $0.id == id }
            }
        }
        .onChange(of: player.pendingWrappedPeriod, initial: true) { _, period in
            // Tapping the "Wrapped • …" source on Now Playing brings us here.
            guard let period else { return }
            player.pendingWrappedPeriod = nil
            if !navPath.isEmpty { navPath = NavigationPath() }
            Task { @MainActor in
                // Push once Now Playing has finished dismissing — otherwise the root
                // flashes and a second copy stacks behind it.
                try? await Task.sleep(for: .milliseconds(250))
                storyPeriod = period
            }
        }
        .onChange(of: player.pendingMixId) { _, newId in
            // Tapping a "mix" source on Now Playing brings us here — open that mix.
            guard let id = newId else { return }
            player.pendingMixId = nil
            guard let mix = shelf.first(where: { $0.id == id }) else { return }
            // Pop to root first so we don't stack a SECOND copy when the mix is already
            // open in the background (the source was launched from its own detail view).
            if !navPath.isEmpty { navPath = NavigationPath() }
            Task { @MainActor in
                // Push while Now Playing is still dismissing → no root flash, no duplicate.
                try? await Task.sleep(for: .milliseconds(250))
                navPath.append(mix)
            }
        }
        .task {
            // A server added after launch (first connection) has no index yet: start it here
            // rather than waiting for the first search. No-op when it is current.
            LibraryIndex.shared.refreshIfNeeded()
            // Load THIS server's cache instantly (no animation — avoids zoom on launch)
            if let cache = HomeDataCache.load(serverId: serverManager.currentServer?.id.uuidString) {
                applyCache(cache)
            }
            // Generate / refresh "Made For You" mixes (cheap no-op when fresh)
            // concurrently with the main data load.
            async let mixRefresh: Void = mixGenerator.generateIfNeeded()
            async let radarRefresh: Void = radarService.refreshIfNeeded()
            async let dailyRefresh: Void = discoverDailyService.refreshIfNeeded()
            await loadData()
            await mixRefresh
            await radarRefresh
            await dailyRefresh
        }
        .onChange(of: AppSettings.shared.libraryKey) { _, _ in
            let newId = serverManager.currentServer?.id
            // Server or library switched: clear the previous server's content immediately, then show
            // the NEW server's own cached home if we have it, otherwise a loading skeleton
            // — never the old server's data, never a black screen.
            recentSongs = []; frequentAlbums = []; newestAlbums = []; randomAlbums = []
            starredSongs = []; starredArtists = []
            songCount = 0; albumCount = 0; playlistCount = 0
            loadError = nil
            if let cache = HomeDataCache.load(serverId: newId?.uuidString) {
                applyCache(cache)
            } else {
                isLoading = true
            }
            Task {
                await loadData(force: true)
                await mixGenerator.generateIfNeeded()
                await radarService.refreshIfNeeded()
                await discoverDailyService.refreshIfNeeded()
            }
        }
    }


    // MARK: - Home Content

    /// The big Home title. With more than one server configured it becomes a
    /// tappable menu to switch between servers (checkmark = active); with a single
    /// server it's the plain title, unchanged.
    @ViewBuilder private var homeTitleLabel: some View {
        if serverManager.servers.count > 1 {
            // Left-anchored by the trailing Spacer (NOT a full-width frame — that would open
            // the menu centred): the menu lies over the title only, so it opens under it.
            HStack(spacing: 0) {
                // The title is drawn outside the Menu, which only lies over it, clear. The
                // menu's closing animation redraws its own label in the old frame for a second
                // or two, so a new name used to slide in clipped ("rome" of "Navidrome Demo").
                Text(homeTitle)
                    .auraDisplay(Pad.titleSize)
                    .dynamicTypeSize(Pad.titleType)
                    .foregroundStyle(.primary)
                .animation(nil, value: homeTitle)
                .overlay {
                    Menu {
                        ForEach(serverManager.servers) { server in
                            Button {
                                guard server.id != serverManager.currentServer?.id else { return }
                                serverManager.selectServer(server)
                                Task { await serverManager.testConnection() }
                            } label: {
                                if server.id == serverManager.currentServer?.id {
                                    Label(server.friendlyName, systemImage: "checkmark")
                                } else {
                                    Text(server.friendlyName)
                                }
                            }
                        }
                    } label: {
                        Color.clear.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(homeTitle))
                }
                Spacer(minLength: 0)
            }
        } else {
            Text(homeTitle)
                .auraDisplay(Pad.titleSize)
                .dynamicTypeSize(Pad.titleType)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Gap above and below the stats line. Kept in one place because the value has to be
    /// used twice — once as the stack's spacing, once to compensate the section spacing.
    private static let statsGap: CGFloat = 15

    /// Section titles at 20 pt semibold: they name a row, they don't shout over it.
    private static let sectionFont = Font.title3.weight(.semibold)

    /// Favourite artists as 110 pt circles: a glance at who, not a wall of faces.
    private static let artistCircle: CGFloat = 110 * Pad.scale

    /// A few favourites on a wide screen grow to fill the row instead of huddling at its
    /// start, up to half again their size; enough to overflow keep the phone's size.
    private var artistCircle: CGFloat {
        let count = CGFloat(starredArtists.count)
        guard count > 0, layoutWidth > 0 else { return Self.artistCircle }
        let fill = (contentWidth - 32 - 16 * (count - 1)) / count
        return min(Self.artistCircle * 1.5, max(Self.artistCircle, fill))
    }

    /// The stats line's words, only for the counts the server reported.
    private var statsParts: [Text] {
        var parts: [Text] = []
        if songCount > 0 { parts.append(Text("\(songCount) songs")) }
        if albumCount > 0 { parts.append(Text("\(albumCount) albums")) }
        if playlistCount > 0 { parts.append(Text("\(playlistCount) playlists")) }
        return parts
    }

    /// How a shelf follows what it shows. Keyed on the songs themselves rather than their
    /// number: playing an album in place of another changes every card of Up Next and leaves
    /// the count as it was, and that swap used to land in one cut.
    private static let shelfMotion = Animation.smooth(duration: 0.4)

    private var homeContent: some View {
        VStack(alignment: .leading, spacing: 24) {
            // The stats line gets the same gap above and below — 15pt — so it reads as its
            // own line rather than as something clipped to the title. The negative bottom
            // padding is what makes the gap BELOW match: the outer stack spaces sections at
            // 24pt, and pulling 9pt back closes that to 15 for this block alone, leaving
            // every other section's rhythm untouched.
            VStack(alignment: .leading, spacing: Self.statsGap) {
                // Big, left-aligned title — scrolls away with the content and returns at the
                // top on bounce, so it doesn't keep a fixed black bar that breaks the top glass fade.
                // The logs live in Settings → Beta, not on the title: a debugging tool
                // doesn't belong on the app's front door.
                if !homeTitle.isEmpty {
                    HStack(spacing: 12) {
                        homeTitleLabel
                        if let season = WrappedAvailability.season() {
                            Spacer(minLength: 0)
                            WrappedGiftButton(period: season) { storyPeriod = season }
                        }
                    }
                        .padding(.horizontal, 16)
                        .padding(.top, Pad.titleTop)
                        .padding(.bottom, Pad.titleBottom - 8)
                }
                if let season = WrappedAvailability.season(), openedSeason != season.title,
                   bannerHiddenSeason != season.title {
                    WrappedBanner(period: season) {
                        openedSeason = season.title
                        storyPeriod = season
                    } hide: {
                        withAnimation(.snappy) { bannerHiddenSeason = season.title }
                    }
                    .padding(.horizontal, 16)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }

                // Server stats bar (configurable) — stays at the very top.
                if appSettings.showStatsOnHome, songCount > 0 || albumCount > 0 || playlistCount > 0 {
                    // Plain words, no icons: a quiet line of facts, not a row of badges.
                    HStack(spacing: 6) {
                        ForEach(Array(statsParts.enumerated()), id: \.offset) { index, part in
                            if index > 0 { Text(verbatim: "·") }
                            part
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .animation(.easeInOut(duration: 0.3), value: songCount)
                }
            }
            .scrollEnter()
            .padding(.bottom, Self.statsGap - 24)

            LibraryReadingCard()

            if isLoading && !hasHomeContent {
                // First load / server switch with no cached content → show a skeleton,
                // never a blank/black screen or the previous server's data.
                homeSkeleton
            } else {
                // Made For You — Nonstop, then the auto-generated mixes
                if !appSettings.offlineMode {
                    madeForYouSection
                        .scrollEnter()
                        .onChange(of: shelf.map(\.id)) { prefetchMixRows() }
                }

                ForEach(appSettings.homeSectionOrder) { section in
                    // Each shelf fades itself: on an empty one the fade left a zero-high view, and
                    // the stack put its 24 points around it.
                    homeSection(for: section)
                }
            }
            ListEndSpacer()
        }
        .padding(.top, 2)
        // A shelf that comes or goes — Up Next once something is queued, Recently Played on a
        // first play — fades in or out, and the shelves below glide to their place. Its own
        // animation can't do it: a view being inserted isn't there yet to carry it.
        .animation(Self.shelfMotion, value: player.upNextSongs.isEmpty)
        .animation(Self.shelfMotion, value: recentSongs.isEmpty)
    }

    // MARK: - Made For You (auto-mixes)

    /// The generated mixes, led by the radar and Discover Daily once they have something — no
    /// two covers on the same artist's face.
    private var shelf: [Mix] {
        let nonstop = Mix(id: Self.nonstopId, title: AudioPlayer.nonstopName, subtitle: "", songs: starredSongs)
        let rest = mixGenerator.mixes.filter { $0.id != "discover_daily" }
        var mixes = [nonstop]
        if appSettings.radarEnabled, let radar = radarService.current, !radar.releases.isEmpty {
            mixes.append(radar.mix)
        }
        if let daily = discoverDailyService.current, !daily.songs.isEmpty {
            mixes.append(daily.mix)
        }
        mixes += rest
        return CoverArtists.distinctLeads(mixes)
    }

    /// The saved Wrapped of the season Home offers, while its banner isn't put away.
    private var wrappedPlaylist: Playlist? {
        guard let season = WrappedAvailability.season(), bannerHiddenSeason != season.title,
              let id = WrappedCovers.playlistId(for: season) else { return nil }
        return Playlist(id: id, name: String(localized: "Wrapped \(season.title)"), songCount: nil, duration: nil,
                        coverArt: nil, owner: nil, created: nil, changed: nil, comment: nil, public: nil)
    }

    private static let nonstopId = "aura.nonstop"

    private var madeForYouSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Made For You").font(Self.sectionFont)
                Spacer()
                // When they were last made is told in Settings, under Library Scan.
                if mixGenerator.isGenerating {
                    ProgressView().controlSize(.small)
                }
            }
            .padding(.horizontal)

            HomeShelfScroll {
                LazyHStack(spacing: 12) {
                    ForEach(shelf) { mix in
                        if mix.id == Self.nonstopId {
                            NonstopCard(mix: mix, size: coverSize, cornerRadius: Self.coverRadius)
                        } else {
                        // The cover already prints the mix's name, so no caption beneath it:
                        // the shelf reads as a row of covers, not covers plus their labels.
                        NavigationLink(value: mix) {
                            EditorialMixCover(mix: mix, size: coverSize, cornerRadius: Self.coverRadius)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { mixMenu(mix) }
                        .accessibilityLabel(Text("\(mix.title), \(mix.subtitle)"))
                        }
                    }
                    if let wrapped = wrappedPlaylist {
                        // The year's Wrapped, once saved: last of the shelf, for as long as
                        // Wrapped itself is on Home (December and January, unless put away).
                        NavigationLink(value: wrapped) {
                            PlaylistCoverView(playlistId: wrapped.id, coverArt: nil,
                                              size: coverSize, cornerRadius: Self.coverRadius)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(wrapped.name))
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    /// A mix's long press, as a playlist's: play it, or slot its songs into the queue.
    @ViewBuilder
    private func mixMenu(_ mix: Mix) -> some View {
        let source = PlaybackSource.mix(id: mix.id, name: mix.title)
        Button { Task { if let songs = await songs(of: mix) { player.playSong(songs[0], fromQueue: songs, startIndex: 0, source: source) } } } label: {
            Label("Play", systemImage: "play.fill")
        }
        Button { Task { if let songs = await songs(of: mix) { player.playShuffled(songs, source: source) } } } label: {
            Label("Shuffle", systemImage: "shuffle")
        }
        Divider()
        // Play Next one by one would land them in reverse.
        Button { Task { await songs(of: mix)?.reversed().forEach(player.playNext) } } label: {
            Label("Play Next", systemImage: "text.insert")
        }
        Button { Task { if let songs = await songs(of: mix) { player.addToQueue(songs) } } } label: {
            Label("Add to Queue", systemImage: "text.append")
        }
    }

    /// The mix's songs — the radar's as its page plays them, previews fetched afresh, since
    /// their addresses only last a quarter of an hour. Nil when there's nothing to play.
    private func songs(of mix: Mix) async -> [Song]? {
        var songs = mix.songs
        if mix.kind == .radar {
            await RadarService.shared.loadTrackLists()
            songs = RadarService.shared.queue
        }
        return songs.isEmpty ? nil : songs
    }

    @ViewBuilder
    private func homeSection(for section: HomeSection) -> some View {
        switch section {
        case .upNext:
            if !player.upNextSongs.isEmpty && appSettings.showUpNext {
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        player.isShowingQueue = true
                    } label: {
                        sectionHeader("Up Next")
                    }
                    .buttonStyle(.plain)

                    HomeShelfScroll {
                        LazyHStack(spacing: 12) {
                            ForEach(Array(player.upNextSongs.prefix(15).enumerated()), id: \.element.id) { index, song in
                                Button {
                                    player.playUpNext(song)
                                } label: {
                                    VStack(spacing: 6) {
                                        CoverArtImage(coverArt: song.coverArt, size: shelfCover, cornerRadius: Self.coverRadius,
                                                      fallbackCoverArt: song.albumId)
                                        MarqueeText(text: song.displayTitle, font: .caption.weight(.medium))
                                        MarqueeText(text: song.displayArtist?.displayCredit ?? String(localized: "Unknown"),
                                                    font: .caption2, color: .secondary)
                                    }
                                    .frame(width: shelfCover)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    songContextMenu(song)
                                }
                                .transition(.asymmetric(
                                    insertion: .move(edge: .trailing).combined(with: .opacity),
                                    removal: .opacity
                                ))
                            }
                        }
                        .padding(.horizontal)
                    }
                }
                .scrollEnter()
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .animation(Self.shelfMotion, value: player.upNextSongs.prefix(15).map(\.id))
            }
        case .recentlyPlayed:
            if !recentSongs.isEmpty {
                recentlyPlayedSection
            }
        case .recentlyAdded:
            if !newestAlbums.isEmpty {
                albumSection("Recently Added", albums: newestAlbums, listType: "newest")
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .animation(Self.shelfMotion, value: newestAlbums.map(\.id))
            }
        case .frequentlyPlayed:
            if !frequentAlbums.isEmpty {
                albumSection("Frequently Played", albums: frequentAlbums, listType: "frequent")
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .animation(Self.shelfMotion, value: frequentAlbums.map(\.id))
            }
        case .randomAlbums:
            if !randomAlbums.isEmpty {
                albumSection("Random Albums", albums: randomAlbums, listType: "random")
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .animation(Self.shelfMotion, value: randomAlbums.map(\.id))
            }
        case .favoriteSongs:
            if !starredSongs.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    NavigationLink(value: HomeRoute.starredSongs) {
                        sectionHeader("Favorite Songs")
                    }
                    .buttonStyle(.plain)

                    HomeShelfScroll {
                        LazyHStack(spacing: 0) {
                            ForEach(Array(starredSongs.prefix(50).enumerated()), id: \.element.id) { index, song in
                                songCard(song)
                                    .transition(.asymmetric(
                                        insertion: .move(edge: .trailing).combined(with: .opacity),
                                        removal: .opacity
                                    ))
                            }
                        }.padding(.horizontal)
                    }
                }
                .scrollEnter()
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .animation(Self.shelfMotion, value: starredSongs.prefix(50).map(\.id))
            }
        case .favoriteArtists:
            if !starredArtists.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    NavigationLink(value: HomeRoute.favouriteArtists) {
                        sectionHeader("Favorite Artists")
                    }
                    .buttonStyle(.plain)
                    HomeShelfScroll {
                        LazyHStack(spacing: 16) {
                            ForEach(Array(starredArtists.enumerated()), id: \.element.id) { index, artist in
                                ArtistCardView(artist: artist, size: artistCircle)
                                    .transition(.asymmetric(
                                        insertion: .move(edge: .trailing).combined(with: .opacity),
                                        removal: .opacity
                                    ))
                            }
                        }.padding(.horizontal)
                    }
                }
                .scrollEnter()
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .animation(Self.shelfMotion, value: starredArtists.map(\.id))
            }
        }
    }

    private func albumSection(_ title: String, albums: [Album], listType: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // "Recently Added" opens a song list rather than a wall of album covers: what
            // you want from it is what arrived, track by track. The other album rows still
            // open the album grid, where covers are the point.
            NavigationLink(value: listType == "newest"
                           ? HomeRoute.recentlyAddedSongs
                           : HomeRoute.albumList(title: title, listType: listType)) {
                sectionHeader(title)
            }
            .buttonStyle(.plain)
            HomeShelfScroll {
                LazyHStack(spacing: 12) {
                    ForEach(Array(albums.enumerated()), id: \.element.id) { index, album in
                        AlbumCardView(album: album, size: shelfCover)
                            .transition(.asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .opacity
                            ))
                    }
                }.padding(.horizontal, 16)
            }
            .frame(height: albumRowHeight)
        }
        .scrollEnter()
    }

    /// Height for album row: card image + text labels + spacing
    private var albumRowHeight: CGFloat {
        coverSize + 36  // image + two text lines
    }

    /// The width the rows lay out in: the screen's, less the side room an iPad adds to the
    /// scroll content. Measured on the whole scroll view, the rows' height came from a wider
    /// width than their cards, one cover fewer, so each row cut the top off its covers.
    private var contentWidth: CGFloat { layoutWidth - 2 * Pad.side }

    /// One square for every cover on Home — mixes, Up Next and the album rows — about two
    /// and a half to a phone's width, so the shelves line up and the next cover peeks in.
    private var coverSize: CGFloat { 150 * Pad.scale }
    /// Album and Up Next shelves, 15 % under the mixes, so Home's first screen ends cleanly.
    private var shelfCover: CGFloat { 128 * Pad.scale }
    static let coverRadius: CGFloat = 12

    private func sectionHeader(_ title: String) -> some View {
        HStack {
            Text(LocalizedStringKey(title)).font(Self.sectionFont)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            Spacer()
        }.padding(.horizontal)
    }

    /// Favourites as their own list orders them by default: the last liked first.
    static func byLiking(_ songs: [Song]) -> [Song] {
        songs.sorted { ($0.starred ?? "") > ($1.starred ?? "") }
    }

    private func songCard(_ song: Song, fromQueue queue: [Song]? = nil, index: Int? = nil, source: PlaybackSource? = nil) -> some View {
        Button {
            let q = queue ?? starredSongs
            let idx = index ?? starredSongs.firstIndex(where: { $0.id == song.id }) ?? 0
            let playSource = source ?? .favorites
            player.playSong(song, fromQueue: q, startIndex: idx, source: playSource)
        } label: {
            HStack(spacing: 12) {
                CoverArtImage(coverArt: song.coverArt, size: 50 * Pad.scale, cornerRadius: 6, fallbackCoverArt: song.albumId)
                    .overlay { PlayingCover(id: song.id) }
                // One line each, one size on every card: a name too long for the card scrolls
                // to its end and back, as the mini player's title does, never cut or shrunk.
                VStack(alignment: .leading, spacing: 2) {
                    PlayingTitle(song: song)
                    MarqueeText(text: song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"),
                                font: .caption, color: .secondary, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if song.isStarred {
                    Image(systemName: "heart.fill").font(.caption).foregroundStyle(accentColor)
                }
            }
            // One width for every card, so the covers sit evenly apart.
            .frame(width: 196 * Pad.scale, alignment: .leading)
            .padding(.trailing, 12)
        }
        .buttonStyle(.plain)
        .contextMenu {
            songContextMenu(song)
        }
    }

    private var recentlyPlayedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: HomeRoute.recentlyPlayedSongs) {
                sectionHeader("Recently Played")
            }
            .buttonStyle(.plain)

            HomeShelfScroll {
                LazyHStack(spacing: 0) {
                    ForEach(Array(recentSongs.prefix(30).enumerated()), id: \.element.id) { index, song in
                        songCard(song, fromQueue: recentSongs, index: index, source: .recentlyPlayed)
                    }
                }.padding(.horizontal)
            }
        }
        .scrollEnter()
        .transition(.opacity.combined(with: .move(edge: .bottom)))
        .animation(Self.shelfMotion, value: recentSongs.prefix(30).map(\.id))
    }

    // MARK: - Data Loading

    /// Warm artwork caches for the home sections as soon as their data lands, so
    /// covers are already in memory before their (lazy) rows scroll into view.
    /// `prefetch` dedupes and skips already-cached entries, so repeat calls are cheap.
    /// Populate the home @State from a cached snapshot and mark loading done.
    private func applyCache(_ cache: HomeDataCache) {
        recentSongs = cache.recentSongs
        frequentAlbums = cache.frequentAlbums
        newestAlbums = cache.newestAlbums
        randomAlbums = cache.randomAlbums
        starredSongs = Self.byLiking(cache.starredSongs)
        starredArtists = cache.starredArtists
        songCount = cache.songCount
        albumCount = cache.albumCount
        playlistCount = cache.playlistCount
        isLoading = false
        prefetchHomeCovers()
    }

    /// Shimmering placeholder shown on first load / server switch instead of a black
    /// screen or the previous server's content.
    private var homeSkeleton: some View {
        VStack(alignment: .leading, spacing: 24) {
            // Inside a horizontal ScrollView like the real "Made For You" row. As a bare
            // HStack its 3×176 + gaps = 560pt intrinsic width forced the whole VStack —
            // page title included — wider than the screen, shifting everything left.
            HomeShelfScroll {
                HStack(spacing: 12) {
                    // As many as a wide screen shows; the scroll view clips the rest.
                    ForEach(0..<8, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: Self.coverRadius)
                            .fill(Color.themeSecondaryBg)
                            .frame(width: coverSize, height: coverSize)
                    }
                }
                .padding(.horizontal, 16)
                .shimmering()
            }
            .scrollDisabled(true)

            ForEach(0..<2, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 12) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.themeSecondaryBg)
                        .frame(width: 150 * Pad.scale, height: 22 * Pad.scale)
                        .padding(.horizontal, 16)
                    // One column of rows on a phone, more side by side on a wide screen.
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(0..<max(1, Int(layoutWidth / (340 * Pad.scale))), id: \.self) { _ in
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(0..<3, id: \.self) { _ in
                                    HStack(spacing: 12) {
                                        RoundedRectangle(cornerRadius: 8).fill(Color.themeSecondaryBg)
                                            .frame(width: 50 * Pad.scale, height: 50 * Pad.scale)
                                        VStack(alignment: .leading, spacing: 6) {
                                            RoundedRectangle(cornerRadius: 4).fill(Color.themeSecondaryBg)
                                                .frame(width: 180 * Pad.scale, height: 13 * Pad.scale)
                                            RoundedRectangle(cornerRadius: 4).fill(Color.themeSecondaryBg)
                                                .frame(width: 120 * Pad.scale, height: 11 * Pad.scale)
                                        }
                                        Spacer()
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }
                        }
                    }
                }
                .shimmering()
            }
        }
    }

    private func prefetchHomeCovers() {
                let albumArt = (newestAlbums + frequentAlbums + randomAlbums).compactMap(\.coverArt)
        ArtworkCache.shared.prefetch(coverArtIds: albumArt, pointSize: coverSize)
        ArtworkCache.shared.prefetch(coverArtIds: starredSongs.compactMap(\.coverArt), pointSize: 50)
        // At the circles' own size: warmed at 44 pt, a new favourite missed the cache and its
        // photo landed after its circle.
        ArtworkCache.shared.prefetch(coverArtIds: starredArtists.compactMap(\.coverArt), pointSize: artistCircle)
        ArtworkCache.shared.prefetch(coverArtIds: recentSongs.compactMap(\.coverArt), pointSize: 50)
        prefetchMixRows()
    }

    /// The first rows of every mix on the shelf, so a mix opens with its covers already in
    /// place instead of filling in under the user's eyes.
    private func prefetchMixRows() {
        let rows = shelf.filter { $0.id != Self.nonstopId }.flatMap { $0.songs.prefix(8) }
        ArtworkCache.shared.prefetch(coverArtIds: rows.compactMap(\.displayCoverArt), pointSize: 50)
    }

    private func loadData(force: Bool = false) async {
        guard let server = serverManager.currentServer else { return }
        // Skip if loaded recently (within 60s) unless forced (pull-to-refresh)
        if !force, let last = lastLoadedAt, Date().timeIntervalSince(last) < 60 { return }
        isLoading = true
        loadError = nil
        async let frequent = SubsonicClient.shared.getAlbumList2(server: server, type: "frequent", size: 200)
        async let newest = SubsonicClient.shared.getAlbumList2(server: server, type: "newest", size: 25)
        async let random = SubsonicClient.shared.getAlbumList2(server: server, type: "random", size: 25)
        async let starred = SubsonicClient.shared.getStarred2(server: server)
        async let playlists = SubsonicClient.shared.getPlaylists(server: server)
        async let scanStatus = SubsonicClient.shared.getScanStatus(server: server)
        async let albumTotal = SubsonicClient.shared.getAlbumCount(server: server)
        do {
            let (f, n, rand, s, pl, scan) = try await (frequent, newest, random, starred, playlists, scanStatus)
            await MainActor.run {
                let update = {
                    frequentAlbums = Album.frequentLately(f, count: 25); newestAlbums = n
                    randomAlbums = rand; starredSongs = Self.byLiking(s.song ?? []); starredArtists = s.artist ?? []
                    songCount = scan.count ?? 0
                    playlistCount = pl.count
                    isLoading = false
                }
                if hasLoadedOnce {
                    withAnimation(.easeInOut(duration: 0.4)) { update() }
                } else {
                    update()
                    hasLoadedOnce = true
                }
                // Warm album/favorite covers now so they're ready before the
                // horizontal rows scroll into view (no grey-placeholder flash).
                prefetchHomeCovers()
            }
            // The playlist widget's picker reads this, not the server.
            PlaylistWidgetStore.save(playlists: pl)

            // Fetch recently played songs in parallel (doesn't block home content)
            let recentIds = PlayHistory.shared.recentSongIds(limit: 30)
            let fetchedRecent = await Self.fetchSongs(ids: recentIds, server: server)
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.3)) {
                    recentSongs = fetchedRecent
                }
                ArtworkCache.shared.prefetch(coverArtIds: fetchedRecent.compactMap(\.coverArt), pointSize: 50)
            }

            // Counting the albums takes about eighteen requests in a row the first time, and it is
            // one number of the line under the title: Home never waits for it.
            let totalAlbums = (try? await albumTotal) ?? albumCount
            await MainActor.run { withAnimation(.easeInOut(duration: 0.3)) { albumCount = totalAlbums } }

            lastLoadedAt = Date()

            // Persist to cache
            let cache = HomeDataCache(
                recentSongs: fetchedRecent, frequentAlbums: Album.frequentLately(f, count: 25), newestAlbums: n,
                randomAlbums: rand, starredSongs: s.song ?? [],
                starredArtists: s.artist ?? [],
                songCount: scan.count ?? 0, albumCount: totalAlbums,
                playlistCount: pl.count, timestamp: Date()
            )
            cache.save(serverId: serverManager.currentServer?.id.uuidString)
        } catch {
            AppLogger.shared.log("❌ Home load error: \(error.localizedDescription)")
            await MainActor.run {
                isLoading = false
                // Cached content on screen → silent; blank Home → explain + offer retry.
                if !hasHomeContent {
                    loadError = serverManager.hasNetwork ? "Server Unreachable" : "No Internet Connection"
                }
            }
        }
    }

    /// Fetches songs by id, keeping input order, with at most 5 requests in flight.
    static func fetchSongs(ids: [String], server: ServerConfig, maxConcurrent: Int = 10) async -> [Song] {
        // What the phone holds needs no request; only the rest goes to the server.
        let local = await MainActor.run { LibraryIndex.shared.songs(ids: ids) }
        let missing = ids.filter { local[$0] == nil }
        guard !missing.isEmpty else { return ids.compactMap { local[$0] } }
        let fetched = await fetchFromServer(ids: missing, server: server, maxConcurrent: maxConcurrent)
        let byId = local.merging(Dictionary(fetched.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })) { a, _ in a }
        return ids.compactMap { byId[$0] }
    }

    private static func fetchFromServer(ids: [String], server: ServerConfig, maxConcurrent: Int) async -> [Song] {
        await withTaskGroup(of: (Int, Song?).self) { group in
            var iterator = ids.enumerated().makeIterator()
            for _ in 0..<maxConcurrent {
                guard let (index, id) = iterator.next() else { break }
                group.addTask {
                    let song = try? await SubsonicClient.shared.getSong(server: server, id: id)
                    return (index, song)
                }
            }
            var results = [(Int, Song)]()
            for await (index, song) in group {
                if let song { results.append((index, song)) }
                if let (nextIndex, nextId) = iterator.next() {
                    group.addTask {
                        let song = try? await SubsonicClient.shared.getSong(server: server, id: nextId)
                        return (nextIndex, song)
                    }
                }
            }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    @ViewBuilder
    private func songContextMenu(_ song: Song) -> some View {
        ControlGroup {
            Button { player.playNext(song) } label: {
                Label("Play Next", systemImage: "text.insert")
            }
            Button { player.addToQueue(song) } label: {
                Label("Add to Queue", systemImage: "text.append")
            }
        }
        .controlGroupStyle(.compactMenu)
        if let albumId = song.albumId {
            Button { player.pendingAlbumId = albumId } label: {
                Label("Go to Album", systemImage: "square.stack")
            }
        }
        GoToArtistItems(credits: song.artists, artistId: song.artistId)
        Divider()
        Button { toggleStar(song) } label: {
            Label(song.isStarred ? "Unfavorite" : "Favorite",
                  systemImage: song.isStarred ? "heart.slash" : "heart")
        }
        Button { addingToPlaylist = song } label: {
            Label("Add to Playlist", systemImage: "text.badge.plus")
        }
    }

    private func toggleStar(_ song: Song) {
        guard let server = serverManager.currentServer else { return }
        Task {
            if song.isStarred {
                try? await SubsonicClient.shared.unstar(server: server, id: song.id)
            } else {
                try? await SubsonicClient.shared.star(server: server, id: song.id)
            }
        }
    }

    private func formatDuration(_ seconds: Int) -> String {
        let m = seconds / 60
        let s = seconds % 60
        return String(format: "%d:%02d", m, s)
    }
}


/// Applies `.searchable` only when the Home search bar is enabled in settings.


extension Notification.Name {
    static let homeTabReselected = Notification.Name("homeTabReselected")
}

extension EnvironmentValues {
    /// Whether Home shows its first page: a tap on the tab from a pushed page only goes back.
    @Entry var homeAtRoot = true
}

/// A Home shelf: scrolls sideways, and goes back to its first item when the Home tab is
/// tapped again, as the page itself goes back to the top.
private struct HomeShelfScroll<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var position = ScrollPosition(edge: .leading)
    @Environment(\.homeAtRoot) private var atRoot

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) { content }
            .scrollPosition($position)
            .onReceive(NotificationCenter.default.publisher(for: .homeTabReselected)) { _ in
                // Only from Home's first page: coming back from a mix leaves the shelf where it was.
                guard atRoot else { return }
                withAnimation(.smooth) { position.scrollTo(edge: .leading) }
            }
    }
}

/// Home's note while the library is read for the first time: how far along, and why it
/// is worth the wait. Gone once the index is built.
private struct LibraryReadingCard: View {
    @State private var building = LibraryIndex.shared.building
    /// Folded down to one line, and kept folded until unfolded.
    @AppStorage("libraryCardFolded") private var folded = false

    var body: some View {
        Group {
            if let building, folded {
                // The reading goes on behind; a tap brings the card back.
                Button { withAnimation(.smooth) { folded = false } } label: {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Getting your library ready").font(.footnote.weight(.semibold))
                        if building.total > 0 {
                            Text(verbatim: "\(building.loaded * 100 / max(building.total, 1)) %")
                                .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(.white.opacity(0.06), in: Capsule())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .transition(.opacity)
            } else if let building {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Getting your library ready").font(.subheadline.weight(.semibold))
                        Spacer()
                        if building.total > 0 {
                            Text(verbatim: "\(building.loaded.formatted()) / \(building.total.formatted())")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        Button { withAnimation(.smooth) { folded = true } } label: {
                            Image(systemName: "chevron.up")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 32, height: 32)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Hide"))
                        .padding(.vertical, -8)
                        .padding(.trailing, -6)
                    }
                    if building.total > 0 {
                        ProgressView(value: Double(min(building.loaded, building.total)), total: Double(building.total))
                    } else {
                        ProgressView().frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Text("Once it's read, pages and search open instantly.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(14)
                .background(.white.opacity(0.06), in: .rect(cornerRadius: 14))
                .padding(.horizontal, 16)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.3), value: building == nil)
        .onReceive(NotificationCenter.default.publisher(for: .libraryIndexBuilding)) { _ in
            building = LibraryIndex.shared.building
        }
    }
}

/// The year's Wrapped, waiting at the top right of Home through its season: it moves until
/// it has been opened, then stays there, still, until the season ends.
private struct WrappedGiftButton: View {
    let period: WrappedPeriod
    let open: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(WrappedAvailability.openedSeasonKey) private var openedSeason = ""
    @State private var breathing = false

    private var unopened: Bool { openedSeason != period.title }

    var body: some View {
        Button {
            openedSeason = period.title
            open()
        } label: {
            Image(systemName: "gift.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.primary)
                // Three wiggles and three breaths, then still: running forever on Home, the
                // pair kept the screen redrawing for as long as the page was open.
                .symbolEffect(.wiggle, options: .repeat(.periodic(3, delay: 2.5)),
                              isActive: unopened && !reduceMotion)
                .frame(width: 44, height: 44)
                // Until it is opened: a halo of its colour breathing behind it, and a dot.
                .background {
                    if unopened {
                        Circle().fill(Color.primary.opacity(breathing ? 0.22 : 0.08))
                            .frame(width: 40, height: 40)
                            .scaleEffect(breathing ? 1.12 : 0.9)
                            .blur(radius: 4)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if unopened {
                        Circle().fill(.red).frame(width: 9, height: 9)
                            .overlay(Circle().stroke(.background, lineWidth: 1.5))
                            .offset(x: -6, y: 7)
                    }
                }
                .contentShape(Rectangle())
        }
        .onAppear {
            guard unopened, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.4).repeatCount(5, autoreverses: true)) { breathing = true }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Your \(period.title) Wrapped"))
    }
}

/// Until the season's Wrapped is first opened: the way in, at the top of Home. After
/// that, only the gift stays, until the season ends.
private struct WrappedBanner: View {
    let period: WrappedPeriod
    let open: () -> Void
    let hide: () -> Void
    /// Its colours hold still after ten seconds, as the page's glow does.
    @State private var still = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: period.title).font(WrappedFont.title(46))
                        Text("Wrapped").font(WrappedFont.wide(20))
                    }
                    .textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.6)
                    Text("Your year in music is ready")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                        .lineLimit(2).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill").font(.title3).foregroundStyle(.black)
                    .frame(width: 50, height: 50).background(.white, in: Circle())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.vertical, 14)
            .background { AuraMeshView(left: [0.08, 0.95, 0.62], right: [0.83, 0.55, 0.02], paused: still) }
            .task {
                still = false
                try? await Task.sleep(for: .seconds(10))
                if !Task.isCancelled { still = true }
            }
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .contentShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            Button(action: hide) {
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Color(white: 0.2), in: Circle())
                    .overlay(Circle().stroke(.background, lineWidth: 2))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .offset(x: 12, y: -12)
            .accessibilityLabel(Text("Close"))
        }
    }
}

extension WrappedPeriod: Identifiable {
    var id: String { title }
}

/// Nonstop sits on the Made For You shelf as a mix, its cover led by an artist you like, but
/// plays at a tap instead of opening a page.
struct NonstopCard: View {
    let mix: Mix
    let size: CGFloat
    let cornerRadius: CGFloat
    @Environment(AudioPlayer.self) private var player

    var body: some View {
        Button {
            // Already playing: a tap opens it rather than starting over.
            if player.isNonstop {
                // Paused, or brought back after a relaunch: it plays on.
                if !player.isPlaying { player.play() }
                player.isShowingNowPlaying = true
            } else {
                player.nonstopCoverArtists = mix.coverArtists ?? CoverArtists.ranked(mix.songs)
                Task { await player.startNonstop(liked: mix.songs) }
            }
        } label: {
            EditorialMixCover(mix: mix, size: size, cornerRadius: cornerRadius)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Nonstop"))
        .accessibilityValue(player.isNonstop ? Text("Now Playing") : Text(""))
        .accessibilityHint(Text("Plays songs you like, songs near them and songs you haven't heard, without end"))
    }
}
