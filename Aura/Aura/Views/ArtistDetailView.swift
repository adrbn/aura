import SwiftUI
import PhotosUI
import CryptoKit

struct ArtistDetailView: View {
    let artistId: String
    var artistName: String? = nil   // Optional pre-known name to show immediately
    var coverArt: String? = nil     // Optional pre-known coverArt

    @Environment(ServerManager.self) private var serverManager
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @AppStorage(ArtistSection.key) private var sectionOrder = ""
    @State private var artist: ArtistWithAlbums?
    @State private var topSongs: [Song] = []
    /// Albums credited to this artist by NAME (merges collaboration albums the server
    /// files under separate combined-artist entries). See `loadArtist()`.
    @State private var albums: [Album] = []
    @State private var isLoading = true
    @State private var isStarred = false
    @State private var artistImageURL: URL?
    @State private var bio: String?
    @State private var bioPage: URL?
    /// Moves once the right photo took the place of a namesake's: the hero then reads it.
    @State private var photoVersion = 0
    @State private var showAbout = false
    @State private var selectedAlbumId: String?
    @State private var isDownloadingAll = false
    @State private var downloadedAlbumIds: Set<String> = []
    /// What the hero needs from scrolling, and nothing more: the value only changes while
    /// the list is pulled past its top or when the title crosses its threshold, so an
    /// ordinary scroll does not re-render the whole page on every frame.
    @State private var heroScroll = ArtistHeroScroll()
    @State private var pageTint: UIColor?
    /// Artists like this one that the server holds, under the About.
    @State private var similar: [Artist] = []

    private var allAlbumsDownloaded: Bool {
        guard !albums.isEmpty else { return false }
        return albums.allSatisfy { downloadedAlbumIds.contains($0.id) }
    }

    /// Name to display — use fetched artist name, fall back to pre-known name
    private var displayName: String {
        // A name handed in from a song can be its whole credit ("A • B"): the lead artist
        // until the server's own name arrives.
        artist?.name ?? artistName?.components(separatedBy: " • ").first ?? ""
    }

    var body: some View {
        #if os(iOS)
        if let imported = ImportedLibrary.artist(artistId) {
            OfflineArtistDetailView(artist: imported)
        } else {
            serverPage
        }
        #else
        serverPage
        #endif
    }

