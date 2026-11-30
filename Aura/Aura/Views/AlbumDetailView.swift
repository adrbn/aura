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
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private var wide: Bool { horizontalSizeClass == .regular }
    private var headerLayout: AnyLayout {
        wide ? AnyLayout(HStackLayout(alignment: .bottom, spacing: 24)) : AnyLayout(VStackLayout(spacing: 12))
    }
    #if !APPSTORE_BUILD
    /// The release the album is a copy of, when the sideload build can get what it's missing.
    @State private var edition: AlbumCompletion.Edition?
    #endif

    var body: some View {
        Group {
            if let album = album {
                List {
                    // Header. On an iPhone Duo's wide screen the cover stands at the left and
                    // the name and buttons sit beside it, at its foot, as on a playlist page.
                    headerLayout {
                        // A song's own art when the album's has none (its art taken from a track without any).
                        CoverArtAsyncImage(coverArt: album.coverArt, size: wide ? 220 * Pad.scale : 260,
                                           fallbackCoverArt: album.song?.lazy.compactMap(\.coverArt).first { $0 != album.coverArt })
                            .overlay {
                                AnimatedCoverOverlay(coverArt: album.coverArt)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                            .coverMenu(cornerRadius: 12, actions: [
                                CoverMenuAction(title: String(localized: "Save Cover Art"),
                                                systemImage: "square.and.arrow.down") {
                                    CoverArtSaver.save(coverArt: album.coverArt)
                                },
                            ])
                            .shadow(color: .black.opacity(0.15), radius: 12, y: 6)

                        VStack(alignment: wide ? .leading : .center, spacing: 12) {
                        VStack(alignment: wide ? .leading : .center, spacing: wide ? 4 : 12) {
                        Text(album.name)
                            .font(wide ? .title.bold() : .title2.bold())
                            .multilineTextAlignment(wide ? .leading : .center)
                            .lineLimit(3)
                            .padding(.horizontal, wide ? 0 : 24)

                        TappableArtistText(
                            artistString: album.artist ?? String(localized: "Unknown Artist"),
                            primaryArtistId: album.artistId,
                            font: .subheadline,
                            foregroundStyle: AnyShapeStyle(.secondary),
                            tappableStyle: AnyShapeStyle(accentColor)
                        )
                        albumFacts(album)
                        }

                        // Play controls
                        HStack(spacing: 12) {
                            Button { toggleAlbumStar() } label: {
                                Image(systemName: isStarred ? "heart.fill" : "heart")
                                    .font(.title3)
                                    .foregroundStyle(accentColor)
                                    .frame(width: 50, height: 40)
                                    .background(Color.themeGroupedBg)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.borderless)

                            Button {
                                if let songs = album.song, !songs.isEmpty {
                                    player.playShuffled(songs, source: .album(id: album.id, name: album.name))
                                }
                            } label: {
                                Image(systemName: "shuffle")
                                    .font(.title3)
                                    .frame(width: 50, height: 40)
                                    .background(Color.themeGroupedBg)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.borderless)

                            Button {
                                if let songs = album.song, !songs.isEmpty {
                                    player.playSong(songs[0], fromQueue: songs, source: .album(id: album.id, name: album.name))
                                }
                            } label: {
                                // Icon and word held close, the word alone shrinking: a Label kept its wide
                                // icon gap and cut "Reproducir" and "Abspielen" off at the pill's end.
                                HStack(spacing: 6) {
                                    Image(systemName: "play.fill")
                                    Text("Play").lineLimit(1).minimumScaleFactor(0.6)
                                }
                                    .font(.headline)
                                    .padding(.horizontal, 8)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                                    .background(accentColor)
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.borderless)

                            Button {
                                if let songs = album.song, !songs.isEmpty {
                                    player.startAlbumRadio(songs: songs)
                                }
                            } label: {
                                Image(systemName: "antenna.radiowaves.left.and.right")
                                    .font(.title3)
                                    .frame(width: 50, height: 40)
                                    .background(Color.themeGroupedBg)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.borderless)

                            Button {
                                if let songs = album.song, !songs.isEmpty {
                                    if DownloadManager.shared.isGroupDownloading(albumId) {
                                        DownloadManager.shared.cancelGroupDownload(albumId)
                                    } else {
                                        Task { await DownloadManager.shared.downloadAlbum(songs, groupId: albumId, name: album.name) }
                                    }
                                }
                            } label: {
                                Group {
                                    if DownloadManager.shared.isGroupDownloading(albumId) {
                                        ZStack {
                                            CircularProgressView(progress: DownloadManager.shared.groupProgress(for: albumId))
                                                .frame(width: 22, height: 22)
                                        }
                                    } else if let songs = album.song, DownloadManager.shared.allDownloaded(songs.map { $0.id }) {
                                        Image(systemName: "arrow.down.circle.fill").font(.title3)
                                    } else {
                                        Image(systemName: "arrow.down.circle").font(.title3)
                                    }
                                }
                                    .frame(width: 50, height: 40)
                                    .background(Color.themeGroupedBg)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.borderless)
                        }
                        .frame(maxWidth: wide ? 420 : nil)
                        .padding(.horizontal, wide ? 0 : 16)
                        .padding(.top, 8)
                        }
                        .frame(maxWidth: wide ? .infinity : nil, alignment: .leading)
                    }
                    .padding(.horizontal, wide ? 16 : 0)
                    // The cover starts where a playlist's, a mix's and a radio's does.
                    .padding(.top, 12)
                    .padding(.bottom, DetailListLayout.gap)
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)

                    // An album the server lists without a song: its files moved or are still
                    // being imported. Said, rather than a page that ends at its buttons.
                    if serverAnswered, (album.song ?? []).isEmpty {
                        Text("No songs on the server for this album yet. Pull down to check again.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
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
                                showTrackNumber: true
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

                    if let notes { AboutSection(text: notes) }

                    ListEndSpacer()
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(ArtworkCanvas(coverArt: album.coverArt))
                .scrollIndicators(.hidden)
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
        .modifier(QueueAllMenu(songs: album?.song ?? [], name: album?.name ?? ""))
        .task { await loadAlbum() }
        .task { await loadNotes() }
        .refreshable { await loadAlbum() }
        #if !APPSTORE_BUILD
        .task(id: album?.id) {
            guard let album, ReleaseFetcher.shared.isAvailable else { return }
            edition = await AlbumCompletion.edition(of: album)
        }
        // Songs got for it join the list as soon as the server has them.
        .onChange(of: arrivals) { _, _ in Task { await loadAlbum() } }
        #endif
    }

    /// Genre, year and, when every file on it is, "Lossless": the line a sleeve's spine carries.
    private func albumFacts(_ album: AlbumWithSongs) -> some View {
        let songs = album.song ?? []
        let lossless = !songs.isEmpty && songs.allSatisfy(Self.isLossless)
        let words = [album.genre ?? songs.first?.genre, (album.year ?? songs.first?.year).map(String.init)]
            .compactMap { $0 }.filter { !$0.isEmpty }
        return HStack(spacing: 4) {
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
            let result = try await SubsonicClient.shared.getAlbum(server: server, id: albumId)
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
