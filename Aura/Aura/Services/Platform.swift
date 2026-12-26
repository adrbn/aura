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

// MARK: - Scroll entrance

extension View {
    /// What comes in from the edge while scrolling rises twelve points as it fades in, and
    /// fades out the same way as it leaves.
    func scrollEnter() -> some View { modifier(ScrollEnter()) }
}

private struct ScrollEnterApplied: EnvironmentKey { static let defaultValue = false }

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
                let screen = UIScreen.main.bounds.height
                guard frame.height > 0 else { return 1 }
                let fromTop = frame.maxY / frame.height
                let fromBottom = (screen - frame.minY) / frame.height
                // Quantised, so a row deep in the screen never re-renders as it scrolls.
                return (min(max(min(fromTop, fromBottom), 0), 1) * 20).rounded() / 20
            } action: { if !applied { shown = $0 } }
        #else
        content
        #endif
    }
}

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
