import SwiftUI
import WatchKit

/// Where the watch goes from the player: the library, search and whatever they list, and
/// what a song's switches and options open.
enum WatchRoute: Hashable {
    case library
    case search(String)
    case item(WatchItem)
    case offline(WatchItem)
    case options(WatchItem)
    case cover
    case sleep
    case devices
    case playlists(WatchItem)

    var page: some View { content.edgeBack(hasCorner: hasSearch) }

    /// The search button's corner.
    private var hasSearch: Bool {
        switch self {
        case .library, .search: true
        default: false
        }
    }

    @ViewBuilder private var content: some View {
        switch self {
        case .cover: CoverPage()
        case .sleep: SleepPage()
        case .devices: DevicesPage()
        case .playlists(let item): PlaylistsPage(item: item)
        case .library: LibraryPage()
        case .search(let query): SearchPage(query: query)
        case .item(let item): ItemPage(item: item)
        case .offline(let item): OfflinePage(item: item)
        case .options(let item): OptionsPage(item: item)
        }
    }
}

/// The phone's library on the wrist: what the phone's Home makes for you — the radar
/// leading — then the favourites and the playlists, with search in the corner so the page
/// opens on them. Everything plays on the phone; starting something comes back to Now
/// Playing, and a long press on anything opens what else it can do.
struct LibraryPage: View {
    @Environment(WatchModel.self) private var model
    @State private var failed = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let resume { ResumeCard(resume: resume) }
                if !model.offline.isEmpty {
                    SectionTitle(text: "On This Watch", isFirst: resume == nil)
                    ForEach(model.offline) { kept in KeptRow(kept: kept) }
                    StorageLine()
                }
                if let shelf = model.shelf {
                    if !shelf.mixes.isEmpty {
                        SectionTitle(text: "Made For You", isFirst: resume == nil && model.offline.isEmpty)
                        MixShelf(mixes: shelf.mixes)
                    }
                    SectionTitle(text: "Playlists")
                    ForEach(shelf.playlists) { playlist in ItemRow(item: playlist) }
                } else if failed {
                    Unreachable { await load() }
                } else {
                    Loading()
                }
            }
            .padding(.bottom, 28)
        }
        .screenBackdrop()
        .searchCorner { query in model.path.append(.search(query)) }
        .task { await load() }
    }

    /// The phone's: nothing to go back to while the watch plays by itself.
    private var resume: WatchResume? { model.isLocal ? nil : model.shelf?.resume }

    private func load() async {
        failed = false
        failed = !(await model.loadShelf())
    }
}

/// What was playing before, taken up again at its song.
private struct ResumeCard: View {
    let resume: WatchResume
    @Environment(WatchModel.self) private var model

    var body: some View {
        RowButton(item: resume.item) {
            model.send(.resume(resume))
            model.path = []
        } label: {
            HStack(spacing: 10) {
                CoverThumb(item: resume.item, side: 48)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Resume")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                    Lines(title: resume.item.title, subtitle: resume.songTitle)
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(.white)
            }
            .padding(8)
            .padding(.trailing, 6)
            .background(.white.opacity(0.12), in: .rect(cornerRadius: 18, style: .continuous))
            .contentShape(Rectangle())
        }
        .padding(.horizontal, 6)
        .accessibilityElement(children: .combine)
    }
}

/// The mixes by their covers, which carry their names. They follow the finger rather than
/// sit in a ScrollView: a second one in the page takes the Crown from it when it comes by.
private struct MixShelf: View {
    let mixes: [WatchItem]
    @Environment(WatchModel.self) private var model
    @Environment(\.layoutDirection) private var direction
    @State private var scrolled: CGFloat = 0
    @State private var drag: Drag?
    @GestureState private var isHeld = false

    private struct Drag {
        let start: CGPoint
        let isSideways: Bool
        let base: CGFloat
        var landing: CGFloat
    }

    private static let side: CGFloat = 108
    private static let step = side + 8
    private static let margin: CGFloat = 12

