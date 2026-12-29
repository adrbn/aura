import SwiftUI

/// One line of a card or a row: too long for its place, it scrolls while it's focused.
struct TVLine: View {
    let text: String
    let font: Font
    var color: Color = .primary
    var alignment: Alignment = .leading
    @Environment(\.isFocused) private var focused

    var body: some View {
        MarqueeText(text: text, font: font, color: color, alignment: alignment, isActive: focused)
    }
}

/// The mixes' tiles: nothing from the system on focus, `TVCoverCard` grows them itself.
struct TVBareButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

/// One cover on a shelf or in a grid: the system's card focus (lift, shadow, parallax) on the
/// artwork, the names under it.
struct TVCoverCard<Artwork: View>: View {
    let title: String
    var subtitle: String?
    var width: CGFloat = 300
    var circular = false
    /// For the mixes' covers. On a real Apple TV the system's focus effect was seen to miss some of
    /// them while the names under it always moved (#73): these grow on the names' signal instead.
    var composed = false
    @ViewBuilder let artwork: () -> Artwork
    @Environment(\.isFocused) private var focused

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if composed {
                cover
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(focused ? 0.35 : 0), lineWidth: 2))
                    .scaleEffect(focused ? 1.13 : 1)
                    .shadow(color: .black.opacity(focused ? 0.5 : 0), radius: 24, y: 16)
                    .animation(.easeOut(duration: 0.2), value: focused)
            } else {
                cover.hoverEffect(.highlight)
            }
            VStack(alignment: .leading, spacing: 4) {
                TVLine(text: title, font: .system(size: 26, weight: .semibold), alignment: circular ? .center : .leading)
                if let subtitle, !subtitle.isEmpty {
                    TVLine(text: subtitle, font: .system(size: 22), color: .secondary, alignment: circular ? .center : .leading)
                }
            }
            .frame(width: width, alignment: circular ? .center : .leading)
            // The focused cover grows over the names: they step down out of its way.
            .offset(y: focused ? 18 : 0)
            .animation(.easeOut(duration: 0.2), value: focused)
        }
    }

    private var cover: some View {
        artwork()
            .frame(width: width, height: width)
            .clipShape(circular ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 12)))
    }
}

extension TVCoverCard where Artwork == CoverArtImage {
    init(coverArt: String?, title: String, subtitle: String? = nil, width: CGFloat = 300,
         circular: Bool = false, placeholder: String? = nil) {
        self.init(title: title, subtitle: subtitle, width: width, circular: circular) {
            CoverArtImage(coverArt: coverArt, size: width, cornerRadius: 0, placeholderName: placeholder ?? title)
        }
    }
}

/// A titled horizontal row of cards; draws nothing at all when it has nothing to show.
struct TVShelf<Item: Identifiable, Card: View>: View {
    let title: LocalizedStringKey
    let items: [Item]
    @ViewBuilder let card: (Item) -> Card

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 20) {
                Text(title).font(.system(size: 36, weight: .bold))
                    .padding(.horizontal, 80)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 48) {
                        ForEach(items) { card($0) }
                    }
                    .padding(.horizontal, 80)
                    .padding(.vertical, 30)
                }
                .scrollClipDisabled()
            }
            .transition(.opacity.combined(with: .offset(y: 30)))
        }
    }
}

/// The destinations shared by the tabs' navigation stacks.
extension View {
    func tvDestinations() -> some View {
        navigationDestination(for: Album.self) { TVAlbumView(album: $0) }
            .navigationDestination(for: Artist.self) { TVArtistView(artist: $0) }
            .navigationDestination(for: Playlist.self) { TVPlaylistView(playlist: $0) }
            .navigationDestination(for: Mix.self) { TVMixView(mix: $0) }
            .navigationDestination(for: TVGenre.self) { TVGenreView(genre: $0) }
            .navigationDestination(for: LibraryFolder.self) { folder in
                ScrollView {
                    TVFoldersView(folder: folder)
                        .padding(.vertical, 40)
                }
                .scrollClipDisabled()
                .navigationTitle(folder.name)
            }
    }
}

/// Album and playlist links with their card already inside.
struct TVAlbumLink: View {
    let album: Album
    var width: CGFloat = 300
    var body: some View {
        NavigationLink(value: album) {
            TVCoverCard(coverArt: album.coverArt, title: album.name, subtitle: album.artist?.displayCredit, width: width)
        }
        .buttonStyle(.borderless)
    }
}

struct TVPlaylistLink: View {
    let playlist: Playlist
    var width: CGFloat = 300
    var body: some View {
        NavigationLink(value: playlist) {
            TVCoverCard(coverArt: playlist.coverArt, title: playlist.name,
                        subtitle: playlist.songCount.map { String(localized: "\($0) songs") }, width: width)
        }
        .buttonStyle(.borderless)
    }
}

struct TVArtistLink: View {
    let artist: Artist
    var width: CGFloat = 260
    var body: some View {
        NavigationLink(value: artist) {
            TVCoverCard(coverArt: artist.coverArt, title: artist.name, width: width, circular: true)
        }
        .buttonStyle(.borderless)
    }
}

/// A list's loading and empty states, centred in the space.
struct TVStatus: View {
    let loading: Bool
    var empty: LocalizedStringKey = "Nothing here yet"
    var body: some View {
        Group {
            if loading { ProgressView() } else { Text(empty).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, minHeight: 300)
    }
}
