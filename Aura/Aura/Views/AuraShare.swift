#if os(iOS)
import SwiftUI
import AVFoundation

// MARK: - The aura in a link

/// A listener's aura, small enough to travel in a link: its colours, its hours, and the
/// artists and genres two listeners compare. aura.adrbn.dev/aura/ draws it from the link.
struct AuraPrint: Codable, Hashable, Identifiable {
    var t: String          // the period, "2026"
    var h: [Double]        // hues, 0…1
    var w: [Double]        // their weights
    var hrs: Int
    var a: [String]        // top artists, up to 10
    var g: [String]        // top genres, up to 5

    var id: String { encoded }

    init(stats: ListeningStats) {
        let hues = AuraGlow.hues(for: stats.topGenres)
        t = stats.period.title
        h = hues.map { ($0.hue * 1000).rounded() / 1000 }
        w = hues.map { ($0.weight * 100).rounded() / 100 }
        hrs = stats.totalMinutes / 60
        a = stats.topArtists.prefix(10).map(\.name)
        g = stats.topGenres.prefix(5).map(\.name)
    }

    static let site = "https://aura.adrbn.dev/aura/"

    var encoded: String {
        let data = (try? JSONEncoder().encode(self)) ?? Data()
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    var link: URL { URL(string: Self.site + "#" + encoded)! }

    /// Both auras on one page, mine first.
    static func link(_ mine: AuraPrint, _ theirs: AuraPrint) -> URL {
        URL(string: site + "#" + mine.encoded + "." + theirs.encoded)!
    }

    static func decode(_ text: some StringProtocol) -> AuraPrint? {
        var base = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base += String(repeating: "=", count: (4 - base.count % 4) % 4)
        guard let data = Data(base64Encoded: base) else { return nil }
        return try? JSONDecoder().decode(AuraPrint.self, from: data)
    }

    /// Hues heaviest first; the Wrapped blue when there are no genres.
    var hues: [Double] {
        let sorted = zip(h, w).sorted { $0.1 > $1.1 }.map(\.0)
        return sorted.isEmpty ? [0.62] : sorted
    }

    var dominant: Double { hues[0] }

    /// Shared artists in this listener's order.
    func shared(with other: AuraPrint) -> [String] {
        let theirs = Set(other.a.map { $0.lowercased() })
        return a.filter { theirs.contains($0.lowercased()) }
    }

    /// 0–100: artists count most, then genres, then how close the two colours sit.
    /// aura.adrbn.dev/aura/ computes the same.
    static func match(_ x: AuraPrint, _ y: AuraPrint) -> Int {
        func overlap(_ l: [String], _ r: [String]) -> Double {
            let a = Set(l.map { $0.lowercased() }), b = Set(r.map { $0.lowercased() })
            return Double(a.intersection(b).count) / Double(max(1, min(a.count, b.count)))
        }
        let gap = abs(x.dominant - y.dominant)
        let hue = 1 - min(gap, 1 - gap) * 2
        return Int((100 * (0.55 * overlap(x.a, y.a) + 0.3 * overlap(x.g, y.g) + 0.15 * hue)).rounded())
    }

    private static let mineKey = "myAuraPrint"

    /// The last year this listener opened in Wrapped, else this year from the play log.
    static var mine: AuraPrint {
        get {
            if let text = UserDefaults.standard.string(forKey: mineKey), let saved = decode(text) { return saved }
            return AuraPrint(stats: ListeningStats.compute(from: PlayHistory.shared.allPlays(serverId: ServerManager.shared.currentServer?.id.uuidString), period: .currentYear))
        }
        set { UserDefaults.standard.set(newValue.encoded, forKey: mineKey) }
    }
}

/// The friend's aura an aura://compare link brought in, shown over everything.
@Observable final class AuraCompare {
    static let shared = AuraCompare()
    var friend: AuraPrint?
}

// MARK: - The mesh

/// Colours drifting as a mesh. One aura fills both sides; two meet in the middle.
/// It loops every `loop` seconds, so the video ends where it starts.
struct AuraMeshView: View {
    let left: [Double]
    let right: [Double]
    var time: Double? = nil
    var paused = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let loop = 6.0

    var body: some View {
        if let time {
            mesh(time)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || paused)) { context in
                mesh(reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    private func mesh(_ t: Double) -> MeshGradient {
        let p = t / Self.loop * 2 * .pi
        let d = { (k: Double, phase: Double, amount: Double) in Float(sin(p * k + phase) * amount) }
        let l = column(left), r = column(right)
        let m = (0..<3).map { l[$0].mix(with: r[$0], by: 0.5) }
        return MeshGradient(width: 3, height: 3, points: [
            [0, 0], [0.5 + d(1, 0.3, 0.15), 0], [1, 0],
            [0, 0.5 + d(1, 1.1, 0.12)], [0.5 + d(1, 2, 0.15), 0.5 + d(2, 0.7, 0.1)], [1, 0.5 + d(1, 2.6, 0.12)],
            [0, 1], [0.5 + d(1, 4, 0.15), 1], [1, 1]
        ], colors: [
            l[0], m[0], r[0],
            l[1], m[1].mix(with: .white, by: 0.2), r[1],
            l[2], m[2], r[2]
        ])
    }

    /// Top to bottom: the main hue, the second, the third darkened so text reads on it.
    private func column(_ hues: [Double]) -> [Color] {
        let list = hues.isEmpty ? [0.62] : hues
        return (0..<3).map { i in
            let color = Color(hue: list[i % list.count], saturation: 0.8, brightness: 0.95)
            return i == 2 ? color.mix(with: .black, by: 0.35) : color
        }
    }
}

// MARK: - The card

/// The 9:16 card shared as a still or a looping video.
struct AuraShareCard: View {
    let print: AuraPrint
    var time: Double? = nil

    static let size = CGSize(width: 360, height: 640)

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            AuraMeshView(left: print.hues, right: print.hues.reversed(), time: time)
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 14) {
                Text("Your \(print.t) Wrapped").font(.subheadline.weight(.semibold)).opacity(0.85)
                Text(AuraGlow.name(for: print.dominant))
                    .font(AppTypography.display(64, relativeTo: .largeTitle))
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text(verbatim: print.g.prefix(3).joined(separator: ", "))
                    .font(.headline).opacity(0.9).lineLimit(2)
                Spacer(minLength: 0)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Top Artists").font(.caption.weight(.semibold)).opacity(0.7)
                        ForEach(print.a.prefix(3), id: \.self) {
                            Text(verbatim: $0).font(.headline).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 12)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(verbatim: "\(print.hrs)").font(AppTypography.display(44, relativeTo: .largeTitle))
                        Text("Hours").font(.caption.weight(.semibold)).opacity(0.7)
                    }
                }
                Text(verbatim: "aura.adrbn.dev").font(.caption.weight(.bold)).opacity(0.6)
            }
            .padding(28)
            .padding(.top, 20)
        }
        .foregroundStyle(.white)
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - The video

