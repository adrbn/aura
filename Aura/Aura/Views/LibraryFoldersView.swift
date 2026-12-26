import SwiftUI

struct LibraryFoldersView: View {
    let folder: LibraryFolder?
    let server: ServerConfig?
    let selectedMusicFolderIds: [Int]
    let client: SubsonicClient
    let player: AudioPlayer
    let accentColor: Color

    @State private var state: LoadState = .loading
    @State private var attempt = 0

    private enum LoadState {
        case loading
        case loaded(LibraryFolderContents)
        case failed(String?)
    }

    var body: some View {
        Group {
            switch state {
            case .loading:
                ProgressView()
            case .loaded(let contents):
                if contents.folders.isEmpty && contents.songs.isEmpty {
                    ContentUnavailableView(LocalizedStringKey(folder == nil ? "No Folders" : "Empty Folder"), systemImage: "folder")
                } else {
                    LibraryFolderList(contents: contents, player: player, accentColor: accentColor)
                }
            case .failed(let message):
                if let message {
                    ContentUnavailableView {
                        Label("Folders", systemImage: "folder.badge.questionmark")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Retry", action: retry)
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    LoadErrorView(retry: retry)
                }
            }
        }
        .background(Color.themeBg)
        .navigationTitle(folder.map { Text(verbatim: $0.name) } ?? Text("Folders"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: attempt) { await load() }
    }

    private func retry() {
        state = .loading
        attempt += 1
    }

    private func load() async {
        guard case .loading = state else { return }
        guard let server else {
            state = .failed(nil)
            return
        }

        do {
            let contents = try await client.getLibraryFolderContents(
                server: server,
                folder: folder,
                selectedMusicFolderIds: selectedMusicFolderIds
            )
            try Task.checkCancellation()
            state = .loaded(contents)
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            state = .failed((error as? LibraryFolderError)?.localizedDescription)
        }
    }
}

private struct LibraryFolderList: View {
    let contents: LibraryFolderContents
    let player: AudioPlayer
    let accentColor: Color

    var body: some View {
        List {
            ForEach(contents.folders) { folder in
                NavigationLink(value: folder) {
                    Label {
                        Text(verbatim: folder.name).foregroundStyle(.primary)
                    } icon: {
                        Image(systemName: "folder.fill").foregroundStyle(accentColor)
                    }
                    .font(BottomChrome.isPad ? .title2 : .body)
                    .padding(.vertical, BottomChrome.isPad ? 10 : 0)
                }
                .scrollEnter()
                .listRowBackground(Color.clear)
            }

            ForEach(Array(contents.songs.enumerated()), id: \.offset) { index, song in
                SongRowView(song: song) {
                    player.playSong(song, fromQueue: contents.songs, startIndex: index, source: .songs)
                }
                .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding,
                                          leading: 16,
                                          bottom: AppSettings.shared.listDensity.verticalPadding,
                                          trailing: 16))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .endsAboveBottomChrome()
        .alphabetIndex(contents.folders.map { ($0.id, $0.name) })
    }
}
