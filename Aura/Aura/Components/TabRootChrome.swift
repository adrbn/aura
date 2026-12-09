import SwiftUI
import UIKit

// MARK: - Tab-root big title (in-content, scrolls away — exactly like Home)

/// Chrome for a tab root whose big title is placed as the FIRST scrolling row (via
/// `TabTitleRow`). Hides the native nav bar (no large-title gap), lets content scroll under
/// the status bar — like Home.
/// Because the title is part of the scroll content, content can never overlap it and any
/// trailing control (e.g. a `Menu`) lives in the real hierarchy, so it works normally.
/// Shared top-inset metrics for tab roots.
///
/// Tab roots deliberately opt OUT of the top safe area (`.ignoresSafeArea(.container,
/// edges: .top)`) so content dissolves under the glass strip, then re-add the space by
/// hand via `contentMargins`. A consequence that cost us two wrong fixes: a
/// `.safeAreaInset` for the ConnectionBanner — whether applied outside the TabView or
/// inside a tab — is simply ignored by these views. The banner floats as an overlay, so
/// tab roots must reserve its height HERE or it covers their big title.
///
/// Read these from a view body: they touch @Observable state, so the layout follows the
/// banner appearing/disappearing.
enum TabChrome {
    /// The window's own top safe area (status bar / island). An iPhone Duo keeps its status
    /// bar in a side column and reports none, which would set titles against the very edge.
    static var windowSafeTop: CGFloat {
        max(24, (UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets.top) ?? 59)
    }

    /// The window's own bottom safe area (home indicator).
    static var windowSafeBottom: CGFloat {
        (UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets.bottom) ?? 34
    }

    /// True when the tab bar stands in a side column (the iPhone Duo's wide screens), so
    /// nothing but the mini player sits along the foot of the screen.
    static var tabBarBeside: Bool {
        let insets = (UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets) ?? .zero
        return insets.left > 0 || insets.right > 0
    }

    /// Height to reserve for the floating ConnectionBanner (0 when it's hidden).
    /// None: the banner floats over the top of the page. Reserved, its coming and going
    /// pushed the whole page down and back up.
    static var bannerInset: CGFloat { 0 }

    /// What a tab root should pass to `contentMargins(.top:)`.
    static var contentTop: CGFloat { windowSafeTop + bannerInset }
}

/// The fetch card's room above the mini player, 0 while it's hidden. Pages ignore a bottom
/// inset set around the tabs just as they ignore a top one, so each list ends this much
/// higher by itself, through `ListEndSpacer`.
@MainActor
@Observable
final class BottomChrome {
    static let shared = BottomChrome()
    var cardInset: CGFloat = 0
    /// A page's multi-selection actions, shown above the mini player while it selects.
    var selection: SelectionActions?
    /// The bottom safe area a tab's own content sees, and the window's own bottom inset.
    /// The old fixed 57-point gap guessed at the bar's height and put the mini player on
    /// top of it on short phones, where the bar takes more. Both are read from geometry:
    /// a window has no insets yet at launch, so UIKit's key window is not a safe source.
    var tabBottomInset: CGFloat?
    var windowBottomInset: CGFloat?
    var tabBarHeight: CGFloat {
        guard let tab = tabBottomInset, let window = windowBottomInset else { return 49 }
        let bar = tab - window
        return bar > 0 ? bar : 49
    }
    /// An iPad keeps its tabs at the top: the bottom holds only the mini player, drawn larger.
    static let isPad = UIDevice.current.userInterfaceIdiom == .pad
    /// Compact Player on: the cards floating over the tabs stack on it and take its sides
    /// and its round ends.
    var compact = false
    /// A floating card's distance from the screen's sides — the tab bar's own, with the
    /// compact player — and its corner.
    var pillSide: CGFloat { compact ? 20 : 16 }
    var pillRadius: CGFloat { compact ? 100 : 22 }
}

