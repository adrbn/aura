#if os(iOS)
import SwiftUI
import Charts

// The story's screens, each on its own: they take the numbers and say when the listener
// has done their part. One type family throughout, Archivo: extra-condensed black for
// the big words and numbers, expanded for the units.

enum WrappedFont {
    /// Extra-condensed black, upper case at heart: names, numbers, headlines.
    static func title(_ size: CGFloat) -> Font { .custom("ArchivoXCondBlack", size: size, relativeTo: .largeTitle) }
    /// Expanded black: the unit under a number.
    static func wide(_ size: CGFloat) -> Font { .custom("ArchivoExpBlack", size: size, relativeTo: .title) }
    /// The sentence that opens a slide.
    static let lead = Font.title2.weight(.bold)
}

extension Int {
    /// "minutes" or "hours" as the language says them for this many: минута, минуты, минут.
    func unitWord(_ unit: UnitDuration) -> String {
        let text = Measurement(value: Double(self), unit: unit)
            .formatted(.measurement(width: .wide, usage: .asProvided).attributed)
        return text.runs.filter { $0.measurement == .unit }.map { String(text[$0.range].characters) }.joined()
    }
}

// MARK: - Guess

/// A slider to guess a number, then how close it was.
struct GuessTime: View {
    let truth: Int
    let question: LocalizedStringKey
    /// The word after the number, for that number.
    var unit: ((Int) -> String)? = nil
    var tint: Color = .white
    let onDone: (_ close: Bool) -> Void
    @State private var guess: Double = 0
    @State private var answered = false
    /// What the listener locked in, kept once the number rolls on to the truth.
    @State private var guessed: Int?
    /// The slider's top, a random stretch above the truth: a fixed one gave the answer away.
    @State private var upper: Double = 10
    /// The big number shows the truth now. Not the slider's value: set from here, the
    /// slider wrote the guess back over it, and the guess stayed on screen.
    @State private var rolled = false

    private var shown: Int { rolled ? truth : Int(guess) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(question).font(WrappedFont.title(56)).textCase(.uppercase)
                .lineLimit(4).minimumScaleFactor(0.5)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 0) {
                if let guessed {
                    Text("You guessed \(guessed)")
                        .font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.65))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text(verbatim: shown.formatted())
                        .font(WrappedFont.title(180)).monospacedDigit()
                        .contentTransition(.numericText(value: Double(shown)))
                        .lineLimit(1).minimumScaleFactor(0.4)
                    if let unit {
                        Text(verbatim: unit(shown)).font(WrappedFont.wide(24)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.6)
                    }
                }
            }
            Spacer(minLength: 0)
            Slider(value: $guess, in: 0...upper, step: max(1, (upper / 60).rounded()))
                .tint(tint).disabled(answered)
                .onChange(of: guess) { UISelectionFeedbackGenerator().selectionChanged() }
            Group {
                if answered {
                    Text(verdict).font(WrappedFont.title(44)).textCase(.uppercase).foregroundStyle(tint)
                        .transition(.scale(scale: 0.8, anchor: .leading).combined(with: .opacity))
                } else {
                    Button { lock() } label: {
                        Text("Lock it in").font(.headline).foregroundStyle(tint.onFill)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity).padding(.vertical, 16)
                            .background(tint, in: Capsule())
                    }
                }
            }
            .frame(minHeight: 56)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            upper = Double(max(10, Int(Double(truth) * Double.random(in: 2.2...3.6))))
            // Starts well away from the answer, on whichever side has more room.
            let share = Double(truth) / upper
            guess = (upper * (share < 0.5 ? Double.random(in: 0.7...0.9) : Double.random(in: 0.05...0.2))).rounded()
        }
    }

    private var miss: Double { abs(Double(guessed ?? Int(guess)) - Double(truth)) / Double(max(truth, 1)) }

    private var verdict: LocalizedStringKey { miss < 0.1 ? "Spot on!" : miss < 0.35 ? "Close!" : "Not quite" }

    private func lock() {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
            guessed = Int(guess)
            answered = true
        }
        // Then the real number rolls in where the guess was.
        withAnimation(.spring(response: 1.1, dampingFraction: 0.85).delay(0.35)) { rolled = true }
        UINotificationFeedbackGenerator().notificationOccurred(miss < 0.35 ? .success : .warning)
        onDone(miss < 0.35)
    }
}

// MARK: - Minutes

