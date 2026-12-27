import SwiftUI

/// A playlist written as rules — a genre, a span of years, a rating, how often or how lately
/// it was played — and filled from the library index. It is saved as an ordinary playlist on
/// the server, so every app and device plays it; the rules travel through iCloud and the
/// songs are chosen again each time the playlist is opened.
struct SmartRules: Codable, Equatable {
    enum Rule: Codable, Hashable {
        case genre(String)
        case artist(String)
        case years(Int, Int)
        case minRating(Int)
        case minPlays(Int)
        case favourite
        case addedWithin(days: Int)
        case notPlayedFor(days: Int)
    }

    enum Sort: String, Codable, CaseIterable {
        case random, mostPlayed, recentlyAdded, year

        var label: LocalizedStringKey {
            switch self {
            case .random: "Random"
            case .mostPlayed: "Most Played"
            case .recentlyAdded: "Recently Added"
            case .year: "Year"
            }
        }
    }

    var rules: [Rule] = []
    var matchAll = true
    var sort: Sort = .random
    var limit = 100

    func songs(from all: [Song], now: Date = Date()) -> [Song] {
        let matched = all.filter { song in
            guard !rules.isEmpty else { return true }
            return matchAll ? rules.allSatisfy { Self.matches($0, song, now) }
                            : rules.contains { Self.matches($0, song, now) }
        }
        let sorted: [Song]
        switch sort {
        case .random:
            // The same draw all day: opening the playlist twice doesn't deal it again.
            let day = Int(now.timeIntervalSince1970 / 86_400)
            sorted = matched.sorted { Self.hash($0.id, day) < Self.hash($1.id, day) }
        case .mostPlayed:
            sorted = matched.sorted { ($0.playCount ?? 0) > ($1.playCount ?? 0) }
        case .recentlyAdded:
            sorted = matched.sorted { ($0.created ?? "") > ($1.created ?? "") }
        case .year:
            sorted = matched.sorted { ($0.year ?? 0) > ($1.year ?? 0) }
        }
        return Array(sorted.prefix(limit))
    }

    private static func matches(_ rule: Rule, _ song: Song, _ now: Date) -> Bool {
        switch rule {
        case .genre(let g): return song.genreNames.contains { $0.localizedCaseInsensitiveContains(g) }
        case .artist(let a):
            let a = a.trimmingCharacters(in: .whitespaces)
            return a.isEmpty || song.artist?.localizedCaseInsensitiveContains(a) == true
        case .years(let from, let to): return song.year.map { min(from, to)...max(from, to) ~= $0 } ?? false
        case .minRating(let n): return (song.userRating ?? 0) >= n
        case .minPlays(let n): return (song.playCount ?? 0) >= n
        case .favourite: return song.starred != nil
        case .addedWithin(let days):
            guard let added = date(song.created) else { return false }
            return now.timeIntervalSince(added) <= Double(days) * 86_400
        case .notPlayedFor(let days):
            guard let played = date(song.played) else { return true }
            return now.timeIntervalSince(played) > Double(days) * 86_400
        }
    }

    private static func date(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    /// FNV-1a: Swift's own hash changes at every launch.
    private static func hash(_ id: String, _ day: Int) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in "\(id)|\(day)".utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return h
    }
}

/// Where the rules live: iCloud's key-value store, so the Mac and the iPad refill the same
/// playlist, with a local copy for when iCloud is off.
enum SmartPlaylists {
    private static func key(_ id: String) -> String { "aura.smart.\(id)" }

    static func rules(for playlistId: String) -> SmartRules? {
        let data = NSUbiquitousKeyValueStore.default.data(forKey: key(playlistId))
            ?? UserDefaults.standard.data(forKey: key(playlistId))
        return data.flatMap { try? JSONDecoder().decode(SmartRules.self, from: $0) }
    }

    static func save(_ rules: SmartRules, for playlistId: String) {
        guard let data = try? JSONEncoder().encode(rules) else { return }
        UserDefaults.standard.set(data, forKey: key(playlistId))
        NSUbiquitousKeyValueStore.default.set(data, forKey: key(playlistId))
        NSUbiquitousKeyValueStore.default.synchronize()
    }