/// Covers, circles and grid cells on an iPad: the phone's sizes, a third larger.
enum Pad {
    /// Covers and rows grow on an iPad and shrink a little on a 375-pt phone (SE, mini, issue 28).
    static let scale: CGFloat = BottomChrome.isPad ? 1.3
        : min(UIScreen.main.bounds.width, UIScreen.main.bounds.height) < 390 ? 0.9 : 1
    /// A tab title's room above and below: on an iPad it clears the tab bar floating at the top.
    static let titleTop: CGFloat = BottomChrome.isPad ? 64 : 4
    static let titleBottom: CGFloat = BottomChrome.isPad ? 24 : 8
    /// A tab title's size: on an iPad it holds its own in the room around it.
    static let titleSize: CGFloat = BottomChrome.isPad ? 54 : 40
    /// The text size every tab title reads at on an iPad, rows of text or not, so all five match.
    static let titleType: ClosedRange<DynamicTypeSize> =
        BottomChrome.isPad ? .xxxLarge ... .accessibility5 : .xSmall ... .accessibility5
    /// How much further in from the screen's sides an iPad's tab roots stand.
    static let side: CGFloat = BottomChrome.isPad ? 24 : 0
}

extension View {
    /// On an iPad a tab root stands further in from the screen's sides, title and rows alike,
    /// and its rows' icons stand further from their labels.
    @ViewBuilder
    func padRoom() -> some View {
        if BottomChrome.isPad {
            contentMargins(.horizontal, Pad.side, for: .scrollContent)
                .labelStyle(RoomyLabelStyle())
        } else {
            self
        }
    }
}

private struct RoomyLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 20) {
            configuration.icon.frame(width: 36)
            configuration.title
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
    }
}

/// The end of a page's list: room for the mini player, and for the fetch card while it shows.
/// The rhythm of a page that opens on its artwork and lists songs — album, playlist, mix,
/// radar release: the first song sits as far below the buttons as the closing line sits
/// below the last song.
enum DetailListLayout {
    static let gap: CGFloat = 12
}

/// A page's header: on a phone the cover over the centred name and buttons; on a wide
/// screen (the open iPhone Duo) the cover at the left and the rest beside it, at its foot,
/// as on an album page. The playlist and album pages lay theirs out the same way inline.
struct DetailHeader<Cover: View, Titles: View, Controls: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ViewBuilder var cover: Cover
    @ViewBuilder var titles: (_ wide: Bool) -> Titles
    @ViewBuilder var controls: Controls

    var body: some View {
        let wide = horizontalSizeClass == .regular
        let layout = wide ? AnyLayout(HStackLayout(alignment: .bottom, spacing: 24))
                          : AnyLayout(VStackLayout(spacing: 16))
        layout {
            cover
            VStack(alignment: wide ? .leading : .center, spacing: 16) {
                VStack(alignment: wide ? .leading : .center, spacing: 4) { titles(wide) }
                    .multilineTextAlignment(wide ? .leading : .center)
                    .padding(.horizontal, wide ? 0 : 16)
                controls
                    .frame(maxWidth: wide ? 360 : nil)
                    .padding(.horizontal, wide ? 0 : 16)
            }
            .frame(maxWidth: wide ? .infinity : nil, alignment: .leading)
        }
        .padding(.horizontal, wide ? 16 : 0)
        .scrollEnter()
    }
}

/// The line that closes a page's list — "2026 · 9 songs · 40 min" — as the back of a record
/// sleeve does, `DetailListLayout.gap` below the last song.
///
/// A list row is at least 44 points tall and centres anything shorter, which let these
/// words drift down. Lowering the list's minimum row height fixed that but squashed every
/// song row on the page with it, so the list keeps its minimum and the words are pinned
/// to the top of their row instead.
struct ListSummaryRow: View {
    let text: String

    /// A plain list's default minimum row height.
    private static let listRowMinimum: CGFloat = 44

    /// "2024 · 12 songs · 48 min" — whichever of them is known. The same words close every
    /// list, online or not.
    static func text(year: Int? = nil, songs: [Song], seconds: Int? = nil) -> String {
        let length = seconds ?? songs.compactMap(\.duration).reduce(0, +)
        return [
            year.map(String.init),
            songs.count == 1 ? String(localized: "1 song") : String(localized: "\(songs.count) songs"),
            length > 0 ? Duration.seconds(max(length, 60))
                .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)) : nil,
        ].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.top, DetailListLayout.gap)
            .frame(maxWidth: .infinity, minHeight: Self.listRowMinimum, alignment: .topLeading)
            .scrollEnter()
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
    }
}

