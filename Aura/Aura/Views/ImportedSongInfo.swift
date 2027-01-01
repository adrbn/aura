import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Review after an import

/// What an import found to change: details Deezer can fill in, songs the server already has,
/// songs nothing was found for. Nothing is written before the user says so.
@MainActor @Observable
final class ImportReview {
    static let shared = ImportReview()

    struct Proposal: Identifiable {
        var id: String { after.id }
        let before: Song
        let after: Song
        let artwork: Data?
        var accepted = true
    }

    struct Duplicate: Identifiable {
        var id: String { song.id }
        let song: Song
        var remove = true
    }

    var proposals: [Proposal] = []
    var duplicates: [Duplicate] = []
    var unmatched: [Song] = []
    var isPresented = false

    var isEmpty: Bool { proposals.isEmpty && duplicates.isEmpty && unmatched.isEmpty }

    /// Songs already shown once, kept so the import and the launch check never list a song twice.
    private static let reviewedKey = "importsReviewed"

    func review(_ songs: [Song]) {
        var reviewed = Set(UserDefaults.standard.stringArray(forKey: Self.reviewedKey) ?? [])
        let fresh = songs.filter { !reviewed.contains($0.id) }
        guard !fresh.isEmpty else { return }
        fresh.forEach { reviewed.insert($0.id) }
        UserDefaults.standard.set(Array(reviewed), forKey: Self.reviewedKey)
        Task { await look(at: fresh) }
    }

    private func look(at songs: [Song]) async {
        for song in songs {
            var after: Song?
            var artwork: Data?
            if song.artist == nil || song.album == nil || song.coverArt == nil {
                let fileName = ((song.path ?? song.title) as NSString).deletingPathExtension
                if let found = await ImportMatch.find(title: song.artist == nil ? nil : song.title, artist: song.artist,
                                                      fileName: fileName, seconds: song.duration) {
                    after = song.filled(with: found)
                    artwork = song.coverArt == nil ? found.cover : nil
                }
            }
            if await Self.serverHas(after ?? song) {
                duplicates.append(Duplicate(song: after ?? song))
            } else if let after {
                proposals.append(Proposal(before: song, after: after, artwork: artwork))
            } else if song.artist == nil {
                unmatched.append(song)
            }
        }
        if !isEmpty { isPresented = true }
    }

    /// Same title, same artist, same length within two seconds, on the server.
    private static func serverHas(_ song: Song) async -> Bool {
        guard let artist = song.artist, let server = ServerManager.shared.currentServer,
              ServerManager.shared.hasNetwork, !AppSettings.shared.offlineMode,
              let found = try? await SubsonicClient.shared.search3(server: server, query: "\(artist) \(song.title)",
                                                                   artistCount: 0, albumCount: 0, songCount: 10)
        else { return false }
        return (found.song ?? []).contains { other in
            ImportMatch.fold(other.title) == ImportMatch.fold(song.title)
                && ImportMatch.fold(other.artist ?? "").contains(ImportMatch.fold(artist))
                && abs((other.duration ?? 0) - (song.duration ?? 0)) <= 2
        }
    }

    func apply() {
        for proposal in proposals where proposal.accepted {
            DownloadManager.shared.updateImported(proposal.after, artwork: proposal.artwork)
        }
        for duplicate in duplicates where duplicate.remove {
            DownloadManager.shared.deleteSong(duplicate.song.id)
        }
        close()
    }

    func close() {
        proposals = []
        duplicates = []
        unmatched = []
        isPresented = false
    }
}

struct ImportReviewSheet: View {
    @State private var review = ImportReview.shared
    @State private var editing: Song?

