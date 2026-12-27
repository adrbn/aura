import UIKit
import UserNotifications

#if !APPSTORE_BUILD
/// Says a requested song or release is in, when Aura isn't on screen to show it.
///
/// Playing music, Aura is awake and says so at once. Asleep, it can't look: transfers left
/// with iOS wake it now and then, and iOS alone decides exactly when.
@MainActor
final class ArrivalNotice: NSObject {
    static let shared = ArrivalNotice()

    // MARK: The notification

    /// Asked with the first request: that is when the answer has something to do with it.
    func ask() {
        // No sound: music may be playing.
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
    }

    func post(_ fetch: ReleaseFetch) {
        let content = UNMutableNotificationContent()
        content.title = fetch.title
        content.subtitle = fetch.release.artist.name
        content.body = fetch.headline
        if let landed = fetch.landed { content.userInfo = ["album": landed] }
        if let cover = Self.coverCopy(fetch.id) { content.attachments = [cover] }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: fetch.id, content: content, trigger: nil)) { error in
            if let error { AppLogger.shared.log("⬇️ Arrival notice refused: \(error.localizedDescription)") }
        }
    }

    /// A copy: the system moves the file it is handed.
    private static func coverCopy(_ id: String) -> UNNotificationAttachment? {
        guard let cover = NowPlayingSnapshot.fetchCoverURL(id) else { return nil }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        guard (try? FileManager.default.copyItem(at: cover, to: copy)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: id, url: copy)
    }

    /// Its album, or the list of requests when it has none to show.
    func open(_ info: [AnyHashable: Any]) {
        guard let album = info["album"] as? String else {
            DownloadManager.shared.listAsked = true
            return
        }
        AudioPlayer.shared.isShowingNowPlaying = false
        AudioPlayer.shared.pendingAlbumId = album
    }

    // MARK: Waking up

    // ponytail: four fixed looks, an hour in all; past that the news waits for Aura to be
    // opened. A push from the server would be the real answer.
    private static let looks: [TimeInterval] = [5, 15, 30, 60].map { $0 * 60 }
    private static let prefix = "\(Bundle.main.bundleIdentifier ?? "com.adrbn.aura").arrivals."
    /// iOS allows about thirty seconds.
    private static let awake: TimeInterval = 20

    private var sessions: [String: URLSession] = [:]
    private var handlers: [String: () -> Void] = [:]

    static func owns(_ identifier: String) -> Bool { identifier.hasPrefix(prefix) }

    /// One session a look: iOS wakes the app once all of a session's transfers are over.
    private func session(_ identifier: String) -> URLSession {
        if let session = sessions[identifier] { return session }
        let config = URLSessionConfiguration.background(withIdentifier: identifier)
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        config.timeoutIntervalForResource = 2 * 3600
        let session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        sessions[identifier] = session
        return session
    }

    /// Called while Aura is still in front: iOS holds back transfers asked for from behind.
    func plan() {
        guard let server = ServerManager.shared.currentServer,
              // Any answer will do, a refusal included: no sign-in goes with it.
              let url = URL(string: server.baseURL + "/rest/ping.view") else { return }
        for (index, delay) in Self.looks.enumerated() {
            let session = self.session(Self.prefix + "\(index)")
            session.getAllTasks { tasks in
                tasks.forEach { $0.cancel() }
                let task = session.downloadTask(with: ServerHeaders.request(url, server: server))
                task.earliestBeginDate = Date().addingTimeInterval(delay)
                task.resume()
            }
        }
    }

    func cancel() {
        for index in Self.looks.indices {
            session(Self.prefix + "\(index)").getAllTasks { $0.forEach { $0.cancel() } }
        }
    }

    func woken(_ identifier: String, done: @escaping () -> Void) {
        handlers[identifier] = done
        _ = session(identifier)
    }
}

extension ArrivalNotice: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let identifier = session.configuration.identifier ?? ""
        Task { @MainActor in
            await ReleaseFetcher.shared.look(for: Self.awake)
            handlers.removeValue(forKey: identifier)?()
        }
    }
}
#endif
