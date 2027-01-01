import SwiftUI
#if os(iOS)
import CoreImage
#endif

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// MARK: - Cross-platform aliases
//
// Aura's engine — the cache, the player, the typography — is shared verbatim between the
// iOS app and the Mac one. These aliases are what let it be: the handful of places that
// genuinely need a bitmap, a font or a screen say so once, here, instead of every shared
// file carrying its own `#if`.

#if canImport(UIKit)
typealias PlatformImage = UIImage
typealias PlatformFont = UIFont
#else
typealias PlatformImage = NSImage
typealias PlatformFont = NSFont
// The cover templates are drawn in UIKit's terms; on the Mac the same names are AppKit's,
// with the few calls AppKit spells differently given below.
typealias UIImage = NSImage
typealias UIColor = NSColor

extension NSImage {
    var cgImage: CGImage? { cgImage(forProposedRect: nil, context: nil, hints: nil) }

    convenience init(cgImage: CGImage) {
        self.init(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    /// Pixels and points are the same here: the size above is the bitmap's own.
    enum Orientation { case up }
    var scale: CGFloat { 1 }

    convenience init(cgImage: CGImage, scale: CGFloat, orientation: Orientation) {
        self.init(cgImage: cgImage)
    }
}

extension ImageRenderer {
    @MainActor var uiImage: NSImage? { nsImage }
}

extension Image {
    init(uiImage: NSImage) { self.init(nsImage: uiImage) }
}

extension Color {
    init(uiColor: NSColor) { self.init(nsColor: uiColor) }
}
#endif

extension PlatformImage {
    /// JPEG data, on either platform.
    ///
    /// `UIImage` hands this over directly; `NSImage` has no equivalent and has to be taken
    /// through a bitmap representation first, because it may be backed by anything at all —
    /// a PDF, a vector, several resolutions at once — rather than by pixels.
    func auraJPEGData(quality: CGFloat) -> Data? {
        #if canImport(UIKit)
        return jpegData(compressionQuality: quality)
        #else
        guard let tiff = tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: quality])
        #endif
    }
}

extension Image {
    /// `Image(uiImage:)` / `Image(nsImage:)`, spelled once.
    init(platformImage: PlatformImage) {
        #if canImport(UIKit)
        self.init(uiImage: platformImage)
        #else
        self.init(nsImage: platformImage)
        #endif
    }
}

/// What the artwork cache needs to know about the display: how many pixels a point is worth,
/// and how wide a full-width image can get.
///
/// Both are only ever used to pick a download size, so an approximation is fine — which is
/// just as well on the Mac, where a window can be dragged between screens of different
/// scales and there is no single right answer.
enum PlatformScreen {
    /// The window as the root laid it out, side column included. `UIScreen.main` keeps the
    /// closed screen's size on an unfolded iPhone Duo, which laid two covers across it.
    @MainActor
    @Observable
    final class Window {
        static let shared = Window()
        var size: CGSize?
        /// The side safe areas: an unfolded iPhone Duo's column of bars.
        var sides = EdgeInsets()
        /// The status bar's room, which an iPhone Duo gains as it unfolds.
        var top: CGFloat?
    }

    #if canImport(UIKit)
    @MainActor static var size: CGSize { Window.shared.size ?? UIScreen.main.bounds.size }
    /// What rows and grids have, clear of the side column.
    @MainActor static var contentWidth: CGFloat {
        size.width - Window.shared.sides.leading - Window.shared.sides.trailing
    }
    #endif

    static var scale: CGFloat {
        #if canImport(UIKit)
        return UIScreen.main.scale
        #else
        return NSScreen.main?.backingScaleFactor ?? 2
        #endif
    }

    /// Width to size a full-bleed image against. On the Mac this is the screen rather than
    /// the window: the window is resizable, and re-fetching artwork on every drag would be
    /// far worse than occasionally fetching one size larger than needed.
    static var width: CGFloat {
        #if canImport(UIKit)
        return UIScreen.main.bounds.width
        #else
        return NSScreen.main?.frame.width ?? 1440
        #endif
    }
}

// MARK: - Right to left

extension LayoutDirection {
    /// Turns a finger's sideways movement, always counted left to right, into SwiftUI's x,
    /// which counts from the leading side: right to left, a dragged view fled the finger.
    var sign: CGFloat { self == .rightToLeft ? -1 : 1 }
}

// MARK: - Scroll entrance

