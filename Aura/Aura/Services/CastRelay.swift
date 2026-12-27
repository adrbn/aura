#if os(iOS)
import Foundation
import Network

/// Serves a server's songs and covers to a Cast speaker from this iPhone, on the Wi-Fi.
///
/// A speaker fetches what it plays itself, and can't reach a server behind Tailscale, on
/// localhost or under a .local name: this iPhone can, so the speaker asks it instead and
/// it passes the server's answer through, ranges included so seeking still works. Each
/// address is an unguessable token, and the server's credentials never leave the phone.
final class CastRelay {
    static let shared = CastRelay()

    private var listener: NWListener?
    private var port: NWEndpoint.Port?
    private var routes: [String: URL] = [:]
    private var tasks: [ObjectIdentifier: Upstream] = [:]
    private let queue = DispatchQueue(label: "aura.cast.relay")

    private init() {}

    /// An address on this iPhone the speaker can fetch `url` from, or nil off Wi-Fi.
    func address(for url: URL) -> URL? {
        queue.sync {
            guard let host = Self.wifiAddress(), let port = startIfNeeded() else { return nil }
            let token = UUID().uuidString
            routes[token] = url
            return URL(string: "http://\(host):\(port.rawValue)/\(token)")
        }
    }

    func stop() {
        queue.sync {
            listener?.cancel(); listener = nil; port = nil
            routes = [:]
            tasks.values.forEach { $0.cancel() }
            tasks = [:]
        }
    }

    /// Whether the speaker can't fetch from `url` by itself: a Tailscale, loopback or .local host.
    static func needsRelay(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        if host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".ts.net") { return true }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        return parts[0] == 127 || (parts[0] == 100 && (64...127).contains(parts[1]))
    }

    // MARK: - Listener

    private func startIfNeeded() -> NWEndpoint.Port? {
        if let port { return port }
        guard let listener = try? NWListener(using: .tcp) else { return nil }
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            if case .ready = state { ready.signal() }
            if case .failed = state { ready.signal() }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.start(queue: DispatchQueue(label: "aura.cast.listener"))
        _ = ready.wait(timeout: .now() + 2)
        guard let port = listener.port else { listener.cancel(); return nil }
        self.listener = listener
        self.port = port
        return port
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        readRequest(connection, buffer: Data())
    }

    private func readRequest(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, done, error in
            guard let self else { return }
            let buffer = buffer + (data ?? Data())
            guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else {
                if done || error != nil || buffer.count > 65_536 { connection.cancel() } else { self.readRequest(connection, buffer: buffer) }
                return
            }
            let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            let parts = head.first?.split(separator: " ") ?? []
            guard parts.count >= 2, parts[0] == "GET" || parts[0] == "HEAD",
                  let target = self.routes[String(parts[1].dropFirst())] else {
                self.reply(connection, "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                return
            }
            var request = URLRequest(url: target)
            if let range = head.first(where: { $0.lowercased().hasPrefix("range:") }) {
                request.setValue(range.dropFirst(6).trimmingCharacters(in: .whitespaces), forHTTPHeaderField: "Range")
            }
            request.httpMethod = String(parts[0])
            let upstream = Upstream(connection: connection) { [weak self, id = ObjectIdentifier(connection)] in
                self?.queue.async { self?.tasks[id] = nil }
            }
            self.tasks[ObjectIdentifier(connection)] = upstream
            upstream.start(request)
        }
    }

    private func reply(_ connection: NWConnection, _ text: String) {
        connection.send(content: Data(text.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }

    // MARK: - Wi-Fi address

    /// This iPhone's IPv4 address on the Wi-Fi.
    private static func wifiAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            guard String(cString: entry.ifa_name) == "en0",
                  let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                return String(cString: host)
            }
        }
        return nil
    }
}

/// One request passed through: the server's status and headers, then its bytes as they come.
private final class Upstream: NSObject, URLSessionDataDelegate {
    private let connection: NWConnection
    private let finished: () -> Void
    private var session: URLSession?

    init(connection: NWConnection, finished: @escaping () -> Void) {
        self.connection = connection
        self.finished = finished
    }

    func start(_ request: URLRequest) {
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        self.session = session
        session.dataTask(with: request).resume()
        connection.stateUpdateHandler = { [weak self] state in
            if case .cancelled = state { self?.cancel() }
            if case .failed = state { self?.cancel() }
        }
    }

    func cancel() {
        session?.invalidateAndCancel(); session = nil
        connection.cancel()
        finished()
    }

    /// A pinned server certificate or a client certificate, as everywhere else in the app.
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let (disposition, credential) = ServerTrust.answer(challenge)
        completionHandler(disposition, credential)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else { completionHandler(.cancel); return }
        var head = "HTTP/1.1 \(http.statusCode) \(HTTPURLResponse.localizedString(forStatusCode: http.statusCode))\r\n"
        for name in ["Content-Type", "Content-Length", "Content-Range", "Accept-Ranges"] {
            if let value = http.value(forHTTPHeaderField: name) { head += "\(name): \(value)\r\n" }
        }
        head += "Access-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8), completion: .idempotent)
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        connection.send(content: data, completion: .idempotent)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        connection.send(content: nil, isComplete: true, completion: .contentProcessed { [weak self] _ in
            self?.connection.cancel()
            self?.finished()
        })
        session.finishTasksAndInvalidate()
    }
}
#endif
