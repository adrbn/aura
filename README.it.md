<div align="center">

<img src="docs/assets/icon.png" width="72" height="72" alt="Icona dell'app Aura">

# Aura

**Il tuo server musicale, sul tuo iPhone, iPad, Apple Watch, Mac e Apple TV.** Un player nativo per Navidrome e Subsonic:
streaming lossless, testi che si accendono parola per parola, mix creati da ciò che ascolti davvero e tutta la tua libreria offline.

<a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github"><img src="docs/assets/badge-appstore-en.svg" alt="Scarica su App Store" height="48"></a>&nbsp;&nbsp;
<a href="https://ko-fi.com/adrbn"><img src="docs/assets/kofi-support.png" alt="Sostienimi su Ko-fi" height="48"></a>
<br><br>
<a href="https://github.com/adrbn/aura/releases/latest"><img src="docs/assets/btn-download.svg" alt="Scarica l'IPA" height="40"></a>&nbsp;
<a href="https://github.com/adrbn/aura/releases/tag/v2.0.0-build.675"><img src="docs/assets/btn-mac.svg" alt="Scarica per Mac" height="40"></a>
<br>
<a href="#cosa-fa"><img src="docs/assets/btn-features.svg" alt="Funzioni" height="40"></a>&nbsp;
<a href="#compilare-dai-sorgenti"><img src="docs/assets/btn-source.svg" alt="Compilare dai sorgenti" height="40"></a>
<br><br>
<img src="docs/assets/pages.svg" alt="Quattro pagine di Aura affiancate, playlist, album e Radar, ognuna del colore della sua copertina" width="100%">
<br><br>

