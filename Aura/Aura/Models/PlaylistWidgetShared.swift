import AppIntents
import Foundation
import SwiftUI
import WidgetKit
#if canImport(UIKit)
import UIKit
#endif

/// A playlist as the widget and its configuration can hold it: identity, name and song
/// count. The full playlist stays on the server; the widget extension never talks to it.
struct PlaylistWidgetItem: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let songCount: Int?
    let coverArt: String?

    enum CodingKeys: String, CodingKey { case id, name, songCount, coverArt }

    init(id: String, name: String, songCount: Int?, coverArt: String?) {
        self.id = id
        self.name = name
        self.songCount = songCount
        self.coverArt = coverArt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        songCount = try c.decodeIfPresent(Int.self, forKey: .songCount)
        coverArt = try c.decodeIfPresent(String.self, forKey: .coverArt)
    }

    static let sample = PlaylistWidgetItem(id: "sample", name: "Late Night", songCount: 24, coverArt: nil)

    var detail: String {
        guard let songCount else { return String(localized: "Playlist") }
        if songCount == 1 { return String(localized: "1 song") }
        return String(localized: "\(songCount) songs")
    }
}

/// The playlists the widget may show, written by the app to the App Group both share.
enum PlaylistWidgetStore {
    static let widgetKind = "PlaylistWidget"
    private static let cacheKey = "playlistWidgetItems"

    private static var groupID: String {
        var id = Bundle.main.bundleIdentifier ?? ""
        if id.hasSuffix(".widget") { id.removeLast(".widget".count) }
        return "group." + id
    }

    private static var defaults: UserDefaults? { UserDefaults(suiteName: groupID) }

    /// Whether the app has ever written the list. Distinguishes "no playlists" from
    /// "the app has not filled the cache yet".
    static var hasCache: Bool { defaults?.object(forKey: cacheKey) != nil }

    static func load() -> [PlaylistWidgetItem] {
        guard let data = defaults?.data(forKey: cacheKey) else { return [] }
        return (try? JSONDecoder().decode([PlaylistWidgetItem].self, from: data)) ?? []
    }

    static func save(_ items: [PlaylistWidgetItem]) {
        // Server scans can list the same playlist twice; the picker should not.
        var seen = Set<String>()
        let unique = items.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
        // An empty list still gets written the first time: "no playlists" is different
        // from "the app has never filled the cache".
        guard unique != load() || !hasCache, let data = try? JSONEncoder().encode(unique) else { return }
        defaults?.set(data, forKey: cacheKey)
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
    }

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
    }

    static var coversDirectory: URL? {
        guard let containerURL else { return nil }
        let dir = containerURL.appendingPathComponent("Library/Caches/PlaylistWidgetCovers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func coverFileURL(playlistID: String) -> URL? {
        coversDirectory?.appendingPathComponent(playlistID.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? playlistID)
    }

#if canImport(UIKit)
    static func coverImage(playlistID: String) -> UIImage? {
        guard let url = coverFileURL(playlistID: playlistID),
              let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }
#else
    static func coverImage(playlistID: String) -> NSImage? {
        guard let url = coverFileURL(playlistID: playlistID),
              let data = try? Data(contentsOf: url) else { return nil }
        return NSImage(data: data)
    }
#endif
}

#if !WIDGET_EXTENSION
extension PlaylistWidgetStore {
    /// The app's side: turn server playlists into the light summaries the widget keeps.
    static func save(playlists: [Playlist]) {
        save(playlists.map {
            PlaylistWidgetItem(id: $0.id, name: $0.name, songCount: $0.songCount, coverArt: $0.coverArt)
        })
        Task { await exportCovers(for: playlists) }
    }

    /// First launch after the widget ships: the offline snapshots already on disk beat an
    /// empty picker. Never overwrites a list the app has already written.
    static func seedIfEmpty(from playlists: [Playlist]) {
        guard !hasCache else { return }
        save(playlists: playlists)
    }

