import SwiftUI

struct AlbumCardView: View {
    let album: Album
    var size: CGFloat = 160

    var body: some View {
        NavigationLink(value: album) {
            VStack(alignment: .leading, spacing: 4) {
                CoverArtImage(coverArt: album.coverArt, size: size, cornerRadius: 12,
                              placeholderName: album.name, placeholderKind: .album)
                Text(album.name).font(.caption.weight(.medium)).lineLimit(1).foregroundStyle(.primary)
                Text(album.artist ?? String(localized: "Unknown Artist")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: size)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(album.name), \(album.artist ?? String(localized: "Unknown Artist"))")
        .accessibilityHint("Double tap to view album")
        .contextMenu { AlbumMenu(album: album) }
        .scrollEnter()
    }
}

struct SongCardView: View {
    let song: Song
    var size: CGFloat = 160

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CoverArtImage(coverArt: song.coverArt ?? song.albumId, size: size, cornerRadius: 12,
                          fallbackCoverArt: song.albumId, placeholderName: song.title, placeholderKind: .song)
            Text(song.title).font(.caption.weight(.medium)).lineLimit(1)
            Text(song.artist ?? String(localized: "Unknown Artist")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: size)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(song.title), \(song.artist ?? String(localized: "Unknown Artist"))")
        .scrollEnter()
    }
}

struct ArtistCardView: View {
    let artist: Artist
    var size: CGFloat = 140

    var body: some View {
        NavigationLink(value: artist) {
            VStack(spacing: 8) {
                CoverArtImage(coverArt: artist.coverArt, size: size, cornerRadius: size / 2,
                              placeholderName: artist.name, placeholderKind: .artist)
                Text(artist.name).font(.caption.weight(.medium)).lineLimit(1).foregroundStyle(.primary)
            }
            .frame(width: size)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(artist.name)
        .accessibilityHint("Double tap to view artist")
        .contextMenu { ArtistMenu(artist: artist) }
        .scrollEnter()
    }
}

/// An album's long-press menu, the same on a card and in search.
struct AlbumMenu: View {
    let album: Album
    @Environment(AudioPlayer.self) private var player

    /// Fetches the album's songs and runs the action with them on the main actor.
    private func withSongs(_ perform: @escaping @MainActor ([Song]) -> Void) {
        Task { @MainActor in
            guard let server = ServerManager.shared.currentServer,
                  let songs = (try? await SubsonicClient.shared.getAlbum(server: server, id: album.id))?.song,
                  !songs.isEmpty else { return }
            perform(songs)
        }
    }

    var body: some View {
        Button {
            withSongs { player.playSong($0[0], fromQueue: $0, source: .album(id: album.id, name: album.name)) }
        } label: { Label("Play", systemImage: "play.fill") }
        Button {
            withSongs { player.playShuffled($0, source: .album(id: album.id, name: album.name)) }
        } label: { Label("Shuffle", systemImage: "shuffle") }
        Button {
            withSongs { player.addToQueue($0) }
        } label: { Label("Add to Queue", systemImage: "text.append") }
        Divider()
        Button {
            guard let server = ServerManager.shared.currentServer else { return }
            Task {
                if album.isStarred {
                    try? await SubsonicClient.shared.unstar(server: server, id: album.id, type: .album)
                } else {
                    try? await SubsonicClient.shared.star(server: server, id: album.id, type: .album)
                }
            }
        } label: {
            Label(album.isStarred ? "Unfavorite" : "Favorite",
                  systemImage: album.isStarred ? "heart.slash" : "heart")
        }
        Button {
            withSongs { songs in Task { await DownloadManager.shared.downloadAlbum(songs) } }
        } label: { Label("Download Album", systemImage: "arrow.down.circle") }
    }
}

/// An artist's long-press menu, the same on a card and in search.
struct ArtistMenu: View {
    let artist: Artist

    var body: some View {
        Button {
            Task {
                guard let server = ServerManager.shared.currentServer else { return }
                let topSongs = (try? await SubsonicClient.shared.getTopSongs(server: server, artistName: artist.name, count: 20)) ?? []
                if !topSongs.isEmpty {
                    await MainActor.run {
                        AudioPlayer.shared.startArtistInstantMix(artistId: artist.id, artistName: artist.name, topSongs: topSongs)
                    }
                }
            }
        } label: { Label("Instant Mix", systemImage: "wand.and.stars") }
        Divider()
        Button {
            guard let server = ServerManager.shared.currentServer else { return }
            Task {
                if artist.isStarred {
                    try? await SubsonicClient.shared.unstar(server: server, id: artist.id, type: .artist)
                } else {
                    try? await SubsonicClient.shared.star(server: server, id: artist.id, type: .artist)
                }
            }
        } label: {
            Label(artist.isStarred ? "Unfavorite" : "Favorite",
                  systemImage: artist.isStarred ? "heart.slash" : "heart")
        }
    }
}

/// A playlist's long-press menu in search: what plays it, and its pin.
struct PlaylistMenu: View {
    let playlist: Playlist
    @Environment(AudioPlayer.self) private var player
    @State private var appSettings = AppSettings.shared

    private func withSongs(_ perform: @escaping @MainActor ([Song]) -> Void) {
        Task { @MainActor in
            guard let server = ServerManager.shared.currentServer,
                  let songs = (try? await SubsonicClient.shared.getPlaylist(server: server, id: playlist.id))?.entry,
                  !songs.isEmpty else { return }
            perform(songs)
        }
    }

    var body: some View {
        Button {
            withSongs { player.playSong($0[0], fromQueue: $0, source: .playlist(id: playlist.id, name: playlist.name)) }
        } label: { Label("Play", systemImage: "play.fill") }
        Button {
            withSongs { player.playShuffled($0, source: .playlist(id: playlist.id, name: playlist.name)) }
        } label: { Label("Shuffle", systemImage: "shuffle") }
        Button {
            withSongs { player.addToQueue($0.shuffled()) }
        } label: { Label("Add to Queue", systemImage: "text.append") }
        Divider()
        Button {
            appSettings.togglePin(playlistId: playlist.id)
        } label: {
            Label(appSettings.isPinned(playlist.id) ? "Unpin" : "Pin",
                  systemImage: appSettings.isPinned(playlist.id) ? "pin.slash" : "pin")
        }
    }
}
