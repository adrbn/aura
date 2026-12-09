import SwiftUI

// MARK: - Home, offline

/// Home as it is online — the big title, a quiet line under it, rows of covers — filled
/// with what's on this iPhone: the mixes that can still play, what arrived last, the
/// playlists, the favourites and the artists.
struct OfflineHomeView: View {
    @Environment(ServerManager.self) private var serverManager
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @State private var library = OfflineLibrary.shared
    @State private var appSettings = AppSettings.shared
    @State private var navPath = NavigationPath()

    /// Section titles, as online: they name a row, they don't shout over it.
    private static let sectionFont = Font.title3.weight(.semibold)
    private static let artistCircle: CGFloat = 110

    /// The same title Home has online.
    private var title: String {
        switch appSettings.homeTitleStyle {
        case .none: return ""
        case .home: return String(localized: "Home")
        case .custom:
            let text = appSettings.homeCustomTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? String(localized: "Home") : text
        case .server:
            let name = serverManager.currentServer?.friendlyName ?? ""
            return !name.isEmpty && name != serverManager.currentServer?.username ? name : String(localized: "Home")
        }
    }

    var body: some View {
        NavigationStack(path: $navPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 15) {
                        if !title.isEmpty {
                            Text(title)
                                .auraDisplay(Pad.titleSize)
                                .dynamicTypeSize(Pad.titleType)
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.top, Pad.titleTop)
                                .padding(.bottom, Pad.titleBottom - 8)
                        }
                        OfflineStatusLine()
                    }
                    .padding(.bottom, 15 - 24)

