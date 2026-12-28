import SwiftUI
#if os(iOS)
import UIKit
#endif

// MARK: - Song Share Sheet

/// The link the listener's own server makes for a song, an album or a playlist.
@MainActor enum ServerLink {
    static let refused = String(localized: "Couldn't create a link. Check that sharing is on in your server's settings.")

    static func make(_ id: String) async -> URL? {
        guard let server = ServerManager.shared.currentServer else { return nil }
        do {
            return try await SubsonicClient.shared.createShare(server: server, id: id)
        } catch {
            AppLogger.shared.log("❌ createShare \(id): \(error.localizedDescription)")
            return nil
        }
    }

    /// From a menu: the share sheet on the phone, the clipboard on the Mac.
    static func share(_ id: String) {
        Task {
            guard let url = await make(id) else {
                ToastManager.shared.show(refused, icon: "link")
                return
            }
            #if os(iOS)
            StoryShare.present([url])
            #else
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
            ToastManager.shared.show(String(localized: "Link copied"), icon: "link")
            #endif
        }
    }
}

struct SongShareSheet: View {
    let song: Song
    @Environment(AudioPlayer.self) private var player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccentColor) private var accentColor
    @Environment(\.openURL) private var openURL
    @State private var songLinks: SongLinkService.SongLinks?
    @State private var isLoading = true
    @State private var copiedPlatform: String?
    #if os(iOS)
    @State private var askingServer = false
    @State private var serverRefused = false
    #endif
    @State private var shareURL: URL?
    @State private var isRefreshing = false

    var body: some View {
        #if os(iOS)
        phoneSheet
            .sheet(item: $shareURL) { url in
                ShareSheet(activityItems: [url])
            }
            // The card's own height and no more: 282 left a band below Share Link and the
            // sheet rose over the title on Now Playing.
            .presentationDetents([.height(238)])  // 230 left the player's timeline peeking above it, 250 rose too far
            .presentationDragIndicator(.visible)
            // Pinned: left to the system, the card's corners shrank to a sharper radius
            // whenever the share sheet opened over it.
            .presentationCornerRadius(38)
            .presentationBackground(sheetColor)
            .environment(\.colorScheme, .dark)
        #else
        // The Mac's sheet: the same rows, with the title above and Done below.
        VStack(spacing: 0) {
            Text("Share").font(.headline).padding(.top, 16)
            links
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 440)
        #endif
    }

    #if os(iOS)
    // MARK: Phone (2.0)

    /// The cover's colour, as the album pages take it.
    private var sheetColor: Color {
        let art = song.coverArt ?? song.albumId
        guard let art, let image = ArtworkCache.shared.cachedImageAnySize(forCoverArt: art),
              let cg = image.cgImage else { return Color(white: 0.12) }
        return Color(uiColor: PageTint.underWhite(PageTint.pageColor(in: cg)))
    }

    private struct Platform: Identifiable {
        let id: String
        let name: String
        let icon: String
        let color: Color
        let link: SongLinkService.PlatformLink?
    }

    private var platforms: [Platform] {
        let l = songLinks
        return [
            Platform(id: "spotify", name: "Spotify", icon: "play.circle.fill",
                     color: Color(red: 0.114, green: 0.725, blue: 0.329), link: l?.spotify),
            Platform(id: "appleMusic", name: "Apple Music", icon: "music.note", color: .pink, link: l?.appleMusic),
            Platform(id: "youtubeMusic", name: "YouTube", icon: "play.rectangle.fill", color: .red, link: l?.youtubeMusic),
            Platform(id: "deezer", name: "Deezer", icon: "waveform", color: .purple, link: l?.deezer),
            Platform(id: "yandex", name: "Yandex", icon: "y.circle.fill", color: .orange, link: l?.yandex),
        ]
    }

    private var universal: URL? {
        if let page = songLinks?.pageUrl { return URL(string: page) }
        return platforms.compactMap { $0.link }.first { !$0.isSearch }.flatMap { URL(string: $0.url) }
    }

    private var phoneSheet: some View {
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                CoverArtImage(coverArt: song.coverArt, size: 56, cornerRadius: 6, fallbackCoverArt: song.albumId,
                              placeholderName: song.title, placeholderKind: .album)
                VStack(alignment: .leading, spacing: 2) {
                    MarqueeText(text: song.displayTitle, font: .headline, alignment: .leading)
                    MarqueeText(text: song.displayArtist?.displayCredit ?? "", font: .subheadline, color: .white.opacity(0.7), alignment: .leading)
                }
                Spacer(minLength: 0)
            }
            HStack(alignment: .top, spacing: 0) {
                ForEach(platforms) { platformButton($0) }
                if !Song.isLocalId(song.id) { serverButton }
            }
            .alert(ServerLink.refused, isPresented: $serverRefused) {}
            Button {
                shareURL = universal
            } label: {
                Text("Share Universal Link")
                    .font(.headline)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(.white, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(universal == nil)
            .opacity(universal == nil ? 0.4 : 1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 26)
        .frame(maxHeight: .infinity, alignment: .top)
        .task {
            songLinks = await SongLinkService.shared.fetchLinks(title: song.title, artist: song.artist ?? "")
            isLoading = false
        }
    }

    /// A tap copies the link (the song itself, or a search on that service when it has no
    /// exact match): sharing is for sending, not for opening another app. Held, it opens.
    private func platformButton(_ p: Platform) -> some View {
        Button {
            if let link = p.link { copy(link.url, of: p.id) }
        } label: {
            roundLabel(p.name, icon: p.icon, color: p.color, copied: copiedPlatform == p.id, waiting: isLoading)
        }
        .buttonStyle(.plain)
        .disabled(p.link == nil)
        .opacity(isLoading || p.link != nil ? 1 : 0.35)
        .contextMenu {
            if let link = p.link {
                Button { open(link) } label: { Label("Open", systemImage: "arrow.up.forward.app") }
            }
        }
        .accessibilityLabel(p.name)
    }

    /// The song on the listener's own server, for someone who has it on no streaming service.
    /// Made when tapped: each link is a page the server keeps.
    private var serverButton: some View {
        Button {
            askingServer = true
            Task {
                if let url = await ServerLink.make(song.id) { copy(url.absoluteString, of: "server") } else { serverRefused = true }
                askingServer = false
            }
        } label: {
            roundLabel(String(localized: "Server"), icon: "server.rack", color: .white,
                       copied: copiedPlatform == "server", waiting: askingServer)
        }
        .buttonStyle(.plain)
        .disabled(askingServer)
    }

    private func roundLabel(_ name: String, icon: String, color: Color, copied: Bool, waiting: Bool) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().fill(.white.opacity(0.16))
                Image(systemName: copied ? "checkmark" : icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(copied ? .white : color)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 54, height: 54)
            .opacity(waiting ? 0.5 : 1)
            Text(copied ? String(localized: "Link copied") : name)
                .font(.caption2.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
    #endif

    private var links: some View {
        VStack(spacing: 8) {
            if isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Finding links...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 240)
            } else if let links = songLinks {
                VStack(spacing: 10) {
                    sharePlatformRow(
                        name: "Spotify",
                        icon: "play.circle.fill",
                        iconColor: Color(red: 0.114, green: 0.725, blue: 0.329),
                        link: links.spotify,
                        platform: "spotify"
                    )
                    sharePlatformRow(
                        name: "Apple Music",
                        icon: "music.note",
                        iconColor: .pink,
                        link: links.appleMusic,
                        platform: "appleMusic"
                    )
                    sharePlatformRow(
                        name: "YouTube Music",
                        icon: "play.rectangle.fill",
                        iconColor: .red,
                        link: links.youtubeMusic,
                        platform: "youtubeMusic"
                    )
                    sharePlatformRow(
                        name: "Deezer",
                        icon: "waveform",
                        iconColor: .purple,
                        link: links.deezer,
                        platform: "deezer"
                    )
                    sharePlatformRow(
                        name: "Yandex Music",
                        icon: "y.circle.fill",
                        iconColor: .red,
                        link: links.yandex,
                        platform: "yandex"
                    )

                    Divider().padding(.horizontal, 4)

                    sharePlatformRow(
                        name: String(localized: "Universal Link"),
                        icon: "link.circle.fill",
                        iconColor: .blue,
                        link: links.pageUrl.map { SongLinkService.PlatformLink(url: $0, isSearch: false) },
                        platform: "universal"
                    )
                }
                .padding(.horizontal)
                .padding(.top, 16)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title)
                        .foregroundStyle(.secondary)
                    Text("Song not found on streaming platforms")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 240)
            }
        }
        .task {
            let artist = song.artist ?? ""
            songLinks = await SongLinkService.shared.fetchLinks(title: song.title, artist: artist)
            isLoading = false
        }
    }

    /// Open a destination, preferring the platform's own URI scheme when it has one.
    /// Falls back to the web URL if that app isn't installed — `openURL`'s completion
    /// reports whether the system could handle it, so no Info.plist query entry is needed.
