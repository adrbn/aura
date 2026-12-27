import SwiftUI

/// The song list, everywhere a song list is needed — an album, a playlist, a mix, the whole
/// library. A real `Table`, not a stack of rows: on the Mac the columns are the point, and
/// they bring keyboard navigation, type-select and multi-selection for free.
struct MacSongTable: View {
    let songs: [Song]
    var source: PlaybackSource = .unknown
    /// Album and playlist detail already say what album you are in.
    var showsAlbum = true
    var showsTrackNumber = false
    /// What plays behind a pick, when the table is one part of it (a disc of an album).
    var queue: [Song]? = nil

    @State private var selection = Set<Song.ID>()
    @State private var player = AudioPlayer.shared

    private var currentArtistID: String? {
        if case .artist(let id, _) = source { return id }
        return nil
    }

    var body: some View {
        Table(songs, selection: $selection) {
            TableColumn(showsTrackNumber ? "#" : "") { song in
                leading(song)
            }
            .width(showsTrackNumber ? 30 : 34)

            TableColumn("Title") { song in
                Text(song.displayTitle)
                    .foregroundStyle(song.id == player.currentSong?.id ? Color.appAccent : .primary)
                    .lineLimit(1)
                    // Air between rows, as on the phone, rather than a spreadsheet's 20pt.
                    .padding(.vertical, 5)
            }
            // The title takes whatever width is spare; artist and album stop at what a name
            // needs, instead of three equal thirds with a gulf in each.
            .width(min: 180, ideal: 380)

            TableColumn("Artist") { song in
                MacArtistLinks(song: song, size: nil, truncates: true,
                               fallback: String(localized: "Unknown Artist"), currentArtistID: currentArtistID)
            }
            .width(min: 110, ideal: 200, max: 280)

            if showsAlbum {
                TableColumn("Album") { song in
                    MacSongAlbumLink(song: song)
                }
                .width(min: 110, ideal: 220, max: 300)
            }

            TableColumn("") { song in
                // On Favorite Songs every row would wear one.
                if source != .favorites { MacSongHeart(song: song) }
            }
            .width(14)

            TableColumn("Rating") { song in
                MacStars(song: song)
            }
            .width(78)

            TableColumn("Time") { song in
                Text(MacFormat.duration(song.duration))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(52)
        }
        .scrollContentBackground(.hidden)
        // No striped rows running on past the last song: a five-song album ended in a wall
        // of empty stripes.
        .alternatingRowBackgrounds(.disabled)
        // Rows start on the header's left edge, the cover's, rather than a step inside it.
        .padding(.horizontal, 12)
        .contextMenu(forSelectionType: Song.ID.self) { ids in
            Button("Play") { play(ids) }
            Button("Play Next") { chosen(ids).reversed().forEach { player.playNext($0) } }
            Button("Add to Queue") { player.addToQueue(chosen(ids)) }
            Divider()
            MacSongMenuItems(songs: chosen(ids))
        } primaryAction: { ids in
            // Double-click, the only gesture anyone tries first on a Mac list.
            play(ids)
        }
    }

    @ViewBuilder
    private func leading(_ song: Song) -> some View {
        if song.id == player.currentSong?.id {
            Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                .font(.system(size: 10))
                .symbolEffect(.variableColor.iterative, isActive: player.isPlaying)
                .foregroundStyle(Color.appAccent)
        } else if showsTrackNumber {
            Text(song.track.map(String.init) ?? "")
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        } else {
            CoverArtImage(coverArt: song.coverArt ?? song.albumId, size: 24, cornerRadius: 3, fallbackCoverArt: song.albumId,
                          placeholderName: song.album ?? song.title)
        }
    }

    private func chosen(_ ids: Set<Song.ID>) -> [Song] {
        songs.filter { ids.contains($0.id) }
    }

    /// Plays the first of the selection, with the *whole* list behind it — picking a track
    /// out of an album should still queue the album, not strand you on one song.
    private func play(_ ids: Set<Song.ID>) {
        let all = queue ?? songs
        guard let first = ids.first, let index = all.firstIndex(where: { $0.id == first }) else { return }
        player.playSong(all[index], fromQueue: all, startIndex: index, source: source)
    }
}

/// The header every detail screen shares: big artwork, a title, and the two buttons that
/// actually start music.
struct MacDetailHeader<Actions: View>: View {
    let coverArt: String?
    let title: String
    let subtitle: String
    var placeholderName: String?
    /// A mix's own cover, drawn instead of the server's artwork.
    var mix: Mix?
    /// Plays the cover when it moves, as the phone's album page does.
    var animatesCover = false
    var onCoverTap: (() -> Void)?
    var artist: ArtistRef?
    /// An artist's page: their own word mark in place of the name, when TheAudioDB has one.
    var logoName: String?
    @ViewBuilder var actions: Actions
    @State private var logo: UIImage?
    @Environment(\.macTopRoom) private var topRoom
    @State private var width: CGFloat = 900

    /// The picture across the window, as tall as a good share of it, never a thin strip
    /// nor the whole screen.
    private var heroHeight: CGFloat { min(500, max(320, width * 0.38)) + topRoom }

    /// The artwork grows with the window instead of staying a 260 pt stamp on a big screen.
    private var coverSide: CGFloat { min(340, max(220, width * 0.24)) }