/// The minutes: a giant number rolling into place, the word under it on the beat, then
/// what it means, one line a beat later each.
struct MinutesCounter: View {
    let minutes: Int
    /// Days of the period gone by, for the minutes a day.
    let days: Int
    let isYear: Bool
    let tint: Color
    let beat: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var verdict: LocalizedStringKey {
        switch minutes / max(1, days) {
        case 240...: "Your headphones deserve a holiday."
        case 120...: "Not a hobby any more. A lifestyle."
        case 45...: "A healthy habit. Your ears thank you."
        default: "Quality over quantity. Surely."
        }
    }

    var body: some View {
        let b = { (n: Double) in reduceMotion ? 0 : n * beat }
        VStack(alignment: .leading, spacing: 0) {
            Text(isYear ? "This year, you listened to" : "This month, you listened to")
                .font(WrappedFont.lead).fixedSize(horizontal: false, vertical: true)
                .riseIn(0)
            Spacer(minLength: 0)
            Odometer(value: minutes, size: 150)
            Text(verbatim: minutes.unitWord(.minutes)).font(WrappedFont.wide(44)).foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.5)
                .riseIn(b(5))
            VStack(alignment: .leading, spacing: 12) {
                if minutes >= 1440 {
                    line(minutes / 1440, Text("full days, without sleeping")).riseIn(b(7))
                }
                if minutes >= 195 {
                    line(minutes / 195, Text("times Titanic, back to back")).riseIn(b(9))
                }
                line(minutes / max(1, days), Text("minutes a day, on average")).riseIn(b(11))
            }
            .padding(.top, 26)
            Text(verdict)
                .font(.title3.weight(.semibold)).foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 22)
                .riseIn(b(14))
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ value: Int, _ label: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: value.formatted()).font(WrappedFont.title(36)).monospacedDigit()
                .frame(minWidth: 64, alignment: .leading)
            label.font(.title3.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.7)
        }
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
        let height = size * 0.92
        HStack(spacing: 0) {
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
                    Text(String(chars[i])).frame(height: height)
                }
            }
        }
        .font(WrappedFont.title(size)).monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .onAppear {
            rolled = true
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
    }
}

// MARK: - Quiz

