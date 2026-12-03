#if os(iOS)
import SwiftUI

// The story's playful screens, each on its own: they take the numbers and say when the
// listener has done their part.

// MARK: - Guess the time

/// A slider to guess the time listened, then how close it was.
struct GuessTime: View {
    let truth: Int
    let question: LocalizedStringKey
    let onDone: (_ close: Bool) -> Void
    @State private var guess: Double = 0
    @State private var answered = false
    /// The slider's top, a random stretch above the truth: a fixed one gave the answer away.
    @State private var upper: Double = 10

    var body: some View {
        VStack(spacing: 26) {
            Text(question).font(AppTypography.display(34, relativeTo: .largeTitle))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Text(verbatim: Int(guess).formatted())
                .font(AppTypography.display(88, relativeTo: .largeTitle)).monospacedDigit()
                .contentTransition(.numericText(value: guess))
                .lineLimit(1).minimumScaleFactor(0.5)
            Slider(value: $guess, in: 0...upper, step: max(1, (upper / 60).rounded()))
                .tint(.white).disabled(answered)
                .onChange(of: guess) { UISelectionFeedbackGenerator().selectionChanged() }
            if answered {
                Text(verdict).font(AppTypography.display(36, relativeTo: .title))
                    .transition(.scale.combined(with: .opacity))
            } else {
                Button { lock() } label: {
                    Text("Lock it in").font(.headline).foregroundStyle(.black)
                        .padding(.horizontal, 30).padding(.vertical, 14)
                        .background(.white, in: Capsule())
                }
            }
        }
        .onAppear {
            upper = Double(max(10, Int(Double(truth) * Double.random(in: 2.2...3.6))))
            // Starts well away from the answer, on whichever side has more room.
            let share = Double(truth) / upper
            guess = (upper * (share < 0.5 ? Double.random(in: 0.7...0.9) : Double.random(in: 0.05...0.2))).rounded()
        }
    }

    private var miss: Double { abs(guess - Double(truth)) / Double(max(truth, 1)) }

    private var verdict: LocalizedStringKey { miss < 0.1 ? "Spot on!" : miss < 0.35 ? "Close!" : "Not quite" }

    private func lock() {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) { answered = true }
        UINotificationFeedbackGenerator().notificationOccurred(miss < 0.35 ? .success : .warning)
        onDone(miss < 0.35)
    }
}

// MARK: - Odometer

/// The number rolling into place digit by digit, like a car's mileage, the left ones last.
struct Odometer: View {
    let value: Int
    var size: CGFloat = 80
    @State private var rolled = false

    var body: some View {
        let chars = Array(value.formatted())
        let height = size * 1.08
        HStack(spacing: 1) {
            ForEach(chars.indices, id: \.self) { i in
                if let digit = chars[i].wholeNumberValue {
                    VStack(spacing: 0) {
                        ForEach(0..<10, id: \.self) { n in
                            Text(verbatim: "\(n)").frame(height: height)
                        }
                    }
                    .offset(y: rolled ? -CGFloat(digit) * height : 0)
                    .frame(height: height, alignment: .top)
                    .clipped()
                    .animation(.spring(response: 1.1 + Double(chars.count - i) * 0.22, dampingFraction: 0.9)
                        .delay(0.15), value: rolled)
                } else {
                    Text(String(chars[i]))
                }
            }
        }
        .font(AppTypography.display(size, relativeTo: .largeTitle)).monospacedDigit()
        .padding(.horizontal, 12).padding(.vertical, 4)
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
        .onAppear {
            rolled = true
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
    }
}

// MARK: - Higher or lower

/// Two artists side by side: which one was played more? A few rounds, then the score.
struct HigherLower: View {
    let artists: [ListeningStats.RankedArtist]
    let onFinish: (_ perfect: Bool) -> Void
    @State private var round = 0
    @State private var score = 0
    @State private var picked: Int?
    /// Which round shows the higher one on top, drawn once: a fixed order taught the answer.
    @State private var flips = (0..<3).map { _ in Bool.random() }

    static func pairs(count: Int) -> [(Int, Int)] {
        // Never the top artist: their slide has just named them, the round would be a giveaway.
        [(3, 1), (2, 4), (6, 5)].filter { $0.0 < count && $0.1 < count }
    }