struct ListEndSpacer: View {
    var height: CGFloat = 80

    var body: some View {
        // The compact player is in the tab bar, whose room the page already leaves: only
        // the floating mini player's own height (about 64 points) comes off.
        let room = BottomChrome.shared.compact ? max(height - 64, 16) : height
        Color.clear.frame(height: room + BottomChrome.shared.cardInset + (BottomChrome.isPad ? 16 : 0))
    }
}

extension View {
    /// The same room as `ListEndSpacer`, for a page that can't end on a row of its own — a
    /// `List(data)`, a grouped settings list, a scroll view of cards.
    func endsAboveBottomChrome(_ height: CGFloat = 80) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { ListEndSpacer(height: height) }
    }

    /// Reports the bottom inset of a tab root, which includes the tab bar as well as the
    /// home indicator. Anything floating over the tabs can then clear the real bar instead
    /// of a guessed height. Put on the root of a tab's content, before its own safe-area
    /// modifiers; a reader outside the TabView would only see the window's inset.
    func readsTabBottomInset() -> some View {
        modifier(TabBottomInsetReader())
    }

    /// Reads the window's own bottom inset, to take away from the tab's reading.
    func readsWindowBottomInset() -> some View {
        modifier(WindowBottomInsetReader())
    }
}

private struct TabBottomInsetReader: ViewModifier {
    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { inset in
            // A tab shown for the first time reads its insets once before the bar is in them:
            // taking that reading put the mini player back at the guessed height for a frame.
            guard inset > (BottomChrome.shared.windowBottomInset ?? 0) + 0.5,
                  BottomChrome.shared.tabBottomInset.map({ abs($0 - inset) > 0.5 }) ?? true else { return }
            BottomChrome.shared.tabBottomInset = inset
        }
    }
}

private struct WindowBottomInsetReader: ViewModifier {
    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { inset in
            guard BottomChrome.shared.windowBottomInset.map({ abs($0 - inset) > 0.5 }) ?? true else { return }
            BottomChrome.shared.windowBottomInset = inset
        }
    }
}

/// What every pull-to-refresh in the app does, so the gesture means the same thing on
/// every screen: re-check the server, let stuck artwork try again, reload the content,
/// then confirm with a haptic.
///
/// Order matters. Re-pinging comes first because it's what restores `isConnected` and
/// leaves auto-offline mode; the artwork retry and the reload both depend on the app
/// believing it's online. And the artwork retry has to be explicit — covers that failed
/// on a bad link are never re-requested on their own, so this gesture is the user's way
/// of saying "try again" without relaunching.
@MainActor
func refreshTabContent(_ reload: () async -> Void) async {
    await ServerManager.shared.testConnection()
    ArtworkRetry.shared.requestRetry()
    await reload()
    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
}

// MARK: - Tab-root glow

/// The top of a tab root in colour, and alive.
///
/// Album, playlist and mix pages open in the light of their artwork (`TintedCanvas`); the
/// tab roots have no artwork of their own and opened on the bare canvas, which made the
/// app's front doors its dullest screens. This gives them the same wash — colour at the
/// top, gone into the page well before the middle of the screen — made of three
/// neighbouring hues that slowly trade places and breathe, so the page reads as lit
/// rather than switched off.
///
/// The hues follow the time of day (`DayHue`): violet in the small hours, rose at dawn,
/// amber through the morning, orange into a red sunset, magenta at dusk, back to violet.
/// They used to come from the cover playing, which could turn the front doors green or
/// brown on a song's say; the warm end was the one worth keeping, so the day keeps to it
/// and never passes through green. The colour moves with the clock, a few degrees an
/// hour, so nothing is ever seen changing.
///
/// Kept quiet on purpose: dark and only moderately saturated behind white text, a pale
/// wash in light mode, one slow swing every eighteen seconds, nothing that flashes. It
/// holds still under Reduce Motion, and stops drawing whenever nobody can see it — another
/// tab, a page pushed over it, Now Playing on top, or scrolled out of sight.
struct TabRootGlow: View {
    /// How far the page has scrolled from rest. The glow travels up with the content, as
    /// the title in front of it does, and leaves the top veil to darken whatever remains.
    let scrolled: CGFloat

