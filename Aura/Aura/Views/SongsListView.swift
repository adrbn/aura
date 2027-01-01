import SwiftUI
import NaturalLanguage

enum SongFetchType: Hashable {
    case all
    case starred
    case random
    case recentSongs
    case frequentSongs
    /// Songs from the most recently added albums — the list behind Home's "Recently Added".
    case newestSongs
    case genre(String)
    /// The same lists without the server, from the songs on this iPhone.
    case offline(OfflineSongList)

    /// The online list an offline one stands in for: same page, same sorts.
    var kind: SongFetchType {
        guard case .offline(let list) = self else { return self }
        switch list {
        case .all, .imported: return .all
        case .favourites: return .starred
        case .random: return .random
        case .history: return .recentSongs
        case .frequent: return .frequentSongs
        case .genre(let name): return .genre(name)
        }
    }

    /// What the list opens in. Favourites: the last liked first, as on Home.
    var defaultOrder: SongSortOrder {
        switch kind {
        case .all, .genre: return .recentlyAdded
        default: return .none
        }
    }

    /// Where the chosen sort is kept: with or without the server, and for every genre.
    var sortKey: String {
        if case .genre = kind { return "genre" }
        return "\(kind)"
    }
}

enum SongSortOrder: String, CaseIterable {
    case none = "Default"
    case title = "Title"
    case artist = "Artist"
    case album = "Album"
    case year = "Year"
    case duration = "Duration"
    case recentlyAdded = "Recently Added"
    case bpm = "BPM"

    /// A playlist's rows in the order picked, each with its place in the playlist: a removal
    /// goes by that place, not by the row it shows on.
    static func rows(_ songs: [Song], by order: SongSortOrder, ascending: Bool) -> [(offset: Int, element: Song)] {
        guard order != .none || !ascending else { return Array(songs.enumerated()) }
        // A song can be in a playlist twice, so its places are handed out one at a time.
        var places = Dictionary(grouping: songs.indices) { songs[$0].id }
        return SongsListView.sorted(songs, order: order, ascending: ascending, streaming: false, starred: false)
            .map { (ascending ? places[$0.id]!.removeFirst() : places[$0.id]!.removeLast(), $0) }
    }
}

/// A cover page's sort, in its menu: the page has no room for the lists' row of chips.
struct SongSortMenu: View {
    let songs: [Song]
    @Binding var order: SongSortOrder
    @Binding var ascending: Bool

    var body: some View {
        Picker("Sort By", selection: $order) {
            // BPM only where the files carry it.
            ForEach(SongSortOrder.allCases.filter { $0 != .bpm || songs.contains { ($0.bpm ?? 0) > 0 } }, id: \.self) {
                Text(LocalizedStringKey($0.rawValue)).tag($0)
            }
        }
        Divider()
        Button { ascending.toggle() } label: {
            Label(ascending ? "Descending" : "Ascending", systemImage: ascending ? "arrow.down" : "arrow.up")
        }
    }
}

/// Per-fetch-type cache that survives navigation pushes.
/// Eliminates the loading-skeleton flicker when re-entering a Songs list.
@Observable
final class SongsCache {
    static let shared = SongsCache()

    private var storage: [String: [Song]] = [:]
    private var dates: [String: Date] = [:]

    /// Songs that don't auto-stale: full library and starred — rarely change in practice.
    /// Random songs are never cached (point of `.random` is freshness).
    private func ttl(for type: SongFetchType) -> TimeInterval {
        switch type {
        case .all: return 30 * 60        // 30 min
        case .starred: return 30 * 60
        case .recentSongs: return 10 * 60
        case .frequentSongs: return 10 * 60
        case .random, .offline: return 0           // never reuse
        case .newestSongs, .genre: return 10 * 60
        }
    }

    private func key(for type: SongFetchType) -> String {
        switch type {
        case .all: return "all"
        case .starred: return "starred"
        case .recentSongs: return "recent"
        case .frequentSongs: return "frequent"
        case .random: return "random"
        case .newestSongs: return "newest"
        case .genre(let name): return "genre-\(name)"
        case .offline(let list): return "offline-\(list)"
        }
    }

    func cached(for type: SongFetchType) -> [Song] {
        storage[key(for: type)] ?? []
    }

    func isFresh(for type: SongFetchType) -> Bool {
        let ttl = ttl(for: type)
        guard ttl > 0, let date = dates[key(for: type)] else { return false }
        return Date().timeIntervalSince(date) < ttl
    }

    func store(_ songs: [Song], for type: SongFetchType) {
        let k = key(for: type)
        storage[k] = songs
        dates[k] = Date()
    }

    func invalidateAll() {
        storage = [:]
        dates = [:]
    }

    func invalidate(_ type: SongFetchType) {
        let k = key(for: type)
        storage[k] = nil
        dates[k] = nil
    }
}

struct SongsListView: View {
    let title: Text
    let fetchType: SongFetchType
    private var kind: SongFetchType { fetchType.kind }
    private var isOffline: Bool { fetchType != kind }

    @Environment(ServerManager.self) private var serverManager
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// Bumped by each new arrangement of the list, so a row also redraws (and takes the
    /// new list for its tap) when the list changed under an unchanged song.
    @State private var generation = 0
    @State private var heroScroll = CoverHeroScroll()
    @State private var songs: [Song] = [] { didSet { resort() } }
    /// The sort, search and language the rows on screen were arranged for. A new one builds
    /// the list afresh: diffed instead, a re-sort of twenty thousand rows moved every one of
    /// them, and the list froze on each tap of a sort.
    @State private var listKey = ""
    /// `songs` filtered and sorted, kept rather than recomputed on every render: sorting a
    /// 20k-song library with localized compares on each body pass made scrolling stutter.
    @State private var sortedSongs: [Song] = []
    @State private var marks = RailMarks()
    @State private var railPosition = RailPosition()
    @State private var scroller = HostedRowsScroller()
    @State private var searchText = ""
    @State private var searchOpen = false
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var loadingProgress: String = ""
    /// Saved per list, so a sort picked on Favourites is still there when you come back.
    @AppStorage private var sortOrder: SongSortOrder
    @AppStorage private var sortAscending: Bool
    /// True while the full library is still paging in, so rows show in arrival order
    /// (no reshuffle on every page); the chosen sort applies once loading completes.
    @State private var isStreaming = false
    /// The language picked in the sort menu, nil for every song.
    @State private var language: String?
    /// The languages offered there, most sung first: only those with a handful of songs,
    /// so one stray guess doesn't become a filter of its own.
    @State private var languages: [String] = []
    @State private var resortTask: Task<Void, Never>?
    @State private var hasBPM = false
    @State private var rail = RailJumps()