    var body: some View {
        let pairs = Self.pairs(count: artists.count)
        VStack(spacing: 28) {
            if round < pairs.count {
                VStack(spacing: 8) {
                    Text("Who did you play more?").font(AppTypography.display(34, relativeTo: .largeTitle))
                        .multilineTextAlignment(.center)
                    Text("Round \(round + 1) of \(pairs.count)").font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
                let a = artists[pairs[round].0], b = artists[pairs[round].1]
                let pair = flips[round] ? [b, a] : [a, b]
                // A tie has no wrong answer.
                let winner: Int? = pair[0].plays == pair[1].plays ? nil : (pair[0].plays > pair[1].plays ? 0 : 1)
                VStack(spacing: 10) { ForEach(0..<2, id: \.self) { side in
                    Button { pick(side, winner: winner) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(pair[side].name).font(AppTypography.display(30, relativeTo: .title))
                                .lineLimit(1).minimumScaleFactor(0.6)
                            Spacer(minLength: 0)
                            Text("\(pair[side].plays) plays").font(.headline).monospacedDigit()
                                .opacity(picked == nil ? 0 : 0.85)
                        }
                        .padding(.horizontal, 22).padding(.vertical, 18)
                        .background(fill(side: side, winner: winner), in: RoundedRectangle(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                    .disabled(picked != nil)
                    if side == 0 { Text("or").font(.headline).foregroundStyle(.white.opacity(0.5)) }
                } }
                .id(round)
                .transition(.push(from: .trailing))
            } else {
                Text("Your score").font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
                Text(verbatim: "\(score)/\(pairs.count)").font(AppTypography.display(110, relativeTo: .largeTitle))
                Text(score == pairs.count ? "You know yourself by heart." : "Your ears can still surprise you.")
                    .font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            }
        }
    }

    private func fill(side: Int, winner: Int?) -> Color {
        guard let picked else { return .black.opacity(0.3) }
        if winner == nil || side == winner { return Color(red: 0.2, green: 0.7, blue: 0.4) }
        return side == picked ? Color(red: 0.85, green: 0.3, blue: 0.3) : .black.opacity(0.3)
    }

    private func pick(_ side: Int, winner: Int?) {
        let total = Self.pairs(count: artists.count).count
        let right = winner == nil || side == winner
        withAnimation(.snappy) { picked = side }
        if right { score += 1 }
        UINotificationFeedbackGenerator().notificationOccurred(right ? .success : .error)
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { picked = nil; round += 1 }
            if round >= total { onFinish(score == total) }
        }
    }
}

// MARK: - Polaroid

/// An instant photo just out of the camera, blank until rubbed: the picture comes up
/// through the white, from sepia to colour.
struct PolaroidReveal: View {
    let image: UIImage?
    let name: String
    let onReveal: () -> Void
    @State private var strokes: [[CGPoint]] = []
    /// Which cells of an 8 × 8 grid a finger has crossed: past half, the rest falls away.
    @State private var wiped = Set<Int>()
    @State private var developed = false
    @State private var ejected = false
    private static let side: CGFloat = 232

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Picture and white in one canvas: nothing of the photo can show before the rub.
            Canvas { ctx, size in
                let rect = CGRect(origin: .zero, size: size)
                if let image {
                    ctx.draw(Image(uiImage: image).resizable(), in: fill(image.size, into: rect))
                } else {
                    ctx.fill(Path(rect), with: .color(.gray))
                }
                guard !developed else { return }
                ctx.drawLayer { layer in
                    layer.fill(Path(rect), with: .color(Color(white: 0.9)))
                    layer.blendMode = .clear
                    for stroke in strokes {
                        var path = Path()
                        path.addLines(stroke)
                        if stroke.count == 1, let p = stroke.first {
                            path.addEllipse(in: CGRect(x: p.x - 26, y: p.y - 26, width: 52, height: 52))
                        }
                        layer.stroke(path, with: .color(.black), style: StrokeStyle(lineWidth: 52, lineCap: .round, lineJoin: .round))
                    }
                }
            }
            .frame(width: Self.side, height: Self.side)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard !developed else { return }
                    if value.translation == .zero { strokes.append([]) }
                    if strokes.isEmpty { strokes.append([]) }
                    strokes[strokes.count - 1].append(value.location)
                    wipe(at: value.location)
                })
            Text(verbatim: name).font(AppTypography.display(26, relativeTo: .title))
                .foregroundStyle(Color(white: 0.15)).lineLimit(1).minimumScaleFactor(0.6)
                .opacity(developed ? 1 : 0)
                .frame(height: 30)
        }
        .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 16)
        .background(Color(white: 0.97), in: RoundedRectangle(cornerRadius: 3))
        .shadow(color: .black.opacity(0.45), radius: 22, y: 14)
        .rotationEffect(.degrees(developed ? -2 : -5))
        .offset(y: ejected ? 0 : 60)
        .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.85)) { ejected = true } }
    }

    private func fill(_ size: CGSize, into rect: CGRect) -> CGRect {
        let scale = max(rect.width / size.width, rect.height / size.height)
        let w = size.width * scale, h = size.height * scale
        return CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }

    private func wipe(at p: CGPoint) {
        let cell = Self.side / 8
        for dx in -1...1 { for dy in -1...1 {
            let x = Int(p.x / cell) + dx, y = Int(p.y / cell) + dy
            guard (0..<8).contains(x), (0..<8).contains(y) else { continue }
            if wiped.insert(y * 8 + x).inserted, wiped.count % 6 == 0 { UISelectionFeedbackGenerator().selectionChanged() }
        } }
        if wiped.count >= 34 {
            withAnimation(.easeOut(duration: 0.45)) { developed = true }
            onReveal()
        }
    }
}

