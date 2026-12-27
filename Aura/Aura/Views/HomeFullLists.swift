import SwiftUI

// MARK: - Full Albums List

struct AlbumsFullListView: View {
    let title: String
    let listType: String

    @Environment(ServerManager.self) private var serverManager
    @State private var albums: [Album] = []
    @State private var isLoading = true
    @State private var offset = 0
    private let pageSize = 40

    let columns = [GridItem(.adaptive(minimum: 160 * Pad.scale), spacing: 16)]

    var body: some View {
        ScrollView {
            if isLoading && albums.isEmpty {
                SkeletonAlbumGrid(count: 8)
                    .padding(.top, 16)
            } else {
                ListPageHeader(Text(LocalizedStringKey(title)))
                // The Library's album grid, cards as wide as their column.
                let grid = AlbumsGridView.phoneGrid
                LazyVGrid(columns: grid?.columns ?? columns, spacing: 16) {
                    ForEach(Array(albums.enumerated()), id: \.element.id) { index, album in
                        AlbumCardView(album: album, size: grid?.card ?? 160)
                        .onAppear {
                            if album.id == albums.last?.id {
                                Task { await loadMore() }
                            }
                            // The covers of the next rows load before they scroll in.
                            if index % 12 == 0 {
                                let ahead = albums.dropFirst(index + 1).prefix(24).compactMap(\.coverArt)
                                ArtworkCache.shared.prefetch(coverArtIds: ahead, pointSize: grid?.card ?? 160)
                            }
                        }
                    }
                }
                .padding(.horizontal)
            }
            ListEndSpacer()
        }
        .scrollIndicators(.hidden)
        .tabRootCanvas()
        .followsFetchCard()
        .listPageBar(Text(LocalizedStringKey(title)))
        .task { await loadAlbums() }
    }

    private func loadAlbums() async {
        guard let server = serverManager.currentServer else { return }
        // The first page drawn from the phone at once; the server's page below replaces it.
        if listType != "random", let all = LibraryIndex.shared.allAlbums, !all.isEmpty {
            let type = listType, keys = LibraryIndex.shared.artistSortKeys
            let local = await Task.detached(priority: .userInitiated) { LibraryIndex.sorted(all, by: type, artists: keys) }.value
            albums = Array(local.prefix(pageSize))
            isLoading = false
        }
        do {
            let result = try await SubsonicClient.shared.getAlbumList2(server: server, type: listType, size: pageSize, offset: 0)
            await MainActor.run {
                albums = result
                offset = result.count
                isLoading = false
            }
        } catch {
            await MainActor.run { isLoading = false }
        }
    }

    private func loadMore() async {
        guard let server = serverManager.currentServer else { return }
        do {
            let result = try await SubsonicClient.shared.getAlbumList2(server: server, type: listType, size: pageSize, offset: offset)
            if !result.isEmpty {
                await MainActor.run {
                    albums.append(contentsOf: result)
                    offset += result.count
                }
            }
        } catch { AppLogger.shared.log("❌ Load more albums failed: \(error.localizedDescription)") }
    }
}

// MARK: - Full Artists List

struct ArtistsListView: View {
    @Environment(ServerManager.self) private var serverManager
    @State private var artists: [Artist] = []
    @State private var isLoading = true

    var body: some View {
        Group {
            if isLoading {
                List {
                    ForEach(0..<12, id: \.self) { _ in
                        SkeletonArtistRow()
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .tabRootCanvas()
                .scrollIndicators(.hidden)
            } else {
                List {
                  ListPageHeader(Text("Favorite Artists"),
                                 count: String(localized: "\(artists.count) artists")).listHeaderRow()
                  ForEach(artists) { artist in
                    NavigationLink(value: artist) {
                        HStack(spacing: 12) {
                            CoverArtImage(coverArt: artist.coverArt, size: 44 * Pad.scale, cornerRadius: 22 * Pad.scale)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(artist.name).font(.subheadline.weight(.medium))
                                if let count = artist.albumCount {
                                    Text("\(count) albums").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .contextMenu { LibraryRowMenu.artist(artist) }
                    .scrollEnter()
                    .listRowBackground(Color.clear)
                  }
                  ListEndSpacer()
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .tabRootCanvas()
                .scrollIndicators(.hidden)
                .followsFetchCard()
            }
        }
        .listPageBar(Text("Favorite Artists"))
        .task { await loadArtists() }
        .onReceive(NotificationCenter.default.publisher(for: .unstarred)) { note in
            guard let id = note.object as? String else { return }
            withAnimation(.easeOut(duration: 0.3)) { artists.removeAll { $0.id == id } }
        }
    }

    private func loadArtists() async {
        guard let server = serverManager.currentServer else { return }
        // The favourites the phone holds show at once; the server's list replaces them.
        if artists.isEmpty, let local = LibraryIndex.shared.artists?.filter({ $0.starred != nil }), !local.isEmpty {
            artists = local
            isLoading = false
        }
        do {
            let starred = try await SubsonicClient.shared.getStarred2(server: server)
            await MainActor.run {
                artists = starred.artist ?? []
                isLoading = false
            }
        } catch {
            await MainActor.run { isLoading = false }
        }
    }
}
