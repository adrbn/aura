import SwiftUI

/// A cover grid that reflows with the window, plus the loading and empty states that every
/// section needs. Adaptive rather than a fixed column count: the window is resizable, and
/// pinning the columns would either waste an ultrawide or crush a half-screen split.
struct MacGrid<Item: Identifiable, Tile: View>: View {
    /// Drawn in the content, because there is nowhere else for it to go: the window has no
    /// toolbar, so `navigationTitle` renders nothing at all and every section but Home was
    /// arriving with no heading whatsoever.
    var title: LocalizedStringKey?
    var trailing: AnyView?
    let items: [Item]
    var isLoading = false
    var emptyMessage: LocalizedStringKey = "Nothing here"
    /// Each item's cover, so the screenful and the next rows load before they're seen.
    var coverArt: ((Item) -> String?)? = nil
    @ViewBuilder var tile: (Item) -> Tile

    @State private var preferences = MacPreferences.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).auraDisplay(52)
                    Spacer()
                    if let trailing { trailing }
                }
                .padding(.horizontal, 28)
                .padding(.top, 26)
                .padding(.bottom, 4)
            }
            grid
        }
    }

    @ViewBuilder
    private var grid: some View {
        if isLoading && items.isEmpty {
            MacLoadingState()
        } else if items.isEmpty {
            ContentUnavailableView(emptyMessage, systemImage: "music.note")
        } else {
            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: preferences.coverSize.gridMinimum,
                                                 maximum: preferences.coverSize.gridMaximum),
                                       spacing: 20)],
                    spacing: 22
                ) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        tile(item)
                            .onAppear {
                                // The covers of the rows below load before they scroll in,
                                // as on the phone: a big window shows ~40 tiles at once.
                                guard index % 12 == 0 else { return }
                                prefetch(after: index, count: index == 0 ? 80 : 48)
                            }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 20)
            }
            .scrollContentBackground(.hidden)
        }
    }

    private func prefetch(after index: Int, count: Int) {
        guard let coverArt else { return }
        let ids = items.dropFirst(index).prefix(count).compactMap(coverArt)
        ArtworkCache.shared.prefetch(coverArtIds: ids, pointSize: preferences.coverSize.gridMaximum)
    }
}

/// A cover rising a little under the pointer, the way a card answers on a desk: a slight
/// spring up and a deeper shadow. Still under Reduce Motion, where only the shadow changes.
struct MacHoverLift: ViewModifier {
    var scale: CGFloat = 1.035
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(hovering && !reduceMotion ? scale : 1)
            .shadow(color: .black.opacity(hovering ? 0.35 : 0), radius: hovering ? 14 : 0, y: hovering ? 8 : 0)
            .animation(.spring(duration: 0.3, bounce: 0.25), value: hovering)
            .onHover { hovering = $0 }
    }
}

extension View {
    func macHoverLift(scale: CGFloat = 1.035) -> some View { modifier(MacHoverLift(scale: scale)) }
}

struct MacLoadingState: View {
    var body: some View {
        BouncingDotsLoader(color: .secondary, dotSize: 11, spacing: 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One cover with its two lines of label. Sized by the grid, not by itself.
struct MacCoverTile: View {
    let coverArt: String?
    let title: String
    var subtitle: String?
    var placeholderName: String?
    var circular = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            GeometryReader { geo in
                CoverArtImage(coverArt: coverArt, size: geo.size.width,
                              cornerRadius: circular ? geo.size.width / 2 : 8,
                              placeholderName: placeholderName)
            }
            .aspectRatio(1, contentMode: .fit)
            .macHoverLift()
            VStack(alignment: .leading, spacing: 1) {
                // Scrolling when too long, as on the phone, never cut with "…".
                MarqueeText(text: title, font: .system(size: 13, weight: .medium),
                            alignment: circular ? .center : .leading)
                if let subtitle {
                    MarqueeText(text: subtitle, font: .system(size: 12), color: .secondary,
                                alignment: circular ? .center : .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: circular ? .center : .leading)
        }
    }
}
