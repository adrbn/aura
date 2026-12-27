import SwiftUI

/// The phone's cover page on the Mac: the cover, the artist's photo or the mix's photo
/// across the whole width, framed on the faces, going soft and then into the page's colour,
/// with the title and the buttons over its foot.
struct MacHero: View {
    let coverArt: String?
    var mix: Mix?
    let size: CGSize
    /// Off: the page's colour alone, fading into the page, behind a square cover.
    var showsPhoto = true

    @State private var portrait: CoverPortrait?
    @State private var tint: UIColor?

    var body: some View {
        let page = (tint ?? coverArt.flatMap { PageTint.cached($0) }).map { Color(uiColor: $0) } ?? Color.themeBg
        ZStack {
            if !showsPhoto {
                // Apple Music's album page: the cover's colour, going into the page below.
                LinearGradient(stops: [.init(color: page, location: 0),
                                       .init(color: page.opacity(0.85), location: 0.6),
                                       .init(color: page.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            } else {
            page
            if let portrait {
                photo(portrait)
                // The foot goes soft before it turns to colour, as on the phone.
                photo(portrait)
                    .blur(radius: 26, opaque: true)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0.55),
                                                 .init(color: .black, location: 0.85)],
                                         startPoint: .top, endPoint: .bottom))
                    .transition(.opacity)
            }
            LinearGradient(stops: [.init(color: page.opacity(0), location: 0.45),
                                   .init(color: page.opacity(0.75), location: 0.82),
                                   .init(color: page, location: 1)],
                           startPoint: .top, endPoint: .bottom)
            // Enough shade under the window's buttons on a bright picture.
            LinearGradient(colors: [.black.opacity(0.28), .clear], startPoint: .top, endPoint: .center)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .animation(.easeOut(duration: 0.35), value: portrait == nil)
        .task(id: (mix?.id ?? "") + (coverArt ?? "")) { await load() }
    }

    private func photo(_ portrait: CoverPortrait) -> some View {
        FaceFilledPhoto(image: portrait.image, face: portrait.face, size: size, faceY: 0.42)
    }

    private func load() async {
        if let mix {
            let spec = MixCoverSpec(mix)
            if let art = await MixCoverArt.load(spec), !Task.isCancelled {
                if showsPhoto { portrait = art.portrait }
                tint = PageTint.tone(spec.accent(art))
                return
            }
        }
        guard let coverArt else { return }
        guard showsPhoto else { tint = await PageTint.load(coverArt); return }
        async let color = PageTint.load(coverArt)
        let found = await CoverPortraits.album(coverArt, subject: false)
        guard !Task.isCancelled else { return }
        tint = await color
        portrait = found
    }
}
