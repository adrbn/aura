import SwiftUI

/// The generated mixes — genre, daypart, mood, retrospective — built by the same
/// `MixGenerator` the phone uses, from the same listening history.
struct MacMixesView: View {
    @State private var generator = MixGenerator.shared
    @State private var serverManager = ServerManager.shared

    var body: some View {
        Group {
            if generator.mixes.isEmpty {
                if generator.isGenerating {
                    MacLoadingState()
                } else {
                    ContentUnavailableView(
                        "No mixes yet",
                        systemImage: "sparkles",
                        description: Text("Mixes are built from what you listen to. Play a few things first.")
                    )
                }
            } else {
                grid
            }
        }
        .navigationTitle("Made For You")
        .toolbar {
            Button { Task { await generator.generate() } } label: {
                Label("Regenerate", systemImage: "arrow.clockwise")
            }
            .disabled(generator.isGenerating)
        }
        .task {
            guard serverManager.currentServer != nil else { return }
            await generator.generateIfNeeded()
        }
    }

    private var grid: some View {
        ScrollView {
            Text("Made For You")
                .auraDisplay(52)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.top, 26)
            // Big covers on a big screen: at 168 pt ten mixes sat in one thin strip.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 340), spacing: 24)],
                      spacing: 28) {
                ForEach(shelf) { mix in
                    NavigationLink(value: mix) { tile(mix) }.buttonStyle(MacPressStyle())
                        .contextMenu { MacMixMenuItems(mix: mix) }
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
        }
    }

    /// The phone's list: Discover Daily leads once it has something (the radar has its own
    /// place in the sidebar), no two covers on the same artist's face.
    private var shelf: [Mix] {
        var mixes: [Mix] = []
        if let daily = DiscoverDailyService.shared.current, !daily.songs.isEmpty { mixes.append(daily.mix) }
        mixes += generator.mixes.filter { $0.id != "discover_daily" }
        return CoverArtists.distinctLeads(mixes)
    }

    private func tile(_ mix: Mix) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            GeometryReader { geo in
                // The phone's editorial cover: the most-played artist's photo under the mix's type.
                EditorialMixCover(mix: mix, size: geo.size.width, cornerRadius: 10)
            }
            .aspectRatio(1, contentMode: .fit)
            .macHoverLift()
            VStack(alignment: .leading, spacing: 1) {
                MarqueeText(text: mix.title, font: .system(size: 13, weight: .medium), alignment: .leading)
                MarqueeText(text: mix.subtitle, font: .system(size: 12), color: .secondary, alignment: .leading)
            }
        }
    }
}

struct MacMixDetailView: View {
    let mix: Mix
    @State private var player = AudioPlayer.shared
    @State private var isSaving = false
    @State private var isSaved = false
    /// The playlist it was saved as, which its button opens.
    @State private var savedPlaylist: Playlist?
    @Environment(\.appAccentColor) private var accentColor

    var body: some View {
        VStack(spacing: 0) {
            MacDetailHeader(
                coverArt: mix.coverArt,
                title: mix.title,
                subtitle: String(localized: "\(mix.subtitle), \(mix.songs.count) songs"),
                placeholderName: mix.title,
                mix: mix
            ) {
                MacCircleButton(systemImage: "shuffle", help: "Shuffle") { play(shuffled: true) }
                MacPlayPill { play(shuffled: false) }
                // Offered again once the mix is regenerated with other songs. Not radar/Discover Daily:
                // previews aren't server songs.
                if !mix.songs.isEmpty && mix.kind != .radar && mix.kind != .discoverDaily {
                    SaveAsPlaylistButton(isSaving: isSaving, isSaved: isSaved, accent: accentColor) {
                        if isSaved { AudioPlayer.shared.pendingPlaylistId = savedPlaylist?.id } else { Task { await save() } }
                    }
                    .disabled(isSaved && savedPlaylist == nil)
                    .minimumScaleFactor(0.8)
                    .frame(width: 180)
                }
            }
            Divider()
            MacSongTable(songs: mix.songs, source: .mix(id: mix.id, name: mix.title))
        }
        .navigationTitle(mix.title)
        .task(id: mix.songs.map(\.id)) {
            isSaved = MixGenerator.shared.isSavedAsPlaylist(mix)
            guard isSaved, let server = ServerManager.shared.currentServer else { return savedPlaylist = nil }
            do {
                savedPlaylist = try await MixGenerator.shared.savedPlaylist(of: mix, server: server)
                isSaved = savedPlaylist != nil
            } catch { AppLogger.shared.log("⚠️ Saved mix not looked up: \(error.localizedDescription)") }
        }
    }

    /// Saved under the mix's name and the day, over a playlist of that name if there is one,
    /// with the mix's own cover, as on the phone.
    private func save() async {
        guard !isSaving, let server = ServerManager.shared.currentServer else { return }
        isSaving = true
        defer { isSaving = false }
        let name = "\(mix.title) · \(Date().formatted(.dateTime.month(.abbreviated).day()))"
        do {
            let existing = try await SubsonicClient.shared.getPlaylists(server: server)
            let known = existing.first(where: { $0.name == name })
            let created = try await SubsonicClient.shared.createPlaylist(
                server: server, name: name, songIds: mix.songs.map { $0.id }, playlistId: known?.id
            )
            let saved = known ?? created
            MixGenerator.shared.markSavedAsPlaylist(mix, playlistId: saved.id)
            savedPlaylist = saved
            isSaved = true
            ToastManager.shared.show(String(localized: "Saved “\(mix.title)” to your playlists"))
            if let cover = await EditorialMixCover.jpeg(of: mix) {
                await PlaylistCovers.upload(cover, playlistId: saved.id, server: server)
            }
        } catch {
            AppLogger.shared.log("❌ Failed to save mix: \(error.localizedDescription)")
            ToastManager.shared.show(String(localized: "Couldn’t save mix"), icon: "exclamationmark.triangle.fill")
        }
    }

    private func play(shuffled: Bool) {
        guard !mix.songs.isEmpty else { return }
        let source = PlaybackSource.mix(id: mix.id, name: mix.title)
        shuffled ? player.playShuffled(mix.songs, source: source)
                 : player.playSong(mix.songs[0], fromQueue: mix.songs, startIndex: 0, source: source)
    }
}
