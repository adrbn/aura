import SwiftUI

struct AlbumDetailView: View {
    let albumId: String

    @Environment(ServerManager.self) private var serverManager
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @State private var album: AlbumWithSongs?
    @State private var isLoading = true
    @State private var isStarred = false
    @State private var notes: String?
    /// The server's own answer is in: the phone's copy shown before it may lack the songs.
    @State private var serverAnswered = false
    /// The colour of the cover's foot, which the whole page takes on the iPhone.
    @State private var footTint: (key: String, color: UIColor)?
    /// A cover whose colour could not be read (no art on the server): shown as it comes.
    @State private var footMissing: String?
    @State private var heroScroll = CoverHeroScroll()
    /// The artist's other albums on the server, newest first, for the row closing the page.
    @State private var moreByArtist: (artist: String, albums: [Album])?
    /// When the artist has nothing else on the server: artists like them that it holds.
    @State private var similarArtists: [Artist] = []
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private var wide: Bool { horizontalSizeClass == .regular }
    #if !APPSTORE_BUILD
    /// The release the album is a copy of, when the sideload build can get what it's missing.
    @State private var edition: AlbumCompletion.Edition?
    #endif

    var body: some View {
        #if os(iOS)
        if let imported = ImportedLibrary.album(albumId) {
            OfflineAlbumDetailView(album: imported)
        } else {
            serverPage
        }
        #else
        serverPage
        #endif
    }