    private var screen: CGFloat { WKInterfaceDevice.current().screenBounds.width }
    private var limit: CGFloat { max(0, CGFloat(mixes.count) * Self.step - 8 + 2 * Self.margin - screen) }
    /// Which way the row goes under a finger moving right.
    private var way: CGFloat { direction == .rightToLeft ? 1 : -1 }

    var body: some View {
        // Only the covers in sight and the next ones are asked of the phone.
        let first = Int(scrolled / Self.step)
        HStack(spacing: 8) {
            ForEach(Array(mixes.enumerated()), id: \.element.id) { index, mix in
                RowButton(item: mix) {
                    if drag?.isSideways != true { model.path.append(.item(mix)) }
                } label: {
                    if (first - 1...first + 3).contains(index) {
                        CoverThumb(item: mix, side: Self.side)
                    } else {
                        Color.clear.frame(width: Self.side, height: Self.side)
                    }
                }
                .accessibilityLabel(mix.title)
            }
        }
        .padding(.horizontal, Self.margin)
        .offset(x: way * scrolled)
        .frame(width: screen, height: Self.side, alignment: .leading)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 10)
            .updating($isHeld) { _, held, _ in held = true }
            .onChanged(follow))
        .onChange(of: isHeld) { if !isHeld { settle() } }
        .padding(.top, 4)
    }

    /// The first movement decides: sideways moves the row, anything else is left to the page.
    private func follow(_ finger: DragGesture.Value) {
        let moved = finger.translation
        if drag?.start != finger.startLocation {
            drag = Drag(start: finger.startLocation, isSideways: abs(moved.width) > abs(moved.height),
                        base: scrolled - way * moved.width, landing: scrolled)
        }
        guard let drag, drag.isSideways else { return }
        self.drag?.landing = drag.base + way * finger.predictedEndTranslation.width
        let wanted = drag.base + way * moved.width
        let within = min(max(wanted, 0), limit)
        // Past an end it follows by a third, as a list does.
        withAnimation(.interactiveSpring(response: 0.15)) { scrolled = within + (wanted - within) / 3 }
    }

    /// Lifted, or taken away by the system: it lands on a cover.
    private func settle() {
        if let drag, drag.isSideways {
            withAnimation(.smooth(duration: 0.4)) {
                scrolled = min(max((drag.landing / Self.step).rounded() * Self.step, 0), limit)
            }
        }
        // Kept a moment: the button under the finger takes the lift for a tap.
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            if !isHeld { drag = nil }
        }
    }
}

/// Something kept on the watch: how much of it has arrived, then the room it takes.
private struct KeptRow: View {
    let kept: WatchOffline.Collection
    @Environment(WatchModel.self) private var model

    var body: some View {
        let arrived = model.arrived(kept)
        let isComplete = arrived >= kept.songs.count
        RowButton(item: kept.item) { model.path.append(.offline(kept.item)) } label: {
            HStack(spacing: 10) {
                CoverThumb(item: kept.item, side: 40)
                Lines(title: kept.item.title,
                      subtitle: isComplete ? model.size(of: kept.songs) : "\(arrived)/\(kept.songs.count)")
                Spacer(minLength: 0)
                if !isComplete { ArrivalRing(done: arrived, of: kept.songs.count) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
    }
}

/// How far a download is: white, as on the phone.
private struct ArrivalRing: View {
    let done: Int
    let of: Int

    var body: some View {
        Circle()
            .stroke(.white.opacity(0.25), lineWidth: 2.5)
            .overlay {
                Circle()
                    .trim(from: 0, to: Double(done) / Double(max(of, 1)))
                    .stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 18, height: 18)
            .animation(.easeOut(duration: 0.3), value: done)
            .accessibilityHidden(true)
    }
}

/// The room every song kept on the watch takes.
private struct StorageLine: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        HStack {
            Text("Storage Used")
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            Text(verbatim: model.size(of: nil))
                .monospacedDigit()
        }
        .font(.system(size: 13))
        .foregroundStyle(.white.opacity(0.6))
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }
}

/// What the phone's search finds, songs first: the quickest thing to want from a wrist is
/// to play something now.
struct SearchPage: View {
    let query: String
    @Environment(WatchModel.self) private var model
    @State private var failed = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                PageTitle(text: "“\(query)”")
                if let results = model.searches[query] {
                    if results.isEmpty {
                        Message(text: "Nothing found")
                    }
                    if !results.songs.isEmpty {
                        SectionTitle(text: "Songs")
                        ForEach(results.songs) { song in ItemRow(item: song) }
                    }
                    if !results.albums.isEmpty {
                        SectionTitle(text: "Albums")
                        ForEach(results.albums) { album in ItemRow(item: album) }
                    }
                    if !results.artists.isEmpty {
                        SectionTitle(text: "Artists")
                        ForEach(results.artists) { artist in ItemRow(item: artist) }
                    }
                } else if failed {
                    Unreachable { await load() }
                } else {
                    Loading()
                }
            }
            .padding(.bottom, 28)
        }
        .screenBackdrop()
        .searchCorner { query in model.path.append(.search(query)) }
        .task { await load() }
    }

    private func load() async {
        failed = false
        failed = !(await model.search(query))
    }
}

