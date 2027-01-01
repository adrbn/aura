import SwiftUI

// MARK: - Song Info Sheet

/// A part of a sheet, named as the 2.0 sheets do: bold, in the text's colour, not the
/// system's small grey capitals.
struct SheetSectionTitle: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text)
            .font(.title3.bold())
            // The colour itself: in a List's header, `.primary` is the header's own grey.
            .foregroundStyle(Color.primary)
            .textCase(nil)
    }
}


#if os(iOS)
struct SongInfoSheet: View {
    let song: Song
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                SheetTitle("File Info")
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
                Section {
                    infoRow("Title", song.title)
                    infoRow("Artist", song.artist?.displayCredit ?? String(localized: "Unknown"))
                    infoRow("Album", song.album ?? String(localized: "Unknown"))
                    if let track = song.track { infoRow("Track #", "\(track)") }
                    if let year = song.year { infoRow("Year", "\(year)") }
                    if !song.genreNames.isEmpty { infoRow("Genre", song.genreNames.joined(separator: ", ")) }
                    infoRow("Language", SongLanguages.shared.name(for: song) ?? String(localized: "Unknown"))
                    infoRow("Duration", song.durationFormatted)
                    if let bpm = song.bpm, bpm > 0 { infoRow("BPM", "\(bpm)") }
                    if let pc = song.playCount { infoRow("Play Count", "\(pc)") }
                } header: {
                    SheetSectionTitle("Track Info")
                }
                SongRatingSection(song: song)
                SongFileSections(song: song)
            }
            .task { SongLanguages.shared.detect([song]) }
            .scrollIndicators(.hidden)
            .auraSheet()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .tint(.primary)
                        .accessibilityLabel(Text("Done"))
                }
            }
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(LocalizedStringKey(label))
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}
#endif

/// How the song is playing and the file behind it — shared by File Info and the Now
/// Playing sheet, which shows it under the credits.
struct SongFileSections: View {
    let song: Song

    /// The rows, grouped, for this sheet's List and for the card layout of Song Info.
    static func groups(for song: Song) -> [(title: LocalizedStringKey, rows: [(label: String, value: String)])] {
        let settings = AppSettings.shared
        let suffix = song.suffix?.lowercased() ?? ""
        let format: String
        if suffix == "ogg" || suffix == "opus" || suffix == "wma" {
            format = String(localized: "MP3 (Auto-transcoded from \(suffix.uppercased()))")
                .replacingOccurrences(of: "MP3", with: TranscodeFormat.current.label)
        } else if let br = settings.effectiveStreamingQuality.bitRate, suffix == "flac" || suffix == "alac" {
            // The catalogue's sentences name MP3; the server converts to the chosen format.
            format = String(localized: "MP3 \(br) kbps (Transcoded from \(suffix.uppercased()))")
                .replacingOccurrences(of: "MP3", with: TranscodeFormat.current.label)
        } else {
            format = String(localized: "\(suffix.uppercased()) (Original)")
        }
        var file: [(String, String)] = []
        if let bitRate = song.bitRate { file.append(("Bitrate", "\(bitRate) kbps")) }
        if let s = song.suffix { file.append(("Format", s.uppercased())) }
        if let contentType = song.contentType { file.append(("Content Type", contentType)) }
        file.append(("File Size", song.fileSizeFormatted))
        if let path = song.path { file.append(("Path", path)) }
        var ids: [(String, String)] = [("Song ID", song.id)]
        if let albumId = song.albumId { ids.append(("Album ID", albumId)) }
        if let artistId = song.artistId { ids.append(("Artist ID", artistId)) }
        return [("Currently Playing As", [("Format", format)]), ("Original File", file), ("IDs", ids)]
    }

    var body: some View {
        ForEach(Array(Self.groups(for: song).enumerated()), id: \.offset) { _, group in
            Section {
                ForEach(Array(group.rows.enumerated()), id: \.offset) { _, row in infoRow(row.label, row.value) }
            } header: {
                SheetSectionTitle(group.title)
            }
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(LocalizedStringKey(label))
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}

// MARK: - Rating

/// Stars for one or several songs, in any song's context menu.
struct SongRatingMenu: View {
    let songs: [Song]

    var body: some View {
        let ratings = SongRatings.shared
        let current = songs.count == 1 ? ratings.rating(for: songs[0]) : -1
        #if os(iOS)
        // Stars in a row inside the menu: a submenu closed itself whenever the menu redrew.
        // Tapping the current rating clears it.
        ControlGroup {
            ForEach(1...5, id: \.self) { stars in
                Button {
                    songs.forEach { ratings.set(stars == current ? 0 : stars, for: $0) }
                } label: {
                    // Small, so the first and last stars keep inside the other rows' icon margins.
                    Image(systemName: stars <= current ? "star.fill" : "star")
                        .imageScale(.small)
                        .accessibilityLabel(String(repeating: "★", count: stars))
                }
            }
        }
        .controlGroupStyle(.palette)
        .disabled(songs.isEmpty)
        #else
        Menu {
            ForEach(0...5, id: \.self) { stars in
                Button {
                    songs.forEach { ratings.set(stars, for: $0) }
                } label: {
                    let label = stars == 0 ? String(localized: "No Rating") : String(repeating: "★", count: stars)
                    if stars == current { Label(label, systemImage: "checkmark") } else { Text(label) }
                }
            }
        } label: {
            Label("Rating", systemImage: "star")
        }
        .disabled(songs.isEmpty)
        #endif
    }
}


/// Five stars to rate a song on the server. Tapping the current rating clears it.
struct SongRatingSection: View {
    let song: Song
    @Environment(\.appAccentColor) private var accentColor

    var body: some View {
        if !song.isPreview {
            let ratings = SongRatings.shared
            let rating = ratings.rating(for: song)
            Section {
                HStack(spacing: 16) {
                    ForEach(1...5, id: \.self) { star in
                        Button {
                            ratings.set(rating == star ? 0 : star, for: song)
                        } label: {
                            Image(systemName: star <= rating ? "star.fill" : "star")
                                .font(.title3)
                                .foregroundStyle(accentColor)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .sensoryFeedback(.selection, trigger: rating)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Rating")
                .accessibilityValue("\(rating) of 5")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: ratings.set(min(rating + 1, 5), for: song)
                    case .decrement: ratings.set(max(rating - 1, 0), for: song)
                    @unknown default: break
                    }
                }
            } header: {
                SheetSectionTitle("Rating")
            }
        }
    }
}


// MARK: - Go to Artist

/// "Go to Artist" in a context menu: one item, or a submenu naming each artist when the
/// server credits several (OpenSubsonic `artists`). Without those credits the single id,
/// as before.
struct GoToArtistItems: View {
    let credits: [ArtistRef]?
    let artistId: String?
    var systemImage = "person"

    var body: some View {
        let linked = ArtistRef.openable(credits)
        if linked.count > 1 {
            Menu {
                ForEach(linked) { artist in
                    Button(artist.name) { AudioPlayer.shared.pendingArtistId = artist.id }
                }
            } label: {
                Label("Go to Artist", systemImage: systemImage)
            }
        } else if let artistId {
            Button { AudioPlayer.shared.pendingArtistId = artistId } label: {
                Label("Go to Artist", systemImage: systemImage)
            }
        }
    }
}
