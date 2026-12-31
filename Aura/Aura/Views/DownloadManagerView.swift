import SwiftUI
import UniformTypeIdentifiers

/// The downloads centre, one sheet for both: Activity (Get It and the songs downloading) and
/// Downloaded (storage, then the albums and the songs kept for offline).
struct DownloadManagerView: View {
    enum Tab: Hashable { case activity, downloaded }

    #if DEBUG
    private static let inScreenshot = Shot.name != nil
    #else
    private static let inScreenshot = false
    #endif

    @State private var dm = DownloadManager.shared
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @State private var searchText = ""
    @State private var searchOpen = false
    @State private var addingToPlaylist: Song?
    @State private var freeBytes: Int64 = 0
    @State private var capacityBytes: Int64 = 0
    /// Select mode (issue 31): tap rows to pick them, then delete them in one go.
    @State private var selecting = false
    @State private var selected: Set<String> = []
    @State private var tab: Tab

    /// The pile opens it on Activity; Settings, Library and offline mode on Downloaded.
    init(tab: Tab = .downloaded) { _tab = State(initialValue: tab) }

    #if !APPSTORE_BUILD
    @State private var fetcher = ReleaseFetcher.shared
    private var fetches: [ReleaseFetch] { fetcher.all }
    #endif

    private var activityEmpty: Bool {
        #if !APPSTORE_BUILD
        if !fetches.isEmpty { return false }
        #endif
        return pendingItems.isEmpty
    }

    /// The Files picker (issue 67): songs from the iPhone itself join the downloads.
    @State private var importing = false

    // MARK: - Shared state

    /// One album's downloaded songs (or one album's in-flight queue items).
    fileprivate struct AlbumGroup: Identifiable {
        let id: String
        let title: String
        let artist: String?
        let coverArt: String?
        var songs: [DownloadedSong] = []
        var queue: [DownloadQueueItem] = []
        var size: Int64 { songs.reduce(0) { $0 + $1.fileSize } }
        var latest: Date { songs.map(\.downloadDate).max() ?? .distantFuture }
        var orderedSongs: [Song] {
            songs.map(\.song).sorted { ($0.discNumber ?? 1, $0.track ?? 0) < ($1.discNumber ?? 1, $1.track ?? 0) }
        }
        var inFlight: [DownloadQueueItem] { queue.filter { $0.state != .failed } }
        var progress: Double {
            let items = inFlight
            return items.isEmpty ? 0 : items.reduce(0) { $0 + $1.progress } / Double(items.count)
        }
    }

    private var filteredDownloads: [DownloadedSong] {
        if searchText.isEmpty {
            return dm.downloadedSongs.sorted { $0.downloadDate > $1.downloadDate }
        }
        return dm.downloadedSongs
            .filter {
                $0.song.title.localizedCaseInsensitiveContains(searchText) ||
                ($0.song.artist ?? "").localizedCaseInsensitiveContains(searchText) ||
                ($0.song.album ?? "").localizedCaseInsensitiveContains(searchText)
            }
            .sorted { $0.downloadDate > $1.downloadDate }
    }

    private var activeItems: [DownloadQueueItem] {
        // The one actually downloading first, then the rest in line.
        dm.queueItems.filter { $0.state == .downloading } + dm.queueItems.filter { $0.state == .waiting }
    }

    private var pausedItems: [DownloadQueueItem] {
        dm.queueItems.filter { $0.state == .paused }
    }

    private var failedItems: [DownloadQueueItem] {
        Self.inScreenshot ? [] : dm.queueItems.filter { $0.state == .failed }
    }

    private var pendingItems: [DownloadQueueItem] { activeItems + pausedItems + failedItems }


    /// Under 2 GB free, the room left shows in orange.
    private var lowSpace: Bool { freeBytes > 0 && freeBytes < 2_000_000_000 }

    private var downloadedBytes: Int64 { dm.downloadedSongs.reduce(0) { $0 + $1.fileSize } }

