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
    /// The Files picker: opened from the empty page with no server, and once on arrival
    /// from the onboarding's "Use Without a Server".
    @State private var importing = false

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

                    if library.songs.isEmpty && !serverManager.hasServer {
                        // No server to download from: the way in is the Files app.
                        ContentUnavailableView {
                            Label("Nothing on This iPhone Yet", systemImage: "folder")
                        } description: {
                            Text("Import songs from the Files app and play them on this iPhone.")
                        } actions: {
                            Button("Import from Files") { importing = true }
                                .buttonStyle(.borderedProminent)
                                .tint(accentColor)
                        }
                        .padding(.top, 60)
                    } else if library.songs.isEmpty {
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
        .musicFileImporter(isPresented: $importing)
        .onAppear {
            library.refresh()
            consumePendingMix()
            if DownloadManager.shared.importOnOpen {
                DownloadManager.shared.importOnOpen = false
                importing = true
            }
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
        let nonstop = library.nonstop
        if nonstop != nil || !mixes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Made For You").font(Self.sectionFont).padding(.horizontal)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        if let nonstop { NonstopCard(mix: nonstop, size: 150, cornerRadius: 12) }
                        ForEach(mixes) { mix in
                            NavigationLink(value: OfflineRoute.mix(mix.id)) {
                                EditorialMixCover(mix: mix, size: 150, cornerRadius: 12)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("\(mix.title), \(mix.subtitle)"))
                            .contextMenu { OfflineMenu(songs: mix.songs, name: mix.title, source: .mix(id: mix.id, name: mix.title)) }
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }

        let albums = Array(library.recentAlbums.prefix(20))
        if !albums.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                NavigationLink(value: OfflineRoute.recentAlbums) { sectionHeader("Recently Downloaded") }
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
                                    Marquee(key: item.snapshot.name, alignment: .leading) {
                                        Text(item.snapshot.name)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(.primary)
                                    }
                                    Text("\(item.available.count) of \(item.snapshot.songCount) songs")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(width: 150)
                            }
                            .buttonStyle(.plain)
                            .contextMenu { OfflineMenu(songs: item.available, name: item.snapshot.name, source: .playlist(id: item.snapshot.id, name: item.snapshot.name)) }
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
                                    CoverArtImage(coverArt: artist.portrait ?? artist.coverArt, size: Self.artistCircle,
                                                  cornerRadius: Self.artistCircle / 2,
                                                  fallbackCoverArt: artist.coverArt,
                                                  placeholderName: artist.name, placeholderKind: .artist)
                                    Marquee(key: artist.name) {
                                        Text(artist.name)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(.primary)
                                    }
                                }
                                .frame(width: Self.artistCircle)
                            }
                            .buttonStyle(.plain)
                            .contextMenu { OfflineMenu(songs: artist.songs, name: artist.name, source: .artist(id: artist.id, name: artist.name)) }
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
                    .overlay { PlayingCover(id: song.id) }
                VStack(alignment: .leading, spacing: 2) {
                    PlayingTitle(song: song)
                    MarqueeText(text: song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"), font: .caption, color: .secondary, alignment: .leading)
                }
            }
            .frame(width: 220, alignment: .leading)
            .padding(.trailing, 12)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Search, offline

/// What is on this iPhone, read once for Search: the online search's own engine (accents,
/// typos, words across title and artist, operators) over what plays offline.
struct OfflineSearchCorpus {
    typealias Playlist = (snapshot: OfflinePlaylistSnapshot, available: [Song])

    struct Found {
        var songs: [Song] = [], albums: [OfflineAlbum] = [], artists: [OfflineArtist] = [], playlists: [Playlist] = []
        var corrected: String?
        var isEmpty: Bool { songs.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty }
    }

    private let songs: [Song], albums: [OfflineAlbum], artists: [OfflineArtist], playlists: [Playlist]
    private let songDocs, albumDocs, artistDocs, playlistDocs: [LocalSearch.Doc]
    private let vocabulary: LocalSearch.Vocabulary

