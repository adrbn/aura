import SwiftUI

// MARK: - Tab Order

struct TabOrderView: View {
    @State private var appSettings = AppSettings.shared
    private var accentColor: Color { appSettings.activeTheme.accentColor }

    var body: some View {
        List {
            SettingsPageTitle("Tab Bar Order")
            Section("Drag to reorder tabs") {
                ForEach(appSettings.tabOrder) { tab in
                    HStack {
                        Image(systemName: tab.icon).foregroundStyle(accentColor).frame(width: 30)
                        Text(tab.title)
                    }
                    .scrollEnter()
                }
                .onMove { source, destination in
                    appSettings.tabOrder.move(fromOffsets: source, toOffset: destination)
                    appSettings.save()
                }
            }
        }
        .endsAboveBottomChrome()
        .scrollIndicators(.hidden)
        .auraSettingsRowHeight()
        .settingsPageBar("Tab Bar Order")
        .environment(\.editMode, .constant(.active))
    }
}

// MARK: - Home Section Order

struct HomeSectionOrderView: View {
    @State private var appSettings = AppSettings.shared
    private var accentColor: Color { appSettings.activeTheme.accentColor }

    var body: some View {
        List {
            SettingsPageTitle("Section Order")
            Section("Drag to reorder home sections") {
                ForEach(appSettings.homeSectionOrder) { section in
                    HStack {
                        Image(systemName: section.icon).foregroundStyle(accentColor).frame(width: 30)
                        Text(LocalizedStringKey(section.rawValue))
                    }
                    .scrollEnter()
                }
                .onMove { source, destination in
                    appSettings.homeSectionOrder.move(fromOffsets: source, toOffset: destination)
                    appSettings.save()
                }
            }

            Section {
                Button("Reset to Default") {
                    appSettings.homeSectionOrder = HomeSection.defaultOrder
                    appSettings.save()
                }
            }
        }
        .endsAboveBottomChrome()
        .scrollIndicators(.hidden)
        .auraSettingsRowHeight()
        .settingsPageBar("Section Order")
        .environment(\.editMode, .constant(.active))
    }
}

// MARK: - Arranged lists

/// A list the listener puts in order and thins out: the player's buttons, an artist's sections.
protocol Arrangeable: RawRepresentable<String>, CaseIterable, Hashable {
    /// Where the order is kept.
    static var key: String { get }
    var title: LocalizedStringKey { get }
    var icon: String { get }
}

struct ArrangedSlot<Item: Arrangeable>: Hashable { let item: Item; var shown: Bool }

extension Arrangeable {
    /// Stored as "lyrics,-radio,…": the order, a minus before each hidden one. An item
    /// the stored order doesn't know yet joins at the end, shown.
    static func layout(_ raw: String) -> [ArrangedSlot<Self>] {
        var slots: [ArrangedSlot<Self>] = []
        for part in raw.split(separator: ",") {
            let hidden = part.hasPrefix("-")
            guard let item = Self(rawValue: String(hidden ? part.dropFirst() : part)),
                  !slots.contains(where: { $0.item == item }) else { continue }
            slots.append(ArrangedSlot(item: item, shown: !hidden))
        }
        return slots + allCases.filter { new in !slots.contains { $0.item == new } }
            .map { ArrangedSlot(item: $0, shown: true) }
    }

    static func raw(_ slots: [ArrangedSlot<Self>]) -> String {
        slots.map { ($0.shown ? "" : "-") + $0.item.rawValue }.joined(separator: ",")
    }

    static func shown(_ raw: String) -> [Self] { layout(raw).filter(\.shown).map(\.item) }
}

/// The buttons under Now Playing's controls, in the listener's order, any of them hidden
/// (issue 10).
enum PlayerButton: String, Arrangeable, Identifiable {
    case lyrics, radio, queue, sleep, output, share
    static let key = "player_buttons"
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .lyrics: "Lyrics"
        case .radio: "Radio"
        case .queue: "Queue"
        case .sleep: "Sleep Timer"
        case .output: "Audio Output"
        case .share: "Share"
        }
    }

    var icon: String {
        switch self {
        case .lyrics: "quote.bubble"
        case .radio: "antenna.radiowaves.left.and.right"
        case .queue: "list.bullet"
        case .sleep: "moon.zzz"
        case .output: "airplayaudio"
        case .share: "square.and.arrow.up"
        }
    }
}

/// What an artist's page shows under the portrait, in the listener's order, any of it hidden.
enum ArtistSection: String, Arrangeable, Identifiable {
    case topSongs, concerts, latestRelease, albums, singles, about, similar
    static let key = "artist_sections"
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .topSongs: "Top Songs"
        case .concerts: "Concerts"
        case .latestRelease: "Latest Release"
        case .albums: "Albums"
        case .singles: "Singles & EPs"
        case .about: "About"
        case .similar: "Similar Artists"
        }
    }

    var icon: String {
        switch self {
        case .topSongs: "music.note.list"
        case .concerts: "ticket"
        case .latestRelease: "sparkles"
        case .albums: "square.stack"
        case .singles: "opticaldisc"
        case .about: "info.circle"
        case .similar: "person.2"
        }
    }
}

struct ArrangeView<Item: Arrangeable>: View {
    let title: LocalizedStringKey
    let footer: LocalizedStringKey
    @AppStorage(Item.key) private var raw = ""
    @State private var appSettings = AppSettings.shared
    private var accentColor: Color { appSettings.activeTheme.accentColor }

    init(_ title: LocalizedStringKey, of item: Item.Type, footer: LocalizedStringKey) {
        self.title = title
        self.footer = footer
    }

    var body: some View {
        let slots = Item.layout(raw)
        List {
            SettingsPageTitle(title)
            Section {
                ForEach(slots, id: \.item) { slot in
                    Toggle(isOn: Binding(
                        get: { slot.shown },
                        set: { on in
                            raw = Item.raw(slots.map {
                                $0.item == slot.item ? ArrangedSlot(item: $0.item, shown: on) : $0
                            })
                        })) {
                        HStack {
                            Image(systemName: slot.item.icon).foregroundStyle(accentColor).frame(width: 30)
                            Text(slot.item.title)
                        }
                    }
                    .tint(accentColor)
                    .scrollEnter()
                }
                .onMove { source, destination in
                    var moved = slots
                    moved.move(fromOffsets: source, toOffset: destination)
                    raw = Item.raw(moved)
                }
            } footer: {
                Text(footer)
            }

            Section {
                Button("Reset to Default") { raw = "" }
            }
        }
        .endsAboveBottomChrome()
        .scrollIndicators(.hidden)
        .auraSettingsRowHeight()
        .settingsPageBar(title)
        .environment(\.editMode, .constant(.active))
    }
}
