import SwiftUI

/// An artist's coming concerts, from Ticketmaster's Discovery API, with a key each person
/// brings: none ships in the app, so nobody's allowance is shared.
@MainActor
enum Concerts {
    struct Gig: Identifiable, Hashable {
        let id: String
        let date: Date
        let hasTime: Bool
        let venue: String
        let city: String
        let url: URL?
    }

    private static let keyAccount = "ticketmaster-api-key"
    private static var loadedKey: String??
    /// What each artist had, for this run of the app: a page opened again asks nothing.
    private static var found: [String: [Gig]] = [:]

    static var apiKey: String? {
        if let loadedKey { return loadedKey }
        let key = KeychainHelper.loadPassword(for: keyAccount).flatMap { $0.isEmpty ? nil : $0 }
        loadedKey = .some(key)
        return key
    }

    static var isConfigured: Bool { apiKey != nil }

    static func save(key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        KeychainHelper.save(password: trimmed, for: keyAccount)
        loadedKey = .some(trimmed)
        found = [:]
    }

    static func removeKey() {
        KeychainHelper.delete(for: keyAccount)
        loadedKey = .some(nil)
        found = [:]
    }

    /// The artist's next dates, soonest first; empty with no key, no match or no network.
    static func upcoming(for artist: String) async -> [Gig] {
        guard let key = apiKey, !artist.isEmpty else { return [] }
        if let kept = found[artist] { return kept }
        // The attraction named exactly so, not every event whose name contains the words:
        // "Muse" would bring in every museum night otherwise.
        guard let attraction = await attractionId(named: artist, key: key) else {
            found[artist] = []
            return []
        }
        let gigs = (try? await events(attraction: attraction, key: key)) ?? []
        found[artist] = gigs
        return gigs
    }

    /// Whether the key works, for Settings.
    static func check() async -> Bool {
        guard let key = apiKey else { return false }
        return await request("attractions.json", ["keyword": "Coldplay", "size": "1"], key: key) != nil
    }

    private static func attractionId(named name: String, key: String) async -> String? {
        guard let json = await request("attractions.json",
                                       ["keyword": name, "classificationName": "music", "size": "10"], key: key),
              let list = (json["_embedded"] as? [String: Any])?["attractions"] as? [[String: Any]]
        else { return nil }
        let wanted = fold(name)
        return list.first { fold($0["name"] as? String ?? "") == wanted }?["id"] as? String
    }

    private static func events(attraction: String, key: String) async throws -> [Gig] {
        guard let json = await request("events.json",
                                       ["attractionId": attraction, "sort": "date,asc", "size": "10"], key: key),
              let list = (json["_embedded"] as? [String: Any])?["events"] as? [[String: Any]]
        else { return [] }
        return list.compactMap(gig)
    }

