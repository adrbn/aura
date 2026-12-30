import SwiftUI

struct LibraryFoldersView: View {
    let folder: LibraryFolder?
    let server: ServerConfig?
    let selectedMusicFolderIds: [Int]
    let client: SubsonicClient
    let player: AudioPlayer
    let accentColor: Color

    @AppStorage(FolderSort.key) private var sort = FolderSort.name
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
                // The rows' shape while they load, as on the other Library lists.
                List {
                    ForEach(0..<12, id: \.self) { _ in SkeletonGenreRow() }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
            case .loaded(let contents):
                if contents.folders.isEmpty && contents.songs.isEmpty {
                    ContentUnavailableView(LocalizedStringKey(folder == nil ? "No Folders" : "Empty Folder"), systemImage: "folder")
                } else {
                    LibraryFolderList(contents: contents.sorted(by: sort), sort: sort, player: player, title: pageTitle)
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
                            .foregroundStyle(Color.appAccent.onFill)
                    }
                } else {
                    LoadErrorView(retry: retry)
                }
            }
        }
        .tabRootCanvas()
        .listPageBar(pageTitle)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { FolderSortMenu().tint(.primary) }
        }
        .task(id: attempt) { await load() }
    }

    private var pageTitle: Text { folder.map { Text(verbatim: $0.name) } ?? Text("Folders") }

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
                selectedMusicFolderIds: selectedMusicFolderIds,
                kept: { state = .loaded($0) }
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
    let sort: FolderSort
    let player: AudioPlayer
    let title: Text
    @State private var query = ""
    @State private var position = RailPosition()

    /// Letters, or the months the folders came in. None while searching.
    private var marks: RailMarks {
        guard query.isEmpty else { return RailMarks() }
        return RailMarks(sort == .name ? contents.folders.map { AlphabetIndex.key(for: $0.name) }
                         : RailMarks.dates(contents.folders.map(\.added)), minimum: 25)
    }

    var body: some View {
        let folders = query.isEmpty ? contents.folders
            : contents.folders.filter { SongQuery.fold($0.name).contains(SongQuery.fold(query.trimmingCharacters(in: .whitespaces))) }
        let matches = FindInSongs.matches(contents.songs, query)
        ScrollViewReader { proxy in
        List {
            ListPageHeader(title).listHeaderRow()
            ForEach(Array(folders.enumerated()), id: \.element.id) { row, folder in
                NavigationLink(value: folder) {
                    Label {
                        Text(verbatim: folder.name).foregroundStyle(.primary)
                    } icon: {
                        Image(systemName: "folder.fill").foregroundStyle(.secondary)
                    }
                    .font(BottomChrome.isPad ? .title2 : .body)
                    .padding(.vertical, BottomChrome.isPad ? 10 : 0)
                }
                .navigationLinkIndicatorVisibility(.hidden)  // the letter rail runs over that edge
                .onAppear { position.appeared(row) }
                .onDisappear { position.disappeared(row) }
                .scrollEnter()
                .listRowBackground(Color.clear)
            }

            ForEach(matches, id: \.index) { found in
                let index = found.index, song = found.song
                SongRowView(song: song) {
                    player.playSong(song, fromQueue: contents.songs, startIndex: index, source: .songs)
                }
                .listRowInsets(EdgeInsets(top: AppSettings.shared.listDensity.verticalPadding,
                                          leading: 16,
                                          bottom: AppSettings.shared.listDensity.verticalPadding,
                                          trailing: 16))
            }
            if !query.isEmpty, folders.isEmpty, matches.isEmpty {
                FindInSongsEmpty(query: query)
            }
            ListEndSpacer()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .findInSongs($query, count: contents.folders.count + contents.songs.count)
        .followsFetchCard()
        .listRail(marks, position: position) { proxy.scrollTo(contents.folders[$0].id, anchor: .top) }
        }
    }
}
