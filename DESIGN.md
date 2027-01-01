# Aura design rules

The rules the iPhone app follows, for anyone (person or AI) who changes its screens. Each rule
was decided on the device by the owner; the reason is given when it isn't obvious. When a
rule and a screen disagree, the screen is the bug.

## Canvas

- Dark mode page colour is `#121212` (`Color.themeBg`), never pure black (unless the user picks
  the pure-black theme). `#1C1C1E` was tried and found too light.
- Every page has the tab roots' canvas: `.tabRootCanvas()`, the grey with the time-of-day glow
  at its top. Settings pages get it through `settingsPageBar`, sheets through `auraSheet()`.
  A page painted plain black is a bug.
- The workshop grid (`WorkshopGrid`) is for Home and the offline home only.
- Album, playlist, mix and radio pages are tinted from their artwork (`PageTint`), fading into
  the canvas.
- Sheets opened from Now Playing (queue, Add to Playlist, Credits) sit on the player's own
  cover colours, a step darker: `.coverSheet()`.
- Rejected, don't propose again: film grain, mesh or bloom backgrounds, grey "elevated" rows,
  negative tracking on titles, a wide hero card on Home.

## Titles

- Tab roots: big left title as the first scrolling row (`TabTitleRow`), no gap above it, and it
  scrolls away. Never the native large title, never a title that shrinks to the centre.
- Pages and sheets: the same big left title in the display face, `auraDisplay`
  (`SettingsPageTitle`, `ListPageHeader`, `SheetTitle`). The bar keeps only the back button.
- Settings: the first page holds the six tiles, the accent colour, then one row per page (white icon, current value on the right, nothing when there is none). Every setting lives on a page, never on the first one. Sheets and alerts sit on the `NavigationStack`, so they open from any page.
- A page title goes before `EnterRows`, never inside it: inside, it lands in a grey card.
- Sheets close with an `xmark` at the top left.

## Type

- Display face for page titles only. Everything else is SF Pro, the normal design (not
  Rounded).
- One font size per line of a row. No truncation with "…" anywhere: a text that can be too long
  scrolls between faded ends (`MarqueeText`, or `Marquee` around linked names), on the playing
  song, in players and in short lists. Only the 20 000-row Songs list still cuts: marquees there
  cost frames.
- Button labels must fit in all 29 languages: short translations, plus `lineLimit(1)` and
  `minimumScaleFactor`.

## Separators and punctuation

- The middle dot " · " only in short info lines ("2017 · Pop", "12 songs · 45 min", the Home
  stats line). Never in names, titles, credits, playlist names or sentences. Two exceptions:
  a mix saved as a playlist, "Energy Mix · Dec 29", and a radio, "Radio · Forever".
- Artists shown as links (Now Playing, page headers) are separated by " · ", as in 1.12 and
  1.13: each name is a link and the dot marks where one ends. Plain artist text in rows uses
  commas.
- A page header's title is shown whole, on as many lines as it takes; its artist line scrolls.

## Lists

- Lists of thousands of rows (Songs) use `HostedRows`, a UICollectionView. SwiftUI's `List` built
  all 22 000 rows on every sort.
- Search in a list is a magnifier in the bar (`BarSearchField`), never the system's drawer over the title. In the Duo's side column it opens in a bubble. It's filled while a search is kept.
- Rows beside the letter rail hide the system's arrow (`.navigationLinkIndicatorVisibility(.hidden)`, on each row: on the list it does nothing).
- Sorts are chips (`ListChip`) under the title. They stay still when they fit; only a row too
  long for the screen scrolls sideways.
- Rows fade in and out at the edges (`scrollEnter`). Their separator and, on Settings pages,
  their card fade with them.
- The song playing is marked the same way in every list, the history
  included: `PlayingSign`, four uneven bars that drop to dots on a pause, on a darkened cover (or
  in place of its number) and its title in `accentColor.playing`. Never by colour alone: on a
  page tinted by a grey cover that colour is white, like every other title.
- The letter rail on the right shows only the current letter at rest; the whole rail comes up
  under the finger, with a magnifying bell curve and a haptic tick per letter.
- No scroll bars anywhere.
- `scrollEnter` goes inside the `if`, never around a section that can be empty: the stack keeps
  its spacing around it, and leaves a gap.
- An empty state in a list row needs `.fixedSize(horizontal: false, vertical: true)`, or its title
  is cut.
- Cover pages on `HostedRows` hide the top edge effect, don't clip, and their cells ignore the
  safe area.