    private var serverPage: some View {
        Group {
            if let album = album {
                List {
                    coverHero(album)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)

                    // An album the server lists without a song: its files moved or are still
                    // being imported. Said, rather than a page that ends at its buttons.
                    if serverAnswered, (album.song ?? []).isEmpty {
                        VStack(spacing: 12) {
                            Text("No songs found").foregroundStyle(.secondary)
                            Button("Retry") { Task { await loadAlbum() } }
                                .buttonStyle(.bordered)
                        }
                            .font(.subheadline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }

                    // Song list
                    if let songs = album.song {
                        let isSingle = songs.count <= 1
                        let multiDisc = Set(songs.compactMap(\.discNumber)).count > 1
                        ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                            // Each disc of a multi-disc release under its own heading.
                            if multiDisc, let disc = song.discNumber,
                               index == 0 || songs[index - 1].discNumber != disc {
                                Text("Disc \(disc)")
                                    .font(.headline)
                                    .foregroundStyle(.secondary)
                                    .padding(.top, index == 0 ? 0 : 12)
                                    .listRowSeparator(.hidden)
                                    .listRowBackground(Color.clear)
                            }
                            SongRowView(
                                song: song,
                                showArt: false,
                                showArtist: !isSingle,
                                tappableArtist: false,
                                showTrackNumber: true,
                                scrollsTitle: true
                            ) {
                                player.playSong(song, fromQueue: songs, startIndex: index, source: .album(id: album.id, name: album.name))
                            }
                            .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding,
                                                      leading: 16,
                                                      bottom: AppSettings.shared.listDensity.verticalPadding,
                                                      trailing: 16))
                        }

                        // The count closes the list, as a record sleeve does, rather than
                        // heading it: alone on a row above the first song it sat in a
                        // full-height list row, a caption adrift in empty space.
                        ListSummaryRow(text: ListSummaryRow.text(year: album.year, songs: songs, seconds: album.duration))
                    }

                    #if !APPSTORE_BUILD
                    if let edition {
                        MissingSongsSection(album: album, edition: edition)
                    }
                    #endif

                    if let more = moreByArtist, !more.albums.isEmpty {
                        MoreByArtistRow(artist: more.artist, albums: more.albums)
                    } else if !similarArtists.isEmpty {
                        SimilarArtistsRow(artists: similarArtists)
                    }

                    if let notes { AboutSection(text: notes) }

                    ListEndSpacer()
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
                .followsFetchCard()
                .modifier(AlbumPageChrome(title: album.name,
                                          page: pageColor, scroll: heroScroll))
                .environment(\.appAccentColor, highlight)
            } else if isLoading {
                List {
                    SkeletonAlbumHeader()
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)

                    ForEach(0..<8, id: \.self) { _ in
                        SkeletonSongRow()
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Color.themeBg)
                .scrollIndicators(.hidden)
            } else {
                loadFailedView
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    let songs = album?.song ?? []
                    // In the menu, not a button of its own over the cover's corner, where
                    // a cover's logo often sits. Its progress shows in the downloads card.
                    if let album {
                        if DownloadManager.shared.isGroupDownloading(albumId) {
                            Button { toggleDownload(album) } label: {
                                Label("Cancel Download", systemImage: "xmark.circle")
                            }
                        } else if DownloadManager.shared.allDownloaded(songs.map(\.id)) {
                            Button {} label: {
                                Label("Downloaded", systemImage: "checkmark.circle.fill")
                            }
                        } else {
                            Button { toggleDownload(album) } label: {
                                Label("Download Album", systemImage: "arrow.down.circle")
                            }
                        }
                        Divider()
                    }
                    Button { player.playNext(songs, name: album?.name ?? "") } label: {
                        Label("Play Next", systemImage: "text.insert")
                    }
                    Button { player.addToQueue(songs) } label: {
                        Label("Add to Queue", systemImage: "text.append")
                    }
                    Button { player.startAlbumRadio(songs: songs) } label: {
                        Label("Start Radio", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    if !Song.isLocalId(albumId) {
                        Button { ServerLink.share(albumId) } label: {
                            Label("Share Link", systemImage: "link")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis").rotationEffect(.degrees(90))
                }
                .tint(.primary)
                .disabled((album?.song ?? []).isEmpty)
                .coverDisc(true)
            }
            .coverGlass(true)
        }
        .auraSettleTopBar()
        .task { await loadAlbum() }
        .task { await loadNotes() }
        .task(id: album?.artistId) { await loadMoreByArtist() }
        .task(id: album?.coverArt) {
            guard let key = album?.coverArt, footColor == nil else { return }
            // From the small copy: the page waits for this colour, and waiting on the
            // full-width picture left a black page for seconds on a slow cover (SABLE, fABLE).
            // The big picture comes in over it on its own.
            let color = await PageTint.foot(key)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) {
                if let color { footTint = (key, color) } else { footMissing = key }
            }
        }
        #if !APPSTORE_BUILD
        .task(id: album?.id) {
            guard let album, ReleaseFetcher.shared.isAvailable else { return }
            let found = await AlbumCompletion.edition(of: album)
            // The section comes in once the page is up: faded in, not dropped in.
            withAnimation(.easeOut(duration: 0.35)) { edition = found }
        }
        // Songs got for it join the list as soon as the server has them.
        .onChange(of: arrivals) { _, _ in Task { await loadAlbum() } }
        #endif
    }

    /// The cover's foot colour: read from a copy already in hand when there is one, so the
    /// page and the cover open together; otherwise once the small copy is fetched.
    private var footColor: UIColor? {
        guard let key = album?.coverArt else { return nil }
        if let tint = footTint, tint.key == key { return tint.color }
        return PageTint.footNow(key)
    }

    /// The page's colour on the iPhone: the cover's foot, the canvas until it's read.
    private var pageColor: Color {
        footColor.map { Color(uiColor: $0) } ?? Color.themeBg
    }

    /// The cover waits for its colour: shown before it, its bare bottom edge (or the
    /// placeholder) appeared first and the dissolve a moment later.
    private var coverReady: Bool {
        guard let key = album?.coverArt else { return true }
        return footColor != nil || footMissing == key
    }

    /// The page's own colour for what the app's accent would mark: a light shade of the
    /// page's hue (white on a grey page). The accent clashed with the cover's colours.
    private var highlight: Color {
        CoverHeroKit.highlight(on: footColor) ?? accentColor
    }