                    if library.songs.isEmpty {
                        ContentUnavailableView(
                            "Nothing on This iPhone Yet",
                            systemImage: "arrow.down.circle",
                            description: Text("Download songs, albums or playlists while you're online, and they'll be here.")
                        )
                        .padding(.top, 60)
                    } else {
                        sections
                    }
                    ListEndSpacer()
                }
                .padding(.top, 2)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(.container, edges: .top)
            .contentMargins(.top, TabChrome.contentTop, for: .scrollContent)
            .tabRootCanvas(grid: true)
            .toolbar(.hidden, for: .navigationBar)
            .offlineDestinations()
            .opensLinks($navPath, offline: true)
        }
        .onAppear {
            library.refresh()
            consumePendingMix()
        }
        .onChange(of: player.pendingMixId) { _, _ in consumePendingMix() }
    }

    /// A mix Now Playing was playing from, opened here.
    private func consumePendingMix() {
        guard let id = player.pendingMixId else { return }
        player.pendingMixId = nil
        navPath.append(OfflineRoute.mix(id))
    }

    @ViewBuilder
    private var sections: some View {
        let mixes = library.mixes
        if !mixes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Made For You").font(Self.sectionFont).padding(.horizontal)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(mixes) { mix in
                            NavigationLink(value: OfflineRoute.mix(mix.id)) {
                                EditorialMixCover(mix: mix, size: 150, cornerRadius: 12)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("\(mix.title), \(mix.subtitle)"))
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }

        let albums = Array(library.recentAlbums.prefix(20))
        if !albums.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                NavigationLink(value: OfflineRoute.albums) { sectionHeader("Recently Downloaded") }
                    .buttonStyle(.plain)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(albums) { album in
                            OfflineAlbumCard(album: album, size: albumCardSize)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }

        let playlists = library.playlists
        if !playlists.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Playlists").font(Self.sectionFont).padding(.horizontal)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(playlists, id: \.snapshot.id) { item in
                            NavigationLink(value: OfflineRoute.playlist(item.snapshot.id)) {
                                VStack(alignment: .leading, spacing: 4) {
                                    PlaylistCoverView(playlistId: item.snapshot.id, coverArt: item.snapshot.coverArt,
                                                      size: 150, cornerRadius: 10, placeholderName: item.snapshot.name)
                                    Text(item.snapshot.name)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text("\(item.available.count) of \(item.snapshot.songCount) songs")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(width: 150)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }

        let favourites = library.favourites
        if !favourites.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                NavigationLink(value: OfflineRoute.songs(.favourites)) { sectionHeader("Favorite Songs") }
                    .buttonStyle(.plain)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) {
                        ForEach(Array(favourites.prefix(50).enumerated()), id: \.element.id) { index, song in
                            songCard(song, queue: favourites, index: index)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }

        let artists = Array(library.artists.sorted { $0.songs.count > $1.songs.count }.prefix(25))
        if !artists.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                NavigationLink(value: OfflineRoute.artists) { sectionHeader("Artists") }
                    .buttonStyle(.plain)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(artists) { artist in
                            NavigationLink(value: OfflineRoute.artist(artist.id)) {
                                VStack(spacing: 8) {
                                    CoverArtImage(coverArt: artist.coverArt, size: Self.artistCircle,
                                                  cornerRadius: Self.artistCircle / 2,
                                                  placeholderName: artist.name, placeholderKind: .artist)
                                    Text(artist.name)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                }
                                .frame(width: Self.artistCircle)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
    }

    /// Home's cover size online.
    private var albumCardSize: CGFloat { 150 * Pad.scale }

    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        HStack {
            Text(title).font(Self.sectionFont)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            Spacer()
        }
        .padding(.horizontal)
    }

    private func songCard(_ song: Song, queue: [Song], index: Int) -> some View {
        Button {
            player.playSong(song, fromQueue: queue, startIndex: index, source: .favorites)
        } label: {
            HStack(spacing: 12) {
                CoverArtImage(coverArt: song.coverArt ?? song.albumId, size: 50, cornerRadius: 6, fallbackCoverArt: song.albumId)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(.subheadline.weight(.medium)).lineLimit(1)
                    Text(song.artist ?? String(localized: "Unknown Artist")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(width: 220, alignment: .leading)
            .padding(.trailing, 12)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Search, offline

/// Search as online — the title, the field, results by kind — over the songs on this iPhone.
struct OfflineSearchView: View {
    @Environment(AudioPlayer.self) private var player
    @State private var library = OfflineLibrary.shared
    @State private var query = ""
    @State private var navPath = NavigationPath()
    @State private var scrollY: CGFloat = 0

    private static let sectionLimit = 6

    private var songs: [Song] {
        library.songs.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || ($0.artist ?? "").localizedCaseInsensitiveContains(query)
                || ($0.album ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack(path: $navPath) {
            List {
                TabTitleRow("search").clearRow()
                SearchFieldBar(text: $query, prompt: "Songs, Artists, Albums on This iPhone")
                    .padding(.top, 4)
                    .padding(.bottom, 8)
                    .clearRow()
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    genres
                } else {
                    results
                }
                ListEndSpacer().clearRow()
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .tabRootGlass(scrollY: $scrollY)
            .offlineDestinations()
            .opensLinks($navPath, offline: true)
        }
        .onAppear { library.refresh() }
        // A tap on the Search tab already open empties the field, as online.
        .onReceive(NotificationCenter.default.publisher(for: .searchTabReselected)) { _ in
            query = ""
            navPath = NavigationPath()
        }
    }

    /// With nothing typed: the genres on this iPhone, as a way in.
    @ViewBuilder
    private var genres: some View {
        let genres = library.genres
        if !genres.isEmpty {
            sectionTitle("Genres")
            ForEach(genres, id: \.name) { genre in
                NavigationLink(value: OfflineRoute.songs(.genre(genre.name))) {
                    OfflineRow(title: genre.name, detail: OfflineLibraryView.count(genre.songs.count, "song")) {
                        Image(systemName: "guitars.fill")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .frame(width: 56, height: 56)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .offlineRowStyle()
            }
        }
    }

    @ViewBuilder
    private var results: some View {
        let songs = songs
        let artists = OfflineArtist.group(songs).filter { $0.name.localizedCaseInsensitiveContains(query) }
        let albums = OfflineAlbum.group(songs).filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.artist.localizedCaseInsensitiveContains(query)
        }
        if songs.isEmpty {
            Text("Nothing on this iPhone matches “\(query)”.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
                .clearRow()
        }
        // Songs first, as online; a tap plays the song with autoplay behind it, as online.
        if !songs.isEmpty {
            sectionTitle("Songs")
            ForEach(songs.prefix(50)) { song in
                SongRowView(song: song) {
                    player.playSong(song, source: .search(query: query))
                }
                .offlineRowStyle()
            }
        }
        if !artists.isEmpty {
            sectionTitle("Artists")
            ForEach(artists.prefix(Self.sectionLimit)) { artist in
                NavigationLink(value: OfflineRoute.artist(artist.id)) {
                    OfflineRow(title: artist.name, detail: OfflineLibraryView.count(artist.songs.count, "song")) {
                        CoverArtImage(coverArt: artist.coverArt, size: 56, cornerRadius: 28,
                                      placeholderName: artist.name, placeholderKind: .artist)
                    }
                }
                .offlineRowStyle()
            }
        }
        if !albums.isEmpty {
            sectionTitle("Albums")
            ForEach(albums.prefix(Self.sectionLimit)) { album in
                NavigationLink(value: OfflineRoute.album(album.id)) {
                    OfflineRow(title: album.name, detail: album.artist) {
                        CoverArtImage(coverArt: album.coverArt, size: 56, cornerRadius: 8,
                                      placeholderName: album.name, placeholderKind: .album)
                    }
                }
                .offlineRowStyle()
            }
        }
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.title3.weight(.semibold))
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 4)
            .clearRow()
    }
}