/// A few questions on the period, two to four answers each: the right one lights, the
/// score at the end.
struct WrappedQuiz: View {
    struct Question {
        let prompt: LocalizedStringKey
        let options: [String]
        let answer: String
        /// What each option really scored, shown once one is picked.
        var details: [String] = []
        /// A photo or cover per option; cards instead of rows when every option has one.
        var images: [UIImage?] = []
        /// A song per option, for the music under the question: always one of the options,
        /// never a hint either way.
        var songs: [String?] = []
        var hasImages: Bool { images.count == options.count && images.allSatisfy { $0 != nil } }
    }
    let questions: [Question]
    let tint: Color
    /// Each answer as it's given.
    var onAnswer: (_ right: Bool, _ question: Question) -> Void = { _, _ in }
    /// Each question as it comes up.
    var onQuestion: (Question) -> Void = { _ in }
    let onFinish: (_ good: Bool) -> Void
    @State private var round = 0
    @State private var results: [Bool] = []
    @State private var picked: String?
    @State private var shake: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 6) {
                ForEach(questions.indices, id: \.self) { i in
                    Capsule().fill(dot(i)).frame(width: i == round ? 26 : 10, height: 10)
                }
            }
            if round < questions.count {
                let q = questions[round]
                Text(q.prompt).font(WrappedFont.title(54)).textCase(.uppercase)
                    .lineLimit(4).minimumScaleFactor(0.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .id(round)
                    .transition(.push(from: .trailing))
                Spacer(minLength: 0)
                Group {
                    if q.hasImages {
                        HStack(spacing: 12) {
                            ForEach(q.options.indices, id: \.self) { i in card(q, i) }
                        }
                    } else {
                        VStack(spacing: 12) {
                            ForEach(q.options.indices, id: \.self) { i in row(q, i) }
                        }
                    }
                }
                // Pictures take the height there is: half the screen stood empty around them.
                .frame(maxHeight: q.hasImages ? 560 : nil)
                .layoutPriority(q.hasImages ? 1 : 0)
                .overlay { stamp(q) }
                .id("options\(round)")
                .transition(.push(from: .trailing))
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                Text(verbatim: "\(score)/\(questions.count)").font(WrappedFont.title(160)).foregroundStyle(tint)
                (score == questions.count ? Text("You know yourself by heart.")
                    : score == 0 ? Text("Your ears surprise even you.") : Text("Not bad at all."))
                    .font(WrappedFont.title(44)).textCase(.uppercase).lineLimit(3).minimumScaleFactor(0.5)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.snappy, value: round)
        .onChange(of: round, initial: true) {
            if round < questions.count { onQuestion(questions[round]) }
        }
    }

    private var score: Int { results.filter { $0 }.count }

    private func dot(_ i: Int) -> Color {
        if results.indices.contains(i) { return results[i] ? tint : .white.opacity(0.45) }
        return i == round ? .white : .white.opacity(0.2)
    }

    /// A tall picture with the name over its foot.
    private func card(_ q: Question, _ i: Int) -> some View {
        let option = q.options[i]
        return Button { pick(option, in: q) } label: {
            Color.clear
                .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
                .overlay { q.images[i].map { Image(uiImage: $0).resizable().scaledToFill() } }
                .overlay { LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom) }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: option).font(WrappedFont.title(30)).textCase(.uppercase)
                            .lineLimit(3).minimumScaleFactor(0.5)
                        detail(q, i, color: tint)
                    }
                    .foregroundStyle(.white)
                    .padding(14)
                }
                .clipShape(RoundedRectangle(cornerRadius: 18))
                // The photo fills past the card; clipped on screen but not for touches, it
                // took taps meant for the card next to it.
                .contentShape(RoundedRectangle(cornerRadius: 18))
                .overlay {
                    RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(picked != nil && option == q.answer ? tint : .clear, lineWidth: 4)
                }
        }
        .buttonStyle(.plain)
        .modifier(react(option, q))
    }

    private func row(_ q: Question, _ i: Int) -> some View {
        let option = q.options[i]
        return Button { pick(option, in: q) } label: {
            HStack(spacing: 12) {
                Text(verbatim: option).font(.title2.weight(.bold)).lineLimit(2).minimumScaleFactor(0.7)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                detail(q, i, color: .white)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            .background(fill(option, q), in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .modifier(react(option, q))
    }

    /// The real count, rising in once an answer is in.
    @ViewBuilder private func detail(_ q: Question, _ i: Int, color: Color) -> some View {
        if picked != nil, q.details.indices.contains(i) {
            Text(verbatim: q.details[i]).font(.headline.weight(.heavy)).foregroundStyle(color)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// Slammed across the choices: right or not.
    @ViewBuilder private func stamp(_ q: Question) -> some View {
        if let picked {
            let right = picked == q.answer
            Text(right ? "Spot on!" : "Not quite")
                .font(WrappedFont.title(58)).textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(right ? Color.black : .white)
                .padding(.horizontal, 18).padding(.vertical, 4)
                .background(right ? Color.white : Color.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 10))
                .rotationEffect(.degrees(-7))
                .transition(.scale(scale: 2.4).combined(with: .opacity))
                .allowsHitTesting(false)
        }
    }

    private func fill(_ option: String, _ q: Question) -> AnyShapeStyle {
        guard picked != nil else { return AnyShapeStyle(.white.opacity(0.12)) }
        if option == q.answer { return AnyShapeStyle(tint) }
        return AnyShapeStyle(.white.opacity(option == picked ? 0.25 : 0.06))
    }

    /// The answer grows, a wrong pick shakes, the rest steps back.
    private func react(_ option: String, _ q: Question) -> QuizReaction {
        guard let picked else { return QuizReaction(scale: 1, opacity: 1, shake: 0, enabled: true) }
        if option == q.answer { return QuizReaction(scale: 1.04, opacity: 1, shake: 0, enabled: false) }
        if option == picked { return QuizReaction(scale: 0.96, opacity: 0.8, shake: shake, enabled: false) }
        return QuizReaction(scale: 0.94, opacity: 0.35, shake: 0, enabled: false)
    }

    private func pick(_ option: String, in q: Question) {
        let right = option == q.answer
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { picked = option }
        if !right { withAnimation(.linear(duration: 0.5)) { shake = 1 } }
        results.append(right)
        UINotificationFeedbackGenerator().notificationOccurred(right ? .success : .error)
        onAnswer(right, q)
        Task {
            // Long enough to read both counts.
            try? await Task.sleep(for: .seconds(2.4))
            withAnimation(.snappy) {
                picked = nil
                shake = 0
                round += 1
            }
            if round == questions.count { onFinish(score * 2 >= questions.count) }
        }
    }
}

private struct QuizReaction: ViewModifier {
    let scale: CGFloat
    let opacity: Double
    let shake: CGFloat
    let enabled: Bool
    func body(content: Content) -> some View {
        content.scaleEffect(scale).opacity(opacity)
            .modifier(Shake(travel: shake))
            .allowsHitTesting(enabled)
    }
}

/// Side to side a few times, dying away, as `travel` goes from 0 to 1.
private struct Shake: GeometryEffect {
    var travel: CGFloat
    var animatableData: CGFloat {
        get { travel }
        set { travel = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 14 * sin(travel * .pi * 6) * (1 - travel), y: 0))
    }
}

// MARK: - Clock

/// The day as a dial: twenty-four bars round a clock face, each as long as that hour's
/// plays, the favourite hour lit and written in the middle.
struct HourRose: View {
    let hours: [Int]
    let favorite: Int
    let tint: Color
    @State private var grown = 0.0

    var body: some View {
        let most = Double(max(1, hours.max() ?? 1))
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) / 2
            let inner = r * 0.36
            let reach = r * 0.46
            ZStack {
                ForEach(0..<24, id: \.self) { h in
                    let length = max(5, reach * grown * Double(hours[h]) / most)
                    Capsule()
                        .fill(h == favorite ? AnyShapeStyle(tint) : AnyShapeStyle(.white.opacity(0.5)))
                        .frame(width: max(5, r * 0.06), height: length)
                        .offset(y: -(inner + length / 2))
                        .rotationEffect(.degrees(Double(h) / 24 * 360))
                }
                // The four quarters of the day, outside the bars, where a clock face has them.
                ForEach([0, 6, 12, 18], id: \.self) { h in
                    let angle = Double(h) / 24 * 2 * .pi
                    Text(verbatim: "\(h)").font(.footnote.weight(.bold)).foregroundStyle(.white.opacity(0.55))
                        .offset(x: sin(angle) * (inner + reach + 16), y: -cos(angle) * (inner + reach + 16))
                }
                Circle().stroke(.white.opacity(0.15), lineWidth: 1)
                    .frame(width: inner * 1.7, height: inner * 1.7)
                if let date = Calendar.current.date(bySettingHour: favorite, minute: 0, second: 0, of: .now) {
                    Text(date.formatted(.dateTime.hour())).font(WrappedFont.title(64))
                        .lineLimit(1).minimumScaleFactor(0.4)
                        .frame(width: inner * 1.5)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .onAppear { withAnimation(.spring(response: 1.4, dampingFraction: 0.85).delay(0.3)) { grown = 1 } }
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

// MARK: - Calendar

/// Every day of the period as a square, brighter the more it played: a year as twelve
/// rows of days, a month as its weeks.
struct DayGrid: View {
    let counts: [Date: Int]
    let period: WrappedPeriod
    let tint: Color
    @State private var shown = false

    private struct Cell: Identifiable {
        let id: Int
        let column: Int
        let row: Int
        let level: Double
    }

    var body: some View {
        let cal = Calendar.current
        let start = period.start()
        let most = Double(max(1, counts.values.max() ?? 1))
        let days = cal.range(of: .day, in: period.isYear ? .year : .month, for: start)?.count ?? 30
        // A year runs from its first month with music: one column a month, days down.
        let firstMonth = period.isYear
            ? (counts.filter { $0.value > 0 && $0.key >= start }.keys.map { cal.component(.month, from: $0) - 1 }.min() ?? 0) : 0
        let cells: [Cell] = (0..<days).compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: offset, to: start) else { return nil }
            let level = Double(counts[cal.startOfDay(for: day)] ?? 0) / most
            if period.isYear {
                let month = cal.component(.month, from: day) - 1
                guard month >= firstMonth else { return nil }
                return Cell(id: offset, column: month - firstMonth,
                            row: cal.component(.day, from: day) - 1, level: level)
            }
            let weekday = (cal.component(.weekday, from: day) - cal.firstWeekday + 7) % 7
            let week = (offset + (cal.component(.weekday, from: start) - cal.firstWeekday + 7) % 7) / 7
            return Cell(id: offset, column: weekday, row: week, level: level)
        }
        let columns = period.isYear ? 12 - firstMonth : 7
        let rows = (cells.map(\.row).max() ?? 0) + 1
        let months = cal.veryShortStandaloneMonthSymbols
        Chart(cells) { cell in
            RectangleMark(xStart: .value("Day", Double(cell.column)), xEnd: .value("Day", Double(cell.column) + 0.84),
                          yStart: .value("Row", Double(cell.row)), yEnd: .value("Row", Double(cell.row) + 0.8))
                .cornerRadius(period.isYear ? 3 : 5)
                .foregroundStyle(cell.level == 0 ? AnyShapeStyle(.white.opacity(0.07))
                                 : AnyShapeStyle(tint.opacity(shown ? 0.25 + 0.75 * cell.level : 0)))
        }
        .chartXScale(domain: 0...Double(columns))
        .chartYScale(domain: 0...Double(rows))
        .chartYScale(range: .plotDimension(padding: 0))
        .chartYAxis(.hidden)
        .chartXAxis {
            if period.isYear {
                AxisMarks(position: .top, values: (0..<columns).map { Double($0) + 0.42 }) { value in
                    AxisValueLabel(anchor: .bottom) {
                        if let v = value.as(Double.self) {
                            Text(verbatim: months[Int(v) + firstMonth]).font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.6))
                        }
                    }
                }
            }
        }
        .chartYScale(domain: .automatic(reversed: true))
        .frame(minHeight: 210)
        .onAppear { withAnimation(.easeOut(duration: 0.5)) { shown = true } }
    }
}

extension WrappedPeriod {
    var isYear: Bool { if case .year = self { true } else { false } }

    /// The same period a year before, for "You, a year ago".
    var yearBefore: WrappedPeriod {
        switch self {
        case .year(let y): .year(y - 1)
        case .month(let y, let m): .month(year: y - 1, month: m)
        }
    }
}

// MARK: - Release years

/// Plays by the year their song came out, from the oldest to now: the years after the
/// middle one in the accent, the exception in white.
struct ReleaseYears: View {
    let counts: [Int: Int]
    let median: Int
    let marked: Int?
    let tint: Color
    @State private var grown = false

    var body: some View {
        let first = min(counts.keys.min() ?? median, median - 10)
        let last = Calendar.current.component(.year, from: .now)
        Chart(first...last, id: \.self) { year in
            // Drawn as rectangles a year wide: a BarMark on a number axis had no width, so no bars.
            RectangleMark(xStart: .value("Year", Double(year) - 0.4), xEnd: .value("Year", Double(year) + 0.4),
                          yStart: .value("Plays", 0.0), yEnd: .value("Plays", grown ? sqrt(Double(counts[year] ?? 0)) : 0))
                .cornerRadius(2)
                .foregroundStyle(year == marked ? AnyShapeStyle(.white)
                                 : year >= median ? AnyShapeStyle(tint) : AnyShapeStyle(.white.opacity(0.28)))
            if year == median || year == marked {
                RuleMark(x: .value("Year", Double(year)))
                    .foregroundStyle(.clear)
                    .annotation(position: .top, alignment: .center, spacing: 2) {
                        Text(verbatim: String(year)).font(.caption.weight(.bold))
                            .foregroundStyle(year == marked ? .white : tint)
                    }
            }
        }
        .chartYAxis(.hidden)
        // Charts counts a number axis from zero: year 0 squeezed every bar to the edge.
        .chartXScale(domain: Double(first - 1)...Double(last + 1))
        .chartYScale(domain: 0...sqrt(Double(max(1, counts.values.max() ?? 1))))
        .chartXAxis {
            AxisMarks(values: stride(from: (first + 9) / 10 * 10, through: last, by: last - first > 40 ? 20 : 10).map { Double($0) }) { value in
                AxisValueLabel {
                    if let y = value.as(Double.self) { Text(verbatim: String(Int(y))).font(.caption2).foregroundStyle(.white.opacity(0.55)) }
                }
            }
        }
        .frame(minHeight: 110)
        .onAppear { withAnimation(.easeOut(duration: 0.8)) { grown = true } }
    }
}

// MARK: - Number one

/// The names before the number one, one a beat, each large and gone again; then it calls
/// `onDone` on the next downbeat.
struct Drumroll: View {
    let names: [String]
    let beat: Double
    let onDone: () -> Void
    @State private var shown = -1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ForEach(Array(names.enumerated()), id: \.offset) { i, name in
                Text(verbatim: name).font(WrappedFont.title(76)).textCase(.uppercase)
                    .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.4)
                    .foregroundStyle(.white.opacity(0.9))
                    .opacity(shown == i ? 1 : 0)
                    .scaleEffect(shown == i ? 1 : (shown > i ? 0.9 : 1.2))
                    .blur(radius: shown == i ? 0 : 8)
                    .animation(.easeOut(duration: min(0.35, beat * 0.7)), value: shown)
            }
        }
        .task {
            let step = reduceMotion ? 0.4 : max(0.3, beat)
            try? await Task.sleep(for: .seconds(step * 2))
            for i in names.indices {
                guard !Task.isCancelled else { return }
                shown = i
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                try? await Task.sleep(for: .seconds(step))
            }
            shown = names.count
            try? await Task.sleep(for: .seconds(step * 0.5))
            guard !Task.isCancelled else { return }
            onDone()
        }
    }
}