    private func coverHero(_ album: AlbumWithSongs) -> some View {
        CoverHero(page: pageColor, scroll: heroScroll, ready: coverReady,
                  animatedCoverArt: album.coverArt,
                  coverActions: [
                    CoverMenuAction(title: String(localized: "Save Cover Art"), systemImage: "square.and.arrow.down") {
                        CoverArtSaver.save(coverArt: album.coverArt)
                    },
                  ]) { side in
            CoverArtAsyncImage(coverArt: album.coverArt, size: side,
                               fallbackCoverArt: album.song?.lazy.compactMap(\.coverArt).first { $0 != album.coverArt },
                               placeholderName: album.name, placeholderKind: .album, cornerRadius: 0,
                               knownMissing: footMissing == album.coverArt)
        } titles: {
            CoverHeroKit.name(album.name)
            TappableArtistText(
                artistString: album.artist ?? String(localized: "Unknown Artist"),
                primaryArtistId: album.artistId,
                font: .title3,
                foregroundStyle: AnyShapeStyle(.white.opacity(0.92)),
                tappableStyle: AnyShapeStyle(.white.opacity(0.92)),
                // Too many names for one line: they scroll by, each still a link.
                scrolls: true,
                scrollAlignment: wide ? .leading : .center,
                credits: album.artists
            )
            Self.facts(genre: album.genre, year: album.year, songs: album.song ?? [])
                .padding(.top, 2)
        } buttons: {
            heroButtons(album)
        }
    }

    private func heroButtons(_ album: AlbumWithSongs) -> some View {
        let songs = album.song ?? []
        return HStack(spacing: 16) {
            CoverHeroKit.circle("shuffle") {
                if !songs.isEmpty { player.playShuffled(songs, source: .album(id: album.id, name: album.name)) }
            }
            CoverHeroKit.play(page: pageColor) {
                if let first = songs.first {
                    player.playSong(first, fromQueue: songs, source: .album(id: album.id, name: album.name))
                }
            }
            CoverHeroKit.circle(isStarred ? "heart.fill" : "heart") { toggleAlbumStar() }
        }
    }

    private func toggleDownload(_ album: AlbumWithSongs) {
        guard let songs = album.song, !songs.isEmpty else { return }
        if DownloadManager.shared.isGroupDownloading(albumId) {
            DownloadManager.shared.cancelGroupDownload(albumId)
        } else {
            Task { await DownloadManager.shared.downloadAlbum(songs, groupId: albumId, name: album.name) }
        }
    }

