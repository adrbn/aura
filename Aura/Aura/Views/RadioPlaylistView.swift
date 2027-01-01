import SwiftUI

#if os(iOS)
struct RadioPlaylistView: View {
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    /// The playlist it was saved as, and that playlist once its button opens it.
    @State private var savedPlaylist: Playlist?
    @State private var savedIds: [String] = []
    @State private var openedPlaylist: Playlist?
    private var isSaved: Bool { savedPlaylist != nil }
    @State private var isSaving = false
    /// The radio cover's colour: its seed artist's photo.
    @State private var tint: (seed: String, color: UIColor)?
    /// That photo, shown on its own across the top on the iPhone, with its foot's colour.
    @State private var photo: (seed: String, image: UIImage, foot: UIColor, face: CGRect?)?
    /// The seed whose photo search ended without one: only then the radio's symbol.
    @State private var photoMissing: String?
    @State private var heroScroll = CoverHeroScroll()

    private var radioSeed: ArtistRef? { player.radioPlaylistSongs.first.flatMap(CoverArtists.lead(of:)) }

    /// Space kept clear at the bottom of the list for the floating mini player.
    private let miniPlayerClearance: CGFloat = 80

    /// A radio that holds nothing but its seed while its songs are fetched isn't ready to
    /// show. Listing the seed there made it look like the radio's first — or only — song,
    /// with the loader wedged in above it.
    private var isAwaitingSongs: Bool {
        player.isFetchingRadioSongs && player.radioPlaylistSongs.count <= 1
    }

    var body: some View {
        if player.isNonstop { NonstopView() } else { radio }
    }

    private var radio: some View {
        List {
            radioHero
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

            if isAwaitingSongs {
                // Nothing to list yet: rows in the list's shape stand in for it.
                SkeletonSongList(count: 8)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowSeparator(.hidden)
            } else {
                // Song list
                ForEach(Array(player.radioPlaylistSongs.enumerated()), id: \.element.id) { index, song in
                    SongRowView(song: song) {
                        player.playRadioPlaylistFromIndex(index)
                    }
                    .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding,
                                              leading: 16,
                                              bottom: AppSettings.shared.listDensity.verticalPadding,
                                              trailing: 16))
                }
                // More songs on their way for a list that already has some: they join its
                // end, so that's where they're shown coming. Above the list, they read as the
                // page still loading while its songs could already be played.
                if player.isFetchingRadioSongs {
                    SkeletonSongList(count: 2)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        .listRowSeparator(.hidden)
                } else if !player.radioPlaylistSongs.isEmpty {
                    ListSummaryRow(text: ListSummaryRow.text(songs: player.radioPlaylistSongs))
                }
            }