- Search on a list page is a magnifier beside the back button that opens into a field
  (`BarSearchField`), not a band of its own.

## Buttons

- One filled button per page, the page's main action (`KeyPrimaryButton`). Optional actions are
  bordered capsules, never filled.
- Destructive actions are red.
- Icons in bars are white, not accent-coloured.
- Accent colour comes from the theme (`Color.appAccent`, `\.appAccentColor`), never
  `Color.accentColor` or system blue. A sheet hung from the app root doesn't inherit the tint:
  give it `.appAccented()` (AuraApp.swift).

## Keys and accounts

Every page that takes a key or an account (Gemini, Ticketmaster, Last.fm, ListenBrainz, slskd,
Lidarr, client certificate) follows one model, in `LegacyGlass.swift`:

1. `KeyStatusBanner` on top: a result, not a button. Green when it works, red with the reason
   when refused, orange for a warning, grey while checking, with the time it was checked.
2. The fields, with Paste inside the key field (`KeyField`).
3. `KeyPrimaryButton` alone in its section.
4. `KeyGetLink`, small, for where to get a key.

The check runs by itself when the page opens.

## Notifications

A glass pill under the Dynamic Island (`ToastManager`), cover inset from its rounded corner.

## Now Playing

- Six buttons on the bottom bar, never fewer. Its spacing is fixed as at commit d6dad4a.
- The timeline only moves when you drag from the playing point; a tap on it does nothing (lyrics
  lines still jump).
- The translate button has no circle behind it and isn't accent-coloured.
- The backdrop is the cover, blurred and veiled; a song with no cover gets its placeholder's
  gradient, never black.
- No zoom transition into the player.

## Pages and rows

- Artist pages open on a full-bleed portrait, zoomed on the face, the name low-left in the rows'
  16 pt column. No dark scrim over the photo.
- Home: square sections at 128 pt (mixes keep their size), Favorite Songs and Recently Played as
  rows, the Wrapped card at the end of Made For You from 1 December to 13 January.
- Every page ends above what floats at the foot (mini player, download card, selection bar),
  online and offline. Rows of its own: `ListEndSpacer()` as the last row plus
  `.followsFetchCard()`. Settings forms and grouped lists: `.endsAboveBottomChrome()`, which
  always keeps the card's room. A UIKit list: `footRoom`. Never a hand-written padding.
- Library tiles: name bottom-left, white text, accent icons; a count or a year under the name
  when there's one.
- A missing cover is the centred note on a gradient (`PlaceholderCoverView`), not a cropped glyph.
- `displayTitle` always goes with `displayArtist?.displayCredit`: the first drops "(feat. X)", the
  second credits X. Raw `title` goes with raw `artist`.
- Home shows as soon as its shelves are in; slow counts (albums) arrive after.
- Onboarding pages taller than the screen scroll, with a faded foot (`scrollsIfTall`).
- Imported songs carry an iPhone mark where downloads carry their badge.

## Navigation

- A tab tapped again scrolls its page to the top; tapped once more, it goes back one page.
- The edge swipe back works on every pushed page, cover pages included.
- The back button and the page's name stay on screen while scrolling (`auraBarStays`): iOS 27
  folds the bar away on an iPhone Duo.
- Long press on a song, album or card opens the same menu as anywhere else, and lifts only the
  card pressed.

## Offline and imports

- Offline, every screen has the same design and the same features as online, short of what needs
  the server.
- Imported songs are completed from Deezer through a review the user confirms
  (`ImportReview`); the file itself is never rewritten.

## Words

- UI in 29 languages (English + 28). Every new string goes into all of them.
- One `Localizable.xcstrings` for the app, Mac, TV, watch and widget. Permission texts live in each
  app's `InfoPlist.xcstrings`. After adding text, compare the compiler's `*.stringsdata` with the
  catalog.
- French says "vous" everywhere; only Wrapped says "tu".
- Short, plain sentences. No marketing words ("seamless", "powerful"), no emoji labels.
- Replies to users on GitHub or the App Store: two or three warm sentences.

## Right to left (Arabic, Hebrew)

- Everything mirrors, except what plays: seek bar, transport buttons, equalizer graph and the
  landscape clock stay left to right in every language (`.environment(\.layoutDirection, .leftToRight)`).
- A play triangle always points right: `layoutDirectionBehavior { .fixed }` on the shape.
- A long name scrolls the way its own writing reads (`String.writingDirection`), not the app's.
- A finger's movement is always counted left to right, but SwiftUI's `offset(x:)` counts from the
  leading side: multiply by `layoutDirection.sign`, or the view flees the finger.
