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

    @Test(arguments: [
        "192.168.1.20:4533", " 10.0.0.5 ", "172.16.4.2:4533", "172.31.0.1", "127.0.0.1:4533", "100.99.1.2:4533",
        "localhost:4533", "nas:4533", "nas.local", "music.lan/navidrome", "server.tail1234.ts.net:4533",
    ])
    func anAddressAtHomeIsReachedWithoutACertificate(_ typed: String) {
        #expect(ServerAddress.completed(typed) == "http://" + typed.trimmingCharacters(in: .whitespaces))
    }

    @Test(arguments: [
        "music.example.com", "music.example.com:4533", "8.8.8.8:4533", "172.32.0.1", "100.128.0.1", "192.168.1.example.com",
        "192.168.1.20:443", "server.tail1234.ts.net", "server.tail1234.ts.net:8443", "music", "local.example.com", "999.168.1.1", "",
    ])
    func anAddressOnTheInternetStaysEncrypted(_ typed: String) {
        #expect(ServerAddress.completed(typed) == "https://" + typed)
    }

    @Test(arguments: ["https://192.168.1.20:4533", "http://music.example.com", "HTTPS://nas.local"])
    func aTypedSchemeIsKept(_ typed: String) {
        #expect(ServerAddress.completed(typed) == typed)
    }

    /// Signs in at `typed`; `answers` says what each address does. Gives the address kept and those tried.
    private func signIn(_ typed: String, _ answers: @escaping (String) throws -> Bool) async throws -> (kept: String?, tried: [String]) {
        let server = ServerConfig(url: ServerAddress.completed(typed), username: "a", password: "b", friendlyName: "Home")
        var tried: [String] = []
        let kept = try await ServerAddress.signIn(server, typed: typed) { tried.append($0.url); return try answers($0.url) }
        return (kept?.url, tried)
    }

    @Test(arguments: ["192.168.1.20:4533", "nas.local"])
    func aHomeServerWithACertificateIsFoundInHTTPS(_ typed: String) async throws {
        let result = try await signIn(typed) { url in
            guard url.hasPrefix("https://") else { throw SubsonicClientError.notMusicServer }
            return true
        }
        #expect(result.kept == "https://" + typed)
        #expect(result.tried == ["http://" + typed, "https://" + typed])
    }

    @Test func httpsIsTriedOnlyWhenHTTPFails() async throws {
        #expect(try await signIn("192.168.1.20:4533") { _ in true }.tried == ["http://192.168.1.20:4533"])
        let refused = try await signIn("192.168.1.20:4533") { _ in false }
        #expect(refused.kept == nil)
        #expect(refused.tried == ["http://192.168.1.20:4533"])
    }

    @Test func aClosedPortIsNotTriedTwiceAndAMissingPortIs() async throws {
        var tries = 0
        await #expect(throws: URLError(.cannotConnectToHost)) {
            try await signIn("192.168.1.20:4533") { _ in tries += 1; throw URLError(.cannotConnectToHost) }
        }
        #expect(tries == 1)
        let result = try await signIn("nas.local") { url in
            guard url.hasPrefix("https://") else { throw URLError(.cannotConnectToHost) }
            return true
        }
        #expect(result.kept == "https://nas.local")
    }

    @Test func aTypedHTTPIsNeverTurnedIntoHTTPS() async throws {
        var tries = 0
        await #expect(throws: SubsonicClientError.self) {
            try await signIn("http://192.168.1.20:4533") { _ in tries += 1; throw SubsonicClientError.notMusicServer }
        }
        #expect(tries == 1)
    }

    @Test func theErrorShownIsTheOneThatHelps() async throws {
        // Nothing speaks https:// there: the first error stays.
        await #expect(throws: SubsonicClientError.self) {
            try await signIn("192.168.1.20:4533") { url in
                throw url.hasPrefix("https://") ? URLError(.secureConnectionFailed) : SubsonicClientError.notMusicServer
            }
        }
        // A certificate the user can choose to trust.
        await #expect(throws: URLError(.serverCertificateUntrusted)) {
            try await signIn("192.168.1.20:4533") { url in
                throw url.hasPrefix("https://") ? URLError(.serverCertificateUntrusted) : SubsonicClientError.notMusicServer
            }
        }
    }
}
