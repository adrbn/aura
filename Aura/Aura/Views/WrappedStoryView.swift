#if os(iOS)
import SwiftUI
import AVFoundation

/// Wrapped told one screen at a time, full screen: tap the right side for the next, the
/// left for the one before, hold to pause, swipe down to close. Some screens wait for a
/// move of their own (a guess, a game, a photo to rub, cards to turn, a letter); the last is the
/// picture to share.
struct WrappedStoryView: View {
    /// Kept as they were when the story opened: a refresh landing behind it must not add,
    /// drop or reorder slides while they are being watched.
    @State private var stats: ListeningStats
    @State private var habits: ListeningHabits?
    /// Another period or source, in the top bar, when there is one to pick.
    var menu: AnyView?
    /// The last slide's way to the year as a playlist: saved on the server if need be, then opened.
    var onPlaylist: () async -> Void

    init(stats: ListeningStats, habits: ListeningHabits?, menu: AnyView? = nil,
         onPlaylist: @escaping () async -> Void = {}) {
        _stats = State(initialValue: stats)
        _habits = State(initialValue: habits)
        self.menu = menu
        self.onPlaylist = onPlaylist
    }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccentColor) private var accent

    @State private var index = 0
    /// Where the bar restarts from, and a count that tells it to: the bar keeps its own
    /// progress, so its twenty ticks a second redraw the bar alone, not every slide.
    @State private var restartAt: Double = 0
    @State private var restartID = 0
    @State private var paused = false
    /// A finger held on the story; let go, it runs again, however short the touch was.
    @GestureState private var holding = false
    @State private var dragY: CGFloat = 0
    @State private var images: [String: UIImage] = [:]
    @State private var shareImage: Image?
    @State private var shareFormat: WrappedSummaryCard.Format = .story
    @State private var shareTint: Color?
    @State private var sharingAura: AuraPrint?
    /// The game played, the photo developed, the cards turned, the letter opened: those
    /// slides wait for it.
    @State private var revealed = false
    @State private var burst = 0
    @State private var playingSong: Int?
    @State private var shownYear = 0
    @State private var music = WrappedMusic()
    @State private var muted = false
    /// A song from the top album, so the album slide plays that album.
    @State private var albumSongId: String?
    @State private var risingSongId: String?
    /// The month tapped on the months slide, whose song plays.
    @State private var pickedMonth: Int?
    @State private var pickedHour: Int?
    @State private var pickedAlbum: Int?
    /// The artist or song a tap is playing, lit where it was tapped.
    @State private var playingName: String?
    @State private var auraTouch: CGPoint?
    @State private var showMinutes = false
    @State private var openingPlaylist = false
    /// Touched: the slide waits for the listener to move on.
    @State private var interacted = false
    @State private var extras = WrappedExtras()
    @State private var lastStep = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let slideSeconds = 6.0

    private enum Slide { case intro, chapter1, chapter2, chapter3, chapter4, guess, minutes, calendar, artist, artists, songs, race, higherLower, wall, album, discoveries, passport, era, playlists, clock, months, monthSongs, tarot, badges, aura, sentence, letter, summary }

    /// Told as a film in four parts — your hours, your people, your songs, you — each
    /// opened by a title card, and only when the part has something to show.
    private var slides: [Slide] {
        var hours: [Slide] = []
        if stats.totalMinutes > 0 {
            if timeValue >= 5 { hours.append(.guess) }
            hours.append(.minutes)
        }
        if let habits {
            hours.append(.calendar)
            if habits.favoriteHour != nil { hours.append(.clock) }
            // Three months at least, or it's a row of empty bars.
            if isYear, habits.monthCounts.filter({ $0 > 0 }).count >= 3 { hours.append(.months) }
        }

        // Each part climbs to its number one: what comes before it never shows it.
        var people: [Slide] = []
        // The game first, before any list with play counts gives it away.
        if HigherLower.pairs(count: stats.topArtists.count).count >= 2 { people.append(.higherLower) }
        if let habits, !habits.newArtists.isEmpty || !habits.comebacks.isEmpty { people.append(.discoveries) }
        // Always in the list, so slides never shift as a lookup lands; an empty one is stepped over.
        if stats.topArtists.count >= 3 { people.append(.passport) }
        if stats.topArtists.count >= 6 { people.append(.artists) }
        if !stats.topArtists.isEmpty { people.append(.artist) }
        // After the reveal, how the year got there. It needs a lead that can change.
        if isYear, let habits, habits.raceArtists.count >= 3,
           habits.monthCounts.filter({ $0 > 0 }).count >= 3 { people.append(.race) }

        var songs: [Slide] = []
        if habits?.medianYear != nil { songs.append(.era) }
        songs.append(.playlists)
        if isYear, let habits, habits.monthSongs.compactMap({ $0 }).count >= 3 { songs.append(.monthSongs) }
        if stats.topAlbums.count >= 11 { songs.append(.wall) }
        if !stats.topAlbums.isEmpty { songs.append(.album) }
        if !stats.topSongs.isEmpty { songs.append(.songs) }

        var you: [Slide] = []
        if habits != nil { you += [.tarot, .badges] }
        if !stats.topGenres.isEmpty { you.append(.aura) }
        if !stats.topArtists.isEmpty { you.append(.sentence) }

        var out: [Slide] = [.intro]
        for (card, part) in [(Slide.chapter1, hours), (.chapter2, people), (.chapter3, songs), (.chapter4, you)]
        where !part.isEmpty { out += [card] + part }
        out += [.letter, .summary]
        return out
    }

    private var tints: [Color] {
        (auraColor.map { [$0] } ?? []) + [accent, Color(red: 0.93, green: 0.30, blue: 0.45), Color(red: 0.45, green: 0.35, blue: 0.95),
         Color(red: 0.15, green: 0.65, blue: 0.75), Color(red: 0.95, green: 0.55, blue: 0.20)]
    }

    var body: some View {
        let slide = slides[index]
        ZStack {
            Color(white: 0.07).ignoresSafeArea()
            backdrop(for: slide)
            if slide == .aura { AuraGlow(hues: auraHues, touch: auraTouch).opacity(0.9).transition(.opacity) }
            // A third on the left goes back, the rest goes on.
            HStack(spacing: 0) {
                Color.clear.contentShape(Rectangle())
                    .containerRelativeFrame(.horizontal, count: 3, span: 1, spacing: 0)
                    .onTapGesture { go(-1) }
                Color.clear.contentShape(Rectangle())
                    .containerRelativeFrame(.horizontal, count: 3, span: 2, spacing: 0)
                    .onTapGesture { go(1) }
            }
            .ignoresSafeArea()
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.25)
                .updating($holding) { value, state, _ in state = value })
            // Over the tap zones; only what a slide asks to be touched takes touches.
            content(for: slide)
                .id(index)
                .transition(reduceMotion ? .opacity
                            : .asymmetric(insertion: .opacity.combined(with: .scale(scale: 1.04)),
                                          removal: .opacity.combined(with: .scale(scale: 0.96))))
                .padding(.horizontal, 28)
                // Clear of the bar on top, and a phone's column on an iPad.
                .padding(.top, 64)
                .frame(maxWidth: 520, maxHeight: .infinity)
                .frame(maxWidth: .infinity)
                .allowsHitTesting(takesTouches(slide))
            ConfettiBurst(trigger: burst).ignoresSafeArea()
            topBar.frame(maxHeight: .infinity, alignment: .top)
        }
        .preferredColorScheme(.dark)
        // Slides don't scroll: past this size the biggest text would leave the screen.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        // VoiceOver can't see the tap zones: the same moves as actions.
        .accessibilityAction(named: Text("Next")) { revealed = true; go(1) }
        .accessibilityAction(named: Text("Previous")) { go(-1) }
        // The year opened last is the one a friend's link is compared with.
        .onAppear { if isYear { AuraPrint.mine = AuraPrint(stats: stats) } }
        .offset(y: max(dragY, 0))
        .gesture(DragGesture()
            .onChanged { dragY = $0.translation.height; paused = true }
            .onEnded { value in
                if value.translation.height > 120 { dismiss() } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 1)) { dragY = 0 }
                    paused = false
                }
            })
        .task { await loadImages() }
        .task { await resolveAlbumSong() }
        .task { await resolveRisingSong() }
        // On the story, not the slide: a slide moving on must not close it.
        .sheet(item: $sharingAura) { AuraShareSheet(print: $0) }
        .task { await extras.load(stats: stats) }
        .onAppear {
            // This slide's song and the next one's only: twenty streams opened at once starved
            // each other on the server, and the story went quiet after its first slide.
            music.start()
            music.play(songId: songId(for: slides[index]))
            music.prepare(upcoming(after: index))
        }
        .onDisappear { music.stop() }
        .onChange(of: index) { _, now in
            skipIfEmpty()
            music.play(songId: songId(for: slides[now]))
            music.prepare(upcoming(after: now))
        }
        .onChange(of: extras.countries?.count) { skipIfEmpty() }
        .onChange(of: extras.playlists?.count) { skipIfEmpty() }
        .onChange(of: shareFormat) { renderShareImage() }
        .onChange(of: shareTint) { renderShareImage() }
    }

    private func go(_ step: Int) {
        let next = index + step
        // The last slide stays until closed on purpose: its background is for looking, not leaving.
        if next >= slides.count { return }
        lastStep = step
        withAnimation(.easeInOut(duration: 0.4)) { index = max(0, next) }
        restart(at: 0)
        revealed = false
        interacted = false
        playingSong = nil
        playingName = nil
        pickedAlbum = nil
        pickedHour = nil
        pickedMonth = nil
        showMinutes = false
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// The next different song along the slides, loaded while this one plays.
    private func upcoming(after i: Int) -> String? {
        let current = songId(for: slides[i])
        return slides.dropFirst(i + 1).lazy.compactMap(songId(for:)).first { $0 != current }
    }

    /// Slides that hold their timer until the listener has done their part.
    private func waits(_ slide: Slide) -> Bool {
        // The games and the cards to turn need gestures VoiceOver doesn't make.
        if UIAccessibility.isVoiceOverRunning, slide != .summary { return false }
        return switch slide {
        case .guess, .higherLower, .artist, .tarot, .letter, .era: !revealed
        // The lines take the year to draw; it waits for the listener.
        case .summary, .race: true
        default: false
        }
    }

    private func takesTouches(_ slide: Slide) -> Bool {
        switch slide {
        case .guess, .higherLower, .artist, .tarot, .letter, .era: !revealed
        case .intro, .sentence, .album, .chapter1, .chapter2, .chapter3, .chapter4: false
        default: true
        }
    }

    /// The listener played with the slide: it stays until they move on.
    private func touched() {
        interacted = true
    }

    /// One of `name`'s songs: from the top songs, else the first the server finds.
    private func playArtist(_ name: String?) {
        guard let name else { return }
        touched()
        playingName = name
        if let id = artistSong(name) { music.play(songId: id); return }
        Task {
            guard let server = ServerManager.shared.currentServer,
                  let found = try? await SubsonicClient.shared.search3(server: server, query: name, artistCount: 0,
                                                                       albumCount: 0, songCount: 10),
                  let song = (found.song ?? []).first(where: { $0.artist?.lowercased() == name.lowercased() }) ?? found.song?.first
            else { return }
            music.play(songId: song.id)
        }
    }

    /// The tapped album named, and one of its songs playing.
    private func pickAlbum(_ i: Int) {
        guard stats.topAlbums.indices.contains(i) else { return }
        touched()
        withAnimation(.snappy) { pickedAlbum = i }
        let album = stats.topAlbums[i]
        Task {
            guard let server = ServerManager.shared.currentServer else { return }
            var id = album.serverId
            if id == nil, let found = try? await SubsonicClient.shared.search3(server: server, query: "\(album.name) \(album.artist)",
                                                                                 artistCount: 0, albumCount: 5, songCount: 0) {
                id = (found.album ?? []).first { $0.name.lowercased() == album.name.lowercased() }?.id ?? found.album?.first?.id
            }
            guard let id, let full = try? await SubsonicClient.shared.getAlbum(server: server, id: id),
                  let tracks = full.song, !tracks.isEmpty, pickedAlbum == i else { return }
            let ids = Set(tracks.map(\.id))
            music.play(songId: stats.topSongs.first { $0.serverId.map(ids.contains) == true }?.serverId ?? tracks[0].id)
        }
    }

    private func restart(at value: Double) {
        restartAt = value
        restartID += 1
    }

    private func reveal(celebrate: Bool = true) {
        revealed = true
        if let id = songId(for: slides[index]) { music.play(songId: id) }
        if celebrate {
            burst += 1
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        // Opened, it stays open: the listener moves on when they have read it.
        touched()
    }

    /// The song under each slide is the one it shows, or by the artist it names. A number
    /// one waits for its reveal: playing it sooner would give it away.
    private func songId(for slide: Slide) -> String? {
        let songs = stats.topSongs
        // Never nothing: a song without a server id gives way to the next one that has one.
        func at(_ i: Int) -> String? {
            let ids = songs.compactMap(\.serverId)
            guard !ids.isEmpty else { return nil }
            if songs.indices.contains(i), let id = songs[i].serverId { return id }
            return ids[min(i, ids.count - 1)]
        }
        func by(_ rank: Int) -> String? {
            guard stats.topArtists.indices.contains(rank) else { return nil }
            return artistSong(stats.topArtists[rank].name)
        }
        switch slide {
        case .intro: return at(9)
        case .chapter1, .chapter2, .chapter3, .chapter4: return nil  // the song before carries on
        case .guess, .minutes: return at(7)
        case .calendar: return at(6)
        case .clock: return habits?.nightSong?.songId ?? at(5)
        case .months: return monthSong(pickedMonth ?? bestMonth)
        case .higherLower: return by(3) ?? at(4)
        case .discoveries: return habits?.discoverySong ?? at(4)
        case .passport:
            let names = Set(extras.countries?.first?.artists ?? [])
            return songs.first { names.contains($0.artist) && $0.serverId != nil }?.serverId
        case .artists: return by(1) ?? at(3)
        case .artist: return revealed ? by(0) : nil
        case .race, .sentence: return by(0) ?? at(0)
        case .era: return habits?.decadeSong ?? at(2)
        case .playlists: return extras.playlists?.first?.songId
        case .monthSongs: return habits?.monthSongs.last(where: { $0 != nil })??.songId ?? at(3)
        case .wall: return at(2)
        case .album: return albumSongId
        // The list counts down; the number one plays when it lands.
        case .songs: return playingSong.map(at) ?? at(1)
        case .tarot, .badges: return at(4)
        case .aura: return at(5)
        case .letter: return revealed ? (risingSongId ?? by(0)) : nil
        case .summary: return at(0)
        }
    }

    /// A song by `name` from the top songs, the most played first.
    private func artistSong(_ name: String) -> String? {
        stats.topSongs.first { $0.artist == name && $0.serverId != nil }?.serverId
    }

    private func monthSong(_ m: Int) -> String? {
        guard let habits, habits.monthSongs.indices.contains(m) else { return nil }
        return habits.monthSongs[m]?.songId
    }

    private var bestMonth: Int {
        let counts = habits?.monthCounts ?? []
        return counts.indices.max { counts[$0] < counts[$1] } ?? 0
    }

    /// A song by the artist the letter names, from the server when the top songs have none.
    private func resolveRisingSong() async {
        guard let name = habits?.risingArtist else { return }
        if let id = artistSong(name) { risingSongId = id; return }
        guard let server = ServerManager.shared.currentServer,
              let found = try? await SubsonicClient.shared.search3(server: server, query: name, artistCount: 0,
                                                                   albumCount: 0, songCount: 10) else { return }
        risingSongId = (found.song ?? []).first { $0.artist?.lowercased() == name.lowercased() }?.id
    }

    /// The album slide's song: the most played top song from that album, else its first track.
    private func resolveAlbumSong() async {
        guard let id = stats.topAlbums.first?.serverId,
              let server = ServerManager.shared.currentServer,
              let album = try? await SubsonicClient.shared.getAlbum(server: server, id: id),
              let tracks = album.song, !tracks.isEmpty else { return }
        let ids = Set(tracks.map(\.id))
        albumSongId = stats.topSongs.first { $0.serverId.map(ids.contains) == true }?.serverId ?? tracks[0].id
        if slides[index] == .album { music.play(songId: albumSongId) }
    }

    // MARK: Chrome

    private var topBar: some View {
        VStack(spacing: 12) {
            StoryProgress(count: slides.count, index: index,
                          running: !paused && !holding && !interacted && sharingAura == nil && !waits(slides[index]),
                          seconds: isChapter(slides[index]) ? 2.5 : Self.slideSeconds,
                          restartID: restartID, restartAt: restartAt) { go(1) }
            HStack(spacing: 8) {
                Image("LaunchGlyph").resizable().scaledToFit().frame(width: 18, height: 18)
                Text(verbatim: "AURA · \(stats.period.title)").font(.subheadline.weight(.bold)).kerning(1)
                Spacer()
                if let menu { menu.font(.body.weight(.semibold)).frame(width: 36, height: 36) }
                Button {
                    muted.toggle()
                    music.setMuted(muted)
                } label: {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.body.weight(.semibold)).frame(width: 36, height: 36)
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(muted ? "Unmute" : "Mute")
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 36, height: 36)
                }
                .accessibilityLabel("Close")
            }
            .foregroundStyle(.white)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func tint(for slide: Slide) -> Color {
        switch slide {
        case .intro, .summary, .guess, .minutes, .sentence: accent
        case .calendar: Color(red: 0.25, green: 0.70, blue: 0.50)
        case .artist: Color(red: 0.55, green: 0.35, blue: 0.85)
        case .songs: Color(red: 0.90, green: 0.32, blue: 0.42)
        case .chapter1, .chapter2, .chapter3, .chapter4: accent
        case .passport: Color(red: 0.20, green: 0.50, blue: 0.70)
        case .playlists: Color(red: 0.85, green: 0.35, blue: 0.60)
        case .artists, .race: Color(red: 0.55, green: 0.35, blue: 0.85)
        case .discoveries: Color(red: 0.20, green: 0.62, blue: 0.45)
        case .era: Color(red: 0.80, green: 0.45, blue: 0.25)
        case .monthSongs: Color(red: 0.15, green: 0.65, blue: 0.75)
        case .higherLower: Color(red: 0.95, green: 0.55, blue: 0.20)
        case .wall, .album: Color(red: 0.25, green: 0.55, blue: 0.85)
        case .clock: Color(red: 0.35, green: 0.40, blue: 0.90)
        case .months: Color(red: 0.15, green: 0.65, blue: 0.75)
        case .tarot: Color(red: 0.45, green: 0.25, blue: 0.65)
        case .badges: Color(red: 0.85, green: 0.60, blue: 0.15)
        case .aura: auraColor ?? accent
        case .letter: Color(red: 0.80, green: 0.30, blue: 0.30)
        }
    }

    /// The slide's colour moving under it: three lobes drifting, brighter while music plays.
    private func backdrop(for slide: Slide) -> some View {
        let tint = tint(for: slide)
        return TimelineView(.animation(paused: reduceMotion)) { context in
            let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            let d = { (phase: Double, amount: Double) in Float(sin(t * 0.45 + phase) * amount) }
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5 + d(0.4, 0.2), 0], [1, 0],
                [0, 0.5 + d(0, 0.12)], [0.5 + d(1.3, 0.18), 0.4 + d(2.1, 0.15)], [1, 0.5 + d(3.4, 0.12)],
                [0, 1], [0.5 + d(2.7, 0.2), 1], [1, 1]
            ], colors: [
                tint.opacity(0.85), tint.opacity(0.5), tint.mix(with: .white, by: 0.2).opacity(0.75),
                tint.opacity(0.25), tint.mix(with: .black, by: 0.3).opacity(0.45), tint.opacity(0.1),
                .clear, tint.opacity(0.12), .clear
            ])
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.7), value: index)
    }

    // MARK: Slides

    @ViewBuilder
    private func content(for slide: Slide) -> some View {
        switch slide {
        case .intro: intro
        case .guess:
            GuessTime(truth: timeValue,
                      question: stats.totalMinutes >= 120 ? "How many hours did you listen?" : "How many minutes did you listen?") {
                reveal(celebrate: $0)
            }
        case .minutes: minutes
        case .calendar: calendarSlide
        case .artist: artist
        case .songs: songs
        case .chapter1: chapter(1, "Your hours")
        case .chapter2: chapter(2, "Your people")
        case .chapter3: chapter(3, "Your songs")
        case .chapter4: chapter(4, "Your colours")
        case .passport:
            VStack(alignment: .leading, spacing: 22) {
                caption("Where your top artists come from").riseIn(0)
                if let countries = extras.countries {
                    PassportView(countries: countries) { playArtist($0.artists.first) }
                } else {
                    ProgressView().tint(.white).frame(maxWidth: .infinity)
                }
            }
        case .playlists: playlistsSlide
        case .artists: artistsSlide
        case .race:
            if let habits {
                VStack(spacing: 22) {
                    caption("The race for your top spot").riseIn(0)
                    RaceChart(artists: habits.raceArtists, totals: habits.raceTotals, tint: tint(for: .race)) { playArtist($0) }
                }
            }
        case .discoveries: discoveriesSlide
        case .era:
            if revealed { eraSlide } else {
                GuessTime(truth: listeningAge, question: "How old is your music?") { reveal(celebrate: $0) }
            }
        case .monthSongs: monthSongsSlide
        case .higherLower:
            HigherLower(artists: stats.topArtists) { reveal(celebrate: $0) }
        case .wall:
            VStack(spacing: 22) {
                caption(isYear ? "Your year in covers" : "Your month in covers").riseIn(0)
                // Past the top album, kept for its own slide.
                AlbumWall(images: (1..<min(16, stats.topAlbums.count)).map { images["album\($0)"] },
                          picked: pickedAlbum.map { $0 - 1 }) { pickAlbum($0 + 1) }
                Group {
                    if let a = pickedAlbum, stats.topAlbums.indices.contains(a) {
                        VStack(spacing: 2) {
                            Text(verbatim: stats.topAlbums[a].name).font(.headline).lineLimit(1)
                            Text(verbatim: stats.topAlbums[a].artist).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                        }
                    } else {
                        Text("Tap a cover to hear it").font(.subheadline).foregroundStyle(.white.opacity(0.6))
                    }
                }
                .multilineTextAlignment(.center)
                .frame(minHeight: 44)
                .contentTransition(.opacity)
            }
        case .album:
            let album = stats.topAlbums[0]
            VStack(spacing: 26) {
                caption("Your top album").riseIn(0)
                VinylReveal(image: images["album0"], size: 210)
                VStack(spacing: 4) {
                    Text(album.name).font(AppTypography.display(32, relativeTo: .title))
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6)
                    Text(album.artist).font(.headline).foregroundStyle(.white.opacity(0.7))
                }
                .riseIn(0.6)
            }
        case .clock: clockSlide
        case .months: monthsSlide
        case .tarot:
            VStack(spacing: 22) {
                caption(revealed ? (isYear ? "Your cards for the year" : "Your cards for the month") : "Turn the three cards")
                    .riseIn(0)
                TarotDraw(cards: tarotCards, tint: tint(for: .tarot)) { reveal() }
            }
        case .badges:
            VStack(spacing: 20) {
                caption("Your badges").riseIn(0)
                BadgeGrid(badges: badges, tint: tint(for: .badges)) { earned in
                    touched()
                    if earned { burst += 1 }
                }
            }
        case .aura: auraSlide
        case .sentence:
            VStack(alignment: .leading, spacing: 18) {
                caption(isYear ? "Your year in one sentence" : "Your month in one sentence").riseIn(0)
                Typewriter(text: sentence, tint: Color(red: 1, green: 0.84, blue: 0.4))
            }
        case .letter:
            VStack(spacing: 16) {
                caption(revealed ? "A letter from the future" : "A letter came for you. Tap to open it")
                LetterReveal(lines: letterLines, greeting: String(localized: "Dear listener,"),
                             highlight: habits?.risingArtist, tint: tint(for: .letter)) { reveal() }
            }
        case .summary: summary
        }
    }

    private var intro: some View {
        VStack(spacing: 18) {
            Image("LaunchGlyph").resizable().scaledToFit().frame(width: 54, height: 54)
                .riseIn(0)
            Group {
                if case .year(let year) = stats.period {
                    Text(verbatim: String(shownYear == 0 ? year - 1 : shownYear))
                        .contentTransition(.numericText(value: Double(shownYear)))
                        .task {
                            try? await Task.sleep(for: .milliseconds(700))
                            withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) { shownYear = year }
                            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                            burst += 1
                        }
                } else {
                    Text(verbatim: stats.period.coverLabel)
                }
            }
            .font(AppTypography.display(110, relativeTo: .largeTitle)).monospacedDigit()
            .minimumScaleFactor(0.4).lineLimit(1)
            Text(isYear ? "Your year in music" : "Your month in music")
                .font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                .riseIn(0.9)
            if stats.source == .device, let since = habits?.since {
                Text("Counted on this device since \(since.formatted(date: .abbreviated, time: .omitted))")
                    .font(.footnote).foregroundStyle(.white.opacity(0.6))
                    .riseIn(1.2)
            }
        }
    }

    private var minutes: some View {
        let inMinutes = showMinutes || stats.totalMinutes < 120
        return VStack(spacing: 24) {
            // A tap turns the hours into minutes, and back.
            VStack(spacing: 10) {
                Odometer(value: inMinutes ? stats.totalMinutes : stats.totalMinutes / 60, size: 84)
                    .id(inMinutes)
                Text(inMinutes ? "minutes of music" : "hours of music")
                    .font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                    .contentTransition(.opacity)
                    .riseIn(1.4)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                guard stats.totalMinutes >= 120 else { return }
                touched()
                showMinutes.toggle()
                UISelectionFeedbackGenerator().selectionChanged()
            }
            let days = stats.totalMinutes / 1440
            if days >= 1 {
                Text("That's \(days) full days of music")
                    .font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(.white.opacity(0.12), in: Capsule())
                    .riseIn(1.8)
            }
            Text("\(stats.uniqueArtists) artists · \(stats.uniqueSongs) songs")
                .font(.headline).foregroundStyle(.white.opacity(0.7))
                .riseIn(2.2)
        }
    }

    private var artist: some View {
        let artist = stats.topArtists[0]
        return VStack(spacing: 26) {
            caption(revealed ? "Your top artist" : "Rub the photo to develop it").riseIn(0)
            PolaroidReveal(image: images["artist0"], name: artist.name) { reveal() }
            Text("\(artist.plays) plays").font(.headline).foregroundStyle(.white.opacity(0.75))
                .opacity(revealed ? 1 : 0)
                .animation(.easeOut(duration: 0.5), value: revealed)
        }
    }

    /// Five down to one, the first one large; a tap on any plays it.
    private var songs: some View {
        let top = Array(stats.topSongs.prefix(5))
        return VStack(alignment: .leading, spacing: 12) {
            caption("Your top songs")
            if let first = top.first {
                Button { play(0) } label: {
                    HStack(spacing: 16) {
                        artwork(id: "song0", size: 108)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: "#1").font(AppTypography.display(36, relativeTo: .largeTitle))
                            Text(first.title).font(.title3.weight(.bold)).lineLimit(2)
                            HStack(spacing: 8) {
                                Text(first.artist).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                                if playingSong == 0, !muted { EqualizerBars() }
                            }
                            if first.plays > 0 {
                                Text("\(first.plays) plays").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .riseIn(2.3)
            }
            ForEach(Array(top.enumerated().dropFirst()), id: \.offset) { i, song in
                Button { play(i) } label: {
                    HStack(spacing: 14) {
                        Text(verbatim: "\(i + 1)").font(AppTypography.display(26, relativeTo: .title)).frame(width: 28)
                        artwork(id: "song\(i)", size: 50)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.title).font(.headline).lineLimit(1)
                            Text(song.artist).font(.subheadline).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if playingSong == i, !muted { EqualizerBars() }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .riseIn(0.9 + Double(4 - i) * 0.3)
            }
            // Six to ten, smaller: the top five keep the room.
            ForEach(Array(stats.topSongs.prefix(10).enumerated().dropFirst(5)), id: \.offset) { i, song in
                Button { play(i) } label: {
                    HStack(spacing: 10) {
                        Text(verbatim: "\(i + 1)").font(.subheadline.weight(.heavy)).frame(width: 28)
                        Text(verbatim: "\(song.title) · \(song.artist)").font(.subheadline).lineLimit(1)
                            .foregroundStyle(.white.opacity(0.8))
                        Spacer(minLength: 0)
                        if playingSong == i, !muted { EqualizerBars() }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .riseIn(0.2 + Double(9 - i) * 0.1)
            }
            Text("Tap a song to hear it").font(.footnote).foregroundStyle(.white.opacity(0.5))
                .riseIn(2.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task {
            // Ten down to two, then the number one, and its song.
            try? await Task.sleep(for: .milliseconds(2300))
            if !Task.isCancelled, playingSong == nil { play(0, byHand: false) }
        }
    }

    /// A lookup that found nothing: its slide is passed in the direction the listener was going.
    private func skipIfEmpty() {
        switch slides[index] {
        case .passport where extras.countries?.isEmpty == true,
             .playlists where extras.playlists?.isEmpty == true:
            go(lastStep < 0 && index > 0 ? -1 : 1)
        default: break
        }
    }

    private func isChapter(_ slide: Slide) -> Bool {
        [.chapter1, .chapter2, .chapter3, .chapter4].contains(slide)
    }

    /// A part's title card, like a film's.
    private func chapter(_ n: Int, _ title: LocalizedStringKey) -> some View {
        VStack(spacing: 10) {
            Text("Part \(n)").font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.7)).riseIn(0)
            Text(title).font(AppTypography.display(64, relativeTo: .largeTitle))
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6).riseIn(0.25)
        }
    }

    /// The playlists the period's plays came from most, scored by their songs' plays.
    private var playlistsSlide: some View {
        VStack(alignment: .leading, spacing: 18) {
            caption("The playlists that hold your year").riseIn(0)
            if let lists = extras.playlists {
                ForEach(Array(lists.enumerated()), id: \.element.id) { i, list in
                    Button {
                        touched()
                        playingName = list.name
                        music.play(songId: list.songId)
                    } label: {
                        HStack(spacing: 14) {
                            Text(verbatim: "\(i + 1)").font(AppTypography.display(34, relativeTo: .title)).frame(width: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: list.name).font(.title3.weight(.bold)).lineLimit(1)
                                Text("\(list.plays) plays").font(.subheadline).foregroundStyle(.white.opacity(0.65))
                            }
                            Spacer(minLength: 0)
                            if playingName == list.name, !muted { EqualizerBars() }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .riseIn(0.3 + Double(i) * 0.25)
                }
            } else {
                ProgressView().tint(.white).frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Ten artists: the first five with their photo, the rest in a line each.
    private var artistsSlide: some View {
        VStack(alignment: .leading, spacing: 10) {
            caption("Your top 10 artists").riseIn(0)
            ForEach(Array(stats.topArtists.prefix(10).enumerated()), id: \.offset) { i, a in
                let hidden = i == 0
                Button { if !hidden { playArtist(a.name) } } label: {
                    HStack(spacing: 12) {
                        Text(verbatim: "\(i + 1)").font(i < 5 ? AppTypography.display(22, relativeTo: .title) : .subheadline.weight(.heavy))
                            .frame(width: 28)
                        if i < 5 { artwork(id: "artist\(i)", circle: true, size: 44).blur(radius: hidden ? 10 : 0) }
                        Text(verbatim: hidden ? "?" : a.name).font(i < 5 ? .headline : .subheadline).lineLimit(1)
                        Spacer(minLength: 8)
                        if playingName == a.name, !muted { EqualizerBars() }
                        if !hidden {
                            Text("\(a.plays) plays").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .riseIn(0.2 + Double(9 - i) * 0.12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// New this period, back after a long silence, still here from before.
    @ViewBuilder private var discoveriesSlide: some View {
        if let habits {
            VStack(alignment: .leading, spacing: 26) {
                if !habits.newArtists.isEmpty {
                    group(title: "\(habits.newArtistCount) new artists", names: habits.newArtists, delay: 0.2)
                }
                if !habits.comebacks.isEmpty {
                    group(title: "Back after a long break", names: habits.comebacks, delay: 0.8)
                }
                if !habits.loyal.isEmpty {
                    group(title: "Still with you", names: habits.loyal, delay: 1.4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func group(title: LocalizedStringKey, names: [String], delay: Double) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(AppTypography.display(28, relativeTo: .title)).lineLimit(1).minimumScaleFactor(0.6)
            FlowLayout(spacing: 8) {
                ForEach(names.prefix(6), id: \.self) { name in
                    Button { playArtist(name) } label: {
                        Text(verbatim: name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(.white.opacity(playingName == name ? 0.32 : 0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .riseIn(delay)
    }

    /// An age from the years the songs came out: as if the music peaked when you were 18.
    @ViewBuilder private var eraSlide: some View {
        if let habits, let median = habits.medianYear {
            let age = listeningAge
            VStack(spacing: 14) {
                caption("Your listening age").riseIn(0)
                Text(verbatim: "\(age)").font(AppTypography.display(120, relativeTo: .largeTitle)).riseIn(0.5)
                Text("Your songs centre on \(String(median))").font(.title3.weight(.semibold)).riseIn(1.1)
                if let decade = habits.topDecade {
                    Text("Most played decade: the \(String(decade))s").font(.headline)
                        .foregroundStyle(.white.opacity(0.7)).riseIn(1.6)
                }
            }
            .multilineTextAlignment(.center)
        }
    }

    /// As if the music peaked when you were 18.
    private var listeningAge: Int {
        guard let median = habits?.medianYear else { return 18 }
        let year = Calendar.current.component(.year, from: stats.period.start())
        return min(99, max(12, year - median + 18))
    }

    /// One song for each month with plays, then the one played after midnight.
    @ViewBuilder private var monthSongsSlide: some View {
        if let habits {
            let symbols = Calendar.current.shortStandaloneMonthSymbols
            VStack(alignment: .leading, spacing: 7) {
                caption("A song for every month").riseIn(0).padding(.bottom, 6)
                ForEach(0..<12, id: \.self) { m in
                    if let pick = habits.monthSongs[m] {
                        Button {
                            touched()
                            playingName = pick.songId
                            music.play(songId: pick.songId)
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(verbatim: symbols[m].capitalized).font(.subheadline.weight(.heavy)).frame(width: 44, alignment: .leading)
                                Text(verbatim: "\(pick.title) · \(pick.artist)").font(.subheadline).lineLimit(1)
                                    .foregroundStyle(.white.opacity(playingName == pick.songId ? 1 : 0.85))
                                Spacer(minLength: 0)
                                if playingName == pick.songId, !muted { EqualizerBars() }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .riseIn(0.15 + Double(m) * 0.08)
                    }
                }
                if let night = habits.nightSong {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("After midnight", systemImage: "moon.stars.fill").font(.subheadline.weight(.bold))
                        Text(verbatim: "\(night.title) · \(night.artist)").font(.headline).lineLimit(1)
                    }
                    .padding(.top, 12)
                    .riseIn(1.4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func play(_ i: Int, byHand: Bool = true) {
        guard stats.topSongs.indices.contains(i) else { return }
        playingSong = i
        if byHand { touched() } else { restart(at: 0) }
        UISelectionFeedbackGenerator().selectionChanged()
        music.play(songId: stats.topSongs[i].serverId)
    }

    @ViewBuilder private var calendarSlide: some View {
        if let habits {
            VStack(spacing: 20) {
                caption(isYear ? "Your year, day by day" : "Your month, day by day").riseIn(0)
                ListeningCalendar(counts: habits.dayCounts, period: stats.period, streakStart: habits.streakStart,
                                  streak: habits.longestStreak, tint: tint(for: .calendar))
                Text("\(habits.activeDays) days with music").font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.65)).riseIn(1.4)
            }
        }
    }

    @ViewBuilder private var clockSlide: some View {
        if let habits, let hour = habits.favoriteHour {
            VStack(spacing: 18) {
                caption("Your favourite hour").riseIn(0)
                ListeningClock(hours: habits.hourCounts, favorite: hour, tint: tint(for: .clock), picked: $pickedHour)
                let shown = pickedHour ?? hour
                VStack(spacing: 4) {
                    if let date = Calendar.current.date(bySettingHour: shown, minute: 0, second: 0, of: .now) {
                        Text(date.formatted(.dateTime.hour())).font(AppTypography.display(40, relativeTo: .title))
                    }
                    if pickedHour != nil {
                        Text("\(habits.hourCounts[shown]) plays").font(.title3.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.8))
                    } else {
                        Text(verbatim: ListeningClock.persona(hour: hour)).font(.title3.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
                .contentTransition(.opacity)
                .animation(.snappy, value: shown)
                .riseIn(1.2)
                if let day = habits.favoriteWeekday { weekRow(favorite: day) }
            }
            .onChange(of: pickedHour) { touched() }
        }
    }

    @ViewBuilder private var monthsSlide: some View {
        if let habits {
            VStack(spacing: 22) {
                caption("Month by month").riseIn(0)
                MonthBars(counts: habits.monthCounts, artists: habits.monthArtists, tint: tint(for: .months)) { m in
                    touched()
                    pickedMonth = m
                    music.play(songId: monthSong(m))
                }
            }
        }
    }

    private var auraSlide: some View {
        let top = auraHues.max { $0.weight < $1.weight }?.hue ?? 0
        return VStack(spacing: 14) {
            caption(isYear ? "The colour of your year" : "The colour of your month").riseIn(0)
            Text(AuraGlow.name(for: top)).font(AppTypography.display(84, relativeTo: .largeTitle))
                .lineLimit(1).minimumScaleFactor(0.5)
                .shadow(color: .black.opacity(0.25), radius: 12)
                .riseIn(0.7)
            Text(verbatim: stats.topGenres.prefix(3).map(\.name).formatted(.list(type: .and)))
                .font(.headline).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
                .riseIn(1.3)
            Button { sharingAura = AuraPrint(stats: stats) } label: {
                Label("Share My Aura", systemImage: "sparkles")
                    .font(.headline).foregroundStyle(.black)
                    .padding(.horizontal, 26).padding(.vertical, 14)
                    .background(.white, in: Capsule())
            }
            .padding(.top, 28)
            .riseIn(1.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        // A finger draws its own light in the aura; a tap still goes on or back.
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { auraTouch = $0.location }
            .onEnded { value in
                auraTouch = nil
                guard abs(value.translation.width) < 12, abs(value.translation.height) < 12 else { return }
                go(value.location.x < UIScreen.main.bounds.width / 3 ? -1 : 1)
            })
    }

    private var auraHues: [(hue: Double, weight: Double)] { AuraGlow.hues(for: stats.topGenres) }

    private var auraColor: Color? {
        auraHues.max { $0.weight < $1.weight }.map { Color(hue: $0.hue, saturation: 0.75, brightness: 0.9) }
    }

    private var tarotCards: [TarotDraw.Card] {
        var cards = [TarotDraw.Card(symbol: "sparkles", title: stats.personality, line: stats.topGenres.first?.name ?? "")]
        if let discovery = habits?.discovery {
            cards.append(.init(symbol: "binoculars.fill", title: String(localized: "The Discovery"), line: discovery))
        } else {
            cards.append(.init(symbol: "flame.fill", title: String(localized: "The Faithful"),
                               line: String(localized: "\(habits?.longestStreak ?? 0) days in a row")))
        }
        if let top = stats.topArtists.first, stats.totalPlays > 0, top.plays * 12 >= stats.totalPlays {
            cards.append(.init(symbol: "heart.fill", title: String(localized: "The Loyal One"),
                               line: String(localized: "\(top.name) above all")))
        } else {
            cards.append(.init(symbol: "map.fill", title: String(localized: "The Explorer"),
                               line: String(localized: "\(stats.uniqueArtists) artists")))
        }
        return cards
    }

    private var badges: [BadgeGrid.Badge] {
        guard let h = habits else { return [] }
        let total = max(1, h.totalPlays)
        let scale = isYear ? 1 : 6   // a month's worth counts for a year's
        return [
            .init(symbol: "moon.stars.fill", title: "Night Owl", line: Text("\(h.nightPlays) songs after midnight"),
                  earned: h.nightPlays * 10 >= total),
            .init(symbol: "sunrise.fill", title: "Early Bird", line: Text("\(h.morningPlays) songs before 9"),
                  earned: h.morningPlays * 7 >= total),
            .init(symbol: "flame.fill", title: "Faithful", line: Text("\(h.longestStreak) days in a row"),
                  earned: h.longestStreak >= 7),
            .init(symbol: "map.fill", title: "Explorer", line: Text("\(stats.uniqueArtists) artists"),
                  earned: stats.uniqueArtists * scale >= 150),
            .init(symbol: "figure.run", title: "Marathon", line: Text("\(h.bestDayMinutes) minutes in one day"),
                  earned: h.bestDayMinutes >= 300),
            .init(symbol: "square.stack.fill", title: "Collector", line: Text("\(stats.uniqueSongs) songs"),
                  earned: stats.uniqueSongs * scale >= 600)
        ]
    }

    private var sentence: String {
        let name = stats.topArtists.first?.name ?? ""
        let plays = stats.topArtists.first?.plays ?? 0
        return isYear
            ? String(localized: "This year you played \(stats.totalPlays) songs by \(stats.uniqueArtists) artists, and \(name) was there \(plays) times.")
            : String(localized: "This month you played \(stats.totalPlays) songs by \(stats.uniqueArtists) artists, and \(name) was there \(plays) times.")
    }

    private var letterLines: [String] {
        var lines: [String] = []
        if let rising = habits?.risingArtist {
            lines.append(isYear ? String(localized: "\(rising) is rising fast. Next year might be theirs.")
                                : String(localized: "\(rising) is rising fast. Next month might be theirs."))
        }
        if let genre = stats.topGenres.first?.name {
            lines.append(String(localized: "More \(genre) is coming, I can feel it."))
        }
        lines.append(isYear ? String(localized: "See you next year.") : String(localized: "See you next month."))
        return lines
    }

    /// The week, the favourite day lit.
    private func weekRow(favorite: Int) -> some View {
        let symbols = Calendar.current.veryShortStandaloneWeekdaySymbols
        let first = Calendar.current.firstWeekday
        return HStack(spacing: 10) {
            ForEach(0..<7, id: \.self) { i in
                let day = (first - 1 + i) % 7 + 1
                Text(verbatim: symbols[day - 1])
                    .font(.subheadline.weight(.bold))
                    .frame(width: 34, height: 34)
                    .background(day == favorite ? tint(for: .clock) : .white.opacity(0.1), in: Circle())
                    .scaleEffect(day == favorite ? 1.15 : 1)
                    .riseIn(0.3 + Double(i) * 0.05)
            }
        }
    }

    private var summary: some View {
        let format = shareFormat
        let tint = shareTint ?? auraColor ?? accent
        let card = WrappedSummaryCard(stats: stats, images: images, format: format, tint: tint)
        // The card shrinks to leave room for the buttons under it, down to an SE.
        let room = (UIScreen.main.bounds.height - 410) / format.size.height
        return VStack(spacing: 14) {
            Spacer(minLength: 0)
            let scale = min(format == .square ? 0.9 : 0.8, room)
            card
                .scaleEffect(scale)
                .frame(width: format.size.width * scale, height: format.size.height * scale)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .tiltShine(cornerRadius: 18)
                .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
                .animation(.spring(response: 0.45, dampingFraction: 0.85), value: format)
                .onTapGesture {
                    let i = tints.firstIndex(of: tint) ?? -1
                    withAnimation(.snappy) { shareTint = tints[(i + 1) % tints.count] }
                    UISelectionFeedbackGenerator().selectionChanged()
                }
                .gesture(DragGesture(minimumDistance: 24).onEnded { value in
                    guard abs(value.translation.width) > 40 else { return }
                    let all = WrappedSummaryCard.Format.allCases
                    let i = all.firstIndex(of: format) ?? 0
                    shareFormat = all[(i + (value.translation.width < 0 ? 1 : all.count - 1)) % all.count]
                    UISelectionFeedbackGenerator().selectionChanged()
                })
            Text("Tap the card for another colour, swipe it for another size")
                .font(.footnote).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.center)
            Spacer(minLength: 0)
            // Sharing to compare is the point of the year's end, so it gets its own row.
            ShareLink(item: AuraPrint(stats: stats).link,
                      message: Text("Compare your music with mine")) {
                HStack(spacing: 14) {
                    Image(systemName: "person.2.fill").font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Compare With a Friend").font(.headline)
                        Text("They open your link and see how your music matches")
                            .font(.footnote).foregroundStyle(.white.opacity(0.7))
                    }
                    .lineLimit(2).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right").font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 14)
                .background(tint.opacity(0.45), in: RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.25)))
            }
            HStack(spacing: 12) {
                if let shareImage {
                    ShareLink(item: shareImage, preview: SharePreview(stats.period.title, image: shareImage)) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(.headline).foregroundStyle(.black)
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                            .background(.white, in: Capsule())
                    }
                } else {
                    ProgressView().tint(.white).frame(maxWidth: .infinity).frame(height: 50)
                }
                Button {
                    AudioPlayer.askForRatingAtGoodMoment()
                    Task {
                        openingPlaylist = true
                        await onPlaylist()
                        openingPlaylist = false
                    }
                } label: {
                    Group {
                        if openingPlaylist { ProgressView().tint(.white) }
                        else { Label("Playlist", systemImage: "music.note.list") }
                    }
                    .font(.headline).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(.white.opacity(0.16), in: Capsule())
                }
                .disabled(openingPlaylist)
            }
            .padding(.bottom, 16)
        }
    }

    private var isYear: Bool { if case .year = stats.period { true } else { false } }

    /// Hours from two on, minutes below.
    private var timeValue: Int { stats.totalMinutes >= 120 ? stats.totalMinutes / 60 : stats.totalMinutes }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
            .multilineTextAlignment(.center)
            .contentTransition(.opacity)
    }

    private func artwork(id: String, circle: Bool = false, size: CGFloat) -> some View {
        // Covers barely rounded, as Aura draws them elsewhere.
        let shape = circle ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: max(4, size * 0.03)))
        return Group {
            if let image = images[id] {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Color.white.opacity(0.08).overlay(Image(systemName: "music.note").foregroundStyle(.white.opacity(0.4)))
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
    }

    private func renderShareImage() {
        let format = shareFormat
        let renderer = ImageRenderer(content: WrappedSummaryCard(stats: stats, images: images,
                                                                format: format, tint: shareTint ?? auraColor ?? accent))
        renderer.scale = 3   // 1080 wide, a story's or a post's size
        if let ui = renderer.uiImage { shareImage = Image(uiImage: ui) }
    }

    // MARK: Pictures

    /// Loaded up front: the shared picture is drawn in one pass and can't wait for them.
    private func loadImages() async {
        var wanted: [(String, String?, String?)] = []
        for (i, a) in stats.topArtists.prefix(5).enumerated() { wanted.append(("artist\(i)", a.serverCoverArt, a.imageURL)) }
        for (i, s) in stats.topSongs.prefix(5).enumerated() { wanted.append(("song\(i)", s.coverArt, s.imageURL)) }
        for (i, a) in stats.topAlbums.prefix(16).enumerated() { wanted.append(("album\(i)", a.coverArt, a.imageURL)) }
        let size = ArtworkCache.normalizedSize(900)
        await withTaskGroup(of: (String, UIImage?).self) { group in
            for (id, cover, url) in wanted {
                group.addTask {
                    if let cover {
                        return (id, await ArtworkCache.shared.fetchImage(coverArt: cover, requestSize: size, key: "\(cover)_\(size)"))
                    }
                    if let url = url.flatMap(URL.init(string:)), let (data, _) = try? await URLSession.shared.data(from: url) {
                        return (id, UIImage(data: data))
                    }
                    return (id, nil)
                }
            }
            for await (id, image) in group { if let image { images[id] = image } }
        }
        renderShareImage()
    }
}

extension View {
    /// Rises a little and fades in, after `delay`, as its slide opens.
    func riseIn(_ delay: Double) -> some View { modifier(RiseIn(delay: delay, blur: false)) }
}

private struct RiseIn: ViewModifier {
    let delay: Double
    let blur: Bool
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion || blur ? 0 : 18)
            .scaleEffect(shown || reduceMotion || !blur ? 1 : 0.8)
            .blur(radius: shown || reduceMotion || !blur ? 0 : 18)
            .onAppear {
                withAnimation(.spring(response: blur ? 0.8 : 0.55, dampingFraction: 0.85).delay(delay)) { shown = true }
            }
    }
}

/// The songs under the slides. The slide's song and the next slide's load, a third of the
/// way in (nearer a chorus than an intro); a slide only fades its own up and the
/// rest down — and only once the new one sounds: a song stops only for the next, never for
/// silence. Holding a slide pauses the story, not the music. The music that was playing
/// waits and resumes.
@MainActor
final class WrappedMusic {
    private var players: [String: AVPlayer] = [:]
    private var currentId: String?
    private var fade: Task<Void, Never>?
    private var resumeMain = false
    private var muted = false
    private var loops: [NSObjectProtocol] = []
    /// The slide's song, kept while muted so unmuting plays the right one.
    private var wanted: String?
    private static let volume: Float = 0.8
    private static let fadeSeconds = 1.2

    /// The song loading for the slide after this one, kept through the fade.
    private var upcoming: String?

    func start() {
        if AudioPlayer.shared.isPlaying { AudioPlayer.shared.pause(); resumeMain = true }
    }

    func prepare(_ id: String?) {
        upcoming = id
        if let id { _ = player(for: id) }
    }

    /// The song's player, made the first time: from the download when there is one, else
    /// streamed; a converted stream starts at the third on the server, a file seeks there.
    private func player(for id: String) -> AVPlayer? {
        if let player = players[id] { return player }
        guard let server = ServerManager.shared.currentServer else { return nil }
        let song = LibraryIndex.shared.songs(ids: [id])[id]
        let third = (song?.duration ?? 0) > 30 ? (song?.duration ?? 0) / 3 : 0
        let item: AVPlayerItem
        var seek = third
        if let local = DownloadManager.shared.localURL(for: id) {
            item = AVPlayerItem(url: local)
        } else if let converted = AudioCacheManager.shared.streamItem(
            songId: id, server: server, bitRate: 192, songSuffix: song?.suffix,
            songContentType: song?.contentType, from: third) {
            item = converted
            seek = 0
        } else if let url = SubsonicClient.shared.streamURL(server: server, id: id, maxBitRate: 192,
                                                            songSuffix: song?.suffix, songContentType: song?.contentType) {
            item = AudioCacheManager.streamItem(url)
        } else { return nil }
        let player = AVPlayer(playerItem: item)
        player.volume = 0
        player.actionAtItemEnd = .none
        players[id] = player
        // A song that runs out starts over rather than leaving the story silent.
        let loopStart = CMTime(seconds: Double(seek), preferredTimescale: 600)
        loops.append(NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { _ in
            player.seek(to: loopStart)
            player.play()
        })
        Task {
            // Fills the buffer ahead, so the first sound comes the moment the slide asks.
            for _ in 0..<200 where item.status == .unknown { try? await Task.sleep(for: .milliseconds(50)) }
            guard item.status == .readyToPlay else { return }
            if seek > 0 { await player.seek(to: CMTime(seconds: Double(seek), preferredTimescale: 600)) }
            if player.rate == 0 { _ = await player.preroll(atRate: 1) }
        }
        return player
    }

    func play(songId: String?) {
        wanted = songId
        guard !muted, let songId, songId != currentId, let next = player(for: songId) else { return }
        AppLogger.shared.log("🎁 wrapped music → \(songId)")
        let previous = currentId
        currentId = songId
        next.play()
        fadeTo(next, fallback: previous)
    }

    /// Brings `target` up and every other player down from wherever each one is, on an
    /// ease-in-out curve; the ramp waits while `target` hasn't started making sound.
    private func fadeTo(_ target: AVPlayer?, fallback: String? = nil) {
        fade?.cancel()
        let starts = players.mapValues(\.volume)
        fade = Task { [players] in
            let steps = Int(Self.fadeSeconds * 30)
            var step = 0
            while step < steps {
                try? await Task.sleep(for: .milliseconds(33))
                if Task.isCancelled { return }
                if let target, target.timeControlStatus != .playing, target.volume == 0 {
                    // A song that can't load: the one already sounding carries on.
                    if target.currentItem?.status == .failed {
                        AppLogger.shared.log("🎁 wrapped music failed: \(target.currentItem?.error?.localizedDescription ?? "?")")
                        currentId = fallback
                        return
                    }
                    continue
                }
                step += 1
                let t = Float(step) / Float(steps)
                let eased = t * t * (3 - 2 * t)
                for (id, player) in players {
                    let from = starts[id] ?? 0
                    let to: Float = player === target ? Self.volume : 0
                    player.volume = from + (to - from) * eased
                }
            }
            // Faded out for good: closed, so only the playing song and the next one stream.
            for (id, player) in players where player !== target && id != upcoming {
                player.pause()
                player.replaceCurrentItem(with: nil)
                self.players[id] = nil
            }
        }
    }

    func setMuted(_ on: Bool) {
        muted = on
        if on { fadeTo(nil); currentId = nil } else { play(songId: wanted) }
    }

    func stop() {
        fade?.cancel()
        players.values.forEach { $0.pause() }
        players = [:]
        loops.forEach(NotificationCenter.default.removeObserver)
        loops = []
        currentId = nil
        if resumeMain { AudioPlayer.shared.play(); resumeMain = false }
    }
}

/// The bars on top, the current one filling while the slide runs.
private struct StoryProgress: View {
    let count: Int
    let index: Int
    let running: Bool
    let seconds: Double
    let restartID: Int
    let restartAt: Double
    let onEnd: () -> Void
    @State private var progress: Double = 0
    private let tick = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { i in
                GeometryReader { geo in
                    Capsule().fill(.white.opacity(0.25))
                    Capsule().fill(.white)
                        .frame(width: geo.size.width * (i < index ? 1 : i == index ? progress : 0))
                }
                .frame(height: 3)
            }
        }
        .onReceive(tick) { _ in
            guard running, progress < 1 else { return }
            progress += 0.05 / seconds
            if progress >= 1 { onEnd() }
        }
        .onChange(of: restartID) { progress = restartAt }
    }
}
#endif
