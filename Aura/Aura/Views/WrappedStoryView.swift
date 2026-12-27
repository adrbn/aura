#if os(iOS)
import SwiftUI
import AVFoundation

/// Wrapped told one screen at a time, full screen: tap the right side for the next, the
/// left for the one before, hold to pause, swipe down to close. Some screens wait for a
/// move of their own (a guess, a quiz); the last is the picture to share. Black with the
/// accent, every reveal landing on the beat of the song playing under it.
struct WrappedStoryView: View {
    /// Kept as they were when the story opened: a refresh landing behind it must not add,
    /// drop or reorder slides while they are being watched.
    @State private var stats: ListeningStats
    @State private var habits: ListeningHabits?
    /// The same period a year before, from this phone's log, for "You, a year ago".
    private let previous: ListeningStats?
    /// Another period or source, in the top bar, when there is one to pick.
    var menu: AnyView?
    /// The last slide's way to the year as a playlist: saved on the server if need be, then opened.
    var onPlaylist: () async -> Void

    init(stats: ListeningStats, habits: ListeningHabits?, previous: ListeningStats? = nil, menu: AnyView? = nil,
         onPlaylist: @escaping () async -> Void = {}) {
        _stats = State(initialValue: stats)
        _habits = State(initialValue: habits)
        self.previous = previous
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
    @State private var shareImage: UIImage?
    @State private var shareFormat: WrappedSummaryCard.Format = .story
    @State private var shareTint: Color?
    /// The slide being photographed for sharing: the bar and its buttons step out of it.
    @State private var capturing = false
    /// A screenshot was just taken: the same slide, without the bar, offered in a sheet.
    @State private var cleanShot: CleanShot?
    /// The guess made, the quiz played: those slides wait for it.
    @State private var revealed = false
    @State private var playingSong: Int?
    @State private var shownYear = 0
    /// The covers behind the opening, once they've all loaded.
    @State private var wallCovers: [UIImage] = []
    @State private var music = WrappedMusic()
    /// Which of the first question's two artists opens the quiz.
    @State private var muted = false
    /// The bar has filled: the story waits for a tap, it never moves on by itself.
    @State private var slideDone = false
    /// For the slides whose rows play when touched: where a tap off them goes.
    @State private var storyWidth: CGFloat = 400
    @Environment(\.scenePhase) private var scenePhase
    /// A song from the top album, so the album slide plays that album.
    @State private var albumSongId: String?
    /// Songs found on the server for artists the top songs leave out, by name.
    @State private var artistSongs: [String: String] = [:]
    /// The artist or song a tap is playing, lit where it was tapped.
    @State private var playingName: String?
    @State private var openingPlaylist = false
    /// Touched: the slide waits for the listener to move on.
    @State private var interacted = false
    @State private var extras = WrappedExtras()
    @State private var lastStep = 1
    /// One beat of the song under the slide, in seconds: the reveals land on it.
    @State private var beat = 0.5
    /// The top artist's photo has opened over the whole screen.
    @State private var spotlight = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let slideSeconds = 9.0

    private enum Slide {
        case intro, firstSong, guess, minutes, quiz, clock, calendar, discoveries, confidential,
             artists, artist, genres, era, monthSongs, album, songs, lastYear, summary
    }

    /// Hours, then people, then songs, then the year before, each part climbing to its
    /// number one: what comes before it never shows it.
    private var slides: [Slide] {
        var out: [Slide] = [.intro]
        if habits?.firstPlay != nil { out.append(.firstSong) }
        if stats.totalMinutes > 0 {
            if timeValue >= 5 { out.append(.guess) }
            out.append(.minutes)
        }
        if quizQuestions.count >= 2 { out.append(.quiz) }
        if let habits {
            if habits.favoriteHour != nil { out.append(.clock) }
            out.append(.calendar)
            if !habits.newArtists.isEmpty || !habits.comebacks.isEmpty { out.append(.discoveries) }
        }
        // Always in the list, so slides never shift as the lookup lands; none found, it is stepped over.
        if stats.topArtists.count >= 3 { out.append(.confidential) }
        if stats.topArtists.count >= 2 { out.append(.artists) }
        if !stats.topArtists.isEmpty { out.append(.artist) }
        if stats.topGenres.count >= 2 { out.append(.genres) }
        if habits?.medianYear != nil { out.append(.era) }
        if isYear, let habits, habits.monthSongs.compactMap({ $0 }).count >= 3 { out.append(.monthSongs) }
        if !stats.topAlbums.isEmpty { out.append(.album) }
        if !stats.topSongs.isEmpty { out.append(.songs) }
        if let previous, previous.totalPlays >= 30 { out.append(.lastYear) }
        out.append(.summary)
        return out
    }

    var body: some View {
        let slide = slides[index]
        ZStack {
            Color(white: 0.07).ignoresSafeArea()
            backdrop
            if slide == .artist || slide == .confidential {
                ArtistSpotlight(image: images[slide == .artist ? "artist0" : "confidential"], shown: spotlight)
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
            if slide == .intro, wallCovers.count >= 4 {
                YearCoverWall(covers: wallCovers)
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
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
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .modifier(active: FocusIn(blur: 14, scale: 1.04), identity: FocusIn(blur: 0, scale: 1)),
                    removal: .modifier(active: FocusIn(blur: 10, scale: 0.96), identity: FocusIn(blur: 0, scale: 1))))
                .padding(.horizontal, 24)
                // Clear of the bar on top, and a phone's column on an iPad.
                .padding(.top, 72)
                // Room under the slide for "Tap to continue"; the summary has none, its buttons go low.
                .padding(.bottom, slide == .summary ? 8 : 34)
                .frame(maxWidth: 520, maxHeight: .infinity)
                .frame(maxWidth: .infinity)
                .allowsHitTesting(takesTouches(slide))
            if slideDone, slide != .summary, !waits(slide), !capturing {
                HStack(spacing: 6) {
                    Text("Tap to continue")
                    Image(systemName: "chevron.right")
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.55))
                .padding(.horizontal, 24).padding(.bottom, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .transition(.opacity)
                .allowsHitTesting(false)
            }
            topBar.frame(maxHeight: .infinity, alignment: .top)
        }
        .preferredColorScheme(.dark)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.userDidTakeScreenshotNotification)) { _ in
            guard !capturing, cleanShot == nil else { return }
            // On the last slide, the card itself, in the colour and size on screen.
            if slides[index] == .summary {
                renderShareImage()
                if let image = shareImage { cleanShot = CleanShot(image: image) }
                return
            }
            captureSlide { cleanShot = CleanShot(image: $0) }
        }
        .sheet(item: $cleanShot) { CleanShotSheet(image: $0.image) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { storyWidth = $0 }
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
        .environment(\.revealHaptics, true)
        .onChange(of: scenePhase) { _, phase in
            // In the background the lock screen shows the app's song, not the story's: the
            // story's stops with it and comes back with the app.
            if phase == .background { music.suspend() } else if phase == .active { music.resume() }
        }
        .task { await loadImages() }
        .task { await resolveAlbumSong() }
        .task { await extras.load(stats: stats) }
        .task(id: extras.confidential?.name) { await findArtistSongs() }
        .onAppear {
            // This slide's song and the next one's only: twenty streams opened at once starved
            // each other on the server, and the story went quiet after its first slide.
            music.start()
            playSlideSong()
            music.prepare(upcoming(after: index))
        }
        .onDisappear { music.stop() }
        .onChange(of: index) { _, now in
            skipIfEmpty()
            playSlideSong()
            music.prepare(upcoming(after: now))
        }
        .onChange(of: extras.confidentialDone) { skipIfEmpty() }
        .onChange(of: shareFormat) { renderShareImage() }
        .onChange(of: shareTint) { renderShareImage() }
    }