    init(title: LocalizedStringKey, fetchType: SongFetchType) {
        self.init(Text(title), fetchType: fetchType)
    }

    init(_ title: Text, fetchType: SongFetchType) {
        self.title = title
        self.fetchType = fetchType

        // Prefill from cache so re-entering the screen doesn't flash the skeleton.
        let cached = SongsCache.shared.cached(for: fetchType)
        if !cached.isEmpty {
            _songs = State(initialValue: cached)
            _isLoading = State(initialValue: false)
        } else if let local = Self.local(fetchType), !local.isEmpty {
            // First visit of the session: what the phone holds of the library.
            _songs = State(initialValue: local)
            _isLoading = State(initialValue: false)
        }

        _sortOrder = AppStorage(wrappedValue: fetchType.defaultOrder, "songs_sort_\(fetchType.sortKey)")
        _sortAscending = AppStorage(wrappedValue: true, "songs_sort_ascending_\(fetchType.sortKey)")
    }

    /// The list from the library held on the phone, for the lists it can answer.
    private static func local(_ type: SongFetchType) -> [Song]? {
        switch type {
        // The songs imported onto this iPhone with the server's: the library is both.
        case .all: LibraryIndex.shared.songs.map { $0 + DownloadManager.shared.importedSongs }
        case .starred: LibraryIndex.shared.songs?.filter { $0.starred != nil }
        case .genre(let name): LibraryIndex.shared.songs(genre: name)
        case .offline(let list): OfflineLibrary.shared.songs(of: list)
        default: nil
        }
    }

    /// Filtering, sorting and the rail's letters, worked out off the main thread: over twenty
    /// thousand songs, done in place, they held the page frozen for seconds as it opened.
    private func resort() {
        let input = (songs: songs, query: searchText.trimmingCharacters(in: .whitespaces),
                     known: SongLanguages.shared.kept, language: language, order: sortOrder,
                     ascending: sortAscending, streaming: isStreaming, starred: kind == .starred)
        let key = "\(fetchType)|\(songs.count)|\(songs.first?.id ?? "")|\(songs.last?.id ?? "")|\(input.query)|"
            + "\(SongLanguages.shared.version)|\(language ?? "")|\(sortOrder)|\(sortAscending)|\(isStreaming)"
        let arrangement = "\(input.query)|\(language ?? "")|\(sortOrder)|\(sortAscending)"
        if let kept = Self.arranged[fetchType], kept.key == key {
            resortTask?.cancel()
            apply(kept.value)
            listKey = arrangement
            return
        }
        resortTask?.cancel()
        resortTask = Task {
            let result = await Task.detached(priority: .userInitiated) {
                Self.arrange(input.songs, query: input.query, known: input.known, language: input.language,
                             order: input.order, ascending: input.ascending,
                             streaming: input.streaming, starred: input.starred)
            }.value
            guard !Task.isCancelled else { return }
            if !input.streaming { Self.arranged[fetchType] = (key, result) }
            apply(result)
            listKey = arrangement
        }
    }

    /// The last arrangement of each list, for this run of the app: reopening Songs shows it
    /// straight away instead of sorting twenty thousand songs again.
    @MainActor private static var arranged: [SongFetchType: (key: String, value: Arranged)] = [:]

    private func apply(_ result: Arranged) {
        generation &+= 1
        languages = result.languages
        sortedSongs = result.sorted
        marks = result.marks
        hasBPM = result.hasBPM
    }

    private struct Arranged {
        var sorted: [Song] = []
        var languages: [String] = []
        var marks = RailMarks()
        var hasBPM = false
    }

    private nonisolated static func arrange(_ songs: [Song], query: String, known: SongLanguages.Kept,
                                            language: String?, order: SongSortOrder, ascending: Bool,
                                            streaming: Bool, starred: Bool) -> Arranged {
        var out = Arranged()
        out.languages = known.languages(of: songs)
        let spoken = language.map { code in songs.filter { known.codes[$0.id] == code } } ?? songs
        let base = query.isEmpty ? spoken : spoken.filter {
            $0.title.localizedStandardContains(query)
                || ($0.artist ?? "").localizedStandardContains(query)
                || ($0.album ?? "").localizedStandardContains(query)
        }
        out.sorted = sorted(base, order: order, ascending: ascending, streaming: streaming, starred: starred)
        out.hasBPM = out.sorted.contains { ($0.bpm ?? 0) > 0 }
        // The rail: only over a sort it can mark, of a whole, settled list.
        if !streaming, let marks = railMarks(out.sorted, order: order, starred: starred) { out.marks = RailMarks(marks) }
        return out
    }

    /// Whether the list runs by date: when each song was added, or liked.
    private nonisolated static func isDated(_ order: SongSortOrder, starred: Bool) -> Bool {
        order == .recentlyAdded || (order == .none && starred)
    }

    /// When the song was added, or liked.
    private nonisolated static func date(of song: Song, order: SongSortOrder) -> String? {
        order == .none ? song.starred : song.created
    }

    /// The mark each row files under, nil for an order with none (duration, BPM…).
    nonisolated static func railMarks(_ songs: [Song], order: SongSortOrder, starred: Bool) -> [String]? {
        switch order {
        // The same text the sort used, so each letter's rows are one run.
        case .title: return songs.map { AlphabetIndex.key(for: $0.sortKey) }
        case .artist: return songs.map { AlphabetIndex.key(for: $0.artist ?? "") }
        case .album: return songs.map { AlphabetIndex.key(for: $0.album ?? "") }
        // Years by decade: a mark per year would crowd the rail past reading.
        case .year: return songs.map(decade)
        case _ where isDated(order, starred: starred):
            return RailMarks.dates(songs.map { date(of: $0, order: order) })
        default: return nil
        }
    }

    private nonisolated static func decade(of song: Song) -> String {
        guard let year = song.year, year > 0 else { return "#" }
        return String(year / 10 * 10)
    }

