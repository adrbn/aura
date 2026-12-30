import SwiftUI

struct MacFolderRoute: Hashable {
    let serverId: UUID
    let folder: LibraryFolder
}

struct MacFoldersView: View {
    let server: ServerConfig
    let selectedMusicFolderIds: [Int]
    var folder: LibraryFolder?
    var topRoom: CGFloat = 0
    var client: SubsonicClient = .shared

    private enum LoadState {
        case loading
        case loaded(LibraryFolderContents)
        case failed(String?)
    }

    @AppStorage(FolderSort.key) private var sort = FolderSort.name
    @State private var state: LoadState = .loading
    @State private var loadAttempt = 0

    private var title: Text {
        if let folder { Text(verbatim: folder.name) } else { Text("Folders") }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                title.auraDisplay(52)
                    .lineLimit(2)
                Spacer(minLength: 0)
                FolderSortMenu()
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .controlSize(.large)
            }
                .padding(.horizontal, 28)
                .padding(.top, 26 + topRoom)
                .padding(.bottom, 4)

            switch state {
            case .loading:
                MacLoadingState()
            case .loaded(let contents):
                if contents.folders.isEmpty && contents.songs.isEmpty {
                    ContentUnavailableView(LocalizedStringKey(folder == nil ? "No Folders" : "Empty Folder"), systemImage: "folder")
                } else {
                    MacFolderRows(contents: contents.sorted(by: sort), serverId: server.id)
                }
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn’t Load Folders", systemImage: "folder")
                } description: {
                    if let message { Text(message) }
                } actions: {
                    Button("Retry") {
                        state = .loading
                        loadAttempt += 1
                    }
                }
            }
        }
        .navigationTitle(title)
        .task(id: loadAttempt) { await load() }
    }

    private func load() async {
        guard case .loading = state, !Task.isCancelled else { return }
        do {
            let contents = try await client.getLibraryFolderContents(server: server, folder: folder,
                                                                    selectedMusicFolderIds: selectedMusicFolderIds,
                                                                    kept: { state = .loaded($0) })
            guard !Task.isCancelled else { return }
            state = .loaded(contents)
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed((error as? LibraryFolderError)?.localizedDescription)
        }
    }
}

private struct MacFolderRows: View {
    let contents: LibraryFolderContents
    let serverId: UUID

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(contents.folders) { folder in
                    NavigationLink(value: MacFolderRoute(serverId: serverId, folder: folder)) {
                        HStack(spacing: 12) {
                            Image(systemName: "folder")
                                .foregroundStyle(Color.appAccent)
                                .frame(width: 28)
                                .accessibilityHidden(true)
                            Text(folder.name)
                                .font(.body.weight(.medium))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(MacPressStyle())
                }
                ForEach(contents.songs) { song in
                    MacSongRow(song: song, source: .songs, queue: contents.songs)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 12)
        }
    }
}
