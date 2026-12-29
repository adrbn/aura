<p align="center"><img src="docs/assets/readme/2-0.svg" width="100%" align="top" alt="Aura 2.0"></p>

<div align="center">

<img src="docs/assets/icon.png" width="72" height="72" alt="Aura app icon">

# Aura

**Your music server, on your iPhone, iPad, Apple Watch, Mac and Apple TV.** A native player for Navidrome and Subsonic:
lossless streaming, lyrics that light up word by word, mixes built from your own listening, and your whole library offline.

<a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github"><img src="docs/assets/badge-appstore-en.svg" alt="Download on the App Store" height="48"></a>&nbsp;&nbsp;
<a href="https://ko-fi.com/adrbn"><img src="docs/assets/kofi-support.png" alt="Support me on Ko-fi" height="48"></a>
<br><br>
<a href="https://github.com/adrbn/aura/releases/latest"><img src="docs/assets/btn-download.svg" alt="Download IPA" height="40"></a>&nbsp;
<a href="https://github.com/adrbn/aura/releases/tag/v2.0.0-build.679"><img src="docs/assets/btn-mac.svg" alt="Download for Mac" height="40"></a>
<br>
<a href="#what-it-does"><img src="docs/assets/btn-features.svg" alt="Features" height="40"></a>&nbsp;
<a href="#build-from-source"><img src="docs/assets/btn-source.svg" alt="Build from source" height="40"></a>

<sub><a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github">On the App Store</a> as <b>Aura: Navidrome Music Player</b> · Free and open source · With your own server, or without one</sub>
<br>
<sub>iOS 18 · iPadOS 18 · watchOS 11 · tvOS 18 · macOS 15 · <a href="https://www.navidrome.org/apps/">navidrome.org</a> · <a href="CHANGELOG.md">Changelog</a> · <a href="LICENSE">GPL-3.0</a></sub>

