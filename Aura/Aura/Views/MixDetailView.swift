import SwiftUI

/// Detail view for an auto-generated mix: collage header, play/shuffle, save-to-playlist,
/// and the full track list. Mirrors the radio-playlist flow but for on-device mixes.
struct MixDetailView: View {
    let mix: Mix
    @AppStorage private var sortOrder: SongSortOrder
    @AppStorage private var sortAscending: Bool

    init(mix: Mix) {
        self.mix = mix
        // Each mix keeps its own, as a playlist does.
        _sortOrder = AppStorage(wrappedValue: .none, "mixSort.\(mix.id)")
        _sortAscending = AppStorage(wrappedValue: true, "mixSortAscending.\(mix.id)")
    }

    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @State private var isSaving = false
    @State private var isSaved = false
    /// The playlist it was saved as, and that playlist once its button opens it.
    @State private var savedPlaylist: Playlist?
    @State private var openedPlaylist: Playlist?
    /// The cover's colour, once its photo is in.
    @State private var tint: UIColor?
    @State private var radarService = RadarService.shared
    @State private var discoverDailyService = DiscoverDailyService.shared
    /// A radar release opened on its own page.
    @State private var openedRelease: RadarRelease?
    @State private var heroScroll = CoverHeroScroll()
    /// The cover's photo, shown on its own across the top on the iPhone: the editorial
    /// cover's type would go under the dissolve, and the page says the name anyway.
    @State private var heroArt: MixCoverArt?
    /// The photo search ended without one: only then does the hero draw the mix's symbol.
    @State private var heroMissing: String?
    /// The radar has been looked for: an empty page can say so.
    @State private var looked = false
    /// The colour of that photo's foot, which the page takes.
    @State private var foot: UIColor?

    /// The radar keeps changing while its page is open — a release lands on the server, the
    /// day's catalogue comes in — so it is read live rather than from the value pushed.
    private var radar: Radar? { mix.kind == .radar ? radarService.current : nil }
    private var discoverDaily: DiscoverDaily? { mix.kind == .discoverDaily ? discoverDailyService.current : nil }
    private var shown: Mix { radar?.mix ?? discoverDaily?.mix ?? mix }
    private var source: PlaybackSource { .mix(id: shown.id, name: shown.title) }
    private var spec: MixCoverSpec { MixCoverSpec(shown) }
    /// Nobody to show: the symbol stands in for the photo.
    private var drawn: Bool {
        heroArt == nil && heroMissing == spec.taskKey && MixCoverArt.cached(spec) == nil
    }
    private var heroRatio: CGFloat { drawn ? CoverHeroKit.drawingRatio : 1 }
    private var symbol: String {
        mix.id == "aura.nonstop" ? "infinity"
            : shown.generatedCover.map { GeneratedCoverView(nature: $0).icon } ?? source.systemImage
    }

