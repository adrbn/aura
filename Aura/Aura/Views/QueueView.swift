import SwiftUI

struct QueueView: View {
    @Environment(AudioPlayer.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var undoQueue: [Song]?
    @State private var undoTimer: Timer?
    /// Rows have scrolled under the head: its fade shows. Flipped once, not set every frame —
    /// a state change per frame redrew the list and broke its momentum.
    @State private var scrolledUnder = false
    /// Drawn beside the player on an iPhone Duo instead of in its own sheet.
    var embedded = false
    /// Told when the reader heads down the list (true) and when they are back at its top (false).
    var onScrollDown: ((Bool) -> Void)? = nil

    var body: some View {
        if embedded {
            embeddedQueue
        } else {
            NavigationStack {
                queueList
                    .listStyle(.plain)
                    .auraSheet()
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        // As the other sheets: close at the left, the sheet's action at the right.
                        ToolbarItem(placement: .topBarLeading) {
                            Button { dismiss() } label: { Image(systemName: "xmark") }
                                .tint(.primary)
                                .accessibilityLabel(Text("Done"))
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            if !autoNextSongs.isEmpty || !player.userQueue.isEmpty {
                                Button("Clear") { player.clearUpNext() }
                            }
                        }
                    }
            }
        }
    }

    private var queueList: some View {
        List {
            if !embedded {
                SheetTitle("Queue")
                    .padding(.horizontal, 16)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Group {
                // Now playing
                if !embedded, let song = player.currentSong {
                    Section {
                        HStack(spacing: 12) {
                            CoverArtImage(coverArt: song.coverArt ?? song.albumId, size: 50, cornerRadius: 6, fallbackCoverArt: song.albumId)
                            VStack(alignment: .leading, spacing: 2) {
                                Marquee(key: song.displayTitle, alignment: .leading) {
                                    Text(song.displayTitle)
                                        .font(.subheadline.weight(.semibold))
                                }
                                Marquee(key: song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"), alignment: .leading) {
                                    Text(song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            PlayingSign().foregroundStyle(.secondary)
                        }
                    } header: {
                        SheetSectionTitle("Now Playing")
                    }
                }

                // User queue — songs added via "Add to Queue" / "Play Next"
                if !player.userQueue.isEmpty {
                    Section {
                        // Keyed by song and by which of its copies it is (see `keyed`).
                        ForEach(Self.keyed(player.userQueue)) { row in
                            let index = row.index
                            let song = row.song
                            HStack(spacing: 12) {
                                CoverArtImage(coverArt: song.coverArt ?? song.albumId, size: 46, cornerRadius: 6, fallbackCoverArt: song.albumId)
                                VStack(alignment: .leading, spacing: 2) {
                                    Marquee(key: song.displayTitle, alignment: .leading) {
                                        Text(song.displayTitle)
                                            .font(.subheadline.weight(.medium))
                                    }
                                    Marquee(key: song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"), alignment: .leading) {
                                        Text(song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: "line.3.horizontal")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                            .opacity(player.isUnavailable(song) ? Self.unavailableOpacity : 1)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                player.playQueued(at: index)
                            }
                        }
                        .onDelete { indices in
                            for i in indices.sorted().reversed() {
                                player.userQueue.remove(at: i)
                            }
                        }
                        .onMove { source, dest in
                            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                            player.userQueue.move(fromOffsets: source, toOffset: dest)
                        }
                    } header: {
                        HStack {
                            SheetSectionTitle("Next in Queue")
                            Spacer()
                            Button("Clear") {
                                player.userQueue = []
                            }
                            .font(.subheadline.weight(.semibold))
                            .textCase(nil)
                        }
                    }
                }

                // Auto-generated queue
                let autoNext = autoNextSongs
                if !autoNext.isEmpty {
                    Section {
                        ForEach(Self.keyed(autoNext)) { row in
                            let index = row.index
                            let song = row.song
                            HStack(spacing: 12) {
                                CoverArtImage(coverArt: song.coverArt ?? song.albumId, size: 46, cornerRadius: 6, fallbackCoverArt: song.albumId)
                                VStack(alignment: .leading, spacing: 2) {
                                    Marquee(key: song.displayTitle, alignment: .leading) {
                                        Text(song.displayTitle)
                                            .font(.subheadline.weight(.medium))
                                    }
                                    Marquee(key: song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"), alignment: .leading) {
                                        Text(song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: "line.3.horizontal")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                            .opacity(player.isUnavailable(song) ? Self.unavailableOpacity : 1)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                player.playFromQueue(at: player.queueIndex + 1 + index)
                            }
                        }
                        .onDelete { indices in
                            let offsets = indices.map { $0 + player.queueIndex + 1 }
                            for offset in offsets.sorted().reversed() {
                                player.removeFromQueue(at: offset)
                            }
                        }
                        .onMove { source, dest in
                            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                            let adjustedSource = IndexSet(source.map { $0 + player.queueIndex + 1 })
                            let adjustedDest = dest + player.queueIndex + 1
                            player.moveInQueue(from: adjustedSource, to: adjustedDest)
                        }
                    } header: {
                        HStack {
                            SheetSectionTitle("Autoplay")
                            Spacer()
                            Button {
                                if let old = player.shuffleUpNext() {
                                    undoTimer?.invalidate()
                                    undoQueue = old
                                    undoTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { _ in
                                        DispatchQueue.main.async { undoQueue = nil }
                                    }
                                }
                            } label: {
                                Image(systemName: "shuffle")
                                    .font(.subheadline)
                            }
                            .textCase(nil)
                            .disabled(autoNext.isEmpty)
                        }
                    }
                } else if player.userQueue.isEmpty {
                    Section {
                        // The tail is fetched after playback starts, and the server's
                        // recommendation agent can take half a minute to answer. Say so,
                        // rather than claim there is nothing coming.
                        if player.isBuildingQueue {
                            HStack(spacing: 10) {
                                ProgressView().controlSize(.small)
                                Text("Finding songs to play next…")
                                    .foregroundStyle(.secondary)
                                    .font(.subheadline)
                            }
                        } else {
                            Text("Nothing in the queue")
                                .foregroundStyle(.secondary)
                                .font(.subheadline)
                        }
                    } header: {
                        SheetSectionTitle("Autoplay")
                    }
                }
            }
            // Rows on the page itself, as every 2.0 list; beside the player, without lines.
            .listRowBackground(Color.clear)
            .listRowSeparator(embedded ? .hidden : .automatic)
        }
        // A song played leaves the top and the rest slide up; a new album's songs fade
        // in over the old — rather than every row rewritten where it stands.
        .animation(.smooth(duration: 0.35), value: Self.keyed(player.userQueue).map(\.id))
        .animation(.smooth(duration: 0.35), value: Self.keyed(autoNextSongs).map(\.id))
        .scrollIndicators(.hidden)
        .scrollContentBackground(.hidden)
        .onDisappear { undoTimer?.invalidate() }
        .overlay(alignment: .bottom) {
            if undoQueue != nil {
                Button {
                    if let saved = undoQueue {
                        player.restoreQueue(saved)
                        undoTimer?.invalidate()
                        undoQueue = nil
                    }
                } label: {
                    HStack {
                        Image(systemName: "arrow.uturn.backward")
                        Text("Undo shuffle")
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                .padding(.bottom, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .animation(.spring(response: 0.3), value: undoQueue != nil)
            }
        }
    }

    /// Rows keyed by song and by which of its copies they are. Keyed by position, as they
    /// were, every row was a different song after each track and simply rewrote itself;
    /// keyed by song alone, two copies of one song collapsed and a tap could play the wrong
    /// one. This way each row is itself for as long as it's there, and a tap still plays
    /// the row touched.
    private static func keyed(_ songs: [Song]) -> [QueueRow] {
        var copies: [String: Int] = [:]
        return songs.enumerated().map { index, song in
            let copy = copies[song.id, default: 0]
            copies[song.id] = copy + 1
            return QueueRow(index: index, song: song, id: "\(song.id)#\(copy)")
        }
    }

    struct QueueRow: Identifiable {
        let index: Int
        let song: Song
        let id: String
    }

    /// A song the queue skips for now, offline and not on this device: still in its place for
    /// when the connection is back, but dimmed.
    static let unavailableOpacity = 0.35

    private var autoNextSongs: [Song] {
        guard !player.queue.isEmpty, player.queueIndex + 1 < player.queue.count else { return [] }
        return Array(player.queue[(player.queueIndex + 1)...].prefix(Self.shownRows))
    }

    /// How many coming songs the queue lists. A song played from Songs queues the whole
    /// library; listing and keying 22 000 rows on each redraw of Now Playing kept half the
    /// phone busy while it was open.
    /// ponytail: 200 rows; past them the queue still plays on, it just isn't listed.
    static let shownRows = 200
}

// MARK: - Beside or under the player

/// The queue drawn on Now Playing's own background — under the artwork header on a phone,
/// beside the player on an open iPhone Duo: a fixed "Playing Next" head with shuffle and
/// repeat, compact rows, and the autoplay tail under its own heading.
extension QueueView {
    var embeddedQueue: some View {
        let rows = upcomingRows
        return VStack(alignment: .leading, spacing: 0) {
            // The head sits 18pt above the first row; the fade under it only shows once the
            // rows scroll, so at rest it doesn't hold them away.
            embeddedHeader.padding(.top, 14).padding(.bottom, 6)
            List {
                // One list of rows, autoplay's heading among them: a row only moves within its
                // own ForEach, so with one per part an autoplay song could not be brought up
                // above the playlist's.
                ForEach(rows) { row in
                    Group {
                        if let song = row.song {
                            embeddedRow(song).onTapGesture { play(row) }
                        } else {
                            autoplayHeading
                        }
                    }
                    .moveDisabled(row.song == nil)
                    .deleteDisabled(row.song == nil)
                }
                .onDelete { indices in
                    for row in indices.map({ rows[$0] }).sorted(by: { $0.index > $1.index }) {
                        if row.part == .queued { player.userQueue.remove(at: row.index) } else { player.removeFromQueue(at: row.index) }
                    }
                }
                .onMove { from, to in
                    // One at a time, as a finger drags them.
                    guard let row = from.first.map({ rows[$0] }), row.song != nil else { return }
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                    player.moveUpcoming(row.part, at: row.index,
                                        to: AudioPlayer.queueDrop(at: to, queued: player.userQueue.count,
                                                                  source: fromSourceSongs.count, byHand: row.part == .queued))
                }

                if rows.isEmpty {
                    Group {
                        if player.isBuildingQueue {
                            HStack(spacing: 10) {
                                ProgressView().controlSize(.small)
                                Text("Finding songs to play next…")
                            }
                        } else {
                            Text("Nothing in the queue")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.55))
                    .embeddedRowStyle()
                }
            }
            .listStyle(.plain)
            .scrollIndicators(.hidden)
            .scrollContentBackground(.hidden)
            // Rows fade out under the head as they scroll up and at the foot (Now Playing's
            // mask); a margin as tall as each fade lets the first and last rows rest clear of it.
            .contentMargins(.top, 12, for: .scrollContent)
            .contentMargins(.bottom, 48, for: .scrollContent)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { old, new in
                if new - old > 4, new >= 24 { onScrollDown?(true) }
            }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 2 } action: { _, under in
                withAnimation(.easeOut(duration: 0.2)) { scrolledUnder = under }
            }
            // The controls come back the moment the list reaches its top, not on any scroll up.
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top < 24 } action: { _, top in
                if top { onScrollDown?(false) }
            }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .white], startPoint: .top, endPoint: .bottom)
                        .frame(height: scrolledUnder ? 28 : 0)
                    Color.white
                }
            }
            .animation(.smooth(duration: 0.35), value: rows.map(\.id))
            // Warm every row's cover up front — loading them as they scroll in shows placeholders.
            .task(id: upcomingCovers) {
                ArtworkCache.shared.prefetch(coverArtIds: upcomingCovers, pointSize: 52)
            }
        }
    }

    private var upcomingCovers: [String] {
        (player.userQueue + autoNextSongs).compactMap(\.coverArt)
    }

    private var embeddedHeader: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Playing Next")
                    .font(.headline)
                    .foregroundStyle(.white)
                if player.playbackSource != .unknown {
                    Text("From \(player.playbackSource.displayName)")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            headerToggle("shuffle", on: player.isShuffled, label: "Shuffle") { player.toggleShuffle() }
            headerToggle(player.repeatMode.systemImage, on: player.repeatMode != .off, label: "Repeat") {
                player.cycleRepeat()
            }
        }
    }

    /// A toggle that lights a soft tile behind itself when on.
    private func headerToggle(_ symbol: String, on: Bool, label: LocalizedStringKey,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(on ? 1 : 0.6))
                .frame(width: 36, height: 30)
                .background(.white.opacity(on ? 0.22 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// A row of Playing Next: a song, or autoplay's heading (no song).
    private struct UpcomingRow: Identifiable {
        let id: String
        var song: Song? = nil
        let part: AudioPlayer.QueuePart
        /// Its place in `userQueue` for a song queued by hand, in `queue` for the others.
        var index = 0
    }

    private var upcomingRows: [UpcomingRow] {
        let queued = player.userQueue, source = fromSourceSongs, autoplay = autoplaySongs
        var rows = Self.keyed(queued + source + autoplay).map { row in
            let past = row.index - queued.count
            return if past < 0 {
                UpcomingRow(id: row.id, song: row.song, part: .queued, index: row.index)
            } else if past < source.count {
                UpcomingRow(id: row.id, song: row.song, part: .source, index: player.queueIndex + 1 + past)
            } else {
                UpcomingRow(id: row.id, song: row.song, part: .autoplay, index: autoplayStart + past - source.count)
            }
        }
        if !autoplay.isEmpty { rows.insert(UpcomingRow(id: "autoplay", part: .autoplay), at: queued.count + source.count) }
        return rows
    }

    private func play(_ row: UpcomingRow) {
        if row.part == .queued {
            player.playQueued(at: row.index)
        } else {
            player.playFromQueue(at: row.index)
        }
    }

    /// A small mark beside the word: as a Label's icon the infinity drew at the full headline
    /// size and outweighed the heading itself.
    private var autoplayHeading: some View {
        HStack(spacing: 6) {
            Image(systemName: "infinity").font(.footnote.weight(.bold))
            Text("Autoplay")
        }
        .font(.headline)
        .foregroundStyle(.white)
        .padding(.top, 14)
        .embeddedRowStyle()
    }

    private func embeddedRow(_ song: Song) -> some View {
        HStack(spacing: 12) {
            CoverArtImage(coverArt: song.coverArt ?? song.albumId, size: 52, cornerRadius: 6, fallbackCoverArt: song.albumId)
            VStack(alignment: .leading, spacing: 2) {
                Marquee(key: song.displayTitle, alignment: .leading) {
                    Text(song.displayTitle)
                        .font(.body)
                        .foregroundStyle(.white)
                }
                Marquee(key: song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"), alignment: .leading) {
                    Text(song.displayArtist?.displayCredit ?? String(localized: "Unknown Artist"))
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.35))
                .accessibilityHidden(true)
        }
        .opacity(player.isUnavailable(song) ? Self.unavailableOpacity : 1)
        .contentShape(Rectangle())
        // A held row lifts as a rounded tile; with the clear row background it lifted on black.
        .contentShape(.dragPreview, RoundedRectangle(cornerRadius: 8, style: .continuous))
        .embeddedRowStyle()
    }

    /// Where the autoplay tail begins: past the source's own songs.
    private var autoplayStart: Int {
        max(player.queueIndex + 1, player.autoplayFromIndex ?? player.queue.count)
    }

    /// What's left of the album, playlist or artist being played.
    private var fromSourceSongs: [Song] {
        let start = player.queueIndex + 1
        guard start < autoplayStart, autoplayStart <= player.queue.count else { return [] }
        return Array(player.queue[start..<min(autoplayStart, start + Self.shownRows)])
    }

    /// Songs added after the source ran out, by autoplay.
    private var autoplaySongs: [Song] {
        guard autoplayStart < player.queue.count else { return [] }
        return Array(player.queue[autoplayStart...].prefix(Self.shownRows))
    }
}

private extension View {
    /// A row edge to edge, on the player's background, with no separator.
    func embeddedRowStyle() -> some View {
        listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

