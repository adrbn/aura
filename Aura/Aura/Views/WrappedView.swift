import SwiftUI

/// A month/year retrospective ("Wrapped").
///
/// When Last.fm is configured it's built from real long-term scrobble history;
/// otherwise it falls back to the app's local listening log (accurate only since
/// rich logging began). When both are available the user can switch sources.
struct WrappedView: View {
    @Environment(\.appAccentColor) private var accent
    @Environment(\.dismiss) private var dismissPage
    /// The page of details shows only when the story's last slide asks for it (or when
    /// there is no story to tell); closing the story otherwise leaves Wrapped altogether.
    @State private var showDetails = false

    @State private var period: WrappedPeriod
    @State private var source: ListeningStats.Source
    @State private var stats: ListeningStats?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var saveState: SaveState = .notSaved
    /// The server playlist this retrospective was saved to, so the saved row opens it.
    @State private var savedPlaylistId: String?
    @State private var addingToPlaylist: Song?
    @State private var habits: ListeningHabits?
    @State private var showStory = false
    /// The story closed itself on a year with too little in it: the next year that has
    /// enough opens on its story again, not on the page of details.
    @State private var closedForThin = false
    /// The same page as Listening Stats: any month or year, all year round, without the story.
    private let statsMode: Bool
    /// Opened as a story over the screen it came from: the page only shows when there is
    /// nothing to tell, or when the story's last slide asks for it.
    private let storyOnly: Bool

    /// Where this retrospective stands relative to the playlist on the server.
    ///
    /// It used to be a single `isSaved` flag fed only by a local signature, so the button
    /// offered to save a playlist that was plainly already there — saved from another
    /// device, or saved here before the stats moved on. The server is the only thing that
    /// actually knows.
    enum SaveState {
        /// No playlist by this name on the server.
        case notSaved
        /// The playlist is there and holds this exact retrospective.
        case saved
        /// The playlist is there but the retrospective has changed since — more plays
        /// have landed. Offering "save" again would be a lie; this offers "update".
        case outdated
    }

    init(initialPeriod: WrappedPeriod? = nil, statsMode: Bool = false, storyOnly: Bool = false) {
        self.statsMode = statsMode
        self.storyOnly = storyOnly
        // Listening Stats opens where it was left: month or year, online or this device.
        let kept = UserDefaults.standard
        let initialPeriod = initialPeriod ?? (statsMode
            ? (kept.bool(forKey: Self.statsYearKey) ? .currentYear : .currentMonth) : WrappedAvailability.defaultYear)
        _period = State(initialValue: initialPeriod)
        var source: ListeningStats.Source = LastfmService.shared.hasOnlineHistory ? .lastfm : .device
        if statsMode, source == .lastfm, kept.string(forKey: Self.statsSourceKey) == ListeningStats.Source.device.rawValue {
            source = .device
        }
        _source = State(initialValue: source)
        // The kept retrospective from the first frame: read in the load task, the hero's
        // photo came in a beat after the page.
        _stats = State(initialValue: WrappedCache.load(period: initialPeriod, source: source))
        // Local, so ready with the story's first frame: arriving later, its slides would
        // slip in while the story is being watched.
        _habits = State(initialValue: Self.habits(for: initialPeriod, source: source))
        // Every visit: the story is up from the first frame, so the page — top artist’s
        // photo and all — isn't seen sliding in before it.
        #if os(iOS)
        _showStory = State(initialValue: !statsMode)  // every visit opens on the story; the page waits behind it
        #endif
        _showDetails = State(initialValue: statsMode)
    }

    static let listenbrainzImport = URL(string: "https://listenbrainz.org/settings/import/")!
    private static let statsYearKey = "statsShowsYear"
    private static let statsSourceKey = "statsSource"
    private var lastfmAvailable: Bool { LastfmService.shared.hasOnlineHistory }
    /// Last.fm was set up but now asks for Pro, and nothing replaces it yet.
    private var lastfmLost: Bool {
        AppSettings.shared.lastfmConfigured && LastfmService.shared.proRequired && !lastfmAvailable
    }
    private var offeredPeriods: [WrappedPeriod] {
        if statsMode { return [.currentMonth, .currentYear] }
        var p = WrappedAvailability.offeredPeriods()
        if p.isEmpty { p = [.currentYear] }
        // ListenBrainz keeps every year it was given: each one has its Wrapped.
        if source == .lastfm, ListenBrainz.isSource, let oldest = ListenBrainz.oldestYear {
            let year = Calendar.current.component(.year, from: Date())
            for y in stride(from: year, through: oldest, by: -1) where !p.contains(.year(y)) { p.append(.year(y)) }
        }
        return p
    }

    var body: some View {
        #if os(iOS)
        if storyOnly {
            // The story at the root of the screen, as a cover of its own: inside the page's
            // layers it lost the safe areas and ran under the clock and the home bar.
            ZStack {
                NavigationStack { page }
                if showStory { storyContent }
            }
        } else {
            page
        }
        #else
        page
        #endif
    }

