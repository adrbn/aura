import SwiftUI

/// The radar on the Mac: the same releases, rows and Get It as the phone's radar page, a
/// release of several songs opening its own page.
struct MacRadarView: View {
    @State private var radarService = RadarService.shared
    @Environment(\.macOpenRelease) private var openRelease

    /// The radar has been looked for: an empty page can say so.
    @State private var looked = false

    var body: some View {
        Group {
            if let radar = radarService.current, !radar.releases.isEmpty {
                List {
                    // The rows' own inset, so the title and the covers line up as on every page.
                    // The phone's radar page: its cover across the top, what can be played
                    // and the refresh at hand, instead of a bare title.
                    MacDetailHeader(coverArt: nil, title: String(localized: "Radar"),
                                    subtitle: String(localized: "New releases from your artists"),
                                    mix: radar.mix) {
                        let songs = radar.songs
                        let source = PlaybackSource.mix(id: "radar", name: String(localized: "Radar"))
                        MacCircleButton(systemImage: "shuffle", help: "Shuffle") {
                            AudioPlayer.shared.playShuffled(songs, source: source)
                        }
                        .disabled(songs.isEmpty)
                        MacPlayPill { if let first = songs.first { AudioPlayer.shared.playSong(first, fromQueue: songs, startIndex: 0, source: source) } }
                            .disabled(songs.isEmpty)
                        MacMoreMenu {
                            Button { Task { await refresh(force: true) } } label: {
                                Label("Refresh", systemImage: "arrow.clockwise")
                            }
                        }
                    }
                    // Laid from the window's top: the header keeps the window buttons' room, as a
                    // pushed page's does, or its cover ran under them.
                    .environment(\.macTopRoom, MacRootView.pageRoom)
                    .listRowSeparator(.hidden)
                    // The list's own margin is 8: taken back, so the cover's colour reaches the edges.
                    .listRowInsets(EdgeInsets(top: 0, leading: -8, bottom: 8, trailing: -8))
                    RadarReleaseRows(releases: radar.releases, held: wholeOnServer(radar)) { openRelease($0) }
                        .padding(.horizontal, 4)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .ignoresSafeArea(.container, edges: .top)
            } else if !AppSettings.shared.radarEnabled {
                ContentUnavailableView("Radar is off", systemImage: "dot.radiowaves.left.and.right")
            } else if looked {
                ContentUnavailableView("Nothing here yet", systemImage: "dot.radiowaves.left.and.right")
            } else {
                MacLoadingState()
            }
        }
        .navigationTitle("Radar")
        .toolbar {
            Button { Task { await refresh(force: true) } } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
        .task { await refresh(force: false) }
    }

    private func refresh(force: Bool) async {
        await radarService.refreshIfNeeded(force: force)
        looked = true
        #if !APPSTORE_BUILD
        await ReleaseFetcher.shared.settlePicked()
        #endif
        await radarService.loadTrackLists()
    }

    /// As on the phone: whole on the server unless listed or picked song by song.
    private func wholeOnServer(_ radar: Radar) -> Set<String> {
        var toGet = Set(radar.listed.map(\.id))
        #if !APPSTORE_BUILD
        toGet.formUnion(ReleaseFetcher.shared.picked)
        #endif
        return Set(radar.releases.map(\.id)).subtracting(toGet)
    }
}