    nonisolated static func sorted(_ songs: [Song], order sortOrder: SongSortOrder, ascending sortAscending: Bool,
                                           streaming isStreaming: Bool, starred: Bool) -> [Song] {
        // While the full library is still streaming in, keep arrival (server) order so the
        // visible rows stay put; the chosen sort is applied once loading completes.
        if isStreaming { return songs }
        let sorted: [Song]
        switch sortOrder {
        case .none:
            // Favourites' own order is when each was liked, newest first.
            sorted = starred ? songs.sorted { ($0.starred ?? "") > ($1.starred ?? "") } : songs
        case .recentlyAdded:
            // Newest first when ascending, the way this list has always opened.
            sorted = songs.sorted { ($0.created ?? "") > ($1.created ?? "") }
        case .title:
            sorted = Self.byText(songs) { $0.sortKey }
        case .artist:
            sorted = Self.byText(songs) { $0.artist ?? "" }
        case .album:
            sorted = Self.byText(songs) { $0.album ?? "" }
        case .year:
            sorted = songs.sorted { ($0.year ?? 0) < ($1.year ?? 0) }
        case .duration:
            sorted = songs.sorted { ($0.duration ?? 0) < ($1.duration ?? 0) }
        case .bpm:
            // Untagged songs (no BPM, or 0) go to the end either way round.
            let tagged = songs.filter { ($0.bpm ?? 0) > 0 }.sorted { $0.bpm! < $1.bpm! }
            return (sortAscending ? tagged : tagged.reversed()) + songs.filter { ($0.bpm ?? 0) == 0 }
        }
        return sortAscending ? sorted : sorted.reversed()
    }