    /// Chooses the songs again and writes them over the playlist when they changed.
    /// Returns true when the server's list was replaced.
    static func refresh(_ playlist: PlaylistWithSongs, server: ServerConfig) async -> Bool {
        guard let rules = rules(for: playlist.id), let all = await LibraryIndex.shared.songs else { return false }
        let ids = rules.songs(from: all).map(\.id)
        guard ids != (playlist.entry ?? []).map(\.id) else { return false }
        return (try? await SubsonicClient.shared.createPlaylist(server: server, name: playlist.name,
                                                                songIds: ids, playlistId: playlist.id)) != nil
    }
}

struct SmartPlaylistEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccentColor) private var accent
    /// Nil for a new playlist.
    let playlistId: String?
    let onSaved: (Playlist) -> Void

    @State private var name: String
    @State private var rules: SmartRules
    @State private var saving = false
    @State private var failed = false

    init(playlistId: String? = nil, name: String = "", onSaved: @escaping (Playlist) -> Void) {
        self.playlistId = playlistId
        self.onSaved = onSaved
        _name = State(initialValue: name)
        _rules = State(initialValue: playlistId.flatMap(SmartPlaylists.rules(for:))
                       ?? SmartRules(rules: [.favourite]))
    }

    private var library: [Song] { LibraryIndex.shared.songs ?? [] }
    private var matches: [Song] { rules.songs(from: library) }
    private var genres: [String] {
        (LibraryIndex.shared.genres ?? []).map(\.value).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            Form {
                SettingsPageTitle(playlistId == nil ? "New Smart Playlist" : "Edit Rules")
                Section {
                    TextField("Name", text: $name)
                }
                Section {
                    if rules.rules.count > 1 {
                        Picker("Match", selection: $rules.matchAll) {
                            Text("All").tag(true)
                            Text("Any").tag(false)
                        }
                        .pickerStyle(.segmented)
                    }
                    ForEach(rules.rules.indices, id: \.self) { i in
                        ruleRow(i)
                    }
                    .onDelete { rules.rules.remove(atOffsets: $0) }
                    addRuleMenu
                } header: {
                    Text("Rules")
                }
                Section {
                    Picker("Sort", selection: $rules.sort) {
                        ForEach(SmartRules.Sort.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    Stepper(value: $rules.limit, in: 25...200, step: 25) {
                        Text("Up to \(rules.limit) songs")
                    }
                } footer: {
                    Text("The songs are chosen again each time the playlist is opened.")
                }
                Section {
                    let found = matches
                    LabeledContent {
                        Text("\(found.count) songs")
                    } label: {
                        Label("Smart Playlist", systemImage: "wand.and.stars")
                    }
                    ForEach(found.prefix(5)) { song in
                        VStack(alignment: .leading, spacing: 2) {
                            MarqueeText(text: song.displayTitle, alignment: .leading)
                            MarqueeText(text: song.displayArtist?.displayCredit ?? "", font: .caption, color: .secondary, alignment: .leading)
                        }
                    }
                }
            }
            .tint(accent)
            .settingsPageBar(playlistId == nil ? "New Smart Playlist" : "Edit Rules")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else {
                        Button("Save") { Task { await save() } }
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || matches.isEmpty)
                    }
                }
            }
            .alert("Couldn’t Save", isPresented: $failed) { Button("OK", role: .cancel) {} }
        }
    }

    @ViewBuilder
    private func ruleRow(_ i: Int) -> some View {
        switch rules.rules[i] {
        case .genre(let g):
            Picker(selection: Binding(get: { g }, set: { rules.rules[i] = .genre($0) })) {
                ForEach(genres.contains(g) ? genres : [g] + genres, id: \.self) { Text($0).tag($0) }
            } label: { Label("Genre", systemImage: "guitars") }
        case .artist(let a):
            LabeledContent {
                TextField("Artist", text: Binding(get: { a }, set: { rules.rules[i] = .artist($0) }))
                    .multilineTextAlignment(.trailing)
                    .autocorrectionDisabled()
            } label: { Label("Artist", systemImage: "music.mic") }
        case .years(let from, let to):
            LabeledContent {
                HStack(spacing: 6) {
                    yearField(from) { rules.rules[i] = .years($0, to) }
                    Text("–")
                    yearField(to) { rules.rules[i] = .years(from, $0) }
                }
            } label: { Label("Year", systemImage: "calendar") }
        case .minRating(let n):
            Picker(selection: Binding(get: { n }, set: { rules.rules[i] = .minRating($0) })) {
                ForEach(1...5, id: \.self) { Text(String(repeating: "★", count: $0)).tag($0) }
            } label: { Label("Rating", systemImage: "star") }
        case .minPlays(let n):
            Stepper(value: Binding(get: { n }, set: { rules.rules[i] = .minPlays($0) }), in: 1...500) {
                Label("At least \(n) plays", systemImage: "arrow.counterclockwise")
            }
        case .favourite:
            Label("Favorite Songs", systemImage: "heart.fill")
        case .addedWithin(let days):
            Picker(selection: Binding(get: { days }, set: { rules.rules[i] = .addedWithin(days: $0) })) {
                ForEach([7, 30, 90, 180, 365], id: \.self) { Text("\($0) days").tag($0) }
            } label: { Label("Added in the Last", systemImage: "sparkles") }
        case .notPlayedFor(let days):
            Picker(selection: Binding(get: { days }, set: { rules.rules[i] = .notPlayedFor(days: $0) })) {
                ForEach([30, 90, 180, 365], id: \.self) { Text("\($0) days").tag($0) }
            } label: { Label("Not Played For", systemImage: "moon.zzz") }
        }
    }

    private func yearField(_ value: Int, set: @escaping (Int) -> Void) -> some View {
        TextField("", value: Binding(get: { value }, set: set), format: .number.grouping(.never))
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .frame(width: 56)
    }

    private var addRuleMenu: some View {
        Menu {
            Button { rules.rules.append(.genre(genres.first ?? "")) } label: { Label("Genre", systemImage: "guitars") }
            Button { rules.rules.append(.artist("")) } label: { Label("Artist", systemImage: "music.mic") }
            Button {
                let y = Calendar.current.component(.year, from: Date())
                rules.rules.append(.years(y - 10, y))
            } label: { Label("Year", systemImage: "calendar") }
            Button { rules.rules.append(.minRating(4)) } label: { Label("Rating", systemImage: "star") }
            Button { rules.rules.append(.minPlays(5)) } label: { Label("Play Count", systemImage: "arrow.counterclockwise") }
            if !rules.rules.contains(.favourite) {
                Button { rules.rules.append(.favourite) } label: { Label("Favorite Songs", systemImage: "heart") }
            }
            Button { rules.rules.append(.addedWithin(days: 30)) } label: { Label("Added in the Last", systemImage: "sparkles") }
            Button { rules.rules.append(.notPlayedFor(days: 90)) } label: { Label("Not Played For", systemImage: "moon.zzz") }
        } label: {
            Label("Add Rule", systemImage: "plus.circle.fill")
        }
    }

    private func save() async {
        guard let server = ServerManager.shared.currentServer else { return }
        saving = true
        defer { saving = false }
        let name = name.trimmingCharacters(in: .whitespaces)
        guard let saved = try? await SubsonicClient.shared.createPlaylist(
            server: server, name: name, songIds: matches.map(\.id), playlistId: playlistId)
        else { failed = true; return }
        // Replacing the songs leaves the name as it was: a new one goes on its own.
        if let playlistId {
            try? await SubsonicClient.shared.updatePlaylist(server: server, id: playlistId, name: name)
        }
        SmartPlaylists.save(rules, for: playlistId ?? saved.id)
        onSaved(saved)
        dismiss()
    }
}
