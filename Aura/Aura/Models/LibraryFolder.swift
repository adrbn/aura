import Foundation

struct LibraryFolder: Identifiable, Hashable {
    enum ID: Hashable {
        case source(Int, usesSongPaths: Bool)
        case directory(String)
        case path(Int, [String])
    }

    let id: ID
    let name: String
    var cachedContents: LibraryFolderContents? = nil

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct LibraryFolderContents {
    let folders: [LibraryFolder]
    let songs: [Song]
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

    func contents(sourceID: Int, path: [String] = []) -> LibraryFolderContents {
        let subfolders = folders.sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            .map { name, folder in
                let childPath = path + [name]
                return LibraryFolder(id: .path(sourceID, childPath), name: name,
                                     cachedContents: folder.contents(sourceID: sourceID, path: childPath))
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