/// A mix, a playlist, an album or an artist, as the phone's detail pages open: the cover and
/// the name, Play and Shuffle, then the songs — an artist's top songs, then their albums.
struct ItemPage: View {
    let item: WatchItem
    @Environment(WatchModel.self) private var model
    @State private var failed = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                if let listing = model.listings[item] {
                    if listing.songs.isEmpty, listing.albums.isEmpty {
                        Message(text: "Nothing to play")
                    }
                    if item.kind == .artist, !listing.songs.isEmpty {
                        SectionTitle(text: "Top Songs")
                    }
                    ForEach(Array(listing.songs.enumerated()), id: \.offset) { index, song in
                        SongRow(song: song, number: item.kind == .album ? index + 1 : nil) {
                            model.play(item, index: index)
                        }
                    }
                    if !listing.albums.isEmpty {
                        SectionTitle(text: "Albums")
                        ForEach(listing.albums) { album in ItemRow(item: album) }
                    }
                } else if failed {
                    Unreachable { await load() }
                } else {
                    Loading()
                }
            }
            .padding(.bottom, 28)
        }
        .screenBackdrop()
        .task { await load() }
    }

    /// The item with its picture, which one opened from a song gets with the listing.
    private var pictured: WatchItem {
        guard item.coverArt == nil, let cover = model.listings[item]?.coverArt else { return item }
        return WatchItem(kind: item.kind, id: item.id, title: item.title, subtitle: item.subtitle, coverArt: cover)
    }

    private var header: some View {
        let songs = model.listings[item]?.songs ?? []
        return PageHeader(item: pictured, detail: item.subtitle) {
            model.play(item)
        } shuffle: {
            model.play(item, shuffled: true)
        } keep: {
            if item.kind != .song { KeepButton(item: item, songs: songs) }
        }
        .disabled(songs.isEmpty)
    }

    private func load() async {
        failed = false
        failed = !(await model.open(item))
    }
}

/// A collection kept on the watch, played by the watch itself — with the phone left behind,
/// to Bluetooth headphones. Songs still on their way from the phone are dimmed.
struct OfflinePage: View {
    let item: WatchItem
    @Environment(WatchModel.self) private var model

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let kept = model.collection(item) {
                    header(kept)
                    ForEach(Array(kept.songs.enumerated()), id: \.offset) { index, song in
                        SongRow(song: song, number: item.kind == .album ? index + 1 : nil) {
                            model.playOffline(item, index: index)
                        }
                        .disabled(!model.isOnWatch(song))
                        .opacity(model.isOnWatch(song) ? 1 : 0.4)
                    }
                    Button(role: .destructive) {
                        model.path.removeLast()
                        model.remove(item)
                    } label: {
                        Text("Remove from Watch")
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                    }
                    .watchGlassButton(.regular)
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                }
            }
            .padding(.bottom, 28)
        }
        .screenBackdrop()
    }

    private func header(_ kept: WatchOffline.Collection) -> some View {
        let arrived = model.arrived(kept)
        return PageHeader(item: item, detail: arrived < kept.songs.count ? "\(arrived)/\(kept.songs.count)" : item.subtitle) {
            model.playOffline(item)
        } shuffle: {
            model.playOffline(item, shuffled: true)
        } keep: {
            EmptyView()
        }
        .disabled(arrived == 0)
    }
}

