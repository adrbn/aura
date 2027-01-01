import SwiftUI

/// The radar's releases, newest first: those the server has whole marked and played from it,
/// the rest previewed and, in the sideload build, to get. They are rows of the page's own List,
/// so they scroll with it and sit on its tinted canvas.
struct RadarReleaseRows: View {
    let releases: [RadarRelease]
    /// The ids of the releases the server has whole.
    let held: Set<String>
    /// Opens a release's own page, a level down — for a release of more than one song.
    let open: (RadarRelease) -> Void

    var body: some View {
        ForEach(releases) { release in
            RadarReleaseRow(release: release, isHeld: held.contains(release.id)) { open(release) }
                .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding, leading: 16,
                                          bottom: AppSettings.shared.listDensity.verticalPadding, trailing: 16))
                .listRowBackground(Color.clear)
        }
    }
}

struct RadarReleaseRow: View {
    let release: RadarRelease
    /// On the server whole: marked, and played from it.
    var isHeld = false
    let open: () -> Void

    @Environment(AudioPlayer.self) private var player
    @Environment(\.openURL) private var openURL
    @Environment(\.appAccentColor) private var accentColor
    @State private var showSoulseek = false
    @State private var isLoadingPreview = false

    private var deezerURL: URL? { release.link.flatMap(URL.init(string:)) }

    /// Only the sideload build can fetch a release, and only with its beta features on.
    private var canSearchSoulseek: Bool {
        #if APPSTORE_BUILD
        return false
        #else
        return AppSettings.shared.betaFeaturesEnabled
        #endif
    }

    // The Mac's text styles run a size or two under the phone's, which left the rows small
    // in a wide window; there they match the Mac's own song rows.
    #if os(macOS)
    private static let titleFont = Font.system(size: 14, weight: .medium)
    private static let detailFont = Font.system(size: 12)
    #else
    private static let titleFont = Font.subheadline.weight(.medium)
    private static let detailFont = Font.caption
    #endif