    /// Behind the title, the search field and the first rows, and faded out well before the
    /// middle of the screen: about the depth of a playlist page's tint.
    static let height: CGFloat = 420
    /// Thirty frames a second. The motion is measured in seconds, so sixty would spend power
    /// on a difference nobody can see.
    private static let frameInterval = 1.0 / 30

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isOnScreen = false
    /// Time spent paused, taken off the clock so the field resumes where it stopped
    /// instead of jumping ahead when Now Playing closes.
    @State private var pausedAt: Date?
    @State private var lost: TimeInterval = 0

    private var player: AudioPlayer { AudioPlayer.shared }

    var body: some View {
        let paused = reduceMotion || !isOnScreen || player.isShowingNowPlaying || scrolled >= Self.height
        TimelineView(.animation(minimumInterval: Self.frameInterval, paused: paused)) { context in
            // Paused, the timeline hands back the moment it stopped; the hour is read afresh.
            let now = paused ? Date() : context.date
            GlowField(hue: DayHue.hue(at: now),
                      time: reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate - lost,
                      isDark: scheme == .dark)
        }
        .frame(height: Self.height)
        .offset(y: -scrolled)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: paused, initial: true) { _, isPaused in
            if isPaused { pausedAt = pausedAt ?? Date() }
            else if let start = pausedAt { lost += Date().timeIntervalSince(start); pausedAt = nil }
        }
        .onAppear { isOnScreen = true }
        .onDisappear { isOnScreen = false }
    }
}

/// The ground of a tab root: the page colour, `TabRootGlow` over its top and, on Home, the
/// cutting mat over both, so the grid runs through the glow rather than being washed out.
struct TabRootCanvas: ViewModifier {
    let page: Color
    let grid: Bool
    /// How far the page has scrolled from rest, held between zero and the glow's height:
    /// pulling down leaves the glow where it is, and once it has scrolled out of sight
    /// further scrolling stops redrawing it.
    @State private var scrolled: CGFloat = 0

    func body(content: Content) -> some View {
        content
            // Offset plus inset, as the artist hero reads it, so rest is zero whatever top
            // margin the page keeps for the status bar, the banner or a pinned search field.
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                min(max(geometry.contentOffset.y + geometry.contentInsets.top, 0), TabRootGlow.height)
            } action: { _, distance in
                scrolled = distance
            }
            .background {
                ZStack(alignment: .top) {
                    page
                    TabRootGlow(scrolled: scrolled)
                    if grid { WorkshopGrid() }
                }
                .ignoresSafeArea()
            }
    }
}

struct TabRootGlass: ViewModifier {
    @Binding var scrollY: CGFloat
    /// The page under the glow: the canvas, or Settings' grouped grey.
    var page: Color = .themeBg

    func body(content: Content) -> some View {
        content
            .ignoresSafeArea(.container, edges: .top)
            .contentMargins(.top, TabChrome.contentTop, for: .scrollContent)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in
                scrollY = y
            }
            .tabRootCanvas(page)
            .toolbar(.hidden, for: .navigationBar)
    }
}

extension View {
    func tabRootGlass(scrollY: Binding<CGFloat>, page: Color = .themeBg) -> some View {
        modifier(TabRootGlass(scrollY: scrollY, page: page))
    }

    /// The page colour with the tab-root glow at its top, behind a tab root's scroll view.
    /// For tab roots that draw their own chrome instead of using `tabRootGlass`; the view
    /// it's applied to must not paint an opaque background of its own, or it hides the glow.
    func tabRootCanvas(_ page: Color = .themeBg, grid: Bool = false) -> some View {
        modifier(TabRootCanvas(page: page, grid: grid))
    }