extension EnvironmentValues {
    /// Where rows leave at the top: the screen's edge on a tab's first page, the foot of
    /// the bar on a pushed one, whose back button and title stay put.
    @Entry var scrollEnterTop: CGFloat = 0
}

extension View {
    /// iOS 27 folds the bar away on a scroll down where it finds the screen short (an iPhone
    /// Duo): the back button and the page's name went with it, over an empty band.
    @ViewBuilder
    func auraBarStays() -> some View {
        #if os(iOS)
        if #available(iOS 27.0, *) {
            toolbarMinimizationBehavior(.never, for: .navigationBar)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// A pushed page's edges as a tab's: no system blur under the bar, the rows leaving
    /// just under it the way they leave Home at the top of the screen.
    @ViewBuilder
    func auraPageEdges() -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(true, for: .top)
                .auraBarStays()
                .modifier(PageBarFade())
        } else {
            modifier(PageBarFade())
        }
        #else
        self
        #endif
    }
}

#if os(iOS)
/// Rows leave under the page's bar. On an open iPhone Duo the clock and the back button share
/// one line, so the bar ends higher than it does elsewhere: the page starts there, and its
/// title was already fading at rest.
private struct PageBarFade: ViewModifier {
    @State private var start = CGFloat.infinity

    func body(content: Content) -> some View {
        content
            .environment(\.scrollEnterTop, min(TabChrome.pageBarBottom, start))
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { start = $0 }
    }
}
#endif

/// Each row of the sections it holds slides and fades in at the screen's edges, as the rows of
/// the other tabs do. Rebuilt section by section: wrapped whole, a section stops being one.
struct EnterRows<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ForEach(sections: content) { section in
            Section {
                ForEach(section.content) { $0.scrollEnter() }
            } header: {
                section.header
            } footer: {
                section.footer
            }
        }
    }
}


extension View {
    /// What comes in from the edge while scrolling rises twelve points as it fades in, and
    /// fades out the same way as it leaves.
    func scrollEnter() -> some View { modifier(ScrollEnter()) }
    /// Rows that skip the fade: in a list of thousands, each row's line toggling as it
    /// crossed the edges made the List rework its rows on every frame of a scroll.
    func withoutScrollEnter() -> some View { environment(\.scrollEnterApplied, true) }
}

private struct ScrollEnterApplied: EnvironmentKey { static let defaultValue = false }
private struct ScrollEnterCards: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Rows sit on grouped cards (Settings pages): the card fades with its row.
    var scrollEnterCards: Bool {
        get { self[ScrollEnterCards.self] }
        set { self[ScrollEnterCards.self] = newValue }
    }
}

private extension EnvironmentValues {
    var scrollEnterApplied: Bool {
        get { self[ScrollEnterApplied.self] }
        set { self[ScrollEnterApplied.self] = newValue }
    }
}

/// One per branch: nested, the offsets add up and the opacity squares, so the outermost wins.
///
/// Measured against the screen rather than with `scrollTransition`, which only knows a
/// `ScrollView`: inside a `List` it never reports a row as settled and left it invisible.
private struct ScrollEnter: ViewModifier {
    @Environment(\.scrollEnterApplied) private var applied
    @Environment(\.scrollEnterTop) private var top
    @Environment(\.scrollEnterCards) private var cards
    /// How much of the view is on screen, in twentieths, from either edge: 1 once it's in.
    @State private var shown: CGFloat = 1

    // No `if`: a conditional here hides the row's `listRowBackground` from its `List`,
    // which then paints the row its own black.
    func body(content: Content) -> some View {
        #if canImport(UIKit)
        content
            .opacity(applied ? 1 : shown)
            .offset(y: applied ? 0 : (1 - shown) * 12)
            .environment(\.scrollEnterApplied, true)
            .onGeometryChange(for: CGFloat.self) { proxy in
                let frame = proxy.frame(in: .global)
                let screen = PlatformScreen.size.height
                guard frame.height > 0 else { return 1 }
                // A third of the screen is enough: a long biography is never on it whole.
                let height = min(frame.height, screen / 3)
                let fromTop = (frame.maxY - top) / height
                let fromBottom = (screen - frame.minY) / height
                // Quantised, so a row deep in the screen never re-renders as it scrolls.
                return (min(max(min(fromTop, fromBottom), 0), 1) * 20).rounded() / 20
            } action: { if !applied { shown = $0 } }
            #if os(iOS)
            // A List draws its row lines itself, out of the row's fade: a row gone under the
            // bar left its line behind, stuck over the page. The line goes with its row.
            .background { if !applied { RowLineFade(shown: shown) } }
            // Last, both: set before the measuring, the List never hears of them.
            // And the arrow of a row that opens a page, the List's too.
            .navigationLinkIndicatorVisibility(applied || shown >= 1 ? .automatic : .hidden)
            // The card behind it too: the words went under the bar and left an empty card. Off
            // the cards, clear and never nil: nil is the List's own black, and it wins over
            // the clear a row asks for itself.
            .listRowBackground(cards ? (applied ? nil : Color.themeGroupedBg.opacity(shown)) : Color.clear)
            #endif
        #else
        content
        #endif
    }
}

