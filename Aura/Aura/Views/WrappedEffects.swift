#if os(iOS)
import SwiftUI

/// Paper confetti thrown up from the middle and falling away, each time `trigger` changes.
struct ConfettiBurst: View {
    let trigger: Int
    var colors: [Color] = [.pink, .yellow, .mint, .cyan, .orange, .purple, .white]
    @State private var start: Date?
    @State private var pieces: [Piece] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Piece {
        let x, vx, vy, spin, size: Double
        let color: Color
        let round: Bool
    }

    var body: some View {
        TimelineView(.animation(paused: start == nil)) { context in
            Canvas { canvas, size in
                guard let start else { return }
                let t = context.date.timeIntervalSince(start)
                for p in pieces {
                    var c = canvas
                    c.opacity = max(0, 1 - t / 2.6)
                    c.translateBy(x: size.width * p.x + p.vx * t, y: size.height * 0.4 + p.vy * t + 560 * t * t)
                    c.rotate(by: .radians(p.spin * t))
                    let r = CGRect(x: -p.size / 2, y: -p.size / 4, width: p.size, height: p.size / 2)
                    c.fill(p.round ? Path(ellipseIn: r) : Path(r), with: .color(p.color))
                }
            }
        }
        .allowsHitTesting(false)
        .onChange(of: trigger) { fire() }
    }

    private func fire() {
        guard !reduceMotion else { return }
        pieces = (0..<110).map { _ in
            Piece(x: .random(in: 0.3...0.7), vx: .random(in: -280...280), vy: .random(in: -820 ... -280),
                  spin: .random(in: -9...9), size: .random(in: 8...15),
                  color: colors.randomElement() ?? .white, round: .random())
        }
        let mine = Date()
        start = mine
        Task {
            try? await Task.sleep(for: .seconds(2.8))
            if start == mine { start = nil }
        }
    }
}

/// The album's sleeve with its record sliding out and turning, as long as the slide shows.
struct VinylReveal: View {
    let image: UIImage?
    let size: CGFloat
    @State private var out = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            TimelineView(.animation(paused: reduceMotion)) { context in
                let degrees = context.date.timeIntervalSinceReferenceDate * 120
                record.rotationEffect(.degrees(degrees.truncatingRemainder(dividingBy: 360)))
            }
            .frame(width: size * 0.94, height: size * 0.94)
            .offset(x: out ? size * 0.3 : 0)
            sleeve
                .offset(x: out ? -size * 0.16 : 0)
        }
        .onAppear { withAnimation(.spring(response: 1, dampingFraction: 0.82).delay(0.35)) { out = true } }
    }

    private var sleeve: some View {
        cover
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.025))
            .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
    }

    private var record: some View {
        ZStack {
            Circle().fill(Color(white: 0.05))
            ForEach(0..<9, id: \.self) { i in
                Circle().stroke(.white.opacity(i % 2 == 0 ? 0.07 : 0.03), lineWidth: 1)
                    .padding(size * (0.05 + Double(i) * 0.03))
            }
            // The light catching the grooves.
            Circle().fill(AngularGradient(colors: [.clear, .white.opacity(0.12), .clear, .white.opacity(0.08), .clear],
                                          center: .center))
            cover.frame(width: size * 0.34, height: size * 0.34).clipShape(Circle())
            Circle().fill(Color(white: 0.07)).frame(width: size * 0.03)
        }
        .shadow(color: .black.opacity(0.5), radius: 14, y: 8)
    }

    @ViewBuilder private var cover: some View {
        if let image { Image(uiImage: image).resizable().aspectRatio(contentMode: .fill) }
        else { Color.white.opacity(0.1) }
    }
}

/// What the story shows while the year is still being added up.
struct WrappedStoryLoading: View {
    let close: () -> Void
    @State private var glow = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color(white: 0.07).ignoresSafeArea()
            VStack(spacing: 22) {
                Image("LaunchGlyph").resizable().scaledToFit().frame(width: 64, height: 64)
                    .scaleEffect(glow ? 1.08 : 0.94)
                    .opacity(glow ? 1 : 0.6)
                ProgressView().tint(.white)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Button(action: close) {
                Image(systemName: "xmark").font(.body.weight(.semibold)).foregroundStyle(.white)
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("Close")
            .padding(.trailing, 16).padding(.top, 8)
        }
        .preferredColorScheme(.dark)
        .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever()) { glow = true } }
    }
}

/// Small bars dancing, for the song playing.
struct EqualizerBars: View {
    var color: Color = .white
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule().fill(color)
                        .frame(width: 3, height: 5 + 9 * abs(sin(t * (5 + Double(i) * 1.7) + Double(i))))
                }
            }
            .frame(height: 14, alignment: .bottom)
        }
    }
}
#endif
