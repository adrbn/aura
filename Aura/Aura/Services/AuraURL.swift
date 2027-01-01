import Foundation

// MARK: - aura:// links

/// Links other apps, Shortcuts' Open URL and automations can use:
/// aura://playlist/<id>, aura://album/<id> (add ?shuffle=1 to shuffle),
/// aura://compare/<aura>, aura://search, aura://favorites, aura://resume (iPhone), aura://play, aura://pause, aura://toggle, aura://next, aura://previous.
#if os(iOS)
/// A song shared to Aura from another app (Shazam, Safari, Messages): looked for on
/// Soulseek in the sideloaded build, in the library in the App Store one.
@MainActor @Observable
final class SharedFind {
    static let shared = SharedFind()
    struct Query: Identifiable { let id = UUID(); let text: String }
    var query: Query?
    /// The search page is wanted, its field ready to type in.
    var fieldAsked = false

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: "group." + (Bundle.main.bundleIdentifier ?? ""))
    }

    func take(_ text: String) {
        Self.defaults?.removeObject(forKey: "pendingFind")
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        #if APPSTORE_BUILD
        query = Query(text: text)
        #else
        // Fetched in the background like a radar song: the card follows it, the user
        // stays where they were.
        Task { await fetch(text) }
        #endif
    }

    #if !APPSTORE_BUILD
    private func fetch(_ text: String) async {
        guard ReleaseFetcher.shared.isAvailable else {
            ToastManager.shared.show(String(localized: "Turn on Developer Options in Settings first"), icon: "exclamationmark.triangle")
            return
        }
        // The same song is on its album and on compilations ("NRJ Hits 11"): the most-played
        // copy is the artist's own release, the one Soulseek shares under their name.
        let songs = await RadarCatalog.search(text)?.songs ?? []
        guard let first = songs.first,
              let hit = songs.filter({ $0.artist.id == first.artist.id && RadarRules.sameTitle($0.title, first.title) })
                  .max(by: { ($0.rank ?? 0) < ($1.rank ?? 0) }),
              let release = await RadarCatalog.release(ofTrack: String(hit.id)) else {
            ToastManager.shared.show(String(localized: "Song not found: \(text)"), icon: "magnifyingglass")
            return
        }
        RadarService.shared.remember([release])
        ReleaseFetcher.shared.get(release, track: SoulseekPick.Track(hit.track), liking: hit.title)
        ToastManager.shared.show(String(localized: "On its way: \(hit.title)"), icon: "arrow.down.circle.fill")
    }
    #endif

    /// What the extension left when it couldn't open the app itself.
    func takePending() {
        guard let text = Self.defaults?.string(forKey: "pendingFind") else { return }
        take(text)
    }

}
#endif

enum AuraURL {
    @MainActor static func open(_ url: URL) {
        #if os(iOS)
        // A song sent from Files, Mail or Safari ("Open in Aura"): imported like one picked
        // in the app, then the copy iOS left in the inbox goes.
        if url.isFileURL {
            Task {
                let (imported, _) = await DownloadManager.shared.importFiles([url])
                if url.path.contains("/Inbox/") { try? FileManager.default.removeItem(at: url) }
                ToastManager.shared.show(String(localized: "Imported: \(imported)"),
                                         icon: imported > 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            }
            return
        }
        #endif
        guard url.scheme == "aura" else { return }
        let player = AudioPlayer.shared
        let id = url.pathComponents.dropFirst().first
        let shuffle = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.contains { $0.name == "shuffle" && $0.value != "0" } == true
        switch url.host {
        case "play": if !player.isPlaying { player.togglePlayPause() }
        case "pause": if player.isPlaying { player.togglePlayPause() }
        case "toggle": player.togglePlayPause()
        case "next": player.next()
        case "previous": player.previous()
        case "playlist", "album":
            guard let id, let server = ServerManager.shared.currentServer else { return }
            let isPlaylist = url.host == "playlist"
            Task {
                let found: (name: String, songs: [Song])?
                if isPlaylist {
                    found = (try? await SubsonicClient.shared.getPlaylist(server: server, id: id))
                        .map { ($0.name, $0.entry ?? []) }
                } else {
                    found = (try? await SubsonicClient.shared.getAlbum(server: server, id: id))
                        .map { ($0.name, $0.song ?? []) }
                }
                guard let found, let first = found.songs.first else {
                    AppLogger.shared.log("🔗 \(url.absoluteString): nothing to play")
                    return
                }
                let source: PlaybackSource = isPlaylist ? .playlist(id: id, name: found.name)
                                                        : .album(id: id, name: found.name)
                if shuffle {
                    player.playShuffled(found.songs, source: source)
                } else {
                    player.playSong(first, fromQueue: found.songs, startIndex: 0, source: source)
                }
            }
        #if os(iOS)
        // The downloads on the Lock Screen and in the Dynamic Island.
        case "downloads": DownloadManager.shared.listAsked = true
        // The other lines of the icon's menu (IconMenu).
        case "search":
            player.isShowingNowPlaying = false
            SharedFind.shared.fieldAsked = true
        case "resume": Task { await player.playSomething() }
        // The App Store's event. Home alone when there isn't a year to tell yet.
        case "wrapped":
            player.isShowingNowPlaying = false
            player.pendingWrappedPeriod = WrappedAvailability.offeredPeriods().first { if case .year = $0 { true } else { false } }
        case "favorites":
            guard let server = ServerManager.shared.currentServer else { return }
            Task {
                var songs = player.isEffectivelyOffline ? []
                    : (try? await SubsonicClient.shared.getStarred2(server: server))?.song ?? []
                if songs.isEmpty { songs = player.songsHere.filter(\.isStarred) }
                guard !songs.isEmpty else {
                    ToastManager.shared.show(String(localized: "No Favorite Songs Here"), icon: "heart")
                    return
                }
                player.playShuffled(songs, source: .favorites)
            }
        case "find":
            // aura://find?q=… from the share extension: a song shared from Shazam, Safari…
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "q" }?.value ?? ""
            SharedFind.shared.take(query)
        case "compare":
            // aura://compare/<aura> from aura.adrbn.dev/aura/: a friend's aura against mine.
            guard WrappedAvailability.released, let id, let friend = AuraPrint.decode(id) else { return }
            AuraCompare.shared.friend = friend
        #endif
        default:
            AppLogger.shared.log("🔗 Unknown link: \(url.absoluteString)")
        }
    }
}
