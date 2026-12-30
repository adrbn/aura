import SwiftUI

struct LibraryFolder: Identifiable, Hashable {
    enum ID: Hashable {
        case source(Int, usesSongPaths: Bool)
        case directory(String)
        case path(Int, [String])
    }

    let id: ID
    let name: String
    var cachedContents: LibraryFolderContents? = nil
    /// When its newest song arrived, or the folder itself where the server only says that.
    var added: String? = nil

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct LibraryFolderContents {
    let folders: [LibraryFolder]
    let songs: [Song]

    /// Folders and songs come sorted by name.
    func sorted(by order: FolderSort) -> LibraryFolderContents {
        guard order == .recentlyAdded else { return self }
        return LibraryFolderContents(folders: folders.sorted { ($0.added ?? "") > ($1.added ?? "") },
                                     songs: songs.sorted { ($0.created ?? "") > ($1.created ?? "") })
    }
}

enum FolderSort: String, CaseIterable {
    case name = "Name", recentlyAdded = "Recently Added"
    static let key = "folderSort"
}

struct FolderSortMenu: View {
    @AppStorage(FolderSort.key) private var sort = FolderSort.name

    var body: some View {
        Menu {
            Picker("Sort By", selection: $sort) {
                ForEach(FolderSort.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "arrow.up.arrow.down").accessibilityLabel("Sort By")
        }
    }
}

enum LibraryFolderError: LocalizedError {
    case realPathsRequired

    var errorDescription: String? {
        switch self {
        case .realPathsRequired:
            String(localized: "In Navidrome’s web settings, enable “Report Real Path” for this Aura player, then try again.")
        }
    }
}

/// Navidrome exposes filesystem paths on songs, while its directory endpoints group by tags.
struct LibraryFolderTree {
    private var folders: [String: LibraryFolderTree] = [:]
    private var files: [(name: String, song: Song)] = []

    /// A whole library, a song read twice counted once.
    static func contents(of songs: [Song], sourceID: Int) throws -> LibraryFolderContents {
        var tree = Self()
        var seen = Set<String>()
        for song in songs where seen.insert(song.id).inserted { try tree.insert(song) }
        return tree.top.contents(sourceID: sourceID)
    }

    mutating func insert(_ song: Song) throws {
        guard let path = song.path, let components = Self.absolutePathComponents(path),
              let filename = components.last else {
            throw LibraryFolderError.realPathsRequired
        }
        insert(song, named: filename, in: components.dropLast())
    }

    private mutating func insert(_ song: Song, named filename: String, in path: ArraySlice<String>) {
        if let folder = path.first {
            folders[folder, default: Self()].insert(song, named: filename, in: path.dropFirst())
        } else {
            files.append((filename, song))
        }
    }

    /// Where the library really starts: the folders every song shares ("mnt", "music") are
    /// passed over.
    var top: LibraryFolderTree {
        guard files.isEmpty, folders.count == 1, let only = folders.values.first else { return self }
        return only.top
    }

    func contents(sourceID: Int, path: [String] = []) -> LibraryFolderContents {
        let subfolders = folders.sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            .map { name, folder in
                let childPath = path + [name]
                let contents = folder.contents(sourceID: sourceID, path: childPath)
                return LibraryFolder(id: .path(sourceID, childPath), name: name, cachedContents: contents,
                                     added: (contents.songs.compactMap(\.created) + contents.folders.compactMap(\.added)).max())
            }
        let songs = files.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map(\.song)
        return LibraryFolderContents(folders: subfolders, songs: songs)
    }

    private static func absolutePathComponents(_ path: String) -> [String]? {
        // Synthetic paths are relative. Recognize Windows volumes and UNC paths without
        // treating a backslash in a Unix filename as a directory separator.
        let prefix = Array(path.utf8.prefix(3))
        let windowsDrive = prefix.count == 3 && ((65...90).contains(prefix[0]) || (97...122).contains(prefix[0]))
            && prefix[1] == 58 && (prefix[2] == 47 || prefix[2] == 92)
        let windowsPath = windowsDrive || path.hasPrefix("\\\\")
        guard windowsPath || path.hasPrefix("/") else { return nil }
        return path.split { $0 == "/" || (windowsPath && $0 == "\\") }.map(String.init)
    }
}
