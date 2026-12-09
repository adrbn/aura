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
    @AppStorage("wrappedAnnouncedSeason") private var announcedSeason = ""
    @State private var announcing: WrappedPeriod?
    @State private var songCount: Int = 0
    @State private var albumCount: Int = 0
    @State private var playlistCount: Int = 0
    @State private var hasLoadedOnce = false
    @State private var lastLoadedAt: Date?
    @State private var recentSongsShowGrid = false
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
        if Shot.name != nil { return "Home" }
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
                        }
                        .frame(maxHeight: .infinity)
                    } else {
                        ScrollView {
                            homeContent
                        }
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
            .auraSettledNavigationDestination(for: Playlist.self) { PlaylistDetailView(playlistId: $0.id) }
            .auraSettledNavigationDestination(for: Mix.self) { MixDetailView(mix: $0) }
            .opensLinks($navPath)
            .fullScreenCover(item: $announcing) { season in
                WrappedAnnouncement(period: season) { open in
                    announcing = nil
                    if open { navPath.append(HomeRoute.wrapped(season)) }
                }
            }
            .task {
                guard let season = WrappedAvailability.season(), announcedSeason != season.title,
                      UserDefaults.standard.string(forKey: WrappedAvailability.openedSeasonKey) != season.title else { return }
                try? await Task.sleep(for: .seconds(1.2))
                guard !Task.isCancelled else { return }
                announcedSeason = season.title
                announcing = season
            }
            .auraSettledNavigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .albumList(let title, let listType):
                    AlbumsFullListView(title: title, listType: listType)
                case .starredSongs:
                    SongsListView(title: "Favorite Songs", fetchType: .starred)
                case .recentlyPlayedSongs:
                    RecentlyPlayedSongsView()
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
        .onChange(of: player.pendingWrappedPeriod) { _, period in
            // Tapping the "Wrapped • …" source on Now Playing brings us here.
            guard let period else { return }
            player.pendingWrappedPeriod = nil
            if !navPath.isEmpty { navPath = NavigationPath() }
            Task { @MainActor in
                // Push once Now Playing has finished dismissing — otherwise the root
                // flashes and a second copy stacks behind it.
                try? await Task.sleep(for: .milliseconds(250))
                navPath.append(HomeRoute.wrapped(period))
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
        .onChange(of: serverManager.currentServer?.id) { _, newId in
            // Server switched: clear the previous server's content immediately, then show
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
                            WrappedGiftButton(period: season) { navPath.append(HomeRoute.wrapped(season)) }
                        }
                    }
                        .padding(.horizontal, 16)
                        .padding(.top, Pad.titleTop)
                        .padding(.bottom, Pad.titleBottom - 8)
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
                }

                ForEach(appSettings.homeSectionOrder) { section in
                    homeSection(for: section)
                        .scrollEnter()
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

    /// Nonstop sits on the shelf as a mix, its cover led by an artist you like, but plays
    /// at a tap instead of opening a page.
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
                                EditorialMixCover(mix: mix, size: coverSize, cornerRadius: Self.coverRadius)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Nonstop"))
                            .accessibilityValue(player.isNonstop ? Text("Now Playing") : Text(""))
                            .accessibilityHint(Text("Plays songs you like, songs near them and songs you haven't heard, without end"))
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
                                    if let idx = player.queue.firstIndex(where: { $0.id == song.id }) {
                                        player.playSong(song, fromQueue: player.queue, startIndex: idx, source: .queue)
                                    }
                                } label: {
                                    VStack(spacing: 6) {
                                        CoverArtImage(coverArt: song.coverArt, size: coverSize, cornerRadius: Self.coverRadius)
                                        Text(song.title)
                                            .font(.caption.weight(.medium))
                                            .lineLimit(1)
                                        Text(song.artist ?? String(localized: "Unknown"))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    .frame(width: coverSize)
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
                        AlbumCardView(album: album, size: coverSize)
                            .transition(.asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .opacity
                            ))
                    }
                }.padding(.horizontal, 16)
            }
            .frame(height: albumRowHeight)
        }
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
    static let coverRadius: CGFloat = 12

    private func sectionHeader(_ title: String) -> some View {
        HStack {
            Text(LocalizedStringKey(title)).font(Self.sectionFont)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            Spacer()
        }.padding(.horizontal)
    }

    private func songCard(_ song: Song, fromQueue queue: [Song]? = nil, index: Int? = nil, source: PlaybackSource? = nil) -> some View {
        Button {
            let q = queue ?? starredSongs
            let idx = index ?? starredSongs.firstIndex(where: { $0.id == song.id }) ?? 0
            let playSource = source ?? .favorites
            player.playSong(song, fromQueue: q, startIndex: idx, source: playSource)
        } label: {
            HStack(spacing: 12) {
                CoverArtImage(coverArt: song.coverArt, size: 50 * Pad.scale, cornerRadius: 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(.subheadline.weight(.medium)).lineLimit(1)
                    Text(song.artist ?? String(localized: "Unknown Artist")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if song.isStarred {
                    Image(systemName: "heart.fill").font(.caption).foregroundStyle(accentColor)
                }
            }
            .frame(width: 220 * Pad.scale, alignment: .leading)
            .padding(.trailing, 12)
        }
        .buttonStyle(.plain)
        .contextMenu {
            songContextMenu(song)
        }
    }

    private var recentlyPlayedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                NavigationLink(value: HomeRoute.recentlyPlayedSongs) {
                    sectionHeader("Recently Played")
                }
                .buttonStyle(.plain)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        recentSongsShowGrid.toggle()
                    }
                } label: {
                    Image(systemName: recentSongsShowGrid ? "list.bullet" : "square.grid.2x2")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.trailing)
            }

            if recentSongsShowGrid {
                HomeShelfScroll {
                    LazyHStack(spacing: 0) {
                        ForEach(Array(recentSongs.prefix(30).enumerated()), id: \.element.id) { index, song in
                            songCard(song, fromQueue: recentSongs, index: index, source: .recentlyPlayed)
                        }
                    }.padding(.horizontal)
                }
            } else {
                let songsToShow = Array(recentSongs.prefix(8))
                let rowHeight = 50 + appSettings.listDensity.verticalPadding * 2 + 2
                List {
                    ForEach(Array(songsToShow.enumerated()), id: \.element.id) { index, song in
                        SongRowView(song: song) {
                            player.playSong(song, fromQueue: recentSongs, startIndex: index, source: .recentlyPlayed)
                        }
                        .listRowInsets(EdgeInsets(
                            top: appSettings.listDensity.verticalPadding,
                            leading: 16,
                            bottom: appSettings.listDensity.verticalPadding,
                            trailing: 16
                        ))
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDisabled(true)
                .frame(height: CGFloat(songsToShow.count) * rowHeight)
            }
        }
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
        starredSongs = cache.starredSongs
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
        ArtworkCache.shared.prefetch(coverArtIds: starredArtists.compactMap(\.coverArt), pointSize: 44)
        ArtworkCache.shared.prefetch(coverArtIds: recentSongs.compactMap(\.coverArt), pointSize: 50)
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
            let (f, n, rand, s, pl, scan, totalAlbums) = try await (frequent, newest, random, starred, playlists, scanStatus, albumTotal)
            await MainActor.run {
                let update = {
                    frequentAlbums = Album.frequentLately(f, count: 25); newestAlbums = n
                    randomAlbums = rand; starredSongs = s.song ?? []; starredArtists = s.artist ?? []
                    songCount = scan.count ?? 0
                    albumCount = totalAlbums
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
        Button { player.playNext(song) } label: {
            Label("Play Next", systemImage: "text.insert")
        }
        Button { player.addToQueue(song) } label: {
            Label("Add to Queue", systemImage: "text.append")
        }
        Divider()
        Button { addingToPlaylist = song } label: {
            Label("Add to Playlist", systemImage: "text.badge.plus")
        }
        Button { toggleStar(song) } label: {
            Label(song.isStarred ? "Unfavorite" : "Favorite",
                  systemImage: song.isStarred ? "heart.slash" : "heart")
        }
        if let albumId = song.albumId {
            Button { player.pendingAlbumId = albumId } label: {
                Label("Go to Album", systemImage: "square.stack")
            }
        }
        if let artistId = song.artistId {
            Button { player.pendingArtistId = artistId } label: {
                Label("Go to Artist", systemImage: "person")
            }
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

/// A Home shelf: scrolls sideways, and goes back to its first item when the Home tab is
/// tapped again, as the page itself goes back to the top.
private struct HomeShelfScroll<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var position = ScrollPosition(edge: .leading)

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) { content }
            .scrollPosition($position)
            .onReceive(NotificationCenter.default.publisher(for: .homeTabReselected)) { _ in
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
    @Environment(\.appAccentColor) private var accentColor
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
                .foregroundStyle(accentColor)
                .symbolEffect(.wiggle, options: .repeat(.periodic(delay: 2.5)),
                              isActive: unopened && !reduceMotion)
                .frame(width: 44, height: 44)
                // Until it is opened: a halo of its colour breathing behind it, and a dot.
                .background {
                    if unopened {
                        Circle().fill(accentColor.opacity(breathing ? 0.28 : 0.12))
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
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { breathing = true }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Your \(period.title) Wrapped"))
    }
}

/// Once, on the first launch of the season: the year's Wrapped is out. The light of the
/// story, the year counting up to itself, and the way in.
private struct WrappedAnnouncement: View {
    let period: WrappedPeriod
    let done: (_ open: Bool) -> Void
    @State private var shown = 0
    @State private var popped = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var year: Int { if case .year(let y) = period { y } else { 0 } }

    var body: some View {
        ZStack {
            AuraMeshView(left: [0.08, 0.95, 0.62], right: [0.83, 0.55, 0.02]).ignoresSafeArea()
            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer()
                Image("LaunchGlyph").resizable().scaledToFit().frame(width: 64, height: 64)
                    .scaleEffect(popped ? 1 : 0.2)
                    .rotationEffect(.degrees(popped ? 0 : -30))
                    .opacity(popped ? 1 : 0)
                Text(verbatim: "\(shown)")
                    .font(AppTypography.display(120, relativeTo: .largeTitle))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(shown)))
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .padding(.top, 20)
                Text("Wrapped").font(AppTypography.display(44, relativeTo: .largeTitle))
                    .riseIn(1.3)
                Text("Your year in music is ready: a story to tap through, games to play, and your aura to share.")
                    .font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .padding(.top, 16)
                    .riseIn(1.6)
                Spacer()
                VStack(spacing: 14) {
                    Button { done(true) } label: {
                        Label("Open My Wrapped", systemImage: "play.fill")
                            .font(.headline).foregroundStyle(.black)
                            .frame(maxWidth: .infinity).padding(.vertical, 16)
                            .background(.white, in: Capsule())
                    }
                    Button("Later") { done(false) }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
                        .frame(height: 44)
                }
                .riseIn(2)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 32).padding(.bottom, 8)
        }
        .preferredColorScheme(.dark)
        .task {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.6)) { popped = true }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            guard !reduceMotion else { shown = year; return }
            // The year counts up the last few years to itself, slowing as it lands.
            let from = year - 12
            for (i, y) in (from...year).enumerated() {
                try? await Task.sleep(for: .milliseconds(60 + i * i * 4))
                withAnimation(.snappy(duration: 0.25)) { shown = y }
                UISelectionFeedbackGenerator().selectionChanged()
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }
}

extension WrappedPeriod: Identifiable {
    var id: String { title }
}