    /// Downloaded songs (and, when asked, pending queue items) folded into albums,
    /// albums with something in flight first, then the most recently downloaded.
    private func albumGroups(includingQueue: Bool) -> [AlbumGroup] {
        func key(_ song: Song) -> String { song.albumId ?? song.album ?? song.id }
        var groups: [String: AlbumGroup] = [:]
        func group(for song: Song) -> AlbumGroup {
            groups[key(song)] ?? AlbumGroup(id: key(song),
                                             title: song.album ?? String(localized: "Unknown Album"),
                                             artist: song.artist, coverArt: song.coverArt)
        }
        for item in filteredDownloads {
            var g = group(for: item.song)
            g.songs.append(item)
            groups[g.id] = g
        }
        if includingQueue && searchText.isEmpty {
            for item in pendingItems {
                var g = group(for: item.song)
                g.queue.append(item)
                groups[g.id] = g
            }
        }
        return groups.values.sorted {
            if $0.queue.isEmpty != $1.queue.isEmpty { return !$0.queue.isEmpty }
            return $0.latest > $1.latest
        }
    }

    /// What is really moving: the album/playlist being saved, else the song in flight.
    /// An average over hundreds of queued rows sat at 0 % whatever happened.
    private var overallProgress: Double {
        let song = dm.currentDownloadId.flatMap { dm.downloadProgress[$0] } ?? 0
        if let group = dm.currentGroup { return (Double(group.completed) + song) / Double(group.total) }
        return song
    }

    private func refreshStorage() {
        let values = try? URL(fileURLWithPath: NSHomeDirectory())
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        freeBytes = values?.volumeAvailableCapacityForImportantUsage ?? 0
        capacityBytes = Int64(values?.volumeTotalCapacity ?? 0)
    }

    // MARK: - Shared actions

    private func playAll(shuffled: Bool = false) {
        play(dm.downloadedSongs.map(\.song), shuffled: shuffled)
    }

    private func play(_ songs: [Song], shuffled: Bool = false) {
        guard let first = songs.first else { return }
        if shuffled { player.playShuffled(songs, source: .songs) }
        else { player.playSong(first, fromQueue: songs, startIndex: 0, source: .songs) }
    }

    private func pause(_ items: [DownloadQueueItem]) { items.forEach { dm.pauseDownload($0.id) } }
    private func resume(_ items: [DownloadQueueItem]) { items.forEach { dm.resumeDownload($0.id) } }
    private func cancel(_ items: [DownloadQueueItem]) { items.forEach { dm.cancelDownload($0.id) } }
    private func retry(_ items: [DownloadQueueItem]) { items.forEach { dm.retryDownload($0.song) } }

    // MARK: - Body