    /// Genre, year and, when every file on it is, "Lossless": the line a sleeve's spine carries.
    static func facts(genre: String?, year: Int?, songs: [Song]) -> some View {
        let lossless = !songs.isEmpty && songs.allSatisfy(Self.isLossless)
        let words = [genre ?? songs.first?.genre, (year ?? songs.first?.year).map(String.init)]
            .compactMap { $0 }.filter { !$0.isEmpty }
        return HStack(spacing: 4) {
            // The one line that keeps the middle dot, as Apple Music's album pages do:
            // commas read it as a sentence, and one ran into the Lossless mark.
            Text(words.joined(separator: " · "))
            if lossless {
                if !words.isEmpty { Text(verbatim: "·") }
                Image(systemName: "waveform")
                Text(verbatim: "Lossless")
            }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private static let losslessSuffixes: Set<String> = ["flac", "alac", "wav", "aiff", "aif", "ape", "wv", "dsf", "dff"]
    static func isLossless(_ song: Song) -> Bool {
        if let s = song.suffix?.lowercased(), losslessSuffixes.contains(s) { return true }
        return song.contentType?.lowercased().contains("alac") == true
    }

    #if !APPSTORE_BUILD
    private var arrivals: Int {
        guard let id = edition?.release.id else { return 0 }
        return ReleaseFetcher.shared.fetches.filter { $0.release.id == id && $0.stage == .ready }.count
    }
    #endif


    /// Shown when the album couldn't be loaded (e.g. the server is unreachable)
    /// so navigating in never leaves a blank screen.
    private var loadFailedView: some View {
        ContentUnavailableView {
            Label("Couldn't load album",
                  systemImage: serverManager.hasNetwork ? "exclamationmark.icloud" : "wifi.slash")
        } description: {
            Text("Check your connection or server, then try again.")
        } actions: {
            Button("Retry") {
                Task { await loadAlbum() }
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(Color.appAccent.onFill)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.themeBg)
    }

    /// What this session last showed of each album, heart included.
    @MainActor private static var shown: [String: (album: AlbumWithSongs, isStarred: Bool)] = [:]

    private func loadAlbum() async {
        if album == nil, let last = Self.shown[albumId] {
            album = last.album
            isStarred = last.isStarred
            isLoading = false
        }
        // Drawn from the phone at once; the server's answer below replaces it.
        if album == nil, let local = LibraryIndex.shared.album(albumId) {
            album = local.album
            isStarred = local.isStarred
            isLoading = false
        }
        if album == nil { isLoading = true }
        guard let server = serverManager.currentServer else {
            await MainActor.run { isLoading = false }
            return
        }
        do {
            let result: AlbumWithSongs
            do {
                result = try await SubsonicClient.shared.getAlbum(server: server, id: albumId)
            } catch {
                // An id kept from before the server refiled the song (a single folded into
                // its album): the song itself knows where it lives now.
                guard let song = player.queue.first(where: { $0.albumId == albumId }),
                      let fresh = try? await SubsonicClient.shared.getSong(server: server, id: song.id),
                      let moved = fresh.albumId, moved != albumId else { throw error }
                result = try await SubsonicClient.shared.getAlbum(server: server, id: moved)
            }
            // Check if album is starred
            let starred = try? await SubsonicClient.shared.getStarred2(server: server)
            let albumStarred = starred?.album?.contains(where: { $0.id == albumId }) ?? false
            await MainActor.run {
                album = result
                serverAnswered = true
                isStarred = albumStarred
                isLoading = false
                Self.shown[albumId] = (result, albumStarred)
            }
        } catch {
            AppLogger.shared.log("❌ Album load error: \(error.localizedDescription)")
            await MainActor.run { isLoading = false }
        }
    }

    private func loadMoreByArtist() async {
        guard let artistId = album?.artistId, moreByArtist == nil,
              let server = serverManager.currentServer,
              let artist = try? await SubsonicClient.shared.getArtist(server: server, id: artistId) else { return }
        let others = (artist.album ?? []).filter { $0.id != albumId }
            .sorted { ($0.year ?? 0) > ($1.year ?? 0) }
        // Comes in once the page is up: faded in, not dropped in.
        withAnimation(.easeOut(duration: 0.35)) { moreByArtist = (artist.name, others) }
        // Nothing else by them: the server's similar artists, only those it holds.
        guard others.isEmpty,
              let similar = try? await SubsonicClient.shared.getArtistInfo2(server: server, id: artistId, count: 12).similarArtist,
              !similar.isEmpty else { return }
        let artists = similar.map {
            Artist(id: $0.id, name: $0.name, coverArt: $0.coverArt ?? "ar-\($0.id)", albumCount: $0.albumCount,
                   starred: nil, artistImageUrl: nil, playCount: nil)
        }
        withAnimation(.easeOut(duration: 0.35)) { similarArtists = artists }
    }

    @MainActor private static var shownNotes: [String: String?] = [:]

    private func loadNotes() async {
        if let last = Self.shownNotes[albumId] { notes = last; return }
        guard let server = serverManager.currentServer,
              let info = try? await SubsonicClient.shared.getAlbumInfo2(server: server, id: albumId) else { return }
        notes = AboutSection.clean(info.notes)
        Self.shownNotes[albumId] = notes
    }

    private func toggleAlbumStar() {
        guard let server = serverManager.currentServer else { return }
        let wasStarred = isStarred
        isStarred.toggle()
        Self.shown[albumId]?.isStarred = isStarred
        Task {
            do {
                if wasStarred {
                    try await SubsonicClient.shared.unstar(server: server, id: albumId, type: .album)
                } else {
                    try await SubsonicClient.shared.star(server: server, id: albumId, type: .album)
                }
            } catch {
                await MainActor.run {
                    isStarred = wasStarred
                    Self.shown[albumId]?.isStarred = wasStarred
                }
            }
        }
    }
}

/// A cover page's scroll, read only where it is drawn. Held by the page as a plain value, a
/// pull at the top rebuilt the whole page — every song row — on every frame of the stretch.
@Observable final class CoverHeroScroll {
    var stretch: CGFloat = 0
    var showsTitle = false
}

/// The album list's surroundings. The page runs up under the status bar and takes the cover's
/// colour whole; the bar gets the name back, and a band of that colour, once the cover has
/// scrolled away.
struct AlbumPageChrome: ViewModifier {
    let title: String
    let page: Color
    let scroll: CoverHeroScroll
    /// The cover's, see `CoverHero`.
    var ratio: CGFloat = 1
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        // No pull to refresh: a pull stretches the cover, and the spinner's room pushed the
        // cover down off the top instead.
        let nameTop = CoverHeroKit.nameTop(wide: horizontalSizeClass == .regular, ratio: ratio)
        content
            .ignoresSafeArea(.container, edges: .top)
            .contentMargins(.top, 0, for: .scrollContent)
            .onScrollGeometryChange(for: ArtistHeroScroll.self) { geo in
                let y = geo.contentOffset.y + geo.contentInsets.top
                // The band and the bar's name arrive as the album's name reaches the buttons.
                return ArtistHeroScroll(stretch: max(0, -y),
                                        showsTitle: y > nameTop - TabChrome.windowSafeTop - 50)
            } action: { _, new in
                if scroll.stretch != new.stretch { scroll.stretch = new.stretch }
                if scroll.showsTitle != new.showsTitle { scroll.showsTitle = new.showsTitle }
            }
            .auraScrollEdgeEffectHidden(true)
            .overlay(alignment: .top) {
                LinearGradient(stops: [.init(color: page, location: 0),
                                       .init(color: page, location: 0.7),
                                       .init(color: page.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: TabChrome.windowSafeTop + 56)
                    .ignoresSafeArea(edges: .top)
                    .opacity(scroll.showsTitle ? 1 : 0)
                    .animation(.easeOut(duration: 0.2), value: scroll.showsTitle)
                    .allowsHitTesting(false)
            }
            .background(page.ignoresSafeArea())
            .tintsBottomChrome(page)
            .environment(\.colorScheme, .dark)
            .toolbarColorScheme(.dark, for: .navigationBar)
            // The back arrow in white, not the app's accent: on a cover's colour the
            // accent clashed. The page's own buttons already take its colour.
            .tint(.white)
            .navigationTitle(scroll.showsTitle ? title : "")
            // Our own back button on the same dark disc as the page's other buttons: the
            // system's glass turned light grey over a bright cover, even over a dark disc.
            // The edge swipe back still works (UINavigationController+SwipeBack).
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 17, weight: .semibold))
                    }
                    // Plain: the bar's own button shape showed as a square for a moment
                    // as the page came in, before the disc.
                    .buttonStyle(.plain)
                    .coverDisc(true)
                    .accessibilityLabel(Text("Back"))
                }
                .coverGlass(true)
            }
            .animation(.easeOut(duration: 0.35), value: page)
    }
}

