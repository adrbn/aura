import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Liquid Glass has no exact pre-26 counterpart. These helpers keep the call sites in one
/// shape: on 26 they use the real effect; on iOS and tvOS 18, and macOS 15, they fall back to a
/// translucent material with a hairline edge, so the same chrome still reads as a floating surface.
extension View {
    @ViewBuilder
    func auraGlass<S: Shape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            glass(in: shape, tint: tint, interactive: interactive)
        } else {
            legacyGlass(in: shape, tint: tint)
        }
        #elseif os(tvOS)
        if #available(tvOS 26.0, *) {
            glass(in: shape, tint: tint, interactive: interactive)
        } else {
            legacyGlass(in: shape, tint: tint)
        }
        #elseif os(macOS)
        if #available(macOS 26.0, *) {
            glass(in: shape, tint: tint, interactive: interactive)
        } else {
            legacyGlass(in: shape, tint: tint)
        }
        #endif
    }

    /// The 26 glass button style, with a plain material-backed button on 18 and 15.
    /// `padding` is only applied to the fallback, where the system style no longer supplies it.
    @ViewBuilder
    func auraGlassButton<S: Shape>(
        in shape: S,
        padding: EdgeInsets = EdgeInsets()
    ) -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            legacyGlassButton(in: shape, padding: padding)
        }
        #elseif os(tvOS)
        if #available(tvOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            legacyGlassButton(in: shape, padding: padding)
        }
        #elseif os(macOS)
        if #available(macOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            legacyGlassButton(in: shape, padding: padding)
        }
        #endif
    }

    #if os(iOS)
    /// iOS 26 can hide the system's top scroll edge effect; older systems simply keep theirs.
    @ViewBuilder
    func auraScrollEdgeEffectHidden(_ hidden: Bool) -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(hidden, for: .top)
        } else {
            self
        }
    }

    /// iOS 26 gives each toolbar button its own glass, so there's no bar-wide backdrop
    /// to re-lay out. iPadOS 18 puts the tab bar at the top and blurs the whole strip;
    /// after a push that material can be laid out before the bars settle, leaving it
    /// over the page instead of behind the buttons. Switching tabs fixes it because it
    /// re-lays out the parent controllers, not just the navigation bar, so do the same
    /// once the push has finished.
    @ViewBuilder
    func auraSettleTopBar() -> some View {
        if #available(iOS 26.0, *) {
            self
        } else if UIDevice.current.userInterfaceIdiom == .pad {
            background {
                TopBarSettler()
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        } else {
            self
        }
    }
    #endif

    @available(iOS 26.0, tvOS 26.0, macOS 26.0, *)
    @ViewBuilder
    private func glass<S: Shape>(
        in shape: S,
        tint: Color?,
        interactive: Bool
    ) -> some View {
        if interactive {
            if let tint {
                glassEffect(.regular.tint(tint).interactive(), in: shape)
            } else {
                glassEffect(.regular.interactive(), in: shape)
            }
        } else if let tint {
            glassEffect(.regular.tint(tint), in: shape)
        } else {
            glassEffect(.regular, in: shape)
        }
    }

    @ViewBuilder
    private func legacyGlass<S: Shape>(in shape: S, tint: Color?) -> some View {
        background {
            shape.fill(.ultraThinMaterial)
            if let tint {
                shape.fill(tint.opacity(0.14))
            }
            shape.stroke(.white.opacity(0.16), lineWidth: 0.5)
        }
    }

    @ViewBuilder
    private func legacyGlassButton<S: Shape>(in shape: S, padding: EdgeInsets) -> some View {
        buttonStyle(.plain)
            .padding(padding)
            .background {
                shape.fill(.ultraThinMaterial)
                shape.stroke(.white.opacity(0.16), lineWidth: 0.5)
            }
    }
}

#if os(iOS)
/// A zero-sized hook for `auraSettleTopBar()`. SwiftUI owns the enclosing view controller,
/// so this controller asks UIKit to re-lay out the tab and navigation controllers that
/// own the top material. Laying out only the bar leaves its effect view's frame stale.
private struct TopBarSettler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> TopBarSettlerController {
        TopBarSettlerController()
    }

    func updateUIViewController(_ uiViewController: TopBarSettlerController, context: Context) {}
}

private final class TopBarSettlerController: UIViewController {
    /// Coalesces the appearance, transition and inset callbacks into one pass per turn.
    private var settleScheduled = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        settleTopBar()
        navigationController?.transitionCoordinator?.animate(alongsideTransition: nil) { [weak self] _ in
            self?.settleTopBar()
        }
        scheduleSettle()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        scheduleSettle()
    }

    private func scheduleSettle() {
        guard view.window != nil, !settleScheduled else { return }
        settleScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.settleScheduled = false
            self.settleTopBar()
        }
    }

    private func settleTopBar() {
        guard view.window != nil else { return }
        let chrome: [UIView?] = [
            tabBarController?.view,
            tabBarController?.tabBar,
            navigationController?.view,
            navigationController?.navigationBar.superview,
            navigationController?.navigationBar,
        ]
        UIView.performWithoutAnimation {
            for view in chrome.compactMap({ $0 }) {
                view.setNeedsLayout()
                view.layoutIfNeeded()
            }
        }
    }
}
#endif

#if !os(iOS)
extension View {
    /// Only iPadOS 18 needs the navigation bar nudge; other platforms keep their own layout.
    func auraSettleTopBar() -> some View { self }
}
#endif