    var body: some View {
        List {
            mixHero
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

            if let radar {
                // The radar lists releases, not songs: an album is one row whatever the server
                // has of it, and the order is the releases', newest first.
                RadarReleaseRows(releases: radar.releases, held: wholeOnServer) { openedRelease = $0 }
            } else if mix.kind != .radar {
                // Song rows — full SongRowView (swipe actions + context menu) with
                // List separators, exactly like a playlist.
                let songs = shownSongs
                ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                    SongRowView(song: song, tappableArtist: false) {
                        player.playSong(song, fromQueue: songs, startIndex: index, source: source)
                    }
                    .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding,
                                              leading: 16,
                                              bottom: AppSettings.shared.listDensity.verticalPadding,
                                              trailing: 16))
                }
            }
            if mix.kind == .radar, radar?.releases.isEmpty ?? true {
                Group {
                    if looked { Text("Nothing here yet").foregroundStyle(.secondary) } else { ProgressView() }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            // Closes the list as it does an album's.
            if radar?.releases.isEmpty == false || !shown.songs.isEmpty {
                ListSummaryRow(text: countLabel)
            }
            if mix.kind == .discoverDaily { WishlistSection() }

            ListEndSpacer()
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .followsFetchCard()
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .modifier(AlbumPageChrome(title: shown.title,
                                  page: pageColor, scroll: heroScroll, ratio: heroRatio))
        .environment(\.appAccentColor, CoverHeroKit.highlight(on: pageTone) ?? accentColor)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The radar lists releases, always newest first.
            if mix.kind != .radar, shown.songs.count > 1 {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        SongSortMenu(songs: shown.songs, order: $sortOrder, ascending: $sortAscending)
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort By")
                    .tint(.primary)
                    .coverDisc(true)
                }
                .coverGlass(true)
            }
        }
        .auraSettledNavigationDestination(item: $openedRelease) { RadarReleaseView(release: $0) }
        .auraSettledNavigationDestination(item: $openedPlaylist) { PlaylistDetailView(playlistId: $0.id, seed: $0) }
        .task(id: shown.songs.map(\.id)) {
            isSaved = MixGenerator.shared.isSavedAsPlaylist(shown)
            guard isSaved, let server = ServerManager.shared.currentServer else { return savedPlaylist = nil }
            do {
                savedPlaylist = try await MixGenerator.shared.savedPlaylist(of: shown, server: server)
                isSaved = savedPlaylist != nil
            } catch { AppLogger.shared.log("⚠️ Saved mix not looked up: \(error.localizedDescription)") }
        }
        .task {
            if mix.kind == .radar {
                await radarService.refreshIfNeeded()
                looked = true
                #if !APPSTORE_BUILD
                await ReleaseFetcher.shared.settlePicked()
                #endif
                await radarService.loadTrackLists()
            } else if mix.kind == .discoverDaily {
                await discoverDailyService.refreshIfNeeded()
            }
        }
        .task(id: spec.taskKey) {
            if heroArt == nil, let kept = MixCoverArt.cached(spec) { show(kept) }
            // Asked again a little later, as the cards do: Deezer turns calls away for a
            // few seconds once its quota is reached.
            for pause in [0, 8, 30] {
                if pause > 0 { try? await Task.sleep(for: .seconds(pause)) }
                guard !Task.isCancelled else { return }
                let art = await MixCoverArt.load(spec)
                guard !Task.isCancelled else { return }
                tint = PageTint.tone(spec.accent(art))
                if let art {
                    withAnimation(.easeOut(duration: 0.5)) { show(art) }
                    return
                }
                // No photo on the first try: the symbol now, not a black square
                // for the 40 s of retries. A photo that comes later fades in over it.
                if heroMissing != spec.taskKey {
                    withAnimation(.easeOut(duration: 0.3)) { heroMissing = spec.taskKey }
                }
            }
        }
        .task {
            // Warm the song-row covers so they're ready instead of loading on scroll.
            ArtworkCache.shared.prefetch(
                coverArtIds: shown.songs.compactMap { $0.coverArt ?? $0.albumId }, pointSize: 50)
        }
    }

    // MARK: Cover hero

    private var canvasTint: UIColor? { tint ?? PageTint.tone(spec.accent(MixCoverArt.cached(spec))) }

    /// The photo's foot, what the photo dissolves into. The cover's own colour only once no
    /// photo came and the typographic cover is drawn; dark while the photo loads, never the
    /// colour of a cover the page doesn't show.
    private var pageTone: UIColor? {
        if let foot { return foot }
        if let kept = MixCoverArt.cached(spec) { return PageTint.mixFoot(kept, key: spec.taskKey) }
        return heroMissing == spec.taskKey ? canvasTint : nil
    }

    private var pageColor: Color { pageTone.map { Color(uiColor: $0) } ?? Color.themeBg }

    private func show(_ art: MixCoverArt) {
        heroArt = art
        foot = PageTint.mixFoot(art, key: spec.taskKey)
    }

    private var mixHero: some View {
        CoverHero(page: pageColor, scroll: heroScroll, ratio: heroRatio) { side in
            // The photo alone: the card's cover is drawn for a small square, its words would
            // repeat the title, and last launch's copy of it is saved at card size.
            if let art = heroArt ?? MixCoverArt.cached(spec) {
                // From the copy in memory on the first frame, with the page's colour.
                FaceFilledPhoto(image: art.duotone ?? art.portrait.image, face: art.portrait.face, side: side)
            } else if drawn {
                HeroSymbol(symbol: symbol, colour: Color(uiColor: spec.accent(nil)), side: side)
            } else {
                Color.clear.frame(width: side, height: side)
            }
        } titles: {
            CoverHeroKit.name(shown.title)
            Text(shown.subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(2)
        } buttons: {
            HStack(spacing: 16) {
                CoverHeroKit.circle("shuffle") { Task { await play(shuffled: true) } }
                    .disabled(!canPlay)
                CoverHeroKit.play(page: pageColor) { Task { await play(shuffled: false) } }
                    .disabled(!canPlay)
                // Not on the radar or Discover Daily: previews aren't server songs.
                if !shown.songs.isEmpty && mix.kind != .radar && mix.kind != .discoverDaily {
                    CoverHeroKit.circle(isSaved ? "checkmark" : "text.badge.plus") {
                        if isSaved { openedPlaylist = savedPlaylist } else { Task { await save() } }
                    }
                    .disabled(isSaving || isSaved && savedPlaylist == nil)
                    .accessibilityLabel(isSaved ? Text("View Saved Playlist") : Text("Save as Playlist"))
                } else {
                    // Radar and Discover Daily are previews: no playlist to save them in,
                    // but they queue like any song.
                    CoverHeroKit.circle("text.append") { player.addToQueue(shown.songs) }
                        .disabled(!canPlay)
                        .accessibilityLabel(Text("Add to Queue"))
                }
            }
        }
    }

    private func save() async {
        guard !isSaving, let server = ServerManager.shared.currentServer else { return }
        isSaving = true
        defer { isSaving = false }
        let name = "\(shown.title) · \(formattedToday)"
        do {
            // Avoid duplicates: update an existing playlist with the same name.
            let existing = try await SubsonicClient.shared.getPlaylists(server: server)
            let known = existing.first(where: { $0.name == name })
            let created = try await SubsonicClient.shared.createPlaylist(
                server: server, name: name, songIds: shown.songs.map { $0.id }, playlistId: known?.id
            )
            let saved = known ?? created
            MixGenerator.shared.markSavedAsPlaylist(shown, playlistId: saved.id)
            savedPlaylist = saved
            isSaved = true
            // The button turns to a check: that says it, with a tap felt, no pill.
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            // The mix's cover goes along, photo in, instead of the server's collage of its songs.
            if let cover = await EditorialMixCover.jpeg(of: shown) {
                await PlaylistCovers.upload(cover, playlistId: saved.id, server: server)
            }
        } catch {
            AppLogger.shared.log("❌ Failed to save mix: \(error.localizedDescription)")
            ToastManager.shared.show(String(localized: "Couldn’t save mix"), icon: "exclamationmark.triangle.fill")
        }
    }

    /// The releases the server has whole, marked as such. The others are still to get, in full
    /// or in part — or had songs fetched one by one, until it's known whether the rest is in.
    private var wholeOnServer: Set<String> {
        guard let radar else { return [] }
        var toGet = Set(radar.listed.map(\.id))
        #if !APPSTORE_BUILD
        toGet.formUnion(ReleaseFetcher.shared.picked)
        #endif
        return Set(radar.releases.map(\.id)).subtracting(toGet)
    }

    private var countLabel: String {
        if let radar {
            // Counted once the previews are in, so it never reads "0 songs" over a page of them.
            let songs = radarService.queue.count
            guard songs > 0 else { return String(localized: "\(radar.releases.count) new releases") }
            return "\(String(localized: "\(songs) songs")) · \(String(localized: "\(radar.releases.count) new releases"))"
        }
        return String(localized: "\(shown.songs.count) songs")
    }

    /// The radar plays its releases' previews too, so it has something to play as soon as it
    /// has releases, whether or not the server has any of them.
    private var canPlay: Bool {
        guard let radar else { return !shown.songs.isEmpty }
        return !radar.releases.isEmpty
    }

    /// The songs in the order the page shows them, which is the order it plays them in.
    private var shownSongs: [Song] {
        SongSortOrder.rows(shown.songs, by: sortOrder, ascending: sortAscending).map(\.element)
    }

    private func play(shuffled: Bool) async {
        var songs = shownSongs
        if radar != nil {
            // A preview's address lasts a quarter of an hour: fetch what has gone stale.
            await radarService.loadTrackLists()
            songs = radarService.queue
        }
        guard let first = songs.first else { return }
        if shuffled {
            player.playShuffled(songs, source: source)
        } else {
            player.playSong(first, fromQueue: songs, startIndex: 0, source: source)
        }
    }

    private var formattedToday: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter.string(from: Date())
    }
}

