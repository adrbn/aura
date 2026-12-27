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

    /// Settings rows are tighter on iOS 18 than on 26. Give the entries vertical room
    /// without changing the section spacing or the 26 layout; the environment reaches the
    /// pages pushed from Settings as well.
    @ViewBuilder
    func auraSettingsRowHeight() -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            self
        } else {
            environment(\.defaultMinListRowHeight,
                        UIDevice.current.userInterfaceIdiom == .pad ? 64 : 56)
        }
        #else
        self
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
    /// to re-lay out. iPadOS 18 puts the tab bar at the top and blurs the whole bar; after
    /// a push that backdrop can be laid out before the bar settles, landing over the page.
    /// One immediate layout pass puts it back behind the buttons, with no visible delay.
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

    /// Every pushed page gets the same immediate top-bar nudge, whether it is registered
    /// by value, by item, or with a direct `NavigationLink`.
    func auraSettledNavigationDestination<D: Hashable, C: View>(
        for data: D.Type,
        @ViewBuilder destination: @escaping (D) -> C
    ) -> some View {
        navigationDestination(for: data) { value in
            destination(value).auraSettleTopBar().auraPageEdges()
        }
    }

    func auraSettledNavigationDestination<D: Hashable, C: View>(
        item: Binding<D?>,
        @ViewBuilder destination: @escaping (D) -> C
    ) -> some View {
        navigationDestination(item: item) { value in
            destination(value).auraSettleTopBar().auraPageEdges()
        }
    }

    func auraNavigationLink<Destination: View, Label: View>(
        @ViewBuilder destination: () -> Destination,
        @ViewBuilder label: () -> Label
    ) -> some View {
        NavigationLink {
            destination().auraSettleTopBar().auraPageEdges()
        } label: {
            label()
        }
    }

    func auraNavigationLink<Destination: View>(
        _ titleKey: LocalizedStringKey,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink(titleKey) { destination().auraSettleTopBar().auraPageEdges() }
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
/// so this controller re-lays out the tab and navigation controllers that own the top
/// material as soon as the pushed page appears. Laying out only the bar leaves its effect
/// view's frame stale. There is deliberately no delayed pass: it was late enough to be seen.
private struct TopBarSettler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> TopBarSettlerController {
        TopBarSettlerController()
    }

    func updateUIViewController(_ uiViewController: TopBarSettlerController, context: Context) {}
}

