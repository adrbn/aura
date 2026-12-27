import SwiftUI

// MARK: - Listening History

/// Every play the phone keeps, newest first, by day, and grouped by where it was played
/// from: an album, a playlist, a radio, a search, the queue. A group is one row with its
/// count; a tap opens it onto its songs. A play logged before the source was kept is a
/// row of its own.
struct HistoryView: View {
    @Environment(AudioPlayer.self) private var player
    @State private var days: [(day: Date, groups: [Group])] = []
    @State private var open: Set<String> = []
    /// When each song was last played: only that row says it's playing, not every older one.
    @State private var newest: [String: Date] = [:]
    @Environment(\.appAccentColor) private var accentColor
    @State private var addingToPlaylist: Song?

    struct Group: Identifiable {
        let id: String
        let title: String
        let coverArt: String?
        let source: PlaybackSource?
        /// Newest first.
        let plays: [PlayHistory.PlayRecord]
    }

    var body: some View {
        List {
            ListPageHeader(Text("Listening History")).listHeaderRow()
            ForEach(days, id: \.day) { day in
                Section {
                    ForEach(day.groups) { group in
                        if group.plays.count == 1, let play = group.plays.first {
                            singleRow(play, in: group)
                        } else {
                            groupRow(group)
                        }
                        if open.contains(group.id) {
                            ForEach(Array(group.plays.enumerated()), id: \.offset) { i, play in
                                playRow(play, in: group, last: i == group.plays.count - 1)
                            }
                        }
                    }
                } header: {
                    Text(Self.dayTitle(day.day))
                        .font(.footnote.weight(.semibold))
                }
            }
            ListEndSpacer()
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .followsFetchCard()
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        .tabRootCanvas()
        .scrollIndicators(.hidden)
        .listPageBar(Text("Listening History"))
        .overlay {
            if days.isEmpty { ContentUnavailableView("Listening History", systemImage: "clock") }
        }
        .sheet(item: $addingToPlaylist) { AddToPlaylistView(song: $0) }
        .task { reload() }
        .onReceive(NotificationCenter.default.publisher(for: PlayHistory.didRecord)) { _ in
            withAnimation(.snappy) { reload() }
        }
    }

    private func reload() {
        let plays = PlayHistory.shared.allPlays(serverId: ServerManager.shared.currentServer?.id.uuidString)
        days = Self.build(plays)
        newest = Dictionary(plays.map { ($0.songId, $0.playedAt) }, uniquingKeysWith: max)
        // The first screens' covers, before their rows ask.
        let covers = days.flatMap { $0.groups.flatMap { $0.plays.compactMap(\.coverArt) } }
        ArtworkCache.shared.prefetch(coverArtIds: Array(covers.prefix(80)), pointSize: 48)
    }

    private func isPlaying(_ play: PlayHistory.PlayRecord?) -> Bool {
        guard let play, newest[play.songId] == play.playedAt else { return false }
        return CurrentSongRows.shared.isCurrent(play.songId)
    }

    private func groupRow(_ group: Group) -> some View {
        Button {
            withAnimation(.snappy) {
                if open.contains(group.id) { open.remove(group.id) } else { open.insert(group.id) }
            }
        } label: {
            HStack(spacing: 12) {
                CoverArtImage(coverArt: group.coverArt, size: 48, cornerRadius: 6,
                              placeholderName: group.title, placeholderKind: .album)
                    .overlay { if !open.contains(group.id), let play = group.plays.first(where: isPlaying) { PlayingCover(id: play.songId) } }
                VStack(alignment: .leading, spacing: 2) {
                    MarqueeText(text: group.title, font: .subheadline.weight(.semibold), alignment: .leading)
                    Text(group.plays.last?.playedAt.formatted(date: .omitted, time: .shortened) ?? "")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(verbatim: "\(group.plays.count)").font(.subheadline).foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(open.contains(group.id) ? 90 : 0))
            }
            .frame(height: Self.sourceHeight)
            // The trunk starts under the cover, down to the first song.
            .overlay(alignment: .bottomLeading) {
                if open.contains(group.id) {
                    Self.line.frame(width: Self.stroke, height: (Self.sourceHeight - 48) / 2)
                        .offset(x: 24 - Self.stroke / 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { groupMenu(group) }
        .historyRow()
    }

    /// One song from a place is the song itself, the place under it: nothing to open.
    private func singleRow(_ play: PlayHistory.PlayRecord, in group: Group) -> some View {
        Button {
            Task { await self.play(play, in: group) }
        } label: {
            HStack(spacing: 12) {
                CoverArtImage(coverArt: play.coverArt, size: 48, cornerRadius: 6,
                              placeholderName: play.title, placeholderKind: .album)
                    .overlay { if isPlaying(play) { PlayingCover(id: play.songId) } }
                VStack(alignment: .leading, spacing: 2) {
                    MarqueeText(text: play.title, font: .subheadline.weight(.semibold), color: isPlaying(play) ? accentColor.playing : .primary, alignment: .leading)
                    // The place under the artist, unless it's the artist itself.
                    Text(group.source.map { $0.displayName == play.artist ? play.artist.displayCredit : "\(play.artist.displayCredit), \($0.displayName)" } ?? play.artist.displayCredit)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(play.playedAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption).foregroundStyle(.tertiary)
            }
            .frame(height: Self.sourceHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { songMenu(play) }
        .historyRow()
    }

    /// A song of an open group, tied to its source's cover by a right-angled line: the
    /// trunk runs down under the cover, each song branches off it, the last one ends it.
    private func playRow(_ play: PlayHistory.PlayRecord, in group: Group, last: Bool) -> some View {
        Button {
            Task { await self.play(play, in: group) }
        } label: {
            HStack(spacing: 10) {
                CoverArtImage(coverArt: play.coverArt, size: 36, cornerRadius: 5,
                              placeholderName: play.title, placeholderKind: .album)
                    .overlay { if isPlaying(play) { PlayingCover(id: play.songId, cornerRadius: 5) } }
                VStack(alignment: .leading, spacing: 1) {
                    MarqueeText(text: play.title, font: .subheadline, color: isPlaying(play) ? accentColor.playing : .primary, alignment: .leading)
                    MarqueeText(text: play.artist.displayCredit, font: .caption, color: .secondary, alignment: .leading)
                }
                Spacer(minLength: 8)
                Text(play.playedAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.leading, 44)
            .frame(height: Self.songHeight)
            .background(alignment: .topLeading) {
                // The branch leaves the trunk on a soft corner, not a right angle.
                Path { p in
                    let x: CGFloat = 24, mid = Self.songHeight / 2, r: CGFloat = 7
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: mid - r))
                    p.addQuadCurve(to: CGPoint(x: x + r, y: mid), control: CGPoint(x: x, y: mid))
                    p.addLine(to: CGPoint(x: x + 16, y: mid))
                    if !last {
                        p.move(to: CGPoint(x: x, y: mid - r))
                        p.addLine(to: CGPoint(x: x, y: Self.songHeight))
                    }
                }
                .stroke(.white.opacity(0.28), style: StrokeStyle(lineWidth: Self.stroke, lineCap: .round))
                .frame(width: 44, height: Self.songHeight)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { songMenu(play) }
        .historyRow()
    }

    // MARK: Menus

    private func song(_ play: PlayHistory.PlayRecord) -> Song? {
        LibraryIndex.shared.songs(ids: [play.songId])[play.songId]
    }

    /// A song's menu, as on any song row: the queue, where it lives, what to keep of it.
    @ViewBuilder
    private func songMenu(_ play: PlayHistory.PlayRecord) -> some View {
        if let song = song(play) {
            ControlGroup {
                Button { player.playNext(song) } label: { Label("Play Next", systemImage: "text.insert") }
                Button { player.addToQueue(song) } label: { Label("Add to Queue", systemImage: "text.append") }
            }
            .controlGroupStyle(.compactMenu)
            if let albumId = song.albumId {
                Button { player.pendingAlbumId = albumId } label: { Label("Go to Album", systemImage: "square.stack") }
            }
            GoToArtistItems(credits: song.artists, artistId: song.artistId)
            Divider()
            Button { star(song) } label: {
                Label(song.isStarred ? "Unfavorite" : "Favorite", systemImage: song.isStarred ? "heart.slash" : "heart")
            }
            Button { addingToPlaylist = song } label: { Label("Add to Playlist", systemImage: "text.badge.plus") }
        }
    }

    /// A group's menu: its songs, in the order heard, and the place they came from.
    @ViewBuilder
    private func groupMenu(_ group: Group) -> some View {
        let ids = group.plays.reversed().map(\.songId)
        let found = LibraryIndex.shared.songs(ids: ids)
        let songs = ids.compactMap { found[$0] }
        if !songs.isEmpty {
            Button { player.playSong(songs[0], fromQueue: songs, startIndex: 0, source: group.source ?? .recentlyPlayed) } label: {
                Label("Play", systemImage: "play.fill")
            }
            ControlGroup {
                Button { player.playNext(songs, name: group.title) } label: { Label("Play Next", systemImage: "text.insert") }
                Button { player.addToQueue(songs) } label: { Label("Add to Queue", systemImage: "text.append") }
            }
            .controlGroupStyle(.compactMenu)
        }
        if let open = Self.opener(group.source) {
            Divider()
            Button { open(player) } label: { Label(Self.openTitle(group.source), systemImage: group.source?.systemImage ?? "arrow.right") }
        }
    }

    /// Where a group's source opens, if it's a page of the app.
    private static func opener(_ source: PlaybackSource?) -> ((AudioPlayer) -> Void)? {
        switch source {
        case .album(let id, _): { $0.pendingAlbumId = id }
        case .artist(let id, _): { $0.pendingArtistId = id }
        case .playlist(let id, _): { $0.pendingPlaylistId = id }
        case .mix(let id, _): { $0.pendingMixId = id }
        case .genre(let name): { $0.pendingGenreName = name }
        case .favorites: { $0.pendingFavoritesOpen = true }
        case .wrapped(let period): { $0.pendingWrappedPeriod = period }
        default: nil
        }
    }

    private static func openTitle(_ source: PlaybackSource?) -> LocalizedStringKey {
        switch source {
        case .album: "Go to Album"
        case .artist: "Go to Artist"
        default: "Open"
        }
    }

    private func star(_ song: Song) {
        guard let server = ServerManager.shared.currentServer else { return }
        Task {
            if song.isStarred {
                try? await SubsonicClient.shared.unstar(server: server, id: song.id)
            } else {
                try? await SubsonicClient.shared.star(server: server, id: song.id)
            }
        }
    }

    private static let sourceHeight: CGFloat = 56
    // More air between the songs of an open group: at 44 they sat on top of each other.
    private static let songHeight: CGFloat = 54
    private static let stroke: CGFloat = 1.5
    private static var line: some View { Rectangle().fill(.white.opacity(0.28)) }

    /// Today, Yesterday, then the weekday and date: a day, not a time since midnight.
    private static func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        // The system's own words for them, in every language.
        if calendar.isDateInToday(day) || calendar.isDateInYesterday(day) {
            let words = RelativeDateTimeFormatter()
            words.dateTimeStyle = .named
            let name = words.localizedString(from: DateComponents(day: calendar.isDateInToday(day) ? 0 : -1))
            return name.prefix(1).uppercased() + name.dropFirst()
        }
        let sameYear = calendar.isDate(day, equalTo: .now, toGranularity: .year)
        return sameYear ? day.formatted(.dateTime.weekday(.wide).day().month(.wide))
                        : day.formatted(.dateTime.day().month(.wide).year())
    }

    /// The song, then the rest of its group in the order they were heard.
    private func play(_ play: PlayHistory.PlayRecord, in group: Group) async {
        let ids = group.plays.reversed().map(\.songId)
        var songs = LibraryIndex.shared.songs(ids: ids)
        if songs[play.songId] == nil, let server = ServerManager.shared.currentServer,
           let song = try? await SubsonicClient.shared.getSong(server: server, id: play.songId) {
            songs[play.songId] = song
        }
        let queue = ids.compactMap { songs[$0] }
        guard let index = queue.firstIndex(where: { $0.id == play.songId }) else {
            ToastManager.shared.show(String(localized: "Not available"), icon: "exclamationmark.triangle.fill")
            return
        }
        player.playSong(queue[index], fromQueue: queue, startIndex: index, source: group.source ?? .recentlyPlayed)
    }

    /// Consecutive plays from the same source make one group; a play from elsewhere in
    /// between starts a new one.
    static func build(_ plays: [PlayHistory.PlayRecord]) -> [(day: Date, groups: [Group])] {
        let calendar = Calendar.current
        var out: [(day: Date, groups: [Group])] = []
        var current: (key: String, plays: [PlayHistory.PlayRecord])?
        func flush() {
            guard let c = current, let first = c.plays.first else { return }
            let day = calendar.startOfDay(for: first.playedAt)
            let group = Group(id: "\(c.key)@\(first.playedAt.timeIntervalSince1970)",
                              title: title(of: first), coverArt: first.coverArt,
                              source: groupable(first.source), plays: c.plays)
            if out.last?.day == day { out[out.count - 1].groups.append(group) } else { out.append((day, [group])) }
            current = nil
        }
        for play in plays.reversed() {
            let key = key(of: play)
            if current?.key == key, let last = current?.plays.last,
               calendar.isDate(last.playedAt, inSameDayAs: play.playedAt) {
                current?.plays.append(play)
            } else {
                flush()
                current = (key, [play])
            }
        }
        flush()
        return out
    }

    /// A place groups its songs (an album, a mix, the queue…); a song is never filed under
    /// its album unless it was played from the album. A play logged before the source was
    /// kept has none, and stays a row of its own.
    private static func groupable(_ source: PlaybackSource?) -> PlaybackSource? {
        // A song picked on its own (a search, a replay from this history) is just that
        // song. Songs and Frequently Played run on through their list like an album does,
        // so their plays fold under the list, as a parent with its songs.
        switch source {
        case .none, .unknown, .search, .recentlyPlayed: return nil
        default: return source
        }
    }

    private static func key(of play: PlayHistory.PlayRecord) -> String {
        if let source = groupable(play.source) { return "s:" + source.displayName }
        return "p:\(play.playedAt.timeIntervalSince1970)"
    }

    private static func title(of play: PlayHistory.PlayRecord) -> String {
        groupable(play.source)?.displayName ?? play.title
    }
}

private extension View {
    /// The history's rows: no separators, no inset band, the same edges for all, and the
    /// app's entrance from either edge while scrolling.
    func historyRow() -> some View {
        scrollEnter()
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}