- Window insets are `leading` and `trailing` (`PlatformScreen.Window.shared.sides`), never left and right.
- A photo placed with an offset (a face, a crop) carries `.environment(\.layoutDirection, .leftToRight)`: its offset is counted from the left edge.
- Look at a page in Arabic with `-AppleLanguages "(ar)" -AppleLocale ar_SA`.

## Performance

- Nothing heavy in a view's `body`: sort, filter and index off the main thread, keep the result.
- A list row opens its page by value (`NavigationLink(value:)`), never with the page built inside the
  row: Genres searched the whole library once per row on every scroll and sort.
- Measure lag with Instruments on the device (Time Profiler) before guessing.

## Other devices

- iPhone Duo: the player is a 440 pt column when unfolded. Open or closed, a side column holds the
  clock and the tabs: photos run under it (`bleedsUnderSideColumn()`), gradients too
  (`bleedsSideways()`), with `SideColumnShade` over them.
- Sizes come from `PlatformScreen.size` and `contentWidth`, never `UIScreen.main.bounds`: on the
  Duo that keeps the closed screen's size.
- iPad and the unfolded Duo (regular width): every cover page uses the one `CoverHero`, the cover
  square at the left (a third of the width, 220 to 340 pt), name in 44 pt display, credit, info
  line and buttons at its right, on the colour of the cover's foot. No second header per page.
- iPhone on its side: large cover (half the width at most) and big buttons; a tap on the time makes it grow while the cover
  shrinks to the foot; a tap on the cover opens the lyrics; a swipe changes song.
- Landscape lyrics follow the player's rules, from `LyricWordTiming`: one line is always held
  (halfway through a break it becomes the coming line, dimmed until it is sung), word by word
  when the setting is on, and one font size, scaled, so a line never wraps again when its turn comes.
- Apple Watch: blurred cover backdrop; the player is four pages side by side, one job each: switches, player, lyrics, up next. The player page holds the whole cover beside the title and the artist (never full width under them) and the transport, with the library and the volume in its top corners and nothing at the foot but the dots. Switches are round, named, white when on; "Play on" and "More" wait among them. A list on one of the four pages dissolves above the dots. A page starts with its first element, right under the clock: no page title, search is an icon at the top. No back button either: a swipe from the left edge goes back (`edgeBack`), and nothing sits within the display's rounded corner. The first lyric line stays blurred until it's sung, and the blur setting is the iPhone's. On the watch face: the cover in a ring that fills with the song, or cover, title and artist on the wide place; the app's glyph alone when nothing plays. A long press on any row opens its options; When the watch dims (Always On) the page stays as it is: no second dimming of ours, and whatever has its time (a lyric line) still changes on time, through a `TimelineView` whose moments are known ahead.
  its buttons stay as they are.
- A large cover is square only on a tall iPhone: it never takes more than 47 % of the screen's height (`CoverHeroKit.phoneHeight`), so a closed iPhone Duo keeps Play and the first songs on screen.
- A page in its cover's colour gives it to the bottom bar with `.tintsBottomChrome(_:)`, never by setting `BottomChrome.shared.pageTint` itself: the page underneath leaves after the new one appears.

## Lyrics sync page

- The page is for the lyrics: the controls take three rows and no more (steps and what a tap
  moves, the bar with 5 s either way, Undo + Now + Play). A new tool joins a row or a menu.
- Why a greyed tool can't run is said when it is tapped, not printed on the page.

## Process

- Judge on the device, not in a mockup. Mockups live in the claude.ai design canvas.
- Verdicts are not vetoes: an idea the owner brings back is to be tried, not refused because it
  was once rejected.

## Around the bars (2026-12-26)

- The blur behind the bottom bar has no tint of its own: over an empty page it can't be seen. Never a system material there, which turns #121212 grey. It goes away with the folded bar.
- Every card floating above the tab bar uses `.pillFrame()`: as wide as the player under it, and right over it.
- The ring of a download is white (`Color.primary`), never the accent colour. Its title scrolls (`MarqueeText`).
- A sub-page's title sits right under the back button: `listPageBar` / `settingsPageBar`, no empty band above.
- Read the status bar's height from `TabChrome.windowSafeTop` in a body, never in a stored constant: an iPhone Duo changes it as it unfolds.
- A large cover with no photo is one white symbol on its colour (`HeroSymbol`, ratio `CoverHeroKit.drawingRatio`). Never the small card's cover blown up: its words would repeat the page title.