    var body: some View {
        HStack(spacing: 12) {
            // The app's artwork cache, not AsyncImage: that kept an empty square for good
            // after one failed load, and for a release listed before it had a cover.
            CoverArtImage(coverArt: release.hasCover ? release.cover : nil, size: 50, cornerRadius: 6,
                          placeholderName: release.title, placeholderKind: .album)
                .overlay { if isCurrent, let id = player.currentSong?.id { PlayingCover(id: id) } }

            VStack(alignment: .leading, spacing: 2) {
                Marquee(key: release.title, alignment: .leading) {
                    Text(release.title)
                        .font(Self.titleFont)
                        .foregroundStyle(isCurrent ? AnyShapeStyle(accentColor.playing) : AnyShapeStyle(.primary))
                }
                Marquee(key: details, alignment: .leading) {
                    Text(details)
                        .font(Self.detailFont)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Group {
                if isLoadingPreview {
                    ProgressView()
                } else if isHeld {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(accentColor)
                        .accessibilityLabel("In your library")
                } else if canSearchSoulseek {
                    getControl
                } else {
                    Image(systemName: "play.circle")
                        .font(.title3)
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: 32)
        }
        .contentShape(Rectangle())
        .onTapGesture { Task { await tap() } }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button { Task { await enqueue(next: false) } } label: { Image(systemName: "text.append") }
                .accessibilityLabel("Add to Queue").tint(.orange)
        }
        // Play Next on a full swipe; Hide only on a deliberate tap — there's no list to bring
        // it back from.
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button { Task { await enqueue(next: true) } } label: { Image(systemName: "text.insert") }
                .accessibilityLabel("Play Next").tint(.blue)
            #if !APPSTORE_BUILD
            if canSearchSoulseek && !isHeld && ReleaseFetcher.shared.fetch(for: release.id) == nil {
                Button { ReleaseFetcher.shared.get(release) } label: { Image(systemName: "arrow.down.circle") }
                    .accessibilityLabel("Get It").tint(accentColor)
            }
            #endif
            Button(role: .destructive) {
                withAnimation { RadarService.shared.hide(release) }
            } label: {
                Label("Hide", systemImage: "xmark")
            }
        }
        .contextMenu {
            Button { Task { await enqueue(next: true) } } label: {
                Label("Play Next", systemImage: "text.insert")
            }
            Button { Task { await enqueue(next: false) } } label: {
                Label("Add to Queue", systemImage: "text.append")
            }
            Divider()
            if isHeld {
                Button { Task { await tap() } } label: {
                    Label(heldSingle == nil ? "Open" : "Play", systemImage: "play.circle")
                }
            } else {
                Button { Task { await playPreviews() } } label: {
                    Label("Play Previews", systemImage: "play.circle")
                }
            }
            if let deezerURL {
                Button { openURL(deezerURL) } label: {
                    Label(String(localized: release.linkTitle), systemImage: "arrow.up.right")
                }
            }
            if canSearchSoulseek && !isHeld {
                #if !APPSTORE_BUILD
                Button { ReleaseFetcher.shared.get(release) } label: {
                    Label("Get It", systemImage: "arrow.down.circle")
                }
                #endif
                Button { showSoulseek = true } label: {
                    Label("Search by Hand", systemImage: "magnifyingglass")
                }
            }
            if let artistId = release.artist.libraryId {
                Button { player.pendingArtistId = artistId } label: {
                    Label("Go to Artist", systemImage: "person")
                }
            }
            Button(role: .destructive) {
                withAnimation { RadarService.shared.unfollow(release.artist) }
            } label: {
                Label("Stop Following \(release.artist.name)", systemImage: "person.crop.circle.badge.minus")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(release.title), \(release.typeLabel) by \(release.byline), \(dateLabel)")
        .accessibilityHint(isHeld ? (heldSingle == nil ? "Opens its songs" : "Plays it from your library")
                                  : isOneSong ? "Plays its preview" : "Opens its songs")
        .accessibilityAddTraits(.isButton)
        .sheet(isPresented: $showSoulseek) { soulseekSheet }
        .scrollEnter()
    }

    /// A single of one song has no page worth opening.
    private var isOneSong: Bool { RadarService.shared.trackLists[release.id]?.tracks.count == 1 }

    /// A single of one song the server has: its copy there.
    private var heldSingle: Song? {
        guard isHeld, release.type == "single",
              let songs = RadarService.shared.current?.inLibrary[release.id], songs.count == 1 else { return nil }
        return songs.first
    }

    /// Whether what's playing is one of this release's songs, its server copy or its preview.
    private var isCurrent: Bool {
        guard let current = player.currentSong else { return false }
        if current.isPreview { return RadarService.shared.release(of: current)?.id == release.id }
        return RadarService.shared.current?.inLibrary[release.id]?.contains { $0.id == current.id } == true
    }

    /// Opens the release — or, when it's a single of one song, plays it like a row of the
    /// radar's playlist, on into the next releases: from the server when it's there.
    private func tap() async {
        if let song = heldSingle {
            let queue = RadarService.shared.queue(playing: [song], of: release)
            player.playSong(song, fromQueue: queue, startIndex: queue.firstIndex { $0.id == song.id } ?? 0,
                            source: .mix(id: "radar", name: String(localized: "Radar")))
            return
        }
        if isHeld { return open() }
        let known = RadarService.shared.trackLists[release.id]
        guard known?.tracks.count == 1 || (known == nil && release.type == "single") else { return open() }
        await playPreviews(fromRow: true)
    }

    /// The release's tracks as Deezer previews, then on into the rest of the radar's.
    /// `fromRow`: a tap on the row, which opens the release after all if it has more songs.
    private func playPreviews(fromRow: Bool = false) async {
        guard !isLoadingPreview else { return }
        isLoadingPreview = true
        defer { isLoadingPreview = false }
        guard let tracks = await RadarService.shared.tracks(of: release) else {
            ToastManager.shared.show(String(localized: "Deezer couldn't be reached"), icon: "wifi.exclamationmark")
            return
        }
        if fromRow, tracks.count > 1 { return open() }
        let songs = tracks.compactMap { $0.previewSong(of: release) }
        guard let first = songs.first else {
            ToastManager.shared.show(String(localized: "No previews for this release"), icon: "speaker.slash")
            return
        }
        let queue = RadarService.shared.queue(playing: songs, of: release)
        let index = queue.firstIndex { $0.id == first.id } ?? 0
        player.playSong(first, fromQueue: queue, startIndex: index,
                        source: .mix(id: "radar", name: String(localized: "Radar")))
        if !fromRow { player.isShowingNowPlaying = true }
    }

    /// The release's songs for the queue: the server's copies when it has it whole, its
    /// previews otherwise.
    private func enqueue(next: Bool) async {
        var songs = isHeld ? RadarService.shared.current?.inLibrary[release.id] ?? [] : []
        if songs.isEmpty {
            guard let tracks = await RadarService.shared.tracks(of: release) else {
                ToastManager.shared.show(String(localized: "Deezer couldn't be reached"), icon: "wifi.exclamationmark")
                return
            }
            songs = tracks.compactMap { $0.previewSong(of: release) }
        }
        guard !songs.isEmpty else {
            ToastManager.shared.show(String(localized: "No previews for this release"), icon: "speaker.slash")
            return
        }
        // Play Next one by one would land them in reverse.
        if next { songs.reversed().forEach(player.playNext) } else { player.addToQueue(songs) }
    }

    /// Gets the release in one tap, then shows how far along it is.
    @ViewBuilder
    private var getControl: some View {
        #if !APPSTORE_BUILD
        let fetch = ReleaseFetcher.shared.fetch(for: release.id)
        switch fetch?.stage {
        case .searching?, .downloading?, .importing?:
            FetchRing(fetch: fetch!)
        case .ready?:
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(accentColor)
                .accessibilityLabel("In your library")
        default:
            Button { ReleaseFetcher.shared.get(release) } label: {
                Image(systemName: fetch?.stage == .failed ? "arrow.clockwise.circle" : "arrow.down.circle")
                    .font(.title3)
                    .foregroundStyle(fetch?.stage == .failed ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Get It")
        }
        #endif
    }

    /// "Zaoui · Album · Sep 25", and how many songs are still to get when the server has some
    /// — or that SoulSync is bringing it, when it's one it downloads by itself.
    private var details: String {
        var parts = [release.byline, release.typeLabel, dateLabel]
        if let lacking = RadarService.shared.current?.lacking?[release.id] {
            parts.append(String(localized: "\(lacking) to get"))
        } else if !isHeld && RadarService.shared.isComing(release) {
            parts.append(String(localized: "On its way"))
        }
        return parts.joined(separator: " · ")
    }

    private var dateLabel: String {
        release.releaseDate?.formatted(.dateTime.month(.abbreviated).day()) ?? release.released
    }

    @ViewBuilder
    private var soulseekSheet: some View {
        #if !APPSTORE_BUILD && os(iOS)
        NavigationStack {
            VStack(spacing: 0) {
                SheetTitle("Soulseek")
                    .padding(.horizontal, 20)
                SlskdSearchView(initialQuery: "\(release.artist.name) \(release.title)")
            }
            .auraSheet()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSoulseek = false } label: { Image(systemName: "xmark") }
                        .tint(.primary)
                }
            }
        }
        #elseif !APPSTORE_BUILD
        VStack(spacing: 0) {
            SlskdSearchView(initialQuery: "\(release.artist.name) \(release.title)")
            HStack {
                Spacer()
                Button("Done") { showSoulseek = false }.keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 620, height: 640)
        #endif
    }
}

#if !APPSTORE_BUILD
/// A fetch's progress as a small ring: the download's share, or a spinning arc while it
/// searches or waits for the server.
struct FetchRing: View {
    let fetch: ReleaseFetch
    /// One song's own share, when the ring is that song's rather than the whole fetch's.
    var share: Double? = nil
    @State private var spin = false

    var body: some View {
        let progress = share ?? fetch.progress
        let determinate = share != nil || (fetch.stage == .downloading && fetch.progress > 0)
        ZStack {
            Circle().stroke(Color.primary.opacity(0.15), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: determinate ? (share == 0 ? 0 : max(0.04, progress)) : 0.25)
                .stroke(Color.primary, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(determinate ? -90 : (spin ? 270 : -90)))
                .animation(determinate ? .easeInOut(duration: 0.3)
                           : .linear(duration: 1.2).repeatForever(autoreverses: false), value: spin)
                .animation(.easeInOut(duration: 0.3), value: progress)
            Image(systemName: share == 1 ? "checkmark" : fetch.stage == .importing ? "tray.and.arrow.down.fill" : "arrow.down")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
        }
        .frame(width: 22, height: 22)
        .onAppear { spin = true }
        .accessibilityLabel(fetch.headline)
    }
}
#endif