English · [Français](README.fr.md) · [Español](README.es.md) · [Deutsch](README.de.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [日本語](README.ja.md) · [简体中文](README.zh-Hans.md) · [한국어](README.ko.md) · [Русский](README.ru.md)

</div>

<p><img src="docs/assets/readme/columns.svg" width="100%" align="top" alt="Four pages of Aura side by side, playlists, albums and the Radar, each in the colour of its artwork"></p>

<p>
<a name="what-it-does"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/intro-phone.svg"><img src="docs/assets/readme/en/intro.svg" width="100%" align="top" alt="Aura plays the music you own. Import songs from Files on your iPhone or iPad and listen, no server needed. Or point it at Navidrome, or any server that speaks the Subsonic API, and your library is on your iPhone, your iPad, your Apple Watch, in CarPlay, on your Mac and on your Apple TV: streamed in its original quality, with lyrics in time, mixes built from what you actually play, a Radar of new releases from your artists, and everything you download still there with no signal. Aura is a player, not a music service. It plays your own files, or the library of a Navidrome or Subsonic-compatible server you own or have access to. It doesn&#x27;t host, provide or find music for you."></picture>
<a name="every-feature"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/section-1-phone.svg"><img src="docs/assets/readme/en/section-1.svg" width="100%" align="top" alt="Albums open on their cover. Edge to edge, and the whole page takes its colours. Pages in the colour of their artwork. Artist logos over artist photos, animated covers, multi-disc albums, sort tags, and sorts that stay put. Albums, artists, playlists and mixes open on their cover, edge to edge. One search. Songs, albums, artists and playlists, typos forgiven, run on the iPhone over your whole library, with artist:, album:, genre: and year: one tap away. Paste a song link from another service to find it there, and filter the song lists by the language of the music. A line of lyrics finds its song too. Folders and smart playlists. Browse and play your music as it is stored on the server, and write playlists as rules (genre, artist, years, rating, plays, favourites, recently added) that Aura fills. Listening Stats for any month or year."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/section-2-phone.svg"><img src="docs/assets/readme/en/section-2.svg" width="100%" align="top" alt="Lossless from your own server. Your original FLAC and ALAC files, from Navidrome or any Subsonic server. Lossless, with a real equalizer. FLAC and ALAC stay lossless, or 128, 192 or 320 kbps on a slow line. Ten bands from 32 Hz to 16 kHz, AutoEq profiles for your headphones, one curve you drag, 15 presets, ReplayGain. A queue you can see ahead in. In place of the artwork: play next, add to the end, drag to reorder. When an album or playlist ends, autoplay carries on with similar songs. Gapless playback. Or a crossfade of 1 to 12 seconds, shuffle, repeat one or all, and a sleep timer that stops after a set time or at the end of the song. Any format your server holds. WMA, APE, WavPack, DSD and others are turned into MP3 by your server. A separate quality for cellular, and a stream cache up to the size you set. Speed and pitch. From 0.75× to 2×, and the pitch a semitone at a time, as on a turntable. SharePlay over FaceTime, everyone streaming from the same server. Several servers. Each with an optional home-network address and custom headers, and several music folders at once. Sign in with a password or an OpenSubsonic API key. Servers with their own certificate work too."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/no-server-phone.svg"><img src="docs/assets/readme/en/no-server.svg" width="100%" align="top" alt="No server? No problem. Import songs or whole folders from Files and listen. Add a Navidrome or Subsonic server whenever you like."></picture>
<img src="docs/assets/readme/wing.svg" width="100%" align="top" alt="where did the sun go, goldian">
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/section-3-phone.svg"><img src="docs/assets/readme/en/section-3.svg" width="100%" align="top" alt="Playlists too, with your own photo. Sort them, filter them, or import a folder and listen without a server. Playlists your way. A grid or a list, filters, covers from your photos, folders named Folder/Name, a Suggestions section and Add Songs, Undo, and Remove Duplicates, which keeps the first copy of each song. Save any radio as a playlist; changes go to your server. Ratings, scrobbling and playlist edits. Sent to your server, or kept on the iPhone while you&#x27;re offline, favourites too. Keep a playlist downloaded: its new songs download on their own. Your own files. Import songs or whole folders from Files, even without a server. Offline, all of it. Download a song, an album, a playlist or the whole library, each at its own quality. With no signal, the library, search and playback keep working."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/section-4-phone.svg"><img src="docs/assets/readme/en/section-4.svg" width="100%" align="top" alt="A new mix every day. Discover Daily picks thirty songs for you. Made For You. Mixes by time of day, mood and genre, each with its own cover, and Nonstop, an endless mix of liked, nearby and unheard songs. Instant Mix starts a radio from any song or artist. Wrapped tells your year in eighteen slides, from ListenBrainz, Last.fm or this iPhone, with a card to share and a link to compare with a friend. Made For You, your way. Each mix on or off, the genres its genre mixes use, and 25, 50 or 100 songs per mix."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/section-5-phone.svg"><img src="docs/assets/readme/en/section-5.svg" width="100%" align="top" alt="Radar follows your artists. New releases from the people you listen to, in one place. Radar. This month&#x27;s releases from the artists you play most. What your server has plays in full; the rest plays as 30-second previews."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/section-6-phone.svg"><img src="docs/assets/readme/en/section-6.svg" width="100%" align="top" alt="Lyrics in time with the song. Word by word or line by line, with a translation under each line. Lyrics in time. Word by word when your server has per-word timing, line by line otherwise. From your server first, then LRCLIB. Tap a line to jump to it. Ready on time. The next song&#x27;s lyrics are fetched before it starts. For a duet, a remix or another version, Aura checks they match the version playing. Yours to fix. Shift the timing if your Bluetooth headphones lag, time a song&#x27;s lyrics yourself with one tap per line, or let Aura time them by ear: it listens to the song on the iPhone and places each line and word, even for lyrics that had no timing. If they drift, shift one line, its verse or everything after it. Translation. Optional, under each line, by Google&#x27;s Gemini with a free API key of your own. Only the song you tap translate on is sent: its lines, title and artist."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/section-7-phone.svg"><img src="docs/assets/readme/en/section-7.svg" width="100%" align="top" alt="Around the iPhone. Siri, the Lock Screen, landscape, and your other devices. Siri and Shortcuts. Play an artist, album, song, playlist or genre by name, queue, like, skip. aura:// links for Shortcuts. Lock Screen, Control Center, Dynamic Island, AirPlay and Google Cast. With 15-second skips on the Lock Screen if you prefer them, and Now Playing and playlist widgets for the Home Screen. iPhone, Mac and Apple TV play on each other. Over the same Wi-Fi: send the music from one to another, control it from any of them (transport, queue, volume), and see what the other plays in a second mini player. Your AirPods stay with the device that plays. iPad. Laid out for the bigger screen, with the lyrics or the queue beside the artwork in landscape, and the widget too. Landscape. The cover, the song and big controls. Swipe to change song, tap the time to enlarge it, or read the lyrics. Yours to arrange. Light or dark, any accent colour, tabs and Home sections in your order, and iPhone Duo layouts. Share links. Open a song on other services. 29 languages. English, French, Italian, Spanish, Catalan, German, Dutch, Portuguese (Portugal and Brazil), Swedish, Norwegian, Danish, Finnish, Polish, Czech, Romanian, Ukrainian, Russian, Greek, Turkish, Thai, Japanese, Korean, Arabic, Hebrew, Indonesian, Vietnamese, and Chinese (Simplified and Traditional)."></picture>
<a name="new-in-20"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/new-phone.svg"><img src="docs/assets/readme/en/new.svg" width="100%" align="top" alt="New in 2.0. Pages in the colour of their artwork. Albums, artists, playlists and mixes open on their cover, edge to edge. No server needed to start. Import songs or whole folders from Files. Landscape. The cover, the song and large controls, for a desk or a car mount. Lyrics timed by ear. Move one line, its verse, or everything after it. A new Apple Watch player. Lyrics and what plays next are one swipe away. Covers that move on the Lock Screen. Animated artwork, on iOS 26. 29 languages. Arabic, Hebrew, Indonesian and Vietnamese are new."></picture>
<img src="docs/assets/readme/trio.svg" width="100%" align="top" alt="Discovery, Daft Punk. Palaces, Flume. sunset, goldian.">
<a name="every-device"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/watch-phone.svg"><img src="docs/assets/readme/en/watch.svg" width="100%" align="top" alt="Every device. Apple Watch. Now Playing, lyrics, Up Next and the library on your wrist, the Digital Crown on the volume. CarPlay, App Store build. Home with the mixes and the Radar, albums as cover grids, your playlists, every artist from A to Z, your server&#x27;s internet radio stations, a Downloaded tab and your offline playlists that play without a connection, and a Radio button that follows the song with similar music."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/watch-phone.svg"><img src="docs/assets/readme/watch.svg" width="100%" align="top" alt="Apple Watch"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/mac-phone.svg"><img src="docs/assets/readme/en/mac.svg" width="100%" align="top" alt="Mac. macOS 15. From the same code as the iPhone app. The whole library in one window with a sidebar; Up Next as a side pane you drag to reorder, with a right-click for Play Next, Start Radio, rating and download; lyrics full screen; Radar, Year Wrapped, downloads, the equaliser and a menu bar player."></picture>
<img src="docs/assets/readme/mac.svg" width="100%" align="top" alt="Mac">
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/tv-phone.svg"><img src="docs/assets/readme/en/tv.svg" width="100%" align="top" alt="Apple TV. tvOS 18, on the App Store. Home with the mixes, the Library with its sorts and filters, Search, album and artist pages, and Now Playing full screen over the blurred cover, with the lyrics following the song. Left alone for five seconds, the controls fade and the screen keeps only the cover, the song and the lyrics, which can be set larger from the TV, the iPhone or the Mac."></picture>
<img src="docs/assets/readme/tv.svg" width="100%" align="top" alt="Apple TV">
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/duo-phone.svg"><img src="docs/assets/readme/en/duo.svg" width="100%" align="top" alt="iPhone Duo. Open, Now Playing keeps the player on the left with the lyrics or the queue beside it."></picture>
<img src="docs/assets/readme/duo.svg" width="100%" align="top" alt="iPhone Duo">
<a name="get-aura"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/get-phone.svg"><img src="docs/assets/readme/en/get.svg" width="100%" align="top" alt="Get Aura. All free, with no account and no in-app purchases."></picture>
<a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&amp;mt=8&amp;ct=github"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/get-app-store-phone.svg"><img src="docs/assets/readme/en/get-app-store.svg" width="100%" align="top" alt="App Store. App Store. Runs on. iPhone, iPad, Apple Watch, CarPlay, Apple TV. Needs. iOS 18, iPadOS 18, watchOS 11, tvOS 18. CarPlay. Yes. Get It (Soulseek via your own slskd). No. NetEase lyrics-timing check."></picture></a>
<a href="https://github.com/adrbn/aura/releases/latest"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/get-ipa-phone.svg"><img src="docs/assets/readme/en/get-ipa.svg" width="100%" align="top" alt="Latest IPA. IPA (sideload). Runs on. iPhone, iPad, Apple Watch. Needs. iOS 18, iPadOS 18, watchOS 11, a sideloading tool. CarPlay. No: re-signing drops Apple&#x27;s CarPlay entitlement. Get It (Soulseek via your own slskd). Opt-in, Settings → Developer Options. NetEase lyrics-timing check. Yes."></picture></a>
<a href="https://github.com/adrbn/aura/releases/download/v2.0.0-build.679/Aura-mac-2.0.0-build.679.dmg"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/get-mac-phone.svg"><img src="docs/assets/readme/en/get-mac.svg" width="100%" align="top" alt="Mac DMG. Mac (preview). Runs on. Mac. Needs. macOS 15, Apple silicon or Intel. Get It (Soulseek via your own slskd). Opt-in, Settings → Developer. NetEase lyrics-timing check. Yes."></picture></a>
</p>

On iOS 15 to 17? [rcky844](https://github.com/rcky844) keeps an unofficial build for older devices: [ancient-ios-support](https://github.com/rcky844/aura/tree/ancient-ios-support).

Streaming your library needs a [Navidrome](https://www.navidrome.org) server, or any server speaking Subsonic API 1.16.1
(OpenSubsonic extensions are used when offered). No server yet? Try Navidrome's public demo:
`https://demo.navidrome.org`, user `demo`, password `demo`.

<details>
<summary><b>Install the IPA</b></summary>

1. Install a sideloading tool on your iPhone: [AltStore](https://altstore.io), [SideStore](https://sidestore.io) or Feather.
2. Download `Aura-v<version>-build.<number>.ipa` from the [latest release](https://github.com/adrbn/aura/releases/latest). Each release lists its SHA-256 checksum.
3. Open the IPA in your sideloading tool and install it.
4. On first launch iOS blocks the app: go to **Settings → General → VPN & Device Management** and trust the developer profile.
5. Open Aura and enter your server's address, username and password.

Installing a new IPA over an earlier sideload keeps your servers, passwords, downloads and pins. With a free Apple ID,
the signature expires after 7 days and the sideloading tool has to refresh it; that's an iOS limit, not Aura's.

</details>

<details>
<summary><b>Install the Mac app</b></summary>

1. Download [`Aura-mac-2.0.0-build.679.dmg`](https://github.com/adrbn/aura/releases/download/v2.0.0-build.679/Aura-mac-2.0.0-build.679.dmg) from the [Mac release](https://github.com/adrbn/aura/releases/tag/v2.0.0-build.679), which lists its SHA-256 checksum, and open it.
2. Drag **Aura** onto **Applications**.
3. Open Aura. The app is signed with a Developer ID and notarized by Apple, so it opens like any other app.
4. Enter your server's address, username and password.

The Mac app is a preview: the iPhone app is the one tested every day.

</details>

<details>
<summary><b>What Get It and the NetEase check do</b></summary>

**Get It** fetches what your library is missing: a Radar release, a Deezer result in Search, the missing songs of an
album you have only part of (one by one, or with Get All), or the heart on a preview in Now Playing. Aura finds the
release on Soulseek through your [slskd](https://github.com/slskd/slskd), downloads it, and waits for your server to add it, following each step on
screen. Nothing goes through anyone else's server. Only download music you have the right to.

The **NetEase check** asks NetEase's catalogue, by title, artist and length, for lyrics timed to the exact recording,
since lyrics sources often file a remix under the original's timing.

The sideload builds can also follow a SoulSync watchlist from the Radar, and write lyrics you time by hand to your
server as `.lrc` files through File Browser.

</details>

<a name="build-from-source"></a>

<details>
<summary><b>Build from source</b>: <b>Clone, sign, pick a scheme</b></summary>

```bash
git clone https://github.com/adrbn/aura
cd aura
open Aura/Aura.xcodeproj
```

- Xcode 26 or later (App Store archives are made with Xcode 27).
- Select your own team under Signing & Capabilities, and set the `AURA_BUNDLE_BASE` build setting at the project level to a bundle identifier you own. The widget, watch app and Mac targets derive theirs from it.
- Schemes and configurations:
  - **Aura**, with `Debug` and `Release`: the sideload build, with Get It and the NetEase check.
  - **Aura-AppStore**, with `Release-AppStore`: built with the `APPSTORE_BUILD` flag, which compiles the sideload-only features out.
  - **Aura-mac**: the Mac app.
  - **Aura-tv**: the Apple TV app.
- CarPlay needs Apple's `carplay-audio` entitlement on your own team.
- `scripts/watch-screenshots.sh` draws the watch app's pages on a Mac without a watch or simulator.

The fonts (Vavin and Archivo, both SIL OFL 1.1) are in the repository, so a fresh clone builds with nothing to add.

The art on this page is made by [`docs/assets/make_svgs.py`](docs/assets/make_svgs.py) (Python, standard library
only): `python3 docs/assets/make_svgs.py && python3 docs/assets/make_pages.py` regenerates every SVG from the real captures kept small in
`docs/assets/readme-src/`.

</details>

<p>
<a name="privacy"></a><a href="https://aura.adrbn.dev/privacy.html"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/privacy-phone.svg"><img src="docs/assets/readme/en/privacy.svg" width="100%" align="top" alt="Privacy. Aura has no account and no analytics, and sends nothing to the developer. Server passwords are kept in the Keychain. It talks to your server and to the public services listed in the privacy policy, which says exactly what each one receives."></picture></a>
<a name="how-ai-was-used"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/ai-phone.svg"><img src="docs/assets/readme/en/ai.svg" width="100%" align="top" alt="How AI was used. Aura is a one-person project, built with Claude Code, Anthropic&#x27;s coding assistant, which wrote most of the code from my descriptions. I decided what Aura does and how it looks, read the changes, and tested the builds on my own iPhone, playing my own library. Every change is in the commit history, with a message that says what it does and why."></picture>
<a name="contributing-and-support"></a><a href="https://github.com/adrbn/aura/issues"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/support-phone.svg"><img src="docs/assets/readme/en/support.svg" width="100%" align="top" alt="Contributing and support. Bugs and feature requests: issues; they reach a person. Pull requests are welcome, and the changelog says what changed and why. Aura is free, and stays free. If it earns a place on your home screen:"></picture></a>
<a href="https://ko-fi.com/adrbn"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/tip-phone.svg"><img src="docs/assets/readme/en/tip.svg" width="100%" align="top" alt="Buy me a coffee on Ko-fi. A star on the repo helps other people find it too."></picture></a>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/en/thanks-phone.svg"><img src="docs/assets/readme/en/thanks.svg" width="100%" align="top" alt="Thanks: willvebert, dominak3, nClarke0101, DMcWetty, Dedeham, iSchack, xkd88, eibhei, vieirabiel, LuckyRUS38, robskaar, ofopass, riemannsum41, myedibleenso, julihuber0, kingchamakh91-ctrl, radenman87, starman-jp, fddsmash, bluesimusi, geraud03, ksharizard, sx273, typowastaken, knitz10, loverlf, xndr78, Wai Han, rcky844, AYDJI, joetul, santiagocento, robertoroig, maximevaillancourt, giacolees, Anotuas"></picture>
</p>

<div align="center">
<details>
<summary><img src="docs/assets/readme/en/read.svg" alt="Read all of this as text" height="44" align="middle"></summary>
<div align="left">
<br>

Aura plays the music you own. Import songs from Files on your iPhone or iPad and listen, no server needed. Or point it at Navidrome, or any server that speaks the Subsonic API, and your library is on your iPhone, your iPad, your Apple Watch, in CarPlay, on your Mac and on your Apple TV: streamed in its original quality, with lyrics in time, mixes built from what you actually play, a Radar of new releases from your artists, and everything you download still there with no signal.

> Aura is a player, not a music service. It plays your own files, or the library of a Navidrome or Subsonic-compatible server you own or have access to. It doesn't host, provide or find music for you.

### Listening

- **Lossless, with a real equalizer**<br>FLAC and ALAC stay lossless, or 128, 192 or 320 kbps on a slow line. Ten bands from 32 Hz to 16 kHz, AutoEq profiles for your headphones, one curve you drag, 15 presets, ReplayGain.
- **A queue you can see ahead in**<br>In place of the artwork: play next, add to the end, drag to reorder. When an album or playlist ends, autoplay carries on with similar songs.
- **Gapless playback**<br>Or a crossfade of 1 to 12 seconds, shuffle, repeat one or all, and a sleep timer that stops after a set time or at the end of the song.
- **Any format your server holds**<br>WMA, APE, WavPack, DSD and others are turned into MP3 by your server. A separate quality for cellular, and a stream cache up to the size you set.
- **Made For You, your way**<br>Each mix on or off, the genres its genre mixes use, and 25, 50 or 100 songs per mix.
- **Speed and pitch**<br>From 0.75× to 2×, and the pitch a semitone at a time, as on a turntable. SharePlay over FaceTime, everyone streaming from the same server.

### Lyrics

- **Lyrics in time**<br>Word by word when your server has per-word timing, line by line otherwise. From your server first, then LRCLIB. Tap a line to jump to it.
- **Ready on time**<br>The next song's lyrics are fetched before it starts. For a duet, a remix or another version, Aura checks they match the version playing.
- **Yours to fix**<br>Shift the timing if your Bluetooth headphones lag, time a song's lyrics yourself with one tap per line, or let Aura time them by ear: it listens to the song on the iPhone and places each line and word, even for lyrics that had no timing. If they drift, shift one line, its verse or everything after it.
- **Translation**<br>Optional, under each line, by Google's Gemini with a free API key of your own. Only the song you tap translate on is sent: its lines, title and artist.

### Your library

- **Made For You**<br>Mixes by time of day, mood and genre, each with its own cover, and Nonstop, an endless mix of liked, nearby and unheard songs. Instant Mix starts a radio from any song or artist. Wrapped tells your year in eighteen slides, from ListenBrainz, Last.fm or this iPhone, with a card to share and a link to compare with a friend.
- **Radar**<br>This month's releases from the artists you play most. What your server has plays in full; the rest plays as 30-second previews.
- **Offline, all of it**<br>Download a song, an album, a playlist or the whole library, each at its own quality. With no signal, the library, search and playback keep working.
- **One search**<br>Songs, albums, artists and playlists, typos forgiven, run on the iPhone over your whole library, with artist:, album:, genre: and year: one tap away. Paste a song link from another service to find it there, and filter the song lists by the language of the music. A line of lyrics finds its song too.
- **Playlists your way**<br>A grid or a list, filters, covers from your photos, folders named Folder/Name, a Suggestions section and Add Songs, Undo, and Remove Duplicates, which keeps the first copy of each song. Save any radio as a playlist; changes go to your server.
- **Ratings, scrobbling and playlist edits**<br>Sent to your server, or kept on the iPhone while you're offline, favourites too. Keep a playlist downloaded: its new songs download on their own.
- **Folders and smart playlists**<br>Browse and play your music as it is stored on the server, and write playlists as rules (genre, artist, years, rating, plays, favourites, recently added) that Aura fills. Listening Stats for any month or year.
- **Several servers**<br>Each with an optional home-network address and custom headers, and several music folders at once. Sign in with a password or an OpenSubsonic API key. Servers with their own certificate work too.
- **Pages in the colour of their artwork**<br>Artist logos over artist photos, animated covers, multi-disc albums, sort tags, and sorts that stay put. Albums, artists, playlists and mixes open on their cover, edge to edge.
- **Your own files**<br>Import songs or whole folders from Files, even without a server.

### Around the iPhone

- **iPad**<br>Laid out for the bigger screen, with the lyrics or the queue beside the artwork in landscape, and the widget too.
- **Lock Screen, Control Center, Dynamic Island, AirPlay and Google Cast**<br>With 15-second skips on the Lock Screen if you prefer them, and Now Playing and playlist widgets for the Home Screen.
- **Siri and Shortcuts**<br>Play an artist, album, song, playlist or genre by name, queue, like, skip. aura:// links for Shortcuts.
- **iPhone, Mac and Apple TV play on each other**<br>Over the same Wi-Fi: send the music from one to another, control it from any of them (transport, queue, volume), and see what the other plays in a second mini player. Your AirPods stay with the device that plays.
- **Share links**<br>Open a song on other services.
- **Landscape**<br>The cover, the song and big controls. Swipe to change song, tap the time to enlarge it, or read the lyrics.
- **Yours to arrange**<br>Light or dark, any accent colour, tabs and Home sections in your order, and iPhone Duo layouts.
- **29 languages**<br>English, French, Italian, Spanish, Catalan, German, Dutch, Portuguese (Portugal and Brazil), Swedish, Norwegian, Danish, Finnish, Polish, Czech, Romanian, Ukrainian, Russian, Greek, Turkish, Thai, Japanese, Korean, Arabic, Hebrew, Indonesian, Vietnamese, and Chinese (Simplified and Traditional).

### Aura 2.0

- **Pages in the colour of their artwork**<br>Albums, artists, playlists and mixes open on their cover, edge to edge.
- **No server needed to start**<br>Import songs or whole folders from Files.
- **Landscape**<br>The cover, the song and large controls, for a desk or a car mount.
- **Lyrics timed by ear**<br>Move one line, its verse, or everything after it.
- **A new Apple Watch player**<br>Lyrics and what plays next are one swipe away.
- **Covers that move on the Lock Screen**<br>Animated artwork, on iOS 26.
- **29 languages**<br>Arabic, Hebrew, Indonesian and Vietnamese are new.

### Apple Watch, CarPlay, Mac, Apple TV, iPhone Duo

- **Apple Watch**<br>Now Playing, lyrics, Up Next and the library on your wrist, the Digital Crown on the volume.
- **CarPlay (App Store build)**<br>Home with the mixes and the Radar, albums as cover grids, your playlists, every artist from A to Z, your server's internet radio stations, a Downloaded tab and your offline playlists that play without a connection, and a Radio button that follows the song with similar music.
- **Mac (macOS 15)**<br>From the same code as the iPhone app. The whole library in one window with a sidebar; Up Next as a side pane you drag to reorder, with a right-click for Play Next, Start Radio, rating and download; lyrics full screen; Radar, Year Wrapped, downloads, the equaliser and a menu bar player.
- **Apple TV (tvOS 18, on the App Store)**<br>Home with the mixes, the Library with its sorts and filters, Search, album and artist pages, and Now Playing full screen over the blurred cover, with the lyrics following the song. Left alone for five seconds, the controls fade and the screen keeps only the cover, the song and the lyrics, which can be set larger from the TV, the iPhone or the Mac.
- **iPhone Duo**<br>Open, Now Playing keeps the player on the left with the lyrics or the queue beside it.

### App Store, IPA, Mac

|  | App Store | IPA (sideload) | Mac (preview) |
| --- | --- | --- | --- |
| **Runs on** | iPhone, iPad, Apple Watch, CarPlay, Apple TV | iPhone, iPad, Apple Watch | Mac |
| **Needs** | iOS 18, iPadOS 18, watchOS 11, tvOS 18 | iOS 18, iPadOS 18, watchOS 11, a sideloading tool | macOS 15, Apple silicon or Intel |
| **CarPlay** | Yes | No: re-signing drops Apple's CarPlay entitlement | – |
| **Get It (Soulseek via your own slskd)** | No | Opt-in, Settings → Developer Options | Opt-in, Settings → Developer |
| **NetEase lyrics-timing check** | No | Yes | Yes |
| **Download** | [App Store](https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github) | [Latest IPA](https://github.com/adrbn/aura/releases/latest) | [Mac DMG](https://github.com/adrbn/aura/releases/download/v2.0.0-build.679/Aura-mac-2.0.0-build.679.dmg) |

All free, with no account and no in-app purchases.

**Privacy.** Aura has no account and no analytics, and sends nothing to the developer. Server passwords are kept in the Keychain. It talks to your server and to the public services listed in the privacy policy, which says exactly what each one receives.

**How AI was used.** Aura is a one-person project, built with Claude Code, Anthropic's coding assistant, which wrote most of the code from my descriptions. I decided what Aura does and how it looks, read the changes, and tested the builds on my own iPhone, playing my own library. Every change is in the commit history, with a message that says what it does and why.

**Contributing and support.** Bugs and feature requests: issues; they reach a person. Pull requests are welcome, and the changelog says what changed and why. Aura is free, and stays free. If it earns a place on your home screen:

</div>
</details>
</div>

<details>
<summary><b>Who did what</b></summary>

To the people whose reports and ideas shaped Aura:

- [willvebert](https://github.com/willvebert): CarPlay's buttons and back navigation, Siri search, genre exclusions in mixes
- [dominak3](https://github.com/dominak3): automatic server switching, custom player buttons, Favorites downloads, the mini player that follows a swipe, Czech, and many bug reports
- [nClarke0101](https://github.com/nClarke0101): custom HTTP headers, downloads to the Apple Watch
- [DMcWetty](https://github.com/DMcWetty): several music folders at once
- [Dedeham](https://github.com/Dedeham): song filters that stay when you come back
- [iSchack](https://github.com/iSchack): the Apple TV app, AirPlay on the Mac
- [xkd88](https://github.com/xkd88): AirPlay to an Apple TV and a HomePod stereo pair
- [eibhei](https://github.com/eibhei): favoriting the playing song from the widget and the Lock Screen
- [vieirabiel](https://github.com/vieirabiel): AAC streaming
- [LuckyRUS38](https://github.com/LuckyRUS38): picking up a queue on another device
- [robskaar](https://github.com/robskaar): Google Cast
- [ofopass](https://github.com/ofopass): the Compact Player
- [riemannsum41](https://github.com/riemannsum41): Frequently Played as albums
- [myedibleenso](https://github.com/myedibleenso): sign-in with an API key
- [julihuber0](https://github.com/julihuber0): CarPlay Favorites and multi-disc albums, and the fix for transcoded songs restarting
- [kingchamakh91-ctrl](https://github.com/kingchamakh91-ctrl): importing songs from Files
- [radenman87](https://github.com/radenman87): swiping between songs in landscape
- [starman-jp](https://github.com/starman-jp): the Autoplay switch
- [fddsmash](https://github.com/fddsmash): servers with their own certificate
- [bluesimusi](https://github.com/bluesimusi): every album on the Mac past the first 500, and Apple TV reports
- [geraud03](https://github.com/geraud03): no more screen saver on Apple TV while music plays
- [ksharizard](https://github.com/ksharizard): offline plays and playlist downloads on the Apple Watch
- [sx273](https://github.com/sx273): animated covers on the Lock Screen, and artist pages
- [typowastaken](https://github.com/typowastaken): lyrics that light up more smoothly
- [knitz10](https://github.com/knitz10): downloads three at a time, lyrics that follow your server, and many reports
- [loverlf](https://github.com/loverlf): lighter work for servers that convert songs
- [xndr78](https://github.com/xndr78): a switch for the heart in song lists

And to the people whose code is in Aura:

- [Wai Han](https://github.com/waihankan): the search keyboard that goes away on scroll, the round close button, the fix for two compile errors under Xcode 26.6, and download progress on song rows
- [rcky844](https://github.com/rcky844): iOS 18 and watchOS 11 support, the player bar on small screens, library actions in edit mode, and small-screen reports
- [AYDJI](https://github.com/AYDJI): Discover Daily, and the playlist widget
- [joetul](https://github.com/joetul): internet radio stations in the Library and CarPlay
- [santiagocento](https://github.com/santiagocento): music folders
- [robertoroig](https://github.com/robertoroig): Apple Watch fixes for smaller watches, and a Now Playing whose song opens its album and artist
- [maximevaillancourt](https://github.com/maximevaillancourt): two fixes for the Apple TV remote
- [giacolees](https://github.com/giacolees): artist and album links and the sidebar on the Mac
- [Anotuas](https://github.com/Anotuas): the A–Z rail on artists, albums and folders, and a Lock Screen that follows the sound

And to everyone whose coffees on [Ko-fi](https://ko-fi.com/adrbn) keep Aura going.

</details>

[GPL-3.0](LICENSE) © 2026 adrbn. You may share and change Aura under the same license; a modified version you
distribute must stay open under GPL-3.0.

<details>
<summary><b>Credits</b></summary>

- [LRCLIB](https://lrclib.net) for lyrics, [MusicBrainz](https://musicbrainz.org) for song credits, [Deezer](https://www.deezer.com)'s public catalogue for covers, artist photos, the Radar, previews and share links, and the iTunes Search API for share links too.
- Optional, with your own key: [Google Gemini](https://ai.google.dev) for lyrics translation and [Last.fm](https://www.last.fm) for listening statistics.
- Fonts: [Archivo](https://github.com/Omnibus-Type/Archivo) and Vavin, both under the SIL Open Font License 1.1.
- The iPhone, Duo, Mac and Apple TV pictures are real captures of the app playing the developer's own library; the Watch pictures are the app's own screens, drawn by `scripts/watch-screenshots.sh`.

</details>

<sub>Aura is not affiliated with Navidrome, Subsonic or Apple. All trademarks belong to their respective owners.</sub>