    /// Copies playlist artwork into the App Group so the widget can show real covers.
    private static func exportCovers(for playlists: [Playlist]) async {
        let items = playlists.compactMap { p -> (id: String, coverArt: String)? in
            guard let coverArt = p.coverArt, !coverArt.isEmpty else { return nil }
            return (p.id, coverArt)
        }
        guard !items.isEmpty else { return }

        var changed = false
        for item in items {
            guard let dest = coverFileURL(playlistID: item.id) else { continue }
            let marker = dest.appendingPathExtension("source")
            let existing = (try? String(contentsOf: marker, encoding: .utf8)) ?? ""
            if existing == item.coverArt, FileManager.default.fileExists(atPath: dest.path) { continue }

            // Prefer art already on the device (offline master or normal cache) before
            // going to the network, so the widget works in offline mode too.
            var image = ArtworkCache.shared.offlineArtwork(forCoverArt: item.coverArt)
                ?? ArtworkCache.shared.cachedImageAnySize(forCoverArt: item.coverArt)
            if image == nil {
                image = await ArtworkCache.shared.fetchImage(coverArt: item.coverArt, requestSize: 360, key: "playlist_widget_\(item.id)_360")
            }
            guard let image, let data = jpegData(from: image) else { continue }
            try? data.write(to: dest, options: .atomic)
            try? item.coverArt.write(to: marker, atomically: true, encoding: .utf8)
            changed = true
        }

        // Playlists with no cover should not keep a stale exported image.
        let noCoverIDs = Set(playlists.filter { ($0.coverArt ?? "").isEmpty }.map(\.id))
        for id in noCoverIDs {
            if let dest = coverFileURL(playlistID: id), FileManager.default.fileExists(atPath: dest.path) {
                try? FileManager.default.removeItem(at: dest)
                try? FileManager.default.removeItem(at: dest.appendingPathExtension("source"))
                changed = true
            }
        }

        if changed {
            WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
        }
    }

    private static func jpegData(from image: PlatformImage) -> Data? {
        #if canImport(UIKit)
        return image.jpegData(compressionQuality: 0.86)
        #else
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.86])
        #endif
    }
}
#endif

/// A playlist as a widget-configuration choice.
struct PlaylistWidgetEntity: AppEntity {
    let id: String
    let name: String
    let songCount: Int?

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Playlist"
    static var defaultQuery = PlaylistWidgetEntityQuery()

    init(id: String, name: String, songCount: Int?) {
        self.id = id
        self.name = name
        self.songCount = songCount
    }

    init(item: PlaylistWidgetItem) {
        self.init(id: item.id, name: item.name, songCount: item.songCount)
    }

    var displayRepresentation: DisplayRepresentation {
        guard let songCount else { return DisplayRepresentation(title: "\(name)") }
        if songCount == 1 { return DisplayRepresentation(title: "\(name)", subtitle: "1 song") }
        return DisplayRepresentation(title: "\(name)", subtitle: "\(songCount) songs")
    }
}

/// Backed by the App Group cache rather than the server: the widget extension has no
/// credentials, and the configuration picker must open instantly.
struct PlaylistWidgetEntityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [PlaylistWidgetEntity] {
        let wanted = Set(identifiers)
        return PlaylistWidgetStore.load()
            .filter { wanted.contains($0.id) }
            .map(PlaylistWidgetEntity.init(item:))
    }

    func entities(matching string: String) async throws -> [PlaylistWidgetEntity] {
        let all = PlaylistWidgetStore.load()
        if let exact = all.first(where: { $0.name.localizedCaseInsensitiveCompare(string) == .orderedSame }) {
            return [PlaylistWidgetEntity(item: exact)]
        }
        return all
            .filter { $0.name.localizedCaseInsensitiveContains(string) }
            .map(PlaylistWidgetEntity.init(item:))
    }

    func suggestedEntities() async throws -> [PlaylistWidgetEntity] {
        PlaylistWidgetStore.load()
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .map(PlaylistWidgetEntity.init(item:))
    }
}

struct PlaylistWidgetConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Playlist"
    static var description = IntentDescription("Choose the playlist this widget shows.")

    @Parameter(title: "Playlist")
    var playlist: PlaylistWidgetEntity?
}