    private var serverPage: some View {
        List {
            // The portrait, its name and a round Play, as Apple Music opens an artist.
            ArtistHero(
                coverArt: artist?.coverArt ?? coverArt,
                artistImageURL: artistImageURL,
                name: displayName,
                stretch: heroScroll.stretch,
                page: pageColor,
                onTap: { showAbout = true },
                onPlay: topSongs.isEmpty ? nil : {
                    // This artist already on: pause or go on, as a Play button does.
                    if player.currentSong?.artistId == artistId {
                        player.togglePlayPause()
                    } else {
                        player.playSong(topSongs[0], fromQueue: topSongs, startIndex: 0,
                                        source: .artist(id: artistId, name: displayName))
                    }
                },
                isPlaying: player.isPlaying && player.currentSong?.artistId == artistId,
                onImage: readTint,
                actions: AnyView(actionRow)
            )
            .id(photoVersion)
            .frame(maxWidth: .infinity)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            ForEach(ArtistSection.shown(sectionOrder)) { section($0) }

            ListEndSpacer()
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
        .followsFetchCard()
        .artistHeroPage($heroScroll, title: displayName, page: pageColor, tinted: tint != nil)
        .environment(\.appAccentColor, highlight)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { toggleArtistStar() } label: {
                    // Filled in the app's accent, so a liked artist reads at a glance.
                    Image(systemName: isStarred ? "heart.fill" : "heart")
                        .fontWeight(.semibold)
                        .foregroundStyle(isStarred ? AppSettings.shared.activeTheme.accentColor : .white)
                }
                .disabled(artist == nil)
            }
        }
        .auraSettledNavigationDestination(item: $selectedAlbumId) { albumId in
            AlbumDetailView(albumId: albumId)
        }
        .navigationDestination(isPresented: $showAbout) {
            ArtistAboutView(name: displayName, coverArt: artist?.coverArt ?? coverArt,
                            artistImageURL: artistImageURL, bio: bio, bioPage: bioPage,
                            plays: albums.isEmpty ? nil : albums.compactMap(\.playCount).reduce(0, +),
                            albumCount: albums.count, songCount: topSongs.count)
        }
        .task { await loadArtist() }
    }

    /// One of the page's sections, in the order chosen in Settings.
    @ViewBuilder private func section(_ section: ArtistSection) -> some View {
        switch section {
        case .topSongs:
            if isLoading && topSongs.isEmpty {
                sectionTitle("Top Songs")
                ForEach(0..<4, id: \.self) { _ in
                    SkeletonSongRow()
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                }
            } else if !topSongs.isEmpty {
                topSongsTitle
                ForEach(Array(topSongs.prefix(5).enumerated()), id: \.element.id) { index, song in
                    SongRowView(song: song, showArtist: song.artistId != artistId && song.involves(artistId), scrollsTitle: true) {
                        player.playSong(song, fromQueue: topSongs, startIndex: index,
                                        source: .artist(id: artistId, name: displayName))
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }
            }
        case .concerts:
            ConcertsSection(artistName: displayName)
        case .latestRelease:
            if let latest = latestRelease {
                sectionTitle("Latest Release")
                LatestReleaseCard(album: latest) { selectedAlbumId = latest.id }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            }
        // Full albums and the singles and EPs apart, as Apple Music splits them.
        case .albums:
            let longPlays = albums.filter { !$0.isSingleOrEP }
            if !longPlays.isEmpty { albumRow("Albums", longPlays) }
        case .singles:
            let shortPlays = albums.filter(\.isSingleOrEP)
            if !shortPlays.isEmpty { albumRow("Singles & EPs", shortPlays) }
        case .about:
            if let bio { AboutSection(text: bio, page: bioPage) }
        case .similar:
            if !similar.isEmpty { SimilarArtistsRow(artists: similar) }
        }
    }

    // MARK: Page colour

    /// The photo's colour, darkened for white type, kept per artist so the page reopens in it.
    @MainActor private static var tints: [String: UIColor] = [:]

    private var tint: UIColor? { pageTint ?? Self.tints[artistId] }

    private var pageColor: Color { tint.map { Color(uiColor: $0) } ?? Color.themeBg }

    /// What the app's accent would mark, in a light shade of the page's own hue.
    private var highlight: Color { CoverHeroKit.highlight(on: tint) ?? accentColor }

    private func readTint(_ image: UIImage) {
        guard tint == nil else { return }
        let id = artistId
        Task {
            let color = await Task.detached(priority: .userInitiated) {
                FaceFraming.upright(image).map { PageTint.underWhite(PageTint.pageColor(in: $0)) }
            }.value
            guard let color else { return }
            Self.tints[id] = color
            withAnimation(.easeOut(duration: 0.35)) { pageTint = color }
        }
    }

    // MARK: Sections

    /// Shuffle and Instant Mix under the photo, the round Play sitting on it.
    private var actionRow: some View {
        HStack(spacing: 10) {
            pill("Shuffle", "shuffle") {
                player.playShuffled(topSongs, source: .artist(id: artistId, name: displayName))
            }
            pill("Instant Mix", "wand.and.stars") {
                if let name = artist?.name {
                    player.startArtistInstantMix(artistId: artistId, artistName: name, topSongs: topSongs)
                }
            }
            Button {
                if !allAlbumsDownloaded { downloadAllAlbums() }
            } label: {
                Group {
                    if isDownloadingAll {
                        ProgressView().tint(.white)
                    } else {
                        // A green tick once every album is here.
                        Image(systemName: allAlbumsDownloaded ? "checkmark" : "arrow.down")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(allAlbumsDownloaded ? .green : .white)
                    }
                }
                .frame(width: 40, height: 40)
                .background(.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(.borderless)
            .disabled(albums.isEmpty || isDownloadingAll)
            .accessibilityLabel(Text("Download All Songs"))
        }
        .disabled(topSongs.isEmpty)
        .opacity(topSongs.isEmpty ? 0.5 : 1)
    }

    private func pill(_ title: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // Not a Label: in a list row it keeps a wide column for its icon, and "Mix instantané"
            // touched the pill's ends.
            HStack(spacing: 7) {
                Image(systemName: symbol)
                Text(title).lineLimit(1).minimumScaleFactor(0.6)
            }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(.white.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.borderless)
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.title2.bold())
            .lineLimit(1).minimumScaleFactor(0.7)
            .scrollEnter()
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 22, leading: 16, bottom: 8, trailing: 16))
    }

    /// "Top Songs ›", the whole list a tap away.
    private var topSongsTitle: some View {
        // The link sits behind the title: in a list it would add its own chevron at the far edge.
        HStack(spacing: 4) {
            Text("Top Songs").font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.7)
            Image(systemName: "chevron.right").font(.headline).foregroundStyle(.secondary)
        }
        .background {
            auraNavigationLink {
                ArtistAllSongsView(artistName: displayName, songs: topSongs)
            } label: { EmptyView() }
            .opacity(0)
        }
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 22, leading: 16, bottom: 8, trailing: 16))
    }

    /// The newest release, given a card of its own once there is more than one.
    private var latestRelease: Album? {
        guard albums.count > 1 else { return nil }
        return albums.first
    }

    private func albumRow(_ title: LocalizedStringKey, _ albums: [Album]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title2.bold())
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 16)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(albums) { album in
                        Button { selectedAlbumId = album.id } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                CoverArtImage(coverArt: album.coverArt, size: 150 * Pad.scale, cornerRadius: 10,
                                              placeholderName: album.name, placeholderKind: .album)
                                MarqueeText(text: album.name, font: .caption.weight(.medium), alignment: .leading)
                                Text(album.year.map(String.init) ?? " ")
                                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .frame(width: 150 * Pad.scale)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { AlbumMenu(album: album) }
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.top, 22)
        .scrollEnter()
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }

    /// What this session last showed of each artist, photo and heart included, so a
    /// reopened page comes back whole at once while the server is asked again.
    private struct Shown {
        var artist: ArtistWithAlbums, topSongs: [Song], albums: [Album], isStarred: Bool, imageURL: URL?, bio: String?
        var bioPage: URL?
        var similar: [Artist] = []
    }
    @MainActor private static var shown: [String: Shown] = [:]

    private func loadArtist() async {
        guard let server = serverManager.currentServer else { return }
        if artist == nil, let last = Self.shown[artistId] {
            artist = last.artist
            topSongs = last.topSongs
            albums = last.albums
            isStarred = last.isStarred
            artistImageURL = last.imageURL
            bio = last.bio
            bioPage = last.bioPage
            similar = last.similar
            isLoading = false
        }
        // Drawn from the phone at once; the server's answers below replace it.
        if artist == nil, let local = LibraryIndex.shared.artist(artistId) {
            artist = local.artist
            albums = local.albums
            topSongs = local.songs
            isStarred = local.isStarred
            if let url = local.artist.artistImageUrl, !url.isEmpty { artistImageURL = URL(string: url) }
        }
        do {
            // Fetch artist first — immediately show basic info
            let result = try await SubsonicClient.shared.getArtist(server: server, id: artistId)

            guard !Task.isCancelled else { return }
            await MainActor.run {
                artist = result
            }

            // Fetch starred status, top songs, and image in parallel
            async let starredFetch = SubsonicClient.shared.getStarred2(server: server)
            async let songsFetch = SubsonicClient.shared.getTopSongs(server: server, artistName: result.name)

            let starred = try await starredFetch
            let artistStarred = starred.artist?.contains(where: { $0.id == artistId }) ?? false
            let songs = try await songsFetch

            // Fetch artist info for the image URL
            var imageURL: URL? = nil
            var biography: String? = nil
            var alike: [Artist] = []
            if let info = try? await SubsonicClient.shared.getArtistInfo2(server: server, id: artistId, count: 12) {
                biography = AboutSection.clean(info.biography)
                // Only those the server holds, round photos at the foot of the page.
                alike = (info.similarArtist ?? []).map {
                    Artist(id: $0.id, name: $0.name, coverArt: $0.coverArt ?? "ar-\($0.id)", albumCount: $0.albumCount,
                           starred: nil, artistImageUrl: nil, playCount: nil)
                }
                if let urlStr = info.largeImageUrl ?? info.mediumImageUrl, !urlStr.isEmpty {
                    imageURL = URL(string: urlStr)
                }
            }
            if imageURL == nil, let urlStr = result.artistImageUrl, !urlStr.isEmpty {
                imageURL = URL(string: urlStr)
            }

            // Load ALL of this artist's songs AND albums by NAME. The server files
            // multi-artist credits ("Avicii, CAZZETTE") under a separate combined-artist
            // entry, so getArtist(id) alone misses those collaboration albums/songs.
            // Aggregating by name re-unites everything under the canonical artist.
            var allArtistSongs: [Song] = songs
            var allAlbums = result.album ?? []
            let existingIds = Set(songs.map { $0.id })
            var existingAlbumIds = Set(allAlbums.map { $0.id })
            if let moreResults = try? await SubsonicClient.shared.search3(
                server: server, query: result.name, artistCount: 0, albumCount: 100, songCount: 200
            ) {
                for song in moreResults.song ?? [] {
                    if !existingIds.contains(song.id) && (song.artistId == artistId || credits(song.artist, result.name)) {
                        allArtistSongs.append(song)
                    }
                }
                // A composer or producer who sings nothing: the songs they had a hand in,
                // where the page was empty.
                if allArtistSongs.isEmpty { allArtistSongs = (moreResults.song ?? []).filter { $0.involves(artistId) } }
                for album in moreResults.album ?? [] {
                    if !existingAlbumIds.contains(album.id),
                       credits(album.artist, result.name) {
                        allAlbums.append(album)
                        existingAlbumIds.insert(album.id)
                    }
                }
            }

            guard !Task.isCancelled else { return }

            await MainActor.run {
                isStarred = artistStarred
                topSongs = Song.rankedTopSongs(allArtistSongs, popularCount: songs.count)
                // Newest → oldest (albums without a year sink to the bottom).
                albums = allAlbums.sorted { ($0.year ?? 0) > ($1.year ?? 0) }
                artistImageURL = imageURL
                similar = alike
                isLoading = false
                // Already known for the artist the server took: its words are theirs.
                if bio == nil, ArtistIdentity.known(result.name)?.isObvious == true { bio = biography }
                Self.shown[artistId] = Shown(artist: result, topSongs: topSongs, albums: albums,
                                             isStarred: artistStarred, imageURL: imageURL, bio: bio, bioPage: bioPage,
                                             similar: alike)
            }

            // Then who this really is: Wikipedia's words, and the right photo when the server
            // took a namesake. The server's own words wait for that answer.
            let match = await ArtistIdentity.match(name: result.name, titles: allAlbums.map(\.name) + allArtistSongs.map(\.title))
            guard !Task.isCancelled else { return }
            if let match, await ArtistIdentity.repairPhoto(result.coverArt ?? coverArt, of: result.name, match) { photoVersion += 1 }
            var wikipedia: ArtistIdentity.Biography?
            if let match { wikipedia = await ArtistIdentity.biography(deezerId: match.deezerId) }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                // Without a page, the server's words, unless it took a namesake.
                bio = wikipedia?.text ?? (match?.isObvious == false ? nil : biography)
                bioPage = wikipedia?.page
                Self.shown[artistId]?.bio = bio
                Self.shown[artistId]?.bioPage = bioPage
            }
        } catch {
            AppLogger.shared.log("❌ Artist load error: \(error.localizedDescription)")
            await MainActor.run { isLoading = false }
        }
    }

    private func downloadAllAlbums() {
        guard !albums.isEmpty, let server = serverManager.currentServer else { return }
        isDownloadingAll = true
        // Fresh batch — clear any prior Pause/Stop All before starting.
        DownloadManager.shared.isHalted = false
        Task {
            for album in albums {
                // Stop All / Pause All halts the whole multi-album batch, not just one album.
                if DownloadManager.shared.isHalted { break }
                guard let detail = try? await SubsonicClient.shared.getAlbum(server: server, id: album.id),
                      let songs = detail.song, !songs.isEmpty else { continue }
                // isBatchStart: false — this batch is already managed here, so individual
                // albums must not clear an in-progress halt.
                await DownloadManager.shared.downloadAlbum(songs, groupId: album.id, name: album.name, isBatchStart: false)
                await MainActor.run { downloadedAlbumIds.insert(album.id) }
            }
            await MainActor.run { isDownloadingAll = false }
        }
    }

    private func toggleArtistStar() {
        guard let server = serverManager.currentServer else { return }
        Task {
            if isStarred {
                try? await SubsonicClient.shared.unstar(server: server, id: artistId)
            } else {
                try? await SubsonicClient.shared.star(server: server, id: artistId)
            }
            await MainActor.run {
                isStarred.toggle()
                Self.shown[artistId]?.isStarred = isStarred
            }
        }
    }
}