/// The number one's photo over the whole screen: it opens as a circle from the middle,
/// black and white, and the colour comes in after.
struct ArtistSpotlight: View {
    let image: UIImage?
    let shown: Bool
    @State private var color = false
    /// The faces in the photo, found once it's there: a centred fill cut them off.
    @State private var face: (image: UIImage, rect: CGRect?)?

    var body: some View {
        GeometryReader { geo in
            // Centred 42% down, the circle must reach the far (bottom) corners: sized on the
            // diagonal, it stopped short of them, which only a screenshot showed — the
            // screen's own rounded corners hid the gap.
            let diameter = 2 * hypot(geo.size.width / 2, geo.size.height * 0.58) * 1.04
            ZStack {
                if let image {
                    // On the faces, a little above the circle's middle, where the name doesn't sit.
                    FaceFilledPhoto(image: image, face: face?.image === image ? face?.rect : nil,
                                    size: geo.size, faceY: 0.36)
                        .saturation(color ? 1 : 0)
                } else {
                    Color.white.opacity(0.06)
                }
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.55), location: 0),
                    .init(color: .clear, location: 0.22),
                    .init(color: .clear, location: 0.45),
                    .init(color: .black.opacity(0.85), location: 0.75),
                    .init(color: Color(white: 0.07), location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
            .mask(Circle().frame(width: shown ? diameter : 0, height: shown ? diameter : 0)
                .position(x: geo.size.width / 2, y: geo.size.height * 0.42))
        }
        .allowsHitTesting(false)
        .task(id: image.map(ObjectIdentifier.init)) {
            guard let image else { return }
            let rect = await Task.detached(priority: .userInitiated) {
                FaceFraming.upright(image).flatMap(FaceFraming.faces(in:))
            }.value
            face = (image, rect)
        }
        .onChange(of: shown) { _, on in
            withAnimation(.easeInOut(duration: on ? 2.2 : 0).delay(on ? 0.8 : 0)) { color = on }
        }
    }
}

