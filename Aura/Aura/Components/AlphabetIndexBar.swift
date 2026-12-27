import SwiftUI
import UIKit

/// Contacts-style fast-scroll rail pinned to the trailing edge of a long list.
/// Tap a letter or drag along the rail to jump; the host resolves the title to a row
/// and scrolls. Deliberately *not* a scrollbar: the rail is an index over the list's
/// sort key, so it only makes sense while that key is alphabetical.
///
/// The host owns the scrolling because only it knows how its rows are keyed and how
/// many are currently materialised — a paginated list has to widen its window before
/// the target row exists to scroll to.
/// Which rows of a long list are on screen, for its letter rail. Its own object so that rows
/// scrolling in and out redraw the rail alone, never the list.
@Observable
final class RailPosition {
    /// The first row on screen.
    private(set) var top = 0
    @ObservationIgnored private var visible = Set<Int>()

    func appeared(_ index: Int) { visible.insert(index); settle() }
    func disappeared(_ index: Int) { visible.remove(index); settle() }

    private func settle() {
        guard let first = visible.min(), first != top else { return }
        top = first
    }
}

struct AlphabetIndexBar: View {
    let titles: [String]
    var tint: Color = .accentColor
    /// Where each title's rows start, alongside `titles`, and which rows are on screen: with
    /// both, the rail stays quiet at rest and shows only the letter you're in.
    var starts: [Int] = []
    var position: RailPosition?
    /// Rows the list draws under the bar at its top: the letter shown is that of the first
    /// row you can read, not of the ones behind the bar (released on O, the rail fell back
    /// to N because two N rows sat under the buttons).
    var hiddenRows = 0
    /// The list's length, with `starts`, for scrubbing within a letter: given `onScrub`, the
    /// finger's place inside a letter's band picks a row among that letter's songs, so a long
    /// T can be run through down to "Ten More Days" instead of jumping from T straight to U.
    var total = 0
    var onScrub: ((Int) -> Void)? = nil
    /// What the letter under the finger reads while scrubbing, from the row reached: a
    /// decade's band shows the exact year the finger has got to.
    var scrubLabel: ((Int) -> String)? = nil
    /// The place, in `titles`, of the mark touched: two Decembers read the same.
    let onSelect: (Int) -> Void

    @State private var active: Int?
    /// Where the finger is on the rail, nil when it isn't on it.
    @State private var fingerY: CGFloat?
    @State private var railHeight: CGFloat = 1
    /// The row the finger last asked for, so a still finger asks nothing more.
    @State private var lastRow: Int?
    @State private var scrubText: String?

    /// The letters spread over the height the list gives the rail, never looser than this.
    private let maxRow: CGFloat = 26
    private var rowHeight: CGFloat {
        guard !titles.isEmpty else { return maxRow }
        // Sized for a full A to Z, so every sort spaces its letters alike.
        return min(maxRow, railHeight / CGFloat(max(27, titles.count)))
    }

    /// At the list's top the rail stays out of its head, whose chips it would sit on.
    private var atTop: Bool { position?.top == 0 }

    /// The letter of the first row on screen.
    private var currentIndex: Int? {
        guard let position, starts.count == titles.count else { return nil }
        // ponytail: a fixed count of rows under the bar; measure the bar if row heights vary a lot.
        let probe = position.top + hiddenRows
        return starts.lastIndex { $0 <= probe } ?? 0
    }

