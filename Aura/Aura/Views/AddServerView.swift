import SwiftUI

struct AddServerView: View {
    @Environment(ServerManager.self) private var serverManager
    @Environment(\.dismiss) private var dismiss

    @State private var url = ""
    @State private var username = ""
    @State private var password = ""
    @State private var friendlyName = ""
    @State private var headers = ""
    @State private var useAPIKey = false
    @State private var isTesting = false
    @State private var error: String?
    /// A certificate the system refused, offered to the user to trust (issue 63).
    @State private var refusedCertificate: RefusedCertificate?
    /// The certificate the user chose to trust, saved with the server once it signs in.
    @State private var trustedCertificate: String?
    /// A client certificate (mutual TLS) imported for this server, saved with it once it signs in.
    @State private var clientCertificate: ClientCertificate?

    private var formValid: Bool {
        !url.isEmpty && (useAPIKey || !username.isEmpty) && !password.isEmpty && !friendlyName.isEmpty
    }

    private var isInsecureURL: Bool {
        url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("http://")
    }

    var body: some View {
        NavigationStack {
            Form {
                SettingsPageTitle("Add New Server")
                Section {
                    TextField("http:// example.com:4533", text: $url)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Toggle("Use API Key", isOn: $useAPIKey)
                    if !useAPIKey {
                        TextField("Username", text: $username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    SecureField(LocalizedStringKey(useAPIKey ? "API Key" : "Password"), text: $password)
                    TextField("Server Name (required)", text: $friendlyName)
                        .autocorrectionDisabled()
                } footer: {
                    if useAPIKey {
                        Text("For servers that hand out OpenSubsonic API keys, such as Navidrome 0.65 or later.")
                    }
                }

                Section {
                    TextField("Name: value, one per line", text: $headers, axis: .vertical)
                        .lineLimit(1...6)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.callout.monospaced())
                } header: {
                    Text("Custom Headers")
                } footer: {
                    Text("Optional. Sent with every request to this server, for a reverse proxy or a sign-in gateway in front of it.")
                }

                ClientCertificateSection(certificate: clientCertificate) { imported in
                    clientCertificate = imported
                } onRemove: {
                    discardClientCertificate()
                }

                if isInsecureURL {
                    Section {
                        Label {
                            Text("This server uses an unencrypted (HTTP) connection — your password and music are sent in the clear. Use HTTPS when possible.")
                        } icon: {
                            Image(systemName: "lock.open.fill").foregroundStyle(.orange)
                        }
                        .font(.caption)
                    }
                }

                if isTesting {
                    Section {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Testing connection…")
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let error = error {
                    Section {
                        Label {
                            Text(error)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                        }
                        .font(.callout)
                    }
                }
            }
            .auraSheet()
            .auraSettingsRowHeight()
            .trustCertificateAlert($refusedCertificate) { fingerprint in
                trustedCertificate = fingerprint
                Task { await addServer() }
            }
            // A certificate trusted for one address is no answer for another.
            .onChange(of: url) { trustedCertificate = nil }
            .settingsPageBar("Add New Server")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { discardClientCertificate(); dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { Task { await addServer() } }
                        .disabled(!formValid || isTesting)
                }
            }
        }
    }

    private func addServer() async {
        isTesting = true
        error = nil
        var serverURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !serverURL.hasPrefix("http://") && !serverURL.hasPrefix("https://") {
            serverURL = "https://\(serverURL)"
        }
        // Validate: only http/https with a real host (rejects file://, javascript:, garbage).
        guard let comps = URLComponents(string: serverURL),
              let scheme = comps.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = comps.host, !host.isEmpty else {
            await MainActor.run {
                error = String(localized: "Enter a valid server address (e.g. https://music.example.com)")
                isTesting = false
            }
            return
        }
        let name = friendlyName.trimmingCharacters(in: .whitespacesAndNewlines)
        var server = ServerConfig(url: serverURL, username: useAPIKey ? "" : username, password: password, friendlyName: name)
        server.headers = ServerHeaders.parse(headers)
        server.useAPIKey = useAPIKey
        server.trustedCertificate = trustedCertificate
        server.clientCertificate = clientCertificate
        ServerTrust.allow(server)

        do {
            let ok = try await withThrowingTaskGroup(of: Bool.self) { group in
                group.addTask {
                    try await SubsonicClient.shared.ping(server: server)
                }
                group.addTask {
                    try await Task.sleep(for: .seconds(10))
                    throw ConnectionError.timeout
                }
                let result = try await group.next()!
                group.cancelAll()
                return result
            }
            if ok {
                let server = await SubsonicClient.shared.withKeyOwner(server)
                await MainActor.run { serverManager.addServer(server); dismiss() }
            } else {
                await MainActor.run {
                    error = String(localized: "Server rejected the connection — check your credentials")
                    isTesting = false
                }
            }
        } catch is ConnectionError {
            await MainActor.run {
                error = String(localized: "Connection timed out — is the server address correct and reachable?")
                isTesting = false
            }
        } catch let urlError as URLError {
            await MainActor.run {
                self.error = Self.friendlyMessage(for: urlError)
                isTesting = false
                refusedCertificate = ServerTrust.refusedCertificate(in: urlError)
                    .map { RefusedCertificate(host: host, fingerprint: $0) }
            }
        } catch {
            await MainActor.run {
                self.error = String(localized: "Connection failed: \(error.localizedDescription)")
                isTesting = false
            }
        }
    }

    /// Drops the imported certificate from the Keychain, unless a saved server shares it.
    private func discardClientCertificate() {
        if let clientCertificate { serverManager.forgetIfUnused(clientCertificate) }
        clientCertificate = nil
    }

    private static func friendlyMessage(for error: URLError) -> String {
        if let message = ClientCertificate.message(for: error) { return message }
        switch error.code {
        case .notConnectedToInternet:
            return String(localized: "No internet connection")
        case .cannotFindHost:
            return String(localized: "Server not found — check the address")
        case .cannotConnectToHost:
            return String(localized: "Cannot reach server — is it running?")
        case .timedOut:
            return String(localized: "Connection timed out — is the server address correct and reachable?")
        case .secureConnectionFailed:
            return String(localized: "SSL/TLS error — try using http:// instead of https://")
        case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
            return String(localized: "Server certificate is not trusted — try using http://")
        default:
            return String(localized: "Connection failed: \(error.localizedDescription)")
        }
    }
}

private enum ConnectionError: Error {
    case timeout
}

/// A certificate the system refused at sign-in, and the server that presented it.
struct RefusedCertificate {
    let host: String
    let fingerprint: String
}

extension View {
    /// Asks whether to trust a certificate the system refused, naming the server and the
    /// certificate's fingerprint so the user can check it against their own. Shared by
    /// Add Server and onboarding, the two places a server is first signed in to.
    func trustCertificateAlert(_ certificate: Binding<RefusedCertificate?>,
                               onTrust: @escaping (String) -> Void) -> some View {
        alert("Trust This Certificate?",
              isPresented: Binding(get: { certificate.wrappedValue != nil },
                                   set: { if !$0 { certificate.wrappedValue = nil } }),
              presenting: certificate.wrappedValue) { refused in
            Button("Trust This Certificate") { onTrust(refused.fingerprint) }
            Button("Cancel", role: .cancel) {}
        } message: { refused in
            Text("\(refused.host) uses a certificate your device doesn't trust, such as a self-signed one. Trust it only if this is your own server: Aura will then accept this exact certificate from it, and no other.\n\nSHA-256: \(refused.fingerprint)")
        }
    }
}