struct ArtistAllSongsView: View {
    let artistName: String
    let songs: [Song]
    @Environment(AudioPlayer.self) private var player
    @State private var query = ""
    /// Most played first, as handed in, or newest release first.
    @State private var byRelease = false

    /// Newest year first; within a year, the album's own order.
    private var ordered: [Song] {
        guard byRelease else { return songs }
        return songs.enumerated().sorted { a, b in
            let ya = a.element.year ?? 0, yb = b.element.year ?? 0
            if ya != yb { return ya > yb }
            let aa = a.element.album ?? "", ab = b.element.album ?? ""
            if aa != ab { return aa < ab }
            let ta = a.element.track ?? 0, tb = b.element.track ?? 0
            return ta == tb ? a.offset < b.offset : ta < tb
        }.map(\.element)
    }

    var body: some View {
        let songs = ordered
        let matches = FindInSongs.matches(songs, query)
        List {
            ForEach(matches, id: \.song.id) { found in
                let index = found.index, song = found.song
                SongRowView(song: song, showArtist: false, scrollsTitle: true) {
                    player.playSong(song, fromQueue: songs, startIndex: index, source: .artist(id: "", name: artistName))
                }
                .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding,
                                          leading: 16,
                                          bottom: AppSettings.shared.listDensity.verticalPadding,
                                          trailing: 16))
            }
            if !query.isEmpty, matches.isEmpty {
                FindInSongsEmpty(query: query)
            }
            ListEndSpacer()
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .followsFetchCard()
        .scrollContentBackground(.hidden)
        .background(Color.themeBg)
        .scrollIndicators(.hidden)
        .findInSongs($query, count: songs.count)
        .navigationTitle("Songs by \(artistName)")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort By", selection: $byRelease) {
                        Text("Most Played").tag(false)
                        Text("Release Date").tag(true)
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .tint(.primary)
            }
        }
    }
}