    var body: some View {
        GeometryReader { geo in
            let row = rowHeight
            let top = (geo.size.height - row * CGFloat(titles.count)) / 2
            let current = currentIndex
            ZStack(alignment: .topTrailing) {
                ForEach(Array(titles.enumerated()), id: \.offset) { i, title in
                    let lift = magnification(at: top + row * (CGFloat(i) + 0.5))
                    Text(active == i ? (scrubText ?? title) : title)
                        .font(.system(size: 11, weight: .semibold))
                        .fixedSize()
                        // Over a grid (two rows of two under the bar) the rail runs on the covers,
                        // white ones included, where a translucent grey disappears.
                        .foregroundStyle(active == i ? tint : hiddenRows > 2 ? Color.primary : Color.secondary)
                        .shadow(color: Color.themeBg, radius: 1)
                        .shadow(color: Color.themeBg, radius: 3)
                        // At rest only the letter you're in shows, its neighbours fading out
                        // along the same bell; touched, the whole rail comes up.
                        .opacity(fingerY != nil || current == nil ? 1 : atTop ? 0 : restOpacity(i, current!))
                        .scaleEffect(1 + 1.4 * lift, anchor: .trailing)
                        // The letters under the finger swell and lean out to the left, like a
                        // lens passing over the rail, so the one picked reads past the thumb.
                        .offset(x: -30 * lift)
                        .frame(width: 22, height: row, alignment: .trailing)
                        // Off the edge of the screen: flush with it, a month looked cut.
                        .padding(.trailing, 4)
                        .offset(y: top + row * CGFloat(i))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topTrailing)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        fingerY = value.location.y
                        select(atY: value.location.y - top)
                    }
                    .onEnded { _ in
                        fingerY = nil
                        active = nil
                        lastRow = nil
                        scrubText = nil
                    }
            )
            .onAppear { railHeight = geo.size.height }
            .onChange(of: geo.size.height) { railHeight = $1 }
        }
        .frame(width: 28)
        // A tick under the finger at each new letter.
        .sensoryFeedback(.selection, trigger: active) { _, new in new != nil }
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: fingerY)
        .animation(.easeOut(duration: 0.2), value: currentIndex)
        .animation(.easeOut(duration: 0.2), value: atTop)
        .accessibilityLabel("Fast scroll index")
    }

    private func restOpacity(_ i: Int, _ current: Int) -> Double {
        let d = Double(i - current)
        return 0.9 * exp(-(d * d) / 1.6)
    }

    /// How much a letter centred at `y` swells: a bell curve around the finger, three
    /// letters wide either side, nothing at rest.
    private func magnification(at y: CGFloat) -> CGFloat {
        guard let fingerY else { return 0 }
        let sigma = rowHeight * 1.6
        let d = y - fingerY
        return exp(-(d * d) / (2 * sigma * sigma))
    }

    private func select(atY y: CGFloat) {
        guard !titles.isEmpty else { return }
        let position = y / rowHeight
        let index = min(max(Int(position), 0), titles.count - 1)
        if index != active {
            active = index
            if onScrub == nil { onSelect(index) }
        }
        guard let onScrub, starts.count == titles.count else { return }
        let start = starts[index]
        let end = index + 1 < starts.count ? starts[index + 1] : total
        let within = min(max(position - CGFloat(index), 0), 0.999)
        let row = start + Int(within * CGFloat(max(end - start, 0)))
        guard row != lastRow else { return }
        lastRow = row
        scrubText = scrubLabel?(row)
        onScrub(row)
    }
}

// MARK: - Index keys

/// A list's rail: its marks, and the row each one starts at.
struct RailMarks: Equatable {
    var titles: [String] = []
    var starts: [Int] = []

    init() {}

    /// From the mark each row files under. A list a couple of screens long has none.
    init(_ marks: [String], minimum: Int = 50) {
        guard marks.count > minimum else { return }
        var seen = Set<String>()
        for (i, mark) in marks.enumerated() where seen.insert(mark).inserted {
            titles.append(Self.label(mark))
            starts.append(i)
        }
    }

    /// Dates by month ("2026-12"), or by year once there are too many months to read.
    static func dates(_ dates: [String?]) -> [String] {
        let months = dates.map { String(($0 ?? "#").prefix(7)) }
        return Set(months).count <= 36 ? months : months.map { String($0.prefix(4)) }
    }

    /// "2026-12" as "Dec", or "Dec 2026" under the finger; a letter or a year stays itself.
    static func label(_ mark: String, withYear: Bool = false) -> String {
        let parts = mark.split(separator: "-")
        guard parts.count == 2, let month = Int(parts[1]), (1...12).contains(month) else { return mark }
        let name = Calendar.current.shortStandaloneMonthSymbols[month - 1]
        return withYear ? "\(name) \(parts[0])" : name
    }
}

enum AlphabetIndex {
    /// The rail bucket a string falls into: an unaccented A–Z initial, or "#" for
    /// digits, symbols and non-Latin scripts. Accents fold so "Étienne" files under E
    /// rather than being exiled to "#".
    static func key(for value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let folded = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                     locale: Locale(identifier: "en_US"))
        guard let first = folded.uppercased().first, first.isLetter, first.isASCII else { return "#" }
        return String(first)
    }

    /// The rail for a set of values: "#" first (matching how `localizedCompare` sorts
    /// digits and symbols ahead of letters), then only the letters actually present —
    /// a rail full of dead letters is worse than a short accurate one.
    static func titles(for values: [String]) -> [String] {
        let present = Set(values.map(key(for:)))
        let letters = (65...90).compactMap { UnicodeScalar($0).map { String(Character($0)) } }
        return (present.contains("#") ? ["#"] : []) + letters.filter { present.contains($0) }
    }
}