    /// Sorted on keys folded once per song: a localized compare on each of the ~300 000
    /// comparisons of a twenty-thousand-song library held the list for a second.
    private nonisolated static func byText(_ songs: [Song], _ text: (Song) -> String) -> [Song] {
        // Letters first, then everything the rail files under "#" (digits, symbols, other
        // scripts) in one run at the end, as the Music app does: sorted on the folded text
        // alone, Cyrillic landed after Z inside Z's section and the rail had no "#" for it.
        songs.map { song -> (other: Bool, key: String, song: Song) in
            let value = text(song)
            return (AlphabetIndex.key(for: value) == "#",
                    value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil), song)
        }
        .sorted { $0.other != $1.other ? !$0.other : $0.key < $1.key }
        .map(\.song)
    }

    private var playbackSource: PlaybackSource {
        switch kind {
        case .starred: .favorites
        case .genre(let name): .genre(name: name)
        default: .songs
        }
    }

    // MARK: - Alphabet fast-scroll

    /// The page's head, where the rail's first letter goes back to.
    private static let topId = "songs-top"

    private func songRow(_ index: Int) -> some View {
        let song = sortedSongs[index]
        return SongsListRow(song: song, generation: generation, showsHeart: kind != .starred) {
            player.playSong(song, fromQueue: sortedSongs, startIndex: index, source: playbackSource)
        }
        // Room for the letter rail, so durations don't run under it.
        .padding(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding,
                            leading: 16,
                            bottom: AppSettings.shared.listDensity.verticalPadding,
                            trailing: marks.titles.isEmpty ? 16 : [.title, .artist, .album].contains(sortOrder) ? 34 : 42))
        .withoutScrollEnter()
    }

    /// What a row drawn by UIKit needs from the page's environment, which it doesn't inherit.
    private func hosted(_ view: some View) -> some View {
        view.environment(player).environment(serverManager).environment(\.appAccentColor, accentColor)
    }

    /// Not under Favourites' cover: the pull stretched the cover, and a refresh there held it
    /// down for seconds behind a spinner hidden by the island.
    private func pullRefresh() async {
        SongsCache.shared.invalidate(fetchType)
        await refreshTabContent { await loadSongs() }
    }

    private var rowsList: some View {
        var refresh: (@MainActor () async -> Void)?
        if !favouritesHero, !isOffline {
            let page = self
            refresh = { await page.pullRefresh() }
        }
        return HostedRows(count: sortedSongs.count, version: listKey.hashValue, scroller: scroller,
                   header: { hosted(listTop) }, row: { hosted(songRow($0)) }, footer: { hosted(listFoot) },
                   onShow: rowShown, onHide: { railPosition.disappeared($0) },
                   onRefresh: refresh, edgeToEdge: favouritesHero,
                   // A cover page gets no safe area of its own: the tab bar's room is added.
                   footRoom: ListEndSpacer.room() + (favouritesHero ? BottomChrome.shared.tabBottomInset ?? TabChrome.windowSafeBottom : 0),
                   onScroll: favouritesHero ? { [heroScroll] y in
                       let stretch = max(0, -y)
                       let shows = y > CoverHeroKit.nameTop(wide: horizontalSizeClass == .regular, ratio: Self.favouritesRatio) - TabChrome.windowSafeTop - 50
                       if heroScroll.stretch != stretch { heroScroll.stretch = stretch }
                       if heroScroll.showsTitle != shows { heroScroll.showsTitle = shows }
                   } : nil)
        .ignoresSafeArea(.container, edges: [.top, .bottom])
        // Favourites is a cover page: on its flat grey, the bar's band doesn't show.
        .background { if !favouritesHero { Color.clear.tabRootCanvas() } }
        .overlay(alignment: .trailing) { railOverlay }
    }

    @ViewBuilder private var railOverlay: some View {
        if !indexTitles.isEmpty {
            AlphabetIndexBar(titles: indexTitles, tint: accentColor,
                             starts: marks.starts, position: railPosition, hiddenRows: 2,
                             total: sortedSongs.count,
                             onScrub: { row in jump(toRow: row) },
                             scrubLabel: scrubLabel) { _ in }
            .padding(.top, 8)
            // Clear the floating mini-player so the last letters stay grabbable.
            .padding(.bottom, 64 + BottomChrome.shared.cardInset)
        }
    }

    /// The exact year, or month and year, the finger has got to.
    private var scrubLabel: ((Int) -> String)? {
        let dated = Self.isDated(sortOrder, starred: kind == .starred)
        guard dated || sortOrder == .year else { return nil }
        return { row in
            guard sortedSongs.indices.contains(row) else { return "#" }
            let song = sortedSongs[row]
            return dated ? RailMarks.label(String((Self.date(of: song, order: sortOrder) ?? "#").prefix(7)), withYear: true)
                         : song.year.map { String($0) } ?? "#"
        }
    }

    private func rowShown(_ index: Int) {
        railPosition.appeared(index)
        // The covers of the next rows load before they scroll in.
        if index % 10 == 0 {
            let ahead = sortedSongs.dropFirst(index + 1).prefix(20).compactMap(\.displayCoverArt)
            ArtworkCache.shared.prefetch(coverArtIds: ahead, pointSize: 50)
        }
    }

    /// In the list's own order, so a descending list's rail runs Z to A as well.
    private var indexTitles: [String] { marks.titles }

    private func jump(toRow row: Int) {
        // At most one jump per 60 ms, always to the latest letter: a finger running down the
        // rail asked for a jump on every letter, each laying out a new screen of rows.
        rail.pending = row
        guard rail.task == nil else { return }
        rail.task = Task { [rail] in
            while let next = rail.pending {
                rail.pending = nil
                // The very top of the rail is the page's head, title and buttons included.
                if next == 0 { scroller.scrollToTop() } else { scroller.scroll(toRow: next) }
                try? await Task.sleep(for: .milliseconds(90))
            }
            rail.task = nil
        }
    }

    private var favouritesHero: Bool { kind == .starred }

    private var favouritesName: String { String(localized: "Favorite Songs") }

    private static let favouritesRatio = CoverHeroKit.drawingRatio

    private var favouritesCover: some View {
        CoverHero(page: Color.themeBg, scroll: heroScroll, ratio: Self.favouritesRatio) { side in
            // Mockup C: the accent lit at the top, deepening down to the page, never to black:
            // the neutral grey read as a hole.
            HeroSymbol(symbol: "heart.fill", colour: accentColor, side: side)
        } titles: {
            CoverHeroKit.name(favouritesName)
            Text("\(songs.count) songs")
                .font(.subheadline).foregroundStyle(.white.opacity(0.75))
        } buttons: {
            HStack(spacing: 16) {
                CoverHeroKit.circle("shuffle") {
                    guard !sortedSongs.isEmpty else { return }
                    player.playShuffled(sortedSongs, source: .favorites)
                }
                CoverHeroKit.play(page: Color.themeBg) {
                    guard !sortedSongs.isEmpty else { return }
                    player.playSong(sortedSongs[0], fromQueue: sortedSongs, startIndex: 0, source: .favorites)
                }
                // Add to queue on the right, as the mix and offline album pages have it.
                CoverHeroKit.circle("text.append") { player.addToQueue(sortedSongs) }
            }
        }
    }

    var body: some View {
        if favouritesHero {
            content
                .modifier(AlbumPageChrome(title: favouritesName,
                                          page: Color.themeBg, scroll: heroScroll, ratio: Self.favouritesRatio))
                .navigationBarTitleDisplayMode(.inline)
                // White bar buttons: in the accent they vanished into the accent cover.
                .tint(.white)
        } else {
            content.listPageBar(title)
        }
    }

    /// The 2.0 head of a song list: its name, how many, Shuffle and Play, then the sorts.
    private var listHeader: some View {
        ListPageHeader(title,
                       count: isStreaming || sortedSongs.isEmpty ? nil : String(localized: "\(sortedSongs.count) songs")) {
            CoverHeroKit.circle("shuffle", tint: .primary) {
                guard !sortedSongs.isEmpty else { return }
                player.playShuffled(sortedSongs, source: playbackSource)
            }
            CoverHeroKit.play(page: Color.themeBg) {
                guard !sortedSongs.isEmpty else { return }
                player.playSong(sortedSongs[0], fromQueue: sortedSongs, startIndex: 0, source: playbackSource)
            }
        } chips: {
            ForEach(orders, id: \.self) { order in
                ListChip(label: Text(label(for: order)), selected: sortOrder == order, ascending: sortAscending) {
                    if sortOrder == order { sortAscending.toggle() } else { sortOrder = order }
                }
            }
        }
    }

    /// The page's head in the Songs list: the chips, or Favourites' cover and buttons.
    private var listTop: some View {
        VStack(spacing: 0) {
            // Shuffle leads the content rather than hiding in the sort menu: on a
            // 20k-row library it's the most likely reason to open this screen at
            // all. It scrolls away, and the toolbar twin covers the scrolled-deep
            // case. Favourites already has its own Play/Shuffle pair below.
            if kind != .starred {
                listHeader.listHeaderRow().id(Self.topId)
            }

            // Favourites open like the redesign's other lists: a cover edge to edge,
            // the name and the round buttons under it.
            if favouritesHero {
                favouritesCover
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
        }
    }

    /// Under the last song: the empty search. The mini player's room is the list's `footRoom`.
    private var listFoot: some View {
        VStack(spacing: 0) {
            if sortedSongs.isEmpty, !searchText.isEmpty {
                ContentUnavailableView.search(text: searchText)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            // An empty cell would take the system's default height.
            Color.clear.frame(height: 1)
        }
    }

    private var content: some View {
        Group {
            if sortedSongs.isEmpty && searchText.isEmpty && language == nil && (isLoading || !songs.isEmpty) {
                List {
                    // The page's own head and what it is doing, so the wait reads as a wait.
                    if kind != .starred { listHeader.listHeaderRow() }
                }
                .overlay {
                    // Centred on the page: the placeholder rows sat still while the sort ran
                    // and read as a frozen screen.
                    VStack(spacing: 12) {
                        ProgressView().controlSize(.large)
                        Text(loadingProgress.isEmpty
                             ? (songs.isEmpty ? String(localized: "Loading songs")
                                              : String(localized: "Sorting \(songs.count) songs"))
                             : loadingProgress)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
            } else if songs.isEmpty, let loadError {
                ContentUnavailableView {
                    Label(loadError, systemImage: serverManager.hasNetwork ? "exclamationmark.icloud" : "wifi.slash")
                } description: {
                    Text("Check your connection or server, then try again.")
                } actions: {
                    Button("Retry") {
                        isLoading = true
                        self.loadError = nil
                        Task { await loadSongs() }
                    }
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(Color.appAccent.onFill)
                }
            } else if songs.isEmpty, isOffline {
                ContentUnavailableView(kind == .starred ? "No Favorite Songs Here" : "No Songs Here",
                    systemImage: "music.note",
                    description: Text("Download songs while you're online, and they'll be here."))
            } else if songs.isEmpty {
                ContentUnavailableView("No Songs",
                    systemImage: "music.note",
                    description: Text("No songs found"))
            } else {
                rowsList
            }
        }
        .toolbar {
            if hasSearch {
                ToolbarItem(placement: .topBarTrailing) {
                    BarSearchField(text: $searchText, open: $searchOpen, prompt: "Search these songs")
                    .coverDisc(favouritesHero && !searchOpen)
                }
                .coverGlass(favouritesHero && !searchOpen)
            }
            // The other lists show their sorts as chips in the page; Favourites' cover
            // page keeps them here, and Language stays in the menu everywhere.
            if !searchOpen && kind != .starred && (!languages.isEmpty || language != nil) {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if kind == .starred {
                    Picker("Sort By", selection: $sortOrder) {
                        // BPM only where the files carry it.
                        ForEach(orders,
                                id: \.self) { order in
                            Text(label(for: order)).tag(order)
                        }
                    }
                    Divider()
                    Button {
                        sortAscending.toggle()
                    } label: {
                        Label(sortAscending ? "Descending" : "Ascending",
                              systemImage: sortAscending ? "arrow.down" : "arrow.up")
                    }
                    }
                    if !languages.isEmpty || language != nil {
                        if kind == .starred { Divider() }
                        Picker("Language", selection: $language) {
                            Text("All Languages").tag(String?.none)
                            ForEach(languages, id: \.self) { code in
                                Text(Locale.current.localizedString(forLanguageCode: code)?.localizedCapitalized ?? code)
                                    .tag(Optional(code))
                            }
                        }
                    }
                } label: {
                    Image(systemName: kind == .starred ? "arrow.up.arrow.down" : "globe")
                }
                .tint(.primary)
            }
            }
            if kind == .starred {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        // Sort and language here too: three buttons up top crowded the bar.
                        Menu {
                            Picker("Sort By", selection: $sortOrder) {
                                ForEach(orders,
                                        id: \.self) { order in
                                    Text(label(for: order)).tag(order)
                                }
                            }
                            Divider()
                            Button {
                                sortAscending.toggle()
                            } label: {
                                Label(sortAscending ? "Descending" : "Ascending",
                                      systemImage: sortAscending ? "arrow.down" : "arrow.up")
                            }
                        } label: {
                            Label("Sort By", systemImage: "arrow.up.arrow.down")
                        }
                        if !languages.isEmpty || language != nil {
                            Picker(selection: $language) {
                                Text("All Languages").tag(String?.none)
                                ForEach(languages, id: \.self) { code in
                                    Text(Locale.current.localizedString(forLanguageCode: code)?.localizedCapitalized ?? code)
                                        .tag(Optional(code))
                                }
                            } label: {
                                Label("Language", systemImage: "globe")
                            }
                            .pickerStyle(.menu)
                        }
                        if !isOffline {
                            Divider()
                            favoritesDownloadButton
                            Toggle(isOn: Binding(
                                get: { DownloadManager.shared.keptPlaylistIds.contains(DownloadManager.favoritesId) },
                                set: { DownloadManager.shared.setKeepDownloaded(DownloadManager.favoritesId, $0) }
                            )) {
                                Label("Keep Downloaded", systemImage: "arrow.down.circle.dotted")
                            }
                        }
                    } label: {
                        // While Favorite Songs download, the button itself shows how far along.
                        if DownloadManager.shared.isGroupDownloading(DownloadManager.favoritesId) {
                            CircularProgressView(progress: DownloadManager.shared.groupProgress(for: DownloadManager.favoritesId))
                                .frame(width: 20, height: 20)
                        } else {
                            Image(systemName: "ellipsis")
                                .rotationEffect(.degrees(90))
                        }
                    }
                    .tint(.primary)
                    .coverDisc(favouritesHero)
                }
                .coverGlass(favouritesHero)
            }
        }
        .task {
            if sortOrder == .none, !hasOwnOrder { sortOrder = .recentlyAdded }
            await loadSongs()
        }
        .onReceive(NotificationCenter.default.publisher(for: .unstarred)) { note in
            guard kind == .starred, let id = note.object as? String else { return }
            withAnimation(.easeOut(duration: 0.3)) { songs.removeAll { $0.id == id } }
        }
        // A song downloaded or removed while the page is open.
        .onChange(of: DownloadManager.shared.downloadedSongs.count) {
            if isOffline { Task { await loadSongs() } }
        }
        .onAppear { resort() }
        .onChange(of: sortOrder) { _, _ in
            resort()
        }
        .onChange(of: sortAscending) { _, _ in resort() }
        .onChange(of: isStreaming) { _, _ in
            resort()
            if !isStreaming { SongLanguages.shared.detect(songs) }
        }
        // Languages are told once the list is whole, not on every page of a streaming library.
        .task(id: songs.count) { if !isStreaming { SongLanguages.shared.detect(songs) } }
        .onChange(of: SongLanguages.shared.version) { _, _ in
            // Only the menu, unless the list is filtered by it: a new sort redraws every row.
            if language == nil { languages = SongLanguages.shared.kept.languages(of: songs) } else { resort() }
        }
        .onChange(of: language) { _, _ in
            resort()
        }
        .onChange(of: searchText) { _, _ in
            resort()
        }
    }

    /// Favorites' Download entry, in the same three states as a playlist's.
    @ViewBuilder private var favoritesDownloadButton: some View {
        let downloads = DownloadManager.shared
        if downloads.isGroupDownloading(DownloadManager.favoritesId) {
            Button(role: .destructive) { downloads.cancelGroupDownload(DownloadManager.favoritesId) } label: {
                Label("Cancel Download", systemImage: "xmark.circle")
            }
        } else if !songs.isEmpty, downloads.allDownloaded(songs.map(\.id)) {
            Button {} label: { Label("Downloaded", systemImage: "checkmark.circle.fill") }
                .disabled(true)
        } else {
            Button {
                Task { await downloads.downloadAlbum(songs, groupId: DownloadManager.favoritesId, name: String(localized: "Favorite Songs")) }
            } label: {
                Label("Download", systemImage: "arrow.down.circle")
            }
        }
    }

    /// "Default" said nothing about what order it was; each list names its own.
    private func label(for order: SongSortOrder) -> LocalizedStringKey {
        guard order == .none else { return LocalizedStringKey(order.rawValue) }
        switch kind {
        case .all, .genre: return isOffline ? "Recently Downloaded" : "Server Order"
        case .starred: return "Date Liked"
        case .recentSongs: return "Last Played"
        case .frequentSongs: return "Most Played"
        case .random: return "Shuffled"
        case .newestSongs: return "Newest Albums First"
        case .offline: return "Default"
        }
    }

    /// The sorts offered, the list's own first, so the one it opens in is on screen. BPM only
    /// where the files carry it. Songs drops the server's order: it follows nothing you can
    /// see. Offline it is the downloads', newest first.
    private var orders: [SongSortOrder] {
        [fetchType.defaultOrder] + SongSortOrder.allCases.filter {
            $0 != fetchType.defaultOrder && ($0 != .bpm || hasBPM) && ($0 != .none || hasOwnOrder)
        }
    }

    /// Whether the list as it comes follows an order worth a chip of its own.
    private var hasOwnOrder: Bool {
        switch kind {
        case .all, .genre: isOffline
        default: true
        }
    }

    /// The long lists only: on a hundred most played the field sat over the title.
    private var hasSearch: Bool {
        switch kind {
        case .all, .starred, .genre: true
        default: isOffline && songs.count >= FindInSongs.minimum
        }
    }

    /// The songs of a list of albums, in the list's order. The albums are asked for together:
    /// one after the other, the page stayed empty for as many round trips as there are albums.
    private func albumSongs(type: String, size: Int, server: ServerConfig) async throws -> [Song] {
        let albums = try await SubsonicClient.shared.getAlbumList2(server: server, type: type, size: size)
        return try await withThrowingTaskGroup(of: (Int, [Song]).self) { group in
            for (index, album) in albums.enumerated() {
                group.addTask {
                    (index, try await SubsonicClient.shared.getAlbum(server: server, id: album.id).song ?? [])
                }
            }
            var found: [Int: [Song]] = [:]
            for try await (index, songs) in group { found[index] = songs }
            return albums.indices.flatMap { found[$0] ?? [] }
        }
    }

    /// Songs of the albums the server lists as recent or frequent, narrowed to the songs
    /// themselves: the server has no list of songs by plays, but each song carries its play
    /// count and last play. Falls back to the albums' songs when the server sends neither.
    private func songsOfAlbums(type: String, server: ServerConfig) async throws -> [Song] {
        let all = try await albumSongs(type: type, size: 20, server: server)
        let narrowed: [Song]
        if type == "frequent" {
            narrowed = Song.mostPlayedSpread(all)
        } else {
            narrowed = all.filter { $0.played != nil }.sorted { ($0.played ?? "") > ($1.played ?? "") }
        }
        return narrowed.isEmpty ? all : Array(narrowed.prefix(100))
    }

    private func loadSongs() async {
        if isOffline {
            OfflineLibrary.shared.refresh()
            songs = Self.local(fetchType) ?? []
            isLoading = false
            return
        }
        guard let server = serverManager.currentServer else { return }

        // Cache hit → done. We already prefilled from cache in init, but this also
        // covers the case where another screen populated the cache after init ran.
        if SongsCache.shared.isFresh(for: fetchType) {
            let cached = SongsCache.shared.cached(for: fetchType)
            if !cached.isEmpty {
                await MainActor.run {
                    songs = cached
                    isLoading = false
                }
                return
            }
        }

        // The library saved on the phone is still being read after a launch: a few seconds,
        // far quicker than paging twenty thousand songs from the server, and sorted.
        if fetchType == .all, Self.local(.all) == nil, LibraryIndex.shared.hasSaved {
            LibraryIndex.shared.refreshIfNeeded()
            for _ in 0..<300 where !LibraryIndex.shared.isReady {
                try? await Task.sleep(for: .milliseconds(100))
            }
        }

        // The whole library is on the phone: no paging through it again.
        if fetchType == .all, let local = Self.local(.all), !local.isEmpty {
            SongsCache.shared.store(local, for: .all)
            if songs.count != local.count { songs = local }
            isLoading = false
            return
        }

        // A genre too, once the library is.
        if case .genre = fetchType, let local = Self.local(fetchType), !local.isEmpty {
            if songs.count != local.count { songs = local }
            isLoading = false
            return
        }

        do {
            switch fetchType {
            case .offline: break
            case .genre(let name):
                var all: [Song] = []
                while true {
                    let page = try await SubsonicClient.shared.getSongsByGenre(server: server, genre: name,
                                                                               count: 500, offset: all.count)
                    all += page
                    if page.count < 500 { break }
                }
                SongsCache.shared.store(all, for: fetchType)
                songs = all
                isLoading = false
            case .all:
                AppLogger.shared.log("📚 Loading all songs via search3...")
                await MainActor.run { isStreaming = true }
                var allSongs: [Song] = []
                var offset = 0
                let pageSize = 500
                while true {
                    let result = try await SubsonicClient.shared.search3(
                        server: server, query: "", artistCount: 0, albumCount: 0,
                        songCount: pageSize, songOffset: offset
                    )
                    let batch = result.song ?? []
                    allSongs.append(contentsOf: batch)
                    // Progressive cache: if user navigates away mid-fetch, the next visit
                    // still has all songs loaded so far — no re-streaming from zero.
                    SongsCache.shared.store(allSongs, for: .all)
                    let snapshot = allSongs
                    await MainActor.run {
                        // Show songs as they arrive (in `isStreaming` arrival order) instead
                        // of waiting for all ~23k — the first page appears in well under a second.
                        songs = snapshot
                        isLoading = false
                        loadingProgress = ""
                    }
                    if batch.count < pageSize { break }
                    offset += batch.count
                }
                AppLogger.shared.log("📚 Loaded \(allSongs.count) songs total")
                // Done — drop streaming mode so the chosen sort takes effect (one re-sort).
                await MainActor.run {
                    isStreaming = false
                    loadingProgress = ""
                }

            case .starred:
                let starred = try await SubsonicClient.shared.getStarred2(server: server)
                let result = starred.song ?? []
                SongsCache.shared.store(result, for: .starred)
                await MainActor.run {
                    songs = result
                    isLoading = false
                }

            case .random:
                let result = try await SubsonicClient.shared.getRandomSongs(server: server, size: 50)
                await MainActor.run {
                    songs = result
                    isLoading = false
                }

            case .recentSongs:
                let allSongs = try await songsOfAlbums(type: "recent", server: server)
                SongsCache.shared.store(allSongs, for: .recentSongs)
                await MainActor.run {
                    songs = allSongs
                    isLoading = false
                }

            case .newestSongs:
                // Subsonic has no "recently added songs" endpoint, so expand the newest
                // albums into their tracks — the same shape as .recentSongs, just a
                // different album list and a wider window, since a song list wants depth.
                let allSongs = try await albumSongs(type: "newest", size: 25, server: server)
                SongsCache.shared.store(allSongs, for: .newestSongs)
                await MainActor.run {
                    songs = allSongs
                    isLoading = false
                }

            case .frequentSongs:
                let allSongs = try await songsOfAlbums(type: "frequent", server: server)
                SongsCache.shared.store(allSongs, for: .frequentSongs)
                await MainActor.run {
                    songs = allSongs
                    isLoading = false
                }
            }
        } catch {
            AppLogger.shared.log("❌ Songs load error: \(error.localizedDescription)")
            await MainActor.run {
                isLoading = false
                // Only surface an error state when there's nothing to show — with
                // cached songs on screen, a failed refresh shouldn't interrupt.
                if songs.isEmpty {
                    loadError = serverManager.hasNetwork ? String(localized: "Server Unreachable") : String(localized: "No Internet Connection")
                }
            }
        }
    }
}

