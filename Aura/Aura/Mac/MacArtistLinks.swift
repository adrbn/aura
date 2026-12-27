import SwiftUI

/// The credited artists, each one its own link.
///
/// `song.artist` is a single string with every name run together and `song.artistId` points
/// at only the first, so a collaboration cannot be navigated from those two fields. Where the
/// server publishes OpenSubsonic's per-artist credits they are used directly; otherwise the
/// string is split on the separators servers actually use and each name is resolved by search
/// when clicked, which costs one request but only for the name you asked for.
struct MacArtistLinks: View {
    let credits: [ArtistRef]
    var size: CGFloat? = 11
    var truncates = false
    var fallback: String?
    var currentArtistID: String?

    @State private var player = AudioPlayer.shared
    @State private var serverManager = ServerManager.shared

    var body: some View {
        if truncates {
            // Names too long for their column scroll by, like every other line.
            Marquee(key: credits.isEmpty ? fallback ?? "" : credits.map(\.name).joined(separator: "·"),
                    alignment: .leading) { row }
        } else {
            row
        }
    }

    private var row: some View {
        let font = size.map { Font.system(size: $0) }
        return HStack(spacing: 5) {
            if credits.isEmpty, let fallback {
                Text(fallback).font(font).foregroundStyle(.secondary).lineLimit(1)
            }
            ForEach(Array(credits.enumerated()), id: \.offset) { index, credit in
                if index > 0 {
                    Text(verbatim: "·")
                        .font(font)
                        .foregroundStyle(.secondary)
                }
                let name = Text(credit.name)
                    .font(font)
                    .lineLimit(1)
                    .fixedSize(horizontal: !truncates, vertical: true)
                if credit.id == currentArtistID {
                    name.foregroundStyle(.secondary)
                } else {
                    Button { open(credit) } label: { name.macHoverTint(.secondary) }
                        .buttonStyle(.plain)
                        .help(credit.name)
                }
            }
        }
    }

    private func open(_ credit: ArtistRef) {
        if !credit.id.isEmpty {
            player.pendingArtistId = credit.id
            return
        }
        guard let server = serverManager.currentServer else { return }
        Task {
            let result = try? await SubsonicClient.shared.search3(
                server: server, query: credit.name,
                artistCount: 100, albumCount: 0, songCount: 0
            )
            guard serverManager.currentServer?.id == server.id else { return }
            let matches = (result?.artist ?? []).filter {
                !$0.id.isEmpty && $0.name.caseInsensitiveCompare(credit.name) == .orderedSame
            }
            guard matches.count == 1, let match = matches.first else {
                ToastManager.shared.show(String(localized: "Couldn’t find a unique artist named \(credit.name)"),
                                         icon: "magnifyingglass")
                return
            }
            if match.id != currentArtistID { player.pendingArtistId = match.id }
        }
    }
}

extension MacArtistLinks {
    init(song: Song?, size: CGFloat? = 11, truncates: Bool = false,
         fallback: String? = nil, currentArtistID: String? = nil) {
        let credits = song?.creditedArtists ?? []
        // A preview can carry the release artist's ID even when the track has a different credit.
        let links = song?.isPreview == true ? credits.map { ArtistRef(id: "", name: $0.name) } : credits
        self.init(credits: links, size: size, truncates: truncates, fallback: fallback, currentArtistID: currentArtistID)
    }
}

struct MacSongAlbumLink: View {
    let song: Song
    @State private var player = AudioPlayer.shared

    var body: some View {
        if let album = song.album, !album.isEmpty, let id = song.albumId, !id.isEmpty {
            Button { player.pendingAlbumId = id } label: {
                Text(album).macHoverTint(.secondary).lineLimit(1)
            }
            .buttonStyle(.plain)
            .help(album)
        } else {
            Text(song.album ?? "").foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

extension Song {
    /// Every credited artist, with an id where one is known.
    ///
    /// The separators are the ones servers put in the joined string in practice. Splitting is
    /// deliberately conservative — a band called "Florence + the Machine" must not become two
    /// artists — so only the unambiguous ones are used, and "feat." keeps the featured name
    /// as its own credit because that is exactly the one worth clicking.
    var creditedArtists: [ArtistRef] {
        // The title is shown without its "(feat. X)", so X is named here, found by name on click.
        namedArtists + titleGuests.map { ArtistRef(id: "", name: $0) }
    }

    private var namedArtists: [ArtistRef] {
        if let artists, !artists.isEmpty { return artists }
        guard let artist, !artist.isEmpty else { return [] }

        var names = [artist]
        for separator in [" • ", "; ", " feat. ", " ft. ", " featuring ", " with "] {
            names = names.flatMap { $0.components(separatedBy: separator) }
        }
        let cleaned = names
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard cleaned.count > 1 else {
            return [ArtistRef(id: artistId ?? "", name: artist)]
        }
        // Only the first name is the one artistId refers to; the rest are resolved on demand.
        return cleaned.enumerated().map { index, name in
            ArtistRef(id: index == 0 ? (artistId ?? "") : "", name: name)
        }
    }
}

/// A link in text: its colour turns to the accent under the pointer, so it reads as
/// clickable without an underline.
private struct MacHoverTint: ViewModifier {
    let base: AnyShapeStyle
    @State private var hovered = false
    @Environment(\.appAccentColor) private var accentColor

    func body(content: Content) -> some View {
        content
            .foregroundStyle(hovered ? AnyShapeStyle(accentColor) : base)
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.12), value: hovered)
    }
}

extension View {
    func macHoverTint(_ base: some ShapeStyle) -> some View { modifier(MacHoverTint(base: AnyShapeStyle(base))) }
}