// MARK: - Calendar

/// Every day of the period as a square, lit by how much was played, filling in day by
/// day; the longest run glows gold. A tap names the day.
struct ListeningCalendar: View {
    let counts: [Date: Int]
    let period: WrappedPeriod
    let streakStart: Date?
    let streak: Int
    let tint: Color
    @State private var start = Date()
    @State private var picked: Int?

    private var days: [Date] {
        let cal = Calendar.current
        var comps = DateComponents()
        switch period {
        case .year(let y): comps.year = y; comps.month = 1
        case .month(let y, let m): comps.year = y; comps.month = m
        }
        comps.day = 1
        guard let first = cal.date(from: comps),
              let end = cal.date(byAdding: period.isYear ? .year : .month, value: 1, to: first) else { return [] }
        return sequence(first: first) { cal.date(byAdding: .day, value: 1, to: $0) }.prefix { $0 < end }.map { $0 }
    }

    var body: some View {
        let days = days
        let columns = period.isYear ? 21 : 7
        let rows = (days.count + columns - 1) / columns
        let most = max(1, counts.values.max() ?? 1)
        let streakRange: ClosedRange<Date>? = streakStart.flatMap { s in
            Calendar.current.date(byAdding: .day, value: max(0, streak - 1), to: s).map { s...$0 }
        }
        VStack(spacing: 14) {
            // Stops redrawing once every day is in.
            TimelineView(.animation(paused: filled)) { context in
                let shown = filled ? days.count : Int(context.date.timeIntervalSince(start) * 160)
                Canvas { canvas, size in
                    let cell = size.width / CGFloat(columns)
                    for (i, day) in days.enumerated() where i < shown {
                        let rect = CGRect(x: CGFloat(i % columns) * cell, y: CGFloat(i / columns) * cell,
                                          width: cell - 3, height: cell - 3)
                        let level = Double(counts[day] ?? 0) / Double(most)
                        let gold = streakRange?.contains(day) == true
                        let color = gold ? Color.orange.opacity(0.45 + level * 0.55)
                            : level == 0 ? Color.white.opacity(0.07) : tint.opacity(0.25 + level * 0.75)
                        canvas.fill(Path(roundedRect: rect, cornerRadius: cell * 0.22), with: .color(color))
                        if i == picked { canvas.stroke(Path(roundedRect: rect, cornerRadius: cell * 0.22), with: .color(.white), lineWidth: 2) }
                    }
                }
            }
            .aspectRatio(CGFloat(columns) / CGFloat(rows), contentMode: .fit)
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in pick(at: tap.location, columns: columns, count: days.count) })
            .background(GeometryReader { geo in Color.clear.preference(key: WidthKey.self, value: geo.size.width) })
            .onPreferenceChange(WidthKey.self) { width = $0 }
            Group {
                if let picked, days.indices.contains(picked) {
                    Text(verbatim: "\(days[picked].formatted(.dateTime.day().month(.wide))) · ")
                    + Text("\(counts[days[picked]] ?? 0) plays")
                } else if streak > 1 {
                    Text(Image(systemName: "flame.fill")).foregroundStyle(.orange) + Text(verbatim: " ")
                    + Text("\(streak) days in a row")
                }
            }
            .font(.headline)
            .contentTransition(.opacity)
        }
        .onAppear { start = Date() }
        .task {
            if !reduceMotion { try? await Task.sleep(for: .seconds(Double(days.count) / 160 + 0.1)) }
            filled = true
        }
    }

    @State private var filled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 1
    private struct WidthKey: PreferenceKey {
        static var defaultValue: CGFloat = 1
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
    }

    private func pick(at point: CGPoint, columns: Int, count: Int) {
        let cell = width / CGFloat(columns)
        let i = Int(point.y / cell) * columns + Int(point.x / cell)
        guard (0..<count).contains(i) else { return }
        withAnimation(.snappy) { picked = i }
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

extension WrappedPeriod {
    var isYear: Bool { if case .year = self { true } else { false } }
}

// MARK: - Clock

/// The day as a clock: a bar for each hour, as long as that hour was busy, and the hand
/// sweeping round to the favourite.
struct ListeningClock: View {
    let hours: [Int]
    let favorite: Int
    let tint: Color
    /// The hour tapped, lit in place of the favourite.
    @Binding var picked: Int?
    @State private var grown = 0.0

    var body: some View {
        let most = Double(max(1, hours.max() ?? 1))
        ZStack {
            let lit = picked ?? favorite
            ForEach(0..<24, id: \.self) { h in
                let length = 14 + 70 * Double(hours[h]) / most * grown
                Capsule()
                    .fill(h == lit ? tint : .white.opacity(0.75))
                    .frame(width: 9, height: length)
                    .offset(y: -50 - length / 2)
                    .rotationEffect(.degrees(Double(h) * 15))
                    .shadow(color: h == lit ? tint : .clear, radius: 10)
            }
            Capsule().fill(.white).frame(width: 4, height: 44).offset(y: -22)
                .rotationEffect(.degrees(Double(lit) * 15 * grown))
            Circle().fill(.white).frame(width: 12)
        }
        .frame(width: 270, height: 270)
        .contentShape(Circle())
        // The hour under the finger, read from its angle round the centre.
        .gesture(SpatialTapGesture().onEnded { tap in
            let angle = atan2(tap.location.x - 135, 135 - tap.location.y)
            let hour = (Int((angle * 12 / .pi).rounded()) + 24) % 24
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { picked = hour }
            UISelectionFeedbackGenerator().selectionChanged()
        })
        .onAppear { withAnimation(.spring(response: 1.5, dampingFraction: 0.8).delay(0.2)) { grown = 1 } }
    }

    /// A name for the time of day the music happens.
    static func persona(hour: Int) -> String {
        switch hour {
        case 5..<10: String(localized: "The Early Bird")
        case 10..<17: String(localized: "The Daydreamer")
        case 17..<22: String(localized: "The Twilight Soul")
        default: String(localized: "The Night Owl")
        }
    }
}

// MARK: - Months

/// Twelve equaliser bars, one a month, springing up; a tap names the month's artist.
struct MonthBars: View {
    let counts: [Int]
    let artists: [String?]
    let tint: Color
    var onPick: (Int) -> Void = { _ in }
    @State private var up = false
    @State private var picked: Int?

    var body: some View {
        let most = Double(max(1, counts.max() ?? 1))
        let best = counts.indices.max { counts[$0] < counts[$1] } ?? 0
        let shown = picked ?? best
        let symbols = Calendar.current.veryShortStandaloneMonthSymbols
        VStack(spacing: 18) {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(0..<12, id: \.self) { m in
                    VStack(spacing: 6) {
                        Capsule()
                            .fill(LinearGradient(colors: [.white, m == shown ? tint : tint.opacity(0.55)],
                                                 startPoint: .top, endPoint: .bottom))
                            .frame(height: up ? max(8, 220 * Double(counts[m]) / most) : 8)
                            .animation(.spring(response: 0.7, dampingFraction: 0.6).delay(Double(m) * 0.06), value: up)
                        Text(verbatim: symbols[m]).font(.caption.weight(.bold))
                            .foregroundStyle(.white.opacity(m == shown ? 1 : 0.55))
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.snappy) { picked = m }
                        UISelectionFeedbackGenerator().selectionChanged()
                        onPick(m)
                    }
                }
            }
            .frame(height: 250, alignment: .bottom)
            VStack(spacing: 4) {
                Text(verbatim: Calendar.current.standaloneMonthSymbols[shown].capitalized)
                    .font(AppTypography.display(36, relativeTo: .title))
                if let artist = artists[shown] {
                    Text(verbatim: artist).font(.headline).foregroundStyle(.white.opacity(0.75))
                }
            }
            .contentTransition(.opacity)
        }
        .onAppear { up = true }
    }
}