/// Apple Music's album opening, for the library's albums, Deezer's releases and
/// the albums kept offline alike: the cover edge to edge under the status bar and seen almost
/// whole, its last fifth going soft and dissolving into the page's colour; the name, the
/// artist and the sleeve's line just beneath it, then the buttons. On a wide screen (iPad, a
/// Duo open) the cover would fill it: it stands square at the left on its colour, the name
/// beside it, as on the Mac.
struct CoverHero<Cover: View, Titles: View, Buttons: View>: View {
    let page: Color
    /// The pull at the top, read here only: the cover redraws as it stretches, not the page.
    var scroll: CoverHeroScroll? = nil
    /// Held back until the page's colour is known, so cover and dissolve arrive together.
    var ready = true
    /// A library album's moving cover, played over the still one.
    var animatedCoverArt: String? = nil
    var coverActions: [CoverMenuAction] = []
    /// The cover's height for its width, on a phone. Under 1 only where the cover is a drawing
    /// rather than a picture, which loses nothing by being shorter: Favourites' heart.
    var ratio: CGFloat = 1
    /// The picture, square at the side it is given and without rounded corners.
    @ViewBuilder let cover: (CGFloat) -> Cover
    @ViewBuilder let titles: () -> Titles
    @ViewBuilder let buttons: () -> Buttons

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        if horizontalSizeClass == .regular { beside } else { stacked }
    }

    private var beside: some View {
        let side = CoverHeroKit.wideSide
        let shape = RoundedRectangle(cornerRadius: 12)
        return HStack(alignment: .bottom, spacing: 28) {
            ZStack {
                cover(side)
                if let animatedCoverArt { AnimatedCoverOverlay(coverArt: animatedCoverArt) }
            }
            .frame(width: side, height: side)
            .clipShape(shape)
            .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
            .opacity(ready ? 1 : 0)
            .modifier(CoverActions(actions: coverActions, cornerRadius: 12))

            VStack(alignment: .leading, spacing: 4) {
                titles()
                buttons()
                    .padding(.top, 14)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // The rows' own margin, so the cover stands on the same edge as the songs under it.
        .padding(.horizontal, 16)
        .padding(.top, CoverHeroKit.wideTop)
        .padding(.bottom, 24)
    }

    private var stacked: some View {
        let side = PlatformScreen.size.width
        let height = CoverHeroKit.phoneHeight(ratio)
        // A drawing is made at the height; a picture stays square and is cut to it, rather
        // more at the foot than at the top, so a face stays as high in what is left.
        let square = ratio < 1 ? height : side
        func cut(_ picture: some View) -> some View {
            picture
                .frame(width: side, height: square)
                .offset(y: (square - height) * 0.1)
                .frame(width: side, height: height)
                .clipped()
        }
        let sides = PlatformScreen.Window.shared.sides
        let stretch = scroll?.stretch ?? 0
        return ZStack(alignment: .top) {
            ZStack {
                cut(cover(square))
                if let animatedCoverArt { cut(AnimatedCoverOverlay(coverArt: animatedCoverArt)) }
                // The foot goes soft before it turns to colour, as Apple Music's does.
                cut(cover(square))
                    .blur(radius: 22, opaque: true)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0.76),
                                                 .init(color: .black, location: 0.94)],
                                         startPoint: .top, endPoint: .bottom))
                    .allowsHitTesting(false)
                // Under the dissolve, or its foot cut a step into the page's colour.
                SideColumnShade()
                    .frame(maxWidth: .infinity, alignment: sides.leading > 0 ? .leading : .trailing)
                LinearGradient(stops: [.init(color: page.opacity(0), location: 0.78),
                                       .init(color: page.opacity(0.8), location: 0.93),
                                       .init(color: page, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)
                // Just enough shade for the clock on a bright cover.
                LinearGradient(colors: [.black.opacity(0.22), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: TabChrome.windowSafeTop + 20)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
            }
            .frame(width: side, height: height)
            .clipped()
            .opacity(ready ? 1 : 0)
            .modifier(CoverActions(actions: coverActions, cornerRadius: 0))
            // Pulled down, the cover grows from its foot instead of opening a gap above it.
            .scaleEffect(1 + stretch / height, anchor: .bottom)
            // From the window's own edge: centred on the page, it stopped short beside the
            // iPhone Duo's column of bars.
            .frame(width: PlatformScreen.contentWidth, alignment: .leading)
            .offset(x: -sides.leading)

            VStack(spacing: 4) {
                titles()
                buttons()
                    .padding(.top, 14)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.top, CoverHeroKit.nameTop(wide: false, ratio: ratio))
            .padding(.bottom, 18)
        }
        .frame(width: PlatformScreen.contentWidth)
    }
}