/// What a long press on a row opens, and the player's … for the song playing: the queue, the
/// pages it leads to, and keeping it on the watch.
struct OptionsPage: View {
    let item: WatchItem
    @Environment(WatchModel.self) private var model
    @State private var isFetching = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 9) {
                    if item.coverArt != nil || item.kind == .favorites { CoverThumb(item: item, side: 36) }
                    Lines(title: item.title, subtitle: item.subtitle)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 4)
                if isPlaying, let source = model.state?.source, let name = model.state?.sourceName {
                    option("arrow.uturn.backward", verbatim: name) {
                        go(model.isLocal && model.collection(source) != nil ? .offline(source) : .item(source))
                    }
                }
                if canQueue {
                    option("text.line.first.and.arrowtriangle.forward", "Play Next") { queue(.playNext(item)) }
                    option("text.line.last.and.arrowtriangle.forward", "Play Last") { queue(.addToQueue(item)) }
                }
                if canAdd { option("text.badge.plus", "Add to Playlist") { go(.playlists(item)) } }
                if let album = item.album { option("square.stack", "Go to Album") { go(.item(album)) } }
                if let artist = item.artist { option("music.microphone", "Go to Artist") { go(.item(artist)) } }
                download
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 28)
        }
        .screenBackdrop()
    }

    private var isPlaying: Bool { item.kind == .song && item.id == model.state?.songId }

    /// The queue is the phone's. The radar's songs are extracts whose addresses expire.
    private var canQueue: Bool {
        !isPlaying && !model.isLocal && model.isReachable && item.kind != .artist && item.id != "radar"
    }

    /// The playlists are the server's, reached through the phone.
    private var canAdd: Bool {
        (item.kind == .song || item.kind == .album) && model.isReachable
    }

    @ViewBuilder private var download: some View {
        if let kept = model.collection(item) {
            let arrived = model.arrived(kept)
            if arrived < kept.songs.count {
                option("arrow.down", verbatim: "\(arrived)/\(kept.songs.count)") { go(.offline(item)) }
            }
            option("trash", "Remove from Watch", color: .red) {
                model.path.removeLast()
                model.remove(item)
            }
        } else if item.kind != .song || !model.isOnWatch(item), item.id != "radar" {
            option("arrow.down", "Download") { Task { await keep() } }
                .disabled(isFetching)
                .opacity(isFetching ? 0.5 : 1)
        }
    }

    /// Keeps it, asking the phone first for the songs of a page not opened yet.
    private func keep() async {
        isFetching = true
        defer { isFetching = false }
        if item.kind != .song, model.listings[item] == nil { _ = await model.open(item) }
        let songs = item.kind == .song ? [item] : model.listings[item]?.songs ?? []
        WKInterfaceDevice.current().play(songs.isEmpty ? .failure : .success)
        if !songs.isEmpty { model.keep(item, songs: songs) }
    }

    private func queue(_ command: WatchCommand) {
        model.send(command)
        WKInterfaceDevice.current().play(.success)
        model.path.removeLast()
    }

    /// In the options' place, so back returns to the list they were opened from.
    private func go(_ route: WatchRoute) {
        model.path[model.path.count - 1] = route
    }

    private func option(_ symbol: String, _ text: LocalizedStringKey, color: Color = .white,
                        action: @escaping () -> Void) -> some View {
        option(symbol, Text(text), color: color, action: action)
    }

    private func option(_ symbol: String, verbatim: String, action: @escaping () -> Void) -> some View {
        option(symbol, Text(verbatim: verbatim), color: .white, action: action)
    }

    private func option(_ symbol: String, _ text: Text, color: Color,
                        action: @escaping () -> Void) -> some View {
        OptionRow(symbol: symbol, text: text, color: color, action: action)
    }
}