// MARK: - Album wall

/// The covers of the year falling into a wall, one after the other.
struct AlbumWall: View {
    let images: [UIImage?]
    var picked: Int?
    var onPick: (Int) -> Void = { _ in }
    @State private var shown = false

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
            ForEach(images.indices, id: \.self) { i in
                Group {
                    if let image = images[i] {
                        Image(uiImage: image).resizable()
                    } else {
                        Color.white.opacity(0.1)
                    }
                }
                .aspectRatio(1, contentMode: .fill)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(.white, lineWidth: picked == i ? 2.5 : 0))
                .scaleEffect(picked == i ? 1.12 : 1)
                .opacity(picked == nil || picked == i ? 1 : 0.45)
                .zIndex(picked == i ? 1 : 0)
                .scaleEffect(shown ? 1 : 1.6)
                .opacity(shown ? 1 : 0)
                .rotationEffect(.degrees(shown ? 0 : Double(i % 3 - 1) * 12))
                .animation(.spring(response: 0.5, dampingFraction: 0.7).delay(shown ? 0 : Double(i) * 0.05), value: shown)
                .animation(.spring(response: 0.35, dampingFraction: 0.75), value: picked)
                .onTapGesture {
                    UISelectionFeedbackGenerator().selectionChanged()
                    onPick(i)
                }
            }
        }
        .onAppear { shown = true }
    }
}