private final class TopBarSettlerController: UIViewController {
    /// Coalesces the appearance, transition and inset callbacks into one pass per turn.

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        settleTopBar()
    }

    private func settleTopBar() {
        guard view.window != nil else { return }
        let chrome: [UIView?] = [
            view,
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

// MARK: - Cover pages' bar buttons

extension ToolbarContent {
    /// On a cover page, the item leaves the bar's shared glass, which turned light over a
    /// bright cover, and sits on its own dark disc (`coverDisc`).
    @ToolbarContentBuilder
    func coverGlass(_ on: Bool) -> some ToolbarContent {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            sharedBackgroundVisibility(on ? .hidden : .automatic)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

extension View {
    /// A dark glass disc that stays dark whatever is under it.
    @ViewBuilder
    func coverDisc(_ on: Bool) -> some View {
        if on {
            self
                .frame(width: 44, height: 44)
                .background(Circle().fill(.black.opacity(0.32)))
                .background(.ultraThinMaterial, in: Circle())
                .environment(\.colorScheme, .dark)
                // White, not the app's accent: red on a dark disc read as a warning.
                .foregroundStyle(.white)
                .tint(.white)
                .contentShape(Circle())
        } else {
            self
        }
    }
}

// MARK: - Settings pages

/// A Settings page's title in the app's face, as the first row of its list, like the
/// Settings tab's own, instead of the system's small title in the bar.
struct SettingsPageTitle: View {
    let title: LocalizedStringKey
    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        #if os(iOS)
        Text(title)
            .auraDisplay(Pad.titleSize)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 4)
            .padding(.bottom, 8)
            .scrollEnter()
            // The title is on the page itself, not on a card.
            .environment(\.scrollEnterCards, false)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        #endif
    }
}

extension View {
    /// The bar of a Settings page whose title is in the page (`SettingsPageTitle`): back
    /// button only, and the sections' names set bolder, as the Settings tab's.
    func settingsPageBar(_ title: LocalizedStringKey) -> some View {
        #if os(iOS)
        // A grouped list leaves a band above its first section, a line's height too much
        // between the back button and the title.
        listPageBar(Text(title), top: 0).headerProminence(.increased)
            .scrollContentBackground(.hidden)
            .tabRootCanvas(.themeGroupedPageBg)
            .environment(\.scrollEnterCards, true)
        #else
        navigationTitle(title)
        #endif
    }
}

#if os(iOS)
/// The edge swipe back on pages that hide the system back button for their own (cover pages):
/// UIKit turns it off with the button. Allowed whenever there is a page to go back to.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}
#endif

#if os(iOS)
// MARK: - Tab re-tap on a pushed page

extension View {
    /// A tap on the open tab, from a page pushed inside it, first brings that page back to
    /// its top; the next tap, or a tap with the page already at its top, goes back one page.
    /// iOS went straight back to the tab's first page, losing every page on the way.
    func tabReselectScrollsFirst() -> some View { background(TabReselectHook()) }
}

private struct TabReselectHook: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> TabReselectHookController { TabReselectHookController() }
    func updateUIViewController(_ controller: TabReselectHookController, context: Context) {}
}

private final class TabReselectHookController: UIViewController {
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard let tabs = tabBarController else { return }
        TabReselectProxy.shared.install(on: tabs)
    }
}

/// Stands in as the tab bar's delegate, passing everything on to the one SwiftUI set, and
/// only answers "don't select" to a re-tap that scrolled a pushed page up instead.
private final class TabReselectProxy: NSObject, UITabBarControllerDelegate {
    static let shared = TabReselectProxy()
    private weak var original: UITabBarControllerDelegate?

    func install(on tabs: UITabBarController) {
        guard tabs.delegate !== self else { return }
        original = tabs.delegate
        tabs.delegate = self
    }

    override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || (original?.responds(to: selector) ?? false)
    }

    override func forwardingTarget(for selector: Selector!) -> Any? {
        (original?.responds(to: selector) ?? false) ? original : nil
    }

    func tabBarController(_ tabs: UITabBarController, shouldSelectTab tab: UITab) -> Bool {
        if tab === tabs.selectedTab, handledOnPushedPage(in: tabs) { return false }
        return original?.tabBarController?(tabs, shouldSelectTab: tab) ?? true
    }

    func tabBarController(_ tabs: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
        if viewController === tabs.selectedViewController, handledOnPushedPage(in: tabs) { return false }
        return original?.tabBarController?(tabs, shouldSelect: viewController) ?? true
    }

    /// Scrolls the page up if it isn't at its top, else goes back one page, as the back
    /// button would; tap after tap walks back to the tab's first page. There, at its top,
    /// leaves the tap to the tab (Search empties its field, Home's shelves go back to start).
    /// iOS's own scroll-up never reached the custom-chromed first pages, Settings among them.
    private func handledOnPushedPage(in tabs: UITabBarController) -> Bool {
        guard let selected = tabs.selectedViewController,
              let nav = Self.navigation(in: selected) else { return false }
        if let top = nav.topViewController?.view, let scroll = Self.mainScrollView(in: top) {
            let topY = -scroll.adjustedContentInset.top
            if scroll.contentOffset.y > topY + 1 {
                scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: topY), animated: true)
                return true
            }
        }
        guard nav.viewControllers.count > 1 else { return false }
        nav.popViewController(animated: true)
        return true
    }

    private static func navigation(in controller: UIViewController) -> UINavigationController? {
        if let nav = controller as? UINavigationController { return nav }
        for child in controller.children {
            if let nav = navigation(in: child) { return nav }
        }
        return nil
    }

    /// The page's own vertical scroll view: the first one found from the top of the page
    /// that is at least half its height, so a sideways shelf inside it isn't taken.
    private static func mainScrollView(in view: UIView) -> UIScrollView? {
        var queue: [UIView] = [view]
        while !queue.isEmpty {
            let next = queue.removeFirst()
            if let scroll = next as? UIScrollView, !next.isHidden, next.window != nil,
               scroll.bounds.height >= view.bounds.height / 2,
               scroll.contentSize.width <= scroll.bounds.width + 1 {
                return scroll
            }
            queue.append(contentsOf: next.subviews)
        }
        return nil
    }
}
#else
extension View {
    func tabReselectScrollsFirst() -> some View { self }
}
#endif