/// The language each song is sung in, worked out on the phone since files carry no language
/// tag, and kept on disk by song id: telling a whole library apart takes seconds. "" stands
/// for a song that couldn't be told, so it isn't tried again on every visit.
@Observable
final class SongLanguages {
    static let shared = SongLanguages()

    /// What is kept from one run to the next.
    struct Kept: Codable, Equatable, Sendable {
        /// Each song's language, or "" when nothing tells it yet.
        var codes: [String: String] = [:]
        /// The songs whose own words told it, with who sings them: the rest is a guess.
        var sung: [String: String] = [:]
        /// The songs whose words the server was asked for.
        var asked: Set<String> = []
        /// Whether the lyrics already kept on this device were read.
        var hasReadKept = false

        mutating func hear(_ song: Song, words: String) {
            guard sung[song.id] == nil, let code = SongLanguage.sung(words) else { return }
            codes[song.id] = code
            sung[song.id] = Self.singer(of: song)
        }

        /// Songs without words take the language their artist sings in, when nearly all of the
        /// artist's known songs agree, or else the one their title is written in. On a library
        /// of 23,000 songs the first is right 96 times in 100, the second 95.
        mutating func guess(_ songs: some Sequence<Song>) {
            var voices: [String: [String: Int]] = [:]
            for (id, singer) in sung where !singer.isEmpty { voices[singer, default: [:]][codes[id] ?? "", default: 0] += 1 }
            var singers: [String?: String] = [:]
            for song in songs where sung[song.id] == nil {
                let singer = singers[song.artist] ?? Self.singer(of: song)
                singers[song.artist] = singer
                if !SongLanguage.hasOwnScript(song.title), let heard = voices[singer],
                   let most = heard.max(by: { $0.value < $1.value }), most.value * 5 >= heard.values.reduce(0, +) * 4 {
                    codes[song.id] = most.key
                } else if codes[song.id] == nil {
                    codes[song.id] = SongLanguage.titled(song.title, album: song.album) ?? ""
                }
            }
        }

