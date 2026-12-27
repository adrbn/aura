import SwiftUI
import UniformTypeIdentifiers

/// The ten-band parametric equaliser, driven by the same `EqualizerManager` the phone uses —
/// the filtering itself is a vDSP biquad on the audio tap, identical on both platforms.
/// Each band is a row: frequency and Q typed in, gain on a slider.
struct MacEqualizerView: View {
    @State private var settings = AppSettings.shared
    @State private var importing = false
    @State private var importName = ""
    @State private var importText = ""
    @State private var pickingFile = false

    @Environment(\.appAccentColor) private var accentColor
    private let range: ClosedRange<Float> = -12...12

    private var curve: EQCurve { settings.eqCurve }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Equaliser").auraDisplay(24)
                Spacer()
                Button("Flat") { choose(.flat) }
                    .buttonStyle(.borderless)
                    .disabled(!curve.isActive && settings.eqProfileID == nil)
            }

            Picker("Preset", selection: presetBinding) {
                ForEach(EQPreset.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
            }
            .labelsHidden()
            .frame(maxWidth: .infinity)

            profileControls

            VStack(spacing: 6) {
                ForEach(curve.bands.indices, id: \.self) { index in
                    bandRow(index)
                }
                gainRow("Preamp", value: curve.preamp) { value in
                    var changed = curve
                    changed.preamp = value
                    apply(changed)
                }
            }

            if importing { importForm }
        }
        .padding(20)
        .frame(width: 400)
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.plainText, .text]) { result in
            guard case .success(let url) = result, let file = AutoEqParser.read(url) else { return }
            importText = file.text
            if importName.isEmpty { importName = file.name }
        }
    }

    // MARK: - Profiles

    @ViewBuilder private var profileControls: some View {
        HStack {
            Picker("Profile", selection: profileBinding) {
                Text("None").tag(UUID?.none)
                ForEach(settings.eqProfiles) { Text($0.name).tag(UUID?.some($0.id)) }
            }
            if let active = settings.eqProfileID {
                Button {
                    settings.deleteEQProfile(active)
                    settings.save()
                    EqualizerManager.shared.refresh()
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Delete")
            }
            Button {
                importing.toggle()
            } label: {
                Image(systemName: "square.and.arrow.down")
            }
            .buttonStyle(.borderless)
            .help("Import AutoEq profile")
        }
        if let output = EqualizerManager.shared.output, let active = settings.eqProfileID {
            Toggle(isOn: Binding(
                get: { settings.eqOutputProfiles[output.id] == active },
                set: { on in
                    settings.eqOutputProfiles[output.id] = on ? active : nil
                    settings.save()
                }
            )) {
                Text("Use for \(output.name)")
            }
            .toggleStyle(.switch)
            .controlSize(.small)
        }
    }

    private var importForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Import AutoEq profile").font(.headline)
            TextField("Name", text: $importName)
            TextEditor(text: $importText)
                .font(.system(size: 11).monospaced())
                .frame(height: 120)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.15)))
            Group {
                if !importText.isEmpty && AutoEqParser.parse(importText) == nil {
                    Text("No filters found in this text.")
                } else {
                    Text("Paste the contents of an AutoEq ParametricEQ.txt, or choose the file.")
                }
            }
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Choose File") { pickingFile = true }
                Spacer()
                Button("Cancel") { closeImport() }
                Button("Import") {
                    guard let parsed = AutoEqParser.parse(importText) else { return }
                    settings.addEQProfile(name: importName, curve: parsed)
                    EqualizerManager.shared.refresh()
                    closeImport()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(AutoEqParser.parse(importText) == nil)
            }
        }
    }

    private func closeImport() {
        importing = false
        importName = ""
        importText = ""
    }

    // MARK: - Bands

    /// Frequency and Q as numbers to type, the gain on a slider between them.
    private func bandRow(_ index: Int) -> some View {
        let band = curve.bands[index]
        return HStack(spacing: 8) {
            TextField("Hz", value: bandBinding(index, \.frequency, in: 20...20000), format: .number.precision(.fractionLength(0...1)))
                .frame(width: 58)
                .multilineTextAlignment(.trailing)
                .help(Text("Frequency"))
            gainSlider(value: band.gain) { value in
                var changed = curve
                changed.bands[index].gain = value
                apply(changed)
            }
            TextField("Q", value: bandBinding(index, \.q, in: 0.05...20), format: .number.precision(.fractionLength(0...2)))
                .frame(width: 44)
                .multilineTextAlignment(.trailing)
                .help(Text("Q"))
        }
        .font(.system(size: 11).monospacedDigit())
        .textFieldStyle(.roundedBorder)
        .controlSize(.small)
    }

    private func gainRow(_ title: LocalizedStringKey, value: Float, set: @escaping (Float) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 58, alignment: .trailing)
            gainSlider(value: value, set: set)
            Color.clear.frame(width: 44, height: 1)
        }
        .controlSize(.small)
    }

    private func gainSlider(value: Float, set: @escaping (Float) -> Void) -> some View {
        HStack(spacing: 6) {
            Slider(value: Binding(get: { Double(value) }, set: { set((Float($0) * 2).rounded() / 2) }),
                   in: Double(range.lowerBound)...Double(range.upperBound))
                .tint(accentColor)
            Text(String(format: "%+.1f", value))
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
        }
    }

    private func bandBinding(_ index: Int, _ keyPath: WritableKeyPath<EQBand, Float>,
                             in limits: ClosedRange<Float>) -> Binding<Double> {
        Binding(
            get: { curve.bands.indices.contains(index) ? Double(curve.bands[index][keyPath: keyPath]) : 0 },
            set: { value in
                guard curve.bands.indices.contains(index) else { return }
                var changed = curve
                changed.bands[index][keyPath: keyPath] = min(limits.upperBound, max(limits.lowerBound, Float(value)))
                apply(changed)
            }
        )
    }

    // MARK: - Changes

    private var presetBinding: Binding<EQPreset> {
        Binding(get: { settings.eqPreset }, set: { choose($0) })
    }

    private var profileBinding: Binding<UUID?> {
        Binding(
            get: { settings.eqProfileID },
            set: { id in
                settings.eqProfileID = id
                settings.save()
                EqualizerManager.shared.refresh()
            }
        )
    }

    /// A preset takes over from any profile.
    private func choose(_ preset: EQPreset) {
        settings.eqPreset = preset
        settings.eqProfileID = nil
        settings.save()
        EqualizerManager.shared.refresh()
    }

    /// Any hand adjustment lands on the profile in use, or makes the setting Custom —
    /// otherwise a named preset would keep claiming credit for bands it no longer describes.
    private func apply(_ changed: EQCurve) {
        settings.setEQCurve(changed)
        settings.save()
        EqualizerManager.shared.refresh()
    }
}
