import SwiftUI

struct TVFoldersView: View {
    var folder: LibraryFolder?

    @AppStorage(FolderSort.key) private var sort = FolderSort.name
    @State private var response: (request: LoadRequest, result: Result<LibraryFolderContents, Error>)?
    @State private var retryCount = 0

    private struct LoadRequest: Equatable {
        let serverID: UUID?
        let selectedMusicFolderIds: [Int]
        let retryCount: Int
    }

    var body: some View {
        let request = loadRequest
        Group {
            if let response, response.request == request {
                switch response.result {
                case .success(let contents):
                    if contents.folders.isEmpty && contents.songs.isEmpty {
                        TVStatus(loading: false, empty: folder == nil ? "No Folders" : "Empty Folder")
                    } else {
                        VStack(alignment: .trailing, spacing: 24) {
                            FolderSortMenu()
                            TVFolderListing(contents: contents.sorted(by: sort))
                        }
                    }
                case .failure(let error):
                    VStack(spacing: 24) {
                        Text("Couldn’t Load Folders")
                        if let setupError = error as? LibraryFolderError {
                            Text(verbatim: setupError.localizedDescription)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        Button("Try Again") { retryCount += 1 }
                    }
                    .frame(maxWidth: .infinity, minHeight: 300)
                }
            } else {
                TVStatus(loading: true)
            }
        }
        .padding(.horizontal, 80)
        .task(id: request) { await load(request) }
    }

    private var loadRequest: LoadRequest {
        LoadRequest(serverID: ServerManager.shared.currentServer?.id,
                    selectedMusicFolderIds: AppSettings.shared.selectedMusicFolderIds,
                    retryCount: retryCount)
    }

    private func load(_ request: LoadRequest) async {
        guard !Task.isCancelled, request == loadRequest, response?.request != request,
              let server = ServerManager.shared.currentServer else { return }
        let result: Result<LibraryFolderContents, Error>
        do {
            let contents = try await SubsonicClient.shared.getLibraryFolderContents(
                server: server, folder: folder, selectedMusicFolderIds: request.selectedMusicFolderIds,
                kept: { if request == loadRequest { response = (request, .success($0)) } }
            )
            result = .success(contents)
        } catch {
            result = .failure(error)
        }
        guard !Task.isCancelled, request == loadRequest else { return }
        response = (request, result)
    }
}

private struct TVFolderListing: View {
    let contents: LibraryFolderContents

    private let columns = [GridItem(.flexible(), spacing: 40), GridItem(.flexible())]

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if !contents.folders.isEmpty {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(contents.folders) { folder in
                        NavigationLink(value: folder) {
                            Label { TVLine(text: folder.name, font: .body) } icon: { Image(systemName: "folder") }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 20)
                                .padding(.horizontal, 20)
                        }
                        .buttonStyle(TVRowButtonStyle())
                    }
                }
            }
            if !contents.songs.isEmpty {
                HStack(spacing: 24) {
                    Button { TVPlayback.shared.play(contents.songs, source: .songs) } label: {
                        Label("Play", systemImage: "play.fill")
                    }
                    Button { TVPlayback.shared.play(contents.songs, source: .songs, shuffled: true) } label: {
                        Label("Shuffle", systemImage: "shuffle")
                    }
                }
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(Array(contents.songs.enumerated()), id: \.element.id) { index, song in
                        TVSongRow(song: song, showsArtwork: true) {
                            TVPlayback.shared.play(contents.songs, from: index, source: .songs)
                        }
                    }
                }
            }
        }
    }
}