/// One thing to do, on a page of them.
private struct OptionRow: View {
    let symbol: String
    let text: Text
    var color: Color = .white
    var isChecked = false
    var isBusy = false
    let action: () -> Void
    @Environment(WatchModel.self) private var model

    var body: some View {
        Button { if !model.isSwiping { action() } } label: {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .opacity(isBusy ? 0 : 1)
                    .overlay { if isBusy { ProgressView().controlSize(.mini).tint(.white) } }
                    .frame(width: 22)
                text
                    .font(.system(size: 15, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                if isChecked { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)) }
            }
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .background(.white.opacity(0.12), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(Pressable(scale: 0.96))
    }
}

/// Said for a moment at the foot of whatever page is open.
struct Notice: View {
    let text: LocalizedStringKey

    var body: some View {
        Label { Text(text).lineLimit(2).minimumScaleFactor(0.8) } icon: { Image(systemName: "arrow.down") }
            .font(.system(size: 14, weight: .semibold))
            .multilineTextAlignment(.leading)
            .foregroundStyle(.black)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.white, in: .rect(cornerRadius: 20))
            .padding(.horizontal, 14)
            .padding(.bottom, 18)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// When the music stops, set on the phone's player.
struct SleepPage: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                if model.state?.sleeps == true {
                    OptionRow(symbol: "xmark", text: Text("Turn Off Sleep Timer"), color: .red) { set(.off) }
                }
                OptionRow(symbol: "music.note", text: Text("End of Song")) { set(.endOfSong) }
                ForEach([15, 30, 45, 60], id: \.self) { minutes in
                    OptionRow(symbol: "moon.fill", text: Text("\(minutes) min")) { set(.minutes(minutes)) }
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 28)
        }
        .screenBackdrop()
    }

    private func set(_ sleep: WatchSleep) {
        model.send(.sleep(sleep))
        WKInterfaceDevice.current().play(.success)
        model.path.removeLast()
    }
}

/// Where the music plays: this watch, the phone, another Aura, a speaker with Google Cast.
/// AirPlay and Bluetooth stay on the phone: only the system's own picker sets them there.
struct DevicesPage: View {
    @Environment(WatchModel.self) private var model
    @State var devices: [WatchDevice]?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                watch
                ForEach(devices ?? [], id: \.self) { device in
                    OptionRow(symbol: device.symbol, text: Text(verbatim: device.name),
                              isChecked: device.isPlaying && !model.isLocal) {
                        model.awaited = nil
                        model.send(.playOn(device))
                        WKInterfaceDevice.current().play(.success)
                        model.path = []
                    }
                }
                if devices == nil { Loading() }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 28)
        }
        .screenBackdrop()
        .task { if devices == nil { devices = await model.ask(.devices) ?? [] } }
        .task { if let song = model.state?.song { await model.prepareHere(song) } }
    }

    /// The phone plays on until the watch has the first seconds of the song.
    @ViewBuilder private var watch: some View {
        if let song = model.state?.song {
            let isComing = model.awaited?.id == song.id
            OptionRow(symbol: "applewatch",
                      text: isComing ? Text("On its way") : Text(verbatim: "Apple Watch"),
                      isChecked: model.isLocal, isBusy: isComing) {
                guard !model.isLocal, !isComing else { return }
                // Not « done » yet when the first seconds have to come.
                WKInterfaceDevice.current().play(model.isOnWatch(song) ? .success : .click)
                model.playHere(song)
            }
        }
    }
}

/// The playlists a song or an album can join, in the phone's order.
struct PlaylistsPage: View {
    let item: WatchItem
    @Environment(WatchModel.self) private var model
    @State private var failed = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                if let shelf = model.shelf {
                    let playlists = shelf.playlists.filter { $0.kind == .playlist }
                    ForEach(playlists) { playlist in
                        OptionRow(symbol: "music.note.list", text: Text(verbatim: playlist.title)) {
                            model.send(.addToPlaylist(item, playlist))
                            WKInterfaceDevice.current().play(.success)
                            model.path.removeLast()
                        }
                    }
                    if playlists.isEmpty { Message(text: "No Playlists") }
                } else if failed {
                    Unreachable { await load() }
                } else {
                    Loading()
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 28)
        }
        .screenBackdrop()
        .task { if model.shelf == nil { await load() } }
    }

    private func load() async {
        failed = false
        failed = !(await model.loadShelf())
    }
}

