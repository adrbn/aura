import SwiftUI

/// The window's ground, the iPhone's tab-root ground: the page colour (#121212 in dark,
/// white in light), the time-of-day glow across its top and the cutting-mat grid over both.
struct MacBackground: View {
    var grid = true
    /// Thirty frames a second: the motion is measured in seconds.
    private static let frameInterval = 1.0 / 30

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Still while another app is in front: drawn thirty times a second behind it, or with the
    /// window closed, the glow took 6 % of a processor all day.
    @Environment(\.appearsActive) private var active
    /// Time spent still, taken off the clock so the glow resumes where it stopped.
    @State private var pausedAt: Date?
    @State private var lost: TimeInterval = 0

    var body: some View {
        let paused = reduceMotion || !active
        ZStack(alignment: .top) {
            Color.canvas
            TimelineView(.animation(minimumInterval: Self.frameInterval, paused: paused)) { context in
                GlowField(hue: DayHue.hue(at: Date()),
                          time: reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate - lost,
                          isDark: scheme == .dark)
                    // On white the dark-mode strength flooded the page and the sidebar.
                    .opacity(scheme == .dark ? 1 : 0.4)
            }
            .frame(height: 420)
            if grid { MacFadingGrid() }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onChange(of: paused, initial: true) { _, isPaused in
            if isPaused { pausedAt = pausedAt ?? Date() }
            else if let start = pausedAt { lost += Date().timeIntervalSince(start); pausedAt = nil }
        }
    }
}

/// The cutting mat, fading out as it goes down: firm under the titles, gone by the rows.
struct MacFadingGrid: View {
    var body: some View {
        WorkshopGrid()
            .mask(LinearGradient(colors: [.black, .black.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom))
            .ignoresSafeArea()
    }
}