/// The opening: the year's covers as a wall, three columns drifting opposite ways and
/// fading into the dark where the title sits.
struct YearCoverWall: View {
    let covers: [UIImage]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var moving = false
    @State private var shown = false

    private static let perColumn = 6
    private static let gap: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            let side = geo.size.width * 0.42
            let loop = CGFloat(Self.perColumn) * (side + Self.gap)
            // Tilted around the middle of what shows, so its edges stay off screen.
            let pivot = (geo.size.height * 0.35 + side) / (2 * loop)
            HStack(alignment: .top, spacing: Self.gap) {
                ForEach(0..<3, id: \.self) { col in
                    let up = col != 1
                    VStack(spacing: Self.gap) {
                        // Twice over, so the drift wraps around without a seam.
                        ForEach(0..<Self.perColumn * 2, id: \.self) { i in
                            Image(uiImage: cover(col, i % Self.perColumn)).resizable().scaledToFill()
                                .frame(width: side, height: side)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .offset(y: (moving == up) ? -loop : 0)
                    .animation(reduceMotion ? nil : .linear(duration: 60).repeatForever(autoreverses: false), value: moving)
                    .opacity(shown ? 1 : 0)
                    .blur(radius: shown ? 0 : 12)
                    .animation(.easeOut(duration: 0.9).delay(Double(col) * 0.15), value: shown)
                }
            }
            .rotationEffect(.degrees(-8), anchor: UnitPoint(x: 0.5, y: pivot))
            // A cover's height above the top, so the drift never shows an empty edge.
            .offset(y: -side)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .clipped()
            .mask(LinearGradient(stops: [
                .init(color: .black, location: 0),
                .init(color: .black.opacity(0.85), location: 0.35),
                .init(color: .clear, location: 0.72)
            ], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .top) {
                // The top bar stays readable over the covers.
                LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: geo.size.height * 0.18)
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            shown = true
            moving = true
        }
    }

    /// Covers spread so neighbours differ: each column steps through the list on its own.
    private func cover(_ col: Int, _ row: Int) -> UIImage {
        covers[(row * 3 + col) % covers.count]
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


#endif
