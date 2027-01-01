import SwiftUI
import PhotosUI

struct PlaylistDetailView: View {
    let playlistId: String

    /// `seed` is the playlist as the list tapped showed it: the page opens on its cover, its
    /// name and its colour on the first frame, the songs coming in under them, instead of a
    /// dark placeholder page the cover then lands on.
    init(playlistId: String, seed: Playlist? = nil) {
        self.playlistId = playlistId
        let kept = Self.shown[playlistId]
        let first = kept?.playlist ?? seed.map {
            PlaylistWithSongs(id: $0.id, name: $0.name, songCount: $0.songCount, duration: $0.duration,
                              coverArt: $0.coverArt, owner: $0.owner, entry: nil, comment: $0.comment,
                              public: $0.public, changed: $0.changed)
        }
        _playlist = State(initialValue: first)
        _suggestions = State(initialValue: kept?.suggestions ?? [])
        // Each playlist keeps its own.
        _sortOrder = AppStorage(wrappedValue: .none, "playlistSort.\(playlistId)")
        _sortAscending = AppStorage(wrappedValue: true, "playlistSortAscending.\(playlistId)")
    }

    @Environment(ServerManager.self) private var serverManager
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @AppStorage private var sortOrder: SongSortOrder
    @AppStorage private var sortAscending: Bool
    @State private var playlist: PlaylistWithSongs?
    @State private var isLoading = true
    @State private var showEditSheet = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showCoverPicker = false
    @State private var pendingRemoval: (song: Song, index: Int)?
    @State private var undoTask: Task<Void, Never>?
    @State private var isStarred = false
    @State private var showDownloadConfirm = false
    @State private var showDuplicatesConfirm = false
    @State private var coverArtRefreshId = UUID()
    @State private var showAddSongs = false
    @State private var showSmartEditor = false
    @State private var suggestions: [Song] = []
    @State private var suggesting = false
    @State private var heroScroll = CoverHeroScroll()
    /// The colour of the cover's foot, which the whole page takes on the iPhone.
    @State private var footTint: (key: String, color: UIColor)?
    @State private var footMissing: String?
    /// Saved from a mix or a radio: its photo, without the words of its cover.
    @State private var mixPhoto: (key: String, art: MixCoverArt?)?

