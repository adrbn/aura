import SwiftUI

struct SongRowView: View {
    let song: Song
    var showArt: Bool = true
    var showArtist: Bool = true
    var tappableArtist: Bool = false
    var showTrackNumber: Bool = false
    var disableSwipeActions: Bool = false
    /// Short lists: a long title scrolls instead of being cut.
    var scrollsTitle: Bool = false
    /// A line of the song's lyrics shown under its title, in place of the artist (search).
    var lyricLine: String? = nil
    /// Off on Favorite Songs, where every row would wear one.
    var showsHeart = true
    /// Set inside a playlist: the menu then offers to take the song out of it.
    var onRemove: (() -> Void)? = nil
    var onTap: (() -> Void)?

    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @State private var downloadManager = DownloadManager.shared
    @State private var showFileInfo = false
    @State private var showAddToPlaylist = false
    @State private var showShareSheet = false

    /// A preview kept to get later, from a store or from Lidarr.
    @ViewBuilder private var previewWishButton: some View {
        if Wishlist.shared.contains(song) {
            Button { Wishlist.shared.remove(song) } label: {
                Label("Remove from your wishlist", systemImage: "heart.slash")
            }
        } else {
            Button { Wishlist.shared.like(song, keep: true) } label: {
                Label("Add to your wishlist", systemImage: "heart")
            }
        }
    }