    private static func gig(_ event: [String: Any]) -> Gig? {
        guard let id = event["id"] as? String,
              let start = (event["dates"] as? [String: Any])?["start"] as? [String: Any],
              let day = start["localDate"] as? String else { return nil }
        let time = start["localTime"] as? String
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = time == nil ? "yyyy-MM-dd" : "yyyy-MM-dd HH:mm:ss"
        guard let date = parser.date(from: time.map { "\(day) \($0)" } ?? day) else { return nil }
        let venue = ((event["_embedded"] as? [String: Any])?["venues"] as? [[String: Any]])?.first
        let city = (venue?["city"] as? [String: Any])?["name"] as? String ?? ""
        let country = (venue?["country"] as? [String: Any])?["countryCode"] as? String
        return Gig(id: id, date: date, hasTime: time != nil,
                   venue: venue?["name"] as? String ?? (event["name"] as? String ?? ""),
                   city: [city, country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "),
                   url: (event["url"] as? String).flatMap(URL.init(string:)))
    }

    private static func request(_ path: String, _ params: [String: String], key: String) async -> [String: Any]? {
        var components = URLComponents(string: "https://app.ticketmaster.com/discovery/v2/" + path)!
        components.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
            + [URLQueryItem(name: "apikey", value: key)]
        guard let url = components.url,
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - The artist page's row

/// "Concerts" on an artist page: the next three dates, each opening its Ticketmaster page.
/// Nothing at all without a key or without dates.
struct ConcertsSection: View {
    let artistName: String
    @State private var gigs: [Concerts.Gig] = []
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            if !gigs.isEmpty {
                Text("Concerts")
                    .font(.title2.bold())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 22, leading: 16, bottom: 8, trailing: 16))
                ForEach(gigs.prefix(3)) { gig in
                    row(gig)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }
                Text("Data from Ticketmaster")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 0, trailing: 16))
            }
        }
        .task(id: artistName) { gigs = await Concerts.upcoming(for: artistName) }
    }

    private func row(_ gig: Concerts.Gig) -> some View {
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                Text(gig.date.formatted(.dateTime.month(.abbreviated)).uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tint)
                Text(gig.date.formatted(.dateTime.day()))
                    .font(.title3.weight(.bold))
            }
            .frame(width: 46, height: 50)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                MarqueeText(text: gig.city.isEmpty ? gig.venue : "\(gig.city), \(gig.venue)",
                            font: .subheadline.weight(.medium), alignment: .leading)
                Text(gig.hasTime ? gig.date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
                                 : gig.date.formatted(.dateTime.weekday(.wide).year()))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let url = gig.url {
                Button("Tickets") { openURL(url) }
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            }
        }
    }
}

// MARK: - Settings

/// The key, set up in a minute: Ticketmaster's developer site, an app, its Consumer Key.
struct ConcertsSettingsView: View {
    @State private var key = ""
    @State private var hasKey = Concerts.isConfigured
    @State private var status: KeyStatusBanner.State?
    @State private var checkedAt: Date?

    private static let keyPage = URL(string: "https://developer-acct.ticketmaster.com/user/register")!

    var body: some View {
        Form {
            SettingsPageTitle("Concerts")
            Section {
                Text("Upcoming concerts on artist pages, from Ticketmaster, with your own key.")
                    .foregroundStyle(.secondary)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            if hasKey {
                if let status {
                    Section { KeyStatusBanner(state: status, checkedAt: checkedAt) }
                }
                Section {
                    Button("Check the Key") { Task { await runCheck() } }
                }
                Section {
                    Button("Remove the Key", role: .destructive) {
                        Concerts.removeKey()
                        hasKey = false
                        status = nil
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                Section {
                    KeyField(prompt: "Ticketmaster Consumer Key", text: $key, onSubmit: save)
                }
                Section {
                    KeyPrimaryButton(title: "Save", disabled: key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                     action: save)
                    KeyGetLink(title: "Get a key from Ticketmaster", url: Self.keyPage)
                } footer: {
                    Text("Ticketmaster reviews each request, and asks for a company email address.")
                }
            }
            Section {
            } footer: {
                Text(onMac ? LocalizedStringKey("The key stays in this Mac's Keychain. Only the artist's name goes to Ticketmaster.")
                           : LocalizedStringKey("The key stays in this iPhone's Keychain. Only the artist's name goes to Ticketmaster."))
            }
        }
        #if os(iOS)
        .auraSettingsRowHeight()
        .endsAboveBottomChrome()
        #else
        .formStyle(.grouped)
        #endif
        .settingsPageBar("Concerts")
        .task { if hasKey, status == nil { await runCheck() } }
    }

    private var onMac: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    private func save() {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Concerts.save(key: trimmed)
        key = ""
        hasKey = Concerts.isConfigured
        Task { await runCheck() }
    }

    private func runCheck() async {
        status = .checking
        status = await Concerts.check() ? .valid : .refused(nil)
        checkedAt = Date()
    }
}
