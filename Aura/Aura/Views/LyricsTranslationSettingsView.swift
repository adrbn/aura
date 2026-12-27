import SwiftUI

/// Lyrics translation: the reader's own Gemini key, set up in a minute, then checked.
///
/// Gemini is the only translator. Without a key nothing is translated, so this screen is
/// mostly a setup: what it gives, three steps to a free key, a field that takes a paste.
struct LyricsTranslationSettingsView: View {
    #if os(macOS)
    private static let onMac = true
    #else
    private static let onMac = false
    #endif

    private enum Check: Equatable {
        case idle, checking, works
        case failed(String)
    }

    @State private var key = ""
    @State private var hasKey = GeminiLyricsTranslator.isConfigured
    @State private var check: Check = .idle
    @State private var checkedAt: Date?

    private static let keyPage = URL(string: "https://aistudio.google.com/apikey")!

    /// "French": the language translations are written in, the iPhone's own.
    private var targetName: String {
        let target = LyricsTranslator.target
        return target.languageCode.flatMap { Locale.current.localizedString(forLanguageCode: $0.identifier) }?
            .localizedCapitalized ?? target.minimalIdentifier
    }

    var body: some View {
        Form {
            SettingsPageTitle("Lyrics Translation")
            Section {
                Text("Lyrics translated into \(targetName) by Gemini, with your own key. Songs already in it aren't translated.")
                    .foregroundStyle(.secondary)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            if hasKey {
                keySection
            } else {
                setupSection
            }
            Section {
            } footer: {
                Text(Self.onMac ? LocalizedStringKey("The key stays in this Mac's Keychain. Only the lyrics you translate go to Google, with the song's title and artist.")
                                : LocalizedStringKey("The key stays in this iPhone's Keychain. Only the lyrics you translate go to Google, with the song's title and artist."))
            }
        }
        #if os(iOS)
        .endsAboveBottomChrome()
        .auraSettingsRowHeight()
        .navigationBarTitleDisplayMode(.inline)
        #else
        .formStyle(.grouped)
        #endif
        .settingsPageBar("Lyrics Translation")
        .task { if hasKey, check == .idle { await runCheck() } }
    }

    // MARK: No key yet

    @ViewBuilder
    private var setupSection: some View {
        Section {
            KeyField(prompt: "Gemini API Key", text: $key, onSubmit: save)
        }
        Section {
            KeyPrimaryButton(title: "Save", disabled: key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                             action: save)
            KeyGetLink(title: "Get a free key from Google AI Studio", url: Self.keyPage)
        } footer: {
            Text("A Google account is all it takes: no card, no subscription.")
        }
    }

    // MARK: With a key

    @ViewBuilder
    private var keySection: some View {
        if let banner {
            Section { KeyStatusBanner(state: banner, checkedAt: checkedAt) }
        }
        Section {
            Button("Check the Key") { Task { await runCheck() } }
                .disabled(check == .checking)
        } footer: {
            Text(Self.onMac ? LocalizedStringKey("Click the translate button beside the lyrics to show or hide the translation.") : LocalizedStringKey("Tap the translate button above the lyrics to show or hide the translation."))
        }
        Section {
            Button("Remove the Key", role: .destructive) {
                GeminiLyricsTranslator.removeKey()
                hasKey = false
                check = .idle
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var banner: KeyStatusBanner.State? {
        switch check {
        case .idle: return nil
        case .checking: return .checking
        case .works: return .valid
        case .failed(let reason): return .refused(reason)
        }
    }

    private func save() {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        GeminiLyricsTranslator.save(key: trimmed)
        key = ""
        hasKey = GeminiLyricsTranslator.isConfigured
        Task { await runCheck() }
    }

    private func runCheck() async {
        defer { checkedAt = Date() }
        check = .checking
        do {
            try await GeminiLyricsTranslator.check()
            check = .works
        } catch {
            check = .failed(error.localizedDescription)
        }
    }
}
