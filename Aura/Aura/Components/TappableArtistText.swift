import SwiftUI

// MARK: - Artist Parsing

struct ArtistPart {
    let name: String
    let separator: String // "feat.", "&", etc. — empty for the first artist
}

/// Whether `artist` names `name` as one of its credits: "Longo • Cronin" or "Crowded
/// House" hold the letters of "Cro" but are not by him.
@MainActor
func credits(_ artist: String?, _ name: String) -> Bool {
    credits(artist, name, known: LibraryIndex.shared.artistNames)
}

func credits(_ artist: String?, _ name: String, known: Set<String>?) -> Bool {
    guard let artist else { return false }
    return parseArtists(from: artist, known: known).contains {
        $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }
}

/// Splits an artist string on common featuring/collaboration separators.
/// Returns an array of `ArtistPart` where the first element has an empty separator.
/// "&" and "," also sit inside single names (Mumford & Sons, Lucas & Steve, Tyler, The
/// Creator), so they split only after a name the library knows as an artist; without the
/// library, "&" keeps the name whole and "," splits as before.
@MainActor
func parseArtists(from artistString: String) -> [ArtistPart] {
    parseArtists(from: artistString, known: LibraryIndex.shared.artistNames)
}

func parseArtists(from artistString: String, known: Set<String>?) -> [ArtistPart] {
    // Order matters: check longer patterns first to avoid partial matches.
    let separators = [" featuring ", " feat. ", " ft. ", " & ", " • ", " · ", "; ", ", "]
    let trimmed = artistString.trimmingCharacters(in: .whitespaces)
    if known?.contains(trimmed.lowercased()) == true {
        return [ArtistPart(name: trimmed, separator: "")]
    }
    func isKnown<S: StringProtocol>(_ name: S) -> Bool {
        known?.contains(name.trimmingCharacters(in: .whitespaces).lowercased()) == true
    }
    // The name after the separator is known: the whole rest, or its first part up to
    // another separator ("Drake & Future, Mumford & Sons" splits at the comma).
    func startsKnown(_ rest: Substring) -> Bool {
        if isKnown(rest) { return true }
        return separators.contains { sep in
            var from = rest.startIndex
            while let r = rest.range(of: sep, options: .caseInsensitive, range: from..<rest.endIndex) {
                if isKnown(rest[..<r.lowerBound]) { return true }
                from = r.upperBound
            }
            return false
        }
    }
    func splits(_ sep: String, before name: Substring, after rest: Substring) -> Bool {
        guard sep == " & " || sep == ", " else { return true }
        guard known != nil else { return sep == ", " }
        return isKnown(name) || startsKnown(rest)
    }

    var parts: [ArtistPart] = []
    var remaining = artistString
    var pendingSeparator = ""

    while !remaining.isEmpty {
        // What is left is one artist the library knows: keep it whole.
        if isKnown(remaining) {
            parts.append(ArtistPart(name: remaining.trimmingCharacters(in: .whitespaces), separator: pendingSeparator))
            break
        }
        // Find the earliest separator in the remaining string
        var earliestRange: Range<String.Index>?
        var earliestSep = ""

        for sep in separators {
            var from = remaining.startIndex
            while let range = remaining.range(of: sep, options: .caseInsensitive, range: from..<remaining.endIndex) {
                if splits(sep, before: remaining[..<range.lowerBound], after: remaining[range.upperBound...]) {
                    if earliestRange == nil || range.lowerBound < earliestRange!.lowerBound {
                        earliestRange = range
                        earliestSep = sep
                    }
                    break
                }
                from = range.upperBound
            }
        }

        if let range = earliestRange {
            let name = String(remaining[remaining.startIndex..<range.lowerBound])
                .trimmingCharacters(in: .whitespaces)
            if !name.isEmpty {
                parts.append(ArtistPart(name: name, separator: pendingSeparator))
            }
            pendingSeparator = earliestSep.trimmingCharacters(in: .whitespaces)
            remaining = String(remaining[range.upperBound...])
        } else {
            // No more separators — take the rest as the final artist
            let name = remaining.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty {
                parts.append(ArtistPart(name: name, separator: pendingSeparator))
            }
            break
        }
    }

    // If nothing was parsed, return the original string as a single part
    if parts.isEmpty {
        return [ArtistPart(name: artistString.trimmingCharacters(in: .whitespaces), separator: "")]
    }

    return parts
}

// MARK: - TappableArtistText View

struct TappableArtistText: View {
    let artistString: String
    let primaryArtistId: String?
    var font: Font = .caption
    var foregroundStyle: AnyShapeStyle = AnyShapeStyle(.secondary)
    var tappableStyle: AnyShapeStyle = AnyShapeStyle(.secondary)
    /// If true, dismiss the NowPlaying sheet before navigating (used in NowPlayingView)
    var dismissNowPlaying: Bool = false
    /// Optional closure for in-view navigation (e.g. within NowPlayingView's NavigationStack)
    var onNavigate: ((String) -> Void)? = nil
    /// Every name in full, the line scrolling when they don't fit — like the title above
    /// it — instead of each name being cut to a few letters and an ellipsis.
    var scrolls: Bool = false
    /// Passed to the marquee: false while the line can't be seen.
    var scrollsNow: Bool = true
    /// Where the line sits when it fits: centred under a title, flush left in a row.
    var scrollAlignment: Alignment = .center
    /// OpenSubsonic's per-artist credits. When the server sends several, each name opens
    /// its own id: no guessing from the joined string, no search.
    var credits: [ArtistRef]? = nil