// MARK: - Tarot

/// Three cards face down; each tap turns one over.
struct TarotDraw: View {
    struct Card { let symbol: String; let title: String; let line: String }
    let cards: [Card]
    let tint: Color
    let onAllTurned: () -> Void
    @State private var turned = Set<Int>()
    @State private var last: Int?

    var body: some View {
        VStack(spacing: 24) {
            HStack(spacing: 10) {
                ForEach(cards.indices, id: \.self) { i in
                    card(i)
                        .offset(y: last == i ? -10 : 0)
                        .onTapGesture { turn(i) }
                }
            }
            VStack(spacing: 6) {
                if let last {
                    Text(verbatim: cards[last].title).font(AppTypography.display(34, relativeTo: .title))
                    Text(verbatim: cards[last].line).font(.headline).foregroundStyle(.white.opacity(0.75))
                }
            }
            .multilineTextAlignment(.center)
            .frame(minHeight: 80)
            .id(last)
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
        }
    }

    private func card(_ i: Int) -> some View {
        let face = turned.contains(i)
        return ZStack {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(.white)
                VStack(spacing: 10) {
                    Image(systemName: cards[i].symbol).font(.system(size: 30, weight: .semibold)).foregroundStyle(tint)
                    Text(verbatim: cards[i].title).font(AppTypography.display(17, relativeTo: .headline))
                        .foregroundStyle(.black).multilineTextAlignment(.center).minimumScaleFactor(0.6)
                }
                .padding(8)
            }
            .opacity(face ? 1 : 0)
            .rotation3DEffect(.degrees(face ? 0 : -180), axis: (0, 1, 0), perspective: 0.5)
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(LinearGradient(colors: [tint, tint.mix(with: .black, by: 0.55)], startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: 7).stroke(.white.opacity(0.6), lineWidth: 1.5).padding(6)
                Image(systemName: "sparkle").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
                    .offset(y: -58)
                Image("LaunchGlyph").resizable().scaledToFit().frame(width: 34)
                Image(systemName: "sparkle").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
                    .offset(y: 58)
            }
            .opacity(face ? 0 : 1)
            .rotation3DEffect(.degrees(face ? 180 : 0), axis: (0, 1, 0), perspective: 0.5)
        }
        .frame(width: 100, height: 168)
        .shadow(color: .black.opacity(0.4), radius: 12, y: 8)
        .contentShape(Rectangle())
    }

    private func turn(_ i: Int) {
        guard !turned.contains(i) else { withAnimation(.snappy) { last = i }; return }
        withAnimation(.spring(response: 0.7, dampingFraction: 0.75)) { _ = turned.insert(i); last = i }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if turned.count == cards.count { onAllTurned() }
    }
}

// MARK: - Badges