// MARK: - Artist hero

/// Where the artist page's list is, as far as its hero cares: changes only when the list
/// is pulled past its top or when the title crosses its threshold, so an ordinary scroll
/// does not re-render the whole page on every frame.
struct ArtistHeroScroll: Equatable {
    var stretch: CGFloat = 0
    var showsTitle = false
}

/// An artist page in its photo's colour: dark type rules, the bottom bar in the same colour,
/// and a band of that colour behind the bar once the name is up there.
private struct TintedArtistPage: ViewModifier {
    let page: Color
    let tinted: Bool
    let showsTitle: Bool

    func body(content: Content) -> some View {
        if tinted {
            content
                .overlay(alignment: .top) {
                    LinearGradient(stops: [.init(color: page, location: 0),
                                           .init(color: page, location: 0.7),
                                           .init(color: page.opacity(0), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: TabChrome.windowSafeTop + 56)
                        .ignoresSafeArea(edges: .top)
                        .opacity(showsTitle ? 1 : 0)
                        .animation(.easeOut(duration: 0.2), value: showsTitle)
                        .allowsHitTesting(false)
                }
                .tintsBottomChrome(page)
                .environment(\.colorScheme, .dark)
                .toolbarColorScheme(.dark, for: .navigationBar)
                // The back arrow in white, not the app's accent: on a cover's colour the
                // accent clashed. The page's own buttons already take its colour.
                .tint(.white)
        } else {
            content
        }
    }
}

/// Top songs four to a column, the columns paging sideways with the next one peeking in,
/// as Apple Music lays them out.
/// The newest release: its cover, when it came out, its name and what it is.
struct LatestReleaseCard: View {
    let album: Album
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                CoverArtImage(coverArt: album.coverArt, size: 104, cornerRadius: 10,
                              placeholderName: album.name, placeholderKind: .album)
                VStack(alignment: .leading, spacing: 3) {
                    if let year = album.year {
                        Text(verbatim: String(year))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Text(album.name)
                        .font(.headline)
                        .lineLimit(2)
                    Text(album.isSingleOrEP ? "Single" : "Album")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { AlbumMenu(album: album) }
        .scrollEnter()
    }
}

extension View {
    /// An artist page's list under its hero, online or offline alike.
    func artistHeroPage(_ scroll: Binding<ArtistHeroScroll>, title: String,
                        page: Color = Color.themeBg, tinted: Bool = false) -> some View {
        listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            // The hero runs up under the status bar and the floating buttons, so the list opts
            // out of the top safe area and starts at the very top of the screen — the move the
            // tab roots already make, with no margin put back because the photograph is meant
            // to be there.
            .ignoresSafeArea(.container, edges: .top)
            .contentMargins(.top, 0, for: .scrollContent)
            .onScrollGeometryChange(for: ArtistHeroScroll.self) { geo in
                let y = geo.contentOffset.y + geo.contentInsets.top
                return ArtistHeroScroll(stretch: max(0, -y), showsTitle: y > ArtistHero.height - 90)
            } action: { _, new in
                scroll.wrappedValue = new
            }
            // Our own fade where the songs meet the bar, not the system's edge effect: that one
            // switched itself off part-way down the page, when the bar took the artist's name.
            .auraScrollEdgeEffectHidden(true)
            .background(page.ignoresSafeArea())
            .modifier(TintedArtistPage(page: page, tinted: tinted, showsTitle: scroll.wrappedValue.showsTitle))
            // Once the portrait has scrolled away, the bar says whose page this is.
            .navigationTitle(scroll.wrappedValue.showsTitle ? title : "")
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// The artist's portrait as the top of the page, the way Apple Music opens an artist.
///
/// It runs edge to edge and up under the status bar and the floating buttons. A photograph
/// that starts below the bar reads as a picture placed on a screen; one that starts at the
/// glass reads as the screen itself. Pulled down, it stretches instead of opening a gap
/// above it; at the bottom it dissolves into the page instead of stopping on a line.
///
/// Every layer is a sibling in one `ZStack` with the geometry set here, so what is drawn
/// is exactly what is listed — nothing hangs off a modifier chain inside the image view.
struct ArtistHero: View {
    let coverArt: String?
    let artistImageURL: URL?
    let name: String
    /// How far the list is pulled past its top, in points. Zero at rest.
    let stretch: CGFloat
    /// The colour the photo dissolves into: the page's own once it is read from the photo.
    var page: Color = Color.themeBg
    /// Opens the artist's About page, from the photo or the name.
    var onTap: (() -> Void)? = nil
    /// The round Play at the right of the name, playing the top songs. None while they load.
    var onPlay: (() -> Void)? = nil
    /// The artist is playing: the round button shows Pause.
    var isPlaying = false
    /// Hands out the photo once shown, for the page to take its colour.
    var onImage: ((UIImage) -> Void)? = nil
    /// Buttons laid on the bottom of the photo, under the name. Inside the hero rather than
    /// in a row of their own: between two rows the photo's last line landed on a fraction of
    /// a pixel while scrolling, and the strip of page under it flickered.
    var actions: AnyView? = nil

    @Environment(\.colorScheme) private var colorScheme
    @State private var logo: UIImage?
    @AppStorage(ArtistLogo.versionKey) private var logoVersion = 0

    /// Whether the page the picture dissolves into is dark. Follows `Color.themeBg`,
    /// which is black under the pure-black theme whatever the system appearance.
    private var pageIsDark: Bool {
        colorScheme == .dark || AppSettings.shared.activeTheme.usePureBlack
    }

    /// Height at rest: the status bar, then a portrait close to square — what a face
    /// needs — while still leaving the actions and the first songs on screen.
    static var height: CGFloat { TabChrome.windowSafeTop + 330 }

    /// Where a face belongs: below the clock and the floating buttons, clear of the name.
    /// Press shots put the face in the top fifth; centred, it sat right behind the buttons.
    private static var faceCenterY: CGFloat { TabChrome.windowSafeTop + 135 }

    /// Band at the bottom where the picture fades into the page.
    private static let dissolve: CGFloat = 56
    /// The actions' strip: 10 above the 40-point buttons, as when they had a row of their own.
    private static let actionsBand: CGFloat = 50

    /// Every word mark gets about the same surface, so a wide block (Avicii) no longer
    /// outweighs a square script (Martin Garrix); the caps keep the extremes in bounds.
    private static func logoSize(_ image: UIImage) -> CGSize {
        let aspect = max(0.2, image.size.width / max(1, image.size.height))
        let width = (12_500 * aspect).squareRoot(), height = width / aspect
        let fit = min(1, 260 / width, 104 / height)
        return CGSize(width: width * fit, height: height * fit)
    }

    var body: some View {
        let band = actions == nil ? 0 : Self.actionsBand
        let height = Self.height + band
        let fade = Self.dissolve + band
        ZStack(alignment: .bottomLeading) {
            // The pull grows the header upward, so the face target moves down with it: the
            // photo zooms in as it is pulled, the face riding down with the page.
            ArtistImageView(coverArt: coverArt, artistImageURL: artistImageURL, fillsFrame: true,
                            faceTarget: .init(faceCenterY: stretch + Self.faceCenterY), artistName: name,
                            onTap: onTap, onImage: onImage)
                .frame(maxWidth: .infinity)
                .frame(height: height + stretch)
                .clipped()
                .bleedsUnderSideColumn()

            // Darkens the lower half so the name reads over any photograph — a white
            // press shot as much as a dark one. Not optional: without it, white type on a
            // bright portrait simply disappears.
            LinearGradient(stops: [
                .init(color: .clear, location: 0.35),
                .init(color: .black.opacity(0.6), location: 0.8),
            ], startPoint: .top, endPoint: .bottom)
                .bleedsSideways()
                .allowsHitTesting(false)

            // The dissolve itself: the last band of the picture fades into the page, so
            // there is no bottom edge to see.
            // Solid a little before the edge, so no line of photo is left on it.
            LinearGradient(stops: [.init(color: .clear, location: 0),
                                   .init(color: page, location: 0.85),
                                   .init(color: page, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: fade)
                .bleedsSideways()
                .frame(maxHeight: .infinity, alignment: .bottom)
                .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 4) {
                // Kept from an earlier visit: there from the first frame, not after the name.
                if let logo = logo ?? ArtistLogo.cached(for: name) {
                    // The artist's own word mark, in the white the name would be in.
                    Image(uiImage: logo)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(.white)
                        .frame(width: Self.logoSize(logo).width, height: Self.logoSize(logo).height)
                        .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
                        .padding(.bottom, 4)
                        .accessibilityLabel(name)
                        .transition(.opacity)
                } else {
                    Text(name)
                        .font(.largeTitle.bold())
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
                }
                // The name alone, as Apple Music has it: a play count under it read "1 play"
                // for most artists of a library. The count stays on the artist's About page.
            }
            // 16, the same column as Top Songs and the rows below, so the name lines up
            // with everything under it rather than sitting a few points off. On an iPad the
            // rows stand a further `Pad.side` in, and so does the name.
            .padding(.horizontal, 16 + Pad.side)
            // Low in the picture, where a name belongs and where it reads as one block with
            // the actions just beneath. Over a dark page the dissolve fades to black and
            // white type stays legible across it. Over a light page it fades to white, so
            // there the name is held clear of the band instead.
            .padding(.bottom, (pageIsDark ? 20 : Self.dissolve) + band)
            // Clear of the round Play on the right.
            .padding(.trailing, onPlay == nil ? 0 : 56)
            .contentShape(Rectangle())
            .onTapGesture { onTap?() }

            if let onPlay {
                Button(action: onPlay) {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(page)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44)
                        .background(.white, in: Circle())
                        .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(isPlaying ? Text("Pause") : Text("Play"))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 16 + Pad.side)
                .padding(.bottom, (pageIsDark ? 20 : Self.dissolve) + band)
                .transition(.opacity)
            }

            if let actions {
                actions
                    .padding(.horizontal, 16 + Pad.side)
            }
        }
        .frame(height: height + stretch)
        .task(id: "\(logoVersion) \(name)") {
            let found = await ArtistLogo.image(for: name)
            withAnimation(.easeInOut(duration: 0.3)) { logo = found }
        }
        // Laid out at the resting height, with the stretch growing upward into the space
        // the pull opens above the list — so pulling never pushes the page down.
        .frame(height: height, alignment: .bottom)
        // The iPad's side room insets every row; the photograph still runs edge to edge.
        .padding(.horizontal, -Pad.side)
    }
}

// MARK: - Artist Image View (with external URL fallback)

struct ArtistImageView: View {
    let coverArt: String?
    let artistImageURL: URL?
    var size: CGFloat = 160
    /// Draws the picture to fill whatever frame the parent gives it, instead of as a
    /// `size`-point circle. The parent then owns the size, the crop and anything layered
    /// on top — see `ArtistHero`.
    var fillsFrame: Bool = false
    /// With `fillsFrame`, frames the picture on the face instead of on its centre — see
    /// `FaceFraming`. Nil keeps the plain centred fill.
    var faceTarget: FaceFraming.Target? = nil
    /// With `faceTarget`, whose portrait to look for elsewhere when this one crops the head.
    var artistName: String? = nil
    /// Replaces the full-screen viewer a tap otherwise opens.
    var onTap: (() -> Void)? = nil
    /// Hands out the picture once shown, so a parent can compare it with another one.
    var onImage: ((UIImage) -> Void)? = nil

    @State private var image: UIImage?
    /// The `cacheKey` that `image` was loaded for. The key can change under the same view —
    /// the artist's full record may carry another cover than the summary it was opened from —
    /// and the old picture must then neither stand for the new one nor be analysed as it.
    @State private var imageKey: String?
    @State private var analysis: (key: String, value: FaceFraming.Analysis)?
    @State private var showFullScreen = false
    /// Neither the server nor the outside photo had a picture: only then the microphone.
    @State private var missing = false

    private var requestSize: Int {
        ArtworkCache.normalizedSize(Int(size * UIScreen.main.scale))
    }

    /// Stable, launch-independent hash (String.hashValue is randomized per process,
    /// which would break the on-disk artwork cache across launches).
    static func stableKey(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
    }

    /// Cache key combines coverArt id (if any) or external URL with the bucket size
    private var cacheKey: String? {
        if let coverArt, !coverArt.isEmpty {
            return "\(coverArt)_\(requestSize)"
        } else if let urlString = artistImageURL?.absoluteString {
            return "artist_ext_\(Self.stableKey(urlString))_\(requestSize)"
        }
        return nil
    }

    /// The picture for the current key only.
    private var currentImage: UIImage? {
        guard let key = cacheKey else { return nil }
        if let image, imageKey == key { return image }
        if let exact = ArtworkCache.shared.memoryImage(for: key) { return exact }
        // Another size of the same picture, warmed ahead or shown elsewhere: in at once,
        // the exact size following, rather than an empty circle while it loads.
        if let coverArt, !coverArt.isEmpty { return ArtworkCache.shared.cachedImageAnySize(forCoverArt: coverArt) }
        return nil
    }

    /// Keeps showing the previous picture while a changed key loads its own.
    private var resolvedImage: UIImage? {
        currentImage ?? image
    }

    @MainActor private func show(_ img: UIImage, for key: String) {
        image = img
        imageKey = key
    }

    var body: some View {
        shape
            .onTapGesture {
                if let onTap { onTap() } else if resolvedImage != nil { showFullScreen = true }
            }
            .onAppear {
                if image == nil, let key = cacheKey, let cached = ArtworkCache.shared.image(for: key) {
                    show(cached, for: key)
                }
            }
            .task(id: cacheKey) {
                await loadImage()
                await analyseFace()
            }
            .onChange(of: currentImage, initial: true) { _, img in
                if let img { onImage?(img) }
            }
            .fullScreenCover(isPresented: $showFullScreen) {
                if let img = resolvedImage {
                    FullScreenImageViewer(
                        initialImage: img,
                        coverArt: coverArt,
                        fallbackURL: artistImageURL,
                        isPresented: $showFullScreen
                    )
                }
            }
    }

    // MARK: Shapes

    @ViewBuilder private var shape: some View {
        if fillsFrame { fill } else { bubble }
    }

    private var bubble: some View {
        Group {
            if let img = resolvedImage {
                Image(uiImage: img).resizable().aspectRatio(contentMode: .fill)
            } else if missing || cacheKey == nil {
                Circle().fill(Color(.systemGray5))
                    .overlay {
                        Image(systemName: "music.mic")
                            .foregroundStyle(.secondary)
                            .font(.system(size: size * 0.3))
                    }
            } else {
                // On its way: a quiet circle that the photo fades into.
                Circle().fill(Color.primary.opacity(0.07))
            }
        }
        .animation(.easeOut(duration: 0.25), value: resolvedImage != nil)
        .frame(width: size, height: size)
        .clipShape(Circle())
        .contentShape(Circle())
    }

    /// No frame and no crop of its own, on purpose: the parent sizes and clips it.
    @ViewBuilder private var fill: some View {
        if let faceTarget, let img = currentImage {
            if let analysis = currentAnalysis {
                FaceFramedPhoto(image: img, analysis: analysis, target: faceTarget)
                    .overlay(alignment: .top) {
                        // No dark band across the top of every portrait: the floating buttons
                        // carry their own glass. Only a photo whose top is bright enough to
                        // swallow the white clock gets a veil, and just the clock's height.
                        if analysis.topIsBright { ClockVeil() }
                    }
            } else {
                // Vision needs a few milliseconds. Showing the photo centred meanwhile would
                // make it jump down once the face is found.
                wash
            }
        } else if let img = resolvedImage {
            Image(uiImage: img).resizable().aspectRatio(contentMode: .fill)
        } else {
            wash
        }
    }

    /// Just enough shade under the status bar for the clock to read on a bright photo,
    /// eased out so it has no edge.
    private struct ClockVeil: View {
        var body: some View {
            LinearGradient(stops: [
                .init(color: .black.opacity(0.24), location: 0),
                .init(color: .black.opacity(0.12), location: 0.45),
                .init(color: .black.opacity(0.04), location: 0.75),
                .init(color: .clear, location: 1),
            ], startPoint: .top, endPoint: .bottom)
                .frame(height: TabChrome.windowSafeTop + 12)
                .allowsHitTesting(false)
        }
    }

    /// No portrait: a seeded wash rather than a grey slab, so the page keeps its shape and
    /// nothing jumps when a picture does arrive.
    private var wash: some View {
        LinearGradient(colors: GeneratedCoverView.hashedPalette(coverArt ?? "artist"),
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                Image(systemName: "music.mic")
                    .font(.system(size: 72, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.2))
            }
    }

    /// Read straight from the cache as well, so a page opened again shows its framed photo
    /// on the first frame instead of the wash.
    private var currentAnalysis: FaceFraming.Analysis? {
        guard let key = cacheKey else { return nil }
        if let analysis, analysis.key == key { return analysis.value }
        return FaceFraming.cached(key)
    }

    private func analyseFace() async {
        guard fillsFrame, faceTarget != nil, let key = cacheKey, let img = currentImage else { return }
        let result = await FaceFraming.analyse(img, key: key)
        #if !APPSTORE_BUILD
        // Framed, such a face stays under the clock and the buttons: Apple Music's portrait
        // takes its place, under the same key, so the page opened again shows it at once.
        // Not for a namesake: that page only has the name to go by.
        if FaceFraming.cutsTheHead(result.face), let artistName, ArtistIdentity.known(artistName)?.isObvious != false,
           let portrait = await FaceFraming.appleMusicPortrait(of: artistName) {
            let its = await FaceFraming.analyse(portrait, key: "\(key)_apple")
            if its.face != nil, !FaceFraming.cutsTheHead(its.face) {
                ArtworkCache.shared.store(portrait, for: key)
                FaceFraming.remember(its, for: key)
                await MainActor.run { show(portrait, for: key); analysis = (key, its) }
                return
            }
        }
        #endif
        // No face at all: the server may have taken a namesake's picture (Navidrome's Adele
        // was another Adele's vinyl label). Deezer's best-followed artist of that name, if
        // its photo has one, stands in for it everywhere the artist is shown.
        if result.face == nil, let artistName, let coverArt, !coverArt.isEmpty,
           !Self.triedDeezer.contains(key) {
            Self.triedDeezer.insert(key)
            if let portrait = await FaceFraming.deezerPortrait(of: artistName) {
                let its = await FaceFraming.analyse(portrait, key: "\(key)_deezer")
                if its.face != nil {
                    for size in [ArtworkCache.thumbSize, ArtworkCache.fullSize, ArtworkCache.heroSize] {
                        ArtworkCache.shared.store(portrait, for: "\(coverArt)_\(size)")
                    }
                    FaceFraming.remember(its, for: key)
                    await MainActor.run { show(portrait, for: key); analysis = (key, its) }
                    return
                }
            }
        }
        await MainActor.run { analysis = (key, result) }
    }

    /// Pages already sent to Deezer this launch, so a faceless photo that Deezer can't better
    /// isn't asked about again on every visit.
    nonisolated(unsafe) private static var triedDeezer: Set<String> = []

    private func loadImage() async {
        guard let key = cacheKey else { return }
        if image != nil, imageKey == key { return }
        if let cached = ArtworkCache.shared.image(for: key) {
            await MainActor.run { show(cached, for: key) }
            return
        }
        // Another size of it already here: offline, the only picture there will be.
        if let coverArt, !coverArt.isEmpty, !ServerManager.shared.isConnected,
           let cached = ArtworkCache.shared.cachedImage(forCoverArt: coverArt, atLeast: 0) {
            await MainActor.run { show(cached.image, for: key) }
            return
        }

        // 1. Try Subsonic coverArt — works for Navidrome with local artist art.
        //
        // Through `ArtworkCache` rather than fetching directly, because that is where the
        // server's own "no artwork" placeholder is recognised. Fetching straight from the
        // URL took Navidrome's generic silhouette for a real portrait and displayed it as
        // one — tolerable in a 160pt bubble, absurd filling a header.
        if let coverArt, !coverArt.isEmpty, ServerManager.shared.currentServer != nil {
            if let img = await ArtworkCache.shared.fetchImage(coverArt: coverArt,
                                                              requestSize: requestSize, key: key) {
                await MainActor.run { show(img, for: key) }
                return
            }
            AppLogger.shared.log("⚠️ Artist coverArt fetch returned no image: \(coverArt)")
        }

        // 2. Fall back to external artist image URL (Last.fm / MusicBrainz)
        if let artistImageURL,
           let img = await fetchImage(from: artistImageURL) {
            let externalKey = "artist_ext_\(Self.stableKey(artistImageURL.absoluteString))_\(requestSize)"
            ArtworkCache.shared.store(img, for: externalKey)
            await MainActor.run { show(img, for: key) }
            return
        }

        if !Task.isCancelled { await MainActor.run { missing = true } }
        AppLogger.shared.log("❌ Artist image unavailable — coverArt: \(coverArt ?? "nil"), externalURL: \(artistImageURL?.absoluteString ?? "nil")")
    }

    /// Fetch and validate that the response is actually an image.
    /// Subsonic servers sometimes return a JSON error with HTTP 200 — `UIImage(data:)` would return nil.
    private func fetchImage(from url: URL) async -> UIImage? {
        do {
            let (data, response) = try await ArtworkCache.shared.imageSession.data(for: ServerHeaders.request(url))
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return nil
            }
            return UIImage(data: data).flatMap { GenericArtwork.isGeneric($0) ? nil : $0 }
        } catch {
            return nil
        }
    }
}

/// Words about an artist or an album, Wikipedia's or the server's (Last.fm's, through
/// Navidrome): four lines, the rest a tap away.
struct AboutSection: View {
    let text: String
    /// Wikipedia's page, when the words are its own.
    var page: URL? = nil
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("About").font(.title2.bold())
            Unfolding(open: expanded ? 1 : 0) {
                Text(text).lineLimit(4).frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(expanded)
                Text(text).frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(!expanded)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.easeInOut(duration: 0.25)) { expanded.toggle() } }
            if let page { WikipediaLink(page: page) }
        }
        .scrollEnter()
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 24, leading: 16, bottom: 4, trailing: 16))
    }

    /// Plain text from Last.fm's HTML: the "Read more on Last.fm" link cut, tags and the
    /// usual entities gone. Nil when nothing is left.
    static func clean(_ html: String?) -> String? {
        guard var s = html else { return nil }
        if let link = s.range(of: "<a ", options: .backwards), s[link.lowerBound...].contains("Last.fm") {
            s = String(s[..<link.lowerBound])
        }
        s = s.replacingOccurrences(of: "<br ?/?>", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (entity, char) in [("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&#34;", "\""),
                               ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " ")] {
            s = s.replacingOccurrences(of: entity, with: char)
        }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }
}