        private static func singer(of song: Song) -> String { SongQuery.fold(SongQuery.primaryArtist(song.artist ?? "")) }

        /// The languages worth a line in the menu, the most sung first: one song is enough when
        /// its words told it, a guess has to come back.
        func languages(of songs: [Song]) -> [String] {
            var counts: [String: Int] = [:]
            var sure: Set<String> = []
            for song in songs {
                guard let code = codes[song.id], !code.isEmpty else { continue }
                counts[code, default: 0] += 1
                if sung[song.id] != nil { sure.insert(code) }
            }
            return counts.filter { $0.value >= 5 || sure.contains($0.key) }
                .sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
        }
    }

    private(set) var kept: Kept
    /// Goes up when a language is found: the songs that have one may be as many as before.
    private(set) var version = 0
    private var isRunning = false
    /// A list asked for while another one was being worked out.
    private var waiting: [Song] = []
    private let file: URL
    /// Written up to 2.0: the languages alone.
    private let oldFile: URL

    init(folder: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]) {
        file = folder.appendingPathComponent("SongLanguages2.json")
        oldFile = folder.appendingPathComponent("SongLanguages.json")
        kept = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) } ?? Kept()
        if let old = (try? Data(contentsOf: oldFile)).flatMap({ try? JSONDecoder().decode([String: String].self, from: $0) }) {
            kept.codes.merge(old) { new, _ in new }
        }
    }

    /// "Czech", for a song's info.
    func name(for song: Song) -> String? {
        guard let code = kept.codes[song.id], !code.isEmpty else { return nil }
        return Locale.current.localizedString(forLanguageCode: code)?.localizedCapitalized ?? code
    }

    /// Lyrics just shown for a song.
    @MainActor func learn(_ song: Song, words: String) {
        let before = kept.sung.count
        kept.hear(song, words: words)
        if kept.sung.count != before { publish(kept) }
    }

    @MainActor private func publish(_ found: Kept) {
        var found = found
        // Heard while the others were being worked out.
        for (id, singer) in kept.sung where found.sung[id] == nil {
            found.sung[id] = singer
            found.codes[id] = kept.codes[id]
        }
        found.codes.merge(kept.codes) { new, _ in new }
        found.asked.formUnion(kept.asked)
        found.hasReadKept = found.hasReadKept || kept.hasReadKept
        kept = found
        version += 1
        Task.detached(priority: .utility) { [found, file, oldFile] in
            guard let data = try? JSONEncoder().encode(found), (try? data.write(to: file, options: .atomic)) != nil else { return }
            try? FileManager.default.removeItem(at: oldFile)
        }
    }

    /// Works out in the background the songs whose words haven't told their language: from the
    /// lyrics kept here first, then from the ones in the server's files, read a hundred songs at
    /// a time and never over mobile data. One song, for its info, never waits for a whole list.
    @MainActor func detect(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        let isList = songs.count > 1
        if isList {
            guard !isRunning else {
                if songs.count > waiting.count { waiting = songs }
                return
            }
            isRunning = true
        }
        let before = kept
        let downloaded = Set(DownloadManager.shared.downloadedSongs.map(\.id))
        let server = ServerManager.shared.currentServer
        Task.detached(priority: .utility) {
            var kept = before
            if !kept.hasReadKept {
                for (song, words) in LyricsIndex.keptWords() { kept.hear(song, words: words) }
                kept.hasReadKept = true
            }
            for song in songs where kept.sung[song.id] == nil && downloaded.contains(song.id) {
                if let words = DownloadManager.shared.localLyrics(for: song.id) { kept.hear(song, words: words) }
            }
            // Half a minute for a large library: shown as it goes here too.
            var shown = before
            for start in stride(from: 0, to: songs.count, by: 2000) {
                kept.guess(songs[start..<min(start + 2000, songs.count)])
                guard kept != shown else { continue }
                await self.publish(kept)
                shown = kept
            }
            let unread = songs.filter { kept.sung[$0.id] == nil && !kept.asked.contains($0.id) }
            var token: String?
            if let server, !unread.isEmpty, !ServerManager.shared.isExpensiveNetwork { token = await PlaylistCovers.token(server: server) }
            for start in stride(from: 0, to: unread.count, by: 100) {
                let batch = unread[start..<min(start + 100, unread.count)]
                guard let server, let token, !ServerManager.shared.isExpensiveNetwork,
                      let words = await SubsonicClient.shared.words(of: batch.map(\.id), server: server, token: token) else { break }
                for song in batch {
                    kept.asked.insert(song.id)
                    if let words = words[song.id] { kept.hear(song, words: words) }
                }
                // Shown as it goes, a couple of thousand songs at a time.
                if (start / 100) % 20 == 19 || start + 100 >= unread.count {
                    kept.guess(songs)
                    await self.publish(kept)
                }
            }
            guard isList else { return }
            await MainActor.run {
                self.isRunning = false
                let next = self.waiting
                self.waiting = []
                self.detect(next)
            }
        }
    }
}