#if os(iOS)
    private func copy(_ link: String, of platform: String) {
        UIPasteboard.general.string = link
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { copiedPlatform = platform }
    }
    #endif

    private func open(_ link: SongLinkService.PlatformLink) {
        if let appURL = link.appURL, let scheme = URL(string: appURL) {
            openURL(scheme) { accepted in
                if !accepted, let web = URL(string: link.url) { openURL(web) }
            }
        } else if let web = URL(string: link.url) {
            openURL(web)
        }
    }

    private func refreshForCurrentSong() {
        guard let current = player.currentSong else { return }
        isRefreshing = true
        isLoading = true
        copiedPlatform = nil
        songLinks = nil
        Task {
            songLinks = await SongLinkService.shared.fetchLinks(title: current.title, artist: current.artist ?? "")
            isLoading = false
            isRefreshing = false
        }
    }

    private func sharePlatformRow(name: String, icon: String, iconColor: Color, link: SongLinkService.PlatformLink?, platform: String) -> some View {
        HStack(spacing: 14) {
            // Tapping the row opens the destination itself. The copy and share
            // buttons stay for when you want the URL rather than the page.
            Button {
                if let link { open(link) }
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: icon)
                        .font(.title3)
                        .foregroundStyle(iconColor)
                        .frame(width: 30, height: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name)
                            .font(.subheadline.weight(.medium))
                        // These platforms have no key-less lookup, so the link opens a
                        // search rather than the song itself — say so instead of implying
                        // we resolved it.
                        if link?.isSearch == true {
                            Text("Opens a search")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(link == nil)

            if let link {
                // Copy button
                Button {
                    #if os(iOS)
                    UIPasteboard.general.string = link.url
                    #else
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(link.url, forType: .string)
                    #endif
                    copiedPlatform = platform
                    ToastManager.shared.show(String(localized: "Copied \(name) link"), icon: "doc.on.doc")
                } label: {
                    Image(systemName: copiedPlatform == platform ? "checkmark.circle.fill" : "doc.on.doc")
                        .font(.subheadline)
                        .foregroundStyle(copiedPlatform == platform ? .green : accentColor)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                // Native iOS share button
                #if os(iOS)
                Button {
                    if let url = URL(string: link.url) {
                        shareURL = url
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.subheadline)
                        .foregroundStyle(accentColor)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                #else
                if let url = URL(string: link.url) {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.subheadline)
                            .foregroundStyle(accentColor)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                #endif
            } else {
                Text("Not available")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 16)
        #if os(iOS)
        .background(Color(.systemGray6).opacity(0.5))
        #else
        .background(.quinary)
        #endif
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .opacity(link == nil ? 0.4 : 1.0)
    }
}

#if os(iOS)
// UIKit share sheet wrapper
struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#endif

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}