private struct CoverActions: ViewModifier {
    let actions: [CoverMenuAction]
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        if actions.isEmpty { content } else { content.coverMenu(cornerRadius: cornerRadius, actions: actions) }
    }
}

/// The page's name, whole, on as many lines as it takes: never cut short with "…".
private struct CoverHeroName: View {
    let text: String
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                Text(text).auraDisplay(44)
            } else {
                Text(text).font(.title2.bold())
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The cover hero's parts every page draws the same way.
@MainActor
enum CoverHeroKit {
    /// A drawing is shorter than a picture's square, so the rows start higher.
    static let drawingRatio: CGFloat = 0.6
    /// A wide screen's square cover, and how far down it starts: clear of the bar's buttons.
    static var wideSide: CGFloat { min(340, max(220, PlatformScreen.size.width * 0.3)) }
    static var wideTop: CGFloat { TabChrome.windowSafeTop + 60 }

    /// Where the name starts: just under the cover, where Apple Music puts it, so the
    /// picture is seen whole rather than half under the type. Beside a wide screen's cover,
    /// about halfway down it.
    static func nameTop(wide: Bool, ratio: CGFloat = 1) -> CGFloat {
        wide ? wideTop + wideSide / 2 : phoneHeight(ratio) + 14
    }

    /// The cover's height on a phone: square, but never more of the screen than a tall iPhone
    /// gives it. A closed iPhone Duo is wide and short: the square hid the buttons and the songs.
    static func phoneHeight(_ ratio: CGFloat, on screen: CGSize? = nil) -> CGFloat {
        let screen = screen ?? PlatformScreen.size
        return min(screen.width * ratio, screen.height * 0.47)
    }

    static func name(_ text: String) -> some View { CoverHeroName(text: text) }

    /// The white pill in the middle, its word in the page's colour.
    static func play(page: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "play.fill")
                Text("Play").lineLimit(1).minimumScaleFactor(0.6)
            }
            .font(.headline)
            .foregroundStyle(page)
            .padding(.horizontal, 12)
            .frame(width: 168, height: 48)
            .background(.white, in: Capsule())
        }
        .buttonStyle(.borderless)
    }

    static func circle(_ symbol: String, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 48, height: 48)
                .background(.white.opacity(0.16), in: Circle())
        }
        .buttonStyle(.borderless)
    }

    /// The page's own colour for what the app's accent would mark: a light shade of the
    /// page's hue (white on a grey page). The accent clashed with the cover's colours.
    static func highlight(on page: UIColor?) -> Color? {
        guard let page else { return nil }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        page.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        // Yellows and greens are light already: as pale as the others, they read as white.
        return s < 0.12 ? .white : Color(hue: h, saturation: (0.09...0.52).contains(h) ? 0.62 : 0.38, brightness: 1)
    }
}

/// Under the only release an artist has on the server, artists like them that it also holds:
/// the page ends on somewhere to go, as with the artist's other albums.
struct SimilarArtistsRow: View {
    let artists: [Artist]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Similar Artists")
                .font(.title2.bold())
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 16)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(artists) { ArtistCardView(artist: $0, size: 110) }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.top, 20)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }
}

/// Under an album, the artist's other albums on the server, as Apple Music closes its pages:
/// a page of one or two songs then ends on somewhere to go, not on empty colour.
struct MoreByArtistRow: View {
    let artist: String
    let albums: [Album]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("More by \(artist)")
                .font(.title2.bold())
                .lineLimit(1)
                .padding(.horizontal, 16)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(albums) { AlbumCardView(album: $0, size: 150) }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.top, 20)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }
}