// MARK: - Wishlist

/// The stores a wished song can be had from, as menu buttons.
struct WishlistStoreButtons: View {
    let song: Song
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button { open(.appleMusic) } label: { Label("Open in Apple Music", systemImage: "music.note") }
        Button { open(.deezer) } label: { Label("Open in Deezer", systemImage: "waveform") }
        Button { open(.spotify) } label: { Label("Open in Spotify", systemImage: "magnifyingglass") }
    }

    private func open(_ store: Wishlist.Store) {
        Task { if let url = await Wishlist.link(song, in: store) { openURL(url) } }
    }
}

/// Under Discover Daily, the previews liked that the server doesn't have yet: each to get
/// from a store, or let go. They leave by themselves once the server has them.
struct WishlistSection: View {
    @State private var wishlist = Wishlist.shared

    var body: some View {
        if !wishlist.songs.isEmpty {
            Text("Wishlist")
                .font(.title2.bold())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 24, leading: 16, bottom: 4, trailing: 16))
            ForEach(wishlist.songs, id: \.id) { song in
                Menu {
                    WishlistStoreButtons(song: song)
                    Button(role: .destructive) { wishlist.remove(song) } label: {
                        Label("Remove", systemImage: "trash")
                    }
                } label: {
                    SongRowView(song: song, tappableArtist: false, disableSwipeActions: true) {}
                        .allowsHitTesting(false)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding, leading: 16,
                                          bottom: AppSettings.shared.listDensity.verticalPadding, trailing: 16))
                .listRowBackground(Color.clear)
            }
        }
    }
}