    private func go(_ step: Int) {
        let next = index + step
        // The last slide stays until closed on purpose: its background is for looking, not leaving.
        if next >= slides.count { return }
        lastStep = step
        withAnimation(.easeInOut(duration: 0.35)) { index = max(0, next) }
        restart(at: 0)
        revealed = false
        interacted = false
        playingSong = nil
        playingName = nil
        spotlight = false
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// The slide's song, and its tempo for the reveals: the song's own BPM when the
    /// library knows it, a steady 120 otherwise.
    private func playSlideSong() {
        let id = songId(for: slides[index])
        music.play(songId: id)
        if let id, let bpm = LibraryIndex.shared.songs(ids: [id])[id]?.bpm, (60...200).contains(bpm) {
            beat = 60 / Double(bpm)
        } else if id != nil {
            beat = 0.5
        }
    }

    /// How long a slide stays: longer where the reveals take longer to come in.
    private func slideTime(_ slide: Slide) -> Double {
        switch slide {
        case .artist: Self.slideSeconds + beats(6)
        case .songs: Self.slideSeconds + beats(9)
        default: Self.slideSeconds
        }
    }

    /// `n` beats of the song playing, in seconds.
    private func beats(_ n: Double) -> Double { reduceMotion ? 0 : n * beat }

    /// The next different song along the slides, loaded while this one plays.
    private func upcoming(after i: Int) -> String? {
        let current = songId(for: slides[i])
        return slides.dropFirst(i + 1).lazy.compactMap(songId(for:)).first { $0 != current }
    }

    /// Slides that hold their timer until the listener has done their part.
    private func waits(_ slide: Slide) -> Bool {
        // The games need gestures VoiceOver doesn't make.
        if UIAccessibility.isVoiceOverRunning, slide != .summary { return false }
        return switch slide {
        case .guess, .quiz, .era: !revealed
        case .summary: true
        default: false
        }
    }

    private func takesTouches(_ slide: Slide) -> Bool {
        switch slide {
        case .guess, .quiz, .era: !revealed
        case .summary, .songs: true
        // Everywhere else a tap means next, as in any story: a list's rows don't catch it.
        default: false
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

    private func restart(at value: Double) {
        slideDone = false
        restartAt = value
        restartID += 1
    }

    private func reveal(celebrate: Bool = true) {
        revealed = true
        // The answer shows, then the story moves on by itself; the era slide is new
        // content, so it gets its full time.
        interacted = false
        restart(at: slides[index] == .era ? 0 : 0.35)
        if let id = songId(for: slides[index]) { music.play(songId: id) }
        // The quiz sounded each answer already.
        if slides[index] != .quiz, !muted { WrappedChime.play(right: celebrate) }
        if celebrate {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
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
        case .firstSong: return playable(habits?.firstPlay?.pick.songId)
            ?? habits?.firstPlay.flatMap { artistSong($0.pick.artist) } ?? at(8)
        case .guess, .minutes: return at(7)
        // One of the first question's options, at random; until each has its song, none of
        // theirs (a song for just one would point at it).
        case .quiz: return quizPick(quizQuestions.first) ?? at(6)
        case .clock: return playable(habits?.nightSong?.songId) ?? at(5)
        case .calendar: return at(6)
        case .discoveries: return playable(habits?.discoverySong) ?? at(4)
        case .confidential: return extras.confidential.flatMap { artistSong($0.name) } ?? at(4)
        case .artists: return by(1) ?? at(3)
        // The drumroll runs over the song before; the number one plays as the photo opens.
        case .artist: return by(0) ?? at(0)
        case .era: return revealed ? (playable(habits?.oldFavorite?.pick.songId) ?? playable(habits?.decadeSong) ?? at(2)) : at(2)
        case .monthSongs: return playable(habits?.monthSongs.last(where: { $0 != nil })??.songId) ?? at(3)
        case .album: return albumSongId ?? stats.topAlbums.first.flatMap { artistSong($0.artist) }
        // The list counts down; the number one plays when it lands.
        // The number one from the start: switching from the second at its reveal cut both short.
        case .songs: return playingSong.map(at) ?? at(0)
        case .lastYear: return at(1)
        case .genres: return at(2)
        case .summary: return at(0)
        }
    }

    /// A song by one of the question's options, drawn at random: never the same rule, so
    /// the music can't tell the answer. Nil until every option has one.
    private func quizPick(_ q: WrappedQuiz.Question?) -> String? {
        guard let q else { return nil }
        let ids = q.songs.map { playable($0) }
        guard ids.count == q.options.count, ids.allSatisfy({ $0 != nil }) else { return nil }
        return ids.randomElement() ?? nil
    }

    /// Nil for a listen from ListenBrainz the library has no match for: nothing to play.
    private func playable(_ id: String?) -> String? { id?.hasPrefix("lb:") == true ? nil : id }

    /// A song by `name` from the top songs, the most played first.
    private func artistSong(_ name: String) -> String? {
        stats.topSongs.first { $0.artist == name && $0.serverId != nil }?.serverId ?? artistSongs[name]
    }

    /// A song by each artist the story names whose songs aren't among the top ones (the
    /// confidential one, mostly): without one, its slide played a top song by someone else.
    private func findArtistSongs() async {
        guard let server = ServerManager.shared.currentServer else { return }
        let names = stats.topArtists.prefix(5).map(\.name)
            + [extras.confidential?.name, stats.topAlbums.first?.artist, habits?.firstPlay?.pick.artist].compactMap { $0 }
        for name in names where artistSong(name) == nil {
            guard let found = try? await SubsonicClient.shared.search3(server: server, query: name, artistCount: 0,
                                                                       albumCount: 0, songCount: 40)
            else { continue }
            // Their most played song, a real one: the first match was an Avicii interview.
            let theirs = (found.song ?? []).filter { $0.artist?.lowercased() == name.lowercased() && ($0.duration ?? 0) >= 90 }
            let spoken = ["interview", "speech", "skit", "intro", "interlude", "commentary", "message", "talk"]
            let sung = theirs.filter { song in !spoken.contains { song.title.lowercased().contains($0) } }
            guard let song = sung.max(by: { ($0.playCount ?? 0) < ($1.playCount ?? 0) }) ?? theirs.first else { continue }
            artistSongs[name] = song.id
        }
        if [.confidential, .artists, .album, .firstSong].contains(slides[index]) { playSlideSong() }
        // The quiz's options may only now all have a song: draw one of them.
        if slides[index] == .quiz, !revealed, let id = quizPick(quizQuestions.first), music.currentId != id {
            music.play(songId: id)
        }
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

    /// A lookup that found nothing: its slide is passed in the direction the listener was going.
    private func skipIfEmpty() {
        if slides[index] == .confidential, extras.confidentialDone, extras.confidential == nil {
            go(lastStep < 0 && index > 0 ? -1 : 1)
        }
    }

    // MARK: Chrome

    private var topBar: some View {
        VStack(spacing: 12) {
            StoryProgress(count: slides.count, index: index,
                          running: !paused && !holding && !interacted && !waits(slides[index]),
                          seconds: slideTime(slides[index]),
                          restartID: restartID, restartAt: restartAt) { if !slideDone { slideDone = true } }
                .opacity(capturing ? 0 : 1)
            HStack(spacing: 8) {
                Image("LaunchGlyph").resizable().scaledToFit().frame(width: 18, height: 18)
                (Text(verbatim: "AURA ") + Text(verbatim: stats.period.title).foregroundStyle(.white.opacity(0.6))).font(.subheadline.weight(.bold)).kerning(1)
                    .lineLimit(1)
                Spacer()
                Group {
                if let menu { menu.font(.body.weight(.semibold)).frame(width: 36, height: 36) }
                // Every slide as a picture to post, just as it shows; the summary its own card below.
                if slides[index] != .summary {
                    Button { shareSlide() } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.body.weight(.semibold)).frame(width: 36, height: 36)
                    }
                    .accessibilityLabel("Share")
                }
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
                .opacity(capturing ? 0 : 1)
            }
            .foregroundStyle(.white)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    /// The screen as it is, without the bar's buttons, the hint or the progress: what the
    /// listener sees is what gets posted.
    private func shareSlide() {
        touched()
        captureSlide { StoryShare.present([$0]) }
    }

    /// The slide as it stands, photographed with the bar and its buttons stepped out.
    private func captureSlide(_ done: @escaping (UIImage) -> Void) {
        capturing = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))
            defer { capturing = false }
            guard let window = UIApplication.shared.connectedScenes
                .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
            let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            capturing = false
            done(picture)
        }
    }

    /// Living colour: the accent in three depths and a neighbouring hue, folding into each
    /// other all the time, laid out differently on every slide.
    private var backdrop: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            let w = { (phase: Double, speed: Double, amount: Double) in Float(sin(t * speed + phase) * amount) }
            MeshGradient(width: 4, height: 4, points: [
                [0, 0], [0.33 + w(0, 0.7, 0.1), 0], [0.67 + w(1, 0.6, 0.1), 0], [1, 0],
                [0, 0.33 + w(2, 0.65, 0.1)], [0.33 + w(3, 0.8, 0.14), 0.33 + w(4, 0.7, 0.13)],
                [0.67 + w(5, 0.75, 0.14), 0.33 + w(6, 0.6, 0.13)], [1, 0.33 + w(7, 0.7, 0.1)],
                [0, 0.67 + w(8, 0.6, 0.1)], [0.33 + w(9, 0.7, 0.14), 0.67 + w(10, 0.85, 0.13)],
                [0.67 + w(11, 0.65, 0.14), 0.67 + w(12, 0.75, 0.13)], [1, 0.67 + w(13, 0.7, 0.1)],
                [0, 1], [0.33 + w(14, 0.7, 0.1), 1], [0.67 + w(15, 0.6, 0.1), 1], [1, 1]
            ], colors: meshColors)
            .animation(.easeInOut(duration: 1.4), value: index)
        }
        .overlay {
            // A second light that drifts somewhere new with each slide.
            let spots: [CGPoint] = [.init(x: -0.3, y: -0.35), .init(x: 0.35, y: -0.1), .init(x: -0.25, y: 0.3),
                                    .init(x: 0.3, y: 0.4), .init(x: 0, y: -0.4), .init(x: -0.35, y: 0.05)]
            let spot = spots[index % spots.count]
            GeometryReader { geo in
                Circle().fill(accent.opacity(0.22))
                    .frame(width: geo.size.width * 1.1)
                    .blur(radius: 90)
                    .position(x: geo.size.width * (0.5 + spot.x), y: geo.size.height * (0.5 + spot.y))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 1.6), value: index)
            }
        }
        .ignoresSafeArea()
    }

    /// Sixteen colours for the backdrop: deep accent mostly, a hot patch, a hue next to
    /// it, near black where the text sits most; turned a step further on each slide.
    private var meshColors: [Color] {
        let hot = accent.mix(with: .black, by: 0.25)
        let mid = accent.mix(with: .black, by: 0.55)
        let deep = accent.mix(with: .black, by: 0.8)
        let night = Color(white: 0.06)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(accent).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let other = Color(hue: (hue + 0.08).truncatingRemainder(dividingBy: 1), saturation: saturation, brightness: brightness * 0.55)
        let base: [Color] = [mid, hot, mid, other,
                             deep, mid, other, deep,
                             night, deep, mid, night,
                             night, other, deep, night]
        let step = (index * 5) % base.count
        return Array(base[step...] + base[..<step])
    }

    // MARK: Slides

    @ViewBuilder
    private func content(for slide: Slide) -> some View {
        switch slide {
        case .intro: intro
        case .firstSong: firstSongSlide
        case .guess:
            GuessTime(truth: timeValue,
                      question: stats.totalMinutes >= 120 ? "How many hours did you listen?" : "How many minutes did you listen?",
                      unit: { $0.unitWord(stats.totalMinutes >= 120 ? .hours : .minutes) }, tint: accent) {
                reveal(celebrate: $0)
            }
        case .minutes:
            MinutesCounter(minutes: stats.totalMinutes, days: periodDays, isYear: isYear, tint: accent, beat: beat)
        case .quiz:
            WrappedQuiz(questions: quizQuestions, tint: accent, onAnswer: { right, q in
                if !muted { WrappedChime.play(right: right) }
                // Right or wrong, the answer's song plays, unless it already does.
                guard let i = q.options.firstIndex(of: q.answer), q.songs.indices.contains(i),
                      let id = q.songs[i], music.currentId != id else { return }
                music.play(songId: id)
            }, onQuestion: { q in
                // One of the options, picked at random: the wrong one every time gave it away.
                // Only when every option has one: a song for just one of them would point at it.
                guard let id = quizPick(q), music.currentId != id else { return }
                music.play(songId: id)
            }) { reveal(celebrate: $0) }
        case .clock: clockSlide
        case .calendar: calendarSlide
        case .discoveries: discoveriesSlide
        case .confidential: confidentialSlide
        case .artists: artistsSlide
        case .artist: artist
        case .era:
            if revealed { eraSlide } else {
                GuessTime(truth: listeningAge, question: "How old is your music?", unit: Self.ageUnit, tint: accent) {
                    reveal(celebrate: $0)
                }
            }
        case .monthSongs: monthSongsSlide
        case .album:
            let album = stats.topAlbums[0]
            VStack(alignment: .leading, spacing: 26) {
                Text("Your top album").font(WrappedFont.lead).riseIn(0)
                Spacer(minLength: 0)
                VinylReveal(image: images["album0"], size: 250)
                    .riseIn(0, focus: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(album.name).font(WrappedFont.title(48)).textCase(.uppercase)
                        .lineLimit(3).minimumScaleFactor(0.5)
                        .stretchIn(beats(2))
                    MarqueeText(text: album.artist.displayCredit, font: .headline, color: .white.opacity(0.7), alignment: .leading)
                    if album.plays > 0 {
                        Text("\(album.plays) plays").font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                    }
                }
                .riseIn(beats(3))
                quip(album.plays >= 50 ? "You could recite it in your sleep." : "Start to finish, more than once.", beats(5))
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .songs: songs
        case .lastYear: lastYearSlide
        case .genres: genresSlide
        case .summary: summary
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Spacer(minLength: 0)
            Text(isYear ? "Your year in music" : "Your month in music")
                .font(WrappedFont.lead)
                .riseIn(0.3)
            Group {
                if case .year(let year) = stats.period {
                    Text(verbatim: String(shownYear == 0 ? year - 1 : shownYear))
                        .contentTransition(.numericText(value: Double(shownYear)))
                        .task {
                            try? await Task.sleep(for: .milliseconds(700))
                            withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) { shownYear = year }
                            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                        }
                } else {
                    Text(verbatim: stats.period.coverLabel).textCase(.uppercase)
                }
            }
            // As big as the width allows.
            .font(WrappedFont.title(220)).monospacedDigit()
            .minimumScaleFactor(0.3).lineLimit(1)
            if stats.source == .device, let since = habits?.since {
                Text("Counted on this device since \(since.formatted(date: .abbreviated, time: .omitted))")
                    .font(.footnote).foregroundStyle(.white.opacity(0.6))
                    .riseIn(1.2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Where the period began: its very first song, and when.
    @ViewBuilder private var firstSongSlide: some View {
        if let first = habits?.firstPlay {
            VStack(alignment: .leading, spacing: 22) {
                Text(isYear ? "Your first song of the year" : "Your first song of the month")
                    .font(WrappedFont.lead).fixedSize(horizontal: false, vertical: true)
                    .riseIn(0)
                Spacer(minLength: 0)
                artwork(id: "first", size: 290)
                    .riseIn(beats(2), focus: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: first.pick.title).font(WrappedFont.title(48)).textCase(.uppercase)
                        .lineLimit(3).minimumScaleFactor(0.5)
                        .stretchIn(beats(4))
                    Text(verbatim: first.pick.artist.displayCredit).font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                    Text(first.at.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute()))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                }
                .riseIn(beats(4))
                quip(firstSongQuip(first.at), beats(6))
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The number one, built up to: the three before them, one a beat, then their photo
    /// opens over the whole screen on the downbeat, and their name lands on the next.
    private var artist: some View {
        let top = stats.topArtists[0]
        let song = stats.topSongs.first { $0.artist == top.name }
        return VStack(alignment: .leading, spacing: 0) {
            Text("One artist was with you more than any other")
                .font(WrappedFont.lead).fixedSize(horizontal: false, vertical: true)
                .opacity(spotlight ? 0 : 1)
                .animation(.easeOut(duration: 0.3), value: spotlight)
            Spacer(minLength: 0)
            if spotlight {
                VStack(alignment: .leading, spacing: 14) {
                    if let logo = images["logo0"] {
                        Image(uiImage: logo).renderingMode(.template).resizable().scaledToFit()
                            .foregroundStyle(.white)
                            .frame(maxWidth: 300, maxHeight: 110, alignment: .leading)
                            .accessibilityLabel(top.name)
                            .riseIn(beats(1))
                    } else {
                        Text(verbatim: top.name).font(WrappedFont.title(96)).textCase(.uppercase)
                            .lineLimit(3).minimumScaleFactor(0.35)
                            .shadow(color: .black.opacity(0.35), radius: 12)
                            .stretchIn(beats(1))
                    }
                    FlowLayout(spacing: 8) {
                        chip(Text("Your number one"), hot: true).riseIn(beats(2))
                        chip(Text("\(top.plays) plays")).riseIn(beats(3))
                        if top.minutes >= 60 {
                            chip(Text("\(top.minutes / 60) h together")).riseIn(beats(4))
                        }
                        if let song, song.plays > 1 {
                            chip(Text(verbatim: "« \(song.title) » × \(song.plays)")).riseIn(beats(5))
                        }
                    }
                    quip(top.minutes >= 6_000 ? "At this point, it's a relationship."
                         : top.minutes >= 1_440 ? "More than a whole day together. Inseparable." : "A favourite, and it shows.",
                         beats(6))
                }
            } else {
                Drumroll(names: stats.topArtists.dropFirst().prefix(3).reversed().map(\.name), beat: beat) {
                    withAnimation(.easeInOut(duration: 1.0)) { spotlight = true }
                    UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                }
                .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chip(_ text: Text, hot: Bool = false) -> some View {
        text.font(.subheadline.weight(.semibold)).lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .foregroundStyle(hot ? accent.onFill : Color.white)
            .background(hot ? AnyShapeStyle(accent) : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
    }

    /// Two to five, counted down: the number one keeps its own slide.
    private var artistsSlide: some View {
        let list = Array(stats.topArtists.prefix(5).enumerated().dropFirst())
        return VStack(alignment: .leading, spacing: 0) {
            Text("Your top artists").font(WrappedFont.lead).riseIn(0)
            ForEach(list.reversed(), id: \.offset) { i, a in
                Spacer(minLength: 10)
                Button { playArtist(a.name) } label: {
                    HStack(spacing: 14) {
                        Text(verbatim: "\(i + 1)").font(WrappedFont.title(52)).frame(width: 38)
                        artwork(id: "artist\(i)", circle: true, size: 78)
                        VStack(alignment: .leading, spacing: 2) {
                            MarqueeText(text: a.name, font: .title3.weight(.bold), alignment: .leading)
                            Text("\(a.plays) plays").font(.subheadline).foregroundStyle(.white.opacity(0.65))
                        }
                        Spacer(minLength: 0)
                        if playingName == a.name, !muted { EqualizerBars() }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .riseIn(beats(Double(1 + (4 - i))))
            }
            Spacer(minLength: 10)
            HStack(spacing: 14) {
                Text(verbatim: "1").font(WrappedFont.title(52)).frame(width: 38)
                Circle().fill(.white.opacity(0.1)).frame(width: 78, height: 78)
                    .overlay(Text(verbatim: "?").font(WrappedFont.title(40)))
                Text("Next slide").font(.title3.weight(.bold)).foregroundStyle(.white.opacity(0.6))
            }
            .riseIn(beats(6))
            Spacer(minLength: 10)
            quip(stats.uniqueArtists >= 1_000 ? "So many artists. Commitment issues?"
                 : stats.uniqueArtists >= 150 ? "A wide circle, and a few close friends." : "A small circle. Loyal to the end.",
                 beats(7))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The least known of the artists played most: their fans on Deezer, and your plays.
    @ViewBuilder private var confidentialSlide: some View {
        if let c = extras.confidential {
            VStack(alignment: .leading, spacing: 18) {
                Text("Your most underground artist").font(WrappedFont.lead).riseIn(0)
                Spacer(minLength: 0)
                Text(verbatim: c.name).font(WrappedFont.title(72)).textCase(.uppercase)
                    .lineLimit(2).minimumScaleFactor(0.4).stretchIn(beats(2))
                HStack(alignment: .top, spacing: 14) {
                    bigStat(c.fans.formatted(), Text("fans on Deezer")).riseIn(beats(3))
                    bigStat(c.plays.formatted(), Text("plays from you")).riseIn(beats(4))
                }
                quip(c.fans < 1_000 ? "You might be their entire fan club."
                     : c.fans < 20_000 ? "You heard them first. Make sure people know." : "You're one of the few.",
                     beats(6))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .task(id: c.name) {
                await loadConfidentialPicture(c)
                guard images["confidential"] != nil, !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 1.0)) { spotlight = true }
            }
        } else {
            ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func loadConfidentialPicture(_ c: WrappedExtras.Confidential) async {
        if let i = stats.topArtists.prefix(5).firstIndex(where: { $0.name == c.name }), let img = images["artist\(i)"] {
            images["confidential"] = img
            return
        }
        guard let url = c.picture, let (data, _) = try? await URLSession.shared.data(from: url),
              let img = UIImage(data: data) else { return }
        images["confidential"] = img
    }

    /// Five down to one, the first one large; a tap on any plays it.
    private var songs: some View {
        let top = Array(stats.topSongs.prefix(5))
        return VStack(alignment: .leading, spacing: 0) {
            Text("Your top songs").font(WrappedFont.lead)
            if let first = top.first {
                Spacer(minLength: 10)
                Button { play(0) } label: {
                    HStack(spacing: 16) {
                        artwork(id: "song0", size: 132)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: "#1").font(WrappedFont.title(40)).foregroundStyle(accent)
                            Text(first.title).font(.title3.weight(.bold)).lineLimit(2)
                            HStack(spacing: 8) {
                                MarqueeText(text: first.artist.displayCredit, font: .subheadline, color: .white.opacity(0.7), alignment: .leading)
                                if playingSong == 0, !muted { EqualizerBars() }
                            }
                            if first.plays > 0 {
                                Text("\(first.plays) plays").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .riseIn(beats(9))
            }
            ForEach(Array(top.enumerated().dropFirst()), id: \.offset) { i, song in
                Spacer(minLength: 8)
                Button { play(i) } label: {
                    HStack(spacing: 14) {
                        Text(verbatim: "\(i + 1)").font(WrappedFont.title(40)).frame(width: 32)
                        artwork(id: "song\(i)", size: 62)
                        VStack(alignment: .leading, spacing: 2) {
                            MarqueeText(text: song.title, font: .headline, alignment: .leading)
                            MarqueeText(text: song.artist.displayCredit, font: .subheadline, color: .white.opacity(0.65), alignment: .leading)
                        }
                        Spacer(minLength: 0)
                        if playingSong == i, !muted { EqualizerBars() }
                    }
                }
                .buttonStyle(.plain)
                .riseIn(beats(Double(1 + (4 - i) * 2)))
            }
            Spacer(minLength: 10)
            if let plays = top.first?.plays {
                quip(plays >= 100 ? "That song is exhausted. You're not."
                     : plays >= 30 ? "On repeat, and proud of it." : "No single obsession. Very balanced.",
                     beats(10))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // A song's picture and name play it; a tap anywhere else moves on, as on any slide.
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .global) { p in go(p.x < storyWidth / 3 ? -1 : 1) }
    }

    /// The top genre as large as the number one's name, the next ones as bars of their
    /// share of the plays.
    @ViewBuilder private var genresSlide: some View {
        if let top = stats.topGenres.first {
            let total = Double(max(stats.totalPlays, 1))
            let share = { (plays: Int) in min(1, Double(plays) / total) }
            let rest = Array(stats.topGenres.dropFirst().prefix(5))
            // A decimal when whole numbers would tie two genres (Pop 15%, Alternative 15%).
            let whole = ([top] + rest).map { Int((share($0.plays) * 100).rounded()) }
            let digits = Set(whole).count < whole.count ? 1 : 0
            let percent = { (plays: Int) in share(plays).formatted(.percent.precision(.fractionLength(digits))) }
            VStack(alignment: .leading, spacing: 18) {
                Text(isYear ? "The sound of your year" : "The sound of your month").font(WrappedFont.lead).riseIn(0)
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: top.name).font(WrappedFont.title(96)).textCase(.uppercase)
                        .foregroundStyle(accent).lineLimit(2).minimumScaleFactor(0.35)
                        .stretchIn(beats(1))
                    Text("\(percent(top.plays)) of your plays").font(.title3.weight(.semibold))
                        .riseIn(beats(2))
                }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(rest.enumerated()), id: \.offset) { i, genre in
                        GenreBar(name: genre.name, label: percent(genre.plays),
                                 fraction: share(genre.plays) / max(share(rest[0].plays), 0.0001),
                                 tint: accent, delay: beats(Double(3 + i)))
                    }
                }
                let topShare = share(top.plays)
                quip(topShare >= 0.5 ? "One genre to rule them all."
                     : stats.topGenres.count >= 5 && topShare < 0.25 ? "Impossible to put you in a box." : "Your lane, with a few detours.",
                     beats(Double(4 + rest.count)))
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// New this period, back after a long silence, still here from before.
    @ViewBuilder private var discoveriesSlide: some View {
        if let habits {
            VStack(alignment: .leading, spacing: 26) {
                if !habits.newArtists.isEmpty {
                    group(title: "\(habits.newArtistCount) new artists", names: habits.newArtists, delay: beats(1))
                }
                if !habits.comebacks.isEmpty {
                    group(title: "Back after a long break", names: habits.comebacks, delay: beats(3))
                }
                if !habits.loyal.isEmpty {
                    group(title: "Still with you", names: habits.loyal, delay: beats(5))
                }
                quip(habits.newArtistCount >= 100 ? "Your curiosity has no off switch."
                     : habits.newArtistCount >= 20 ? "Always one ear on something new." : "You know what you like, and you stick to it.",
                     beats(7))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func group(title: LocalizedStringKey, names: [String], delay: Double) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(WrappedFont.title(40)).textCase(.uppercase).lineLimit(2).minimumScaleFactor(0.6)
            FlowLayout(spacing: 8) {
                ForEach(names.prefix(6), id: \.self) { name in
                    Button { playArtist(name) } label: {
                        Text(verbatim: name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .foregroundStyle(playingName == name ? accent.onFill : Color.white)
                            .background(playingName == name ? AnyShapeStyle(accent) : AnyShapeStyle(.white.opacity(0.12)),
                                        in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .riseIn(delay)
    }

    /// The age the music says, why, the years it came from, and the one song that breaks the rule.
    @ViewBuilder private var eraSlide: some View {
        if let habits, let median = habits.medianYear {
            let now = Calendar.current.component(.year, from: stats.period.start())
            VStack(alignment: .leading, spacing: 10) {
                Text("You listen like someone who is").font(WrappedFont.lead).riseIn(0)
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text(verbatim: "\(listeningAge)").font(WrappedFont.title(150)).lineLimit(1)
                    Text(verbatim: Self.ageUnit(listeningAge)).font(WrappedFont.wide(24)).foregroundStyle(accent)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                .riseIn(beats(1))
                Text("We love the music of our 18th year most. Half of yours came out after \(String(median)).")
                    .font(.title3.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                    .riseIn(beats(3))
                ReleaseYears(counts: habits.yearCounts, median: median, marked: habits.oldFavorite?.year, tint: accent)
                    .frame(maxHeight: .infinity)
                    .padding(.vertical, 8)
                    .riseIn(beats(5))
                if let old = habits.oldFavorite {
                    let age = min(99, now - old.year + 18)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: "« \(old.pick.title) » \(old.pick.artist.displayCredit), \(String(old.year))")
                            .font(.headline).lineLimit(2)
                        Text("\(old.plays) plays. On that one, you're \(age).")
                            .font(.title3.weight(.semibold)).foregroundStyle(accent)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .riseIn(beats(8))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// "years old" agreeing with the age, the number left out: 21 год, 22 года, 25 лет.
    private static func ageUnit(_ age: Int) -> String {
        String(localized: "\(age) years old").replacingOccurrences(of: String(age), with: "")
            .trimmingCharacters(in: .whitespaces)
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
            VStack(alignment: .leading, spacing: 0) {
                Text("The songs of your year").font(WrappedFont.lead).riseIn(0)
                let ids = habits.monthSongs.compactMap { $0?.songId }
                let stayed = Dictionary(grouping: ids, by: { $0 }).values.contains { $0.count >= 3 }
                Text(stayed ? "Some songs just refuse to leave." : "A new favourite every month. Restless ears.")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                    .riseIn(beats(9)).padding(.bottom, 6)
                ForEach(0..<12, id: \.self) { m in
                    if let pick = habits.monthSongs[m] {
                        Spacer(minLength: 2)
                        Button {
                            touched()
                            playingName = pick.songId
                            music.play(songId: playable(pick.songId))
                        } label: {
                            HStack(spacing: 12) {
                                Text(verbatim: symbols[m].capitalized).font(.subheadline.weight(.heavy))
                                    .foregroundStyle(playingName == pick.songId ? accent : .white)
                                    .frame(width: 44, alignment: .leading)
                                    .lineLimit(1).minimumScaleFactor(0.7)
                                artwork(id: "month\(m)", size: 40)
                                VStack(alignment: .leading, spacing: 1) {
                                    MarqueeText(text: pick.title, font: .subheadline.weight(.semibold), alignment: .leading)
                                    MarqueeText(text: pick.artist.displayCredit, font: .caption, color: .white.opacity(0.6), alignment: .leading)
                                }
                                Spacer(minLength: 0)
                                if playingName == pick.songId, !muted { EqualizerBars() }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .riseIn(beats(0.5 * Double(m + 1)))
                    }
                }
                if let night = habits.nightSong {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("After midnight", systemImage: "moon.stars.fill").font(.subheadline.weight(.bold))
                            .foregroundStyle(accent)
                        MarqueeText(text: "\(night.title), \(night.artist.displayCredit)", font: .headline, alignment: .leading)
                    }
                    .padding(.top, 18)
                    .riseIn(beats(8))
                }
                Spacer(minLength: 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The same period a year earlier beside this one: the minutes, the number ones.
    /// The headline first, the two years' minutes as bars, then what changed at the top.
    @ViewBuilder private var lastYearSlide: some View {
        if let previous {
            let change = previous.totalMinutes > 0
                ? Int((Double(stats.totalMinutes - previous.totalMinutes) / Double(previous.totalMinutes) * 100).rounded()) : 0
            let most = Double(max(stats.totalMinutes, previous.totalMinutes, 1))
            VStack(alignment: .leading, spacing: 26) {
                Text("You, a year ago").font(WrappedFont.lead).riseIn(0)
                if previous.totalMinutes > 0, change != 0 {
                    (change > 0 ? Text("\(change)% more music than a year ago") : Text("\(-change)% less music than a year ago"))
                        .font(WrappedFont.title(56)).textCase(.uppercase)
                        .foregroundStyle(accent).lineLimit(3).minimumScaleFactor(0.5)
                        .fixedSize(horizontal: false, vertical: true)
                        .stretchIn(beats(1))
                }
                VStack(spacing: 16) {
                    ForEach([previous, stats], id: \.period) { s in
                        GenreBar(name: s.period.title,
                                 label: "\(s.totalMinutes.formatted()) \(s.totalMinutes.unitWord(.minutes))",
                                 fraction: Double(s.totalMinutes) / most,
                                 tint: s.period == stats.period ? accent : .white.opacity(0.45),
                                 delay: beats(s.period == stats.period ? 3 : 2))
                    }
                }
                thenAndNow("Top artist", previous.topArtists.first?.name, stats.topArtists.first?.name)
                    .riseIn(beats(4))
                thenAndNow("Top song", previous.topSongs.first?.title, stats.topSongs.first?.title)
                    .riseIn(beats(5))
                quip(change >= 50 ? "Someone turned the volume up." : change > 0 ? "More than last year. Good sign."
                     : change <= -30 ? "A quieter year. It happens to the best." : "Steady as ever.",
                     beats(6))
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// A year ago above, now below, each by its year.
    @ViewBuilder private func thenAndNow(_ label: LocalizedStringKey, _ then: String?, _ now: String?) -> some View {
        if let then, let now {
            VStack(alignment: .leading, spacing: 6) {
                Text(label).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                ForEach([(previous?.period.title ?? "", then, false), (stats.period.title, now, true)], id: \.0) { year, name, current in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(verbatim: year).font(WrappedFont.title(20)).monospacedDigit()
                            .foregroundStyle(current ? accent : .white.opacity(0.5))
                        Text(verbatim: name).font(.title3.weight(.bold))
                            .foregroundStyle(.white.opacity(current ? 1 : 0.6))
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
            }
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
            VStack(alignment: .leading, spacing: 18) {
                Text(isYear ? "Your year, day by day" : "Your month, day by day").font(WrappedFont.lead).riseIn(0)
                DayGrid(counts: habits.dayCounts, period: stats.period, tint: accent)
                    .frame(maxHeight: .infinity)
                    .riseIn(beats(1))
                HStack(alignment: .top, spacing: 14) {
                    bigStat(habits.activeDays.formatted(), Text("days with music"), size: 44).riseIn(beats(3))
                    bigStat(habits.longestStreak.formatted(), Text("days in a row, at best"), size: 44).riseIn(beats(4))
                    if habits.bestDayMinutes > 0 {
                        bigStat(habits.bestDayMinutes.formatted(), Text("minutes on your biggest day"), size: 44).riseIn(beats(5))
                    }
                }
                let share = Double(habits.activeDays) / Double(periodDays)
                quip(share >= 0.99 ? "Not one day of silence. Impressive."
                     : habits.longestStreak >= 30 ? "A streak like that deserves a medal."
                     : share >= 0.6 ? "Music most days. The other days must have been long." : "Some quiet days. Even DJs need a break.",
                     beats(6))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func firstSongQuip(_ at: Date) -> LocalizedStringKey {
        let cal = Calendar.current
        guard cal.component(.day, from: at) == 1, !isYear || cal.component(.month, from: at) == 1 else {
            return "You took a few days off. Then it all began."
        }
        return cal.component(.hour, from: at) < 6 ? "Day one, and the party wasn't over." : "Day one, music on. No warm-up needed."
    }

    /// The slide's last word: what the numbers say about the listener, with a smile.
    private func quip(_ text: LocalizedStringKey, _ delay: Double) -> some View {
        Text(text).font(.title3.weight(.semibold)).foregroundStyle(accent)
            .fixedSize(horizontal: false, vertical: true)
            .riseIn(delay)
    }

    private func bigStat(_ value: String, _ label: Text, size: CGFloat = 54) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value).font(WrappedFont.title(size)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            label.font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var clockSlide: some View {
        if let habits, let hour = habits.favoriteHour {
            VStack(alignment: .leading, spacing: 18) {
                Text("Your favourite hour").font(WrappedFont.lead)
                    .frame(maxWidth: .infinity, alignment: .leading).riseIn(0)
                Spacer(minLength: 0)
                HourRose(hours: habits.hourCounts, favorite: hour, tint: accent)
                    .frame(maxWidth: 380)
                    .frame(maxWidth: .infinity)
                    .riseIn(beats(1), focus: true)
                Spacer(minLength: 0)
                Text(verbatim: HourRose.persona(hour: hour)).font(WrappedFont.title(52)).textCase(.uppercase)
                    .foregroundStyle(accent).lineLimit(2).minimumScaleFactor(0.5)
                    .stretchIn(beats(3))
                if let day = habits.favoriteWeekday { weekRow(favorite: day) }
            }
        }
    }

    // MARK: Quiz

    /// Questions on the period the listener can answer from memory, none giving away a
    /// number one still to come: the top artist, the top song.
    private var quizQuestions: [WrappedQuiz.Question] {
        var out: [WrappedQuiz.Question] = []
        let artists = stats.topArtists
        // Two to pick from, each with its picture and its real count, in a set order.
        func pair(_ prompt: LocalizedStringKey, _ items: [(name: String, plays: Int, image: UIImage?, song: String?)],
                  right: Int, flip: Bool) -> WrappedQuiz.Question {
            let shown = flip ? Array(items.reversed()) : items
            return .init(prompt: prompt, options: shown.map(\.name), answer: items[right].name,
                         details: shown.map { String(localized: "\($0.plays) plays") }, images: shown.map(\.image),
                         songs: shown.map(\.song))
        }
        if artists.count >= 4 {
            out.append(pair("Who did you play more?", [(artists[3].name, artists[3].plays, images["artist3"], artistSong(artists[3].name)),
                                                       (artists[1].name, artists[1].plays, images["artist1"], artistSong(artists[1].name))],
                            right: 1, flip: false))
        }
        let songs = stats.topSongs
        if songs.count >= 6, songs[2].plays > songs[5].plays {
            out.append(pair("Which song did you play more?", [(songs[5].title, songs[5].plays, images["song5"], songs[5].serverId),
                                                             (songs[2].title, songs[2].plays, images["song2"], songs[2].serverId)],
                            right: 1, flip: true))
        }
        if let habits {
            let counts = habits.monthCounts
            if isYear, counts.filter({ $0 > 0 }).count >= 4,
               let best = counts.indices.max(by: { counts[$0] < counts[$1] }) {
                let symbols = Calendar.current.standaloneMonthSymbols
                let others = counts.indices.filter { $0 != best && counts[$0] > 0 }.sorted { counts[$0] > counts[$1] }
                let picks = ([best] + [others.last, others.dropLast().last].compactMap { $0 }).sorted()
                if picks.count == 3 {
                    out.append(.init(prompt: "Which month did you listen to the most?",
                                     options: picks.map { symbols[$0].capitalized }, answer: symbols[best].capitalized,
                                     details: picks.map { String(localized: "\(counts[$0]) plays") }))
                }
            }
            let hours = habits.hourCounts
            if !isYear, let best = habits.favoriteHour {
                let parts = [(5..<12, String(localized: "Morning")), (12..<18, String(localized: "Afternoon")),
                             (18..<24, String(localized: "Evening")), (0..<5, String(localized: "Night"))]
                if let right = parts.first(where: { $0.0.contains(best) })?.1, hours.reduce(0, +) > 0 {
                    out.append(.init(prompt: "When do you listen the most?", options: parts.map(\.1), answer: right))
                }
            }
        }
        return out
    }

    // MARK: Summary

    private var summary: some View {
        let format = shareFormat
        let tint = shareTint ?? accent
        let card = WrappedSummaryCard(stats: stats, images: images, format: format, tint: tint)
        // The card shrinks to leave room for the buttons under it, down to an SE.
        let room = (PlatformScreen.size.height - 384) / format.size.height
        return VStack(spacing: 14) {
            Spacer(minLength: 0)
            let scale = min(format == .square ? 0.95 : 0.92, room)
            card
                .scaleEffect(scale)
                .frame(width: format.size.width * scale, height: format.size.height * scale)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .tiltShine(cornerRadius: 14)
                .dealIn()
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
            Button {
                StoryShare.present([String(localized: "Compare your music with mine"), AuraPrint(stats: stats).link])
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "person.2.fill").font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Compare with a friend").font(.headline)
                        Text("See how your music matches")
                            .font(.footnote).foregroundStyle(.white.opacity(0.7))
                    }
                    .multilineTextAlignment(.leading)
                    .lineLimit(1).minimumScaleFactor(0.7)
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
                    Button { StoryShare.present([shareImage]) } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(.headline).foregroundStyle(.black)
                            .lineLimit(1).minimumScaleFactor(0.7)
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

    /// The summary card's colours: the accent first, then the colour of the year's genres.
    private var tints: [Color] {
        [accent] + (auraColor.map { [$0] } ?? []) + [Color(red: 0.93, green: 0.30, blue: 0.45), Color(red: 0.45, green: 0.35, blue: 0.95),
         Color(red: 0.15, green: 0.65, blue: 0.75), Color(red: 0.95, green: 0.55, blue: 0.20)]
    }

    private var auraColor: Color? {
        AuraGlow.hues(for: stats.topGenres).max { $0.weight < $1.weight }.map { Color(hue: $0.hue, saturation: 0.75, brightness: 0.9) }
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
                    .foregroundStyle(day == favorite ? accent.onFill : Color.white)
                    .background(day == favorite ? accent : .white.opacity(0.1), in: Circle())
                    .scaleEffect(day == favorite ? 1.15 : 1)
                    .riseIn(beats(4) + Double(i) * 0.05)
            }
        }
    }

    private var isYear: Bool { if case .year = stats.period { true } else { false } }

    /// Hours from two on, minutes below.
    private var timeValue: Int { stats.totalMinutes >= 120 ? stats.totalMinutes / 60 : stats.totalMinutes }

    /// Days of the period gone by, for the minutes a day.
    private var periodDays: Int {
        let start = stats.period.start()
        let end = min(Date(), Calendar.current.date(byAdding: isYear ? .year : .month, value: 1, to: start) ?? Date())
        return max(1, Calendar.current.dateComponents([.day], from: start, to: end).day ?? 1)
    }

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
                                                                format: format, tint: shareTint ?? accent))
        renderer.scale = 3   // 1080 wide, a story's or a post's size
        if let ui = renderer.uiImage { shareImage = ui }
    }

    // MARK: Pictures

    /// Loaded up front: the shared picture is drawn in one pass and can't wait for them.
    private func loadImages() async {
        var wanted: [(String, String?, String?)] = []
        for (i, a) in stats.topArtists.prefix(5).enumerated() { wanted.append(("artist\(i)", a.serverCoverArt, a.imageURL)) }
        for (i, s) in stats.topSongs.prefix(6).enumerated() { wanted.append(("song\(i)", s.coverArt, s.imageURL)) }
        for (i, a) in stats.topAlbums.prefix(1).enumerated() { wanted.append(("album\(i)", a.coverArt, a.imageURL)) }
        if let first = habits?.firstPlay, let cover = LibraryIndex.shared.songs(ids: [first.pick.songId])[first.pick.songId]?.coverArt {
            wanted.append(("first", cover, nil))
        }
        if let months = habits?.monthSongs {
            let ids = months.compactMap { $0?.songId }
            let known = LibraryIndex.shared.songs(ids: ids)
            for (m, pick) in months.enumerated() {
                if let pick, let cover = known[pick.songId]?.coverArt { wanted.append(("month\(m)", cover, nil)) }
            }
        }
        let size = ArtworkCache.normalizedSize(900)
        let topName = stats.topArtists.first?.name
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
            if let topName { group.addTask { ("logo0", await ArtistLogo.image(for: topName)) } }
            for await (id, image) in group { if let image { images[id] = image } }
        }
        // Covers only, each once: a top song is often from the top album.
        var seen = Set<String>()
        let covers: [UIImage] = wanted.compactMap { id, cover, url in
            guard !id.hasPrefix("artist"), let image = images[id], seen.insert(cover ?? url ?? id).inserted else { return nil }
            return image
        }
        withAnimation(.easeOut(duration: 0.6)) { wallCovers = covers }
        renderShareImage()
    }
}

private extension Array where Element == String {
    /// Shuffled the same way every time the slide is drawn: a reshuffle on each redraw
    /// would move the answers under the finger.
    func shuffledStable(seed: Int) -> [String] {
        seed.isMultiple(of: 2) ? Array(reversed()) : self
    }
}

extension View {
    /// Rises a little and fades in, after `delay`, as its slide opens.
    func riseIn(_ delay: Double, focus: Bool = false) -> some View { modifier(RiseIn(delay: delay, blur: focus)) }

    /// Letters wide apart and stretched, closing up into the word.
    func stretchIn(_ delay: Double) -> some View { modifier(StretchIn(delay: delay)) }

    /// Turned over like a dealt card.
    func dealIn() -> some View { modifier(DealIn()) }
}

/// Blur and scale for a slide coming into focus or sinking away.
private struct FocusIn: ViewModifier {
    let blur: CGFloat
    let scale: CGFloat
    func body(content: Content) -> some View {
        content.blur(radius: blur).scaleEffect(scale).opacity(blur == 0 ? 1 : 0)
    }
}

private struct StretchIn: ViewModifier {
    let delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.revealHaptics) private var haptics

    func body(content: Content) -> some View {
        let apart: Double = shown || reduceMotion ? 0 : 1
        content
            .textRenderer(LetterSpread(amount: apart))
            .scaleEffect(x: 1 + 0.4 * apart, y: 1, anchor: .leading)
            .blur(radius: 5 * apart)
            .opacity(shown || reduceMotion ? 1 : 0)
            .onAppear { withAnimation(.spring(response: 1.0, dampingFraction: 0.9).delay(delay)) { shown = true } }
            .task { if haptics { await revealTap(after: delay, strong: false) } }
    }
}

/// Each letter drawn further from the last, by a share of the line's height: the word
/// closes up as `amount` goes to zero, its layout never moving.
private struct LetterSpread: TextRenderer, Animatable {
    var amount: Double
    var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }

    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        for line in layout {
            let step = line.typographicBounds.rect.height * 0.22 * amount
            var i = 0.0
            for run in line {
                for glyph in run {
                    var c = ctx
                    c.translateBy(x: i * step, y: 0)
                    c.draw(glyph)
                    i += 1
                }
            }
        }
    }
}

extension EnvironmentValues {
    /// The Wrapped story: each reveal is felt as it comes in.
    @Entry var revealHaptics = false
}

/// A light tap as a reveal lands; the slide change has its own, so nothing at zero.
private func revealTap(after delay: Double, strong: Bool) async {
    guard delay > 0.05 else { return }
    try? await Task.sleep(for: .seconds(delay))
    guard !Task.isCancelled else { return }
    UIImpactFeedbackGenerator(style: strong ? .medium : .soft).impactOccurred(intensity: strong ? 0.8 : 0.6)
}

private struct DealIn: ViewModifier {
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(shown || reduceMotion ? 0 : -80), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .scaleEffect(shown || reduceMotion ? 1 : 0.9)
            .opacity(shown || reduceMotion ? 1 : 0)
            .onAppear { withAnimation(.spring(response: 0.9, dampingFraction: 0.78).delay(0.15)) { shown = true } }
    }
}

private struct RiseIn: ViewModifier {
    let delay: Double
    let blur: Bool
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.revealHaptics) private var haptics

    func body(content: Content) -> some View {
        content
            .task { if haptics { await revealTap(after: delay, strong: blur) } }
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion || blur ? 0 : 18)
            .scaleEffect(shown || reduceMotion || !blur ? 1 : 0.9)
            .blur(radius: shown || reduceMotion ? 0 : (blur ? 18 : 6))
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
    private(set) var currentId: String?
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

    /// Out of the app: the story's song stops and the song it paused carries on.
    func suspend() {
        fade?.cancel()
        players.values.forEach { $0.pause() }
        currentId = nil
        if resumeMain { AudioPlayer.shared.play() }
    }

    /// Back on the story: that song is paused again before the slide's plays, or both ran.
    func resume() {
        if AudioPlayer.shared.isPlaying { AudioPlayer.shared.pause(); resumeMain = true }
        if !muted { play(songId: wanted) }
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
