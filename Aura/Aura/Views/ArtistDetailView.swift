import SwiftUI
import CryptoKit

struct ArtistDetailView: View {
    let artistId: String
    var artistName: String? = nil   // Optional pre-known name to show immediately
    var coverArt: String? = nil     // Optional pre-known coverArt

    @Environment(ServerManager.self) private var serverManager
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @State private var artist: ArtistWithAlbums?
    @State private var topSongs: [Song] = []
    /// Albums credited to this artist by NAME (merges collaboration albums the server
    /// files under separate combined-artist entries). See `loadArtist()`.
    @State private var albums: [Album] = []
    @State private var isLoading = true
    @State private var isStarred = false
    @State private var artistImageURL: URL?
    @State private var bio: String?
    @State private var showAbout = false
    @State private var selectedAlbumId: String?
    @State private var isDownloadingAll = false
    @State private var downloadedAlbumIds: Set<String> = []
    /// What the hero needs from scrolling, and nothing more: the value only changes while
    /// the list is pulled past its top or when the title crosses its threshold, so an
    /// ordinary scroll does not re-render the whole page on every frame.
    @State private var heroScroll = ArtistHeroScroll()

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
        List {
            // Artist header — always visible
            VStack(spacing: 6) {
                ArtistHero(
                    coverArt: artist?.coverArt ?? coverArt,
                    artistImageURL: artistImageURL,
                    name: displayName,
                    plays: albums.isEmpty ? nil : albums.compactMap(\.playCount).reduce(0, +),
                    isLoading: isLoading,
                    stretch: heroScroll.stretch,
                    onTap: { showAbout = true }
                )

                // Instant Mix and Shuffle share the row, the heart keeping its own small size:
                // at their own widths the pills sat centred, with uneven gaps at either end.
                HStack(spacing: 10) {
                    Button {
                        if let name = artist?.name {
                            player.startArtistInstantMix(artistId: artistId, artistName: name, topSongs: topSongs)
                        }
                    } label: {
                        Label("Instant Mix", systemImage: "wand.and.stars")
                            .lineLimit(1).minimumScaleFactor(0.75)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(accentColor)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.borderless)
                    .disabled(topSongs.isEmpty)
                    .opacity(topSongs.isEmpty ? 0.5 : 1)

                    Button {
                        player.playShuffled(topSongs, source: .artist(id: artistId, name: displayName))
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
                    .disabled(topSongs.isEmpty)
                    .opacity(topSongs.isEmpty ? 0.5 : 1)

                    // Favourite sits inline with the actions — on its own row it ate a
                    // full line and pushed Top Songs down the page.
                    Button {
                        toggleArtistStar()
                    } label: {
                        Image(systemName: isStarred ? "heart.fill" : "heart")
                            .font(.title3)
                            .foregroundStyle(accentColor)
                            .frame(width: 38, height: 36)
                            .background(Color.primary.opacity(0.08))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.borderless)
                    // Live once the page has its artist, from the phone or the server.
                    .opacity(artist == nil ? 0.4 : 1)
                    .disabled(artist == nil)
                }
                .lineLimit(1)
                // In the 16-point column the name, Top Songs and the rows share: the row has
                // no inset of its own, so without it the buttons ran to the screen's edges.
                .padding(.horizontal, 16)
            }
            .frame(maxWidth: .infinity)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            // Top songs section
            if isLoading && topSongs.isEmpty {
                // Skeleton placeholder rows
                Text("Top Songs")
                    .font(.title2.bold())
                    .scrollEnter()
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 4, trailing: 16))

                ForEach(0..<5, id: \.self) { _ in
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(.systemGray5))
                            .frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 4) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color(.systemGray5))
                                .frame(width: 140, height: 14)
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color(.systemGray6))
                                .frame(width: 90, height: 12)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                    .redacted(reason: .placeholder)
                    .shimmering()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding,
                                              leading: 16,
                                              bottom: AppSettings.shared.listDensity.verticalPadding,
                                              trailing: 16))
                }
            } else if !topSongs.isEmpty {
                Text("Top Songs")
                    .font(.title2.bold())
                    .scrollEnter()
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 4, trailing: 16))

                ForEach(Array(topSongs.prefix(5).enumerated()), id: \.element.id) { index, song in
                    SongRowView(song: song, showArtist: false) {
                        player.playSong(song, fromQueue: topSongs, startIndex: index, source: .artist(id: artistId, name: displayName))
                    }
                    .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding,
                                              leading: 16,
                                              bottom: AppSettings.shared.listDensity.verticalPadding,
                                              trailing: 16))
                }

                if topSongs.count > 5 {
                    auraNavigationLink {
                        ArtistAllSongsView(artistName: displayName, songs: topSongs)
                    } label: {
                        Text("See All Songs")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(accentColor)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }

            // Albums section
            if isLoading && artist == nil {
                // Skeleton album grid
                Text("Albums")
                    .font(.title2.bold())
                    .scrollEnter()
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 4, trailing: 16))

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160 * Pad.scale), spacing: 16)], spacing: 16) {
                    ForEach(0..<4, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 6) {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color(.systemGray5))
                                .aspectRatio(1, contentMode: .fit)
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color(.systemGray5))
                                .frame(height: 14)
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color(.systemGray6))
                                .frame(width: 60, height: 12)
                        }
                        .redacted(reason: .placeholder)
                        .shimmering()
                    }
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            } else if !albums.isEmpty {
                // Full albums first, then the singles and EPs under their own heading, as
                // Apple Music splits them.
                let longPlays = albums.filter { !$0.isSingleOrEP }
                let shortPlays = albums.filter(\.isSingleOrEP)
                if !longPlays.isEmpty { albumGrid("Albums", longPlays) }
                if !shortPlays.isEmpty { albumGrid("Singles & EPs", shortPlays) }
            }

            if let bio { AboutSection(text: bio) }

            ListEndSpacer()
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
        .artistHeroPage($heroScroll, title: displayName)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // Download all albums
                Button {
                    if !allAlbumsDownloaded { downloadAllAlbums() }
                } label: {
                    if isDownloadingAll {
                        ProgressView()
                    } else {
                        // White to fetch, a green tick once everything is here. Not disabled
                        // when done: the bar would grey the tick out.
                        Image(systemName: allAlbumsDownloaded ? "checkmark" : "arrow.down")
                            .fontWeight(.semibold)
                            .foregroundStyle(allAlbumsDownloaded ? .green : .white)
                    }
                }
                .disabled(albums.isEmpty || isDownloadingAll)
            }
        }
        .auraSettledNavigationDestination(item: $selectedAlbumId) { albumId in
            AlbumDetailView(albumId: albumId)
        }
        .navigationDestination(isPresented: $showAbout) {
            ArtistAboutView(name: displayName, coverArt: artist?.coverArt ?? coverArt,
                            artistImageURL: artistImageURL, bio: bio,
                            plays: albums.isEmpty ? nil : albums.compactMap(\.playCount).reduce(0, +),
                            albumCount: albums.count, songCount: topSongs.count)
        }
        .task { await loadArtist() }
    }

    @ViewBuilder
    private func albumGrid(_ title: LocalizedStringKey, _ albums: [Album]) -> some View {
        Text(title)
            .font(.title2.bold())
            .scrollEnter()
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 4, trailing: 16))

        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170 * Pad.scale), spacing: 16)], spacing: 16) {
            ForEach(albums) { album in
                Button {
                    selectedAlbumId = album.id
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        CoverArtImage(coverArt: album.coverArt, size: 180 * Pad.scale, cornerRadius: 12)
                        Text(album.name).font(.caption.weight(.medium)).lineLimit(1).foregroundStyle(.primary)
                        Text(album.year != nil ? String(album.year!) : " ").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(width: 180 * Pad.scale)
                }
                .buttonStyle(.plain)
            }
        }
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
    }

    /// What this session last showed of each artist, photo and heart included, so a
    /// reopened page comes back whole at once while the server is asked again.
    private struct Shown {
        var artist: ArtistWithAlbums, topSongs: [Song], albums: [Album], isStarred: Bool, imageURL: URL?, bio: String?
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
            if let info = try? await SubsonicClient.shared.getArtistInfo2(server: server, id: artistId) {
                biography = AboutSection.clean(info.biography)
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
                    if !existingIds.contains(song.id) && (song.artistId == artistId || song.artist?.localizedCaseInsensitiveContains(result.name) == true) {
                        allArtistSongs.append(song)
                    }
                }
                for album in moreResults.album ?? [] {
                    if !existingAlbumIds.contains(album.id),
                       album.artist?.localizedCaseInsensitiveContains(result.name) == true {
                        allAlbums.append(album)
                        existingAlbumIds.insert(album.id)
                    }
                }
            }

            guard !Task.isCancelled else { return }

            await MainActor.run {
                isStarred = artistStarred
                // getTopSongs is Last.fm-backed and often returns only a handful (2 for
                // some artists), so most of this list is filler appended from search3 in
                // arbitrary order — under a "Top Songs" heading. Rank by play count so the
                // heading is honest. Sorting on (playCount, original index) keeps it stable:
                // Swift's sort isn't, and ties must preserve the server's own ranking,
                // which getTopSongs already put at the front.
                topSongs = allArtistSongs.enumerated()
                    .sorted { a, b in
                        let pa = a.element.playCount ?? 0, pb = b.element.playCount ?? 0
                        return pa == pb ? a.offset < b.offset : pa > pb
                    }
                    .map(\.element)
                // Newest → oldest (albums without a year sink to the bottom).
                albums = allAlbums.sorted { ($0.year ?? 0) > ($1.year ?? 0) }
                artistImageURL = imageURL
                bio = biography
                isLoading = false
                Self.shown[artistId] = Shown(artist: result, topSongs: topSongs, albums: albums,
                                             isStarred: artistStarred, imageURL: imageURL, bio: biography)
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

    var body: some View {
        List {
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                SongRowView(song: song, showArtist: false) {
                    player.playSong(song, fromQueue: songs, startIndex: index, source: .artist(id: "", name: artistName))
                }
                .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding,
                                          leading: 16,
                                          bottom: AppSettings.shared.listDensity.verticalPadding,
                                          trailing: 16))
            }
            ListEndSpacer()
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.themeBg)
        .scrollIndicators(.hidden)
        .navigationTitle("Songs by \(artistName)")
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

