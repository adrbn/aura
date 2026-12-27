import SwiftUI
import WidgetKit

/// The song as the watch face and the Smart Stack show it: written by the watch app, read by
/// its widget, in the App Group they share.
struct WatchFace: Codable, Equatable {
    var songId: String
    var title: String
    var artist: String
    var isPlaying: Bool
    /// When the song began and when it ends, played straight through from where it was at `at`.
    var start: Date
    var end: Date
    var at: Date
    /// A small JPEG.
    var cover: Data?

    /// How far a paused song had got.
    var fraction: Double {
        let length = end.timeIntervalSince(start)
        return length > 0 ? min(1, max(0, at.timeIntervalSince(start) / length)) : 0
    }

    /// From then on the face says Aura rather than a song that may be over: the next one
    /// reaches it when the phone can wake the watch, which it isn't always allowed to.
    var expires: Date { isPlaying ? end : at.addingTimeInterval(1800) }

    /// The same thing on screen: a player's clock strays a little without anything to redraw.
    func looksLike(_ other: WatchFace) -> Bool {
        songId == other.songId && isPlaying == other.isPlaying && title == other.title && artist == other.artist
            && (cover == nil) == (other.cover == nil) && abs(end.timeIntervalSince(other.end)) < 2
            && (isPlaying || abs(fraction - other.fraction) < 0.02)
    }

    private static let key = "watch_face_v1"

    /// The phone's group id, which both carry in front of their own.
    private static var shared: UserDefaults? {
        guard let id = Bundle.main.bundleIdentifier, let own = id.range(of: ".watchkitapp") else { return nil }
        return UserDefaults(suiteName: "group." + id[..<own.lowerBound])
    }

    static var current: WatchFace? {
        shared?.data(forKey: key).flatMap { try? JSONDecoder().decode(WatchFace.self, from: $0) }
    }

    static func save(_ face: WatchFace?) {
        shared?.set(face.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// The app icon's play glyph, path for path from AppIcon.icon/Assets/play_glyph.svg — the
/// phone's `AppIconGlyph`, which the watch targets don't compile.
struct WatchGlyph: Shape {
    func path(in r: CGRect) -> Path {
        let ox = 400.0, oy = 337.3, w = 304.9, h = 349.4
        func p(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: r.minX + (x - ox) / w * r.width, y: r.minY + (y - oy) / h * r.height)
        }
        var path = Path()
        path.move(to: p(494.2, 356.8))
        path.addQuadCurve(to: p(400, 410), control: p(400, 300))
        path.addLine(to: p(400, 614))
        path.addQuadCurve(to: p(494.2, 667.2), control: p(400, 724))
        path.addLine(to: p(657.8, 568.8))
        path.addQuadCurve(to: p(657.8, 455.2), control: p(752, 512))
        path.closeSubpath()
        return path
    }
}
