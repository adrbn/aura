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

    /// The folder of that id, however deep.
    func folder(_ id: LibraryFolder.ID) -> LibraryFolderContents? {
        guard case .path(_, let wanted) = id else { return nil }
        for folder in folders {
            guard case .path(_, let path) = folder.id, wanted.starts(with: path) else { continue }
            return path == wanted ? folder.cachedContents : folder.cachedContents?.folder(id)
        }
        return nil
    }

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

/// A song as Navidrome's own API lists it: its path is real, counted from its library's folder.
struct NavidromeSongPath: Decodable, Identifiable, Sendable {
    let id: String
    let path: String
    let libraryPath: String?

    /// The same path "Report Real Path" would have sent.
    var full: String {
        guard let libraryPath, !libraryPath.isEmpty else { return "/" + path }
        return libraryPath.hasSuffix("/") ? libraryPath + path : libraryPath + "/" + path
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
        return tree.topContents(sourceID: sourceID)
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
    /// passed over, and still named in the ids: part of a library may share more of them than
    /// the whole does.
    func topContents(sourceID: Int, path: [String] = []) -> LibraryFolderContents {
        guard files.isEmpty, folders.count == 1, let only = folders.first else { return contents(sourceID: sourceID, path: path) }
        return only.value.topContents(sourceID: sourceID, path: path + [only.key])
    }

    private func contents(sourceID: Int, path: [String]) -> LibraryFolderContents {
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

    /// Whether the server sent where the files really are, rather than a path made of the tags.
    static func hasRealPaths(_ songs: [Song]) -> Bool {
        songs.allSatisfy { $0.path.flatMap(absolutePathComponents) != nil }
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

/// The folders of a library being read for the first time, drawn from what came so far: a large
/// one takes minutes (#102).
actor FirstFolders {
    typealias Show = @MainActor @Sendable (LibraryFolderContents) -> Void

    private let sourceID: Int
    private var show: Show?
    private var songs: [Song] = []
    private var paths: [NavidromeSongPath] = []
    private var drawn: LibraryFolderContents?
    /// Drawn again each time there is four times as much, then no more: past `most`, holding the
    /// songs here too would copy them all at every page that comes.
    private var next = 1
    private static let most = 40_000

    init(sourceID: Int) { self.sourceID = sourceID }

    /// The page that is open: the one before it may have been left.
    func watched(by show: @escaping Show) async {
        self.show = show
        if let drawn { await show(drawn) }
    }

    func came(_ songs: [Song]) async {
        guard songs.count >= next, songs.count <= Self.most else { return }
        self.songs = songs
        await draw()
    }

    func came(_ paths: [NavidromeSongPath]) async {
        guard paths.count >= next, paths.count <= Self.most else { return }
        self.paths = paths
        await draw()
    }

    private func draw() async {
        guard songs.count >= next, LibraryFolderTree.hasRealPaths([songs[0]]) || paths.count >= next else { return }
        let real = Dictionary(paths.map { ($0.id, $0.full) }, uniquingKeysWith: { first, _ in first })
        let placed = songs.compactMap { $0.placed(at: real[$0.id]) }
        guard placed.count >= next, let contents = try? LibraryFolderTree.contents(of: placed, sourceID: sourceID) else { return }
        next = placed.count * 4
        if next > Self.most { (songs, paths) = ([], []) }
        drawn = contents
        await show?(contents)
    }
}

extension Song {
    /// Where its file really is: what Navidrome's own API says, else the song itself. Nil when neither does.
    func placed(at real: String?) -> Song? {
        if LibraryFolderTree.hasRealPaths([self]) { return self }
        guard let real else { return nil }
        var song = self
        song.path = real
        return song
    }
}

/// The songs a library's folders are drawn from, kept on the device: the scan they come from on
/// the first line, then five hundred songs a line. In one piece, writing a library of 200 000
/// songs took 1.7 GB of memory for a moment (#102).
enum KeptFolderSongs {
    private static let perLine = 500

    static func write(_ songs: [Song], stamp: String?, to file: URL) throws {
        let part = file.appendingPathExtension("part")
        try JSONEncoder().encode([stamp]).write(to: part)
        let out = try FileHandle(forWritingTo: part)
        try out.seekToEnd()
        for start in stride(from: 0, to: songs.count, by: perLine) {
            try autoreleasepool {
                try out.write(contentsOf: Data([10]) + JSONEncoder().encode(Array(songs[start..<min(start + perLine, songs.count)])))
            }
        }
        try out.close()
        _ = try FileManager.default.replaceItemAt(file, withItemAt: part)
    }

    /// Nil when there is nothing, or when a line can't be read: the server is asked again.
    static func read(from file: URL) -> (stamp: String?, songs: [Song])? {
        guard let lines = try? Data(contentsOf: file, options: .mappedIfSafe).split(separator: 10),
              let first = lines.first, let head = try? JSONDecoder().decode([String?].self, from: first) else { return nil }
        var songs: [Song] = []
        for line in lines.dropFirst() {
            guard let some = autoreleasepool(invoking: { try? JSONDecoder().decode([Song].self, from: line) }) else { return nil }
            songs += some
        }
        return (head.first ?? nil, songs)
    }
}