/// Achievements for the year: the earned ones lit, the rest padlocked for next time.
struct BadgeGrid: View {
    struct Badge { let symbol: String; let title: LocalizedStringKey; let line: Text; let earned: Bool }
    let badges: [Badge]
    let tint: Color
    var onTap: (_ earned: Bool) -> Void = { _ in }
    @State private var popped: Int?

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(badges.indices, id: \.self) { i in
                let badge = badges[i]
                VStack(spacing: 8) {
                    Image(systemName: badge.earned ? badge.symbol : "lock.fill")
                        .font(.system(size: 22, weight: .bold))
                        .frame(width: 52, height: 52)
                        .background(badge.earned ? tint : .white.opacity(0.12), in: Circle())
                    Text(badge.title).font(AppTypography.display(20, relativeTo: .headline))
                    badge.line.font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(.black.opacity(badge.earned ? 0.3 : 0.5), in: RoundedRectangle(cornerRadius: 16))
                .opacity(badge.earned ? 1 : 0.55)
                .scaleEffect(popped == i ? 1.08 : 1)
                .rotationEffect(.degrees(popped == i && !badge.earned ? 3 : 0))
                .riseInBadge(Double(i) * 0.18)
                .onTapGesture {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.4)) { popped = i }
                    Task {
                        try? await Task.sleep(for: .milliseconds(260))
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { if popped == i { popped = nil } }
                    }
                    if badge.earned { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
                    else { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
                    onTap(badge.earned)
                }
            }
        }
    }
}

private extension View {
    func riseInBadge(_ delay: Double) -> some View { modifier(DropIn(delay: delay)) }
}

private struct DropIn: ViewModifier {
    let delay: Double
    @State private var shown = false
    func body(content: Content) -> some View {
        content.scaleEffect(shown ? 1 : 0.6).opacity(shown ? 1 : 0)
            .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.6).delay(delay)) { shown = true } }
    }
}

// MARK: - Aura

/// The year's colour: the genres' energy turned into a hue, calm blues to fiery reds,
/// moving as soft light.
struct AuraGlow: View {
    let hues: [(hue: Double, weight: Double)]
    /// Where a finger rests on the light, a glow of the first hue follows it.
    var touch: CGPoint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, size in
                canvas.addFilter(.blur(radius: 50))
                for (i, item) in hues.enumerated() {
                    let phase = Double(i) * 1.7
                    let x = size.width / 2 + cos(t * 0.5 + phase) * size.width * 0.25
                    let y = size.height / 2 + sin(t * 0.37 + phase * 1.3) * size.height * 0.25
                    let r = size.width * (0.3 + item.weight * 0.5)
                    canvas.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                                with: .color(Color(hue: item.hue, saturation: 0.85, brightness: 0.95).opacity(0.85)))
                }
                if let touch, let first = hues.first {
                    let r = size.width * 0.32
                    canvas.fill(Path(ellipseIn: CGRect(x: touch.x - r, y: touch.y - r, width: r * 2, height: r * 2)),
                                with: .color(Color(hue: first.hue, saturation: 0.6, brightness: 1).opacity(0.9)))
                }
            }
        }
        .ignoresSafeArea()
    }

    /// Calm genres sit blue, wild ones red; the plays weigh each in.
    static func hues(for genres: [ListeningStats.RankedGenre]) -> [(hue: Double, weight: Double)] {
        let top = Array(genres.prefix(4))
        let total = Double(max(1, top.reduce(0) { $0 + $1.plays }))
        return top.map { genre in
            let energy = Energy.score(genre: genre.name)
            return ((0.62 + energy * 0.36).truncatingRemainder(dividingBy: 1), Double(genre.plays) / total)
        }
    }

    static func name(for hue: Double) -> LocalizedStringKey {
        switch hue {
        case 0.9..., ..<0.03: "Ruby"
        case ..<0.1: "Amber"
        case ..<0.18: "Gold"
        case ..<0.45: "Jade"
        case ..<0.58: "Ocean"
        case ..<0.7: "Indigo"
        case ..<0.8: "Violet"
        default: "Rose"
        }
    }
}

// MARK: - Typewriter

/// A sentence typed out a letter at a time, its figures in the slide's colour.
struct Typewriter: View {
    let text: String
    let tint: Color
    @State private var count = 0

    var body: some View {
        Text(attributed)
            .font(AppTypography.display(38, relativeTo: .largeTitle))
            .frame(maxWidth: .infinity, alignment: .leading)
            .task {
                count = 0
                for i in 1...max(1, text.count) {
                    try? await Task.sleep(for: .milliseconds(32))
                    count = i
                    if i % 4 == 0 { UISelectionFeedbackGenerator().selectionChanged() }
                }
            }
    }