    var body: some View {
        Group {
            if tab == .activity && !activityEmpty {
                activityLayout
            } else if tab == .downloaded && !dm.downloadedSongs.isEmpty {
                storageLayout
            } else {
                // Empty, the page keeps its head, so the other tab stays one tap away.
                List {
                    pageHead
                    Group {
                        if tab == .activity {
                            ContentUnavailableView("Nothing on its way", systemImage: "arrow.down.circle")
                        } else {
                            emptyState
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                    .plainRow(EdgeInsets())
                }
                .listChrome()
            }
        }
        // Half-way up, the system's blur at the list's foot read as a pale band across the sheet.
        .modifier(NoBottomEdgeBlur())
        #if !APPSTORE_BUILD
        .task { ReleaseFetcher.shared.recheckArrived() }
        #endif
        .tabRootCanvas()
        .listPageBar(Text("Downloads"))
        .task(id: dm.downloadedSongs.count) { refreshStorage() }
        .sheet(item: $addingToPlaylist) { AddToPlaylistView(song: $0) }
        .toolbar {
            if selecting {
                ToolbarItem(placement: .topBarLeading) {
                    Button(selected.count == filteredDownloads.count ? "Deselect All" : "Select All") {
                        selected = selected.count == filteredDownloads.count ? [] : Set(filteredDownloads.map(\.id))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { withAnimation(.snappy) { selecting = false; selected = [] } }.fontWeight(.semibold)
                }
            } else {
                if tab == .downloaded && !dm.downloadedSongs.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        BarSearchField(text: $searchText, open: $searchOpen, prompt: "Search downloads")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { importing = true } label: {
                        Label("Import from Files", systemImage: "square.and.arrow.down")
                    }
                    .tint(.primary)
                }
                if !dm.downloadedSongs.isEmpty || !dm.queueItems.isEmpty || dm.hasPaused {
                    ToolbarItem(placement: .topBarTrailing) { overflowMenu.tint(.primary) }
                }
            }
        }
        .musicFileImporter(isPresented: $importing)
        .safeAreaInset(edge: .bottom) {
            if selecting && !selected.isEmpty {
                Button(role: .destructive) {
                    withAnimation(.snappy) {
                        selected.forEach { dm.deleteSong($0) }
                        selected = []
                        selecting = false
                    }
                } label: {
                    Label { Text("Delete") + Text(verbatim: " (\(selected.count))") } icon: { Image(systemName: "trash") }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Color.red, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20).padding(.bottom, 8)
            }
        }
        .onChange(of: dm.downloadedSongs.count) { selected.formIntersection(dm.downloadedSongs.map(\.id)) }
    }

    private var overflowMenu: some View {
        Menu {
            if dm.isDownloading {
                Button { dm.pauseAllDownloads() } label: { Label("Pause All", systemImage: "pause.circle") }
            }
            if dm.hasPaused {
                Button { dm.resumeAllDownloads() } label: { Label("Resume All", systemImage: "play.circle") }
            }
            if dm.isDownloading || dm.hasPaused {
                Button(role: .destructive) { dm.cancelAllDownloads() } label: { Label("Stop All", systemImage: "stop.circle") }
            }
            if dm.queueItems.contains(where: { $0.state == .completed || $0.state == .cancelled || $0.state == .failed }) {
                Button("Clear Queue History") { dm.clearFinishedFromQueue() }
            }
            if !dm.downloadedSongs.isEmpty {
                Divider()
                Button { withAnimation(.snappy) { selecting = true } } label: { Label("Select", systemImage: "checkmark.circle") }
                Button("Play All") { playAll() }
                Button("Shuffle All") { playAll(shuffled: true) }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
    }

    // MARK: - Shared pieces

    private var emptyState: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle().stroke(accentColor.opacity(0.12), lineWidth: 1).frame(width: 168, height: 168)
                Circle().stroke(accentColor.opacity(0.22), lineWidth: 1).frame(width: 124, height: 124)
                Image(systemName: "arrow.down")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(accentColor)
                    .frame(width: 80, height: 80)
                    .auraGlass(in: Circle(), tint: accentColor.opacity(0.18))
            }
            VStack(spacing: 6) {
                Text("No Downloads").font(.title3.weight(.semibold))
                Text("Download songs or albums to listen offline.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if freeBytes > 0 {
                Text("\(String(localized: "Available")) · \(DownloadManager.formatBytes(freeBytes))")
                    .font(.footnote.monospacedDigit()).foregroundStyle(.tertiary)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Dark rounded pill with an accent icon and label.
    private func pill(_ title: LocalizedStringKey, _ icon: String, role: ButtonRole? = nil,
                      action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            Label(title, systemImage: icon)
                .lineLimit(1).minimumScaleFactor(0.8)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(role == .destructive ? Color.red : accentColor)
                .frame(maxWidth: .infinity).padding(.vertical, 11)
                .background(Color.primary.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.borderless)
    }

    private var playShufflePills: some View {
        HStack(spacing: 10) {
            pill("Play", "play.fill") { playAll() }
            pill("Shuffle", "shuffle") { playAll(shuffled: true) }
        }
    }

    @ViewBuilder
    private var queueControlPills: some View {
        HStack(spacing: 10) {
            if dm.isDownloading { pill("Pause All", "pause.fill") { dm.pauseAllDownloads() } }
            if dm.hasPaused { pill("Resume All", "play.fill") { dm.resumeAllDownloads() } }
            if dm.isDownloading || dm.hasPaused {
                pill("Stop All", "stop.fill", role: .destructive) { dm.cancelAllDownloads() }
            }
        }
    }

    /// Capacity bar: this app's downloads, everything else on the device, free space.
    private func capacityBar(height: CGFloat) -> some View {
        GeometryReader { geo in
            // Downloads against the room left: the whole device made them a dot.
            let total = max(Double(downloadedBytes + freeBytes), 1)
            let mine = Double(downloadedBytes) / total
            HStack(spacing: 2) {
                Capsule().fill(accentColor).frame(width: max(height, (geo.size.width - 2) * mine))
                Capsule().fill(lowSpace ? Color.orange.opacity(0.5) : Color.primary.opacity(0.12))
            }
        }
        .frame(height: height)
        .opacity(capacityBytes > 0 ? 1 : 0)
    }

    private func legend(_ title: LocalizedStringKey, _ value: Int64, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).foregroundStyle(.secondary)
            Text(verbatim: DownloadManager.formatBytes(value)).monospacedDigit()
        }
        .font(.footnote)
    }

    private func thinBar(_ progress: Double, tint: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(tint).frame(width: geo.size.width * progress)
            }
        }
        .frame(height: 3)
        .animation(.linear(duration: 0.2), value: progress)
    }

    private func sizeText(_ bytes: Int64) -> some View {
        Text(verbatim: DownloadManager.formatBytes(bytes))
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func albumMenu(_ group: AlbumGroup) -> some View {
        if !group.songs.isEmpty {
            Button { play(group.orderedSongs) } label: { Label("Play", systemImage: "play.fill") }
            Button { play(group.orderedSongs, shuffled: true) } label: { Label("Shuffle", systemImage: "shuffle") }
        }
        if let albumId = group.songs.first?.song.albumId ?? group.queue.first?.song.albumId {
            Button { player.pendingAlbumId = albumId } label: { Label("Go to Album", systemImage: "square.stack") }
        }
        if !group.queue.isEmpty { queueMenu(group.queue) }
        if !group.songs.isEmpty {
            Divider()
            Button(role: .destructive) {
                group.songs.forEach { dm.deleteSong($0.id) }
            } label: { Label("Remove Download", systemImage: "trash") }
        }
    }

    @ViewBuilder
    private func queueMenu(_ items: [DownloadQueueItem]) -> some View {
        let running = items.filter { $0.state == .downloading || $0.state == .waiting }
        let paused = items.filter { $0.state == .paused }
        let failed = items.filter { $0.state == .failed }
        Divider()
        if !running.isEmpty { Button { pause(running) } label: { Label("Pause", systemImage: "pause.fill") } }
        if !paused.isEmpty { Button { resume(paused) } label: { Label("Resume", systemImage: "play.fill") } }
        if !failed.isEmpty { Button { retry(failed) } label: { Label("Retry", systemImage: "arrow.clockwise") } }
        if !(running + paused).isEmpty {
            Button(role: .destructive) { cancel(running + paused) } label: { Label("Cancel", systemImage: "xmark") }
        }
    }

    // MARK: - Rows

    private func downloadedSongRow(_ downloaded: DownloadedSong, cover: CGFloat, queue: [Song]) -> some View {
        Button {
            if selecting {
                if selected.remove(downloaded.id) == nil { selected.insert(downloaded.id) }
            } else if let idx = queue.firstIndex(where: { $0.id == downloaded.song.id }) {
                player.playSong(downloaded.song, fromQueue: queue, startIndex: idx, source: .songs)
            }
        } label: {
            HStack(spacing: 12) {
                if selecting {
                    Image(systemName: selected.contains(downloaded.id) ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(selected.contains(downloaded.id) ? accentColor : .secondary)
                }
                CoverArtImage(coverArt: downloaded.song.coverArt, size: cover, cornerRadius: cover > 48 ? 8 : 6,
                              fallbackCoverArt: downloaded.song.albumId)
                    .overlay { PlayingCover(id: downloaded.song.id, cornerRadius: cover > 48 ? 8 : 6) }
                VStack(alignment: .leading, spacing: 3) {
                    PlayingTitle(song: downloaded.song)
                    Text("\(downloaded.song.displayArtist?.displayCredit ?? String(localized: "Unknown")) · \(downloaded.song.durationFormatted)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                sizeText(downloaded.fileSize)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { player.playSong(downloaded.song) } label: { Label("Play Now", systemImage: "play.fill") }
            Button { player.playNext(downloaded.song) } label: { Label("Play Next", systemImage: "text.insert") }
            Button { player.addToQueue(downloaded.song) } label: { Label("Add to Queue", systemImage: "text.append") }
            Divider()
            Button { addingToPlaylist = downloaded.song } label: { Label("Add to Playlist", systemImage: "text.badge.plus") }
            if let albumId = downloaded.song.albumId {
                Button { player.pendingAlbumId = albumId } label: { Label("Go to Album", systemImage: "square.stack") }
            }
            GoToArtistItems(credits: downloaded.song.artists, artistId: downloaded.song.artistId)
            Divider()
            Button(role: .destructive) { dm.deleteSong(downloaded.id) } label: {
                Label("Remove Download", systemImage: "trash")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) { dm.deleteSong(downloaded.id) } label: { Image(systemName: "trash") }
                .accessibilityLabel("Delete")
        }
    }

    private func iconButton(_ icon: String, _ color: Color, _ label: LocalizedStringKey,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title3).foregroundStyle(color)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func queueActions(_ item: DownloadQueueItem) -> some View {
        switch item.state {
        case .downloading:
            HStack(spacing: 10) {
                iconButton("pause.circle.fill", .orange, "Pause") { dm.pauseDownload(item.id) }
                iconButton("xmark.circle.fill", .secondary, "Cancel") { dm.cancelDownload(item.id) }
            }
        case .waiting:
            // In line, not started: no pause to offer, only a quiet way out.
            iconButton("xmark", .secondary, "Cancel") { dm.cancelDownload(item.id) }
                .font(.footnote)
        case .paused:
            HStack(spacing: 10) {
                iconButton("play.circle.fill", accentColor, "Resume") { dm.resumeDownload(item.id) }
                iconButton("xmark.circle.fill", .secondary, "Cancel") { dm.cancelDownload(item.id) }
            }
        case .failed, .cancelled:
            iconButton("arrow.clockwise.circle.fill", accentColor, "Retry") { dm.retryDownload(item.song) }
        case .completed:
            Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.green)
        }
    }

    private func queueRow(_ item: DownloadQueueItem, cover: CGFloat) -> some View {
        HStack(spacing: 12) {
            CoverArtImage(coverArt: item.song.coverArt, size: cover, cornerRadius: cover > 48 ? 8 : 6,
                          fallbackCoverArt: item.song.albumId)
                .opacity(item.state == .downloading ? 1 : 0.6)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.song.displayTitle)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                switch item.state {
                case .failed:
                    Text(item.error ?? String(localized: "Failed"))
                        .font(.caption).foregroundStyle(.red).lineLimit(1)
                case .paused:
                    Text("Paused").font(.caption).foregroundStyle(.orange)
                case .waiting:
                    Text("Queued…").font(.caption).foregroundStyle(.tertiary)
                default:
                    Text(item.song.artist?.displayCredit ?? String(localized: "Unknown"))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if item.state == .downloading || item.state == .paused {
                    thinBar(item.progress, tint: item.state == .paused ? .orange : accentColor)
                }
            }
            Spacer(minLength: 8)
            if item.state == .downloading {
                Text("\(Int(item.progress * 100))%")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            queueActions(item)
        }
        .padding(.vertical, 2)
    }

    // MARK: - Layout

    /// What's on its way: each Get It with its step, then the songs downloading.
    /// The 2.0 list head: the page's name, then its two halves as chips, as the other
    /// lists show their sorts. The segmented control in the bar sat under the island.
    private var pageHead: some View {
        ListPageHeader(Text("Downloads")) {
        } chips: {
            ListChip(label: Text("Activity"), selected: tab == .activity) { withAnimation(.snappy) { tab = .activity } }
            ListChip(label: Text("Downloaded"), selected: tab == .downloaded) { withAnimation(.snappy) { tab = .downloaded } }
        }
        .listHeaderRow()
    }

    private var activityLayout: some View {
        List {
            pageHead
            #if !APPSTORE_BUILD
            if !fetches.isEmpty {
                Section {
                    HStack {
                        sectionTitle("Get It")
                        if fetches.contains(where: { !$0.isActive }) {
                            Button("Clear Finished") {
                                for fetch in fetches where !fetch.isActive { fetcher.forget(fetch.id) }
                            }
                            .font(.subheadline).buttonStyle(.borderless)
                        }
                    }
                    .scrollEnter().plainRow(Self.headInsets)
                    ForEach(fetches) { fetch in
                        Group {
                            // In the library: a tap shows where.
                            if let album = fetch.landed {
                                auraNavigationLink { AlbumDetailView(albumId: album) } label: {
                                    FetchListRow(fetch: fetch, tint: accentColor)
                                }
                            } else {
                                // Still coming: the release, with how far each song is.
                                auraNavigationLink { RadarReleaseView(release: fetch.release) } label: {
                                    FetchListRow(fetch: fetch, tint: accentColor)
                                }
                            }
                        }
                            .listRowInsets(rowInsets)
                            .listRowBackground(Color.clear)
                            .swipeActions {
                                Button(fetch.isActive ? "Hide" : "Dismiss", role: fetch.isActive ? nil : .destructive) {
                                    fetch.isActive ? fetcher.hide(fetch.id) : fetcher.forget(fetch.id)
                                }
                            }
                    }
                }
            }
            #endif
            if !pendingItems.isEmpty {
                inProgressCard.plainRow(EdgeInsets(top: 8, leading: 16, bottom: 24, trailing: 16))
            }
            ListEndSpacer()
        }
        .listChrome()
        #if !APPSTORE_BUILD
        .animation(.smooth(duration: 0.3), value: fetches.map(\.id))
        #endif
    }

    private var storageLayout: some View {
        List {
            pageHead
            if searchText.isEmpty {
                storageHeader.plainRow(EdgeInsets(top: 8, leading: 16, bottom: 20, trailing: 16))
                let albums = albumGroups(includingQueue: false)
                if !albums.isEmpty {
                    Section {
                        sectionTitle("Recently Downloaded").scrollEnter().plainRow(Self.headInsets)
                        albumShelf(albums).scrollEnter().plainRow(EdgeInsets(top: 4, leading: 0, bottom: 20, trailing: 0))
                    }
                }
            }
            if !filteredDownloads.isEmpty {
                Section {
                    sectionTitle("Downloaded Songs", trailing: searchText.isEmpty ? nil : "\(filteredDownloads.count)")
                        .scrollEnter().plainRow(Self.headInsets)
                    songRows(filteredDownloads, cover: 44)
                }
            }
            ListEndSpacer()
        }
        .listChrome()
    }

    private var storageHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Storage Used").font(.subheadline).foregroundStyle(.secondary)
                Text(verbatim: dm.totalDownloadSize)
                    .font(.system(size: 44, weight: .bold).monospacedDigit())
                    .contentTransition(.numericText())
                Text("\(dm.downloadedSongs.count) songs")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            capacityBar(height: 10)
            HStack(spacing: 16) {
                legend("Downloaded", downloadedBytes, accentColor)
                legend("Available", freeBytes, lowSpace ? .orange : Color.primary.opacity(0.18))
            }
            if !dm.downloadedSongs.isEmpty { playShufflePills.padding(.top, 4) }
        }
    }

    private var inProgressCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ProgressRing(progress: overallProgress, tint: dm.isDownloading ? accentColor : .orange, lineWidth: 5)
                    .frame(width: 54, height: 54)
                    .overlay {
                        Text("\(Int(overallProgress * 100))%").font(.caption2.weight(.semibold).monospacedDigit())
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text("In Progress").font(.headline)
                    Text("\(pendingItems.count) songs")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
            }
            queueControlPills
            VStack(spacing: 12) {
                ForEach(pendingItems.prefix(6)) { queueRow($0, cover: 40) }
            }
            if pendingItems.count > 6 {
                Text(verbatim: "+\(pendingItems.count - 6)")
                    .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 22))
    }

    private func albumShelf(_ albums: [AlbumGroup]) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(albums.prefix(20)) { group in
                    Button { play(group.orderedSongs) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            CoverArtImage(coverArt: group.coverArt, size: 136, cornerRadius: 12,
                                          placeholderName: group.title)
                            MarqueeText(text: group.title, font: .footnote.weight(.semibold), alignment: .leading)
                            MarqueeText(text: "\(group.artist?.displayCredit ?? String(localized: "Unknown")) · \(DownloadManager.formatBytes(group.size))",
                                        font: .caption.monospacedDigit(), color: .secondary, alignment: .leading)
                        }
                        .frame(width: 136, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { albumMenu(group) }
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }

    private func songRows(_ songs: [DownloadedSong], cover: CGFloat) -> some View {
        let queue = songs.map(\.song)
        return ForEach(songs) { downloadedSongRow($0, cover: cover, queue: queue).scrollEnter().listRowInsets(rowInsets).listRowBackground(Color.clear) }
            .onDelete { offsets in offsets.map { songs[$0].id }.forEach { dm.deleteSong($0) } }
    }

    private func sectionTitle(_ title: LocalizedStringKey, trailing: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.weight(.bold)).foregroundStyle(.primary)
            Spacer()
            if let trailing {
                Text(verbatim: trailing).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .textCase(nil)
    }

    /// The page's 16 points, said out loud: a List's own margin is 20 on the larger screens.
    /// A heading is a row, not a `header`: those stay pinned, over the covers scrolling by.
    private static let headInsets = EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16)
    private var rowInsets: EdgeInsets {
        let vertical = AppSettings.shared.listDensity.verticalPadding
        return EdgeInsets(top: vertical, leading: 16, bottom: vertical, trailing: 16)
    }
}

// MARK: - Helpers

private struct ProgressRing: View {
    let progress: Double
    let tint: Color
    var lineWidth: CGFloat = 4

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.2), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.02, progress))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.2), value: progress)
        }
    }
}

private extension View {
    func plainRow(_ insets: EdgeInsets) -> some View {
        listRowInsets(insets).listRowSeparator(.hidden).listRowBackground(Color.clear)
    }

    func listChrome() -> some View {
        followsFetchCard()
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
    }
}

// MARK: - Import from Files (issue 67)

extension View {
    /// The Files picker for songs, shared by Downloads and the offline Home: the picked files
    /// join the downloads, with the copying and its result told in toasts.
    func musicFileImporter(isPresented: Binding<Bool>) -> some View {
        // Folders too: every audio file inside comes in, at any depth.
        fileImporter(isPresented: isPresented, allowedContentTypes: [.audio, .folder], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result, !urls.isEmpty else { return }
            Task { @MainActor in
                // The progress card above the mini player tells the copying; the toast, the result.
                let (imported, failed) = await DownloadManager.shared.importFiles(urls)
                var text = String(localized: "Imported: \(imported)")
                if failed > 0 { text += ", " + String(localized: "Not imported: \(failed)") }
                ToastManager.shared.show(text, icon: imported > 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            }
        }
    }
}

private struct NoBottomEdgeBlur: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.scrollEdgeEffectHidden(true, for: .bottom) } else { content }
    }
}
