import Testing
import Foundation
@testable import Aura

/// What the lists the listener arranges, the settings that follow them and the links their
/// server makes have in common: a mistake would lose an order, a password or a private address.
@Suite("Settings that travel")
struct SettingsTravelTests {

    @Test("a stored order keeps its order and its hidden items, new ones join at the end")
    func arranged() {
        #expect(ArtistSection.shown("") == ArtistSection.allCases)
        let shown = ArtistSection.shown("about,-concerts,gone,albums,about")
        #expect(shown.prefix(2) == [.about, .albums])
        #expect(!shown.contains(.concerts))
        #expect(shown.count == ArtistSection.allCases.count - 1)
        #expect(ArtistSection.raw(ArtistSection.layout("about,-concerts")).hasPrefix("about,-concerts,topSongs"))
    }

    /// The settings as this app stores them, on the host the tests run in.
    private func stored() throws -> Data {
        AppSettings.shared.save()
        return try #require(UserDefaults.standard.data(forKey: AppSettings.settingsKey))
    }

    @Test("nothing about an account or a device leaves it")
    func whatTravels() throws {
        let travelling = SettingsSync.travelling(try self.stored())
        #expect(travelling["activeTheme"] != nil)
        let private_ = ["appLanguage", "offlineMode", "maxBitRate", "lastfmUsername", "listenbrainzUsername", "eqPreset"]
        #expect(private_.allSatisfy { travelling[$0] == nil })
        for word in ["url", "address", "password", "username", "token", "key", "slskd", "externalservice"] {
            #expect(!SettingsSync.fields.contains { $0.lowercased().contains(word) }, "\(word)")
        }
    }

    @Test("settings that came are laid over this device's, unless this version can't read them")
    func laidOver() throws {
        let stored = try self.stored()
        let taken = try #require(SettingsSync.settings(stored, taking: ["crossfadeSeconds": 7, "appLanguage": "de"]))
        let json = try #require(try JSONSerialization.jsonObject(with: taken) as? [String: Any])
        #expect(json["crossfadeSeconds"] as? Double == 7)
        #expect(json["appLanguage"] as? String != "de")
        #expect(SettingsSync.settings(stored, taking: ["tabOrder": ["a tab from the future"]]) == nil)
    }

    @Test("a field only another device writes stays in iCloud")
    func overlay() {
        let merged = SettingsSync.merged(["settings": ["tabOrder": 1, "displayFont": "a"]],
                                         with: ["settings": ["displayFont": "b"], "defaults": ["lyrics_size": 1.25]])
        #expect(merged["settings"]?["tabOrder"] as? Int == 1)
        #expect(merged["settings"]?["displayFont"] as? String == "b")
        #expect(merged["defaults"]?["lyrics_size"] as? Double == 1.25)
    }

    @Test("a link made at home goes out with the public address")
    func publicLink() {
        var server = ServerConfig(url: "https://music.example.com/", username: "", password: "", friendlyName: "")
        #expect(SubsonicClient.publicLink("https://music.example.com/share/ab", server: server) == "https://music.example.com/share/ab")
        server.localURL = "http://192.168.1.5:4533/"
        #expect(SubsonicClient.publicLink("http://192.168.1.5:4533/share/ab", server: server) == "https://music.example.com/share/ab")
        #expect(SubsonicClient.publicLink("https://share.example.com/share/ab", server: server) == "https://share.example.com/share/ab")
    }

    /// A setting written off the main thread must not wait for it: one written under a lock
    /// the screen also wanted froze the first launch.
    @Test @MainActor func aSettingWrittenInTheBackgroundNeverWaitsForTheScreen() {
        SettingsSync.shared.start()
        let key = "test_background_write"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let written = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            UserDefaults.standard.set(1, forKey: key)
            written.signal()
        }
        #expect(written.wait(timeout: .now() + 2) == .success)
    }
}