    /// A `List` row with no insets, no separator and a clear background — for custom
    /// rows (titles, search fields, grids, footnotes) inside a tab-root `List`.
    func clearRow() -> some View {
        listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

/// The big, left-aligned title to drop in as the FIRST row of a tab root's List/ScrollView.
/// Being part of the scroll content, it scrolls away naturally (no overlap, no gap), and its
/// optional `trailing` control sits in the normal hierarchy so menus/buttons work.
struct TabTitleRow<Trailing: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var trailing: () -> Trailing

    init(_ title: LocalizedStringKey, @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            Text(title)
                .auraDisplay(Pad.titleSize)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(.horizontal, 16)
        .padding(.top, Pad.titleTop)
        .padding(.bottom, Pad.titleBottom)
        .scrollEnter()
    }
}

// MARK: - Reusable search field (for tabs with a custom big title)

/// A styled search box used where the native `.searchable` can't live (custom
/// headers hide the nav bar). Binds to a query string.
struct SearchFieldBar: View {
    @Binding var text: String
    var prompt: LocalizedStringKey = "Search"

    /// The whole box focuses the field, not just the glyphs in it — see `body`.
    @FocusState private var isFocused: Bool
    /// One height, typing or not. Sized by padding, the box grew by a third as soon as the
    /// Clear button — taller than a line of text — appeared with the first letter.
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 46

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(prompt, text: $text)
                    .focused($isFocused)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
            }
            .padding(.horizontal, 12)
            .frame(height: height)
            .auraGlass(in: RoundedRectangle(cornerRadius: 12))
            // Only the text itself used to take a tap: the magnifier, the padding and every
            // gap between them were dead, so aiming at the box could leave the keyboard shut.
            // The whole box is one target, focused or not, and it clears 44pt tall.
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .onTapGesture { isFocused = true }

            if isFocused || !text.isEmpty {
                // One button, a full-height circle beside the box: words in the field clear
                // and the keyboard stays for the next search; an empty field puts it away.
                Button {
                    if text.isEmpty { isFocused = false } else { text = ""; isFocused = true }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: height, height: height)
                        .auraGlass(in: Circle(), interactive: true)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(text.isEmpty ? "Cancel" : "Clear search")
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.2), value: isFocused || !text.isEmpty)
        .padding(.horizontal, 16)
    }
}

// MARK: - Sheets

/// A sheet's big title, in the tabs' display face and at their left edge.
struct SheetTitle: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text)
            .auraDisplay(34)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// A sheet in the app's look: the page's canvas under the list instead of the system's
    /// grey, so grouped rows read as the same cards as in Settings. Goes on the list.
    func auraSheet() -> some View {
        scrollContentBackground(.hidden)
            .background(Color.themeBg)
            .presentationBackground(Color.themeBg)
            .auraSettleTopBar()
    }
}

/// What a selecting page offers on its selection.
struct SelectionActions {
    let count: Int
    var scanning = false
    let pin: () -> Void
    let delete: () -> Void
}

/// The selection's actions: a narrow light capsule, unlike the dark full-width player
/// under it, with the count and two round buttons.
struct SelectionBar: View {
    let actions: SelectionActions
    @Environment(\.appAccentColor) private var accentColor

    var body: some View {
        let empty = actions.count == 0
        HStack(spacing: 14) {
            Group {
                if actions.scanning {
                    HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Scanning...") }
                } else if empty {
                    Text("Select playlists")
                } else {
                    Text("\(actions.count) selected").contentTransition(.numericText())
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(empty && !actions.scanning ? .secondary : .primary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.leading, 6)

            button("pin.fill", "Pin", tint: accentColor, action: actions.pin)
            button("trash.fill", "Delete", tint: .red, action: actions.delete)
        }
        .padding(6)
        .background(Capsule().fill(Color(.tertiarySystemBackground)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.35), radius: 16, y: 6)
        .disabled(empty)
        .animation(.snappy, value: actions.count)
    }

    private func button(_ icon: String, _ label: LocalizedStringKey, tint: Color,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(actions.count == 0 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.white))
                .frame(width: 40, height: 40)
                .background(Circle().fill(actions.count == 0 ? AnyShapeStyle(.quaternary) : AnyShapeStyle(tint)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}