/// Where Lidarr runs, and its API key: a liked preview's album is then asked of it.
struct LidarrSettingsView: View {
    @AppStorage(Lidarr.addressKey) private var address = ""
    @State private var apiKey = Lidarr.apiKey
    @State private var check: Bool?

    var body: some View {
        Form { SettingsPageTitle("Lidarr")
            if let check {
                Section {
                    KeyStatusBanner(state: check ? .valid : .refused(nil),
                                    label: check ? "Connected" : "Couldn't reach the server")
                }
            }
            EnterRows {
            Section {
                TextField("http://192.168.1.10:8686", text: $address)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                SecureField("API Key", text: $apiKey)
                    .onChange(of: apiKey) { _, key in
                        if key.isEmpty { KeychainHelper.delete(for: Lidarr.keychainAccount) }
                        else { KeychainHelper.save(password: key, for: Lidarr.keychainAccount) }
                        check = nil
                    }
            } footer: {
                Text("A song liked in Discover Daily or the radar is sent to Lidarr, which looks for its album. The API key is in Lidarr's Settings, General.")
            }
            }
            Section {
                KeyPrimaryButton(title: "Test Connection", disabled: !Lidarr.isConfigured) {
                    Task { check = await Lidarr.check() }
                }
            }
        }
        .onChange(of: address) { _, _ in check = nil }
        .endsAboveBottomChrome()
        .settingsPageBar("Lidarr")
    }
}
