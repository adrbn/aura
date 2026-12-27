import SwiftUI

// MARK: - Podcasts

/// The shows subscribed to, as a grid of their artwork; the bar's search finds new ones in
/// Apple's directory, and a feed's own address adds any other. The feeds are read by the
/// app itself, refreshed each time the page opens and on a pull.
struct PodcastsView: View {
    @State private var store = PodcastStore.shared
    @State private var query = ""
    @State private var searchOpen = false
    @State private var results: [Podcast] = []
    @State private var searching = false
    @State private var showAddURL = false
    @State private var feedAddress = ""

    private var columns: Int { BottomChrome.isPad ? 4 : max(2, Int(PlatformScreen.contentWidth / 190)) }
    private var cellSide: CGFloat {
        (PlatformScreen.contentWidth - 32 - 12 * CGFloat(columns - 1)) / CGFloat(columns)
    }

    var body: some View {
        List {
            ListPageHeader(Text("Podcasts")) {
                PodcastPill(title: "Add by URL", symbol: "link") { showAddURL = true }
            }
            .listHeaderRow()

            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                searchResults
            } else if store.subscriptions.isEmpty {
                Text("Search for a show, or add one by its feed address.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.top, 24)
                    .clearRow()
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(cellSide), spacing: 12), count: columns),
                          alignment: .leading, spacing: 18) {
                    ForEach(store.subscriptions) { podcast in
                        NavigationLink(value: podcast.header) { cell(podcast) }
                            .buttonStyle(.plain)
                            .scrollEnter()
                    }
                }
                .padding(.horizontal, 16)
                .clearRow()
            }
            ListEndSpacer()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .tabRootCanvas()
        .scrollIndicators(.hidden)
        .followsFetchCard()
        .listPageBar(Text("Podcasts"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                BarSearchField(text: $query, open: $searchOpen, prompt: "Search podcasts")
            }
        }
        .auraSettledNavigationDestination(for: Podcast.self) { PodcastDetailView(page: $0) }
        .task { await store.refreshAll() }
        .refreshable { await store.refreshAll(force: true) }
        .task(id: query) { await search() }
        .alert("Add by URL", isPresented: $showAddURL) {
            TextField("Feed URL", text: $feedAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            Button("Add") { add(feedAddress) }
            Button("Cancel", role: .cancel) { feedAddress = "" }
        } message: {
            Text("The address of the show's RSS feed.")
        }
    }

    private func cell(_ podcast: Podcast) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverArtImage(coverArt: podcast.artworkURL, size: cellSide, cornerRadius: 10,
                          placeholderName: podcast.title)
            Text(podcast.title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: cellSide, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var searchResults: some View {
        if searching && results.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 24)
                .clearRow()
        } else if results.isEmpty {
            Text("No podcasts found")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.top, 24)
                .clearRow()
        } else {
            ForEach(results) { podcast in
                NavigationLink(value: podcast.header) {
                    HStack(spacing: 12) {
                        CoverArtImage(coverArt: podcast.artworkURL, size: 56 * Pad.scale, cornerRadius: 6,
                                      placeholderName: podcast.title)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(podcast.title)
                                .font(.subheadline.weight(.medium))
                                .fixedSize(horizontal: false, vertical: true)
                            if let author = podcast.author {
                                Text(author)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .scrollEnter()
                .listRowBackground(Color.clear)
            }
        }
    }

    private func search() async {
        let term = query.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty else { results = []; return }
        // Typing: wait for a pause before asking.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        searching = true
        defer { searching = false }
        do {
            let found = try await PodcastStore.search(term)
            guard !Task.isCancelled else { return }
            results = found
        } catch {
            guard !Task.isCancelled else { return }
            AppLogger.shared.log("🎙 Podcast search failed: \(error.localizedDescription)")
            results = []
        }
    }

    private func add(_ address: String) {
        var feed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        feedAddress = ""
        guard !feed.isEmpty else { return }
        if !feed.contains("://") { feed = "https://" + feed }
        Task {
            do {
                let podcast = try await PodcastStore.fetch(feed)
                store.subscribe(podcast)
                ToastManager.shared.show(String(localized: "Subscribed to \(podcast.title)"))
            } catch {
                ToastManager.shared.show(error.localizedDescription, icon: "exclamationmark.triangle.fill")
            }
        }
    }
}

// MARK: - A podcast

/// A show: its artwork and name, Subscribe or Unsubscribe, and its episodes newest first.
/// A tap plays an episode from where it was left.
struct PodcastDetailView: View {
    @State private var store = PodcastStore.shared
    @State private var podcast: Podcast
    @State private var loading = false
    @State private var loadFailed = false

    init(page: Podcast) {
        _podcast = State(initialValue: PodcastStore.shared.subscription(page.feedURL) ?? page)
    }

    var body: some View {
        List {
            CoverArtImage(coverArt: podcast.artworkURL, size: 180 * Pad.scale, cornerRadius: 12,
                          placeholderName: podcast.title)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .scrollEnter()
                .clearRow()
            ListPageHeader(Text(verbatim: podcast.title), count: podcast.author) {
                if store.isSubscribed(podcast.feedURL) {
                    PodcastPill(title: "Unsubscribe", symbol: "checkmark") { store.unsubscribe(podcast) }
                } else {
                    PodcastPill(title: "Subscribe", symbol: "plus") { store.subscribe(podcast) }
                }
            }
            .listHeaderRow()

            if podcast.episodes.isEmpty {
                Group {
                    if loading {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if loadFailed {
                        Text("Couldn't load this podcast")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                    }
                }
                .padding(.top, 16)
                .clearRow()
            }
            ForEach(podcast.episodes) { episode in
                PodcastEpisodeRow(episode: episode, podcast: podcast)
                    .scrollEnter()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }
            ListEndSpacer()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .tabRootCanvas()
        .scrollIndicators(.hidden)
        .followsFetchCard()
        .listPageBar(Text(verbatim: podcast.title))
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            podcast = try await store.refresh(podcast.feedURL)
            loadFailed = false
        } catch {
            AppLogger.shared.log("🎙 Podcast feed failed for \(podcast.feedURL): \(error.localizedDescription)")
            loadFailed = true
        }
    }
}

/// An episode: its title, the day it came out and its length (or what's left of it), a bar
/// for how far it's been heard, and its download.
private struct PodcastEpisodeRow: View {
    let episode: PodcastEpisode
    let podcast: Podcast
    @State private var store = PodcastStore.shared
    @Environment(AudioPlayer.self) private var player
    @Environment(\.appAccentColor) private var accentColor

    var body: some View {
        let played = store.isPlayed(episode)
        let isCurrent = player.currentSong?.id == PodcastStore.songId(episode)
        HStack(alignment: .center, spacing: 12) {
            Button { store.play(episode, of: podcast) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(episode.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(isCurrent ? accentColor : played ? .secondary : .primary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        if let date = episode.date {
                            Text(date.formatted(.dateTime.day().month(.abbreviated).year()))
                        }
                        if played {
                            Text("Played")
                        } else if let line = lengthLine {
                            Text(line)
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    if let progress = store.progress(episode) {
                        ProgressView(value: progress)
                            .tint(.primary)
                            .frame(maxWidth: 120)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Double tap to play")
            downloadButton
        }
        .contextMenu {
            if played {
                Button("Mark as Unplayed", systemImage: "circle") { store.setPlayed(episode, false) }
            } else {
                Button("Mark as Played", systemImage: "checkmark.circle") { store.setPlayed(episode, true) }
            }
            if store.localFile(episode) != nil {
                Button("Remove Download", systemImage: "trash", role: .destructive) { store.deleteDownload(episode) }
            }
        }
    }

    /// The episode's length, or what's left of it once started.
    private var lengthLine: String? {
        guard let duration = episode.duration else { return nil }
        let left = store.progress(episode).map { Int(Double(duration) * (1 - $0)) }
        let text = Duration.seconds(max(left ?? duration, 60))
            .formatted(.units(allowed: [.hours, .minutes], width: .narrow))
        return left == nil ? text : String(localized: "\(text) left")
    }

    @ViewBuilder
    private var downloadButton: some View {
        if store.downloading.contains(episode.id) {
            ProgressView().frame(width: 32, height: 32)
        } else if store.localFile(episode) != nil {
            Image(systemName: "arrow.down.circle.fill")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .accessibilityLabel("Downloaded")
        } else {
            Button { store.download(episode) } label: {
                Image(systemName: "arrow.down.circle")
                    .font(.title3)
                    .foregroundStyle(.primary)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Download")
        }
    }
}

/// A page's secondary button: neutral, not the accent, as the list chips are.
private struct PodcastPill: View {
    let title: LocalizedStringKey
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(Color.primary.opacity(0.1), in: Capsule())
        }
        .buttonStyle(.borderless)
    }
}