    var body: some View {
        let current = CurrentSongRows.shared.isCurrent(song.id)
        let hearted = showsHeart && AppSettings.shared.showSongHearts && SongStars.shared.isStarred(song)
        HStack(spacing: 12) {
            if showTrackNumber {
                Text("\(song.track ?? 0)")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .opacity(current && !showArt ? 0 : 1)
                    .overlay { if current, !showArt { PlayingSign().foregroundStyle(accentColor.playing) } }
                    .frame(width: 24)
                    // The rule from the column's edge: from the figure's own, 1 and 12 differed.
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            }
            if showArt {
                CoverArtImage(coverArt: song.displayCoverArt, size: 50 * Pad.scale, cornerRadius: 6,
                              fallbackCoverArt: song.albumId,
                              placeholderName: song.title, placeholderKind: .song)
                    .overlay { PlayingCover(id: song.id) }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    // A long title scrolls rather than ending in "…": on the playing song, and in
                    // short lists; a 20 000-song list keeps the cut, scrolling there costs frames.
                    if current || scrollsTitle {
                        MarqueeText(text: song.displayTitle, font: .subheadline.weight(.medium),
                                    color: current ? accentColor.playing : .primary, alignment: .leading)
                    } else {
                        Text(song.displayTitle)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.primary)
                            .lineLimit(1)
                    }
                    if song.isExplicit {
                        Text("E")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(.secondary.opacity(0.2))
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                }
                if let lyricLine {
                    Text(verbatim: "“\(lyricLine)”").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                } else if showArtist {
                    if tappableArtist {
                        TappableArtistText(
                            artistString: song.displayArtist ?? String(localized: "Unknown Artist"),
                            primaryArtistId: song.artistId,
                            font: .caption,
                            foregroundStyle: AnyShapeStyle(.secondary),
                            tappableStyle: AnyShapeStyle(.secondary),
                            scrolls: scrollsTitle,
                            scrollAlignment: .leading,
                            credits: song.artists
                        )
                    } else if scrollsTitle {
                        MarqueeText(text: song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"),
                                    font: .caption, color: .secondary, alignment: .leading)
                    } else {
                        Text(song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer()
            if hearted { Image(systemName: "heart.fill").font(.caption2).foregroundStyle(accentColor) }
            // Where a downloaded song shows it's on the phone: an imported one, listed with the
            // server's songs, shows the iPhone it lives on instead.
            if song.isLocal { ImportedMark() } else { SongDownloadBadge(songId: song.id, accentColor: accentColor) }
            Text(song.durationFormatted).font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture { onTap?() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(song.displayTitle), \(song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist")), \(song.durationFormatted)")
        .accessibilityValue(Text(downloadAccessibilityValue) + (hearted ? Text(verbatim: " ") + Text("Favorites") : Text(verbatim: "")))
        .accessibilityHint("Double tap to play")
        .scrollEnter()
        // A plain List paints its rows `systemBackground`, pure black, below the page's
        // own canvas; clear, the row sits on whatever the page is.
        .listRowBackground(Color.clear)
        .modifier(SongRowSwipeModifier(song: song, player: player, disabled: disableSwipeActions))
        .contextMenu {
            // The same order as Now Playing's menu: the queue row first, then where the song
            // lives, then what to keep of it, then the rest.
            ControlGroup {
                Button { player.playNext(song) } label: {
                    Label("Play Next", systemImage: "text.insert")
                }
                Button { player.addToQueue(song) } label: {
                    Label("Add to Queue", systemImage: "text.append")
                }
            }
            .controlGroupStyle(.compactMenu)
            if song.isPreview, !song.isStation, !song.isPodcast {
                // A preview, from Discover Daily, the radar or a search: sorted from the list,
                // without playing it first.
                Divider()
                #if !APPSTORE_BUILD
                if ReleaseFetcher.shared.isAvailable {
                    Button {
                        ReleaseFetcher.shared.get(preview: song)
                        Wishlist.shared.like(song, keep: false)
                    } label: {
                        Label("Get This Song", systemImage: "arrow.down.circle")
                    }
                } else {
                    previewWishButton
                }
                #else
                previewWishButton
                #endif
                WishlistStoreButtons(song: song)
                Button(role: .destructive) { Wishlist.shared.dislike(song) } label: {
                    Label("Not for me", systemImage: "hand.thumbsdown")
                }
            }
            if !song.isPreview {
                if let albumId = song.albumId {
                    Button {
                        player.pendingAlbumId = albumId
                    } label: {
                        Label("Go to Album", systemImage: "square.stack")
                    }
                }
                GoToArtistItems(credits: song.artists, artistId: song.artistId)
                Divider()
                Button { toggleStar() } label: {
                    Label(SongStars.shared.isStarred(song) ? "Unfavorite" : "Favorite",
                          systemImage: SongStars.shared.isStarred(song) ? "heart.slash" : "heart")
                }
                Button { showAddToPlaylist = true } label: {
                    Label("Add to Playlist", systemImage: "text.badge.plus")
                }
                let isDownloaded = downloadManager.isDownloaded(song.id)
                let itemState = downloadManager.itemStates[song.id]
                let isInFlight = itemState == .downloading || itemState == .waiting
                Button {
                    switch itemState {
                    case .paused:
                        downloadManager.resumeDownload(song.id)
                    case .cancelled, .failed:
                        downloadManager.retryDownload(song)
                    default:
                        Task { await downloadManager.downloadSong(song) }
                    }
                } label: {
                    if isDownloaded {
                        Label("Downloaded", systemImage: "checkmark.circle.fill")
                    } else if itemState == .downloading {
                        Label("Downloading…", systemImage: "arrow.down.circle")
                    } else if itemState == .waiting {
                        Label("Queued…", systemImage: "clock")
                    } else if itemState == .paused {
                        Label("Resume", systemImage: "play.circle")
                    } else if player.isPlayableOffline(song) {
                        // Already plays offline from the stream cache, which iOS may empty;
                        // a download keeps it for good.
                        Label("Keep Downloaded", systemImage: "checkmark.circle")
                    } else {
                        Label("Download", systemImage: "arrow.down.circle")
                    }
                }
                .disabled(isDownloaded || isInFlight)
                Divider()
                Button {
                    startRadioWithCheck()
                } label: {
                    Label("Start Radio", systemImage: "antenna.radiowaves.left.and.right")
                }
                Button { showShareSheet = true } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                Button { showFileInfo = true } label: {
                    Label("File Info", systemImage: "info.circle")
                }
                #if os(iOS)
                if song.isLocal {
                    Button { SongInfoEdit.shared.song = song } label: {
                        Label("Edit Info", systemImage: "pencil")
                    }
                }
                #endif
                if let onRemove {
                    Divider()
                    Button(role: .destructive, action: onRemove) {
                        Label("Remove from Playlist", systemImage: "minus.circle")
                    }
                }
            }
        }
        .sheet(isPresented: $showFileInfo) {
            SongInfoSheet(song: song)
        }
        .sheet(isPresented: $showAddToPlaylist) {
            AddToPlaylistView(song: song)
        }
        .sheet(isPresented: $showShareSheet) {
            SongShareSheet(song: song)
        }
    }

    /// Opens the song's radio at once: one made in the last minutes is reused as it is.
    private func startRadioWithCheck() {
        player.startRadioFromSong(song)
    }

    private var downloadAccessibilityValue: LocalizedStringKey {
        if downloadManager.isDownloaded(song.id) { return "Downloaded" }
        switch downloadManager.itemStates[song.id] {
        case .downloading: return "Downloading"
        case .waiting: return "Queued…"
        case .paused: return "Paused"
        default: return ""
        }
    }

    private func toggleStar() {
        guard let server = ServerManager.shared.currentServer else { return }
        Task {
            if SongStars.shared.isStarred(song) {
                try? await SubsonicClient.shared.unstar(server: server, id: song.id)
            } else {
                try? await SubsonicClient.shared.star(server: server, id: song.id)
            }
        }
    }
}

private struct SongRowSwipeModifier: ViewModifier {
    let song: Song
    let player: AudioPlayer
    let disabled: Bool

    func body(content: Content) -> some View {
        if disabled {
            content
        } else {
            content
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button { player.playNext(song) } label: {
                        Image(systemName: "text.insert")
                    }
                    .accessibilityLabel("Play Next")
                    .tint(.blue)
                    Button { toggleStar() } label: {
                        Image(systemName: SongStars.shared.isStarred(song) ? "heart.slash" : "heart")
                    }
                    .accessibilityLabel(SongStars.shared.isStarred(song) ? "Unfavorite" : "Favorite")
                    .tint(.green)
                }
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    Button { player.addToQueue(song) } label: {
                        Image(systemName: "text.append")
                    }
                    .accessibilityLabel("Add to Queue")
                    .tint(.orange)
                }
        }
    }

    private func toggleStar() {
        guard let server = ServerManager.shared.currentServer else { return }
        Task {
            if SongStars.shared.isStarred(song) {
                try? await SubsonicClient.shared.unstar(server: server, id: song.id)
            } else {
                try? await SubsonicClient.shared.star(server: server, id: song.id)
            }
        }
    }
}

/// Inline per-song download status next to the duration: downloaded arrow, active progress
/// ring, queued dashed ring, or paused icon. Isolating progress reads inside `SongDownloadRing`
/// keeps non-downloading rows from re-rendering on every transfer progress tick.
private struct SongDownloadBadge: View {
    let songId: String
    let accentColor: Color
    @ScaledMetric(relativeTo: .caption2) private var ringSize: CGFloat = 13

    private enum VisualState: Equatable {
        case downloaded, downloading, waiting, paused, none
    }

    private var state: VisualState {
        let dm = DownloadManager.shared
        if dm.isDownloaded(songId) { return .downloaded }
        switch dm.itemStates[songId] {
        case .downloading: return .downloading
        case .waiting: return .waiting
        case .paused: return .paused
        default: return .none
        }
    }

    var body: some View {
        Group {
            switch state {
            case .downloaded:
                // Grey, as Apple Music marks it: a row of red dots read as alerts.
                Image(systemName: "arrow.down.circle.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            case .downloading:
                SongDownloadRing(songId: songId, accentColor: accentColor, size: ringSize)
            case .waiting:
                Circle()
                    .stroke(.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [2, 2]))
                    .frame(width: ringSize, height: ringSize)
            case .paused:
                Image(systemName: "pause.circle")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            case .none:
                EmptyView()
            }
        }
        .animation(.default, value: state)
    }
}

private struct SongDownloadRing: View {
    let songId: String
    let accentColor: Color
    let size: CGFloat

    var body: some View {
        let progress = max(DownloadManager.shared.downloadProgress[songId] ?? 0, 0.05)
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.18), lineWidth: 1.8)
            Circle()
                .trim(from: 0, to: CGFloat(progress))
                .stroke(accentColor, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.2), value: progress)
        }
        .frame(width: size, height: size)
    }
}
