#if os(iOS)
import SwiftUI
import AVFoundation
import LinkPresentation

/// Two short notes over the story's music: rising when an answer is right, falling when
/// not. Made here rather than shipped as files.
@MainActor
enum WrappedChime {
    private static let engine = AVAudioEngine()
    private static let node = AVAudioPlayerNode()
    private static let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private static var wired = false

    static func play(right: Bool) {
        if !wired {
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            wired = true
        }
        if !engine.isRunning {
            do { try engine.start() } catch {
                AppLogger.shared.log("⚠️ Wrapped chime: \(error.localizedDescription)", level: .debug)
                return
            }
        }
        let notes: [(Double, Double)] = right ? [(880, 0.09), (1319, 0.18)] : [(247, 0.12), (185, 0.24)]
        guard let buffer = tone(notes, warm: !right) else { return }
        node.scheduleBuffer(buffer, at: nil, options: .interrupts)
        node.play()
    }

    private static func tone(_ notes: [(frequency: Double, length: Double)], warm: Bool) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let counts = notes.map { Int($0.length * rate) }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(counts.reduce(0, +))),
              let out = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = buffer.frameCapacity
        var start = 0
        for (note, count) in zip(notes, counts) {
            for k in 0..<count {
                let t = Double(k) / rate
                // A quick attack and a bell's fall; the wrong one a little rounder.
                let envelope = min(1, t * 300) * exp(-t * (warm ? 10 : 16))
                var wave = sin(2 * .pi * note.frequency * t)
                if warm { wave = 0.75 * wave + 0.25 * sin(4 * .pi * note.frequency * t) }
                out[start + k] = Float(wave * envelope * 0.3)
            }
            start += count
        }
        return buffer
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
            .offset(x: out ? size * 0.34 : 0)
            // The sleeve stays put: moved left, it left the screen on a left-aligned slide.
            sleeve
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
    let period: WrappedPeriod
    let close: () -> Void
    @State private var line = 0
    @State private var sweep = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let lines: [LocalizedStringKey] = [
        "Counting your minutes…", "Finding your number one…", "Judging your taste, gently…", "Rewinding your year…"
    ]
    private var isYear: Bool { if case .year = period { true } else { false } }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color(white: 0.07).ignoresSafeArea()
            AuraMeshView(left: [0.08, 0.95, 0.62], right: [0.83, 0.55, 0.02]).opacity(0.6).ignoresSafeArea()
            LinearGradient(colors: [.clear, Color(white: 0.07)], startPoint: .center, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 8) {
                Spacer(minLength: 0)
                Text(isYear ? "Your year in music" : "Your month in music").font(WrappedFont.lead)
                Text(verbatim: period.coverLabel).font(WrappedFont.title(150)).textCase(.uppercase)
                    .lineLimit(1).minimumScaleFactor(0.3)
                Text(Self.lines[line]).font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
                    .id(line)
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
                // Not a percentage, which nothing here knows: a light running along a line.
                GeometryReader { geo in
                    Capsule().fill(.white.opacity(0.15))
                        .overlay(alignment: .leading) {
                            Capsule().fill(.white).frame(width: geo.size.width * 0.28)
                                .offset(x: sweep ? geo.size.width * 0.72 : 0)
                        }
                        .clipShape(Capsule())
                }
                .frame(height: 4)
                .padding(.top, 10)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 24).padding(.bottom, 34)
            Button(action: close) {
                Image(systemName: "xmark").font(.title3.weight(.semibold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Close")
            .padding(.trailing, 12).padding(.top, 34)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { sweep = true }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.8))
                withAnimation(.easeOut(duration: 0.4)) { line = (line + 1) % Self.lines.count }
            }
        }
    }
}

/// The share sheet over a see-through screen of its own. Some activities (Messages, Save to
/// Files) end by dismissing whatever presented them: from a ShareLink that was the story's
/// cover, and the Wrapped closed after every share.
@MainActor enum StoryShare {
    static func present(_ items: [Any]) {
        // A picture goes with its own preview: bare, the sheet headed it with the app's icon.
        let items = items.map { item -> Any in (item as? UIImage).map(PictureShareItem.init) ?? item }
        guard let root = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else { return }
        var top = root
        while let next = top.presentedViewController { top = next }
        let holder = UIViewController()
        holder.view.backgroundColor = .clear
        holder.modalPresentationStyle = .overFullScreen
        top.present(holder, animated: false) {
            let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = holder.view
            sheet.popoverPresentationController?.sourceRect = CGRect(x: holder.view.bounds.midX,
                                                                     y: holder.view.bounds.maxY - 90, width: 1, height: 1)
            // Whatever the activity did, only the see-through screen goes.
            sheet.completionWithItemsHandler = { _, _, _, _ in
                holder.presentingViewController?.dismiss(animated: false)
            }
            holder.present(sheet, animated: true)
        }
    }
}

/// A picture to share, heading the share sheet with itself rather than with the app's icon.
final class PictureShareItem: NSObject, UIActivityItemSource {
    private let image: UIImage

    init(_ image: UIImage) { self.image = image }

    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { image }

    func activityViewController(_ controller: UIActivityViewController,
                                itemForActivityType activityType: UIActivity.ActivityType?) -> Any? { image }

    func activityViewControllerLinkMetadata(_ controller: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = "Aura"
        metadata.imageProvider = NSItemProvider(object: image)
        metadata.iconProvider = NSItemProvider(object: image)
        return metadata
    }
}

/// What a screenshot of the story turns up: the same slide without the bar, to share or keep.
struct CleanShot: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct CleanShotSheet: View {
    let image: UIImage

    var body: some View {
        VStack(spacing: 20) {
            Text("Share a clean version")
                .font(.headline)
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .shadow(color: .black.opacity(0.4), radius: 16, y: 6)
                .frame(maxHeight: .infinity)
            HStack(spacing: 12) {
                Button { Task { await CoverArtSaver.save(image) } } label: {
                    Label("Save", systemImage: "square.and.arrow.down")
                        .font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(.white.opacity(0.14), in: Capsule())
                }
                Button { StoryShare.present([image]) } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .font(.headline).foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(.white, in: Capsule())
                }
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 12)
        .presentationDetents([.fraction(0.72)])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }
}

/// A genre's name over a bar as long as its share, growing in after `delay`.
struct GenreBar: View {
    let name: String
    let label: String
    /// Against the longest bar, which runs the full width.
    let fraction: Double
    let tint: Color
    let delay: Double
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: name).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 8)
                Text(verbatim: label).font(WrappedFont.title(24)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.75))
            }
            GeometryReader { geo in
                Capsule().fill(.white.opacity(0.12))
                    .overlay(alignment: .leading) {
                        Capsule().fill(tint)
                            .frame(width: grown || reduceMotion
                                   ? max(10, geo.size.width * min(1, fraction)) : 10)
                    }
            }
            .frame(height: 10)
        }
        .opacity(grown || reduceMotion ? 1 : 0)
        .onAppear {
            withAnimation(.spring(response: 0.9, dampingFraction: 0.85).delay(delay)) { grown = true }
        }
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