    var body: some View {
        NavigationStack {
            List {
                SheetTitle("Check the Imported Songs")
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                if !review.proposals.isEmpty {
                    Section {
                        ForEach($review.proposals) { $proposal in
                            ReviewRow(song: proposal.after, artwork: proposal.artwork,
                                      was: proposal.before.artist == nil ? String(localized: "Unknown Artist") : nil,
                                      checked: $proposal.accepted)
                        }
                    } header: {
                        Text("Completed from Deezer")
                    } footer: {
                        Text("Uncheck what's wrong. The file itself isn't changed.")
                    }
                }
                if !review.duplicates.isEmpty {
                    Section {
                        ForEach($review.duplicates) { $duplicate in
                            ReviewRow(song: duplicate.song, artwork: nil, was: nil, checked: $duplicate.remove)
                        }
                    } header: {
                        Text("Already on Your Server")
                    } footer: {
                        Text("Checked songs are removed from this iPhone: the server's copy plays instead.")
                    }
                }
                if !review.unmatched.isEmpty {
                    Section("Not Found") {
                        ForEach(review.unmatched) { song in
                            HStack(spacing: 12) {
                                CoverArtImage(coverArt: song.coverArt, size: 44, cornerRadius: 6)
                                VStack(alignment: .leading, spacing: 2) {
                                    MarqueeText(text: song.title, font: .body)
                                    Text("Unknown Artist").font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                Button("Complete") { editing = song }
                                    .buttonStyle(.borderedProminent)
                                    .buttonBorderShape(.capsule)
                            }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                // Nothing to apply to songs not found: they're completed one by one.
                if !review.proposals.isEmpty || !review.duplicates.isEmpty {
                Button { review.apply() } label: {
                    Text("Apply").font(.headline).frame(maxWidth: .infinity).frame(height: 50)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                }
            }
            .scrollIndicators(.hidden)
            .auraSheet()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { review.close() } label: { Image(systemName: "xmark") }
                        .tint(.primary)
                }
            }
            .sheet(item: $editing) { song in
                SongInfoEditor(song: song) { saved in
                    review.unmatched.removeAll { $0.id == saved.id }
                    if review.isEmpty { review.close() }
                }
            }
        }
        // Hung from the app's root, the sheet missed the accent: it came up system blue.
        .tint(AppSettings.shared.activeTheme.accentColor)
        .presentationDetents(review.proposals.count + review.duplicates.count + review.unmatched.count > 3
                             ? [.large] : [.medium, .large])
    }
}

private struct ReviewRow: View {
    let song: Song
    let artwork: Data?
    /// What the song showed before, struck through.
    let was: String?
    @Binding var checked: Bool

    var body: some View {
        Button { checked.toggle() } label: {
            HStack(spacing: 12) {
                Group {
                    if let artwork, let image = UIImage(data: artwork) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        CoverArtImage(coverArt: song.coverArt, size: 44, cornerRadius: 6)
                    }
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                    MarqueeText(text: song.title, font: .body)
                    MarqueeText(text: song.infoLine, font: .subheadline, color: .secondary)
                    if let was {
                        Text(verbatim: was).font(.caption).strikethrough().foregroundStyle(.tertiary)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(checked ? Color.appAccent : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Editing one song

/// "Edit Info" from any imported song's menu.
@MainActor @Observable
final class SongInfoEdit {
    static let shared = SongInfoEdit()
    var song: Song?
}

struct SongInfoEditor: View {
    let song: Song
    var onSave: (Song) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [ImportMatch.Candidate] = []
    @State private var searching = false
    @State private var form: SongInfoForm.Values?
    @State private var loading: Int?

    var body: some View {
        NavigationStack {
            List {
                SheetTitle("Edit Info")
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Title and artist", text: $query)
                            .submitLabel(.search)
                            .onSubmit { Task { await search() } }
                    }
                } footer: {
                    Text("Pick the right song: everything gets filled in, then you can check it.")
                }
                Section {
                    if searching && results.isEmpty {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                    ForEach(results) { hit in
                        Button { Task { await pick(hit) } } label: { CandidateRow(hit: hit, seconds: song.duration, loading: loading == hit.id) }
                            .buttonStyle(.plain)
                    }
                    Button("Fill In Manually") { form = .init(song) }
                }
            }
            .scrollIndicators(.hidden)
            .tint(AppSettings.shared.activeTheme.accentColor)
            .auraSheet()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .tint(.primary)
                }
            }
            .navigationDestination(item: $form) { values in
                SongInfoForm(song: song, values: values) { saved in
                    onSave(saved)
                    dismiss()
                }
            }
            .task {
                query = [song.title, song.artist].compactMap { $0 }.joined(separator: " ")
                await search()
            }
        }
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        searching = true
        results = await ImportMatch.candidates(text, seconds: song.duration)
        searching = false
    }

    private func pick(_ hit: ImportMatch.Candidate) async {
        loading = hit.id
        let found = await ImportMatch.details(hit)
        loading = nil
        form = SongInfoForm.Values(title: found.title, artist: found.artist, album: found.album,
                                   year: found.year.map(String.init) ?? "", genre: song.genre ?? "",
                                   artwork: found.cover)
    }
}

private struct CandidateRow: View {
    let hit: ImportMatch.Candidate
    let seconds: Int?
    let loading: Bool

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: hit.album.cover_medium.flatMap(URL.init(string:))) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Color.secondary.opacity(0.2)
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                MarqueeText(text: hit.title, font: .body)
                MarqueeText(text: "\(hit.artist.name), \(hit.album.title)", font: .subheadline, color: .secondary)
            }
            Spacer(minLength: 8)
            if loading {
                ProgressView()
            } else if let duration = hit.duration {
                let same = seconds.map { abs($0 - duration) <= 2 } ?? false
                HStack(spacing: 4) {
                    if same { Image(systemName: "checkmark") }
                    Text(Duration.seconds(duration).formatted(.time(pattern: .minuteSecond)))
                }
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(same ? Color.appAccent : .secondary)
            }
        }
        .contentShape(Rectangle())
    }
}

struct SongInfoForm: View {
    struct Values: Hashable {
        var title: String
        var artist: String
        var album: String
        var year: String
        var genre: String
        var artwork: Data?

        init(title: String, artist: String, album: String, year: String, genre: String, artwork: Data?) {
            self.title = title
            self.artist = artist
            self.album = album
            self.year = year
            self.genre = genre
            self.artwork = artwork
        }

        init(_ song: Song) {
            self.init(title: song.title, artist: song.artist ?? "", album: song.album ?? "",
                      year: song.year.map(String.init) ?? "", genre: song.genre ?? "", artwork: nil)
        }
    }

    let song: Song
    @State var values: Values
    let onSave: (Song) -> Void
    @State private var photo: PhotosPickerItem?
    @State private var pickingFile = false
    @State private var pickingPhoto = false

    var body: some View {
        List {
            Section {
                HStack(spacing: 16) {
                    Group {
                        if let data = values.artwork, let image = UIImage(data: data) {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else {
                            CoverArtImage(coverArt: song.coverArt, size: 96, cornerRadius: 10)
                        }
                    }
                    .frame(width: 96, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    Menu("Change Cover") {
                        Button { pickingPhoto = true } label: { Label("Photos", systemImage: "photo") }
                        Button { pickingFile = true } label: { Label("Files", systemImage: "folder") }
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    Spacer(minLength: 0)
                }
            }
            .listRowBackground(Color.clear)
            Section {
                field("Title", $values.title)
                field("Artist", $values.artist)
                field("Album", $values.album)
                field("Year", $values.year).keyboardType(.numberPad)
                field("Genre", $values.genre)
            } footer: {
                Text("Saved in Aura. The file itself isn't changed.")
            }
            Section {
                Button("Use the File's Tags") {
                    Task {
                        guard let original = await DownloadManager.shared.fileTags(of: song.id) else { return }
                        values = Values(original.song)
                        values.artwork = original.artwork
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .auraSheet()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled(values.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .photosPicker(isPresented: $pickingPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in
            Task { values.artwork = try? await item?.loadTransferable(type: Data.self) }
        }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            values.artwork = try? Data(contentsOf: url)
        }
    }

    private func field(_ label: LocalizedStringKey, _ text: Binding<String>) -> some View {
        LabeledContent(label) {
            TextField(label, text: text).multilineTextAlignment(.trailing)
        }
    }

    private func save() {
        func clean(_ text: String) -> String? {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        let artist = clean(values.artist), album = clean(values.album)
        let uuid = String(song.id.dropFirst(Song.localPrefix.count))
        let coverArt = values.artwork != nil
            ? DownloadManager.coverKey(artist: artist, album: album, uuid: uuid)
            : song.coverArt
        let saved = song.with(title: clean(values.title) ?? song.title, artist: artist, album: album,
                              year: Int(values.year), genre: clean(values.genre), coverArt: coverArt)
        DownloadManager.shared.updateImported(saved, artwork: values.artwork)
        onSave(saved)
    }
}

// MARK: - Song copies

extension Song {
    /// "Artist, Album, 2021": an imported song's details in one line.
    var infoLine: String {
        [artist, album, year.map(String.init)].compactMap { $0 }.joined(separator: ", ")
    }

    /// The gaps filled from Deezer: the file's own tags win wherever they exist.
    func filled(with found: ImportMatch.Found) -> Song {
        let uuid = String(id.dropFirst(Song.localPrefix.count))
        let artist = self.artist ?? found.artist
        let album = self.album ?? found.album
        let cover = coverArt ?? (found.cover == nil ? nil : DownloadManager.coverKey(artist: artist, album: album, uuid: uuid))
        return with(title: self.artist == nil ? found.title : title, artist: artist, album: album,
                    year: year ?? found.year, genre: genre, coverArt: cover)
    }

    func with(title: String, artist: String?, album: String?, year: Int?, genre: String?, coverArt: String?) -> Song {
        Song(id: id, title: title, album: album, artist: artist, albumId: albumId, artistId: artistId, artists: artists,
             track: track, discNumber: discNumber, year: year, genre: genre, coverArt: coverArt,
             duration: duration, bitRate: bitRate, suffix: suffix, contentType: contentType, isDir: isDir,
             starred: starred, size: size, path: path, playCount: playCount, mediaType: mediaType,
             explicit: explicit, created: created)
    }
}