            // The fetch card's room too, while it shows — a fixed clearance left the last
            // songs under it.
            ListEndSpacer(height: miniPlayerClearance)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .followsFetchCard()
        .scrollContentBackground(.hidden)
        .modifier(AlbumPageChrome(title: player.radioPlaylistName,
                                  page: pageColor, scroll: heroScroll, ratio: heroRatio))
        .environment(\.appAccentColor, CoverHeroKit.highlight(on: seedPhoto?.foot ?? seedTint) ?? accentColor)
        .task(id: radioSeed?.id) {
            guard let seed = radioSeed else { return }
            // A portrait read before gives the colour at once.
            if let kept = CoverPortraits.cached(seed.id, subject: false) { show(kept, of: seed.id) }
            // The artist's photo, else the song's own cover.
            let portrait = await RadioCoverSpec(songs: player.radioPlaylistSongs, fallbackName: "").lead()
            let base = portrait?.band ?? CoverPalette.hashed(seed.name)
            guard !Task.isCancelled else { return }
            tint = (seed.id, PageTint.tone(base))
            if let portrait { withAnimation(.easeOut(duration: 0.5)) { show(portrait, of: seed.id) } }
            else { withAnimation(.easeOut(duration: 0.3)) { photoMissing = seed.id } }
        }
        .scrollIndicators(.hidden)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { player.radioPageOpen = true }
        .onDisappear { player.radioPageOpen = false; player.radioPageClosedAt = .now }
        .onAppear {
            // Saved before, same songs: keep showing it saved when the page comes back.
            let ids = player.radioPlaylistSongs.map(\.id)
            guard savedPlaylist == nil || ids != savedIds else { return }
            savedIds = ids
            let kept = OfflinePlaylistsStore.shared.playlists.first {
                AudioPlayer.sameRadio($0.name, player.radioPlaylistName) && $0.songs.map(\.id) == ids
            }
            savedPlaylist = ids.isEmpty ? nil : kept?.asPlaylist
        }
        // Another radio begun over this page.
        .onChange(of: player.radioPlaylistName) { savedPlaylist = nil }
        .task {
            // Back from that playlist, deleted there: the radio can be saved again.
            guard let id = savedPlaylist?.id, let server = ServerManager.shared.currentServer,
                  let all = try? await SubsonicClient.shared.getPlaylists(server: server) else { return }
            if savedPlaylist?.id == id, !all.contains(where: { $0.id == id }) { savedPlaylist = nil }
        }
        .auraSettledNavigationDestination(item: $openedPlaylist) { PlaylistDetailView(playlistId: $0.id, seed: $0) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        player.refreshRadioQueue()
                        savedPlaylist = nil   // refreshed songs → offer saving the new version again
                    } label: {
                        Label("Refresh Songs", systemImage: "arrow.trianglehead.2.clockwise")
                    }
                    .disabled(player.radioPlaylistSongs.isEmpty)
                } label: {
                    Image(systemName: "ellipsis")
                        .rotationEffect(.degrees(90))
                }
                .tint(.primary)
                .coverDisc(true)
            }
            .coverGlass(true)
        }
    }

    // MARK: Cover hero

    private var seedTint: UIColor? { tint?.seed == radioSeed?.id ? tint?.color : nil }
    private var seedPhoto: (seed: String, image: UIImage, foot: UIColor, face: CGRect?)? {
        photo?.seed == radioSeed?.id ? photo : nil
    }
    private var pageColor: Color { (seedPhoto?.foot ?? seedTint).map { Color(uiColor: $0) } ?? Color.themeBg }

    private func show(_ portrait: CoverPortrait, of seed: String) {
        if let band = portrait.band { tint = (seed, PageTint.tone(band)) }
        guard let cg = FaceFraming.shownSquare(of: portrait.image, face: portrait.face) else { return }
        photo = (seed, portrait.image, PageTint.underWhite(PageTint.pageColor(in: cg)), portrait.face)
    }

    /// Nothing to show for the seed: the symbol stands in for the photo.
    private var drawn: Bool {
        seedPhoto == nil && !player.radioPlaylistSongs.isEmpty && photoMissing == radioSeed?.id
    }
    private var heroRatio: CGFloat { drawn ? CoverHeroKit.drawingRatio : 1 }

    private var radioHero: some View {
        let songs = player.radioPlaylistSongs
        return CoverHero(page: pageColor, scroll: heroScroll, ratio: heroRatio) { side in
            if let seedPhoto {
                FaceFilledPhoto(image: seedPhoto.image, face: seedPhoto.face, side: side)
                    .transition(.opacity)
            } else if !drawn {
                // The photo on its way: the page's own colour, the photo fading in over it.
                // A grey square that size read as a hole rather than as loading.
                Color.clear.frame(width: side, height: side)
            } else {
                HeroSymbol(symbol: "antenna.radiowaves.left.and.right",
                           colour: Color(uiColor: CoverPalette.hashed(radioSeed?.name ?? "")), side: side)
            }
        } titles: {
            CoverHeroKit.name(player.radioPlaylistName)
        } buttons: {
            HStack(spacing: 16) {
                CoverHeroKit.circle("shuffle") {
                    player.playShuffled(songs, source: .radio(name: player.radioPlaylistName))
                    player.isRadioMode = true
                }
                .disabled(songs.isEmpty)
                .opacity(songs.isEmpty ? 0.4 : 1)
                // Plays what is listed; songs still coming join the queue as they arrive.
                CoverHeroKit.play(page: pageColor) { player.playRadioPlaylistFromIndex(0) }
                    .disabled(songs.isEmpty)
                    // Greyed until there is a song: a disabled button otherwise looks the same.
                    .opacity(songs.isEmpty ? 0.4 : 1)
                CoverHeroKit.circle(isSaved ? "checkmark" : "text.badge.plus") {
                    if let savedPlaylist { openedPlaylist = savedPlaylist } else { Task { await save() } }
                }
                    // Would save a one-song playlist out of a radio still being built.
                    .disabled(songs.isEmpty || player.isFetchingRadioSongs || isSaving)
                    .opacity(songs.isEmpty || player.isFetchingRadioSongs ? 0.4 : 1)
                    .accessibilityLabel(isSaved ? Text("View Saved Playlist") : Text("Save as Playlist"))
            }
        }
    }

    /// The radio as a playlist, its cover along with it — the one on this page, photos in.
    private func save() async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        savedIds = player.radioPlaylistSongs.map(\.id)
        guard let saved = await player.saveRadioPlaylist() else {
            ToastManager.shared.show(String(localized: "Couldn’t save radio"), icon: "exclamationmark.triangle.fill")
            return
        }
        savedPlaylist = saved
        // The button turns to a check: that says it, with a tap felt, no pill.
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        let spec = RadioCoverSpec(songs: player.radioPlaylistSongs,
                                  fallbackName: AudioPlayer.radioSeed(player.radioPlaylistName) ?? player.radioPlaylistName)
        guard let cover = await spec.jpeg(), let server = ServerManager.shared.currentServer else { return }
        await PlaylistCovers.upload(cover, playlistId: saved.id, server: server)
    }
}
#endif