[![iOS e iPadOS 18+](https://img.shields.io/badge/iOS%20%2F%20iPadOS-18%2B-EB534D?style=flat-square&labelColor=121212&logo=apple&logoColor=white)](#scarica-aura)
[![macOS 26+](https://img.shields.io/badge/macOS-26%2B%20anteprima-EB534D?style=flat-square&labelColor=121212&logo=apple&logoColor=white)](#scarica-aura)
[![watchOS 11+](https://img.shields.io/badge/watchOS-11%2B-EB534D?style=flat-square&labelColor=121212&logo=apple&logoColor=white)](#scarica-aura)
[![tvOS 26+](https://img.shields.io/badge/tvOS-26%2B-EB534D?style=flat-square&labelColor=121212&logo=apple&logoColor=white)](#scarica-aura)
[![Navidrome / Subsonic](https://img.shields.io/badge/server-Navidrome%20%2F%20Subsonic-EB534D?style=flat-square&labelColor=121212)](#scarica-aura)
[![Elencata su navidrome.org](https://img.shields.io/badge/elencata%20su-navidrome.org-EB534D?style=flat-square&labelColor=121212)](https://www.navidrome.org/apps/)
[![Nessun tracciamento](https://img.shields.io/badge/tracciamento-nessuno-EB534D?style=flat-square&labelColor=121212)](#privacy)
[![Ultima versione](https://img.shields.io/github/v/release/adrbn/aura?include_prereleases&filter=v*&style=flat-square&labelColor=121212&color=EB534D&label=versione)](https://github.com/adrbn/aura/releases/latest)
[![Licenza GPL-3.0](https://img.shields.io/badge/licenza-GPL--3.0-EB534D?style=flat-square&labelColor=121212)](LICENSE)

<sub><a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github">Su App Store</a> come <b>Aura: Navidrome Music Player</b> · Gratuita e open source · Usa il tuo server</sub>

[English](README.md) · [Français](README.fr.md) · [Español](README.es.md) · [Deutsch](README.de.md) · Italiano · [Português (Brasil)](README.pt-BR.md) · [日本語](README.ja.md) · [简体中文](README.zh-Hans.md) · [한국어](README.ko.md) · [Русский](README.ru.md)

</div>

---

Aura riproduce la musica del tuo server. Collegala a Navidrome, o a qualsiasi server che parli l'API Subsonic, e la tua
libreria è sul tuo iPhone, sul tuo iPad, sul tuo Apple Watch, in CarPlay, sul tuo Mac e sulla tua Apple TV: in streaming nella qualità
originale, con i testi a tempo, mix creati da ciò che ascolti davvero, un Radar delle nuove uscite dei tuoi artisti, e
tutto ciò che scarichi resta lì anche senza segnale.

> **Aura è un client, non un servizio musicale.** Si collega a un server Navidrome o compatibile con Subsonic che è tuo
> o a cui hai accesso. Riproduce la tua libreria; non ospita, non fornisce e non cerca musica per te.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/aura-hero-light.svg">
    <img src="docs/assets/aura-hero.svg" alt="Aura su una Apple TV, un Mac, un iPad, un Apple Watch, un iPhone Duo aperto e un iPhone, in schermate dell'app: Home, playlist, In riproduzione, testi sincronizzati e un album" width="720">
  </picture>
</p>

## Cosa fa

<img src="docs/assets/bands-it.svg" alt="Gli album si aprono sulla copertina. Da bordo a bordo, e tutta la pagina prende i suoi colori. Lossless, dal tuo server. I tuoi file FLAC e ALAC originali, da Navidrome o da qualsiasi server Subsonic. Anche le playlist, con la tua foto. Ordinale, filtrale, o importa una cartella e ascolta senza server. Un nuovo mix ogni giorno. Scoperte del giorno sceglie trenta brani per te. Il Radar segue i tuoi artisti. Le nuove uscite di chi ascolti, in un solo posto. Testi a tempo con il brano. Parola per parola o riga per riga, con la traduzione sotto ogni riga." width="100%">

<table>
  <tr>
    <td valign="top" width="50%"><b>Lossless, con un vero equalizzatore</b><br>FLAC e ALAC restano lossless, oppure 128, 192 o 320 kbps su una linea lenta. Dieci bande da 32 Hz a 16 kHz, profili AutoEq per le tue cuffie, una sola curva da trascinare, 15 preset, ReplayGain.</td>
    <td valign="top" width="50%"><b>Testi a tempo</b><br>Parola per parola quando il tuo server ha i tempi di ogni parola, riga per riga altrimenti. Prima dal tuo server, poi da <a href="https://lrclib.net">LRCLIB</a>. Tocca una riga per saltarci.</td>
  </tr>
  <tr>
    <td valign="top" width="50%"><b>Fatto per te</b><br>Mix per momento della giornata, umore e genere, ognuno con la sua copertina, e Nonstop, un mix senza fine di brani che ti piacciono, vicini a te e mai ascoltati. Mix istantaneo avvia una radio da qualsiasi brano o artista. Wrapped racconta il tuo anno in diciotto slide, da ListenBrainz, Last.fm o da questo iPhone, con una scheda da condividere e un link per confrontarlo con un amico.</td>
    <td valign="top" width="50%"><b>Radar</b><br>Le uscite del mese degli artisti che ascolti di più. Ciò che ha il tuo server si ascolta per intero; il resto come anteprime di 30 secondi.</td>
  </tr>
  <tr>
    <td valign="top" width="50%"><b>Tutto offline</b><br>Scarica un brano, un album, una playlist o l'intera libreria, ognuno nella sua qualità. Senza segnale, libreria, ricerca e riproduzione continuano a funzionare.</td>
    <td valign="top" width="50%"><b>Apple Watch e CarPlay</b><br>In riproduzione, testi, A seguire e la libreria al polso, con la Digital Crown sul volume. CarPlay nella versione App Store.</td>
  </tr>
</table>

## Novità della 2.0

<img src="docs/assets/two-point-zero.svg" alt="2.0, ogni cifra riempita con una copertina, sopra tre iPhone: After Hours di The Weeknd, Hurry up, We&#x27;re Dreaming di M83 e una playlist" width="100%">
<br><br>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/new-it-light.svg">
  <img src="docs/assets/new-it.svg" alt="Pagine del colore della copertina. Album, artisti, playlist e mix si aprono sulla loro immagine, da bordo a bordo. Nessun server per iniziare. Importa brani o intere cartelle da File. Orizzontale. La copertina, il brano e comandi grandi, per la scrivania o l’auto. Testi sincronizzati a orecchio. Sposta una riga, la sua strofa o tutto ciò che segue. Un nuovo lettore su Apple Watch. Il testo e i brani successivi sono a un gesto. Copertine animate sulla schermata di blocco. Con iOS 26. 29 lingue. Arabo, ebraico, indonesiano e vietnamita sono nuovi." width="100%">
</picture>

[Tutte le novità di Aura 2.0](https://github.com/adrbn/aura/releases/tag/v2.0.0-build.675)

## Tutte le funzioni

**Ascolto**

- **Una coda in cui vedi cosa arriva**, al posto della copertina: riproduci successivo, aggiungi in fondo, trascina per riordinare. Quando un album o una playlist finisce, la riproduzione automatica continua con brani simili.
- **Riproduzione senza pause** o una dissolvenza incrociata da 1 a 12 secondi, casuale, ripeti uno o tutti, e un timer di spegnimento che si ferma dopo un tempo scelto o a fine brano.
- **Qualsiasi formato del tuo server**: WMA, APE, WavPack, DSD e altri vengono convertiti in MP3 dal tuo server. Una qualità a parte per la rete cellulare e una cache di streaming fino alla dimensione che scegli.
- **Fatto per te, a modo tuo**: ogni mix attivo o no, i generi usati dai mix per genere, e 25, 50 o 100 brani per mix.
- **Velocità** da 0,75× a 2×, e **tonalità** un semitono alla volta, come su un giradischi. **SharePlay** su FaceTime, tutti in streaming dallo stesso server.

**Testi**

- **Pronti in tempo**: il testo del brano successivo viene recuperato prima che inizi. Per un duetto, un remix o un'altra versione, Aura controlla che corrisponda alla versione in riproduzione.
- **Da correggere tu**: sposta i tempi se le cuffie Bluetooth sono in ritardo, sincronizza tu il testo di un brano con un tocco per riga, oppure lascia che Aura lo sincronizzi a orecchio: ascolta il brano sull'iPhone e colloca ogni riga e ogni parola, anche per testi senza tempi. Se si sfasa, sposta una riga, la sua strofa o tutto il seguito.
- **Traduzione**, facoltativa, sotto ogni riga, con Gemini di Google e una tua chiave API gratuita. Viene inviato solo il brano su cui tocchi traduci: le sue righe, il titolo e l'artista.

**La tua libreria**

- **Un'unica ricerca** tra brani, album, artisti e playlist che perdona gli errori di battitura, eseguita sull'iPhone su tutta la tua libreria, con `artist:`, `album:`, `genre:` e `year:` a un tocco. Incolla il link di un brano da un altro servizio per trovarlo qui, e filtra gli elenchi di brani per lingua della musica. Anche una riga del testo trova il suo brano.
- **Playlist a modo tuo**: a griglia o a elenco, filtri, copertine dalle tue foto, cartelle con nomi come `Cartella/Nome`, una sezione Suggerimenti e Aggiungi brani, Annulla e Rimuovi duplicati, che tiene la prima copia di ogni brano. Salva qualsiasi radio come playlist; le modifiche vanno al tuo server.
- **Valutazioni, scrobbling e modifiche alle playlist** vanno al tuo server, e aspettano sull'iPhone mentre sei offline, anche i preferiti. Tieni una playlist scaricata: i suoi nuovi brani si scaricano da soli.
- **Cartelle e playlist smart**: sfoglia e riproduci la tua musica com'è archiviata sul server, e scrivi playlist come regole (genere, artista, anni, valutazione, riproduzioni, preferiti, aggiunti di recente) che Aura riempie. **Statistiche di ascolto** per qualsiasi mese o anno.
- **Più server**, ognuno con un indirizzo facoltativo per la rete di casa e intestazioni personalizzate, e più cartelle musicali insieme. Accesso con password o con una chiave API OpenSubsonic. Funzionano anche i server con un proprio certificato.
- **Pagine nel colore della loro copertina**, loghi degli artisti sopra le foto degli artisti, copertine animate, album su più dischi, tag di ordinamento, e ordinamenti che restano. Album, artisti, playlist e mix si aprono sulla loro copertina, da bordo a bordo.
- **I tuoi file**: importa brani o intere cartelle dall'app File, anche senza server.

**Intorno all'iPhone**

- **iPad**: pensata per lo schermo grande, con il testo o la coda accanto alla copertina in orizzontale, e anche il widget.
- **Schermata di blocco, Centro di Controllo, Dynamic Island, AirPlay e Google Cast**, con salti di 15 secondi sulla schermata di blocco se li preferisci, e i widget In riproduzione e Playlist per la schermata Home.
- **Siri e Comandi Rapidi**: riproduci un artista, un album, un brano, una playlist o un genere per nome, metti in coda, metti mi piace, salta. **Link `aura://`** per Comandi Rapidi.
- **iPhone, Mac e Apple TV riproducono l'uno sull'altro** sulla stessa Wi-Fi: manda la musica da uno all'altro, controllala da qualsiasi di essi (controlli, coda, volume) e vedi cosa suona l'altro in un secondo mini player. I tuoi AirPods restano con il dispositivo che suona.
- **Link di condivisione** che aprono un brano su altri servizi.
- **Orizzontale**: la copertina, il brano e comandi grandi. Scorri per cambiare brano, tocca l'ora per ingrandirla o leggi il testo.
- **A modo tuo**: chiaro o scuro, qualsiasi colore di accento, pannelli e sezioni della Home nel tuo ordine e layout per l'iPhone Duo.
- **29 lingue**: inglese, francese, italiano, spagnolo, catalano, tedesco, olandese, portoghese (Portogallo e Brasile), svedese, norvegese, danese, finlandese, polacco, ceco, rumeno, ucraino, russo, greco, turco, thailandese, giapponese, coreano, arabo, ebraico, indonesiano, vietnamita e cinese (semplificato e tradizionale).

## Su ogni dispositivo

**iPhone**

<p align="center">
  <img src="docs/assets/shots-ios.webp" width="100%" alt="L'app per iPhone: In riproduzione, Home con i mix, una radio, testi sincronizzati, una pagina artista, la Libreria, i download con CarPlay e Apple Watch, e la privacy" />
</p>

**Apple Watch**

<p align="center">
  <img src="docs/assets/shots-watch.webp" width="64%" alt="L'app per Apple Watch: In riproduzione, testi, A seguire e la Libreria" />
</p>

**CarPlay** (versione App Store): Home con i mix e il Radar, album a griglia di copertine, le tue playlist, tutti gli
artisti dalla A alla Z, le stazioni radio internet del tuo server, un pannello Scaricato e le tue playlist offline che
suonano senza connessione, e un pulsante Radio che prosegue il brano con musica simile.

**Mac** (macOS 26): dallo stesso codice dell'app per iPhone. Tutta la libreria in una finestra con barra
laterale; A seguire come pannello laterale da riordinare trascinando, con il clic destro per Riproduci successivo, Avvia
radio, valutazione e download; testi a schermo intero; Radar, Wrapped, download, l'equalizzatore e un player nella barra dei menu.

<p align="center">
  <img src="docs/assets/mac-1-home.webp" width="49%" alt="Aura per Mac: Home con gli album recenti e i mix Fatto per te, la barra laterale e la barra del player" />
  <img src="docs/assets/mac-2-album.webp" width="49%" alt="Aura per Mac: la pagina di un album nel colore della sua copertina, con i suoi brani e la barra del player" />
</p>

**Apple TV** (tvOS 26, su App Store): Home con i mix, la Libreria con ordinamenti e filtri, la Ricerca, le pagine di album e artista, e In riproduzione a schermo intero sulla copertina sfocata, con il testo che segue il brano. Dopo cinque secondi senza telecomando i controlli svaniscono e restano solo copertina, brano e testo, che si può ingrandire dalla TV, dall'iPhone o dal Mac.

<p align="center">
  <img src="docs/assets/tv-1-lyrics.webp" width="49%" alt="Aura su Apple TV: In riproduzione con il testo sincronizzato, controlli nascosti" />
  <img src="docs/assets/tv-2-ambient.webp" width="49%" alt="Aura su Apple TV: senza testo, copertina e brano al centro" /><br>
  <img src="docs/assets/tv-3-home.webp" width="49%" alt="Aura su Apple TV: Home con i mix" />
  <img src="docs/assets/tv-4-library.webp" width="49%" alt="Aura su Apple TV: la Libreria" />
</p>

**iPhone Duo**: aperto, In riproduzione tiene il player a sinistra con il testo o la coda accanto.

<p align="center">
  <img src="docs/assets/shots-duo.webp" width="100%" alt="Aura aperta sull'iPhone Duo: In riproduzione con la coda e la sua intestazione A seguire accanto al player, e la pagina di un album con la copertina a sinistra e il titolo e i pulsanti accanto" />
</p>

## Scarica Aura

Tutto gratuito, senza account e senza acquisti in-app.

| | App Store | IPA (sideload) | Mac (anteprima) |
|---|---|---|---|
| Funziona su | iPhone, iPad, Apple Watch, CarPlay, Apple TV | iPhone, iPad, Apple Watch | Mac |
| Richiede | iOS 18, iPadOS 18, watchOS 11, tvOS 26 | iOS 18, iPadOS 18, watchOS 11, uno strumento di sideload | macOS 26, Apple silicon o Intel |
| CarPlay | Sì | No: rifirmare toglie l'autorizzazione CarPlay di Apple | – |
| Get It (Soulseek tramite il tuo [slskd](https://github.com/slskd/slskd)) | No | Facoltativo, Impostazioni → Developer Options | Facoltativo, Impostazioni → Developer |
| Controllo NetEase dei tempi dei testi | No | Sì | Sì |
| Download | [App Store](https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github) | [Ultimo IPA](https://github.com/adrbn/aura/releases/latest) | [DMG per Mac](https://github.com/adrbn/aura/releases/download/v2.0.0-build.675/Aura-mac-2.0.0-build.675.dmg) |

Su iOS da 15 a 17? [rcky844](https://github.com/rcky844) mantiene una versione non ufficiale per i dispositivi più vecchi: [ancient-ios-support](https://github.com/rcky844/aura/tree/ancient-ios-support).

Lo streaming della tua libreria richiede un server [Navidrome](https://www.navidrome.org), o qualsiasi server che parli l'API Subsonic
1.16.1 (le estensioni OpenSubsonic vengono usate quando offerte). Non hai ancora un server? Prova la demo pubblica di
Navidrome: `https://demo.navidrome.org`, utente `demo`, password `demo`.

<details>
<summary><b>Installare l'IPA</b></summary>

1. Installa uno strumento di sideload sul tuo iPhone: [AltStore](https://altstore.io), [SideStore](https://sidestore.io) o Feather.
2. Scarica `Aura-v<version>-build.<number>.ipa` dall'[ultima release](https://github.com/adrbn/aura/releases/latest). Ogni release indica il suo checksum SHA-256.
3. Apri l'IPA nello strumento di sideload e installala.
4. Al primo avvio iOS blocca l'app: vai in **Impostazioni → Generali → VPN e gestione dispositivi** e autorizza il profilo sviluppatore.
5. Apri Aura e inserisci l'indirizzo del tuo server, il nome utente e la password.

Installare una nuova IPA sopra un sideload precedente mantiene server, password, download e fissati. Con un Apple ID
gratuito la firma scade dopo 7 giorni e lo strumento di sideload deve rinnovarla; è un limite di iOS, non di Aura.

</details>

<details>
<summary><b>Installare l'app per Mac</b></summary>

1. Scarica [`Aura-mac-2.0.0-build.675.dmg`](https://github.com/adrbn/aura/releases/download/v2.0.0-build.675/Aura-mac-2.0.0-build.675.dmg) dalla [release per Mac](https://github.com/adrbn/aura/releases/tag/v2.0.0-build.675), che indica il suo checksum SHA-256, e aprilo.
2. Trascina **Aura** su **Applicazioni**.
3. Apri Aura. L'app è firmata con un Developer ID e autenticata da Apple, quindi si apre come qualsiasi altra app.
4. Inserisci l'indirizzo del tuo server, il nome utente e la password.

L'app per Mac è un'anteprima: l'app per iPhone è quella testata ogni giorno.

</details>

<details>
<summary><b>Cosa fanno Get It e il controllo NetEase</b></summary>

**Get It** recupera ciò che manca alla tua libreria: un'uscita del Radar, un risultato Deezer in Cerca, i brani mancanti
di un album che hai solo in parte (uno alla volta, o con Recupera tutto), o il cuore su un'anteprima in In
riproduzione. Aura trova l'uscita su Soulseek tramite il tuo slskd, la scarica e aspetta che il tuo server la aggiunga,
mostrando ogni passaggio sullo schermo. Niente passa dal server di qualcun altro. Scarica solo musica di cui hai i
diritti.

Il **controllo NetEase** chiede al catalogo di NetEase, per titolo, artista e durata, testi sincronizzati sulla
registrazione esatta, perché le fonti di testi spesso archiviano un remix con i tempi dell'originale.

Le versioni sideload possono anche seguire una watchlist di SoulSync dal Radar, e scrivere sul tuo server i testi che
sincronizzi a mano come file `.lrc` tramite File Browser.

</details>

## Compilare dai sorgenti

<details>
<summary><b>Clonare, firmare, scegliere uno schema</b></summary>

```bash
git clone https://github.com/adrbn/aura
cd aura
open Aura/Aura.xcodeproj
```

- Xcode 26 o successivo (gli archivi per App Store sono fatti con Xcode 27).
- Scegli il tuo team in Signing & Capabilities, e imposta l'impostazione di build `AURA_BUNDLE_BASE`, a livello di progetto, su un bundle identifier tuo. I target di widget, app per Watch e Mac ne derivano il proprio.
- Schemi e configurazioni:
  - **Aura**, con `Debug` e `Release`: la versione sideload, con Get It e il controllo NetEase.
  - **Aura-AppStore**, con `Release-AppStore`: compilata con il flag `APPSTORE_BUILD`, che esclude le funzioni solo sideload.
  - **Aura-mac**: l'app per Mac.
  - **Aura-tv**: l'app per Apple TV.
- CarPlay richiede l'autorizzazione `carplay-audio` di Apple sul tuo team.
- `scripts/watch-screenshots.sh` disegna le pagine dell'app per Watch su un Mac, senza Watch né simulatore.

I font (Vavin e Archivo, entrambi con licenza SIL OFL 1.1) sono nel repository, quindi un clone appena fatto compila
senza aggiungere nulla.

Le immagini di questa pagina sono create da [`docs/assets/make_svgs.py`](docs/assets/make_svgs.py) (Python, solo
libreria standard): `python3 docs/assets/make_svgs.py && python3 docs/assets/make_pages.py` rigenera tutti gli SVG dalle schermate reali conservate in
piccolo in `docs/assets/readme-src/`.

</details>

## Privacy

Aura non ha account né analisi, e non invia nulla allo sviluppatore. Le password dei server sono conservate nel
Portachiavi. L'app parla con il tuo server e con i servizi pubblici elencati nella
[informativa sulla privacy](https://aura.adrbn.dev/privacy.html), che dice esattamente cosa riceve ciascuno.

## Come è stata usata l'IA

Aura è un progetto di una sola persona, costruito con Claude Code, l'assistente di programmazione di Anthropic, che ha
scritto la maggior parte del codice a partire dalle mie descrizioni. Ho deciso io cosa fa Aura e che aspetto ha, ho
letto le modifiche e ho testato le versioni sul mio iPhone, con la mia libreria. Ogni modifica è nella cronologia dei
commit, con un messaggio che dice cosa fa e perché.

## Contribuire e sostenere

Bug e richieste di funzioni: [issues](https://github.com/adrbn/aura/issues); le legge una persona. Le pull request sono
benvenute, e il [registro delle modifiche](CHANGELOG.md) (in inglese) dice cosa è cambiato e perché. Aura è gratuita, e
resterà gratuita. Se si guadagna un posto nella tua schermata Home:

<a href="https://ko-fi.com/adrbn"><img src="docs/assets/btn-tip.svg" height="64" alt="Offrimi un caffè su Ko-fi"></a>

Una stella sul repository aiuta anche altre persone a trovarla.

### Grazie

Alle persone le cui segnalazioni e idee hanno dato forma ad Aura:

- [willvebert](https://github.com/willvebert): i pulsanti e la navigazione indietro di CarPlay, la ricerca con Siri, i generi esclusi dai mix
- [dominak3](https://github.com/dominak3): il cambio automatico di server, i pulsanti del player personalizzabili, i download dei Preferiti, il mini player che segue il gesto, il ceco e molte segnalazioni di bug
- [eibhei](https://github.com/eibhei): aggiungere ai preferiti il brano in riproduzione dal widget e dalla schermata di blocco
- [vieirabiel](https://github.com/vieirabiel): lo streaming in AAC
- [LuckyRUS38](https://github.com/LuckyRUS38): riprendere la coda su un altro dispositivo
- [robskaar](https://github.com/robskaar): Google Cast
- [ofopass](https://github.com/ofopass): il player compatto
- [riemannsum41](https://github.com/riemannsum41): Ascoltati spesso per album
- [myedibleenso](https://github.com/myedibleenso): l'accesso con chiave API
- [julihuber0](https://github.com/julihuber0): i Preferiti e gli album multidisco in CarPlay, e la correzione dei brani transcodificati che ripartivano
- [rcky844](https://github.com/rcky844): il supporto a iOS 18 e watchOS 11, la barra del player sugli schermi piccoli e le azioni della libreria in modalità modifica
- [AYDJI](https://github.com/AYDJI): le Scoperte del giorno, e il widget playlist
- [joetul](https://github.com/joetul): le radio internet nella Libreria e in CarPlay
- [santiagocento](https://github.com/santiagocento): le cartelle musicali
- [robertoroig](https://github.com/robertoroig): le correzioni per gli Apple Watch più piccoli, e un In riproduzione il cui brano apre il suo album e il suo artista
- [nClarke0101](https://github.com/nClarke0101): le intestazioni HTTP personalizzate, i download sull'Apple Watch
- [DMcWetty](https://github.com/DMcWetty): più cartelle musicali insieme
- [Dedeham](https://github.com/Dedeham): filtri dei brani che restano quando torni
- [kingchamakh91-ctrl](https://github.com/kingchamakh91-ctrl): l'importazione di brani dall'app File
- [radenman87](https://github.com/radenman87): lo scorrimento tra i brani in orizzontale
- [starman-jp](https://github.com/starman-jp): l'interruttore della riproduzione automatica
- [fddsmash](https://github.com/fddsmash): i server con un proprio certificato
- [bluesimusi](https://github.com/bluesimusi): tutti gli album sul Mac oltre i primi 500, e segnalazioni su Apple TV
- [geraud03](https://github.com/geraud03): niente più salvaschermo su Apple TV durante la musica
- [ksharizard](https://github.com/ksharizard): gli ascolti offline e le playlist scaricate su Apple Watch
- [sx273](https://github.com/sx273): le copertine animate sulla schermata di blocco, e le pagine degli artisti
- [typowastaken](https://github.com/typowastaken): testi che si illuminano con più dolcezza
- [knitz10](https://github.com/knitz10): tre download alla volta, testi che seguono il tuo server, e tante segnalazioni
- [loverlf](https://github.com/loverlf): meno lavoro per i server che convertono i brani
- [xndr78](https://github.com/xndr78): nascondere il cuore negli elenchi di brani
- [maximevaillancourt](https://github.com/maximevaillancourt): due correzioni per il telecomando di Apple TV
- [giacolees](https://github.com/giacolees): i link ad artisti e album e la barra laterale sul Mac
- [Anotuas](https://github.com/Anotuas): l'indice A–Z di artisti, album e cartelle, e la schermata di blocco che segue l'audio

E a tutte le persone i cui caffè su [Ko-fi](https://ko-fi.com/adrbn) mandano avanti Aura.

## Licenza

[GPL-3.0](LICENSE) © 2026 adrbn. Puoi condividere e modificare Aura con la stessa licenza; una versione modificata che
distribuisci deve restare aperta sotto GPL-3.0.

<details>
<summary><b>Crediti</b></summary>

- [LRCLIB](https://lrclib.net) per i testi, [MusicBrainz](https://musicbrainz.org) per i crediti dei brani, il catalogo pubblico di [Deezer](https://www.deezer.com) per copertine, foto degli artisti, il Radar, le anteprime e i link di condivisione, e l'API iTunes Search anche per i link di condivisione.
- Facoltativi, con una tua chiave: [Google Gemini](https://ai.google.dev) per la traduzione dei testi e [Last.fm](https://www.last.fm) per le statistiche di ascolto.
- Font: [Archivo](https://github.com/Omnibus-Type/Archivo) e Vavin, entrambi con la SIL Open Font License 1.1.
- Le immagini di iPhone, Watch e Duo sono schermate reali dell'app con la libreria dello sviluppatore; le schermate del Mac usano il server demo pubblico di Navidrome.

</details>

<sub>Aura non è affiliata a Navidrome, Subsonic o Apple. Tutti i marchi appartengono ai rispettivi proprietari.</sub>