    init(songs: [Song], playlists: [Playlist] = [], portraits: [String: String] = [:]) {
        self.songs = songs
        self.playlists = playlists
        albums = OfflineAlbum.group(songs)
        artists = OfflineArtist.group(songs, portraits: portraits)
        songDocs = songs.map {
            LocalSearch.Doc(title: $0.title, artist: $0.artist, album: $0.album,
                            genre: $0.genreNames.joined(separator: " "), year: $0.year, popularity: $0.playCount ?? 0)
        }
        albumDocs = albums.map {
            LocalSearch.Doc(artist: $0.artist, album: $0.name, genre: $0.songs.first?.genreNames.joined(separator: " "),
                            year: $0.songs.first?.year, popularity: $0.songs.count)
        }
        artistDocs = artists.map { LocalSearch.Doc(artist: $0.name, popularity: $0.songs.count) }
        playlistDocs = playlists.map { LocalSearch.Doc(title: $0.snapshot.name) }
        vocabulary = LocalSearch.Vocabulary(songDocs + albumDocs + artistDocs + playlistDocs)
    }

    func search(_ raw: String) -> Found {
        let (query, changes) = LocalSearch.corrected(LocalSearch.parse(raw), vocabulary: vocabulary)
        return Found(songs: LocalSearch.search(query, in: songDocs, limit: 100).map { songs[$0] },
                     albums: LocalSearch.search(query, in: albumDocs, limit: 40).map { albums[$0] },
                     artists: LocalSearch.search(query, in: artistDocs, limit: 20).map { artists[$0] },
                     playlists: LocalSearch.search(query, in: playlistDocs, limit: 20).map { playlists[$0] },
                     corrected: changes.isEmpty ? nil : LocalSearch.rewrite(raw, changes: changes))
    }
}

/// Search as online — the title, the field, results by kind — over the songs on this iPhone.
struct OfflineSearchView: View {
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @State private var library = OfflineLibrary.shared
    @State private var query = ""
    @State private var navPath = NavigationPath()
    @State private var scrollY: CGFloat = 0

    @State private var corpus: OfflineSearchCorpus?
    @State private var found = OfflineSearchCorpus.Found()
    @State private var lyricMatches: [(song: Song, line: String)] = []
    /// What `found` answers: "nothing matches" waits for the query on screen to be read.
    @State private var searched = ""
    /// Sections opened by their See All.
    @State private var expanded: Set<String> = []

    /// As online: a few of each kind, the rest behind See All.
    private static let sectionLimit = 4
    private var typed: String { query.trimmingCharacters(in: .whitespaces) }