extension View {
    /// An artist page's list under its hero, online or offline alike.
    func artistHeroPage(_ scroll: Binding<ArtistHeroScroll>, title: String) -> some View {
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
            .background(Color.themeBg)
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
    /// How many times the reader has played the artist — every album's plays together. Nil
    /// until the albums are in.
    let plays: Int?
    let isLoading: Bool
    /// How far the list is pulled past its top, in points. Zero at rest.
    let stretch: CGFloat
    /// Opens the artist's About page, from the photo or the name.
    var onTap: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @State private var logo: UIImage?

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

    /// Every word mark gets about the same surface, so a wide block (Avicii) no longer
    /// outweighs a square script (Martin Garrix); the caps keep the extremes in bounds.
    private static func logoSize(_ image: UIImage) -> CGSize {
        let aspect = max(0.2, image.size.width / max(1, image.size.height))
        let width = (12_500 * aspect).squareRoot(), height = width / aspect
        let fit = min(1, 260 / width, 104 / height)
        return CGSize(width: width * fit, height: height * fit)
    }

    var body: some View {
        let height = Self.height
        ZStack(alignment: .bottomLeading) {
            // The pull grows the header upward, so the face target moves down with it: the
            // photo zooms in as it is pulled, the face riding down with the page.
            ArtistImageView(coverArt: coverArt, artistImageURL: artistImageURL, fillsFrame: true,
                            faceTarget: .init(faceCenterY: stretch + Self.faceCenterY), artistName: name,
                            onTap: onTap)
                .frame(maxWidth: .infinity)
                .frame(height: height + stretch)
                .clipped()

            // Darkens the lower half so the name reads over any photograph — a white
            // press shot as much as a dark one. Not optional: without it, white type on a
            // bright portrait simply disappears.
            LinearGradient(stops: [
                .init(color: .clear, location: 0.35),
                .init(color: .black.opacity(0.6), location: 0.8),
            ], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)

            // The dissolve itself: the last band of the picture fades into the page, so
            // there is no bottom edge to see.
            LinearGradient(colors: [.clear, Color.themeBg],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: Self.dissolve)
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
                // What the reader has of the artist, small under the name: their plays. The
                // album count said what the grid below says anyway.
                if let plays {
                    Text(plays == 1 ? "1 play" : "\(plays.formatted()) plays")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white.opacity(0.75))
                } else if isLoading {
                    // The shape of the line to come, over the photo: white, not the grey
                    // skeletons use on the page.
                    RoundedRectangle(cornerRadius: 3)
                        .fill(.white.opacity(0.3))
                        .frame(width: 64, height: 11)
                        .shimmering()
                }
            }
            // 16, the same column as Top Songs and the rows below, so the name lines up
            // with everything under it rather than sitting a few points off. On an iPad the
            // rows stand a further `Pad.side` in, and so does the name.
            .padding(.horizontal, 16 + Pad.side)
            // Low in the picture, where a name belongs and where it reads as one block with
            // the actions just beneath. Over a dark page the dissolve fades to black and
            // white type stays legible across it. Over a light page it fades to white, so
            // there the name is held clear of the band instead.
            .padding(.bottom, pageIsDark ? 20 : Self.dissolve)
            .contentShape(Rectangle())
            .onTapGesture { onTap?() }
        }
        .frame(height: height + stretch)
        .task(id: name) {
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
        return ArtworkCache.shared.image(for: key)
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
            } else {
                Circle().fill(Color(.systemGray5))
                    .overlay {
                        Image(systemName: "music.mic")
                            .foregroundStyle(.secondary)
                            .font(.system(size: size * 0.3))
                    }
            }
        }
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
        if FaceFraming.cutsTheHead(result.face), let artistName,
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
        await MainActor.run { analysis = (key, result) }
    }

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
            return UIImage(data: data)
        } catch {
            return nil
        }
    }
}

