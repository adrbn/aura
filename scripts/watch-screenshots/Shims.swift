import AppKit
import SwiftUI

// Stand-ins that let the watch app's own pages compile and draw on a Mac. Only what the Mac
// lacks is replaced: WatchConnectivity (the model), UIKit's image, the Crown's volume control,
// and the look watchOS gives a List and a Button. The pages themselves are the real files.

typealias UIImage = NSImage

extension Image {
    init(uiImage: NSImage) { self.init(nsImage: uiImage) }
}

/// SF Compact, the watch's typeface, at the watch's sizes: the pages' text styles are
/// rewritten to this before compiling (see watch-screenshots.sh). It's a private system face,
/// so it's read from its file and given its weight on the variable font's axis.
func compact(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Font {
    let axis = 0x7767_6874 // 'wght'
    let value: Double = switch weight {
    case .medium: 510
    case .semibold: 590
    case .bold: 700
    default: 400
    }
    guard let face = compactFace else { return .system(size: size, weight: .init(weight)) }
    let weighted = CTFontDescriptorCreateCopyWithAttributes(
        face, [kCTFontVariationAttribute: [axis: value]] as CFDictionary)
    return Font(CTFontCreateWithFontDescriptor(weighted, size, nil))
}

private let compactFace: CTFontDescriptor? = {
    let url = URL(fileURLWithPath: "/System/Library/Fonts/SFCompact.ttf") as CFURL
    return (CTFontManagerCreateFontDescriptorsFromURL(url) as? [CTFontDescriptor])?.first
}()

private extension Font.Weight {
    init(_ weight: NSFont.Weight) {
        self = switch weight {
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        default: .regular
        }
    }
}

@MainActor
@Observable
final class WatchModel {
    var state: WatchNowPlaying?
    var artwork: NSImage?
    var isReachable = true
    var isAlone = false
    var tone = WatchTone()
    var songDirection = 1
    var path: [WatchRoute] = []
    var isSwiping = false
    var shelf: WatchShelf?
    var listings: [WatchItem: WatchListing] = [:]
    var searches: [String: WatchSearchResults] = [:]
    var covers: [String: NSImage] = [:]

    init(state: WatchNowPlaying?, artwork: NSImage?, tone: WatchTone = WatchTone()) {
        self.state = state
        self.artwork = artwork
        self.tone = tone
    }

    func play(_ item: WatchItem, index: Int = 0, shuffled: Bool = false) {}
    func loadShelf() async -> Bool { true }
    func open(_ item: WatchItem) async -> Bool { true }
    func search(_ query: String) async -> Bool { true }
    func loadCover(_ id: String) async {}
    var offline: [WatchOffline.Collection] = []
    var offlineFiles: [String: String] = [:]
    var isLocal: Bool { false }
    func collection(_ item: WatchItem) -> WatchOffline.Collection? { offline.first { $0.item == item } }
    func arrived(_ collection: WatchOffline.Collection) -> Int {
        collection.songs.filter { offlineFiles[$0.id] != nil }.count
    }
    func isOnWatch(_ song: WatchItem) -> Bool { offlineFiles[song.id] != nil }
    /// 7.6 MB a song.
    func size(of songs: [WatchItem]?) -> String {
        let count = songs.map { Set($0.map(\.id)).filter { offlineFiles[$0] != nil }.count } ?? offlineFiles.count
        return Int64(count * 7_600_000).formatted(.byteCount(style: .file))
    }
    func keep(_ item: WatchItem, songs: [WatchItem]) {}
    var awaited: WatchItem?
    func playHere(_ song: WatchItem) {}
    func prepareHere(_ song: WatchItem) async {}
    func remove(_ item: WatchItem) {}
    func playOffline(_ item: WatchItem, index: Int = 0, shuffled: Bool = false) {}

    var accent: Color {
        let rgb = state?.accent ?? [1, 1, 1]
        return Color(red: rgb[0], green: rgb[1], blue: rgb[2])
    }

    var accentInk: Color { WatchNowPlaying.isPale(state?.accent ?? [1, 1, 1]) ? .black : .white }

    func send(_ command: WatchCommand) {}
    func ask<Answer>(_ request: WatchRequest) async -> Answer? { nil }
    func refresh() {}
}

/// Vavin, the phone's display face, read from the repo as the watch reads it from its bundle.
func registerVavin(root: String) {
    let url = URL(fileURLWithPath: root + "/Aura/Aura/VavinCondensed-Bold-Latin.ttf") as CFURL
    CTFontManagerRegisterFontsForURL(url, .process, nil)
}

// The watch-only calls the pages make (AuraWatch/WatchChrome.swift), drawn as a watch draws them.

extension View {
    /// The watch lays it as the navigation container's background; the screen frame in
    /// main.swift draws it.
    func screenBackdrop() -> some View { self }

    /// Liquid Glass doesn't draw off-screen: a pale disc with a bright rim stands in.
    func harnessGlass<S: Shape>(in shape: S) -> some View {
        background(shape.fill(.white.opacity(0.14)))
            .overlay(shape.stroke(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.08)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
    }

    /// A toolbar item, drawn by the screen frame in main.swift beside the clock.
    func volumeCorner(_ shown: Bool, tint: Color, local: Bool = false) -> some View { self }

    /// Also a toolbar item, drawn by the screen frame.
    func searchCorner(submit: @escaping (String) -> Void) -> some View { self }
    func edgeBack(hasCorner: Bool) -> some View { self }
    func libraryCorner(_ shown: Bool, open: @escaping () -> Void) -> some View { self }

    func primaryAction() -> some View { self }

    func lyricCrown(_ line: Binding<Double>, lines: Int, isActive: Bool = true,
                    turned: @escaping (Double) -> Void, idle: @escaping () -> Void) -> some View { self }
}

/// A prominent glass button: a capsule in the tint.
struct HarnessProminent: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .padding(.vertical, 11)
            .background(Capsule().fill(tint))
    }
}

