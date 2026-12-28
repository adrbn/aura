import SwiftUI

/// The Mac app's entry point.
///
/// Deliberately its own target rather than Catalyst: everything below the interface —
/// `SubsonicClient`, `AudioPlayer`, `ImageLoader`, `MixGenerator`, `EqualizerManager` — is
/// the same code the iPhone app runs, while the interface itself is written for a window
/// with a sidebar, a table and a keyboard, which an iPad layout stretched to 1400pt is not.
@main
struct AuraMacApp: App {
    @State private var serverManager = ServerManager.shared
    @State private var player = AudioPlayer.shared
    /// The song whose lyrics are being put in time, from Playback > Sync Lyrics….
    @State private var syncing: Song?
    @State private var songActions = MacSongActions.shared
    @State private var sharePlay = SharePlay.shared

    var body: some Scene {
        // One window: a WindowGroup opened a second one on relaunch, and macOS showed
        // the two as tabs.
        Window("Aura", id: "main") {
            MacRootView()
                .environment(serverManager)
                .environment(player)
                .frame(minWidth: 900, minHeight: 560)
                // The phone's sync screen, as a sheet over the window.
                .sheet(item: $syncing) { song in
                    LyricsSyncView(song: song, lines: player.lyrics)
                        .environment(player)
                        .frame(minWidth: 460, idealWidth: 520, minHeight: 560, idealHeight: 760)
                }
                // A song menu's Share: the phone's sheet, its links and the system share.
                .sheet(item: $songActions.shareSong) { song in
                    SongShareSheet(song: song).environment(player)
                }
                // Listen Together, as the phone takes it: every session for the app's life.
                .task { await sharePlay.observeSessions() }
                .alert(sharePlay.notice ?? "", isPresented: Binding(
                    get: { sharePlay.notice != nil },
                    set: { if !$0 { sharePlay.notice = nil } })) {}
                // aura:// links, as on the phone: Shortcuts on this Mac can play and pause.
                .onOpenURL { AuraURL.open($0) }
                .task {
                    PinSync.shared.start()
                    SettingsSync.shared.start()
                    // As the phone opens: the server tried, the queue the phone left picked
                    // up, and the library indexed for search.
                    await serverManager.testConnection()
                    player.resumeQueueFromServer()
                    LibraryIndex.shared.refreshIfNeeded()
                    RemoteLink.shared.start()
                    // As Home does on the phone: the radar was only asked when its page opened,
                    // so a Mac left a month showed the old one while the new one was fetched.
                    await RadarService.shared.refreshIfNeeded()
                }
                // Leaving the Mac hands the queue to the server, for the phone to pick up.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                    player.saveQueueOnServer()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    player.resumeQueueFromServer()
                    // As the phone does on coming back: kept playlists' new songs brought down.
                    Task { await DownloadManager.shared.syncKeptPlaylists() }
                }
        }
        .defaultSize(width: 1180, height: 760)
        // NOT .hiddenTitleBar. That removes the title bar, and close / minimise / zoom live
        // inside it — they disappear with it and cannot be asked back. MacWindowChrome
        // instead makes an ordinary title bar transparent and lets the content run under it,
        // which looks identical and keeps the buttons.
        .commands { MacCommands(player: player, syncing: $syncing) }

        #if !APPSTORE_BUILD
        // The phone's Soulseek screen, search and slskd's transfers, in a window of its own.
        Window("Soulseek", id: "soulseek") {
            ExternalServiceView()
                .frame(minWidth: 560, minHeight: 480)
        }
        .defaultSize(width: 680, height: 720)
        #endif

        // What's playing, from the menu bar, with the window closed or behind others.
        MenuBarExtra {
            MacMenuBarPlayer()
        } label: {
            Image(nsImage: Self.menuBarMark)
        }
        .menuBarExtraStyle(.window)
    }

    /// The app icon's play mark, as a template so the menu bar tints it like its neighbours.
    private static let menuBarMark: NSImage = {
        let renderer = ImageRenderer(content: PlayMark().fill(.black).frame(width: 12, height: 14))
        renderer.scale = 2
        let image = renderer.nsImage ?? NSImage()
        image.isTemplate = true
        image.accessibilityDescription = "Aura"
        return image
    }()
}