/// The short words, then the whole ones, its height going from one to the other a frame at a
/// time: a List gives a row its final height at once, and the words slid over the rows around.
private struct Unfolding: Layout {
    var open: CGFloat
    var animatableData: CGFloat {
        get { open }
        set { open = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = ProposedViewSize(width: proposal.width, height: nil)
        let short = subviews[0].sizeThatFits(width), whole = subviews[1].sizeThatFits(width)
        return CGSize(width: proposal.width ?? whole.width, height: short.height + (whole.height - short.height) * open)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, view) in subviews.enumerated() {
            // The one not shown waits outside, where it is clipped.
            let isShown = (index == 1) == (open > 0)
            view.place(at: CGPoint(x: isShown ? bounds.minX : bounds.maxX + bounds.width, y: bounds.minY),
                       proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}

/// Where the words come from, as Wikipedia's licence asks.
struct WikipediaLink: View {
    let page: URL

    var body: some View {
        Link(destination: page) {
            Text(verbatim: "Wikipedia · CC BY-SA 4.0").font(.footnote)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.tertiary)
    }
}

/// An artist's own page: their photos to swipe through (the server's, and Deezer's when it
/// has another), the name, what the reader has of them, and the whole biography.
/// The menu that gives an artist a logo of the listener's own, for those TheAudioDB has none for.
private struct ArtistLogoPicker: ViewModifier {
    let name: String
    @AppStorage(ArtistLogo.versionKey) private var version = 0
    @State private var photo: PhotosPickerItem?
    @State private var pickingPhoto = false
    @State private var pickingFile = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Section("Choose a Logo") {
                            Button { pickingPhoto = true } label: { Label("Photos", systemImage: "photo") }
                            Button { pickingFile = true } label: { Label("Files", systemImage: "folder") }
                        }
                        if ArtistLogo.isChosen(for: name) {
                            Button(role: .destructive) { ArtistLogo.removeChosen(for: name) } label: {
                                Label("Remove Logo", systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .id(version)
                    .tint(.primary)
                    .accessibilityLabel(Text("More"))
                }
            }
            .photosPicker(isPresented: $pickingPhoto, selection: $photo, matching: .images)
            .onChange(of: photo) { _, item in
                guard let item else { return }
                photo = nil
                Task { use(try? await item.loadTransferable(type: Data.self)) }
            }
            .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.image]) { result in
                guard case .success(let url) = result else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                use(try? Data(contentsOf: url))
            }
    }

    private func use(_ data: Data?) {
        if let data, ArtistLogo.choose(data, for: name) {
            ToastManager.shared.show(String(localized: "Logo saved"), icon: "checkmark")
        } else {
            ToastManager.shared.show(String(localized: "Choose a logo on a plain background"), icon: "exclamationmark.triangle")
        }
    }
}

struct ArtistAboutView: View {
    let name: String
    let coverArt: String?
    let artistImageURL: URL?
    let bio: String?
    var bioPage: URL? = nil
    let plays: Int?
    let albumCount: Int
    let songCount: Int

