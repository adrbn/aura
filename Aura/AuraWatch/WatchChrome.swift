import CoreText
import SwiftUI
import WatchKit

// What only a watch has, kept to this file: the pages call these, and the Mac that draws
// the pages' pictures (scripts/watch-screenshots) stands in its own versions.

extension View {
    /// The backdrop behind a screen of the navigation stack, laid as the container's own
    /// background so it reaches every edge of the display and holds still through a push.
    func screenBackdrop() -> some View {
        containerBackground(for: .navigation) { Backdrop() }
    }

    /// The phone's volume in the top trailing corner, beside the clock — which moves to the
    /// middle, as in the watch's own Now Playing — with the Crown on it, while `shown`; the
    /// watch's own while it plays a kept song (`local`).
    func volumeCorner(_ shown: Bool, tint: Color, local: Bool = false) -> some View {
        toolbar {
            if shown {
                ToolbarItem(placement: .topBarTrailing) {
                    CompanionVolume(tint: tint, isFocused: true, local: local)
                        .id(local)
                        .frame(width: 30, height: 30)
                }
            }
        }
    }

    /// Search, across from back, where Now Playing has the volume: the page opens on what's in
    /// it, and the clock keeps the middle.
    func searchCorner(submit: @escaping (String) -> Void) -> some View {
        toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                TextFieldLink(prompt: Text("Search")) {
                    Image(systemName: "magnifyingglass")
                } onSubmit: { text in
                    let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !query.isEmpty { submit(query) }
                }
                .accessibilityLabel("Search")
            }
        }
    }

    /// Back, on a pushed page: a swipe from the left edge, and no button. A page without a
    /// button of its own in a top corner starts right under the clock.
    func edgeBack(hasCorner: Bool) -> some View { modifier(EdgeBack(hasCorner: hasCorner)) }

    /// The library in the top leading corner, across the clock from the volume, while `shown`.
    func libraryCorner(_ shown: Bool, open: @escaping () -> Void) -> some View {
        toolbar {
            if shown {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: open) {
                        Image(systemName: "music.note.square.stack.fill")
                    }
                    .accessibilityLabel("Library")
                }
            }
        }
    }

    /// The pinch of thumb and finger — double tap — presses this button.
    func primaryAction() -> some View {
        handGestureShortcut(.primaryAction)
    }

    /// The Crown walks through the lyrics a line at a time, with a detent's tick for each.
    /// `turned` hears only the Crown, never a value set from code; `idle` is called once it
    /// has been still for a moment.
    func lyricCrown(_ line: Binding<Double>, lines: Int, isActive: Bool = true,
                    turned: @escaping (Double) -> Void, idle: @escaping () -> Void) -> some View {
        modifier(LyricCrown(line: line, lines: lines, isActive: isActive, turned: turned, idle: idle))
    }

    /// Liquid Glass on watchOS 26; on watchOS 11 a pale, rimmed shape keeps the same
    /// affordance without the material.
    @ViewBuilder
    func watchGlass<S: Shape>(in shape: S) -> some View {
        if #available(watchOS 26.0, *) {
            glassEffect(.regular.interactive(), in: shape)
        } else {
            background {
                shape.fill(Color.white.opacity(0.16))
                shape.stroke(Color.white.opacity(0.22), lineWidth: 0.5)
            }
        }
    }

    /// The watch's glass button styles, with a capsule of the same material on watchOS 11.
    @ViewBuilder
    func watchGlassButton(_ style: WatchGlassButtonStyle, tint: Color = .white) -> some View {
        if #available(watchOS 26.0, *) {
            switch style {
            case .regular: buttonStyle(.glass)
            case .prominent: buttonStyle(.glassProminent)
            }
        } else {
            buttonStyle(WatchGlassFallbackButtonStyle(prominent: style == .prominent, tint: tint))
        }
    }
}

enum WatchGlassButtonStyle: Equatable {
    case regular, prominent
}

private struct WatchGlassFallbackButtonStyle: ButtonStyle {
    let prominent: Bool
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(minHeight: 32)
            .padding(.horizontal, prominent ? 14 : 8)
            .background(Capsule().fill(prominent ? tint : Color.white.opacity(0.16)))
            .overlay(Capsule().stroke(Color.white.opacity(prominent ? 0 : 0.22), lineWidth: 0.5))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

private struct EdgeBack: ViewModifier {
    let hasCorner: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(WatchModel.self) private var model
    @GestureState private var isSideways = false

    /// The clock's band: what a page without a corner button keeps free above it.
    private static let clock: CGFloat = 40

    func body(content: Content) -> some View {
        Group {
            if hasCorner {
                content
            } else {
                content
                    .safeAreaPadding(.top, Self.clock)
                    .ignoresSafeArea(.container, edges: .top)
            }
        }
        .navigationBarBackButtonHidden(true)
        // Beside a list's own scroll and its rows' taps, so it answers over all of them.
        .simultaneousGesture(DragGesture(minimumDistance: 12).updating($isSideways) { drag, sideways, _ in
            if abs(drag.translation.width) > abs(drag.translation.height) { sideways = true }
        }.onEnded { drag in
            guard drag.startLocation.x < 24, drag.translation.width > 40,
                  abs(drag.translation.height) < drag.translation.width else { return }
            dismiss()
        })
        .onChange(of: isSideways) {
            if isSideways {
                model.isSwiping = true
            } else {
                // Kept a moment: the row under the finger takes the lift for a tap.
                Task {
                    try? await Task.sleep(for: .milliseconds(120))
                    model.isSwiping = false
                }
            }
        }
        .onDisappear { model.isSwiping = false }
        // VoiceOver's own way back, as there is no button to find.
        .accessibilityAction(.escape) { dismiss() }
    }
}

private struct LyricCrown: ViewModifier {
    @Binding var line: Double
    let lines: Int
    let isActive: Bool
    let turned: (Double) -> Void
    let idle: () -> Void
    @FocusState private var hasCrown: Bool

    func body(content: Content) -> some View {
        content
            .focusable(isActive)
            .focused($hasCrown)
            .digitalCrownRotation(detent: $line, from: 0, through: Double(max(0, lines - 1)), by: 1,
                                  sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true,
                                  onChange: { turned($0.offset) }, onIdle: idle)
            // The volume lets go of the Crown as the page turns; the lyrics take it.
            .onChange(of: isActive, initial: true) { _, isActive in hasCrown = isActive }
    }
}

/// The watch's volume control, turned towards the phone: the Crown sets the iPhone's volume.
struct CompanionVolume: WKInterfaceObjectRepresentable {
    let tint: Color
    let isFocused: Bool
    var local = false

    func makeWKInterfaceObject(context: Context) -> WKInterfaceVolumeControl {
        WKInterfaceVolumeControl(origin: local ? .local : .companion)
    }

    func updateWKInterfaceObject(_ control: WKInterfaceVolumeControl, context: Context) {
        control.setTintColor(UIColor(tint))
        if isFocused { control.focus() } else { control.resignFocus() }
    }
}

/// The phone's display face, Vavin Condensed, for the page titles it sets on the phone too.
enum WatchFonts {
    static func register() {
        for name in ["VavinCondensed-Bold-Latin"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}