#if os(iOS)
/// Fades a List's own lines around a row. Asked for with `listRowSeparator`, a line hidden
/// while its row crossed an edge was often never drawn again: the List reworks a row whose
/// traits change mid-scroll. The lines are views of their own, next to the rows: a row's is
/// the one lying on its bottom edge.
private struct RowLineFade: UIViewRepresentable {
    let shown: CGFloat

    func makeUIView(context: Context) -> UIView {
        let probe = UIView()
        probe.isUserInteractionEnabled = false
        return probe
    }

    func updateUIView(_ probe: UIView, context: Context) {
        var above = probe.superview
        while let view = above, !(view is UICollectionViewCell) { above = view.superview }
        guard let row = above, let list = row.superview else { return }
        for line in list.subviews where line.frame.height <= 1 && abs(line.frame.midY - row.frame.maxY) <= 1 {
            line.alpha = shown
        }
    }
}
#endif

#if canImport(UIKit)
/// UIKit's page greys, which tvOS does not have: the Apple TV app is dark only, so it takes
/// the canvas and card shades the phone uses in dark mode.
extension UIColor {
    #if os(tvOS)
    static var auraSystemBackground: UIColor { UIColor(red: 0x12 / 255, green: 0x12 / 255, blue: 0x12 / 255, alpha: 1) }
    static var auraSecondarySystemBackground: UIColor { UIColor(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255, alpha: 1) }
    static var auraSecondarySystemGroupedBackground: UIColor { auraSecondarySystemBackground }
    static var auraSystemGroupedBackground: UIColor { auraSystemBackground }
    #else
    static var auraSystemBackground: UIColor { .systemBackground }
    static var auraSecondarySystemBackground: UIColor { .secondarySystemBackground }
    static var auraSecondarySystemGroupedBackground: UIColor { .secondarySystemGroupedBackground }
    static var auraSystemGroupedBackground: UIColor { .systemGroupedBackground }
    #endif
}
#endif

#if os(iOS)
// MARK: - The iPhone app on a Mac

/// Keeps macOS from killing the iPhone app when it suspends it (0xDEAD10CC).
///
/// Core Image and Vision have Metal open a small database, `archiveUsage.db`, and hold a read
/// lock on its `lock.mdb` until the process ends. On a Mac that file sits in /var/folders,
/// outside the app's container, and Metal doesn't mark it as safe to suspend with, as it does
/// its other cache files. So any cover drawn or face looked for got the app killed the next
/// time it was suspended.
///
/// Closing any descriptor of a file drops every record lock the process holds on it (POSIX,
/// see fcntl(2)). The lock only tells other processes the database is in use, and no other
/// process uses this one: Metal carries on with it as before.
enum MetalArchiveLock {
    /// At launch: has Metal take the lock now rather than at the first cover, and drops it.
    /// Metal opens the database once per process, so it isn't taken again.
    static func dropEarly() {
        guard ProcessInfo.processInfo.isiOSAppOnMac else { return }
        Task.detached(priority: .utility) {
            _ = CIContext()
            drop()
        }
    }

    /// Drops the lock if Metal holds it.
    static func drop() {
        guard ProcessInfo.processInfo.isiOSAppOnMac else { return }
        var paths = Set<String>()
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        for descriptor in 0..<getdtablesize() where fcntl(descriptor, F_GETPATH, &buffer) == 0 {
            let path = String(cString: buffer)
            if path.hasSuffix("/com.apple.metal/archiveUsage.db/lock.mdb") { paths.insert(path) }
        }
        for path in paths {
            let descriptor = open(path, O_RDONLY | O_CLOEXEC)
            if descriptor >= 0 { close(descriptor) }
        }
    }
}
#endif
