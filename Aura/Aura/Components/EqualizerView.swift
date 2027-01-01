import SwiftUI
import UniformTypeIdentifiers

/// The equalizer as a response curve: ten parametric bands, each a point dragged across
/// frequency and gain, with the chosen band's controls under it, then the saved headphone
/// profiles and the presets. Changes are heard at once and saved as they land — this
/// sheet also opens from Now Playing, where the settings page isn't there to save them.
struct EqualizerView: View {
    @State private var appSettings = AppSettings.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccentColor) private var accentColor
    @State private var selectedBand = 0
    @State private var showImport = false

    private let presetColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
    /// Flat isn't among them: it's what Reset goes back to, and the grid comes out even.
    private let presetChoices = EQPreset.allCases.filter { $0 != .flat }

    private var curve: EQCurve { appSettings.eqCurve }
    /// The selected band, kept inside a curve that may have fewer bands than the last one.
    private var band: Int { min(selectedBand, max(curve.bands.count - 1, 0)) }

    var body: some View {
        ScrollView { page }
            .scrollIndicators(.hidden)
            .background(alignment: .top) {
                // The accent washes in from the top, as on the app's pages, so the sheet
                // reads as part of Aura rather than a system panel.
                LinearGradient(colors: [accentColor.opacity(0.22), accentColor.opacity(0)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 320)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            .background(Color.themeBg)
            .presentationBackground(Color.themeBg)
            .presentationDragIndicator(.visible)
            .sheet(isPresented: $showImport) {
                AutoEqImportView()
            }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(spacing: 16) {
                EQCurveEditor(curve: curve, selected: band,
                              onSelect: { selectedBand = $0 },
                              onChange: setCurve,
                              onEnd: { appSettings.save() })
                    .frame(height: 240)
                bandControls
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 16)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
            .padding(.horizontal, 16)
            .padding(.top, 18)
            profiles
                .padding(.horizontal, 16)
                .padding(.top, 28)
            presets
                .padding(.horizontal, 16)
                .padding(.top, 28)
        }
        .padding(.bottom, 20)
    }

    // MARK: - Header

    /// The title alone: the chosen preset shows in the grid, and a curve is its own caption.
    private var header: some View {
        HStack(alignment: .center) {
            Text("equalizer")
                .auraDisplay(34)
                .foregroundStyle(.primary)
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "checkmark")
                    .font(.body.weight(.bold))
                    .foregroundStyle(accentColor.onFill)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .auraGlass(in: Circle(), tint: accentColor, interactive: true)
            .accessibilityLabel(Text("Done"))
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
    }

    // MARK: - Band controls

    /// The selected band's filter, frequency, gain and Q, then the preamp for the whole curve.
    @ViewBuilder private var bandControls: some View {
        if curve.bands.indices.contains(band) {
            let current = curve.bands[band]
            VStack(spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Band \(band + 1)")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Picker("Filter", selection: Binding(
                        get: { current.kind },
                        set: { kind in updateBand { $0.kind = kind }; appSettings.save() }
                    )) {
                        ForEach(EQBand.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .tint(accentColor)
                }
                sliderRow("Frequency", value: current.frequencyLabel + " Hz", slider: Binding(
                    get: { log(Double(current.frequency) / 20) / log(1000) },
                    set: { p in updateBand { $0.frequency = Self.roundedFrequency(20 * Float(pow(1000, p))) } }
                ))
                sliderRow("Gain", value: Self.gain(current.gain), slider: Binding(
                    get: { Double(current.gain) },
                    set: { g in updateBand { $0.gain = (Float(g) * 2).rounded() / 2 } }
                ), range: -12...12)
                sliderRow("Q", value: String(format: "%.2f", current.q), slider: Binding(
                    get: { log(Double(current.q) / 0.1) / log(100) },
                    set: { p in updateBand { $0.q = (Float(0.1 * pow(100, p)) * 100).rounded() / 100 } }
                ))
                sliderRow("Preamp", value: Self.gain(curve.preamp), slider: Binding(
                    get: { Double(curve.preamp) },
                    set: { g in
                        var changed = curve
                        changed.preamp = (Float(g) * 2).rounded() / 2
                        setCurve(changed)
                    }
                ), range: -12...12)
            }
            .padding(.horizontal, 12)
        }
    }

    private func sliderRow(_ title: LocalizedStringKey, value: String, slider: Binding<Double>,
                           range: ClosedRange<Double> = 0...1) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 84, alignment: .leading)
            Slider(value: slider, in: range, onEditingChanged: { editing in
                if !editing { appSettings.save() }
            })
            .tint(accentColor)
            Text(value)
                .font(.subheadline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 68, alignment: .trailing)
        }
    }

    /// Whole decibels without the ".0", and a true minus sign.
    private static func gain(_ value: Float) -> String {
        guard value != 0 else { return "0 dB" }
        return String(format: "%+.1f dB", value)
            .replacingOccurrences(of: ".0 ", with: " ")
            .replacingOccurrences(of: "-", with: "\u{2212}")
    }

    /// Three significant digits: 105, 1230, 16300.
    static func roundedFrequency(_ value: Float) -> Float {
        let clamped = min(20000, max(20, value))
        let step = pow(10, floor(log10(clamped)) - 2)
        return (clamped / step).rounded() * step
    }

    // MARK: - Profiles

    private var profiles: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Headphone profiles")
                .font(.title3.weight(.semibold))
                .padding(.horizontal, 4)
                .padding(.bottom, 4)
            ForEach(appSettings.eqProfiles) { profile in
                profileRow(profile)
            }
            if let output = EqualizerManager.shared.output, let active = appSettings.eqProfileID {
                Toggle(isOn: Binding(
                    get: { appSettings.eqOutputProfiles[output.id] == active },
                    set: { on in
                        appSettings.eqOutputProfiles[output.id] = on ? active : nil
                        appSettings.save()
                    }
                )) {
                    Text("Use for \(output.name)")
                        .font(.subheadline.weight(.medium))
                }
                .tint(accentColor)
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            Button { showImport = true } label: {
                Label("Import AutoEq profile", systemImage: "square.and.arrow.down")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accentColor)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(accentColor.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private func profileRow(_ profile: EQProfile) -> some View {
        let isOn = appSettings.eqProfileID == profile.id
        return Button {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                appSettings.eqProfileID = isOn ? nil : profile.id
            }
            EqualizerManager.shared.refresh()
            appSettings.save()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "headphones")
                Text(profile.name)
                    .font(.subheadline.weight(isOn ? .semibold : .medium))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if isOn { Image(systemName: "checkmark").font(.subheadline.weight(.bold)) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .foregroundStyle(isOn ? Color.white : Color.primary.opacity(0.88))
            .background(isOn ? AnyShapeStyle(accentColor) : AnyShapeStyle(Color.primary.opacity(0.07)),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .contextMenu {
            Button(role: .destructive) {
                appSettings.deleteEQProfile(profile.id)
                EqualizerManager.shared.refresh()
                appSettings.save()
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    // MARK: - Presets

    private var presets: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Presets")
                    .font(.title3.weight(.semibold))
                Spacer()
                if appSettings.eqPreset != .flat || appSettings.eqProfileID != nil {
                    Button { choose(.flat) } label: {
                        Label("Reset", systemImage: "arrow.counterclockwise")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(accentColor)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(accentColor.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .padding(.horizontal, 4)
            LazyVGrid(columns: presetColumns, spacing: 8) {
                ForEach(presetChoices, id: \.self) { preset in
                    presetChip(preset)
                }
            }
        }
    }

    private func presetChip(_ preset: EQPreset) -> some View {
        let isOn = appSettings.eqProfileID == nil && appSettings.eqPreset == preset
        return Button { choose(preset) } label: {
            Text(LocalizedStringKey(preset.rawValue))
                .font(.subheadline.weight(isOn ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                // Kept off the capsule's ends, so a long name shrinks before it touches them.
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .foregroundStyle(isOn ? Color.white : Color.primary.opacity(0.88))
                .background(isOn ? AnyShapeStyle(accentColor) : AnyShapeStyle(Color.primary.opacity(0.07)),
                            in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Changes

    /// A preset takes over from any profile.
    private func choose(_ preset: EQPreset) {
        withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
            appSettings.eqPreset = preset
            appSettings.eqProfileID = nil
        }
        EqualizerManager.shared.refresh()
        appSettings.save()
    }

    /// Editing lands on the profile in use, or turns a preset into Custom from where it stood.
    private func setCurve(_ newCurve: EQCurve) {
        appSettings.setEQCurve(newCurve)
        EqualizerManager.shared.refresh()
    }

    private func updateBand(_ change: (inout EQBand) -> Void) {
        var changed = curve
        guard changed.bands.indices.contains(band) else { return }
        change(&changed.bands[band])
        setCurve(changed)
    }
}

private extension EQBand.Kind {
    var title: LocalizedStringKey {
        switch self {
        case .peak: return "Bell"
        case .lowShelf: return "Low shelf"
        case .highShelf: return "High shelf"
        }
    }
}

// MARK: - AutoEq import

/// Paste an AutoEq ParametricEQ.txt, or pick the file, and it becomes a saved profile.
private struct AutoEqImportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccentColor) private var accentColor
    @State private var name = ""
    @State private var text = ""
    @State private var pickingFile = false
    @State private var query = ""
    @State private var catalog: [AutoEqCatalog.Entry] = []
    @State private var loadFailed = false
    @State private var fetching: String?

    private var parsed: EQCurve? { AutoEqParser.parse(text) }

    /// Every word typed found in the name, so "airpods pro 2" finds "Apple AirPods Pro 2 (ANC)".
    private var matches: [AutoEqCatalog.Entry] {
        let words = query.lowercased().split(separator: " ")
        guard !words.isEmpty else { return [] }
        return Array(catalog.lazy.filter { entry in
            let name = entry.name.lowercased()
            return words.allSatisfy { name.contains($0) }
        }.prefix(60))
    }

    @State private var pasting = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SheetTitle("AutoEq")
                    Text("Measured by AutoEq. When a model is listed several times, any of them will do.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    searchField
                    results
                    pasteSection
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Color.themeBg)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .tint(.primary)
                        .accessibilityLabel(Text("Cancel"))
                }
            }
            .auraSettleTopBar()
            .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.plainText, .text]) { result in
                guard case .success(let url) = result, let file = AutoEqParser.read(url) else { return }
                text = file.text
                if name.isEmpty { name = file.name }
            }
            .task {
                do { catalog = try await AutoEqCatalog.entries() } catch { loadFailed = true }
            }
        }
        // White and grey throughout: in the accent, every line of this sheet read as a link.
        .tint(.primary)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.themeBg)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search your headphones", text: $query)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .background(Color.themeGroupedBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder private var results: some View {
        if loadFailed {
            Text("The headphone list couldn't be loaded. Paste a profile below instead.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else if catalog.isEmpty {
            ProgressView().frame(maxWidth: .infinity)
        } else if !matches.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(matches.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 { Divider().padding(.leading, 14) }
                    Button { Task { await pick(entry) } } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.name).foregroundStyle(.primary)
                                Text(entry.source).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if fetching == entry.id { ProgressView() }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(fetching != nil)
                }
            }
            .background(Color.themeGroupedBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    /// For a profile from elsewhere: tucked away, since searching covers almost everyone.
    @ViewBuilder private var pasteSection: some View {
        if !pasting {
            Button { withAnimation(.snappy) { pasting = true } } label: {
                Label("Or paste a profile", systemImage: "doc.on.clipboard")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("Or paste a profile").font(.headline)
                TextField("Name", text: $name)
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .background(Color.themeGroupedBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                TextEditor(text: $text)
                    .font(.footnote.monospaced())
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 140)
                    .padding(8)
                    .background(Color.themeGroupedBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Text(!text.isEmpty && parsed == nil ? "No filters found in this text."
                                                    : "Paste the contents of an AutoEq ParametricEQ.txt, or choose the file.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button { pickingFile = true } label: {
                        Label("Choose File", systemImage: "doc")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color.primary.opacity(0.1), in: Capsule())
                    }
                    Button {
                        guard let parsed else { return }
                        save(name: name, curve: parsed)
                    } label: {
                        Text("Import")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color.white, in: Capsule())
                    }
                    .disabled(parsed == nil)
                    .opacity(parsed == nil ? 0.4 : 1)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func pick(_ entry: AutoEqCatalog.Entry) async {
        fetching = entry.id
        defer { fetching = nil }
        guard let curve = try? await AutoEqCatalog.curve(for: entry) else { loadFailed = true; return }
        save(name: entry.name, curve: curve)
    }

    /// Saved, put on, and kept for the headphones playing now: picking them is saying so.
    private func save(name: String, curve: EQCurve) {
        let settings = AppSettings.shared
        settings.addEQProfile(name: name, curve: curve)
        if let output = EqualizerManager.shared.output, let id = settings.eqProfileID {
            settings.eqOutputProfiles[output.id] = id
        }
        EqualizerManager.shared.refresh()
        dismiss()
    }
}

// MARK: - Curve editor

/// The curve's response drawn over a faint dB grid, from 20 Hz to 20 kHz, each band a
/// point at its frequency and gain that follows the finger both ways. A touch away from
/// every point moves the whole curve up or down.
private struct EQCurveEditor: View {
    let curve: EQCurve
    let selected: Int
    let onSelect: (Int) -> Void
    let onChange: (EQCurve) -> Void
    let onEnd: () -> Void
    @Environment(\.appAccentColor) private var accentColor

    /// The dB scale's column, left of the graph.
    static let axisGutter: CGFloat = 30
    /// How far in from each side the ends of the graph sit, so the outer points can be grabbed.
    static let edgeInset: CGFloat = 14
    static let range: ClosedRange<Float> = -12...12
    private static let scaleMarks: Set<Float> = [-12, 0, 12]
    private static let sampleCount = 96

    @State private var dragging: Int?
    /// Where the dragged band started, so a touch that doesn't move it leaves it exact.
    @State private var dragStart: EQBand?
    /// A drag that starts away from every point moves the whole curve: the curve it started from.
    @State private var shiftFrom: EQCurve?

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                grid
                EQResponseShape(samples: samples, closed: true)
                    .fill(LinearGradient(colors: [accentColor.opacity(0.32), accentColor.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
                EQResponseShape(samples: samples, closed: false)
                    .stroke(accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                ForEach(curve.bands.indices, id: \.self) { i in
                    node(i, at: point(i, in: size))
                }
            }
            .contentShape(Rectangle())
            .gesture(drag(in: size))
        }
        .environment(\.layoutDirection, .leftToRight)   // 20 Hz to 20 kHz, in every language
        .sensoryFeedback(.selection, trigger: curve.bands.map { $0.gain == 0 })
        .accessibilityElement(children: .contain)
    }

    /// The response at evenly spaced points across the graph, so a change of preset morphs it.
    private var samples: EQGains {
        EQGains((0..<Self.sampleCount).map { i in
            let fraction = Double(i) / Double(Self.sampleCount - 1)
            return Float(curve.responseDB(at: 20 * pow(1000, fraction)))
        })
    }

    private var grid: some View {
        Canvas { context, canvasSize in
            for db: Float in [-12, -6, 0, 6, 12] {
                let y = Self.y(for: db, height: canvasSize.height)
                var line = Path()
                line.move(to: CGPoint(x: Self.axisGutter, y: y))
                line.addLine(to: CGPoint(x: canvasSize.width, y: y))
                let isZero = db == 0
                context.stroke(line, with: .color(.primary.opacity(isZero ? 0.2 : 0.07)),
                               style: StrokeStyle(lineWidth: 1, dash: isZero ? [4, 4] : []))
                if Self.scaleMarks.contains(db) {
                    let label = db == 0 ? "0" : String(format: "%+.0f", db).replacingOccurrences(of: "-", with: "\u{2212}")
                    context.draw(Text(label)
                                    .font(.caption2.weight(.medium).monospacedDigit())
                                    .foregroundStyle(Color.primary.opacity(0.35)),
                                 at: CGPoint(x: Self.axisGutter - 8, y: y), anchor: .trailing)
                }
            }
            // The decades, so a point's frequency reads off the graph.
            for (freq, label) in ([(100, "100"), (1000, "1k"), (10000, "10k")] as [(Float, String)]) {
                let x = Self.x(for: freq, width: canvasSize.width)
                var line = Path()
                line.move(to: CGPoint(x: x, y: 0))
                line.addLine(to: CGPoint(x: x, y: canvasSize.height))
                context.stroke(line, with: .color(.primary.opacity(0.07)), lineWidth: 1)
                context.draw(Text(label)
                                .font(.caption2.weight(.medium).monospacedDigit())
                                .foregroundStyle(Color.primary.opacity(0.35)),
                             at: CGPoint(x: x + 4, y: canvasSize.height - 2), anchor: .bottomLeading)
            }
        }
    }

    private func node(_ i: Int, at position: CGPoint) -> some View {
        let isActive = dragging == i
        let isSelected = selected == i
        let band = curve.bands[i]
        return Circle()
            .fill(isSelected ? accentColor : Color.white)
            .frame(width: isActive ? 22 : (isSelected ? 18 : 14), height: isActive ? 22 : (isSelected ? 18 : 14))
            .overlay(Circle().strokeBorder(isSelected ? Color.white : accentColor, lineWidth: isSelected ? 2.5 : 3))
            .shadow(color: accentColor.opacity(isActive ? 0.6 : 0), radius: 10)
            .position(position)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isActive)
            .accessibilityElement()
            .accessibilityLabel("\(band.frequencyLabel) hertz")
            .accessibilityValue(String(format: "%+.1f decibels", band.gain))
            .accessibilityAdjustableAction { direction in
                var changed = curve
                changed.bands[i].gain = Self.clamp(band.gain + (direction == .increment ? 1 : -1))
                onSelect(i)
                onChange(changed)
                onEnd()
            }
    }

    private func drag(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { gesture in
                if dragging == nil && shiftFrom == nil {
                    if let nearest = nearestBand(to: gesture.startLocation, in: size) {
                        dragging = nearest
                        dragStart = curve.bands[nearest]
                        onSelect(nearest)
                    } else {
                        shiftFrom = curve
                    }
                }
                if let from = shiftFrom {
                    let delta = Self.value(forY: gesture.location.y, height: size.height)
                        - Self.value(forY: gesture.startLocation.y, height: size.height)
                    var changed = from
                    for i in changed.bands.indices { changed.bands[i].gain = Self.clamp(from.bands[i].gain + delta) }
                    onChange(changed)
                } else if let index = dragging, let start = dragStart, curve.bands.indices.contains(index) {
                    let moved = gesture.translation
                    guard abs(moved.width) + abs(moved.height) > 1 else { return }
                    var changed = curve
                    changed.bands[index].gain = Self.value(
                        forY: Self.y(for: Self.clamp(start.gain), height: size.height) + moved.height, height: size.height)
                    changed.bands[index].frequency = Self.frequency(
                        forX: Self.x(for: start.frequency, width: size.width) + moved.width, width: size.width)
                    onChange(changed)
                }
            }
            .onEnded { _ in
                dragging = nil
                dragStart = nil
                shiftFrom = nil
                onEnd()
            }
    }

    // MARK: Geometry

    private func point(_ i: Int, in size: CGSize) -> CGPoint {
        CGPoint(x: Self.x(for: curve.bands[i].frequency, width: size.width),
                y: Self.y(for: Self.clamp(curve.bands[i].gain), height: size.height))
    }

    /// The band whose point is within reach of the touch, the closest one if several are.
    private func nearestBand(to location: CGPoint, in size: CGSize) -> Int? {
        let distances = curve.bands.indices.map { i -> (Int, CGFloat) in
            let p = point(i, in: size)
            return (i, hypot(p.x - location.x, p.y - location.y))
        }
        guard let best = distances.min(by: { $0.1 < $1.1 }), best.1 <= 32 else { return nil }
        return best.0
    }

    static func plotStart() -> CGFloat { axisGutter + edgeInset }

    /// 20 Hz to 20 kHz across the graph, on a log scale.
    static func x(for frequency: Float, width: CGFloat) -> CGFloat {
        let fraction = log(Double(min(20000, max(20, frequency))) / 20) / log(1000)
        return plotStart() + (width - plotStart() - edgeInset) * CGFloat(fraction)
    }

    static func frequency(forX x: CGFloat, width: CGFloat) -> Float {
        let fraction = (x - plotStart()) / max(width - plotStart() - edgeInset, 1)
        return EqualizerView.roundedFrequency(20 * Float(pow(1000, Double(max(0, min(1, fraction))))))
    }

    /// Kept clear of the frame by the node's radius, so the top and bottom points show whole.
    static func y(for value: Float, height: CGFloat) -> CGFloat {
        let pad: CGFloat = 12
        let fraction = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
        return pad + (height - pad * 2) * (1 - fraction)
    }

    /// Snapped to half a decibel.
    static func value(forY y: CGFloat, height: CGFloat) -> Float {
        let pad: CGFloat = 12
        let fraction = 1 - (y - pad) / max(height - pad * 2, 1)
        let raw = range.lowerBound + Float(max(0, min(1, fraction))) * (range.upperBound - range.lowerBound)
        return (raw * 2).rounded() / 2
    }

    static func clamp(_ value: Float) -> Float {
        min(range.upperBound, max(range.lowerBound, value))
    }
}

// MARK: - Response shape

/// The response as a line through its samples, carried flat out to both edges of the
/// graph. Closed, it runs down to the bottom so it can be filled.
private struct EQResponseShape: Shape {
    var samples: EQGains
    let closed: Bool

    var animatableData: EQGains {
        get { samples }
        set { samples = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let values = samples.values
        guard values.count > 1 else { return Path() }
        let start = EQCurveEditor.plotStart()
        let span = rect.width - start - EQCurveEditor.edgeInset
        let points = values.indices.map { i in
            CGPoint(x: start + span * CGFloat(i) / CGFloat(values.count - 1),
                    y: EQCurveEditor.y(for: EQCurveEditor.clamp(Float(values[i])), height: rect.height))
        }
        var path = Path()
        let left = EQCurveEditor.axisGutter
        path.move(to: CGPoint(x: left, y: points[0].y))
        for point in points { path.addLine(to: point) }
        path.addLine(to: CGPoint(x: rect.width, y: points[points.count - 1].y))
        if closed {
            path.addLine(to: CGPoint(x: rect.width, y: rect.height))
            path.addLine(to: CGPoint(x: left, y: rect.height))
            path.closeSubpath()
        }
        return path
    }
}

/// The sampled response as something SwiftUI can animate, so a preset morphs the curve into place.
private struct EQGains: VectorArithmetic {
    var values: [Double]

    init(_ samples: [Float]) { values = samples.map(Double.init) }
    private init(values: [Double]) { self.values = values }

    static var zero: EQGains { EQGains(values: []) }

    static func + (lhs: EQGains, rhs: EQGains) -> EQGains { combine(lhs, rhs, +) }
    static func - (lhs: EQGains, rhs: EQGains) -> EQGains { combine(lhs, rhs, -) }

    mutating func scale(by rhs: Double) {
        values = values.map { $0 * rhs }
    }

    var magnitudeSquared: Double {
        values.reduce(0) { $0 + $1 * $1 }
    }

    /// Element by element, the shorter side read as zeros (`zero` is empty).
    private static func combine(_ lhs: EQGains, _ rhs: EQGains, _ op: (Double, Double) -> Double) -> EQGains {
        let count = max(lhs.values.count, rhs.values.count)
        return EQGains(values: (0..<count).map { i in
            op(i < lhs.values.count ? lhs.values[i] : 0, i < rhs.values.count ? rhs.values[i] : 0)
        })
    }
}

#Preview {
    EqualizerView()
}
