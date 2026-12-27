import SwiftUI

/// Settings ▸ Made For You: which mixes the Home shelf makes, from which genres, and how
/// long they run. Leaving the page rebuilds the shelf if anything changed.
struct MadeForYouSettingsView: View {
    @Environment(ServerManager.self) private var serverManager
    @AppStorage(MixPreferences.timeOfDayKey) private var timeOfDay = true
    @AppStorage(MixPreferences.genreMixesKey) private var genreMixes = true
    @AppStorage(MixPreferences.discoverKey) private var discover = true
    @AppStorage(MixPreferences.genresKey) private var genresRaw = ""
    @AppStorage(MixPreferences.blendGenresKey) private var blendGenres = false
    @AppStorage(MixPreferences.lengthKey) private var length = 50
    @AppStorage(MixPreferences.excludedGenresKey) private var excludedRaw = ""
    @AppStorage(MixPreferences.moodKey(.chill)) private var chill = true
    @AppStorage(MixPreferences.moodKey(.focus)) private var focus = true
    @AppStorage(MixPreferences.moodKey(.feelGood)) private var feelGood = true
    @AppStorage(MixPreferences.moodKey(.energy)) private var energy = true
    @State private var serverGenres: [GenreEntry] = []
    @State private var allGenres: [String] = []
    @State private var signatureOnAppear = ""
    @State private var generator = MixGenerator.shared
    private var accentColor: Color { AppSettings.shared.activeTheme.accentColor }

    private var pickedGenres: [String] {
        genresRaw.split(separator: "\n").map(String.init)
    }

    private var leftOut: [MixPreferences.LeftOutGenre] { MixPreferences.leftOut(excludedRaw) }

    var body: some View {
        List { SettingsPageTitle("Made For You"); EnterRows {
            Section {
                Toggle("Time of Day Mix", isOn: $timeOfDay)
                ForEach(MixGenerator.Mood.allCases, id: \.self) { mood in
                    Toggle(mood.title, isOn: moodBinding(mood))
                }
                Toggle("Genre Mixes", isOn: $genreMixes)
                Toggle("New Discoveries", isOn: $discover)
            } header: {
                Text("Mixes")
            } footer: {
                Text("The time of day mix follows the hour: morning, afternoon, evening or late night.")
            }

            if genreMixes {
                Section {
                    if pickedGenres.count > 1 {
                        Toggle("Blend into One Mix", isOn: $blendGenres)
                    }
                    row(String(localized: "Automatic"), selected: pickedGenres.isEmpty) { genresRaw = "" }
                    ForEach(serverGenres, id: \.value) { genre in
                        row(genre.value, selected: pickedGenres.contains(genre.value)) { toggle(genre.value) }
                    }
                } header: {
                    Text("Genres")
                } footer: {
                    Text("Automatic makes a mix for each of the four genres you play and like most. Tick genres to choose them yourself.")
                }
            }

            Section {
                ForEach(leftOut) { left in
                    HStack(spacing: 12) {
                        Text(left.genre)
                        Spacer()
                        Menu {
                            ForEach(1...12, id: \.self) { month in
                                Toggle(MixPreferences.monthNames[month - 1], isOn: Binding(
                                    get: { left.months.contains(month) },
                                    set: { setMonth(month, of: left, to: $0) }))
                            }
                        } label: {
                            Text(left.when).multilineTextAlignment(.trailing)
                        }
                        .menuActionDismissBehavior(.disabled)
                        Button { setExcluded(left.genre, false) } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Remove"))
                    }
                }
                Menu {
                    ForEach(allGenres.filter { genre in !leftOut.contains { $0.genre == genre } }, id: \.self) { genre in
                        Button(genre) { setExcluded(genre, true) }
                    }
                } label: {
                    Label("Leave Out a Genre", systemImage: "minus.circle")
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .disabled(allGenres.isEmpty)
            } header: {
                Text("Left Out of Mixes")
            } footer: {
                Text("Songs in these genres never play in a mix, except in the months you choose.")
            }

            Section {
                Picker("Songs per Mix", selection: $length) {
                    Text(verbatim: "25").tag(25)
                    Text(verbatim: "50").tag(50)
                    Text(verbatim: "100").tag(100)
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Songs per Mix")
            }

            Section {
                Button {
                    Task { await generator.generate() }
                } label: {
                    HStack {
                        Label("Make New Mixes Now", systemImage: "arrow.clockwise")
                        Spacer()
                        if generator.isGenerating { ProgressView() }
                    }
                }
                .disabled(generator.isGenerating)
            } footer: {
                Text("Mixes are made again every eight hours, and when the time of day changes.")
            }
        } }
        .endsAboveBottomChrome()
        .scrollIndicators(.hidden)
        .auraSettingsRowHeight()
        .settingsPageBar("Made For You")
        .tint(accentColor)
        .task { await loadGenres() }
        .onAppear { signatureOnAppear = MixPreferences.signature }
        .onDisappear {
            guard MixPreferences.signature != signatureOnAppear else { return }
            Task { await MixGenerator.shared.generate() }
        }
    }

    private func moodBinding(_ mood: MixGenerator.Mood) -> Binding<Bool> {
        switch mood {
        case .chill: return $chill
        case .focus: return $focus
        case .feelGood: return $feelGood
        case .energy: return $energy
        }
    }

    private func row(_ name: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(name).foregroundStyle(.primary)
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(accentColor) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func toggle(_ genre: String) {
        var picked = pickedGenres
        if let i = picked.firstIndex(of: genre) { picked.remove(at: i) } else { picked.append(genre) }
        genresRaw = picked.joined(separator: "\n")
    }

    private func setExcluded(_ genre: String, _ excluded: Bool) {
        let kept = leftOut.filter { $0.genre != genre }
        excludedRaw = MixPreferences.raw(excluded ? kept + [.init(genre: genre)] : kept)
    }

    private func setMonth(_ month: Int, of left: MixPreferences.LeftOutGenre, to plays: Bool) {
        excludedRaw = MixPreferences.raw(leftOut.map {
            guard $0.genre == left.genre else { return $0 }
            return .init(genre: $0.genre, months: plays ? $0.months.union([month]) : $0.months.subtracting([month]))
        })
    }

    /// The server's genres, biggest first, so the ones worth a mix are at the top; every
    /// genre, A to Z, to leave out.
    private func loadGenres() async {
        // The library read at launch lists them at once; the server then has the last word.
        if allGenres.isEmpty, let local = LibraryIndex.shared.genres { show(local) }
        guard let server = serverManager.currentServer,
              let genres = try? await SubsonicClient.shared.getGenres(server: server) else { return }
        show(genres)
    }

    private func show(_ genres: [GenreEntry]) {
        allGenres = genres.map(\.value).filter { !$0.isEmpty }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        serverGenres = genres
            .filter { ($0.songCount ?? 0) >= 8 && !$0.value.isEmpty }
            .sorted { ($0.songCount ?? 0) > ($1.songCount ?? 0) }
    }
}
