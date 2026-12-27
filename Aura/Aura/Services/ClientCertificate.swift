import Foundation
import Security
#if !os(tvOS)
import SwiftUI
import UniformTypeIdentifiers
#endif

/// A client certificate (mutual TLS) for a server behind a proxy that asks for one:
/// Traefik, Caddy, nginx, Authelia. The certificate and its private key live in the
/// Keychain as an identity; the server keeps only a reference to it and its name. The
/// data protection keychain on every platform, so the Mac stores it the way iOS does.
/// `ServerTrust.answer` hands it to every session that talks to that server.
struct ClientCertificate: Codable, Hashable {
    /// The Keychain's persistent reference to the identity: useless outside this device's
    /// Keychain, so it can sit in the server list beside the address.
    let reference: Data
    /// The certificate's subject, shown in the server's settings.
    let name: String

    enum ImportError: LocalizedError {
        case wrongPassword
        case unreadable
        case keychain(OSStatus)

        var errorDescription: String? {
            switch self {
            case .wrongPassword: String(localized: "That password doesn't open this certificate file.")
            case .unreadable: String(localized: "This file isn't a certificate with its private key. Export it again as a .p12 or .pfx file.")
            case .keychain(let status): String(localized: "The certificate couldn't be saved in the Keychain (error \(Int(status))).")
            }
        }
    }

    /// Opens a .p12/.pfx file and keeps its identity in the Keychain. The password only
    /// opens the file here: it is never stored.
    static func importFile(_ data: Data, password: String) throws -> ClientCertificate {
        var items: CFArray?
        let options = [kSecImportExportPassphrase as String: password,
                       kSecImportToMemoryOnly as String: true] as [String: Any]
        let status = SecPKCS12Import(data as CFData, options as CFDictionary, &items)
        if status == errSecAuthFailed || status == errSecPkcs12VerifyFailure { throw ImportError.wrongPassword }
        guard status == errSecSuccess, let first = (items as? [[String: Any]])?.first,
              let value = first[kSecImportItemIdentity as String],
              CFGetTypeID(value as CFTypeRef) == SecIdentityGetTypeID()
        else { throw ImportError.unreadable }
        let identity = value as! SecIdentity

        var certificate: SecCertificate?
        SecIdentityCopyCertificate(identity, &certificate)
        let name = certificate.flatMap { SecCertificateCopySubjectSummary($0) as String? } ?? "Certificate"

        var result: CFTypeRef?
        var added = SecItemAdd([kSecValueRef as String: identity,
                                kSecUseDataProtectionKeychain as String: true,
                                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
                                kSecReturnPersistentRef as String: true] as [String: Any] as CFDictionary, &result)
        // Already there, imported for another server or before: share that copy.
        if added == errSecDuplicateItem {
            added = SecItemCopyMatching([kSecClass as String: kSecClassIdentity,
                                         kSecUseDataProtectionKeychain as String: true,
                                         kSecValueRef as String: identity,
                                         kSecReturnPersistentRef as String: true] as [String: Any] as CFDictionary, &result)
        }
        guard added == errSecSuccess, let reference = result as? Data else { throw ImportError.keychain(added) }
        return ClientCertificate(reference: reference, name: name)
    }

    /// The identity from the Keychain, or nil once it's gone (removed, or a server list
    /// restored onto another device).
    var identity: SecIdentity? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching([kSecClass as String: kSecClassIdentity,
                                          kSecUseDataProtectionKeychain as String: true,
                                          kSecValuePersistentRef as String: reference,
                                          kSecReturnRef as String: true] as [String: Any] as CFDictionary, &result)
        guard status == errSecSuccess, let result, CFGetTypeID(result) == SecIdentityGetTypeID() else { return nil }
        return (result as! SecIdentity)
    }

    /// Deletes the certificate and its key from the Keychain. Go through
    /// `ServerManager.forgetIfUnused`, as servers can share one.
    func deleteFromKeychain() {
        SecItemDelete([kSecClass as String: kSecClassIdentity,
                       kSecUseDataProtectionKeychain as String: true,
                       kSecValuePersistentRef as String: reference] as [String: Any] as CFDictionary)
    }

    /// What to tell someone whose sign-in failed over a client certificate, else nil.
    static func message(for error: URLError) -> String? {
        switch error.code {
        case .clientCertificateRequired:
            return String(localized: "This server asks for a client certificate. Import yours under Client Certificate, then try again.")
        case .clientCertificateRejected:
            return String(localized: "The server refused the client certificate. Check that it's the one your proxy expects and that it hasn't expired.")
        default:
            return nil
        }
    }
}

#if !os(tvOS)
extension View {
    /// Picks a .p12/.pfx file, asks for its password, and hands back the certificate once
    /// it's in the Keychain. Shared by every screen that sets up or edits a server.
    func clientCertificateImporter(isPresented: Binding<Bool>,
                                   onImport: @escaping (ClientCertificate) -> Void) -> some View {
        modifier(ClientCertificateImporter(isPresented: isPresented, onImport: onImport))
    }
}

private struct ClientCertificateImporter: ViewModifier {
    @Binding var isPresented: Bool
    let onImport: (ClientCertificate) -> Void

    @State private var file: Data?
    @State private var password = ""
    @State private var failure: String?

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isPresented, allowedContentTypes: [.pkcs12]) { result in
                switch result {
                case .success(let url):
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    do {
                        file = try Data(contentsOf: url)
                        password = ""
                    } catch {
                        failure = error.localizedDescription
                    }
                case .failure(let error):
                    failure = error.localizedDescription
                }
            }
            .alert("Certificate Password",
                   isPresented: Binding(get: { file != nil }, set: { if !$0 { file = nil } })) {
                SecureField("Password", text: $password)
                Button("Import") { importFile() }
                Button("Cancel", role: .cancel) { file = nil }
            } message: {
                Text("Enter the password the certificate file was exported with.")
            }
            .alert("Certificate Not Imported",
                   isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(failure ?? "")
            }
    }

    private func importFile() {
        guard let data = file else { return }
        file = nil
        do {
            onImport(try ClientCertificate.importFile(data, password: password))
        } catch {
            failure = error.localizedDescription
        }
        password = ""
    }
}
#endif

#if os(iOS)
/// The Client Certificate section of an iOS server form: the certificate's name and a way
/// to remove it, or a way to import one.
struct ClientCertificateSection: View {
    let certificate: ClientCertificate?
    let onImport: (ClientCertificate) -> Void
    let onRemove: () -> Void

    @State private var importing = false

    var body: some View {
        Section {
            if let certificate {
                KeyStatusBanner(state: .valid, label: "\(certificate.name)")
                Button("Remove Certificate", role: .destructive) { onRemove() }
            } else {
                // On the button, not the section: a List repeats a section's modifiers on each row.
                // Bordered, not filled: optional, it mustn't outshine the form's own button.
                Button { importing = true } label: {
                    Text("Import Certificate").font(.headline).frame(maxWidth: .infinity).frame(height: 30)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .clientCertificateImporter(isPresented: $importing, onImport: onImport)
            }
        } header: {
            Text("Client Certificate")
        } footer: {
            Text("Optional. For a server behind a proxy that asks for a client certificate (mutual TLS). Import it as a .p12 or .pfx file.")
        }
    }
}
#endif