/// One loop of the card's mesh, 1080×1920 at 30 fps, as an MP4 for stories.
@MainActor enum AuraVideo {
    enum Failure: Error { case frame }

    static func make(_ print: AuraPrint) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Aura \(print.t).mp4")
        try? FileManager.default.removeItem(at: url)
        let (width, height, fps) = (1080, 1920, 30)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height
        ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        for i in 0..<Int(AuraMeshView.loop) * fps {
            let renderer = ImageRenderer(content: AuraShareCard(print: print, time: Double(i) / Double(fps)))
            renderer.scale = CGFloat(width) / AuraShareCard.size.width
            var buffer: CVPixelBuffer?
            guard let image = renderer.cgImage, let pool = adaptor.pixelBufferPool,
                  CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else {
                writer.cancelWriting(); throw Failure.frame
            }
            CVPixelBufferLockBaseAddress(buffer, [])
            let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                    bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            CVPixelBufferUnlockBaseAddress(buffer, [])
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(i), timescale: Int32(fps)))
            await Task.yield()
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure.frame }
        return url
    }
}

// MARK: - Sheets

/// The card, its video and its link.
struct AuraShareSheet: View {
    let print: AuraPrint
    @State private var video: URL?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            AuraMeshView(left: print.hues, right: print.hues).ignoresSafeArea()
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 24) {
                Text("Your Aura").font(AppTypography.display(34, relativeTo: .largeTitle))
                    .padding(.top, 36)
                Text("Send the link: a friend opens it and sees how your auras match")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                GeometryReader { geo in
                    let scale = min(geo.size.width / AuraShareCard.size.width, geo.size.height / AuraShareCard.size.height)
                    AuraShareCard(print: print)
                        .scaleEffect(scale)
                        .frame(width: AuraShareCard.size.width * scale, height: AuraShareCard.size.height * scale)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                HStack(spacing: 12) {
                    Group {
                        if let video {
                            ShareLink(item: video) {
                                Label("Video", systemImage: "play.rectangle.fill")
                                    .frame(maxWidth: .infinity).padding(.vertical, 15)
                                    .background(.white, in: Capsule())
                            }
                        } else {
                            ProgressView().tint(.black)
                                .frame(maxWidth: .infinity).padding(.vertical, 15)
                                .background(.white.opacity(0.6), in: Capsule())
                        }
                    }
                    .foregroundStyle(.black)
                    ShareLink(item: print.link, message: Text("Compare your music with mine")) {
                        Label("Compare", systemImage: "person.2.fill")
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                            .background(.white.opacity(0.18), in: Capsule())
                    }
                }
                .font(.headline).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 24).padding(.bottom, 16)
        }
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .task {
            do { video = try await AuraVideo.make(print) } catch {
                AppLogger.shared.log("🎨 Aura video failed: \(error)")
            }
        }
    }
}

/// A friend's aura against this listener's.
struct AuraCompareView: View {
    let theirs: AuraPrint
    @State private var mine = AuraPrint.mine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let score = AuraPrint.match(mine, theirs)
        let shared = mine.shared(with: theirs)
        ZStack {
            AuraMeshView(left: mine.hues, right: theirs.hues).ignoresSafeArea()
            Color.black.opacity(0.2).ignoresSafeArea()
            VStack(spacing: 16) {
                Spacer()
                Text("\(score)% match").font(AppTypography.display(64, relativeTo: .largeTitle))
                    .lineLimit(1).minimumScaleFactor(0.5)
                HStack(spacing: 10) {
                    Text(AuraGlow.name(for: mine.dominant))
                    Text(verbatim: "×").opacity(0.6)
                    Text(AuraGlow.name(for: theirs.dominant))
                }
                .font(.title2.weight(.semibold))
                if !shared.isEmpty {
                    VStack(spacing: 6) {
                        Text("In common").font(.subheadline.weight(.semibold)).opacity(0.75)
                        Text(verbatim: shared.prefix(5).formatted(.list(type: .and)))
                            .font(.headline).multilineTextAlignment(.center)
                    }
                    .padding(.top, 8)
                }
                Spacer()
                ShareLink(item: AuraPrint.link(mine, theirs)) {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .font(.headline).foregroundStyle(.black)
                        .frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(.white, in: Capsule())
                }
                Button("Close") { dismiss() }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 28).padding(.bottom, 12)
        }
        .preferredColorScheme(.dark)
    }
}
#endif