// MARK: - Song language

/// A bare language code ("fr", "ja"), or nil when it can't be told.
enum SongLanguage {
    /// From a song's words, timestamps and all. The first thousand letters say as much as the
    /// whole; under nine chances in ten it is mostly ad-libs taken for a rare language.
    static func sung(_ lyrics: String) -> String? {
        let words = lyrics.replacingOccurrences(of: #"\[[^\]]*\]|<[^>]*>"#, with: " ", options: .regularExpression).prefix(1000)
        return words.filter(\.isLetter).count >= 40 ? guess(String(words), above: 0.9) : nil
    }

    /// From its title and album, where a script of its own (Cyrillic, kana, hangul…) is a sure
    /// sign, but a few Latin words are not: "Hotel California" reads as Indonesian.
    static func titled(_ title: String, album: String?) -> String? {
        // "(feat. …)", "[Live]" and "(Remix)" are English whatever the song; the album only
        // adds words when it isn't the title again, since repeats inflate the confidence.
        let parts = [title, album ?? ""].map {
            $0.replacingOccurrences(of: #"\([^)]*\)|\[[^\]]*\]"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }
        let name = parts[0].caseInsensitiveCompare(parts[1]) == .orderedSame ? parts[0] : parts.joined(separator: " ")
        // A mixed title like "夜に駆ける THE BOOK" is judged on its own script alone, or the
        // English words win.
        let own = String(String.UnicodeScalarView(name.unicodeScalars.filter { $0.properties.isWhitespace || isOwn($0) }))
            .trimmingCharacters(in: .whitespaces)
        if !own.isEmpty { return guess(own, above: 0.5) }
        let distinct = Set(name.lowercased().split { !$0.isLetter && $0 != "'" })
        guard distinct.count >= 3 else { return nil }
        // ponytail: Latin titles are only trusted for the languages most sung in; another one
        // is told from its words or its artist.
        return guess(name, above: 0.9, among: [.english, .french, .spanish, .portuguese, .italian, .german, .dutch])
    }

    static func hasOwnScript(_ title: String) -> Bool { title.unicodeScalars.contains(where: isOwn) }

    /// Past Latin Extended.
    private static func isOwn(_ scalar: Unicode.Scalar) -> Bool { scalar.value > 0x24F && scalar.properties.isAlphabetic }

    private static func guess(_ text: String, above threshold: Double, among: [NLLanguage] = []) -> String? {
        // One per thread: making a new one takes longer than reading the title.
        let kept = Thread.current.threadDictionary
        let recognizer = kept["SongLanguage"] as? NLLanguageRecognizer ?? NLLanguageRecognizer()
        kept["SongLanguage"] = recognizer
        recognizer.reset()
        recognizer.languageConstraints = among
        recognizer.processString(text)
        guard let (language, probability) = recognizer.languageHypotheses(withMaximum: 1).first,
              probability >= threshold else { return nil }
        // "zh-Hans" and "zh-Hant" are both Chinese to a listener.
        return String(language.rawValue.prefix { $0 != "-" })
    }
}

/// The rail's jump in flight and the letter waiting for it: plain storage, not view state,
/// so a finger running down the rail never redraws the list for its bookkeeping.
private final class RailJumps {
    var pending: Int?
    var task: Task<Void, Never>?
}

/// A Songs row that redraws only when its song or the list changes. Showing the mini player,
/// opening and closing Now Playing or a page over the list made the list hand every row it
/// had drawn back to SwiftUI, and each one rebuilt itself: a second or two each time.
private struct SongsListRow: View, Equatable {
    let song: Song
    let generation: Int
    let showsHeart: Bool
    let onTap: () -> Void

    static func == (a: Self, b: Self) -> Bool { a.generation == b.generation && a.song == b.song }

    var body: some View { SongRowView(song: song, showsHeart: showsHeart, onTap: onTap) }
}
