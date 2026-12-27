import StoreKit
import SwiftUI
import UIKit

// MARK: - About

struct AboutView: View {
    private var accent: Color { Color.appAccent }

    /// Single source of truth for outbound links — edit here when the repo goes public.
    fileprivate enum Links {
        static let github = URL(string: "https://github.com/adrbn/aura")!
        static let appID = 6818241470
        static let review = URL(string: "https://apps.apple.com/app/id6818241470?action=write-review")!
        static let kofi = URL(string: "https://ko-fi.com/adrbn")!
        static let site = URL(string: "https://aura.adrbn.dev")!
        static let privacy = URL(string: "https://aura.adrbn.dev/privacy")!
    }

    /// The App Store's own page for Aura, opened over About from the icon.
    @State private var showStorePage = false

    /// "1.0.0 (181)" — marketing version + build, read live from the bundle (never hardcoded).
    private var versionString: String { SettingsView.appVersion }

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                SettingsPageTitle("About")
                hero
                descriptionCard
                featureCard
                supportButtons
                linksCard
                supportersCard
                footer
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .endsAboveBottomChrome()
        .scrollIndicators(.hidden)
        .scrollContentBackground(.hidden)
        .tabRootCanvas()
        .settingsPageBar("About")
    }

    // MARK: Hero

    private var hero: some View {
        VStack(spacing: 10) {
            // Use the loadable 1024px asset — NOT UIImage(named: "AppIcon"), which asserts
            // (crashes) when you try to instantiate the app-icon set directly. Mirrors Onboarding.
            if let icon = UIImage(named: "AppIconLarge") ?? Bundle.main.icon {
                Image(uiImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 104, height: 104)
                    .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 23, style: .continuous)
                            .strokeBorder(.white.opacity(0.12), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
                    // Soft accent halo — echoes the splash's aurora. As a *background* it
                    // glows behind the icon without inflating the layout box (the old ZStack
                    // was 150pt tall, leaving a dead gap under the icon). Keeps the icon
                    // tucked close to the wordmark below.
                    .background(
                        Circle()
                            .fill(accent.opacity(0.22))
                            .frame(width: 150, height: 150)
                            .blur(radius: 42)
                    )
                    .padding(.top, 24)
                    .onTapGesture { showStorePage = true }
                    .sheet(isPresented: $showStorePage) {
                        StoreProductSheet(appID: Links.appID).ignoresSafeArea()
                    }
                    .accessibilityAddTraits(.isButton)
            }

            Text("Aura")
                .font(AppTypography.display(44, relativeTo: .largeTitle))
                .foregroundStyle(.primary)

            Text("Your music. Your server.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            // Tap to copy — makes it trivial to paste the exact build into a bug report.
            Button {
                UIPasteboard.general.string = "Aura \(versionString)"
                ToastManager.shared.show(String(localized: "Version copied"), icon: "doc.on.doc")
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill").font(.caption2)
                    Text("Version \(versionString)").font(.caption.weight(.medium))
                }
                .foregroundStyle(accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(accent.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
    }

    // MARK: Description

    private var descriptionCard: some View {
        card {
            Text("Aura is a native SwiftUI client for the Navidrome or Subsonic library you host yourself. No ads, no tracking, no cloud in between.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Features

    private var featureCard: some View {
        card(padding: 4) {
            VStack(spacing: 0) {
                featureRow(icon: "swift", title: "Native & fast",
                           subtitle: "Built entirely in SwiftUI.")
                rowDivider
                featureRow(icon: "externaldrive.connected.to.line.below", title: "Your server, your rules",
                           subtitle: "Streams straight from your Navidrome / Subsonic.")
                rowDivider
                featureRow(icon: "quote.bubble", title: "Synced lyrics",
                           subtitle: "Time-synced from your server, LRCLIB as backup.")
                rowDivider
                featureRow(icon: "car.fill", title: "CarPlay",
                           subtitle: "Your mixes, playlists and albums in the car.")
                rowDivider
                featureRow(icon: "arrow.down.circle", title: "Offline downloads",
                           subtitle: "Keep your music for the road, no signal needed.")
                rowDivider
                featureRow(icon: "waveform", title: "Siri",
                           subtitle: "Ask for an artist, an album, a song or a playlist by name.")
            }
        }
    }

    // MARK: Links

    private var linksCard: some View {
        card(padding: 4) {
            VStack(spacing: 0) {
                linkRow(icon: .asset("GitHubMark"),
                        title: "Source & updates", detail: "GitHub", url: Links.github)
                rowDivider
                linkRow(icon: .symbol("globe"),
                        title: "Website", detail: "aura.adrbn.dev", url: Links.site)
                rowDivider
                linkRow(icon: .symbol("hand.raised.fill"),
                        title: "Privacy Policy", detail: nil, url: Links.privacy)
            }
        }
    }

    // MARK: Support

    /// The two asks as real buttons: a review on the App Store, a coffee on Ko-fi.
    private var supportButtons: some View {
        HStack(spacing: 10) {
            Link(destination: Links.review) {
                Label("Rate Aura", systemImage: "star.fill")
                    .foregroundStyle(.black)
                    .modifier(SupportButtonLabel(fill: accent))
            }
            Link(destination: Links.kofi) {
                Label("Support Aura", systemImage: "cup.and.saucer.fill")
                    .foregroundStyle(accent)
                    .modifier(SupportButtonLabel(fill: accent.opacity(0.15)))
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: Supporters

    private var supportersCard: some View {
        card {
            VStack(alignment: .leading, spacing: 6) {
                Label("Supporters", systemImage: "heart.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
                Text("Thank you to everyone whose coffees on Ko-fi keep Aura going.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 4) {
            Text("Crafted with care in Italy")
                .font(.caption)
                .foregroundStyle(.secondary)
            // The OFL requires the licence to travel with the software. Vavin-OFL.txt ships
            // in the bundle; this is the visible acknowledgement that goes with it.
            Text("Typeset in Vavin — SIL Open Font License 1.1")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Text("© 2026, made for people who own their music")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
    }

    // MARK: Building blocks

    private var rowDivider: some View {
        Divider()
            .overlay(Color.primary.opacity(0.06))
            .padding(.leading, 58)
    }

    private func featureRow(icon: String, title: LocalizedStringKey, subtitle: LocalizedStringKey) -> some View {
        HStack(spacing: 14) {
            iconBadge(icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }

    /// A row's glyph: an SF Symbol, or an image of the catalog for a mark the system lacks.
    private enum Glyph {
        case symbol(String)
        case asset(String)
    }

    private func linkRow(icon: Glyph, title: LocalizedStringKey, detail: String?, url: URL) -> some View {
        Link(destination: url) {
            HStack(spacing: 14) {
                switch icon {
                case .symbol(let name): iconBadge(name)
                case .asset(let name): iconBadge(image: Image(name))
                }
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                Spacer(minLength: 0)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func iconBadge(_ systemName: String) -> some View {
        iconBadge(image: Image(systemName: systemName))
    }

    private func iconBadge(image: Image) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(accent.opacity(0.15))
                .frame(width: 34, height: 34)
            image
                .resizable()
                .scaledToFit()
                .frame(width: 17, height: 17)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(accent)
        }
    }

    private func card<Content: View>(padding: CGFloat = 18, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
    }
}

private struct SupportButtonLabel: ViewModifier {
    let fill: Color
    func body(content: Content) -> some View {
        content
            .font(.body.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(fill, in: Capsule())
            .contentShape(Capsule())
    }
}

/// The App Store's product page, shown inside the app.
private struct StoreProductSheet: UIViewControllerRepresentable {
    let appID: Int
    func makeUIViewController(context: Context) -> SKStoreProductViewController {
        let store = SKStoreProductViewController()
        store.loadProduct(withParameters: [SKStoreProductParameterITunesItemIdentifier: appID])
        return store
    }
    func updateUIViewController(_ controller: SKStoreProductViewController, context: Context) {}
}

// MARK: - Support prompt

/// Asks for a coffee on Ko-fi once 50 songs have been listened to, then at most every 60
/// days, or a year later once the coffee button was tapped. App Review lets a free app point
/// to an outside payment only on the US storefront, so the App Store build asks there alone
/// and everywhere else keeps to the About page's link. Builds outside the App Store ask
/// everyone, as the Mac app does.
@MainActor @Observable final class SupportPrompt {
    static let shared = SupportPrompt()
    var isShown = false
    /// One ask per launch at most, the rating prompt included.
    var askedThisLaunch = false

    private static let nextKey = "supportPromptNext"

    func showIfDue() {
        let defaults = UserDefaults.standard
        guard !askedThisLaunch, !isShown,
              defaults.integer(forKey: "reviewPromptPlays") >= 50,
              Date() >= (defaults.object(forKey: Self.nextKey) as? Date ?? .distantPast)
        else { return }
        askedThisLaunch = true
        Task {
            #if APPSTORE_BUILD
            guard await Storefront.current?.countryCode == "USA" else { return }
            #endif
            isShown = true
        }
    }

    func postpone(days: Int) {
        UserDefaults.standard.set(Date().addingTimeInterval(Double(days) * 86_400), forKey: Self.nextKey)
    }
}

struct SupportCard: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 320

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Enjoying Aura?")
                .font(.title2.bold())
            Text("Aura is free, with no ads, no tracking and no subscription, and made by one person. Just keeping it on the App Store costs $99 a year. If it has become your music player, a coffee keeps it going.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 4) {
                Button {
                    SupportPrompt.shared.postpone(days: 365)
                    openURL(AboutView.Links.kofi)
                    dismiss()
                } label: {
                    Label("Buy a Coffee on Ko-fi", systemImage: "cup.and.saucer.fill")
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Color.appAccent, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                Button { dismiss() } label: {
                    Text("Later")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .presentationDetents([.height(height)])
        .presentationSizing(.fitted)
        .presentationBackground(Color.themeBg)
        // Counted from when it shows: a sheet that could not open does not cost two months.
        .onAppear { SupportPrompt.shared.postpone(days: 60) }
    }
}