/// A glass button: a capsule of pale glass.
struct HarnessGlassButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .padding(.vertical, 11)
            .padding(.horizontal, 12)
            .harnessGlass(in: Capsule())
    }
}

/// A lazy stack draws nothing off screen; the Mac draws it whole.
struct LazyVStack<Content: View>: View {
    let alignment: HorizontalAlignment
    let spacing: CGFloat?
    let content: Content

    init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.alignment = alignment
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: alignment, spacing: spacing) { content }
    }
}

/// The Crown's volume control as watchOS draws it: a speaker in a thin ring.
struct CompanionVolume: View {
    let tint: Color
    let isFocused: Bool

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.25), lineWidth: 2)
            Circle().trim(from: 0, to: 0.6).rotation(.degrees(-90))
                .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            Image(systemName: "speaker.wave.2.fill").font(compact(11)).foregroundStyle(.white)
        }
        .padding(3)
    }
}

/// A scroll view shown at its top, as a page is when it opens.
struct ScrollView<Content: View>: View {
    var axis = Axis.vertical
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    init(_ axis: Axis, @ViewBuilder content: () -> Content) {
        self.axis = axis
        self.content = content()
    }

    var body: some View {
        if axis == .horizontal {
            Color.clear.overlay(alignment: .leading) { content.fixedSize() }
        } else {
            vertical
        }
    }

    private var vertical: some View {
        // Runs on under the display's foot, as a watch's scroll view does.
        Color.clear.overlay(alignment: .top) {
            content.fixedSize(horizontal: false, vertical: true)
        }
        .ignoresSafeArea(edges: .bottom)
    }
}

/// WatchKit's device, for the one thing the pages ask of it: the display's size — here the
/// 46 mm watch's, as main.swift draws it.
struct WKInterfaceDevice {
    static func current() -> WKInterfaceDevice { WKInterfaceDevice() }
    var screenBounds: CGRect { CGRect(x: 0, y: 0, width: 208, height: 248) }
    enum Haptic { case click, success, failure }
    func play(_ haptic: Haptic) {}
}

/// The two progress views watchOS draws in a widget.
struct HarnessRing: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.currentValueLabel
            .padding(5)
            .overlay {
                ZStack {
                    Circle().stroke(.white.opacity(0.25), lineWidth: 3.5)
                    Circle().trim(from: 0, to: configuration.fractionCompleted ?? 0)
                        .stroke(.white, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .padding(1.75)
            }
    }
}

struct HarnessBar: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        Capsule().fill(.white.opacity(0.25)).frame(height: 4).overlay(alignment: .leading) {
            GeometryReader { proxy in
                Capsule().fill(.white).frame(width: proxy.size.width * (configuration.fractionCompleted ?? 0))
            }
        }
    }
}