#if os(iOS)
/// Nonstop is a station, not a list to manage: its page shows what it is and what comes
/// next, with no Play, Shuffle or Save — it is already playing, and it never ends.
struct NonstopView: View {
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @State private var tint: UIColor?
    @State private var photo: (image: UIImage, foot: UIColor, face: CGRect?)?
    /// The photo search ended without one: the colour the symbol stands on instead.
    @State private var missing: UIColor?
    @State private var heroScroll = CoverHeroScroll()
    private var pageColor: Color { (photo?.foot ?? tint).map { Color(uiColor: $0) } ?? Color.themeBg }
    private var heroRatio: CGFloat { photo == nil && missing != nil ? CoverHeroKit.drawingRatio : 1 }

    var body: some View {
        let songs = player.radioPlaylistSongs
        let from = min(player.queueIndex, songs.count)
        List {
            CoverHero(page: pageColor, scroll: heroScroll, ratio: heroRatio) { side in
                if let photo {
                    FaceFilledPhoto(image: photo.image, face: photo.face, side: side)
                } else if let missing {
                    HeroSymbol(symbol: "infinity", colour: Color(uiColor: missing), side: side)
                } else {
                    Color.clear.frame(width: side, height: side)
                }
            } titles: {
                CoverHeroKit.name(AudioPlayer.nonstopName)
                Text("What you like, and more around it. Without end.")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.75))
            } buttons: {
                EmptyView()
            }
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            // What's playing and what follows; what was heard is behind it.
            ForEach(Array(songs.enumerated().dropFirst(from)), id: \.element.id) { index, song in
                SongRowView(song: song) { player.playRadioPlaylistFromIndex(index) }
                    .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding, leading: 16,
                                              bottom: AppSettings.shared.listDensity.verticalPadding, trailing: 16))
            }
            ListEndSpacer(height: 80)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .followsFetchCard()
        .scrollContentBackground(.hidden)
        .modifier(AlbumPageChrome(title: AudioPlayer.nonstopName,
                                  page: pageColor, scroll: heroScroll, ratio: heroRatio))
        .environment(\.appAccentColor, CoverHeroKit.highlight(on: photo?.foot ?? tint) ?? accentColor)
        .task(id: player.nonstopCoverArtists?.first?.id) {
            guard let lead = player.nonstopCoverArtists?.first ?? songs.first.flatMap(CoverArtists.lead(of:)) else { return }
            if tint == nil, let kept = CoverPortraits.cached(lead.id, subject: false) { show(kept) }
            let portrait = await CoverPortraits.load(lead, subject: false)
            guard !Task.isCancelled else { return }
            let base = portrait?.band ?? CoverPalette.hashed(lead.name)
            tint = PageTint.tone(base)
            if let portrait { withAnimation(.easeOut(duration: 0.3)) { show(portrait) } }
            else { withAnimation(.easeOut(duration: 0.3)) { missing = base } }
        }
        .scrollIndicators(.hidden)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func show(_ portrait: CoverPortrait) {
        if let band = portrait.band { tint = PageTint.tone(band) }
        guard let cg = FaceFraming.shownSquare(of: portrait.image, face: portrait.face) else { return }
        photo = (portrait.image, PageTint.underWhite(PageTint.pageColor(in: cg)), portrait.face)
    }
}
#endif

/// Save as Playlist, saying what it is doing: it breathes while the playlist is written, then
/// stays as Saved, and opens that playlist, until there is a new version to save.
struct SaveAsPlaylistButton: View {
    let isSaving: Bool
    let isSaved: Bool
    let accent: Color
    let action: () -> Void
    @State private var breathing = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isSaved {
                    Image(systemName: "checkmark.circle.fill")
                    Text("Saved")
                } else if isSaving {
                    ProgressView().controlSize(.small).tint(accent)
                    Text("Saving…")
                } else {
                    Image(systemName: "plus.circle")
                    Text("Save as Playlist")
                }
            }
            .lineLimit(1)
            .font(.subheadline.weight(.medium))
            .frame(maxWidth: .infinity).padding(.vertical, 11)
            .background(accent.opacity(isSaving && !isSaved ? (breathing ? 0.24 : 0.08) : isSaved ? 0.14 : 0))
            .background(Color.primary.opacity(0.06)).foregroundStyle(accent)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentTransition(.opacity)
            .animation(.easeInOut(duration: 0.25), value: isSaved)
            .animation(.easeInOut(duration: 0.25), value: isSaving)
        }
        .buttonStyle(.borderless)
        .disabled(isSaving)
        .help(isSaved ? Text("View Saved Playlist") : Text("Save as Playlist"))
        .onChange(of: isSaving, initial: true) { _, saving in
            guard saving else { breathing = false; return }
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { breathing = true }
        }
    }
}