/// The server's words about an artist or an album (Last.fm's, through Navidrome): four
/// lines, the rest a tap away.
struct AboutSection: View {
    let text: String
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("About").font(.title2.bold())
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(expanded ? nil : 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(.easeInOut(duration: 0.25)) { expanded.toggle() } }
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

/// An artist's own page: their photos to swipe through (the server's, and Deezer's when it
/// has another), the name, what the reader has of them, and the whole biography.
struct ArtistAboutView: View {
    let name: String
    let coverArt: String?
    let artistImageURL: URL?
    let bio: String?
    let plays: Int?
    let albumCount: Int
    let songCount: Int

    /// Deezer's photo then TheAudioDB's, as they arrive.
    @State private var candidates: [UIImage] = []
    @State private var serverPhoto: UIImage?
    /// `candidates` without the server's picture and without repeats.
    @State private var morePhotos: [UIImage] = []
    @State private var page = 0
    private static let photoHeight: CGFloat = TabChrome.windowSafeTop + 420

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
                }
            }
        }
        .scrollIndicators(.hidden)
        .endsAboveBottomChrome()
        .ignoresSafeArea(edges: .top)
        .background(Color.themeBg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task {
            async let deezer = ArtistPhotos.image(for: name)
            async let gallery = ArtistGallery.images(for: name)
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

/// Up to five more photos of an artist from TheAudioDB (its public key): the portrait
/// and the four fan-art shots. Only for an exact name match.
enum ArtistGallery {
    private struct Search: Decodable {
        let artists: [[String: String?]]?
    }

    /// TheAudioDB's entry for exactly this name, nil when it has none.
    static func entry(for name: String) async -> [String: String?]? {
        var parts = URLComponents(string: "https://www.theaudiodb.com/api/v1/json/123/search.php")!
        parts.queryItems = [URLQueryItem(name: "s", value: name)]
        guard let url = parts.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let artist = (try? JSONDecoder().decode(Search.self, from: data))?.artists?.first,
              artist["strArtist"]??.caseInsensitiveCompare(name) == .orderedSame else { return nil }
        return artist
    }

    static func images(for name: String) async -> [UIImage] {
        guard let artist = await entry(for: name) else { return [] }
        let urls = ["strArtistThumb", "strArtistFanart", "strArtistFanart2", "strArtistFanart3", "strArtistFanart4"]
            .compactMap { artist[$0] ?? nil }.compactMap(URL.init(string:))
        return await withTaskGroup(of: (Int, UIImage?).self) { group in
            for (i, url) in urls.enumerated() {
                group.addTask {
                    let key = "adb_" + SHA256.hash(data: Data(url.absoluteString.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
                    if let hit = ArtworkCache.shared.image(for: key) { return (i, hit) }
                    guard let (data, _) = try? await URLSession.shared.data(from: url),
                          let img = UIImage(data: data) else { return (i, nil) }
                    ArtworkCache.shared.store(img, for: key)
                    return (i, img)
                }
            }
            var out: [(Int, UIImage)] = []
            for await (i, img) in group { if let img { out.append((i, img)) } }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }
}

/// An artist's logo — the transparent word mark TheAudioDB keeps for Kodi — shown in place
/// of the name over their photo. Only for an exact name match, only a logo on a
/// transparent ground: a logo printed on a box would come out as a white block.
enum ArtistLogo {
    /// Names already looked up without a logo this session, so a page opens without asking again.
    private static let misses = NSCache<NSString, NSNumber>()
    private static let memory = NSCache<NSString, UIImage>()
    /// The logo's own PNG on disk: the artwork cache saves JPEG, which drops the
    /// transparency, and a mark drawn as a template then came back as a white block.
    private static var folder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ArtistLogos", isDirectory: true)
    }

    /// "2": logos kept trimmed of their empty border; the untrimmed ones are fetched again.
    private static func key(_ name: String) -> String {
        "adblogo2_" + SHA256.hash(data: Data(name.lowercased().utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
    }

    /// The logo already on this phone, without asking the network.
    static func cached(for name: String) -> UIImage? {
        guard !name.isEmpty else { return nil }
        let key = key(name)
        if let hit = memory.object(forKey: key as NSString) { return hit }
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(key + ".png")),
              let hit = UIImage(data: data) else { return nil }
        memory.setObject(hit, forKey: key as NSString)
        return hit
    }

    static func image(for name: String) async -> UIImage? {
        guard !name.isEmpty, misses.object(forKey: name as NSString) == nil else { return nil }
        if let hit = cached(for: name) { return hit }
        let key = key(name)
        let file = folder.appendingPathComponent(key + ".png")
        guard let link = await ArtistGallery.entry(for: name)?["strArtistLogo"] ?? nil,
              let url = URL(string: link),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let raw = UIImage(data: data), isClear(raw) else {
            misses.setObject(1, forKey: name as NSString)
            return nil
        }
        let logo = trimmed(raw)
        memory.setObject(logo, forKey: key as NSString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? (logo.pngData() ?? data).write(to: file)
        return logo
    }

    /// The mark without the empty border TheAudioDB's 800 × 310 canvas puts around it:
    /// centred in that canvas it stood off the left edge and came out small.
    private static func trimmed(_ image: UIImage) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let w = cg.width, h = cg.height
        var alpha = [UInt8](repeating: 0, count: w * h)
        guard let ctx = CGContext(data: &alpha, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return image }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w where alpha[y * w + x] > 16 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY,
              let cut = cg.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
        else { return image }
        return UIImage(cgImage: cut, scale: image.scale, orientation: .up)
    }

    /// Whether most of the logo is see-through, as a word mark on nothing is.
    private static func isClear(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage else { return false }
        let w = 48, h = 24
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let solid = stride(from: 3, to: px.count, by: 4).filter { px[$0] > 128 }.count
        return Double(solid) / Double(w * h) < 0.6
    }
}
