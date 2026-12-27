import SwiftUI

/// Settings > App Icon: the icon on the Home Screen, original by default.
struct AppIconView: View {
    /// Each name is an `.icon` file of the app, and its picture here is "<name>-preview".
    private static let icons: [(name: String?, title: LocalizedStringKey)] = [
        (nil, "Original"), ("IconEqualizer", "Equalizer"), ("IconEqualizerBlue", "Blue Equalizer"),
        ("IconEqualizerBlack", "Black Equalizer"), ("IconNotes", "Music Notes"), ("IconNoteRed", "Note on Red"),
        ("IconWave", "Sound Wave"), ("IconHeadphones", "Headphones"), ("IconVinyl", "Vinyl"),
    ]
    @State private var current = UIApplication.shared.alternateIconName
    @Environment(\.appAccentColor) private var accentColor

    var body: some View {
        List {
            SettingsPageTitle("App Icon")
            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3), spacing: 20) {
                    ForEach(Self.icons, id: \.name) { icon in
                        Button { choose(icon.name) } label: { cell(icon.name, icon.title) }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(current == icon.name ? .isSelected : [])
                    }
                }
                .padding(.vertical, 12)
            }
        }
        .settingsPageBar("App Icon")
    }

    private func cell(_ name: String?, _ title: LocalizedStringKey) -> some View {
        VStack(spacing: 8) {
            Image("\(name ?? "AppIcon")-preview")
                .resizable()
                .scaledToFit()
                .frame(width: 80, height: 80)
                .padding(5)
                .overlay {
                    if current == name {
                        RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(accentColor, lineWidth: 2.5)
                    }
                }
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(current == name ? .primary : .secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .contentShape(Rectangle())
    }

    private func choose(_ name: String?) {
        guard name != current else { return }
        let before = current
        current = name
        Task {
            do {
                try await UIApplication.shared.setAlternateIconName(name)
            } catch {
                current = before
                AppLogger.shared.log("❌ App icon \(name ?? "original"): \(error.localizedDescription)")
            }
        }
    }
}
