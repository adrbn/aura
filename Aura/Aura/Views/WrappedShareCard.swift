#if os(iOS)
import SwiftUI

/// The picture Wrapped ends on and shares: a story (360 × 640 points, 1080 × 1920 shared)
/// or a square post (360 × 360, 1080 × 1080), in a colour picked on the last slide.
struct WrappedSummaryCard: View {
    enum Format: String, CaseIterable, Identifiable {
        case story, square, poster
        var id: Self { self }
        var size: CGSize { self == .square ? CGSize(width: 360, height: 360) : CGSize(width: 360, height: 640) }
        var label: LocalizedStringKey {
            switch self { case .story: "Story"; case .square: "Square"; case .poster: "Poster" }
        }
    }

    let stats: ListeningStats
    let images: [String: UIImage]
    var format: Format = .story
    var tint: Color = .pink

    /// One margin all round, and one gap between blocks.
    private let margin: CGFloat = 24
    private let gap: CGFloat = 18

    var body: some View {
        ZStack(alignment: .top) {
            // A white or pale accent is taken down a few shades: the card's type is white.
            let top = Color.isPale(UIColor(tint)) ? tint.mix(with: .black, by: 0.55) : tint
            LinearGradient(colors: [top, tint.mix(with: .black, by: 0.6), Color(white: 0.05)],
                           startPoint: .top, endPoint: .bottom)
            if format == .story { photo(height: 300) }
            VStack(alignment: .leading, spacing: 0) {
                header
                switch format {
                case .story: storyBody
                case .square: squareBody
                case .poster: posterBody
                }
            }
            .padding(margin)
        }
        .frame(width: format.size.width, height: format.size.height)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    // MARK: Layouts

    private var storyBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)
            title(size: 92)
            HStack(alignment: .top, spacing: gap) {
                column("Top Artists", stats.topArtists.prefix(5).map { ($0.name, String(localized: "\($0.plays) plays")) })
                column("Top Songs", stats.topSongs.prefix(5).map { ($0.title, $0.artist.displayCredit) })
            }
            .padding(.top, gap)
            tiles.padding(.top, gap + 4)
        }
        .frame(maxHeight: .infinity)
    }

    private var squareBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Sized so the lists keep a full gap above the tiles: the photo set the row's
            // height, and at 84 the third entries ran into the tiles.
            HStack(alignment: .center, spacing: gap) {
                title(size: 54)
                Spacer(minLength: 0)
                artistImage.frame(width: 68, height: 68).clipShape(Circle())
                    .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 1))
            }
            .padding(.top, 10)
            HStack(alignment: .top, spacing: gap) {
                column("Top Artists", stats.topArtists.prefix(3).map { ($0.name, String(localized: "\($0.plays) plays")) })
                column("Top Songs", stats.topSongs.prefix(3).map { ($0.title, $0.artist.displayCredit) })
            }
            .padding(.top, 12)
            Spacer(minLength: gap)
            tiles(value: 26)
        }
        .frame(maxHeight: .infinity)
    }

    /// A festival bill: three days, each headlined by one of the top three, the rest of the
    /// top ten under them, smaller the further down.
    private var posterBody: some View {
        let names = stats.topArtists.prefix(10).map(\.name)
        let days = (0..<3).map { d in stride(from: d, to: names.count, by: 3).map { names[$0] } }
        let weekdays = Calendar.current.standaloneWeekdaySymbols
        let dayNames = [weekdays[5], weekdays[6], weekdays[0]]
        return VStack(spacing: 0) {
            Spacer(minLength: 0)
            Text(verbatim: "AURA FEST").font(WrappedFont.title(78))
                .lineLimit(1).minimumScaleFactor(0.5)
            Text(verbatim: stats.period.coverLabel).font(WrappedFont.title(36)).textCase(.uppercase)
                .foregroundStyle(tint.mix(with: .white, by: 0.55))
            VStack(spacing: gap + 4) {
                ForEach(days.indices, id: \.self) { d in
                    if let head = days[d].first {
                        VStack(spacing: 5) {
                            Text(verbatim: dayNames[d].uppercased()).font(.system(size: 11, weight: .heavy))
                                .kerning(2).foregroundStyle(tint.mix(with: .white, by: 0.5))
                            Text(verbatim: head.uppercased()).font(WrappedFont.title(d == 0 ? 48 : 40))
                                .lineLimit(1).minimumScaleFactor(0.4)
                            if days[d].count > 1 {
                                Text(verbatim: days[d].dropFirst().joined(separator: ", ").uppercased())
                                    .font(.system(size: 14, weight: .bold)).lineLimit(2).minimumScaleFactor(0.6)
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                        }
                    }
                }
            }
            .multilineTextAlignment(.center)
            // The same room above the first day as under the last.
            .padding(.vertical, gap * 1.5)
            tiles
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Parts

    /// The app's glyph and name, as on its icon; the period on the right.
    private var header: some View {
        HStack(spacing: 8) {
            Image("LaunchGlyph").resizable().scaledToFit().frame(width: 20, height: 20)
            Text(verbatim: "AURA").font(.system(size: 15, weight: .heavy)).kerning(2.5)
            Spacer()
            (Text(verbatim: "WRAPPED ") + Text(verbatim: stats.period.title).foregroundStyle(.white.opacity(0.6)))
                .font(.system(size: 11, weight: .bold)).kerning(1)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(.white.opacity(0.16), in: Capsule())
        }
    }

    private func title(size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: stats.period.coverLabel)
                // The story's own type, not a serif: the card is the story's last word.
                .font(WrappedFont.title(size * 1.25))
                .lineLimit(1).minimumScaleFactor(0.5)
            Text(verbatim: stats.personality)
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
        }
    }

    private func photo(height: CGFloat) -> some View {
        framedPhoto(CGSize(width: format.size.width, height: height))
            .frame(width: format.size.width, height: height, alignment: .topLeading)
            .environment(\.layoutDirection, .leftToRight)
            .clipped()
            .mask(LinearGradient(stops: [.init(color: .black, location: 0.45), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .top) {
                // Keeps the header readable over a bright photo.
                LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 90)
            }
    }

    /// The face up under the header, so the year below runs over the neck, not the mouth.
    @ViewBuilder private func framedPhoto(_ box: CGSize) -> some View {
        if let image = images["artist0"] {
            let place = FaceFraming.placement(imageSize: image.size, in: box, face: Self.face(in: image),
                                              target: .init(faceCenterY: 105))
            Image(uiImage: image).resizable()
                .frame(width: place.width, height: place.height)
                .offset(x: place.minX, y: place.minY)
        } else {
            tint.opacity(0.5)
        }
    }

    /// Vision once per photo: the card is drawn again for every format and colour.
    @MainActor private static var faces: [ObjectIdentifier: CGRect?] = [:]
    private static func face(in image: UIImage) -> CGRect? {
        let key = ObjectIdentifier(image)
        if let known = faces[key] { return known }
        let found = FaceFraming.upright(image).flatMap(FaceFraming.faces(in:))
        faces[key] = found
        return found
    }

    @ViewBuilder private var artistImage: some View {
        if let image = images["artist0"] {
            Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            tint.opacity(0.5)
        }
    }

    private var tiles: some View { tiles(value: 30) }

    private func tiles(value size: CGFloat) -> some View {
        HStack(spacing: 10) {
            // Minutes, never hours: it's the number people compare.
            tile("Minutes", stats.totalMinutes.formatted(), size)
            tile("Artists", stats.uniqueArtists.formatted(), size)
            if let genre = stats.topGenres.first { tile("Top Genre", genre.name, size) }
        }
    }

    private func tile(_ title: LocalizedStringKey, _ value: String, _ size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.65))
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(verbatim: value).font(WrappedFont.title(size)).textCase(.uppercase)
                .lineLimit(1).minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    /// A ranked list; a song keeps its artist under it, so a shared card says whose it is.
    private func column(_ title: LocalizedStringKey, _ names: [(String, String?)]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.65))
            ForEach(Array(names.enumerated()), id: \.offset) { i, entry in
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(verbatim: "\(i + 1)").font(.system(size: 13, weight: .heavy)).foregroundStyle(tint.mix(with: .white, by: 0.5))
                        .frame(width: 12, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: entry.0).font(.system(size: 14, weight: .semibold))
                            .lineLimit(1).minimumScaleFactor(0.75)
                        if let artist = entry.1 {
                            Text(verbatim: artist).font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The last slide's controls: the picture's shape and colour, then the share sheet
/// (Instagram, Messages, Save Image…).
struct WrappedShareControls: View {
    @Binding var format: WrappedSummaryCard.Format
    @Binding var tint: Color
    let tints: [Color]
    let image: Image?
    let title: String

    var body: some View {
        VStack(spacing: 14) {
            // The colours on their own row: beside the picker they left it too narrow to read.
            Picker("Format", selection: $format) {
                ForEach(WrappedSummaryCard.Format.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            HStack(spacing: 12) {
                ForEach(tints.indices, id: \.self) { i in
                    Button { withAnimation(.snappy) { tint = tints[i] } } label: {
                        Circle().fill(tints[i]).frame(width: 26, height: 26)
                            .overlay(Circle().stroke(.white, lineWidth: tints[i] == tint ? 2.5 : 0).padding(-4))
                    }
                    .buttonStyle(.plain)
                }
            }
            if let image {
                ShareLink(item: image, preview: SharePreview(title, image: image)) {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .font(.headline).foregroundStyle(.black)
                        .frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(.white, in: Capsule())
                }
            } else {
                ProgressView().tint(.white).frame(height: 50)
            }
        }
    }
}

#endif