    private var page: some View {
        ScrollView {
            VStack(spacing: 22) {
                #if os(iOS)
                SettingsPageTitle(statsMode ? "Listening Stats" : "Wrapped")
                    .padding(.bottom, -22)
                #endif
                hero
                content
                #if os(iOS)
                // The stack's own 22 points above it make the 90 the page had.
                ListEndSpacer(height: 68)
                #endif
            }
            .padding(.horizontal, 16)
            #if os(iOS)
            // Bar beside the page (iPhone Duo): the title starts at the top, under "Close".
            .padding(.top, storyOnly && TabChrome.tabBarBeside ? 44 : 8)
            #else
            .padding(.top, 8)
            .padding(.bottom, 24)
            // A phone's column, centred: stretched across a window the rows read as empty.
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            #endif
            .animation(.easeInOut(duration: 0.25), value: isLoading)
        }
        .scrollIndicators(.hidden)
        #if os(iOS)
        .followsFetchCard()
        #endif
        // Hidden behind the story while it's told: it would give the answers away.
        .opacity(pageHidden ? 0 : 1)
        .animation(.easeInOut(duration: 0.3), value: pageHidden)
        #if os(iOS)
        .tabRootCanvas()
        #else
        .background(Color.themeBg)
        #endif
        .settingsPageBar(statsMode ? "Listening Stats" : "Wrapped")
        // Source / period filters and Save live in a toolbar menu so the stats sit right
        // under the hero instead of being pushed down by stacked controls.
        .toolbar {
            // White like the rest of the page's chrome, not the accent.
            ToolbarItem(placement: .primaryAction) { periodMenu.tint(.primary) }
            if storyOnly {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismissPage() }.tint(.primary) }
            }
        }
        .task(id: reloadKey) {
            loadLocal()
            await reload()
        }
        #if os(iOS)
        .sheet(item: $addingToPlaylist) { AddToPlaylistView(song: $0) }

        .fullScreenCover(isPresented: Binding(get: { showStory && !storyOnly }, set: { showStory = $0 }),
                         onDismiss: { if !showDetails { dismissPage() } }) { storyContent }
        // Opened from Home, Library or Settings the story is all there is: closing it closes Wrapped.
        .onChange(of: showStory) { _, shown in
            if storyOnly, !shown, !showDetails { dismissPage() }
        }
        #endif
    }

    #if os(iOS)
    @ViewBuilder private var storyContent: some View {
        // Only the year picked: on the way to another, the last one's numbers stayed up
        // under its name, next to the new one's "year before" (2026 beside 2023).
        if let stats, stats.period == period, !isLoading, !tooThin {
            WrappedStoryView(stats: stats, habits: habits,
                             previous: previous?.period == period.yearBefore ? previous : nil,
                             menu: lastfmAvailable || offeredPeriods.count > 1 ? AnyView(periodMenu.tint(.white)) : nil) {
                await openPlaylist(stats)
            }
            .id(reloadKey)
        }
        else { WrappedStoryLoading(period: period) { showStory = false } }
    }
    #endif

    /// The period as a playlist: saved first when it isn't yet, then opened over the story.
    private func openPlaylist(_ stats: ListeningStats) async {
        if saveState != .saved || savedPlaylistId == nil { await saveAsPlaylist(stats) }
        guard let savedPlaylistId else { return }
        AudioPlayer.shared.pendingPlaylistId = savedPlaylistId
        showStory = false
    }

    private var periodMenu: some View {
                Menu {
                    if lastfmAvailable {
                        Picker("Source", selection: Binding(get: { source }, set: { picked in
                            source = picked
                            if statsMode { UserDefaults.standard.set(picked.rawValue, forKey: Self.statsSourceKey) }
                        })) {
                            Label(LastfmService.shared.usesLastfm ? "Last.fm" : "ListenBrainz",
                                  systemImage: "waveform").tag(ListeningStats.Source.lastfm)
                            Label("This Device", systemImage: "iphone").tag(ListeningStats.Source.device)
                        }
                    }
                    if offeredPeriods.count > 1 {
                        Picker("Period", selection: Binding(get: { period }, set: { picked in
                            period = picked
                            if statsMode { UserDefaults.standard.set(picked == .currentYear, forKey: Self.statsYearKey) }
                        })) {
                            ForEach(offeredPeriods, id: \.self) { p in
                                // A Wrapped can list several years: "Year" eight times said nothing.
                                Text(statsMode ? p.pickerLabel : p.title).tag(p)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
    }

    /// From this phone's own log whatever the source: Last.fm has no hours or days. Beside
    /// online numbers only when the log covers the whole period, or "38 days with music"
    /// would sit next to a year of scrobbles.
    private static func habits(for period: WrappedPeriod, source: ListeningStats.Source) -> ListeningHabits? {
        let plays = PlayHistory.shared.allPlays(serverId: ServerManager.shared.currentServer?.id.uuidString)
        let years = LibraryIndex.shared.songs(ids: Array(Set(plays.map(\.songId)))).compactMapValues(\.year)
        let habits = ListeningHabits.compute(from: plays, period: period, years: years)
        return source == .lastfm && habits?.since != nil ? nil : habits
    }

    private var pageHidden: Bool {
        #if os(iOS)
        showStory || !showDetails
        #else
        false
        #endif
    }

    /// The same period a year before, from this phone's log, for the story's last look back.
    @State private var previous: ListeningStats?
    /// Artists left out of Wrapped, listed under the top artists to bring back.
    @State private var hiddenNames = WrappedHidden.names

    private static func previousStats(for period: WrappedPeriod) -> ListeningStats? {
        let earlier: WrappedPeriod = switch period {
        case .year(let y): .year(y - 1)
        case .month(let y, let m): .month(year: y - 1, month: m)
        }
        let s = ListeningStats.compute(from: PlayHistory.shared.allPlays(serverId: ServerManager.shared.currentServer?.id.uuidString),
                                       period: earlier)
        return s.totalPlays >= 30 ? s : nil
    }

    /// Out of Wrapped, or back in: every number is worked out again without them.
    private func toggleHidden(_ name: String) {
        WrappedHidden.toggle(name)
        hiddenNames = WrappedHidden.names
        Task {
            loadLocal()
            await reload()
        }
    }

    /// What this phone already holds, at once: its own log, or the listens ListenBrainz
    /// gave last time.
    private func loadLocal() {
        if stats?.period != period { stats = nil }
        if source == .lastfm, ListenBrainz.isSource {
            habits = nil
            previous = nil
            // The numbers on screen stay put (their covers already found); only the story's
            // extras come from the listens kept.
            if let plays = ListenBrainz.cachedPlays(for: period) {
                let s = apply(listens: plays)
                if stats == nil { stats = s }
            }
        } else {
            habits = Self.habits(for: period, source: source)
            previous = source == .device ? Self.previousStats(for: period) : nil
        }
    }

    /// The whole Wrapped from ListenBrainz's raw listens, as from this phone's log: the
    /// hours, the days, the minutes and the year before, which its stats don't give.
    private func apply(listens plays: [PlayHistory.PlayRecord]) -> ListeningStats {
        let stats = ListeningStats.compute(from: plays, period: period, source: .lastfm)
        let years = LibraryIndex.shared.songs(ids: Array(Set(plays.map(\.songId)))).compactMapValues(\.year)
        habits = ListeningHabits.compute(from: plays, period: period, years: years)
        let earlier: WrappedPeriod = switch period {
        case .year(let y): .year(y - 1)
        case .month(let y, let m): .month(year: y - 1, month: m)
        }
        let before = ListeningStats.compute(from: plays, period: earlier, source: .lastfm)
        previous = before.totalPlays >= 30 ? before : nil
        return stats
    }

    private var reloadKey: String { "\(period)-\(source == .lastfm ? "lf" : "dev")" }

    // MARK: - Content router

    @ViewBuilder
    private var content: some View {
        if isLoading {
            // The cards' shape while they load, as the other Library pages show their rows.
            VStack(spacing: 22) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 18)
                        .fill(Color.primary.opacity(0.08))
                        .frame(height: 220)
                }
            }
            #if os(iOS)
            .shimmering()
            #endif
            .accessibilityLabel(Text("Loading your \(period.title)…"))
        } else if let errorMessage {
            errorCard(errorMessage)
        } else if tooThin {
            thinState
        } else if let stats, stats.hasData {
            #if os(iOS)
            if !statsMode { storyButton }
            #endif
            savePlaylistButton(stats)
            statTiles(stats)
            if let habits { habitsCard(habits) }
            if !stats.topSongs.isEmpty { topSongsCard(stats) }
            if !stats.topArtists.isEmpty { topArtistsCard(stats) }
            if !stats.topAlbums.isEmpty { topAlbumsCard(stats) }
            if !stats.topGenres.isEmpty { topGenresCard(stats) }
            if lastfmLost { lastfmProCard }
            sourceFootnote(stats)
        } else {
            emptyState
        }
    }

    // MARK: - Loading

    /// Show last time's retrospective at once, then quietly bring it up to date.
    ///
    /// Recomputing on every visit meant a spinner every time — a Last.fm fetch, then a
    /// round of server lookups to put real cover art on the rows — for numbers that had
    /// barely moved since the last look. A retrospective is a summary of months; it does
    /// not need to be rebuilt from nothing to be opened.
    private func reload() async {
        errorMessage = nil

        var cached = WrappedCache.load(period: period, source: source)
        // Saved before Wrapped read ListenBrainz's listens, without minutes: the listens kept win.
        if source == .lastfm, ListenBrainz.isSource, cached?.totalMinutes == 0 { cached = stats?.period == period ? stats : nil }
        if let cached {
            stats = cached
            isLoading = false
        }

        // Nothing to show yet is the only case that earns a spinner.
        if cached == nil { isLoading = true }
        defer { isLoading = false }
        // What's on screen stays until the new numbers are whole, covers and all: rows
        // swapping in bare, then their covers, read as the page reloading.
        let shown = stats
        var fresh: ListeningStats?

        if source == .lastfm {
            do {
                if ListenBrainz.isSource {
                    fresh = apply(listens: try await ListenBrainz.fetchPlays(for: period))
                } else {
                    let wrapped = try await LastfmService.shared.fetchWrapped(period: period)
                    fresh = ListeningStats.from(lastfm: wrapped, period: period)
                }
            } catch LastfmError.proRequired {
                // Said once, on the page itself (lastfmProCard), instead of a clipped toast.
                source = .device
                return
            } catch LastfmError.api(let code, let message) where cached == nil {
                // Last.fm refusing the key (a key needs Last.fm Pro from 1 December 2026):
                // the Wrapped this device kept instead, and why.
                AppLogger.shared.log("Wrapped: Last.fm refused (\(code)) \(message), showing this iPhone's")
                ToastManager.shared.show(message.isEmpty ? String(localized: "Last.fm rejected the request.") : message,
                                         icon: "exclamationmark.triangle.fill")
                source = .device
                return
            } catch {
                // Cancelled because a newer load took over (the source or the period just
                // changed): that one reports, this one says nothing.
                if Task.isCancelled || (error as? URLError)?.code == .cancelled || error is CancellationError { return }
                // A failed refresh must not take a perfectly good cached retrospective
                // down with it — that is the difference between "offline" and "empty".
                if cached == nil {
                    stats = nil
                    errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
            // A gap in the scrobbles (2025 on ListenBrainz: one listen) while this device
            // kept the year: the device tells it instead of "not enough".
            if !statsMode, let s = fresh ?? stats, s.totalPlays < 20 {
                let local = ListeningStats.compute(from: PlayHistory.shared.allPlays(serverId: ServerManager.shared.currentServer?.id.uuidString), period: period)
                if local.totalPlays > s.totalPlays, local.totalPlays >= 20 {
                    source = .device
                    return
                }
            }
        } else {
            fresh = ListeningStats.compute(from: PlayHistory.shared.allPlays(serverId: ServerManager.shared.currentServer?.id.uuidString), period: period)
        }

        // Ask the server, not just our own memory of what we saved.
        await refreshSaveState()
        // Enrich the shown rows with real server cover art + tap targets (Last.fm serves
        // star placeholders and has no ids; even device rows lack server album/artist ids).
        if let f = fresh {
            let whole = await resolved(f)
            guard !Task.isCancelled, whole.period == period else { return }
            let encoder = JSONEncoder()
            if (try? encoder.encode(whole)) != (try? encoder.encode(shown)) {
                withAnimation(.easeInOut(duration: 0.45)) { stats = whole }
                // Said only when numbers already shown changed under the reader's eyes.
                if shown?.hasData == true {
                    ToastManager.shared.show(String(localized: "Stats updated"), icon: "arrow.triangle.2.circlepath")
                }
            }
            // Stored whole, so the next visit opens on it rather than on a spinner.
            WrappedCache.save(whole)
        }
        if !Task.isCancelled { closeStoryIfEmpty() }
    }

    // MARK: - Server resolution (real cover art + tap targets)

    /// Resolve the top rows shown in each card to server entities, then merge their ids
    /// and cover art into `stats`. Best-effort and bounded to the visible top 5.
    private func resolved(_ s: ListeningStats) async -> ListeningStats {
        guard let server = ServerManager.shared.currentServer, ServerManager.shared.isConnected else { return s }
        async let songs = resolveSongs(Array(s.topSongs.prefix(5)), server: server)
        async let albums = resolveAlbums(Array(s.topAlbums.prefix(5)), server: server)
        async let artists = resolveArtists(Array(s.topArtists.prefix(5)), server: server)
        let (sMap, alMap, arMap) = await (songs, albums, artists)
        return s.withResolved(songs: sMap, albums: alMap, artists: arMap)
    }

    private func resolveSongs(_ songs: [ListeningStats.RankedSong], server: ServerConfig) async -> [String: ListeningStats.Resolved] {
        var out: [String: ListeningStats.Resolved] = [:]
        await withTaskGroup(of: (String, ListeningStats.Resolved?).self) { group in
            for song in songs {
                // Device rows already carry a real id + cover → nothing to fetch.
                if let sid = song.serverId, song.coverArt != nil {
                    out[song.id] = ListeningStats.Resolved(serverId: sid, coverArt: song.coverArt)
                    continue
                }
                group.addTask {
                    let r = try? await SubsonicClient.shared.search3(
                        server: server, query: "\(song.title) \(song.artist)", artistCount: 0, albumCount: 0, songCount: 5)
                    let m = Self.bestMatch(in: r?.song ?? [], title: song.title, artist: song.artist)
                    return (song.id, m.map { ListeningStats.Resolved(serverId: $0.id, coverArt: $0.coverArt) })
                }
            }
            for await (id, res) in group { if let res { out[id] = res } }
        }
        return out
    }

    private func resolveAlbums(_ albums: [ListeningStats.RankedAlbum], server: ServerConfig) async -> [String: ListeningStats.Resolved] {
        var out: [String: ListeningStats.Resolved] = [:]
        await withTaskGroup(of: (String, ListeningStats.Resolved?).self) { group in
            for album in albums {
                group.addTask {
                    let r = try? await SubsonicClient.shared.search3(
                        server: server, query: "\(album.name) \(album.artist)", artistCount: 0, albumCount: 5, songCount: 0)
                    let m = Self.bestAlbumMatch(in: r?.album ?? [], name: album.name, artist: album.artist)
                    return (album.id, m.map { ListeningStats.Resolved(serverId: $0.id, coverArt: $0.coverArt) })
                }
            }
            for await (id, res) in group { if let res { out[id] = res } }
        }
        return out
    }

    private func resolveArtists(_ artists: [ListeningStats.RankedArtist], server: ServerConfig) async -> [String: ListeningStats.Resolved] {
        var out: [String: ListeningStats.Resolved] = [:]
        await withTaskGroup(of: (String, ListeningStats.Resolved?).self) { group in
            for artist in artists {
                group.addTask {
                    let r = try? await SubsonicClient.shared.search3(
                        server: server, query: artist.name, artistCount: 100, albumCount: 0, songCount: 0)
                    let m = Self.bestArtistMatch(in: r?.artist ?? [], name: artist.name)
                    return (artist.id, m.map { ListeningStats.Resolved(serverId: $0.id, coverArt: $0.coverArt) })
                }
            }
            for await (id, res) in group { if let res { out[id] = res } }
        }
        return out
    }

    private static func bestArtistMatch(in artists: [Artist], name: String) -> Artist? {
        let n = name.lowercased()
        return artists.first(where: { $0.name.lowercased() == n })
            ?? artists.first(where: { let a = $0.name.lowercased(); return a.contains(n) || n.contains(a) })
    }

    private static func bestAlbumMatch(in albums: [Album], name: String, artist: String) -> Album? {
        let n = name.lowercased(), a = artist.lowercased()
        let nameMatches = albums.filter {
            let an = $0.name.lowercased(); return an == n || an.contains(n) || n.contains(an)
        }
        guard !nameMatches.isEmpty else { return nil }
        return nameMatches.first(where: {
            let aa = $0.artist?.lowercased() ?? ""; return !a.isEmpty && (aa.contains(a) || a.contains(aa))
        }) ?? nameMatches.first
    }

    // MARK: - Save as Playlist (solidify, like a mix)

    private func saveAsPlaylist(_ stats: ListeningStats) async {
        guard !isSaving, let server = ServerManager.shared.currentServer else { return }
        isSaving = true
        defer { isSaving = false }

        let ids: [String]
        if stats.source == .device {
            // Device top songs already carry real Subsonic song ids.
            ids = Array(stats.topSongs.map(\.id).prefix(50))
        } else {
            // Last.fm tracks are name+artist only — resolve each to a server song.
            ids = await resolveLastfmSongIds(Array(stats.topSongs.prefix(40)), server: server)
        }
        guard !ids.isEmpty else {
            ToastManager.shared.show(String(localized: "No matching songs on your server"), icon: "exclamationmark.triangle.fill")
            return
        }
        let name = playlistName(for: stats)
        do {
            // Re-saving updates the existing playlist with the same name (no dupes).
            let existing = try await SubsonicClient.shared.getPlaylists(server: server)
            let existingId = existing.first(where: { $0.name == name || $0.name == legacyName(for: stats) })?.id
            let saved = try await SubsonicClient.shared.createPlaylist(server: server, name: name, songIds: ids, playlistId: existingId)
            // Saved by an earlier version under the old name: renamed to the new one.
            if let existingId, existing.first(where: { $0.id == existingId })?.name != name {
                try? await SubsonicClient.shared.updatePlaylist(server: server, id: existingId, name: name)
            }
            // Remember which playlist this is, so Aura draws it with the retrospective's
            // own cover rather than whatever its first track happens to look like.
            let playlistId = existingId ?? saved.id
            WrappedCovers.remember(playlistId: playlistId, period: stats.period)
            // The year's top artists lead the cover, and the cover goes to the server too,
            // so Navidrome's web page and other apps show it rather than a mosaic of albums.
            let artists = stats.topArtists.prefix(3).map { ArtistRef(id: $0.serverId ?? "", name: $0.name) }
            WrappedCovers.remember(playlistId: playlistId, artists: artists)
            Task {
                let mix = WrappedCovers.coverMix(playlistId: playlistId, period: stats.period, artists: artists)
                if let jpeg = await EditorialMixCover.jpeg(of: mix) {
                    await PlaylistCovers.upload(jpeg, playlistId: playlistId, server: server)
                }
            }
            markSaved(stats)
            saveState = .saved
            savedPlaylistId = existingId ?? saved.id
            ToastManager.shared.show(existingId == nil
                                     ? String(localized: "Saved “\(name)” to your playlists")
                                     : String(localized: "Updated “\(name)” in your playlists"))
        } catch {
            AppLogger.shared.log("❌ Failed to save Wrapped: \(error.localizedDescription)")
            ToastManager.shared.show(String(localized: "Couldn’t save Wrapped"), icon: "exclamationmark.triangle.fill")
        }
    }

    /// Resolve Last.fm (title, artist) pairs to server song ids via search, with a
    /// small concurrency window so we don't flood the server.
    private func resolveLastfmSongIds(_ songs: [ListeningStats.RankedSong], server: ServerConfig) async -> [String] {
        let window = 6
        var collected: [(Int, String?)] = []
        await withTaskGroup(of: (Int, String?).self) { group in
            var added = 0
            for (index, song) in songs.enumerated() {
                if added >= window, let r = await group.next() { collected.append(r) }
                group.addTask {
                    let query = "\(song.title) \(song.artist)"
                    let result = try? await SubsonicClient.shared.search3(
                        server: server, query: query, artistCount: 0, albumCount: 0, songCount: 5)
                    let match = Self.bestMatch(in: result?.song ?? [], title: song.title, artist: song.artist)
                    return (index, match?.id)
                }
                added += 1
            }
            for await r in group { collected.append(r) }
        }
        return collected.sorted { $0.0 < $1.0 }.compactMap { $0.1 }
    }

    /// Pick the server song that best matches a Last.fm track; skip (nil) if the
    /// title doesn't match at all, to avoid adding unrelated songs.
    private static func bestMatch(in songs: [Song], title: String, artist: String) -> Song? {
        guard !songs.isEmpty else { return nil }
        let t = title.lowercased(), a = artist.lowercased()
        let titleMatches = songs.filter {
            let st = $0.title.lowercased()
            return st == t || st.contains(t) || t.contains(st)
        }
        guard !titleMatches.isEmpty else { return nil }
        if let both = titleMatches.first(where: {
            let sa = $0.artist?.lowercased() ?? ""
            return !a.isEmpty && (sa.contains(a) || a.contains(sa))
        }) { return both }
        return titleMatches.first
    }

    // MARK: - Saved-state tracking (UserDefaults; mirrors the mix signature flow)

    private var savedKey: String { "musika_wrapped_saved_v1" }

    private func savedSignatures() -> [String: String] {
        (UserDefaults.standard.dictionary(forKey: savedKey) as? [String: String]) ?? [:]
    }

    private func signature(for stats: ListeningStats) -> String {
        let head = stats.topSongs.prefix(50).map { "\($0.title)|\($0.artist)" }.joined(separator: "~")
        var h = 5381
        for b in "\(stats.period.title)|\(head)".utf8 { h = ((h &* 33) &+ Int(b)) & 0x7fffffffffffffff }
        return String(h, radix: 16)
    }

    /// Whether the playlist exists on the server, and whether it still matches.
    ///
    /// The local signature alone cannot answer this: it only records what *this device*
    /// saved, so a playlist made on another one — or one whose signature was lost — read
    /// as "never saved" and the button kept offering to create a duplicate.
    private func refreshSaveState() async {
        guard let stats else { saveState = .notSaved; return }
        guard let server = ServerManager.shared.currentServer,
              let playlists = try? await SubsonicClient.shared.getPlaylists(server: server) else {
            // Offline: fall back to what we remember saving, which is better than
            // insisting nothing has ever been saved.
            saveState = savedSignatures()[stats.period.title] == signature(for: stats) ? .saved : .notSaved
            return
        }
        let name = playlistName(for: stats)
        guard let playlist = playlists.first(where: { $0.name == name || $0.name == legacyName(for: stats) }) else { saveState = .notSaved; return }
        savedPlaylistId = playlist.id
        saveState = savedSignatures()[stats.period.title] == signature(for: stats) ? .saved : .outdated
    }

    private func playlistName(for stats: ListeningStats) -> String {
        "Wrapped \(stats.period.title)"
    }

    /// The name earlier versions saved it under, so that playlist is found and renamed
    /// rather than doubled.
    private func legacyName(for stats: ListeningStats) -> String {
        "Wrapped • \(stats.period.title)"
    }

    private func markSaved(_ stats: ListeningStats) {
        var sigs = savedSignatures()
        sigs[stats.period.title] = signature(for: stats)
        UserDefaults.standard.set(sigs, forKey: savedKey)
    }

    // MARK: - Hero

    private var hero: some View {
        VStack(spacing: 14) {
            Group {
                if let artist = stats?.topArtists.first, artist.serverCoverArt != nil || artist.imageURL != nil {
                    WrappedArtwork(coverArt: artist.serverCoverArt, imageURL: artist.imageURL, size: 200, circle: true)
                } else {
                    GeneratedCoverView(nature: .retrospective(period.coverLabel), size: 200, cornerRadius: 24)
                }
            }
            .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
            VStack(spacing: 4) {
                Text(period.title).font(.largeTitle.bold())
                Text(heroSubtitle).font(.headline).foregroundStyle(accent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private var heroSubtitle: String {
        if let stats, stats.hasData { return stats.personality }
        return String(localized: "Your year in music")
    }

    #if os(iOS)
    private var storyButton: some View {
        Button { showStory = true } label: {
            Label("Play Your Story", systemImage: "play.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(accent, in: RoundedRectangle(cornerRadius: 16))
                .foregroundStyle(accent.onFill)
        }
        .buttonStyle(.plain)
    }
    #endif

    private func habitsCard(_ habits: ListeningHabits) -> some View {
        cardSection(title: "Your habits", icon: "clock") {
            VStack(alignment: .leading, spacing: 10) {
                if let day = habits.favoriteWeekday {
                    habitLine("Favorite day", Calendar.current.standaloneWeekdaySymbols[day - 1].capitalized)
                }
                if let hour = habits.favoriteHour,
                   let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) {
                    habitLine("Favorite time", date.formatted(.dateTime.hour()))
                }
                habitLine("Longest streak", String(localized: "\(habits.longestStreak) days in a row"))
                if let discovery = habits.discovery { habitLine("Your discovery", discovery) }
            }
        }
    }

    private func habitLine(_ title: LocalizedStringKey, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(verbatim: value).fontWeight(.semibold).lineLimit(1)
        }
        .font(.subheadline)
    }

    // MARK: - Save as playlist (prominent)

    private func savePlaylistButton(_ stats: ListeningStats) -> some View {
        Button {
            if saveState == .saved, let savedPlaylistId {
                AudioPlayer.shared.pendingPlaylistId = savedPlaylistId
            } else {
                Task { await saveAsPlaylist(stats) }
            }
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(saveState == .saved ? AnyShapeStyle(accent) : AnyShapeStyle(accent.opacity(0.15)))
                        .frame(width: 34, height: 34)
                    if isSaving {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: saveIcon)
                            .font(.subheadline.bold())
                            .foregroundStyle(saveState == .saved ? .white : accent)
                    }
                }
                Text(saveTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(saveState == .saved && savedPlaylistId == nil ? .secondary : .primary)
                Spacer()
                if !isSaving && (saveState != .saved || savedPlaylistId != nil) {
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.themeSecondaryBg, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .disabled(isSaving || (saveState == .saved && savedPlaylistId == nil))
        .animation(.easeInOut(duration: 0.2), value: saveState)
    }

    private var saveIcon: String {
        switch saveState {
        case .saved: return "star.fill"
        case .outdated: return "arrow.trianglehead.clockwise"
        case .notSaved: return "plus"
        }
    }

    private var saveTitle: LocalizedStringKey {
        switch saveState {
        case .saved: return "Saved to Playlists"
        case .outdated: return "Update Playlist"
        case .notSaved: return "Save as Playlist"
        }
    }

    // MARK: - Stat tiles

    @ViewBuilder
    private func statTiles(_ stats: ListeningStats) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(tiles(for: stats), id: \.title) { tile in
                statTile(tile.title, value: tile.value, icon: tile.icon)
            }
        }
    }

    private func tiles(for stats: ListeningStats) -> [(title: String, value: String, icon: String)] {
        let time = timeLabel(stats.totalMinutes)
        switch stats.source {
        case .device:
            return [
                ("Songs Played", "\(stats.totalPlays)", "play.circle.fill"),
                ("Listening Time", time, "clock.fill"),
                ("Unique Songs", "\(stats.uniqueSongs)", "music.note"),
                ("Artists", "\(stats.uniqueArtists)", "music.mic")
            ]
        case .lastfm:
            let second: (String, String, String) = stats.totalMinutes > 0
                ? ("Listening Time", "~\(time)", "clock.fill")
                : ("All-Time Scrobbles", abbreviate(stats.allTimeScrobbles ?? 0), "infinity")
            return [
                ("Scrobbles", abbreviate(stats.totalPlays), "waveform.path.ecg"),
                second,
                // Distinct tracks/artists across the whole period (Last.fm @attr total),
                // abbreviated — not the fetch cap that used to read a flat "200".
                ("Different Tracks", abbreviate(stats.uniqueSongs), "music.note"),
                ("Different Artists", abbreviate(stats.uniqueArtists), "music.mic")
            ]
        }
    }

    private func timeLabel(_ minutes: Int) -> String {
        if minutes <= 0 { return "—" }
        if minutes < 60 { return String(localized: "\(minutes) min") }
        let hours = Double(minutes) / 60.0
        return hours < 10 ? String(format: String(localized: "%.1f hrs"), locale: .current, hours) : String(localized: "\(Int(hours.rounded())) hrs")
    }

    private func abbreviate(_ n: Int) -> String {
        if n >= 1000 { return Double(n).formatted(.number.notation(.compactName).precision(.fractionLength(0...1))) }
        return "\(n)"
    }

    private func statTile(_ title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).font(.title3).foregroundStyle(accent)
            Text(value).font(.title.bold()).lineLimit(1).minimumScaleFactor(0.6)
            Text(LocalizedStringKey(title)).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.themeSecondaryBg, in: RoundedRectangle(cornerRadius: 18))
        #if os(iOS)
        .scrollEnter()
        #endif
    }

    // MARK: - Lists

    private func topSongsCard(_ stats: ListeningStats) -> some View {
        cardSection(title: "Top Songs", icon: "star.fill") {
            VStack(spacing: 12) {
                ForEach(Array(stats.topSongs.prefix(5).enumerated()), id: \.element.id) { index, song in
                    Button {
                        if let sid = song.serverId { playServerSong(id: sid, in: stats) }
                    } label: {
                        HStack(spacing: 12) {
                            rankBadge(index + 1)
                            WrappedArtwork(coverArt: song.coverArt, imageURL: song.imageURL, size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                MarqueeText(text: song.title, font: .subheadline.weight(.medium), alignment: .leading)
                                MarqueeText(text: song.artist.displayCredit, font: .caption, color: .secondary, alignment: .leading)
                            }
                            Spacer()
                            playsLabel(song.plays)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(song.serverId == nil)
                    .contextMenu { if let sid = song.serverId { songMenu(sid, in: stats) } }
                }
            }
        }
    }

    /// Play a row, with the rest of the retrospective behind it.
    ///
    /// This used to hand `playSong` a single track and no source at all, which left Now
    /// Playing with an empty header — nothing to name where the music came from, and
    /// nothing to tap to get back — and no queue, so the song ended and playback stopped.
    private func playServerSong(id: String, in stats: ListeningStats) {
        guard let server = ServerManager.shared.currentServer else { return }
        let ids = stats.topSongs.compactMap(\.serverId)
        guard let start = ids.firstIndex(of: id) else { return }
        Task {
            // Resolve the whole list, in order, so next/previous walk the retrospective.
            let songs = await withTaskGroup(of: (Int, Song?).self) { group in
                for (index, songId) in ids.enumerated() {
                    group.addTask {
                        (index, try? await SubsonicClient.shared.getSong(server: server, id: songId))
                    }
                }
                var pairs: [(Int, Song)] = []
                for await (index, song) in group { if let song { pairs.append((index, song)) } }
                return pairs.sorted { $0.0 < $1.0 }.map { $0.1 }
            }
            guard let index = songs.firstIndex(where: { $0.id == id }) ?? (songs.isEmpty ? nil : start)
            else { return }
            await MainActor.run {
                AudioPlayer.shared.playSong(songs[index], fromQueue: songs, startIndex: index,
                                            source: .wrapped(period: stats.period))
            }
        }
    }

    // MARK: Long-press menus

    private static func fetchSong(_ id: String) async -> Song? {
        guard let server = ServerManager.shared.currentServer else { return nil }
        return try? await SubsonicClient.shared.getSong(server: server, id: id)
    }

    private static func fetchAlbumSongs(_ id: String) async -> [Song] {
        guard let server = ServerManager.shared.currentServer else { return [] }
        return (try? await SubsonicClient.shared.getAlbum(server: server, id: id))?.song ?? []
    }

    @ViewBuilder
    private func songMenu(_ sid: String, in stats: ListeningStats) -> some View {
        let player = AudioPlayer.shared
        Button { playServerSong(id: sid, in: stats) } label: { Label("Play", systemImage: "play") }
        Button { Task { if let song = await Self.fetchSong(sid) { player.playNext(song) } } } label: {
            Label("Play Next", systemImage: "text.insert")
        }
        Button { Task { if let song = await Self.fetchSong(sid) { player.addToQueue(song) } } } label: {
            Label("Add to Queue", systemImage: "text.append")
        }
        #if os(iOS)
        Button { Task { addingToPlaylist = await Self.fetchSong(sid) } } label: {
            Label("Add to Playlist", systemImage: "text.badge.plus")
        }
        #endif
        Divider()
        Button { Task { if let id = await Self.fetchSong(sid)?.albumId { player.pendingAlbumId = id } } } label: {
            Label("Go to Album", systemImage: "square.stack")
        }
        Button { Task { if let id = await Self.fetchSong(sid)?.artistId { player.pendingArtistId = id } } } label: {
            Label("Go to Artist", systemImage: "person")
        }
    }

    @ViewBuilder
    private func albumMenu(_ sid: String, name: String) -> some View {
        let player = AudioPlayer.shared
        Button {
            Task {
                let songs = await Self.fetchAlbumSongs(sid)
                if let first = songs.first { player.playSong(first, fromQueue: songs, source: .album(id: sid, name: name)) }
            }
        } label: { Label("Play", systemImage: "play") }
        Button { Task { player.playShuffled(await Self.fetchAlbumSongs(sid), source: .album(id: sid, name: name)) } } label: {
            Label("Shuffle", systemImage: "shuffle")
        }
        Button { Task { player.playNext(await Self.fetchAlbumSongs(sid), name: name) } } label: {
            Label("Play Next", systemImage: "text.insert")
        }
        Button { Task { player.addToQueue(await Self.fetchAlbumSongs(sid)) } } label: {
            Label("Add to Queue", systemImage: "text.append")
        }
    }

    @ViewBuilder
    private func artistMenu(_ sid: String, name: String) -> some View {
        let player = AudioPlayer.shared
        Button {
            Task {
                guard let server = ServerManager.shared.currentServer,
                      let songs = try? await SubsonicClient.shared.getTopSongs(server: server, artistName: name),
                      !songs.isEmpty else { return }
                player.playShuffled(songs, source: .artist(id: sid, name: name))
            }
        } label: { Label("Shuffle", systemImage: "shuffle") }
        Button { player.pendingArtistId = sid } label: { Label("Go to Artist", systemImage: "person") }
        Button { toggleHidden(name) } label: { Label("Hide from Wrapped", systemImage: "eye.slash") }
    }

    private func topArtistsCard(_ stats: ListeningStats) -> some View {
        cardSection(title: "Top Artists", icon: "music.mic") {
            VStack(spacing: 12) {
                ForEach(Array(stats.topArtists.prefix(5).enumerated()), id: \.element.id) { index, artist in
                    let row = HStack(spacing: 12) {
                        rankBadge(index + 1)
                        // serverCoverArt is the real library image; Last.fm dropped artist art.
                        WrappedArtwork(coverArt: artist.serverCoverArt, imageURL: artist.imageURL, size: 44, circle: true)
                        VStack(alignment: .leading, spacing: 2) {
                            MarqueeText(text: artist.name, font: .subheadline.weight(.medium), alignment: .leading)
                            if artist.minutes > 0 {
                                Text("\(artist.minutes) min").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        playsLabel(artist.plays)
                    }
                    .contentShape(Rectangle())

                    if let sid = artist.serverId {
                        Group {
                            #if os(iOS)
                            auraNavigationLink {
                                ArtistDetailView(artistId: sid, artistName: artist.name, coverArt: artist.serverCoverArt)
                            } label: { row }
                                .buttonStyle(.plain)
                            #else
                            Button { AudioPlayer.shared.pendingArtistId = sid } label: { row }
                                .buttonStyle(.plain)
                            #endif
                        }
                        .contextMenu { artistMenu(sid, name: artist.name) }
                    } else {
                        row.contextMenu {
                            Button { toggleHidden(artist.name) } label: { Label("Hide from Wrapped", systemImage: "eye.slash") }
                        }
                    }
                }
                if !hiddenNames.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Hidden from Wrapped").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(hiddenNames, id: \.self) { name in
                            HStack {
                                Text(verbatim: name.capitalized).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                                Spacer()
                                Button("Show") { toggleHidden(name) }.font(.subheadline.weight(.semibold))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func topAlbumsCard(_ stats: ListeningStats) -> some View {
        cardSection(title: "Top Albums", icon: "square.stack.fill") {
            VStack(spacing: 12) {
                ForEach(Array(stats.topAlbums.prefix(5).enumerated()), id: \.element.id) { index, album in
                    let row = HStack(spacing: 12) {
                        rankBadge(index + 1)
                        WrappedArtwork(coverArt: album.coverArt, imageURL: album.imageURL, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            MarqueeText(text: album.name, font: .subheadline.weight(.medium), alignment: .leading)
                            MarqueeText(text: album.artist.displayCredit, font: .caption, color: .secondary, alignment: .leading)
                        }
                        Spacer()
                        playsLabel(album.plays)
                    }
                    .contentShape(Rectangle())

                    if let sid = album.serverId {
                        Group {
                            #if os(iOS)
                            auraNavigationLink { AlbumDetailView(albumId: sid) } label: { row }
                                .buttonStyle(.plain)
                            #else
                            Button { AudioPlayer.shared.pendingAlbumId = sid } label: { row }
                                .buttonStyle(.plain)
                            #endif
                        }
                        .contextMenu { albumMenu(sid, name: album.name) }
                    } else {
                        row
                    }
                }
            }
        }
    }

    private func topGenresCard(_ stats: ListeningStats) -> some View {
        cardSection(title: "Top Genres", icon: "guitars.fill") {
            let maxPlays = max(stats.topGenres.first?.plays ?? 1, 1)
            VStack(spacing: 10) {
                ForEach(stats.topGenres) { genre in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(genre.name).font(.subheadline.weight(.medium))
                            Spacer()
                            if stats.source == .device {
                                Text("\(genre.plays)×").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        GeometryReader { geo in
                            Capsule().fill(accent.opacity(0.25))
                                .overlay(alignment: .leading) {
                                    Capsule().fill(accent)
                                        .frame(width: geo.size.width * CGFloat(genre.plays) / CGFloat(maxPlays))
                                }
                        }
                        .frame(height: 8)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func sourceFootnote(_ stats: ListeningStats) -> some View {
        if stats.source == .lastfm {
            VStack(spacing: 2) {
                Text(LastfmService.shared.usesLastfm ? "Powered by your Last.fm scrobbles" : "Powered by your ListenBrainz listens")
                if let year = stats.scrobblingSinceYear {
                    Text("Scrobbling since \(String(year))")
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
        } else if let since = habits?.since {
            // The log began inside the period: say what it covers.
            Text("Counted on this device since \(since.formatted(date: .abbreviated, time: .omitted))")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
        }
    }

    // MARK: - Empty / error

    /// A year with a handful of listens (2025 on a ListenBrainz with a gap): three minutes
    /// is not a Wrapped.
    private var tooThin: Bool {
        guard !statsMode, let stats, stats.hasData else { return false }
        return stats.totalPlays < 20
    }

    /// Nothing to tell after all: back to the page, which says why. Asked once a load is
    /// done: on the way to a new year its numbers are empty for a moment, and that closed
    /// the story on every change of year.
    private func closeStoryIfEmpty() {
        #if os(iOS)
        let empty = errorMessage != nil || stats?.hasData == false || tooThin
        if !showStory, closedForThin, !empty, stats?.period == period {
            closedForThin = false
            showStory = true
            return
        }
        guard showStory, empty else { return }
        closedForThin = true
        showDetails = true
        showStory = false
        #endif
    }

    private var thinState: some View {
        VStack(spacing: 14) {
            Image(systemName: "waveform.slash").font(.system(size: 40)).foregroundStyle(accent)
            Text("Not enough listens in \(period.title)").font(.headline).multilineTextAlignment(.center)
            Text("A Wrapped needs a few more listens to tell a story.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .background(Color.themeSecondaryBg, in: RoundedRectangle(cornerRadius: 18))
        #if os(iOS)
        .scrollEnter()
        #endif
        .padding(.top, 8)
    }

    private var emptyState: some View {
        let isLastfm = source == .lastfm
        return VStack(spacing: 14) {
            Image(systemName: isLastfm ? "waveform.slash" : "hourglass")
                .font(.system(size: 40)).foregroundStyle(accent)
            Text(isLastfm ? "No scrobbles for \(period.title) yet" : "Your Wrapped is still being written")
                .font(.headline).multilineTextAlignment(.center)
            Text(isLastfm
                 ? "Once Last.fm has scrobbles in this period, your top songs, artists, and genres show up here."
                 : "Keep listening — your top songs, artists, and genres for \(period.title) will appear here as you play music.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .background(Color.themeSecondaryBg, in: RoundedRectangle(cornerRadius: 18))
        #if os(iOS)
        .scrollEnter()
        #endif
        .padding(.top, 8)
    }

    private var lastfmProCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Last.fm now needs Pro", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
            Text("Your Wrapped uses this device's listening instead. ListenBrainz is free and can import your whole Last.fm history.")
                .font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Link("Import to ListenBrainz", destination: Self.listenbrainzImport)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.themeSecondaryBg, in: RoundedRectangle(cornerRadius: 18))
        #if os(iOS)
        .scrollEnter()
        #endif
    }

    private func errorCard(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.icloud").font(.system(size: 36)).foregroundStyle(.orange)
            Text(verbatim: String(localized: "Couldn't load from \(ListenBrainz.isSource ? "ListenBrainz" : "Last.fm")")).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("Retry") { Task { await reload() } }
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(Color.appAccent.onFill)
                Button("Use Device Data") { source = .device }
                    .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(Color.themeSecondaryBg, in: RoundedRectangle(cornerRadius: 18))
        #if os(iOS)
        .scrollEnter()
        #endif
        .padding(.top, 8)
    }

    // MARK: - Building blocks

    private func playsLabel(_ plays: Int) -> some View {
        Text("\(abbreviate(plays))×")
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(.secondary)
    }

    private func cardSection<Content: View>(title: LocalizedStringKey, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundStyle(accent)
                Text(title).font(.title3.bold())
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.themeSecondaryBg, in: RoundedRectangle(cornerRadius: 18))
        #if os(iOS)
        .scrollEnter()
        #endif
    }

    private func rankBadge(_ rank: Int) -> some View {
        Text("\(rank)")
            .font(.subheadline.bold().monospacedDigit())
            .foregroundStyle(rank == 1 ? .white : .secondary)
            .frame(width: 26, height: 26)
            .background(rank == 1 ? AnyShapeStyle(accent) : AnyShapeStyle(Color.themeGroupedBg), in: Circle())
    }
}

/// Artwork for a Wrapped row — a Subsonic cover id (device source) or a remote
/// Last.fm image URL, falling back to a music-note placeholder.
private struct WrappedArtwork: View {
    let coverArt: String?
    let imageURL: String?
    var size: CGFloat = 44
    var circle: Bool = false

    var body: some View {
        Group {
            if let coverArt {
                CoverArtImage(coverArt: coverArt, size: size, cornerRadius: circle ? size / 2 : 8)
            } else if let imageURL, let url = URL(string: imageURL) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        placeholder
                    }
                }
                .frame(width: size, height: size)
                .clipShape(shape)
            } else {
                placeholder.frame(width: size, height: size).clipShape(shape)
            }
        }
    }

    private var shape: AnyShape {
        circle ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 8))
    }

    private var placeholder: some View {
        ZStack {
            Color.primary.opacity(0.08)
            Image(systemName: "music.note").foregroundStyle(.secondary).font(.system(size: size * 0.4))
        }
    }
}

#if os(iOS)
extension View {
    /// Wrapped told as a story over the screen it's opened from.
    func wrappedStory(_ period: Binding<WrappedPeriod?>) -> some View {
        fullScreenCover(item: period) { WrappedView(initialPeriod: $0, storyOnly: true) }
    }
}
#endif