// MARK: - Key and account pages

/// A key page's result: a tinted band, read not tapped — green when the service took the key,
/// red when it refused it, grey while it is being asked.
struct KeyStatusBanner: View {
    enum State {
        case checking, valid, refused(String?), warning
        var isValid: Bool { if case .valid = self { true } else { false } }
    }
    let state: State
    var checkedAt: Date?
    /// For an account rather than a key: what the band says instead of "Key Valid".
    var label: LocalizedStringKey?
    var note: String?

    var body: some View {
        HStack(spacing: 12) {
            switch state {
            case .checking: ProgressView()
            case .valid: Circle().fill(.green).frame(width: 12, height: 12)
            case .refused: Circle().fill(.red).frame(width: 12, height: 12)
            case .warning: Circle().fill(.orange).frame(width: 12, height: 12)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if let detail {
                    Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }

    private var title: LocalizedStringKey {
        if let label { return label }
        switch state {
        case .checking: return "Checking the Key"
        case .valid: return "Key Valid"
        case .refused: return "Key Refused"
        case .warning: return "Key Refused"
        }
    }

    private var detail: String? {
        if let note { return note }
        if case .refused(let reason) = state, let reason { return reason }
        guard case .valid = state, let checkedAt else { return nil }
        return String(localized: "Checked at \(checkedAt.formatted(date: .omitted, time: .shortened))")
    }

    private var tint: Color {
        switch state {
        case .checking: return .secondary
        case .valid: return .green
        case .refused: return .red
        case .warning: return .orange
        }
    }
}

/// The key field, alone in its card, with Paste inside it.
struct KeyField: View {
    let prompt: LocalizedStringKey
    @Binding var text: String
    var onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            SecureField(prompt, text: $text)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
                .onSubmit(onSubmit)
            #if !os(tvOS)
            // Pastes without the system's "Allow Paste" prompt, and saves at once.
            PasteButton(payloadType: String.self) { strings in
                guard let pasted = strings.first else { return }
                Task { @MainActor in
                    text = pasted
                    onSubmit()
                }
            }
            .labelStyle(.iconOnly)
            .buttonBorderShape(.capsule)
            #endif
        }
    }
}

/// A key page's one filled button, under the field.
struct KeyPrimaryButton: View {
    let title: LocalizedStringKey
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity).frame(height: 30)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .disabled(disabled)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        #if !os(tvOS)
        .listRowSeparator(.hidden)
        #endif
    }
}

/// Where to get a key: small, under the button, so it doesn't compete with it.
struct KeyGetLink: View {
    let title: LocalizedStringKey
    let url: URL

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: "arrow.up.right").font(.caption.weight(.semibold))
            }
            .font(.subheadline)
            // The app's colour: a Mac link drew in system blue whatever the tint.
            .foregroundStyle(.tint)
        }
        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
        .listRowBackground(Color.clear)
        #if !os(tvOS)
        .listRowSeparator(.hidden)
        #endif
    }
}