    /// Every letter in place from the first frame, the ones still to come clear: the
    /// sentence never reflows as it types.
    private var attributed: AttributedString {
        var out = AttributedString()
        for (i, ch) in text.enumerated() {
            var piece = AttributedString(String(ch))
            piece.foregroundColor = i >= count ? .clear : (ch.isNumber ? tint : .white)
            out += piece
        }
        return out
    }
}

// MARK: - Letter

/// A sealed envelope; a tap breaks the seal, the flap lifts and the letter comes up out of
/// it to be read, the envelope sinking away below.
struct LetterReveal: View {
    let lines: [String]
    let greeting: String
    /// A name in the letter, set in the slide's colour: the artist whose song comes in.
    let highlight: String?
    let tint: Color
    let onOpen: () -> Void
    /// 0 sealed, 1 seal broken and flap open, 2 the letter out.
    @State private var phase = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let paper = Color(red: 0.95, green: 0.92, blue: 0.86)

    var body: some View {
        ZStack {
            envelope
                .offset(y: phase >= 2 ? 300 : 0)
                .opacity(phase >= 2 ? 0 : 1)
            letter
                .scaleEffect(phase >= 2 ? 1 : 0.5, anchor: .bottom)
                .offset(y: phase >= 2 ? 0 : 30)
                .opacity(phase >= 2 ? 1 : 0)
        }
        .frame(maxWidth: .infinity, minHeight: 400)
        .contentShape(Rectangle())
        .onTapGesture {
            guard phase == 0 else { return }
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            if reduceMotion {
                withAnimation(.easeInOut(duration: 0.3)) { phase = 2 }
                onOpen()
                return
            }
            withAnimation(.easeInOut(duration: 0.55)) { phase = 1 }
            Task {
                try? await Task.sleep(for: .milliseconds(750))
                withAnimation(.spring(response: 0.7, dampingFraction: 0.85)) { phase = 2 }
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                onOpen()
            }
        }
    }

    private var letter: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: greeting).font(AppTypography.display(28, relativeTo: .title))
            ForEach(lines.indices, id: \.self) { i in
                Text(styled(lines[i])).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            }
            Text(verbatim: "Aura").font(AppTypography.display(24, relativeTo: .title))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.top, 4)
        }
        .foregroundStyle(Color(white: 0.1))
        .padding(24)
        .frame(maxWidth: 320, alignment: .leading)
        .background(Color(red: 0.98, green: 0.97, blue: 0.95), in: RoundedRectangle(cornerRadius: 10))
        .shadow(color: .black.opacity(0.4), radius: 24, y: 12)
    }

    private func styled(_ line: String) -> AttributedString {
        var out = AttributedString(line)
        if let highlight, let range = out.range(of: highlight) {
            out[range].foregroundColor = tint.mix(with: .black, by: 0.2)
            out[range].font = .body.weight(.heavy)
        }
        return out
    }

    private var envelope: some View {
        let w: CGFloat = 300, h: CGFloat = 196
        return ZStack(alignment: .top) {
            // Back, then the letter tucked inside, then the pocket folded over it.
            RoundedRectangle(cornerRadius: 8).fill(Self.paper.mix(with: .black, by: 0.12))
            RoundedRectangle(cornerRadius: 4).fill(Color(red: 0.98, green: 0.97, blue: 0.95))
                .frame(width: w - 36, height: h - 30)
                .offset(y: phase >= 1 ? -70 : 14)
            Pocket().fill(Self.paper)
                .shadow(color: .black.opacity(0.12), radius: 2, y: -1)
            Flap().fill(Self.paper.mix(with: .black, by: 0.06))
                .frame(height: h * 0.56)
                .rotation3DEffect(.degrees(phase >= 1 ? 178 : 0), axis: (x: 1, y: 0, z: 0),
                                  anchor: .top, perspective: 0.45)
                .zIndex(phase >= 1 ? -1 : 1)
            // The wax seal, in the slide's red; it breaks as the flap lifts.
            Circle().fill(tint.mix(with: .black, by: 0.25))
                .overlay(Image("LaunchGlyph").resizable().scaledToFit().frame(width: 22).opacity(0.85))
                .frame(width: 48)
                .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
                .offset(y: h * 0.56 - 26)
                .scaleEffect(phase >= 1 ? 1.4 : 1)
                .opacity(phase >= 1 ? 0 : 1)
                .zIndex(2)
        }
        .frame(width: w, height: h)
        .shadow(color: .black.opacity(0.4), radius: 22, y: 14)
    }

    /// The front of the envelope: the two side folds and the bottom one.
    private struct Pocket: Shape {
        func path(in rect: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY * 0.58))
                p.addLine(to: CGPoint(x: rect.maxX, y: 0))
                p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                p.addLine(to: CGPoint(x: 0, y: rect.maxY))
                p.closeSubpath()
            }
        }
    }

    private struct Flap: Shape {
        func path(in rect: CGRect) -> Path {
            Path { p in
                p.move(to: .zero); p.addLine(to: CGPoint(x: rect.maxX, y: 0))
                p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY)); p.closeSubpath()
            }
        }
    }
}
#endif