    var body: some View {
        Group {
            if let playlist = playlist {
                List {
                    // The album's opening: a playlist reads as the same kind of page.
                    playlistHero(playlist)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)

                    if let entry = playlist.entry {
                        let rows = SongSortOrder.rows(entry, by: sortOrder, ascending: sortAscending)
                        let songs = rows.map(\.element)
                        ForEach(Array(rows.enumerated()), id: \.element.offset) { row, place in
                            let (index, song) = place
                            SongRowView(song: song, tappableArtist: false, disableSwipeActions: true,
                                        scrollsTitle: songs.count <= 300,
                                        onRemove: { removeSong(song: song, at: index) }) {
                                player.playSong(song, fromQueue: songs, startIndex: row, source: .playlist(id: playlistId, name: playlist.name))
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    removeSong(song: song, at: index)
                                } label: {
                                    Image(systemName: "minus.circle")
                                }
                                .accessibilityLabel("Remove")
                                Button { player.playNext(song) } label: {
                                    Image(systemName: "text.insert")
                                }
                                .accessibilityLabel("Play Next")
                                .tint(.blue)
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button { player.addToQueue(song) } label: {
                                    Image(systemName: "text.append")
                                }
                                .accessibilityLabel("Add to Queue")
                                .tint(.orange)
                            }
                            .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding,
                                                      leading: 16,
                                                      bottom: AppSettings.shared.listDensity.verticalPadding,
                                                      trailing: 16))
                        }
                        // Closes the list as it does an album's.
                        if !songs.isEmpty {
                            ListSummaryRow(text: Self.summary(of: songs))
                        }
                    }
                    if playlist.entry == nil {
                        // The songs on their way, on the page's colour under the cover.
                        ForEach(0..<8, id: \.self) { _ in
                            SkeletonSongRow()
                                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        }
                    } else if playlist.entry?.isEmpty ?? true {
                        emptyPlaylistPrompt
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                    if !suggestions.isEmpty || suggesting {
                        suggestionsSection
                    }

                    ListEndSpacer()
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                .listStyle(.plain)
                .followsFetchCard()
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
                .modifier(AlbumPageChrome(title: playlist.name,
                                          page: pageColor, scroll: heroScroll))
                .environment(\.appAccentColor, CoverHeroKit.highlight(on: footColor) ?? accentColor)
            } else if isLoading {
                List {
                    SkeletonPlaylistHeader()
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)

                    ForEach(0..<10, id: \.self) { _ in
                        SkeletonSongRow()
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                            .listRowBackground(Color.clear)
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
                    Button { togglePlaylistStar() } label: {
                        Label(isStarred ? "Unpin" : "Pin", systemImage: isStarred ? "pin.slash" : "pin")
                    }
                    Button {
                        if !shownSongs.isEmpty { player.playNext(shownSongs, name: playlist?.name ?? "") }
                    } label: {
                        Label("Play Next", systemImage: "text.insert")
                    }
                    Button {
                        if let songs = playlist?.entry, !songs.isEmpty {
                            var shuffled = songs; shuffled.shuffle()
                            player.addToQueue(shuffled)
                        }
                    } label: {
                        Label("Add to Queue", systemImage: "text.append")
                    }
                    if let songs = playlist?.entry, songs.count > 1 {
                        Menu {
                            SongSortMenu(songs: songs, order: $sortOrder, ascending: $sortAscending)
                        } label: {
                            Label("Sort By", systemImage: "arrow.up.arrow.down")
                        }
                    }
                    downloadMenuButton
                    Toggle(isOn: Binding(
                        get: { DownloadManager.shared.keptPlaylistIds.contains(playlistId) },
                        set: { DownloadManager.shared.setKeepDownloaded(playlistId, $0) }
                    )) {
                        Label("Keep Downloaded", systemImage: "arrow.down.circle.dotted")
                    }
                    Button { ServerLink.share(playlistId) } label: {
                        Label("Share Link", systemImage: "link")
                    }
                    Divider()
                    if SmartPlaylists.rules(for: playlistId) != nil {
                        Button { showSmartEditor = true } label: {
                            Label("Edit Rules", systemImage: "wand.and.stars")
                        }
                    } else {
                        Button { showAddSongs = true } label: {
                            Label("Add Songs", systemImage: "plus")
                        }
                    }
                    Button { showEditSheet = true } label: {
                        Label("Modify", systemImage: "pencil")
                    }
                    if !duplicateIndexes.isEmpty {
                        Button(role: .destructive) { showDuplicatesConfirm = true } label: {
                            Label("Remove Duplicates", systemImage: "square.on.square.dashed")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .rotationEffect(.degrees(90))
                }
                // In the back button's colour, not the accent: the pair frames the page.
                .tint(.primary)
                .coverDisc(true)
            }
            .coverGlass(true)
        }
        .auraSettleTopBar()
        .confirmationDialog("Download Playlist?", isPresented: $showDownloadConfirm, titleVisibility: .visible) {
            Button("Download All Songs") {
                if let songs = playlist?.entry, !songs.isEmpty {
                    Task { await DownloadManager.shared.downloadAlbum(songs, groupId: playlistId, name: playlist?.name) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Download all \(playlist?.entry?.count ?? 0) songs in this playlist?")
        }
        .confirmationDialog("Remove Duplicates?", isPresented: $showDuplicatesConfirm, titleVisibility: .visible) {
            Button("Remove Duplicates", role: .destructive) { removeDuplicates() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The first copy of each song stays. Copies to remove: \(duplicateIndexes.count)")
        }
        .task {
            isStarred = AppSettings.shared.isPinned(playlistId)
            await loadPlaylist()
        }
        .task(id: playlist?.coverArt) {
            guard let key = playlist?.coverArt, footColor == nil else { return }
            // From the small copy, as on the album page: the page waits for this colour.
            let color = await PageTint.foot(key, cacheToken: playlist?.changed)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) {
                if let color { footTint = (key, color) } else { footMissing = key }
            }
        }
        .task(id: "\(playlist?.coverArt ?? "")\(coverArtRefreshId)") {
            guard let playlist, let key = playlist.coverArt else { return }
            let art = await MixCoverArt.saved(playlistId, name: playlist.name, coverArt: key,
                                              songs: playlist.entry ?? [])
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { mixPhoto = (key, art) }
        }
        // Edits made here are what a reopen shows first.
        .onDisappear { if let playlist { Self.shown[playlistId] = (playlist, suggestions) } }
        .sheet(isPresented: $showSmartEditor) {
            SmartPlaylistEditor(playlistId: playlistId, name: playlist?.name ?? "") { _ in
                Task { await loadPlaylist() }
            }
        }
        .sheet(isPresented: $showAddSongs) {
            AddSongsSheet(playlistSongs: playlist?.entry ?? []) { song in
                await add(song)
            }
        }
        .sheet(isPresented: $showEditSheet) {
            if let pl = playlist {
                PlaylistEditView(playlistId: pl.id, currentName: pl.name, currentComment: pl.comment ?? "", coverArt: pl.coverArt) {
                    await loadPlaylist()
                }
            }
        }
        .photosPicker(isPresented: $showCoverPicker, selection: $selectedPhoto, matching: .images)
        .onChange(of: selectedPhoto) { _, newItem in
            handlePhotoPicked(newItem)
        }
    }

    /// The Download entry for the playlist menu — reflects the three group states.
    @ViewBuilder private var downloadMenuButton: some View {
        if DownloadManager.shared.isGroupDownloading(playlistId) {
            Button(role: .destructive) {
                DownloadManager.shared.cancelGroupDownload(playlistId)
            } label: {
                Label("Cancel Download", systemImage: "xmark.circle")
            }
        } else if let songs = playlist?.entry, !songs.isEmpty, DownloadManager.shared.allDownloaded(songs.map { $0.id }) {
            Button {} label: {
                Label("Downloaded", systemImage: "checkmark.circle.fill")
            }
            .disabled(true)
        } else {
            Button {
                showDownloadConfirm = true
            } label: {
                Label("Download", systemImage: "arrow.down.circle")
            }
        }
    }

    /// "12 songs · 48 min".
    private static func summary(of songs: [Song]) -> String {
        let seconds = songs.compactMap(\.duration).reduce(0, +)
        let count = songs.count == 1 ? String(localized: "1 song") : String(localized: "\(songs.count) songs")
        guard seconds > 0 else { return count }
        let length = Duration.seconds(max(seconds, 60))
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        return "\(count) · \(length)"
    }

    private func removeSong(song: Song, at index: Int) {
        // A removal still in its undo window goes to the server now: the new one's task
        // replaces its task, and it used to be dropped, coming back on the next load.
        let earlier = pendingRemoval
        // Optimistically remove from local list
        pendingRemoval = (song: song, index: index)
        playlist?.entry?.remove(at: index)
        if let count = playlist?.songCount { playlist?.songCount = count - 1 }
        ToastManager.shared.show(String(localized: "Removed \"\(song.title)\""), icon: "minus.circle.fill",
                                 duration: 4, action: (String(localized: "Undo"), undoRemoval))

        undoTask?.cancel()
        undoTask = Task {
            // ponytail: removals faster than the server answers can still race; a queue if that shows up.
            if let earlier {
                try? await PlaylistEditQueue.shared.remove([earlier.song.id], at: [earlier.index], from: playlistId)
            }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            // Commit removal to server
            await commitRemoval(song, at: index)
        }
    }

    /// The songs in the order the page shows them, which is the order it plays them in.
    private var shownSongs: [Song] {
        SongSortOrder.rows(playlist?.entry ?? [], by: sortOrder, ascending: sortAscending).map(\.element)
    }

    /// Every copy after a song's first, by position.
    private var duplicateIndexes: [Int] {
        let songs = playlist?.entry ?? []
        var seen = Set<String>()
        return songs.indices.filter { !seen.insert(songs[$0].id).inserted }
    }

    private func removeDuplicates() {
        Task {
            // A removal still in its undo window goes first, so the server's positions match ours.
            if let removal = pendingRemoval {
                undoTask?.cancel()
                await commitRemoval(removal.song, at: removal.index)
            }
            let copies = duplicateIndexes
            guard !copies.isEmpty, let songs = playlist?.entry else { return }
            let removed = Set(copies)
            let kept = songs.indices.filter { !removed.contains($0) }.map { songs[$0] }
            do {
                // Only the copies, by position. Sent as the whole list, a long playlist went
                // over Navidrome's cap on a request's parameters: refused, and the copies
                // came back on the next open.
                try await PlaylistEditQueue.shared.remove(copies.map { songs[$0].id }, at: copies, from: playlistId)
                playlist?.entry = kept
                if let count = playlist?.songCount { playlist?.songCount = count - copies.count }
                ToastManager.shared.show(String(localized: "Copies removed: \(copies.count)"), icon: "checkmark")
            } catch {
                ToastManager.shared.show(String(localized: "Couldn't remove the duplicates"), icon: "exclamationmark.triangle")
                await loadPlaylist()
            }
        }
    }

    private func undoRemoval() {
        undoTask?.cancel()
        guard let removal = pendingRemoval else { return }
        // Re-insert the song at its original position
        let insertIndex = min(removal.index, playlist?.entry?.count ?? 0)
        playlist?.entry?.insert(removal.song, at: insertIndex)
        if let count = playlist?.songCount { playlist?.songCount = count + 1 }
        pendingRemoval = nil
    }

    private func commitRemoval(_ song: Song, at songIndex: Int) async {
        do {
            // Out of reach, the removal waits in the queue, by song rather than by row.
            try await PlaylistEditQueue.shared.remove([song.id], at: [songIndex], from: playlistId)
        } catch {
            // If server fails, reload to get correct state
            await loadPlaylist()
        }
        await MainActor.run { pendingRemoval = nil }
    }

    /// Shown when the playlist couldn't be loaded (e.g. the server is
    /// unreachable) so navigating in never leaves a blank screen.
    private var loadFailedView: some View {
        ContentUnavailableView {
            Label("Couldn't load playlist",
                  systemImage: serverManager.hasNetwork ? "exclamationmark.icloud" : "wifi.slash")
        } description: {
            Text("Check your connection or server, then try again.")
        } actions: {
            Button("Retry") {
                Task { await loadPlaylist() }
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(Color.appAccent.onFill)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.themeBg)
    }

    /// What this session last showed of each playlist, suggestions included, so a reopened
    /// one comes back whole at once while the server is asked again.
    @MainActor private static var shown: [String: (playlist: PlaylistWithSongs, suggestions: [Song])] = [:]

    /// The last copy of each playlist, kept on disk, so a page opened again after a relaunch
    /// shows its songs at once instead of grey rows fading into them.
    private static func keptURL(_ id: String) -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("playlists", isDirectory: true)
            .appendingPathComponent(id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id)
    }

    private static func kept(_ id: String) -> PlaylistWithSongs? {
        guard let url = keptURL(id), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PlaylistWithSongs.self, from: data)
    }

    private static func keep(_ playlist: PlaylistWithSongs) {
        guard let url = keptURL(playlist.id), let data = try? JSONEncoder().encode(playlist) else { return }
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    private func loadPlaylist() async {
        // The copy saved for offline shows at once, so a slow mobile network only delays the
        // refresh, not the page.
        await MainActor.run {
            if playlist == nil, let last = Self.shown[playlistId] {
                playlist = last.playlist
                suggestions = last.suggestions
            }
            if playlist?.entry == nil, let kept = Self.kept(playlistId) {
                playlist = kept
            }
            if playlist?.entry == nil,
               let saved = OfflinePlaylistsStore.shared.playlists.first(where: { $0.id == playlistId }) {
                playlist = PlaylistWithSongs(id: saved.id, name: saved.name, songCount: saved.songCount,
                                             duration: saved.songs.compactMap(\.duration).reduce(0, +),
                                             coverArt: saved.coverArt, owner: nil, entry: saved.songs,
                                             comment: saved.comment, public: nil)
            }
            isLoading = playlist?.entry == nil
        }
        guard let server = serverManager.currentServer else {
            await MainActor.run { isLoading = false }
            return
        }
        do {
            var result = try await SubsonicClient.shared.getPlaylist(server: server, id: playlistId)
            // A smart playlist picks its songs again on the way in.
            if await SmartPlaylists.refresh(result, server: server) {
                result = try await SubsonicClient.shared.getPlaylist(server: server, id: playlistId)
            }
            await MainActor.run {
                // The cover is rebuilt only when it changed on the server: rebuilt on every
                // load, it blinked each time the page opened.
                let coverChanged = playlist.map { $0.coverArt != result.coverArt || $0.changed != result.changed } ?? false
                playlist = result
                WrappedCovers.remember(playlistId: playlistId, songs: result.entry ?? [])
                isLoading = false
                if coverChanged { coverArtRefreshId = UUID() }
                Self.keep(result)
            }
            // Warm song thumbnails so rows don't pop in while scrolling — at once, not after
            // the suggestions are worked out. Capped: huge playlists shouldn't trigger
            // hundreds of fetches at once.
            let thumbIds = (result.entry ?? []).prefix(300).compactMap(\.displayCoverArt)
            ArtworkCache.shared.prefetch(coverArtIds: Array(thumbIds), pointSize: 50)
            await MainActor.run { Self.shown[playlistId] = (result, suggestions) }
            if suggestions.isEmpty {
                await MainActor.run { suggesting = true }
                let picked = await PlaylistSuggester.suggest(server: server, for: result.entry ?? [])
                await MainActor.run {
                    suggesting = false
                    withAnimation { suggestions = picked }
                    Self.shown[playlistId] = (result, picked)
                }
            }
        } catch {
            AppLogger.shared.log("❌ Playlist load error: \(error.localizedDescription)")
            await MainActor.run {
                // Only the list's copy and no songs: the failure page, not an empty playlist.
                if playlist?.entry == nil { playlist = nil }
                isLoading = false
            }
        }
    }

    /// An empty playlist says so and offers the way to fill it.
    private var emptyPlaylistPrompt: some View {
        VStack(spacing: 12) {
            Image(systemName: "music.note.list")
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)
            Text("This playlist is empty")
                .font(.headline)
            Text("Add songs here, or from any song's menu with Add to Playlist.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button { showAddSongs = true } label: {
                Label("Add Songs", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .background(accentColor.opacity(0.15), in: Capsule())
                    .foregroundStyle(accentColor)
            }
            .buttonStyle(.borderless)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 32)
    }

    @ViewBuilder
    private var suggestionsSection: some View {
        HStack {
            Text("Suggestions").font(.title3.bold()).scrollEnter()
            Spacer()
            if suggesting {
                // A fresh one each time: a list row's spinner, reused, came back blank.
                ProgressView().id(UUID())
            } else {
                Button {
                    Task {
                        guard let server = serverManager.currentServer else { return }
                        suggesting = true
                        let picked = await PlaylistSuggester.suggest(server: server, for: playlist?.entry ?? [])
                        suggesting = false
                        withAnimation { suggestions = picked }
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Refresh Suggestions")
            }
        }
        .padding(.top, 24)
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        ForEach(suggestions) { song in
            HStack(spacing: 8) {
                SongRowView(song: song, disableSwipeActions: true) {
                    player.playSong(song, fromQueue: [song])
                }
                Button { Task { await add(song) } } label: {
                    Image(systemName: "plus.circle")
                        .font(.title3)
                        .foregroundStyle(accentColor)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Add to Playlist")
            }
            .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding, leading: 16,
                                      bottom: AppSettings.shared.listDensity.verticalPadding, trailing: 8))
            .listRowBackground(Color.clear)
        }
    }

    private func add(_ song: Song) async {
        do {
            let sent = try await PlaylistEditQueue.shared.add([song], to: playlistId)
            await MainActor.run { withAnimation { suggestions.removeAll { $0.id == song.id } } }
            if sent {
                await loadPlaylist()
            } else {
                // Kept for later, it shows here as it does in the saved copy.
                playlist?.entry?.append(song)
                if let count = playlist?.songCount { playlist?.songCount = count + 1 }
            }
        } catch {
            ToastManager.shared.show(String(localized: "Couldn't add the song"), icon: "exclamationmark.triangle")
        }
    }

    private func togglePlaylistStar() {
        // Playlist starring is visual-only (Subsonic doesn't support starring playlists)
        // We use it as a local favourite indicator
        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
            isStarred.toggle()
        }
        // Persist via pinning
        AppSettings.shared.togglePin(playlistId: playlistId)
    }

    @State private var isProcessingPhoto = false

    private func handlePhotoPicked(_ newItem: PhotosPickerItem?) {
        guard let newItem else { return }
        guard !isProcessingPhoto else { return }
        isProcessingPhoto = true
        AppLogger.shared.log("📷 Photo picked, loading data...")
        Task.detached(priority: .userInitiated) {
            do {
                guard let data = try await newItem.loadTransferable(type: Data.self) else {
                    AppLogger.shared.log("📷 Failed to load transferable data")
                    await MainActor.run { isProcessingPhoto = false }
                    return
                }
                AppLogger.shared.log("📷 Got data: \(data.count) bytes, processing...")
                guard let processed = Self.processPickedImageSync(data: data) else {
                    AppLogger.shared.log("📷 Image processing failed")
                    await MainActor.run { isProcessingPhoto = false }
                    return
                }
                AppLogger.shared.log("📷 Done: \(Int(processed.size.width))x\(Int(processed.size.height)), uploading directly")
                // Upload directly — no crop step (crop was causing freezes)
                if let jpegData = processed.jpegData(compressionQuality: 0.9) {
                    await uploadPlaylistCoverArt(data: jpegData)
                }
                await MainActor.run {
                    isProcessingPhoto = false
                }
            } catch {
                AppLogger.shared.log("📷 Error: \(error.localizedDescription)")
                await MainActor.run { isProcessingPhoto = false }
            }
        }
    }

    /// Normalize orientation, center-crop to square, and downscale.
    private static func processPickedImageSync(data: Data) -> UIImage? {
        guard let uiImage = UIImage(data: data) else { return nil }
        var image = uiImage

        // Normalize EXIF orientation
        if image.imageOrientation != .up {
            let renderer = UIGraphicsImageRenderer(size: image.size)
            image = renderer.image { _ in image.draw(at: .zero) }
        }

        // Center-crop to square
        let side = min(image.size.width, image.size.height)
        let x = (image.size.width - side) / 2
        let y = (image.size.height - side) / 2
        if let cgImage = image.cgImage?.cropping(to: CGRect(x: x * image.scale, y: y * image.scale, width: side * image.scale, height: side * image.scale)) {
            image = UIImage(cgImage: cgImage)
        }

        // Downscale to max 1200px for cover art
        let maxDim: CGFloat = 1200
        if max(image.size.width, image.size.height) > maxDim {
            let s = maxDim / max(image.size.width, image.size.height)
            let newSize = CGSize(width: image.size.width * s, height: image.size.height * s)
            let r = UIGraphicsImageRenderer(size: newSize)
            image = r.image { _ in image.draw(in: CGRect(origin: .zero, size: newSize)) }
        }

        return image.preparingForDisplay() ?? image
    }

    /// Pulled out of the header: inlined, the surrounding expression stopped
    /// type-checking in reasonable time.
    private func coverActions(_ playlist: PlaylistWithSongs) -> [CoverMenuAction] {
        [
            CoverMenuAction(title: String(localized: "Change Cover Art"), systemImage: "photo") {
                showCoverPicker = true
            },
            CoverMenuAction(title: String(localized: "Save Cover Art"), systemImage: "square.and.arrow.down") {
                if let period = WrappedCovers.period(for: playlistId) {
                    let artists = WrappedCovers.artists(for: playlistId)
                    if artists.isEmpty {
                        CoverArtSaver.save(rendering: GeneratedCoverView(nature: .retrospective(period.coverLabel),
                                                                         size: 400, cornerRadius: 0))
                    } else {
                        // The cover as it's drawn: the lead artist's photo, "Wrapped" over the year.
                        Task {
                            let mix = WrappedCovers.coverMix(playlistId: playlistId, period: period, artists: artists)
                            if let jpeg = await EditorialMixCover.jpeg(of: mix), let image = UIImage(data: jpeg) {
                                await CoverArtSaver.save(image)
                            }
                        }
                    }
                } else {
                    CoverArtSaver.save(coverArt: playlist.coverArt)
                }
            },
            CoverMenuAction(title: String(localized: "Remove Cover Art"), systemImage: "trash",
                            isDestructive: true) {
                Task { await removePlaylistCoverArt() }
            },
        ]
    }

    // MARK: Cover hero

    private var mixArt: MixCoverArt? {
        guard let key = playlist?.coverArt else { return nil }
        return mixPhoto.flatMap { $0.key == key ? $0.art : nil } ?? MixCoverArt.savedNow(playlistId, coverArt: key)
    }

    private var footColor: UIColor? {
        guard let key = playlist?.coverArt else { return nil }
        if let mixArt { return PageTint.mixFoot(mixArt, key: "saved:\(playlistId):\(key)") }
        if let tint = footTint, tint.key == key { return tint.color }
        return PageTint.footNow(key, cacheToken: playlist?.changed)
    }

    private var pageColor: Color { footColor.map { Color(uiColor: $0) } ?? Color.themeBg }

    private var coverReady: Bool {
        guard let key = playlist?.coverArt else { return true }
        // Not the cover with its words first, then the photo.
        if mixArt == nil, mixPhoto?.key != key, MixCoverArt.isSavedKnown(playlistId, coverArt: key) { return false }
        return footColor != nil || footMissing == key
    }

    private func playlistHero(_ playlist: PlaylistWithSongs) -> some View {
        let songs = shownSongs
        let source = PlaybackSource.playlist(id: playlistId, name: playlist.name)
        let comment = playlist.comment?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return CoverHero(page: pageColor, scroll: heroScroll, ready: coverReady,
                         coverActions: coverActions(playlist)) { side in
            ZStack {
                if let art = mixArt {
                    FaceFilledPhoto(image: art.duotone ?? art.portrait.image, face: art.portrait.face, side: side)
                } else {
                    PlaylistCoverView(playlistId: playlistId, coverArt: playlist.coverArt, cacheToken: playlist.changed,
                                      size: side, cornerRadius: 0, placeholderName: playlist.name, photoOnly: true)
                        .id(coverArtRefreshId)
                }
                if isProcessingPhoto { ProgressView().tint(.white).scaleEffect(1.5) }
            }
        } titles: {
            CoverHeroKit.name(playlist.name)
            // The description in place of the author when one is set.
            if !comment.isEmpty {
                Text(comment).font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(3)
            } else {
                Text(playlist.owner ?? PlaylistOwners.owner(of: playlistId) ?? " ")
                    .font(.title3).foregroundStyle(.white.opacity(0.92)).lineLimit(1)
            }
        } buttons: {
            HStack(spacing: 16) {
                CoverHeroKit.circle("shuffle") {
                    if !songs.isEmpty { player.playShuffled(songs, source: source) }
                }
                CoverHeroKit.play(page: pageColor) {
                    if let first = songs.first { player.playSong(first, fromQueue: songs, source: source) }
                }
                CoverHeroKit.circle(isStarred ? "pin.fill" : "pin") { togglePlaylistStar() }
            }
        }
    }

    private func uploadPlaylistCoverArt(data: Data) async {
        guard let server = serverManager.currentServer,
              await PlaylistCovers.upload(data, playlistId: playlistId, server: server) else { return }
        // The cached picture would otherwise keep showing.
        if let coverArt = playlist?.coverArt {
            ArtworkCache.shared.removeImages(forCoverArt: coverArt)
        }
        await loadPlaylist()
        coverArtRefreshId = UUID()
        NotificationCenter.default.post(name: .playlistCoverChanged, object: playlistId)
    }

    /// Remove a custom playlist cover via the Navidrome native API (reverts to the
    /// auto-generated cover built from the playlist's songs).
    private func removePlaylistCoverArt() async {
        guard let server = serverManager.currentServer else { return }
        guard await PlaylistCovers.remove(playlistId: playlistId, server: server) else {
            ToastManager.shared.show(String(localized: "Couldn’t remove cover art"), icon: "exclamationmark.triangle.fill")
            return
        }
        if let coverArt = playlist?.coverArt {
            ArtworkCache.shared.removeImages(forCoverArt: coverArt)
        }
        await loadPlaylist()
        coverArtRefreshId = UUID()
        NotificationCenter.default.post(name: .playlistCoverChanged, object: playlistId)
        ToastManager.shared.show(String(localized: "Cover art removed"), icon: "checkmark")
    }
}

// MARK: - Playlist Edit View

struct PlaylistEditView: View {
    let playlistId: String
    let currentName: String
    let currentComment: String
    var coverArt: String? = nil
    var onSave: () async -> Void

    @Environment(ServerManager.self) private var serverManager
    @Environment(AudioPlayer.self) private var player

    var body: some View {
        PlaylistFormSheet(playlistId: playlistId, coverArt: coverArt,
                          initialName: currentName, initialComment: currentComment) { name, comment in
            guard let server = serverManager.currentServer,
                  (try? await SubsonicClient.shared.updatePlaylist(server: server, id: playlistId,
                                                                   name: name, comment: comment)) != nil
            else { return false }
            // Now Playing names what plays by its source; a renamed playlist renames it there too.
            if case .playlist(let id, _) = player.playbackSource, id == playlistId {
                player.playbackSource = .playlist(id: id, name: name)
            }
            await onSave()
            return true
        }
    }
}

/// Search the server and add songs one tap at a time, the sheet staying open. Before a
/// search it offers suggestions, so it never opens on a blank page.
struct AddSongsSheet: View {
    let playlistSongs: [Song]
    let onAdd: (Song) async -> Void
    @Environment(ServerManager.self) private var serverManager
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Song] = []
    @State private var suggestions: [Song] = []
    @State private var isSearching = false
    @State private var added: Set<String> = []

    private var alreadyIn: Set<String> { Set(playlistSongs.map(\.id)) }
    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            List {
                VStack(spacing: 12) {
                    SheetTitle("Add Songs")
                        .padding(.horizontal, 16)
                    SearchFieldBar(text: $query, prompt: "Songs, artists, albums")
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                if searching {
                    if results.isEmpty && !isSearching {
                        Text("No results")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    ForEach(results) { row($0) }
                } else if !suggestions.isEmpty {
                    Text("Suggestions")
                        .font(.title3.bold())
                        .scrollEnter()
                        .padding(.top, 8)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    ForEach(suggestions) { row($0) }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .auraSheet()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .task {
                guard let server = serverManager.currentServer else { return }
                suggestions = await PlaylistSuggester.suggest(server: server, for: playlistSongs, count: 25)
            }
            .task(id: query) {
                let text = query.trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty else { results = []; return }
                isSearching = true
                defer { isSearching = false }
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled, let server = serverManager.currentServer else { return }
                let found = try? await SubsonicClient.shared.search3(server: server, query: text,
                                                                     artistCount: 0, albumCount: 0, songCount: 40)
                if !Task.isCancelled { results = found?.song ?? [] }
            }
        }
    }

    private func row(_ song: Song) -> some View {
        let isIn = alreadyIn.contains(song.id) || added.contains(song.id)
        return HStack(spacing: 8) {
            SongRowView(song: song, disableSwipeActions: true) {
                player.playSong(song, fromQueue: [song])
            }
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { _ = added.insert(song.id) }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                Task { await onAdd(song) }
            } label: {
                Image(systemName: isIn ? "checkmark.circle.fill" : "plus.circle")
                    .font(.title3)
                    .foregroundStyle(accentColor)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.borderless)
            .disabled(isIn)
            .accessibilityLabel(isIn ? "Added" : "Add to Playlist")
        }
        .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding, leading: 16,
                                  bottom: AppSettings.shared.listDensity.verticalPadding, trailing: 8))
        .listRowBackground(Color.clear)
    }
}
