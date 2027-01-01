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
    @MainActor static var windowSafeTop: CGFloat {
        max(24, PlatformScreen.Window.shared.top ?? (UIApplication.shared.connectedScenes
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
    @MainActor static var tabBarBeside: Bool {
        let sides = PlatformScreen.Window.shared.sides
        return sides.leading > 0 || sides.trailing > 0
    }

    /// Where a pushed page's bar ends: nowhere when it stands beside the page, the back button
    /// in the side column.
    @MainActor static var pageBarBottom: CGFloat { tabBarBeside ? 0 : windowSafeTop + 44 }

    /// Height to reserve for the floating ConnectionBanner (0 when it's hidden).
    /// None: the banner floats over the top of the page. Reserved, its coming and going
    /// pushed the whole page down and back up.
    static var bannerInset: CGFloat { 0 }

    /// What a tab root should pass to `contentMargins(.top:)`.
    @MainActor static var contentTop: CGFloat { windowSafeTop + bannerInset }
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
    /// The colour of the page on screen when it has one of its own (an album in its cover's
    /// colour): the fetch card's glass takes it, as the system's bars do by themselves.
    var pageTint: Color?
    /// The page that set it, the only one allowed to change it or take it away.
    @ObservationIgnored fileprivate var pageTintOwner: UUID?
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
    /// The compact player folded into the tab bar: the bar is one short row and the cards that
    /// float above it have faded. Read it inside a page only, as `CompactFold` says.
    var folded: Bool { compact && CompactFold.shared.folded }
    /// Where the compact player stands on the screen: the system keeps it narrow on a wide one,
    /// and off centre beside the iPhone Duo's column of bars.
    var compactSpan: ClosedRange<CGFloat>?
    var pillRadius: CGFloat { compact ? 100 : 22 }
}

#if os(iOS)
extension View {
    /// A card floating above the tab bar stands right over the player, as wide as it is.
    func pillFrame() -> some View { modifier(PillFrame()) }
}

private struct PillFrame: ViewModifier {
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var middle: CGFloat?

    func body(content: Content) -> some View {
        let chrome = BottomChrome.shared
        let player = chrome.compact ? chrome.compactSpan : nil
        let shift = player.flatMap { player in middle.map { (player.lowerBound + player.upperBound) / 2 - $0 } } ?? 0
        content
            .frame(maxWidth: player.map { $0.upperBound - $0.lowerBound } ?? .infinity)
            .offset(x: shift * layoutDirection.sign)
            .padding(.horizontal, player != nil ? 0 : chrome.compact ? 20 : BottomChrome.isPad ? 24 : 16)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midX } action: { middle = $0 }
    }
}
#endif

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

/// The shade a photograph gets under the iPhone Duo's column of bars; nothing elsewhere.
struct SideColumnShade: View {
    var body: some View {
        let sides = PlatformScreen.Window.shared.sides
        let width = max(sides.leading, sides.trailing)
        if width > 0 {
            LinearGradient(colors: [.clear, .black.opacity(0.45)],
                           startPoint: sides.leading > 0 ? .trailing : .leading,
                           endPoint: sides.leading > 0 ? .leading : .trailing)
                .frame(width: width * 1.8)
                .allowsHitTesting(false)
        }
    }
}

extension View {
    /// A photograph across the top of a page runs under the iPhone Duo's column of bars too:
    /// held to the safe area, it ended in a hard vertical edge beside them.
    func bleedsSideways() -> some View {
        let sides = PlatformScreen.Window.shared.sides
        return padding(.leading, -sides.leading).padding(.trailing, -sides.trailing)
    }

    /// The same for the photograph itself, with just enough shade under the column for its
    /// clock and buttons on a bright picture.
    func bleedsUnderSideColumn() -> some View {
        let sides = PlatformScreen.Window.shared.sides
        return bleedsSideways()
            .overlay(alignment: sides.leading > 0 ? .leading : .trailing) {
                SideColumnShade()
                    .padding(sides.leading > 0 ? .leading : .trailing, -max(sides.leading, sides.trailing))
            }
    }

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
    static let anchor = "aura.listEnd"
    var height: CGFloat = 80

    /// The room itself, for a list drawn by UIKit (`HostedRows`).
    static func room(_ height: CGFloat = 80) -> CGFloat {
        // The compact player is in the tab bar, whose room the page already leaves: only
        // the floating mini player's own height (about 64 points) comes off.
        let room = BottomChrome.shared.compact ? max(height - 64, 16) : height
        return room + cards + (BottomChrome.isPad ? 16 : 0)
    }

    /// What floats above the bar right now. Folded, the cards have faded with it, and keeping
    /// their room left a page ending far above a bar it could nearly touch. Only a selecting
    /// page's Pin and Delete stay where they were.
    private static var cards: CGFloat {
        guard BottomChrome.shared.folded else { return BottomChrome.shared.cardInset }
        return BottomChrome.shared.selection == nil ? 0 : 118
    }

    var body: some View {
        Color.clear.frame(height: Self.room(height))
            .id(ListEndSpacer.anchor)
            // As a List's last row it otherwise takes the list's own fill — black, a band
            // across the foot of any page whose canvas isn't.
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

extension View {
    /// The same room as `ListEndSpacer`, for a page that can't end on a row of its own — a
    /// `List(data)`, a grouped settings list, a scroll view of cards. The download card's room
    /// is kept even without a card: a grouped list whose inset changes slides by itself, and
    /// ended under the mini player once the card had come and gone.
    func endsAboveBottomChrome(_ height: CGFloat = 80) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: ListEndSpacer.room(height)
                + (BottomChrome.shared.folded ? 0 : max(0, 66 - BottomChrome.shared.cardInset)))
        }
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

/// The whole window, its safe areas put back, and the side ones.
private struct WindowGeometry: Equatable {
    let size: CGSize
    let sides: EdgeInsets
    let top: CGFloat

    init(_ proxy: GeometryProxy) {
        let insets = proxy.safeAreaInsets
        size = CGSize(width: proxy.size.width + insets.leading + insets.trailing,
                      height: proxy.size.height + insets.top + insets.bottom)
        sides = EdgeInsets(top: 0, leading: insets.leading, bottom: 0, trailing: insets.trailing)
        top = insets.top
    }
}

private struct WindowBottomInsetReader: ViewModifier {
    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { inset in
            guard BottomChrome.shared.windowBottomInset.map({ abs($0 - inset) > 0.5 }) ?? true else { return }
            BottomChrome.shared.windowBottomInset = inset
        }
        .onGeometryChange(for: WindowGeometry.self) { WindowGeometry($0) } action: { window in
            PlatformScreen.Window.shared.size = window.size
            PlatformScreen.Window.shared.sides = window.sides
            PlatformScreen.Window.shared.top = window.top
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
    /// Ten seconds without a scroll: the glow holds still. A page left open on the table
    /// drew thirty frames a second for nobody.
    @State private var idle = false

    private var player: AudioPlayer { AudioPlayer.shared }

    var body: some View {
        let paused = reduceMotion || !isOnScreen || idle || player.isShowingNowPlaying || scrolled >= Self.height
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
        // Restarted by every scroll and every return to the page; ten quiet seconds stop it.
        .task(id: "\(Int(scrolled / 8))-\(isOnScreen)") {
            idle = false
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { idle = true }
        }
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

// MARK: - List pages (2.0)

/// The head of every list a tab opens (Artists, Albums, Songs, Genres…): the tabs' big title
/// at the left, scrolling away with the list, its count under it, the song lists' Shuffle
/// and Play, then the sorts as chips, so how the list is ordered shows without a menu.
struct ListPageHeader<Buttons: View, Chips: View>: View {
    let title: Text
    var count: String?
    @ViewBuilder var buttons: () -> Buttons
    @ViewBuilder var chips: () -> Chips

    init(_ title: Text, count: String? = nil,
         @ViewBuilder buttons: @escaping () -> Buttons = { EmptyView() },
         @ViewBuilder chips: @escaping () -> Chips = { EmptyView() }) {
        self.title = title
        self.count = count
        self.buttons = buttons
        self.chips = chips
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                title
                    .auraDisplay(Pad.titleSize)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let count {
                    Text(count).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            if Buttons.self != EmptyView.self {
                HStack(spacing: 16) { buttons() }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
            }
            if Chips.self != EmptyView.self {
                // Still when the chips fit; only a row too long for the screen scrolls.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { chips() }
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) { chips() }
                            .padding(.horizontal, 16)
                    }
                    .scrollIndicators(.hidden)
                }
                .padding(.top, 14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
        .padding(.bottom, 10)
        .scrollEnter()
    }
}

/// One sort of a list page: white when it's the one in use. Tapped again, it flips the order
/// when the list has a direction, the arrow saying which.
struct ListChip: View {
    let label: Text
    let selected: Bool
    var ascending: Bool?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                label
                if selected, let ascending {
                    Image(systemName: ascending ? "arrow.up" : "arrow.down").font(.caption2.weight(.bold))
                }
            }
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(selected ? Color.black : Color.primary)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(selected ? Color.white : Color.primary.opacity(0.1), in: Capsule())
        }
        .buttonStyle(.borderless)
        .animation(.snappy(duration: 0.2), value: selected)
    }
}

/// One order of a list that can run both ways: picked, the list opens in it; tapped again,
/// it turns round, as the song lists' chips do.
struct SortChip<Order: Equatable>: View {
    let label: Text
    let order: Order
    @Binding var current: Order
    @Binding var reversed: Bool

    var body: some View {
        ListChip(label: label, selected: current == order, ascending: !reversed) {
            if current == order { reversed.toggle() } else { (current, reversed) = (order, false) }
        }
    }
}

/// The fast rail over a list or a grid, quiet at rest: the mark of the first row on screen.
private struct ListRail: ViewModifier {
    let marks: RailMarks
    let position: RailPosition
    let hiddenRows: Int
    let jump: (Int) -> Void
    @Environment(\.appAccentColor) private var accentColor

    func body(content: Content) -> some View {
        content.overlay(alignment: .trailing) {
            if !marks.titles.isEmpty {
                AlphabetIndexBar(titles: marks.titles, tint: accentColor, starts: marks.starts,
                                 position: position, hiddenRows: hiddenRows) { jump(marks.starts[$0]) }
                    // Under the bar's buttons, down to the mini player.
                    .padding(.top, 60)
                    .padding(.bottom, 64 + BottomChrome.shared.cardInset)
            }
        }
    }
}

extension View {
    /// `hiddenRows`: what sits above the first row you can read, two rows of two in a grid.
    func listRail(_ marks: RailMarks, position: RailPosition, hiddenRows: Int = 1,
                  jump: @escaping (Int) -> Void) -> some View {
        modifier(ListRail(marks: marks, position: position, hiddenRows: hiddenRows, jump: jump))
    }

    /// A list page's own bar: the title lives in the page, so the bar keeps only the back
    /// button, never a second, centred title.
    /// `top` is the room above the first row, the list's own when nil. With the bar beside the
    /// page (iPhone Duo) nothing is left at the top, so the title starts where the tabs' does.
    func listPageBar(_ title: Text, top: CGFloat? = nil) -> some View {
        // No scroll bar anywhere in the app: the appearance setting misses SwiftUI's lists.
        scrollIndicators(.hidden)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) } }
            .ignoresSafeArea(.container, edges: TabChrome.tabBarBeside ? .top : [])
            .contentMargins(.top, TabChrome.tabBarBeside ? TabChrome.contentTop : top, for: .scrollContent)
    }

    /// The header as the first row of a `List`, edge to edge, with no line under it.
    func listHeaderRow() -> some View {
        listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

/// A list page's search, in its bar beside the back button rather than in a band of its
/// own above the title: a magnifier that opens into a field, leftward.
struct BarSearchField: View {
    @Binding var text: String
    @Binding var open: Bool
    var prompt: LocalizedStringKey = "Search"

    /// The iPhone Duo's column of bars holds buttons, not a field: there it blew up into a ball.
    private var inColumn: Bool {
        let sides = PlatformScreen.Window.shared.sides
        return max(sides.leading, sides.trailing) > 0
    }

    var body: some View {
        HStack(spacing: 6) {
            Button {
                withAnimation(.snappy(duration: 0.3)) { open = true }
            } label: {
                // Closed on a search, the list stays filtered: the magnifier says so.
                Image(systemName: "magnifyingglass")
                    .symbolVariant(open || text.isEmpty ? .none : .circle.fill)
            }
            .accessibilityLabel(Text("Search"))
            .disabled(open && !inColumn)
            .popover(isPresented: Binding(get: { open && inColumn }, set: { if !$0 { open = false } })) {
                HStack(spacing: 10) { field }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .tint(.primary)
                    .presentationCompactAdaptation(.popover)
            }
            if open && !inColumn { field }
        }
        .tint(.primary)
    }

    private var field: some View {
        BarSearchText(text: $text, open: $open, prompt: prompt,
                      // Clear of the back button: wider, the field's glass ran into it and the two
                      // merged. 340 at most: unfolded, the Duo's bar holds the clock too. The bubble
                      // has no button beside it.
                      width: min(340, max(140, PlatformScreen.contentWidth - (inColumn ? 90 : 210))))
    }
}

/// The field itself, holding its own focus: a bubble is out of reach of its magnifier's.
private struct BarSearchText: View {
    @Binding var text: String
    @Binding var open: Bool
    let prompt: LocalizedStringKey
    let width: CGFloat
    @FocusState private var focused: Bool

    var body: some View {
        TextField(prompt, text: $text)
            .focused($focused)
            .onAppear { focused = true }
            .submitLabel(.search)
            .autocorrectionDisabled()
            .frame(width: width)
            .transition(.move(edge: .trailing).combined(with: .opacity))
        Button {
            text = ""
            focused = false
            withAnimation(.snappy(duration: 0.3)) { open = false }
        } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }
        .accessibilityLabel(Text("Cancel"))
    }
}