    private func search() async {
        let typed = typed
        expanded = []
        guard !typed.isEmpty else { found = .init(); lyricMatches = []; searched = ""; return }
        // Each keystroke cancels the last: only a pause is worth reading the library for.
        try? await Task.sleep(for: .milliseconds(120))
        if Task.isCancelled { return }
        let songs = library.songs, playlists = library.playlists, portraits = library.portraits
        let known = corpus
        let (read, answer) = await Task.detached(priority: .userInitiated) {
            let corpus = known ?? OfflineSearchCorpus(songs: songs, playlists: playlists, portraits: portraits)
            return (corpus, corpus.search(typed))
        }.value
        if Task.isCancelled { return }
        corpus = read
        found = answer
        // The words of a song that is here, unless it is among the results already.
        let here = Set(songs.map(\.id)).subtracting(answer.songs.map(\.id))
        lyricMatches = LyricsIndex.shared.search(typed).filter { here.contains($0.song.id) }
        searched = typed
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
        // Read again on the next search: songs may have come or gone in between.
        .onAppear { library.refresh(); corpus = nil }
        .task(id: query) { await search() }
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
        if let suggestion = found.corrected {
            Button { query = suggestion } label: {
                HStack(spacing: 4) {
                    Text("Did you mean:").font(.subheadline).foregroundStyle(.secondary)
                    Text(suggestion).font(.subheadline.bold()).foregroundStyle(accentColor)
                }
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .clearRow()
        }
        ForEach(SearchSectionOrder.sections(query: typed, songTitles: found.songs.map(\.title),
                                            albumNames: found.albums.map(\.name), artistNames: found.artists.map(\.name),
                                            playlistNames: found.playlists.map(\.snapshot.name)), id: \.self) { kind in
            section(kind)
        }
        if !lyricMatches.isEmpty {
            header("In Lyrics", "lyrics", lyricMatches.count)
            ForEach(shown(lyricMatches, "lyrics"), id: \.song.id) { match in
                SongRowView(song: match.song, scrollsTitle: true, lyricLine: match.line) {
                    player.playSong(match.song, source: .search(query: typed))
                }
                .offlineRowStyle()
            }
        }
        if searched == typed, found.isEmpty, lyricMatches.isEmpty {
            Text("Nothing on this iPhone matches “\(typed)”.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
                .clearRow()
        }
    }

    @ViewBuilder
    private func section(_ kind: String) -> some View {
        switch kind {
        case "songs" where !found.songs.isEmpty:
            header("Songs", kind, found.songs.count)
            // A tap plays the song with autoplay behind it, as online.
            ForEach(shown(found.songs, kind)) { song in
                SongRowView(song: song, scrollsTitle: true) { player.playSong(song, source: .search(query: typed)) }
                    .offlineRowStyle()
            }
        case "artists" where !found.artists.isEmpty:
            header("Artists", kind, found.artists.count)
            ForEach(shown(found.artists, kind)) { artist in
                NavigationLink(value: OfflineRoute.artist(artist.id)) {
                    OfflineRow(title: artist.name, detail: OfflineLibraryView.count(artist.songs.count, "song")) {
                        CoverArtImage(coverArt: artist.portrait ?? artist.coverArt, size: 56, cornerRadius: 28,
                                      fallbackCoverArt: artist.coverArt,
                                      placeholderName: artist.name, placeholderKind: .artist)
                    }
                }
                .contextMenu { OfflineMenu(songs: artist.songs, name: artist.name, source: .artist(id: artist.id, name: artist.name)) }
                .offlineRowStyle()
            }
        case "albums" where !found.albums.isEmpty:
            header("Albums", kind, found.albums.count)
            ForEach(shown(found.albums, kind)) { album in
                NavigationLink(value: OfflineRoute.album(album.id)) {
                    OfflineRow(title: album.name, detail: album.artist.displayCredit) {
                        CoverArtImage(coverArt: album.coverArt, size: 56, cornerRadius: 8,
                                      placeholderName: album.name, placeholderKind: .album)
                    }
                }
                .contextMenu { OfflineMenu(songs: album.songs, name: album.name, source: .album(id: album.id, name: album.name)) }
                .offlineRowStyle()
            }
        case "playlists" where !found.playlists.isEmpty:
            header("Playlists", kind, found.playlists.count)
            ForEach(shown(found.playlists, kind), id: \.snapshot.id) { item in
                NavigationLink(value: OfflineRoute.playlist(item.snapshot.id)) {
                    OfflineRow(title: item.snapshot.name, detail: OfflineLibraryView.count(item.available.count, "song")) {
                        PlaylistCoverView(playlistId: item.snapshot.id, coverArt: item.snapshot.coverArt,
                                          size: 56, cornerRadius: 8, placeholderName: item.snapshot.name)
                    }
                }
                .contextMenu { OfflineMenu(songs: item.available, name: item.snapshot.name, source: .playlist(id: item.snapshot.id, name: item.snapshot.name)) }
                .offlineRowStyle()
            }
        default:
            EmptyView()
        }
    }

    private func shown<T>(_ all: [T], _ kind: String) -> [T] {
        expanded.contains(kind) ? all : Array(all.prefix(Self.sectionLimit))
    }

    private func header(_ title: LocalizedStringKey, _ kind: String, _ total: Int) -> some View {
        SearchSectionHeader(title: title, hidden: total - Self.sectionLimit, isExpanded: expanded.contains(kind)) {
            expanded.formSymmetricDifference([kind])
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