    var body: some View {
        // An artist gets the photo across the window; an album, a playlist or a mix keeps its
        // square cover, on the cover's colour, as Apple Music has it on the Mac: blown up,
        // a cover lost its edges and read as a blurry poster.
        if logoName == nil { squareHeader } else { heroHeader }
    }

    private var squareHeader: some View {
        HStack(alignment: .bottom, spacing: 24) {
            cover
            text
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .padding(.top, 26 + topRoom)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            GeometryReader { box in
                MacHero(coverArt: coverArt, mix: mix, size: box.size, showsPhoto: false)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    @ViewBuilder private var cover: some View {
        if let mix {
            EditorialMixCover(mix: mix, size: coverSide, cornerRadius: 12)
                .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        } else {
            CoverArtImage(coverArt: coverArt, size: coverSide, cornerRadius: 12,
                          placeholderName: placeholderName)
                .overlay {
                    if animatesCover {
                        AnimatedCoverOverlay(coverArt: coverArt).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
                .onTapGesture { onCoverTap?() }
        }
    }

    private var heroHeader: some View {
        // Measured on a clear frame that takes what it's offered: measured on the picture,
        // fixed at its own width, the first guess stuck and it ran under the sidebar.
        Color.clear
            .frame(maxWidth: .infinity, minHeight: heroHeight, maxHeight: heroHeight)
            .overlay { MacHero(coverArt: coverArt, mix: mix, size: CGSize(width: width, height: heroHeight)) }
            .clipped()
            .overlay(alignment: .bottomLeading) {
                text
                    .padding(.horizontal, 28)
                    .padding(.bottom, 20)
            }
            .contentShape(Rectangle())
            .onTapGesture { onCoverTap?() }
            .task(id: logoName) {
                guard let logoName, logo == nil else { return }
                logo = await ArtistLogo.image(for: logoName)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

private extension MacDetailHeader {
    var text: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let logo = logo ?? logoName.flatMap({ ArtistLogo.cached(for: $0) }) {
                Image(uiImage: logo)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white)
                    .frame(maxWidth: min(520, width * 0.5), maxHeight: 130, alignment: .leading)
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
                    .accessibilityLabel(title)
            } else {
                // A long title wraps and, past three lines, shrinks, instead of ending in "…".
                Text(title).auraDisplay(logoName == nil ? 60 : 72).lineLimit(3).minimumScaleFactor(0.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.25), radius: 12, y: 2)
            }
            HStack(spacing: 4) {
                if let artist {
                    MacArtistLinks(credits: [artist], size: nil, truncates: true)
                    if !subtitle.isEmpty { Text("·") }
                }
                Text(subtitle)
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(.white.opacity(0.8))
            HStack(spacing: 10) { actions }.font(.system(size: 14, weight: .medium)).controlSize(.extraLarge).fixedSize().padding(.top, 4)
        }
        .frame(minWidth: 340, alignment: .leading)
    }
}

/// A song's stars, set by clicking one; clicking the one already set clears it.
struct MacStars: View {
    let song: Song
    @State private var hovering = false

    var body: some View {
        let rating = SongRatings.shared.rating(for: song)
        HStack(spacing: 1) {
            ForEach(1...5, id: \.self) { star in
                Image(systemName: star <= rating ? "star.fill" : "star")
                    .font(.system(size: 9))
                    .foregroundStyle(star <= rating ? Color.appAccent : .secondary)
                    .opacity(star <= rating || hovering ? 1 : 0)
                    .contentShape(Rectangle())
                    .onTapGesture { SongRatings.shared.set(star == rating ? 0 : star, for: song) }
            }
        }
        .onHover { hovering = $0 }
    }
}

/// The phone's round button beside Play: an icon on a soft disc.
struct MacCircleButton: View {
    let systemImage: String
    let help: LocalizedStringKey
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 38, height: 38)
                .background(.white.opacity(hovering ? 0.24 : 0.16), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

/// The phone's white Play pill, the one filled button of a page.
struct MacPlayPill: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label("Play", systemImage: "play.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.black)
                .padding(.horizontal, 28)
                .frame(height: 38)
                .background(.white.opacity(hovering ? 0.9 : 1), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// ⋯ on a disc, holding a page's other actions.
struct MacMoreMenu<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Menu { content } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 38, height: 38)
                .background(.white.opacity(0.16), in: Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
    }
}

/// The top of a pushed page in the page's own colour, fading down, so what scrolls up melts
/// into it instead of being cut off behind the window's buttons.
struct MacTopVeil: View {
    var coverArt: String?
    @Environment(\.macTopRoom) private var room
    @State private var tint: UIColor?

    var body: some View {
        let base = (tint ?? coverArt.flatMap { PageTint.cached($0) }).map { Color(uiColor: $0) } ?? Color.themeBg
        // Light at rest, so the picture at the top of the page still shows through it.
        LinearGradient(stops: [.init(color: base.opacity(0.85), location: 0),
                               .init(color: base.opacity(0), location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: room + 28)
            .frame(maxWidth: .infinity)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
            .task(id: coverArt) {
                guard let coverArt, let color = await PageTint.load(coverArt), !Task.isCancelled else { return }
                tint = color
            }
    }
}