// MARK: - Reusable search field (for tabs with a custom big title)

/// A styled search box used where the native `.searchable` can't live (custom
/// headers hide the nav bar). Binds to a query string.
struct SearchFieldBar: View {
    @Binding var text: String
    var prompt: LocalizedStringKey = "Search"
    /// Set true from outside to have the keyboard up; set back once it is.
    var asked: Binding<Bool> = .constant(false)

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
        // Back on the tab, the search stays but the keyboard doesn't reopen.
        .onDisappear { isFocused = false }
        .task(id: asked.wrappedValue) {
            guard asked.wrappedValue else { return }
            // A field takes the keyboard only once its page is on screen.
            try? await Task.sleep(for: .milliseconds(500))
            isFocused = true
            asked.wrappedValue = false
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - Find in a list of songs

/// Finding a song in a long list: a playlist, a mix, a folder, an artist's songs. Title,
/// artist and album, case and accents aside; every word typed has to be in one of them.
enum FindInSongs {
    /// Below this the whole list is a couple of screens, and a field would only crowd it.
    static let minimum = 25

    struct Found {
        let index: Int
        let song: Song
    }

    /// The songs that match, each with its place in the full list: a result plays the whole
    /// list from there, as a tap on it unfiltered would.
    static func matches(_ songs: [Song], _ query: String) -> [Found] {
        let words = SongQuery.fold(query).split(whereSeparator: \.isWhitespace)
        let all = songs.enumerated().map { Found(index: $0.offset, song: $0.element) }
        guard !words.isEmpty else { return all }
        return all.filter { found in
            let text = SongQuery.fold("\(found.song.title) \(found.song.artist ?? "") \(found.song.album ?? "")")
            return words.allSatisfy { text.contains($0) }
        }
    }
}

/// Nothing in the list matches.
struct FindInSongsEmpty: View {
    let query: String

    var body: some View {
        ContentUnavailableView.search(text: query)
            .padding(.top, 24)
            .clearRow()
    }
}

extension View {
    /// Searching the page's own list, only on lists long enough to need it.
    func findInSongs(_ text: Binding<String>, count: Int) -> some View {
        modifier(FindInSongsBar(text: text, shown: count >= FindInSongs.minimum))
    }
}

/// In the bar, as on every list page: the system's own drawer lies over a title that is a row.
private struct FindInSongsBar: ViewModifier {
    @Binding var text: String
    let shown: Bool
    @State private var open = false

    func body(content: Content) -> some View {
        content.toolbar {
            if shown {
                ToolbarItem(placement: .topBarTrailing) {
                    BarSearchField(text: $text, open: $open, prompt: "Search these songs")
                }
            }
        }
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
            .sheetCanvas()
            .sheetBackground()
            .auraSettleTopBar()
    }

    /// The page's grey and glow behind a sheet's list, unless the sheet sits on the cover.
    func sheetCanvas() -> some View { modifier(SheetCanvas()) }
    /// The sheet's own grey, unless the player put its cover there (`coverSheet`).
    func sheetBackground() -> some View { modifier(SheetBackground()) }
}

private struct CoverSheetKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// A sheet opened from the player: its cover's colours, not the page's grey.
    var coverSheet: Bool {
        get { self[CoverSheetKey.self] }
        set { self[CoverSheetKey.self] = newValue }
    }
}

private struct SheetCanvas: ViewModifier {
    @Environment(\.coverSheet) private var cover
    func body(content: Content) -> some View {
        if cover { content } else { content.tabRootCanvas() }
    }
}

private struct SheetBackground: ViewModifier {
    @Environment(\.coverSheet) private var cover
    func body(content: Content) -> some View {
        if cover { content } else { content.presentationBackground(Color.themeBg) }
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

/// A page read to its end stays at its end when the fetch card comes up: the list's foot
/// grows by the card's height, but a list already scrolled to the bottom would otherwise
/// keep its place, its last rows now under the card.
struct FollowsFetchCard: ViewModifier {
    @State private var atEnd = false

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
                .onScrollGeometryChange(for: Bool.self) { geo in
                    geo.contentOffset.y + geo.containerSize.height >= geo.contentSize.height + geo.contentInsets.bottom - 24
                } action: { _, end in atEnd = end }
                .onChange(of: BottomChrome.shared.cardInset) { old, new in
                    guard new > old, atEnd else { return }
                    Task { @MainActor in
                        // After the foot has grown.
                        try? await Task.sleep(for: .milliseconds(60))
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) {
                            proxy.scrollTo(ListEndSpacer.anchor, anchor: .bottom)
                        }
                    }
                }
        }
    }
}

extension View {
    func followsFetchCard() -> some View { modifier(FollowsFetchCard()) }
}

// MARK: - A cover page's colour behind the bottom bar

/// Each page holds its own colour: an album opened from an artist appears before the artist's
/// page leaves, which took the album's colour away with its own.
private struct BottomChromeTint: ViewModifier {
    let color: Color
    @State private var id = UUID()

    func body(content: Content) -> some View {
        let chrome = BottomChrome.shared
        content
            .onAppear { chrome.pageTintOwner = id; chrome.pageTint = color }
            .onChange(of: color) { _, new in if chrome.pageTintOwner == id { chrome.pageTint = new } }
            .onDisappear {
                guard chrome.pageTintOwner == id else { return }
                chrome.pageTintOwner = nil
                chrome.pageTint = nil
            }
    }
}

extension View {
    func tintsBottomChrome(_ color: Color) -> some View { modifier(BottomChromeTint(color: color)) }
}