// MARK: - Pieces

extension WatchItem {
    /// The pages a song leads to.
    var album: WatchItem? {
        guard kind == .song, let albumId else { return nil }
        return WatchItem(kind: .album, id: albumId, title: albumTitle ?? title, subtitle: subtitle, coverArt: coverArt)
    }

    var artist: WatchItem? {
        guard kind == .song, let artistId else { return nil }
        return WatchItem(kind: .artist, id: artistId, title: subtitle, subtitle: String(localized: "Artist"), coverArt: nil)
    }
}

extension WatchNowPlaying.Upcoming {
    var item: WatchItem {
        WatchItem(kind: .song, id: songId, title: title, subtitle: artist, coverArt: nil,
                  albumId: albumId, artistId: artistId)
    }
}

extension WatchNowPlaying {
    /// The song playing, as the lists name one. Nil for a preview: it isn't in the library.
    var song: WatchItem? {
        guard let songId, canFavorite else { return nil }
        return WatchItem(kind: .song, id: songId, title: title, subtitle: artist, coverArt: artworkId,
                         albumId: albumId, albumTitle: albumTitle, artistId: artistId)
    }
}

/// The head of a page that plays: the cover and the name, then play, shuffle and keeping it on
/// the watch in one row of symbols, so the songs start on the first screen.
private struct PageHeader<Keep: View>: View {
    let item: WatchItem
    let detail: String
    let play: () -> Void
    let shuffle: () -> Void
    @ViewBuilder let keep: () -> Keep
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                CoverThumb(item: item, side: 44)
                VStack(alignment: .leading, spacing: 1) {
                    MarqueeText(text: item.title, font: .system(size: 17, weight: .bold), color: .white, alignment: .leading)
                    if !detail.isEmpty {
                        MarqueeText(text: detail, font: .system(size: 13), color: .white.opacity(0.6), alignment: .leading)
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                Button(action: play) { glyph("play.fill").foregroundStyle(model.accentInk) }
                    .watchGlassButton(.prominent, tint: model.accent)
                    .tint(model.accent)
                    .accessibilityLabel("Play")
                Button(action: shuffle) { glyph("shuffle") }
                    .watchGlassButton(.regular)
                    .accessibilityLabel("Shuffle")
                keep()
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private func glyph(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 22)
    }
}

/// Keeps a collection on the watch; then shows how many of its songs have arrived, and once
/// they all have, opens it as kept.
private struct KeepButton: View {
    let item: WatchItem
    let songs: [WatchItem]
    @Environment(WatchModel.self) private var model

    var body: some View {
        Button {
            if model.collection(item) == nil {
                model.keep(item, songs: songs)
            } else {
                model.path.append(.offline(item))
            }
        } label: {
            Group {
                if let kept = model.collection(item) {
                    let arrived = model.arrived(kept)
                    if arrived < kept.songs.count {
                        ProgressView(value: Double(arrived), total: Double(max(kept.songs.count, 1)))
                            .progressViewStyle(.circular)
                            .tint(.white)
                    } else {
                        Image(systemName: "checkmark")
                    }
                } else {
                    Image(systemName: "arrow.down")
                }
            }
            .font(.system(size: 15, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 22)
        }
        .watchGlassButton(.regular)
        .accessibilityLabel(model.collection(item) == nil ? "Download to Watch" : "On This Watch")
    }
}

/// A page's name, set in the phone's display face as its page titles are.
private struct PageTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.custom("VavinCondensed-Bold", size: 22))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 12)
            .padding(.bottom, 2)
    }
}

