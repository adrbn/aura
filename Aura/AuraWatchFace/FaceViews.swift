import SwiftUI
import WidgetKit

/// The song's cover, or the app's glyph when there is none to show.
struct FaceCover: View {
    let face: WatchFace?
    /// The glyph's height as a share of the space.
    var glyph = 0.5

    var body: some View {
        if let data = face?.cover, let image = UIImage(data: data) {
            Image(uiImage: image).resizable()
                // A one-colour face draws a plain photo as a flat shape: this keeps its lights and darks.
                .widgetAccentedRenderingMode(.desaturated)
                .scaledToFill()
        } else {
            GeometryReader { proxy in
                let height = min(proxy.size.width, proxy.size.height) * glyph
                WatchGlyph()
                    .frame(width: height * 0.873, height: height)
                    // A triangle looks centred a little right of its middle.
                    .position(x: proxy.size.width / 2 + height * 0.05, y: proxy.size.height / 2)
            }
        }
    }
}

/// The song's progress: it runs by itself between two updates, and stands still when paused.
struct FaceProgress<Label: View>: View {
    let face: WatchFace
    @ViewBuilder let label: Label

    var body: some View {
        if face.isPlaying, face.end > face.start {
            ProgressView(timerInterval: face.start...face.end, countsDown: false,
                         label: { EmptyView() }, currentValueLabel: { label })
        } else {
            ProgressView(value: face.fraction, label: { EmptyView() }, currentValueLabel: { label })
        }
    }
}

/// The round place on a face: the cover in a ring that fills with the song.
struct FaceRound: View {
    let face: WatchFace?

    var body: some View {
        if let face {
            FaceProgress(face: face) { FaceCover(face: face).clipShape(Circle()) }
                .progressViewStyle(.circular)
                .tint(.white)
        } else {
            FaceCover(face: nil)
        }
    }
}

/// The wide place on a face, and the card in the Smart Stack.
struct FaceCard: View {
    let face: WatchFace?

    var body: some View {
        HStack(spacing: 8) {
            FaceCover(face: face)
                .frame(width: 48, height: 48)
                .background(.white.opacity(face?.cover == nil ? 0.14 : 0))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                if let face {
                    Text(verbatim: face.title).font(.headline).lineLimit(2).minimumScaleFactor(0.7)
                    Text(verbatim: face.artist).font(.footnote).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    FaceProgress(face: face) { EmptyView() }
                        .progressViewStyle(.linear)
                        .tint(.white)
                        .padding(.top, 3)
                } else {
                    Text(verbatim: "Aura").font(.headline)
                    Text("Open Aura").font(.footnote).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