    @Environment(AudioPlayer.self) private var player

    var body: some View {
        if scrolls {
            Marquee(key: artistString, alignment: scrollAlignment, isActive: scrollsNow) { artists }
        } else {
            artists
        }
    }

    private func navigate(to artistId: String) {
        if let onNavigate {
            onNavigate(artistId)
        } else {
            if dismissNowPlaying {
                player.isShowingNowPlaying = false
            }
            player.pendingArtistId = artistId
        }
    }

    @ViewBuilder
    private var artists: some View {
        let parts = parseArtists(from: artistString)
        let linked = ArtistRef.openable(credits)

        if linked.count > 1 {
            creditLinks(linked)
                .lineLimit(1)
        } else if parts.count <= 1 {
            // Single artist — behave exactly as before
            if let artistId = primaryArtistId {
                Button {
                    navigate(to: artistId)
                } label: {
                    Text(artistString)
                        .font(font)
                        .foregroundStyle(tappableStyle)
                        .lineLimit(1)
                }
                .buttonStyle(.borderless)
            } else {
                Text(artistString)
                    .font(font)
                    .foregroundStyle(foregroundStyle)
                    .lineLimit(1)
            }
        } else {
            // Multiple artists — each individually tappable
            multiArtistView(parts: parts)
                .lineLimit(1)
        }
    }

    /// The server's own credits, each name going straight to its artist.
    private func creditLinks(_ refs: [ArtistRef]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(refs.enumerated()), id: \.offset) { index, ref in
                if index > 0 {
                    Text(verbatim: "·")
                        .font(font)
                        .foregroundStyle(foregroundStyle)
                        .padding(.horizontal, 5)
                }
                Button { navigate(to: ref.id) } label: {
                    Text(ref.name)
                        .font(font)
                        .foregroundStyle(tappableStyle)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    @ViewBuilder
    private func multiArtistView(parts: [ArtistPart]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                if !part.separator.isEmpty {
                    // The dot of 1.12 and 1.13: each name is a link, the dot marks where one
                    // ends. Padding, not spaces: SwiftUI drops a Text run's trailing space.
                    Text(verbatim: "·")
                        .font(font)
                        .foregroundStyle(foregroundStyle)
                        .padding(.horizontal, 5)
                }
                ArtistNameButton(
                    name: part.name,
                    // The song's artist id can be the joint credit ("Lost Frequencies, Nathan
                    // Nicholson") rather than the first name, so the name is looked up first.
                    fallbackId: index == 0 ? primaryArtistId : nil,
                    font: font,
                    style: tappableStyle,
                    dismissNowPlaying: dismissNowPlaying,
                    onNavigate: onNavigate
                )
            }
        }
    }
}

// MARK: - ArtistNameButton

/// A button that searches the artist by exact name via the Subsonic API, and opens
/// `fallbackId` when no artist has exactly that name (or the search fails, e.g. offline).
private struct ArtistNameButton: View {
    let name: String
    let fallbackId: String?
    let font: Font
    let style: AnyShapeStyle
    let dismissNowPlaying: Bool
    var onNavigate: ((String) -> Void)? = nil

    @Environment(AudioPlayer.self) private var player
    @State private var isSearching = false

    var body: some View {
        Button {
            searchAndNavigate()
        } label: {
            Text(name)
                .font(font)
                .foregroundStyle(style)
                .opacity(isSearching ? 0.5 : 1.0)
        }
        .buttonStyle(.borderless)
        .disabled(isSearching)
    }

    private func navigateToArtist(_ id: String) {
        if let onNavigate {
            onNavigate(id)
        } else {
            if dismissNowPlaying {
                player.isShowingNowPlaying = false
            }
            player.pendingArtistId = id
        }
    }

    private func searchAndNavigate() {
        // The library already read at launch knows the name: open it at once.
        if let local = LibraryIndex.shared.artists?.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            navigateToArtist(local.id)
            return
        }
        guard let server = ServerManager.shared.currentServer else {
            if let fallbackId { navigateToArtist(fallbackId) }
            return
        }
        isSearching = true
        Task {
            defer { isSearching = false }
            do {
                let result = try await SubsonicClient.shared.search3(
                    server: server,
                    query: name,
                    // Wide enough for the solo artist to be there among the many joint
                    // credits that also carry the name ("Martin Garrix, Dean Lewis"…).
                    artistCount: 100,
                    albumCount: 0,
                    songCount: 0
                )
                // Try to find an exact (case-insensitive) match first, fall back to first result
                let artists = result.artist ?? []
                let exact = artists.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
                if let id = exact?.id ?? fallbackId ?? artists.first?.id {
                    await MainActor.run { navigateToArtist(id) }
                }
            } catch {
                if let fallbackId { await MainActor.run { navigateToArtist(fallbackId) } }
            }
        }
    }
}
