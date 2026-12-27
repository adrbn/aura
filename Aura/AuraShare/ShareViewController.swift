import UIKit
import UniformTypeIdentifiers

/// "Aura" in the share sheet of Shazam, Safari or Messages: the song shared is handed to
/// the app, which looks for it (Soulseek in the sideloaded build, the library otherwise).
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        Task { await handOver() }
    }

    private func handOver() async {
        var texts: [String] = []
        var link: URL?
        for item in extensionContext?.inputItems as? [NSExtensionItem] ?? [] {
            if let text = item.attributedContentText?.string { texts.append(text) }
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL {
                    link = url
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                          let text = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
                    texts.append(text)
                }
            }
        }
        let query = ShareQuery.make(texts: texts, link: link)
        if !query.isEmpty {
            // Kept for the app too, in case it can't be opened from here.
            UserDefaults(suiteName: Self.groupID)?.set(query, forKey: "pendingFind")
            var components = URLComponents(string: "aura://find")!
            components.queryItems = [URLQueryItem(name: "q", value: query)]
            if let url = components.url { open(url) }
        }
        extensionContext?.completeRequest(returningItems: nil)
    }

    /// The app's group: this extension's id without its ".share".
    private static var groupID: String {
        var id = Bundle.main.bundleIdentifier ?? ""
        if id.hasSuffix(".share") { id.removeLast(".share".count) }
        return "group." + id
    }

    /// Extensions have no `UIApplication.shared`: the one in the responder chain opens it.
    private func open(_ url: URL) {
        var responder: UIResponder? = self
        while let current = responder {
            if let app = current as? UIApplication {
                app.open(url, options: [:], completionHandler: nil)
                return
            }
            responder = current.next
        }
    }
}

/// The words to search for, out of what an app shares about a song.
enum ShareQuery {
    static func make(texts: [String], link: URL?) -> String {
        // Shazam sends the same line twice (as the item's text and as an attachment):
        // a text another one already holds adds nothing.
        let cleaned = texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let unique = cleaned.enumerated().filter { index, text in
            !cleaned.enumerated().contains { other, longer in
                other != index && longer.contains(text) && (longer != text || other < index)
            }
        }.map(\.element)
        var text = unique.joined(separator: " ")
        // "Title Artist, Choir & Orchestra…": the first artist is enough to find it, the rest
        // only narrows the search to nothing.
        // A comma inside a title ("Yes Sir, I Can Boogie") comes before four words are in.
        var from = text.startIndex
        while let cut = text.range(of: #"\s*(,|&|\sfeat\.?\s|\sft\.?\s)"#,
                                   options: [.regularExpression, .caseInsensitive], range: from..<text.endIndex) {
            if text[..<cut.lowerBound].split(separator: " ").count >= 5 {
                text = String(text[..<cut.lowerBound])
                break
            }
            from = cut.upperBound
        }
        // Links out: their words are ids, not the song.
        text = text.replacingOccurrences(of: #"https?://\S+"#, with: " ", options: .regularExpression)
        // "I used Shazam to discover Song by Artist." and its translations: what comes after
        // "discover" is the song.
        if let range = text.range(of: #"(?i)(discover|découvrir|entdecken|descubrir|scoprire|descobrir|ontdekken)\s+"#,
                                  options: .regularExpression) {
            text = String(text[range.upperBound...])
        }
        // "Song by Artist": the joining word would only narrow a file-name search.
        text = text.replacingOccurrences(of: #"(?i)\s(by|de|von|di|par|van|av|af)\s"#, with: " ",
                                         options: .regularExpression)
        text = text.replacingOccurrences(of: #"[\.\!\?"“”«»]"#, with: " ", options: .regularExpression)
        text = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        // Only a link: its last part names the song ("…/track/123/wide-awake").
        if text.isEmpty, let slug = link?.lastPathComponent, slug.contains("-") {
            text = slug.replacingOccurrences(of: "-", with: " ")
        }
        return text
    }
}