    /// Deezer's photo then TheAudioDB's, as they arrive.
    @State private var candidates: [UIImage] = []
    @State private var serverPhoto: UIImage?
    /// `candidates` without the server's picture and without repeats.
    @State private var morePhotos: [UIImage] = []
    @State private var page = 0
    private static var photoHeight: CGFloat { TabChrome.windowSafeTop + 420 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                TabView(selection: $page) {
                    photoPage {
                        ArtistImageView(coverArt: coverArt, artistImageURL: artistImageURL, fillsFrame: true,
                                        onImage: { serverPhoto = $0; refreshGallery() })
                    }
                    .tag(0)
                    ForEach(morePhotos.indices, id: \.self) { i in
                        photoPage { Image(uiImage: morePhotos[i]).resizable().aspectRatio(contentMode: .fill) }
                            .tag(i + 1)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: morePhotos.isEmpty ? .never : .always))
                .frame(height: Self.photoHeight)
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.clear, Color.themeBg], startPoint: .top, endPoint: .bottom)
                        .frame(height: 80).allowsHitTesting(false)
                }
                .bleedsUnderSideColumn()

                VStack(alignment: .leading, spacing: 6) {
                    Text(name).font(.largeTitle.bold()).lineLimit(2).minimumScaleFactor(0.6)
                    Text(facts).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16 + Pad.side)

                if let bio {
                    Text(bio)
                        .font(.body)
                        .lineSpacing(4)
                        .foregroundStyle(.primary.opacity(0.85))
                        .textSelection(.enabled)
                        .padding(.horizontal, 16 + Pad.side)
                    if let bioPage { WikipediaLink(page: bioPage).padding(.horizontal, 16 + Pad.side) }
                }
            }
        }
        .scrollIndicators(.hidden)
        .endsAboveBottomChrome()
        .ignoresSafeArea(edges: .top)
        .background(Color.themeBg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .modifier(ArtistLogoPicker(name: name))
        .task {
            async let deezer = ArtistPhotos.image(for: name)
            // TheAudioDB only has the name to go by: nothing from it for a namesake.
            async let gallery = ArtistIdentity.known(name)?.isObvious == false ? [] : ArtistGallery.images(for: name)
            if let photo = await deezer { candidates.insert(photo, at: 0); refreshGallery() }
            candidates += await gallery
            refreshGallery()
        }
    }

    /// A fill picture is wider than its page: laid over a fixed clear frame and clipped
    /// there, it no longer bleeds over its neighbours while swiping.
    private func photoPage(@ViewBuilder _ content: () -> some View) -> some View {
        Color.clear
            .frame(maxWidth: .infinity).frame(height: Self.photoHeight)
            .overlay { content() }
            .clipped()
            .contentShape(Rectangle())
    }

    /// Drops what repeats the server's picture (Navidrome often fetches it from Deezer)
    /// or an earlier page. Waits for the server picture so a duplicate never flashes in.
    private func refreshGallery() {
        let hasServerPicture = coverArt != nil || artistImageURL != nil
        if hasServerPicture && serverPhoto == nil { return }
        var seen = [serverPhoto].compactMap { $0 }.compactMap(ImageHash.hash)
        var kept: [UIImage] = []
        for photo in candidates {
            guard let h = ImageHash.hash(photo) else { continue }
            if seen.contains(where: { ImageHash.close($0, h) }) { continue }
            seen.append(h)
            kept.append(photo)
        }
        morePhotos = kept
    }

    /// Plays · albums · songs, the parts that are known.
    private var facts: String {
        var parts: [String] = []
        if let plays { parts.append(plays == 1 ? String(localized: "1 play") : String(localized: "\(plays.formatted()) plays")) }
        if albumCount > 0 { parts.append(String(localized: "\(albumCount) albums")) }
        if songCount > 0 { parts.append(String(localized: "\(songCount) songs")) }
        return parts.joined(separator: " · ")
    }
}

/// 8×8 grey average hash: two pictures that differ only in size or compression
/// land within a few bits of each other.
enum ImageHash {
    static func hash(_ image: UIImage) -> UInt64? {
        guard let cg = image.cgImage,
              let ctx = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 8,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 8, height: 8))
        guard let data = ctx.data else { return nil }
        let px = (0..<64).map { Int(data.load(fromByteOffset: $0, as: UInt8.self)) }
        let mean = px.reduce(0, +) / 64
        return px.enumerated().reduce(UInt64(0)) { $1.element > mean ? $0 | (1 << UInt64($1.offset)) : $0 }
    }

    static func close(_ a: UInt64, _ b: UInt64) -> Bool {
        (a ^ b).nonzeroBitCount <= 10
    }
}