struct SectionTitle: View {
    let text: LocalizedStringKey
    /// At the top of a page, right under the clock.
    var isFirst = false

    var body: some View {
        Text(text)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.top, isFirst ? 0 : 12)
            .padding(.bottom, 4)
    }
}

/// A mix, a playlist, an album or an artist opens its page; a song plays.
private struct ItemRow: View {
    let item: WatchItem
    var open: (() -> Void)?
    @Environment(WatchModel.self) private var model

    var body: some View {
        RowButton(item: item) {
            if let open {
                open()
            } else if item.kind == .song {
                model.play(item)
            } else {
                model.path.append(.item(item))
            }
        } label: {
            HStack(spacing: 9) {
                CoverThumb(item: item, side: 36)
                Lines(title: item.title, subtitle: item.subtitle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
    }
}

/// A song in a page's list: its cover, or on an album — where every cover is the same — its
/// number.
private struct SongRow: View {
    let song: WatchItem
    let number: Int?
    let action: () -> Void

    var body: some View {
        RowButton(item: song, action: action) {
            HStack(spacing: 9) {
                if let number {
                    Text("\(number)")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                        .monospacedDigit()
                        .frame(width: 20, alignment: .trailing)
                } else {
                    CoverThumb(item: song, side: 36)
                }
                Lines(title: song.title, subtitle: song.subtitle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, number == nil ? 5 : 7)
            .contentShape(Rectangle())
        }
    }
}

/// A row a tap opens or plays, and a long press shows the options of.
struct RowButton<Label: View>: View {
    let item: WatchItem
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @Environment(WatchModel.self) private var model

    var body: some View {
        // Lifting the finger after a long press is a tap to the button: the options are
        // already on their way by then.
        Button { if !model.isSwiping, model.path.last != .options(item) { action() } } label: { label() }
            .buttonStyle(Pressable(scale: 0.96))
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in options() })
            .accessibilityAction(named: Text("Options")) { options() }
    }

    private func options() {
        guard model.path.last != .options(item) else { return }
        WKInterfaceDevice.current().play(.click)
        model.path.append(.options(item))
    }
}

struct Lines: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            MarqueeText(text: title, font: .system(size: 15, weight: .medium), color: .white, alignment: .leading)
            if !subtitle.isEmpty {
                MarqueeText(text: subtitle, font: .system(size: 13), color: .white.opacity(0.6), alignment: .leading)
            }
        }
    }
}

/// A cover as the phone sends it, small; until it comes, or when there's none, a quiet tile —
/// the favourites' a heart in the accent. An artist is round, as on the phone.
struct CoverThumb: View {
    let item: WatchItem
    let side: CGFloat
    @Environment(WatchModel.self) private var model

    var body: some View {
        let image = item.coverArt.flatMap { model.covers[$0] }
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else if item.kind == .favorites {
                model.accent
                LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
                Image(systemName: "heart.fill")
                    .font(.system(size: side * 0.42))
                    .foregroundStyle(model.accentInk)
            } else {
                Color.white.opacity(0.08)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: item.kind == .artist ? side / 2 : side * 0.17,
                                    style: .continuous))
        .animation(.easeOut(duration: 0.25), value: image == nil)
        // Asked at once when the phone comes back in reach.
        .task(id: "\(item.coverArt ?? "") \(model.isReachable)") {
            if let id = item.coverArt { await model.loadCover(id) }
        }
    }
}

private struct Loading: View {
    var body: some View {
        ProgressView()
            .tint(.white)
            .frame(maxWidth: .infinity)
            .padding(.top, 24)
    }
}

private struct Message: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text)
            .font(.system(size: 15))
            .foregroundStyle(.white.opacity(0.6))
            .padding(.horizontal, 12)
            .padding(.top, 8)
    }
}

/// The phone didn't answer: it's out of reach, or Aura isn't running on it.
private struct Unreachable: View {
    let retry: () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Open Aura on your iPhone")
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.7))
            Button("Try Again") { Task { await retry() } }
                .font(.system(size: 15, weight: .semibold))
                .watchGlassButton(.regular)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }
}