#if os(iOS)
import Charts

/// The top artists' running counts month by month, a line of points each; a finger along
/// the chart reads any month, and a name in the key plays that artist.
struct RaceChart: View {
    let artists: [String]
    let totals: [[Int]]
    let tint: Color
    var onArtist: (String) -> Void = { _ in }
    @State private var month: Int?
    @State private var drawn = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var colors: [Color] {
        [tint.mix(with: .white, by: 0.35), Color(red: 1, green: 0.75, blue: 0.3), Color(red: 0.4, green: 0.85, blue: 0.95),
         Color(red: 0.95, green: 0.45, blue: 0.6), Color(red: 0.6, green: 0.9, blue: 0.5)]
    }

    var body: some View {
        let symbols = Calendar.current.shortStandaloneMonthSymbols
        let shown = month ?? max(0, drawn - 1)
        VStack(alignment: .leading, spacing: 18) {
            Chart {
                ForEach(artists.indices, id: \.self) { a in
                    ForEach(0..<min(drawn, totals.count), id: \.self) { m in
                        LineMark(x: .value("Month", m), y: .value("Plays", totals[m][a]))
                            .foregroundStyle(by: .value("Artist", artists[a]))
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Month", m), y: .value("Plays", totals[m][a]))
                            .foregroundStyle(by: .value("Artist", artists[a]))
                            .symbolSize(m == shown ? 90 : 28)
                    }
                }
                if month != nil {
                    RuleMark(x: .value("Month", shown)).foregroundStyle(.white.opacity(0.4))
                }
            }
            .chartForegroundStyleScale(domain: artists, range: Array(colors.prefix(artists.count)))
            .chartLegend(.hidden)
            .chartXScale(domain: 0...11)
            .chartXAxis {
                AxisMarks(values: [0, 3, 6, 9, 11]) { value in
                    AxisValueLabel { if let m = value.as(Int.self) { Text(verbatim: symbols[m]) } }
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 230)
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let x = value.location.x - geo[proxy.plotFrame!].origin.x
                                if let m: Int = proxy.value(atX: x) {
                                    let m = max(0, min(drawn - 1, m))
                                    if m != month { UISelectionFeedbackGenerator().selectionChanged() }
                                    month = m
                                }
                            }
                            .onEnded { _ in })
                }
            }
            // The key: each artist with their count at the month read, most first; a tap plays them.
            let now = totals.indices.contains(shown) ? totals[shown] : []
            let order = artists.indices.sorted { (now.indices.contains($0) ? now[$0] : 0) > (now.indices.contains($1) ? now[$1] : 0) }
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: Calendar.current.standaloneMonthSymbols[shown].capitalized)
                    .font(.headline).foregroundStyle(.white.opacity(0.7))
                ForEach(order, id: \.self) { a in
                    Button { onArtist(artists[a]) } label: {
                        HStack(spacing: 10) {
                            Circle().fill(colors[a % colors.count]).frame(width: 10)
                            Text(verbatim: artists[a]).font(.headline).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(verbatim: "\(now.indices.contains(a) ? now[a] : 0)").font(.subheadline.weight(.bold))
                                .monospacedDigit().contentTransition(.numericText())
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .animation(.snappy, value: shown)
        }
        .task {
            // The lines draw themselves across the year, then the chart is the listener's.
            if reduceMotion { drawn = totals.count; return }
            for m in 1...max(1, totals.count) {
                withAnimation(.easeInOut(duration: 0.55)) { drawn = m }
                try? await Task.sleep(for: .milliseconds(650))
                if Task.isCancelled { return }
            }
        }
    }
}
#endif
