<div align="center">

<img src="docs/assets/icon.png" width="72" height="72" alt="Icône de l'app Aura">

# Aura

**Votre serveur de musique, sur votre iPhone, votre iPad, votre Apple Watch, votre Mac et votre Apple TV.** Un lecteur natif pour Navidrome et Subsonic :
streaming sans perte, paroles qui s'allument mot à mot, mix tirés de ce que vous écoutez vraiment, et toute votre bibliothèque hors ligne.

<a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github"><img src="docs/assets/badge-appstore-fr.svg" alt="Télécharger dans l'App Store" height="48"></a>&nbsp;&nbsp;
<a href="https://ko-fi.com/adrbn"><img src="docs/assets/kofi-support.png" alt="Support me on Ko-fi" height="48"></a>
<br><br>
<a href="https://github.com/adrbn/aura/releases/latest"><img src="docs/assets/btn-download-fr.svg" alt="Télécharger l'IPA" height="40"></a>&nbsp;
<a href="https://github.com/adrbn/aura/releases/tag/v2.0.0-build.675"><img src="docs/assets/btn-mac-fr.svg" alt="Télécharger pour Mac" height="40"></a>
<br>
<a href="#ce-que-fait-aura"><img src="docs/assets/btn-features-fr.svg" alt="Fonctions" height="40"></a>&nbsp;
<a href="#compiler-depuis-les-sources"><img src="docs/assets/btn-source-fr.svg" alt="Compiler" height="40"></a>
<br><br>
<img src="docs/assets/pages.svg" alt="Quatre pages d’Aura côte à côte, playlists, albums et Radar, chacune à la couleur de sa pochette" width="100%">
<br><br>

[![iOS et iPadOS 18+](https://img.shields.io/badge/iOS%20%2F%20iPadOS-18%2B-EB534D?style=flat-square&labelColor=121212&logo=apple&logoColor=white)](#obtenir-aura)
[![macOS 26+](https://img.shields.io/badge/macOS-26%2B%20aper%C3%A7u-EB534D?style=flat-square&labelColor=121212&logo=apple&logoColor=white)](#obtenir-aura)
[![watchOS 11+](https://img.shields.io/badge/watchOS-11%2B-EB534D?style=flat-square&labelColor=121212&logo=apple&logoColor=white)](#obtenir-aura)
[![tvOS 26+](https://img.shields.io/badge/tvOS-26%2B-EB534D?style=flat-square&labelColor=121212&logo=apple&logoColor=white)](#obtenir-aura)
[![Navidrome / Subsonic](https://img.shields.io/badge/serveur-Navidrome%20%2F%20Subsonic-EB534D?style=flat-square&labelColor=121212)](#obtenir-aura)
[![Référencé sur navidrome.org](https://img.shields.io/badge/r%C3%A9f%C3%A9renc%C3%A9%20sur-navidrome.org-EB534D?style=flat-square&labelColor=121212)](https://www.navidrome.org/apps/)
[![Aucun pistage](https://img.shields.io/badge/pistage-aucun-EB534D?style=flat-square&labelColor=121212)](#confidentialit%C3%A9)
[![Dernière version](https://img.shields.io/github/v/release/adrbn/aura?include_prereleases&filter=v*&style=flat-square&labelColor=121212&color=EB534D&label=version)](https://github.com/adrbn/aura/releases/latest)
[![Licence GPL-3.0](https://img.shields.io/badge/licence-GPL--3.0-EB534D?style=flat-square&labelColor=121212)](LICENSE)

<sub><a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github">Sur l'App Store</a> sous le nom <b>Aura: Navidrome Music Player</b> · Gratuit et libre · Apportez votre serveur</sub>

[English](README.md) · Français · [Español](README.es.md) · [Deutsch](README.de.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [日本語](README.ja.md) · [简体中文](README.zh-Hans.md) · [한국어](README.ko.md) · [Русский](README.ru.md)

</div>

---

Aura lit la musique de votre propre serveur. Branchez-le sur Navidrome, ou sur n'importe quel serveur qui parle l'API
Subsonic, et votre bibliothèque est dans votre iPhone, votre iPad, sur votre Apple Watch, dans CarPlay, sur votre Mac et sur votre Apple TV : en
qualité d'origine, avec les paroles en rythme, des mix tirés de ce que vous écoutez vraiment, un Radar des sorties de
vos artistes, et tout ce que vous avez téléchargé toujours là quand le réseau tombe.

> **Aura est un client, pas un service de musique.** Il se branche sur un serveur Navidrome ou compatible Subsonic qui
> est à vous, ou auquel vous avez accès. Il lit votre bibliothèque ; il n'héberge pas de musique, n'en fournit pas et
> n'en cherche pas pour vous.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/aura-hero-light.svg">
    <img src="docs/assets/aura-hero.svg" alt="Aura sur une Apple TV, un Mac, un iPad, une Apple Watch, un iPhone Duo ouvert et un iPhone, en captures de l'app : Accueil, playlists, En cours de lecture, paroles synchronisées et un album" width="720">
  </picture>
</p>

## Ce que fait Aura

<img src="docs/assets/bands-fr.svg" alt="Les albums s’ouvrent sur leur pochette. D’un bord à l’autre, et toute la page prend ses couleurs. Sans perte, depuis votre serveur. Vos fichiers FLAC et ALAC d’origine, depuis Navidrome ou tout serveur Subsonic. Les playlists aussi, avec votre photo. Triez-les, filtrez-les, ou importez un dossier et écoutez sans serveur. Un nouveau mixchaque jour. Découvertes du jour choisit trente titres pour vous. Le Radar suit vos artistes. Les nouvelles sorties de ceux que vous écoutez, au même endroit. Les paroles en rythme. Mot à mot ou ligne par ligne, avec la traduction sous chaque ligne." width="100%">

<table>
  <tr>
    <td valign="top" width="50%"><b>Sans perte, avec un vrai égaliseur</b><br>Le FLAC et l'ALAC restent sans perte, ou en 128, 192 ou 320 kbit/s sur une connexion lente. Dix bandes de 32 Hz à 16 kHz, les profils AutoEq de votre casque, une seule courbe à tirer, 15 préréglages, ReplayGain.</td>
    <td valign="top" width="50%"><b>Les paroles en rythme</b><br>Mot à mot quand votre serveur a le minutage de chaque mot, ligne par ligne sinon. D'abord votre serveur, puis <a href="https://lrclib.net">LRCLIB</a>. Touchez une ligne pour y sauter.</td>
  </tr>
  <tr>
    <td valign="top" width="50%"><b>Pour vous</b><br>Des mix selon l'heure, l'humeur et le genre, chacun avec sa pochette, et Nonstop, un mix sans fin de titres aimés, proches et jamais entendus. Le Mix instantané lance une radio depuis n'importe quel morceau ou artiste. Le Wrapped raconte votre année en dix-huit slides, à partir de ListenBrainz, de Last.fm ou de cet iPhone, avec une carte à partager et un lien pour comparer avec un ami.</td>
    <td valign="top" width="50%"><b>Radar</b><br>Les sorties du mois des artistes que vous écoutez le plus. Ce que votre serveur a se lit en entier ; le reste, en extraits de 30 secondes.</td>
  </tr>
  <tr>
    <td valign="top" width="50%"><b>Tout, hors ligne</b><br>Téléchargez un morceau, un album, une playlist ou toute la bibliothèque, chacun dans sa qualité. Sans réseau, la bibliothèque, la recherche et la lecture continuent.</td>
    <td valign="top" width="50%"><b>Apple Watch et CarPlay</b><br>En cours de lecture, les paroles, la file d'attente et la bibliothèque au poignet, la Digital Crown sur le volume. CarPlay dans la version App Store.</td>
  </tr>
</table>

## Nouveau dans la 2.0

<img src="docs/assets/two-point-zero.svg" alt="2.0, chaque chiffre rempli d’une pochette, au-dessus de trois iPhone : After Hours de The Weeknd, Hurry up, We&#x27;re Dreaming de M83, et une playlist" width="100%">
<br><br>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/new-fr-light.svg">
  <img src="docs/assets/new-fr.svg" alt="Des pages à la couleur de leur pochette. Albums, artistes, playlists et mix s’ouvrent sur leur image, d’un bord à l’autre. Pas besoin de serveur pour commencer. Importez des titres ou des dossiers entiers depuis Fichiers. Mode paysage. La pochette, le titre et de grandes commandes, sur un bureau ou un support de voiture. Des paroles calées à l’oreille. Décalez une ligne, son couplet, ou tout ce qui suit. Un nouveau lecteur sur Apple Watch. Les paroles et la suite de la file sont à un geste. Des pochettes animées sur l’écran verrouillé. Avec iOS 26. 29 langues. L’arabe, l’hébreu, l’indonésien et le vietnamien sont nouveaux." width="100%">
</picture>

[Toutes les nouveautés d’Aura 2.0](https://github.com/adrbn/aura/releases/tag/v2.0.0-build.675)

## Toutes les fonctions

**L'écoute**

- **Une file d'attente qui montre la suite**, à la place de la pochette : lire ensuite, ajouter à la fin, glisser pour réordonner. Quand un album ou une playlist se termine, la lecture automatique enchaîne des morceaux proches.
- **Lecture sans blanc** ou un fondu enchaîné de 1 à 12 secondes, aléatoire, répétition d'un morceau ou de tout, et un minuteur de veille qui coupe après un temps donné ou à la fin du morceau.
- **Tous les formats de votre serveur** : WMA, APE, WavPack, DSD et les autres sont convertis en MP3 par votre serveur. Une qualité à part pour le réseau cellulaire, et un cache de streaming jusqu'à la taille que vous fixez.
- **Pour vous, à votre goût** : chaque mix activé ou non, les genres des mix par genre, et 25, 50 ou 100 morceaux par mix.
- **La vitesse** de 0,75× à 2×, et **la tonalité** un demi-ton à la fois, comme sur une platine. **SharePlay** sur FaceTime, chacun écoutant depuis le même serveur.

**Les paroles**

- **Prêtes à temps** : les paroles du morceau suivant sont cherchées avant qu'il commence. Pour un duo, un remix ou une autre version, Aura vérifie qu'elles correspondent à la version qui joue.
- **À corriger vous-même** : décalez le minutage si votre casque Bluetooth est en retard, calez vous-même les paroles d'un morceau, un geste par ligne, ou laissez Aura les caler à l'oreille : il écoute le morceau sur l'iPhone et place chaque ligne et chaque mot, même pour des paroles sans minutage. Si elles se décalent, recalez une ligne, son couplet ou toute la suite.
- **La traduction**, en option, sous chaque ligne, par Gemini de Google avec votre propre clé d'API gratuite. Seul le morceau que vous traduisez est envoyé : ses lignes, son titre et son artiste.

**Votre bibliothèque**

- **Une seule recherche** dans les morceaux, albums, artistes et playlists, qui pardonne les fautes de frappe, faite sur l'iPhone dans toute votre bibliothèque, avec `artist:`, `album:`, `genre:` et `year:` à portée de doigt. Collez le lien d'un morceau venu d'un autre service pour le retrouver, et filtrez les listes de morceaux par la langue de la musique. Une ligne de paroles retrouve aussi son morceau.
- **Des playlists à votre façon** : en grille ou en liste, des filtres, des pochettes tirées de vos photos, des dossiers nommés `Dossier/Nom`, une section Suggestions et Ajouter des morceaux, Annuler, et Retirer les doublons, qui garde la première copie de chaque morceau. Enregistrez n'importe quelle radio comme playlist ; les changements partent sur votre serveur.
- **Les notes, le scrobbling et les modifications de playlists** partent sur votre serveur, et attendent sur l'iPhone quand vous êtes hors ligne, les favoris aussi. Une playlist gardée téléchargée télécharge ses nouveaux morceaux toute seule.
- **Dossiers et playlists intelligentes** : parcourez et lisez votre musique telle qu'elle est rangée sur le serveur, et écrivez des playlists sous forme de règles (genre, artiste, années, note, écoutes, favoris, ajouts récents) qu'Aura remplit. **Les statistiques d'écoute** de n'importe quel mois ou année.
- **Plusieurs serveurs**, chacun avec une adresse de la maison et des en-têtes personnalisés en option, et plusieurs dossiers de musique à la fois. Connexion par mot de passe ou par clé API OpenSubsonic. Les serveurs qui ont leur propre certificat fonctionnent aussi.
- **Des pages aux couleurs de leur pochette**, des logos d'artistes sur les photos d'artistes, des pochettes animées, les albums à plusieurs disques, les tags de tri, et des tris qui restent. Albums, artistes, playlists et mixes s'ouvrent sur leur pochette, bord à bord.
- **Vos propres fichiers** : importez des morceaux ou des dossiers entiers depuis Fichiers, même sans serveur.

**Autour de l'iPhone**

- **iPad** : une mise en page pour le grand écran, avec les paroles ou la file à côté de la pochette en paysage, et le widget aussi.
- **Écran verrouillé, Centre de contrôle, Dynamic Island, AirPlay et Google Cast**, avec des sauts de 15 secondes sur l'écran verrouillé si vous les préférez, et des widgets En cours de lecture et Playlist pour l'écran d'accueil.
- **Siri et Raccourcis** : lancer un artiste, un album, un morceau, une playlist ou un genre par son nom, mettre en file, aimer, passer. Des **liens `aura://`** pour Raccourcis.
- **iPhone, Mac et Apple TV jouent l'un sur l'autre** sur le même Wi-Fi : envoyez la musique de l'un à l'autre, pilotez-la depuis n'importe lequel (lecture, file d'attente, volume), et voyez ce que joue l'autre dans un second mini lecteur. Vos AirPods restent sur l'appareil qui joue.
- **Des liens de partage** qui ouvrent un morceau sur d'autres services.
- **Paysage** : la pochette, le morceau et de grandes commandes. Glissez pour changer de morceau, touchez l'heure pour l'agrandir, ou lisez les paroles.
- **À votre goût** : clair ou sombre, la couleur d'accent de votre choix, onglets et sections de l'accueil dans votre ordre, et des mises en page pour l'iPhone Duo.
- **29 langues** : français, anglais, italien, espagnol, catalan, allemand, néerlandais, portugais (Portugal et Brésil), suédois, norvégien, danois, finnois, polonais, tchèque, roumain, ukrainien, russe, grec, turc, thaï, japonais, coréen, arabe, hébreu, indonésien, vietnamien et chinois (simplifié et traditionnel).

## Sur chaque appareil

**iPhone**

<p align="center">
  <img src="docs/assets/shots-ios.webp" width="100%" alt="L'app iPhone : En cours de lecture, l'accueil avec les mix, une radio, les paroles en rythme, une page d'artiste, la bibliothèque, les téléchargements avec CarPlay et l'Apple Watch, et la confidentialité" />
</p>

**Apple Watch**

<p align="center">
  <img src="docs/assets/shots-watch.webp" width="64%" alt="L'app Apple Watch : En cours de lecture, les paroles, la file d'attente et la bibliothèque" />
</p>

**CarPlay** (version App Store) : l'accueil avec les mix et le Radar, les albums en grilles de pochettes, vos playlists,
tous vos artistes de A à Z, les radios internet de votre serveur, un onglet Téléchargé et vos playlists hors ligne qui
jouent sans connexion, et un bouton Radio qui enchaîne une musique proche du morceau.

**Mac** (macOS 26) : fait du même code que l'app iPhone. Toute la bibliothèque dans une fenêtre avec une barre
latérale ; À suivre dans un panneau latéral à réordonner en glissant, avec un clic droit pour Lire ensuite, Lancer la
radio, la note et le téléchargement ; les paroles en plein écran ; le Radar, le Wrapped, les téléchargements, l'égaliseur et un
lecteur dans la barre des menus.

<p align="center">
  <img src="docs/assets/mac-1-home.webp" width="49%" alt="Aura pour Mac : l'accueil avec les albums récents et les mix Pour vous, la barre latérale et la barre du lecteur" />
  <img src="docs/assets/mac-2-album.webp" width="49%" alt="Aura pour Mac : une page d'album à la couleur de sa pochette, avec ses morceaux et la barre du lecteur" />
</p>

**Apple TV** (tvOS 26, sur l'App Store) : l'Accueil avec les mix, la Bibliothèque avec ses tris et filtres, la Recherche, les pages d'album et d'artiste, et En cours de lecture en plein écran sur la pochette floutée, avec les paroles qui suivent la chanson. Sans toucher la télécommande pendant cinq secondes, les contrôles s'effacent et l'écran ne garde que la pochette, la chanson et les paroles, qu'on peut agrandir depuis la TV, l'iPhone ou le Mac.

<p align="center">
  <img src="docs/assets/tv-1-lyrics.webp" width="49%" alt="Aura sur Apple TV : En cours de lecture avec les paroles synchronisées, contrôles effacés" />
  <img src="docs/assets/tv-2-ambient.webp" width="49%" alt="Aura sur Apple TV : En cours de lecture sans paroles, pochette et chanson centrées" /><br>
  <img src="docs/assets/tv-3-home.webp" width="49%" alt="Aura sur Apple TV : l'Accueil avec les mix" />
  <img src="docs/assets/tv-4-library.webp" width="49%" alt="Aura sur Apple TV : la Bibliothèque" />
</p>

**iPhone Duo** : ouvert, En cours de lecture garde le lecteur à gauche avec les paroles ou la file d'attente à côté.

<p align="center">
  <img src="docs/assets/shots-duo.webp" width="100%" alt="Aura ouvert sur l'iPhone Duo : En cours de lecture avec la file d'attente et sa tête Playing Next à côté du lecteur, et une page d'album avec la pochette à gauche, le titre et les boutons à côté" />
</p>

## Obtenir Aura

Tout est gratuit, sans compte et sans achats intégrés.

| | App Store | IPA (à installer soi-même) | Mac (aperçu) |
|---|---|---|---|
| Fonctionne sur | iPhone, iPad, Apple Watch, CarPlay, Apple TV | iPhone, iPad, Apple Watch | Mac |
| Demande | iOS 18, iPadOS 18, watchOS 11, tvOS 26 | iOS 18, iPadOS 18, watchOS 11, un outil de sideload | macOS 26, Apple silicon ou Intel |
| CarPlay | Oui | Non : re-signer fait perdre l'autorisation CarPlay d'Apple | – |
| Get It (Soulseek via votre propre [slskd](https://github.com/slskd/slskd)) | Non | À activer, Réglages → Developer Options | À activer, Réglages → Developer |
| Vérification NetEase du minutage des paroles | Non | Oui | Oui |
| Télécharger | [App Store](https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github) | [Dernier IPA](https://github.com/adrbn/aura/releases/latest) | [DMG Mac](https://github.com/adrbn/aura/releases/download/v2.0.0-build.675/Aura-mac-2.0.0-build.675.dmg) |

Sous iOS 15 à 17 ? [rcky844](https://github.com/rcky844) maintient une version non officielle pour les anciens appareils : [ancient-ios-support](https://github.com/rcky844/aura/tree/ancient-ios-support).

Écouter votre bibliothèque en streaming demande un serveur [Navidrome](https://www.navidrome.org), ou n'importe quel serveur qui parle l'API
Subsonic 1.16.1 (les extensions OpenSubsonic sont utilisées quand il les propose). Pas encore de serveur ? Essayez la
démo publique de Navidrome : `https://demo.navidrome.org`, utilisateur `demo`, mot de passe `demo`.

<details>
<summary><b>Installer l'IPA</b></summary>

1. Installez un outil de sideload sur votre iPhone : [AltStore](https://altstore.io), [SideStore](https://sidestore.io) ou Feather.
2. Téléchargez `Aura-v<version>-build.<numéro>.ipa` depuis la [dernière version](https://github.com/adrbn/aura/releases/latest). Chaque version indique sa somme de contrôle SHA-256.
3. Ouvrez l'IPA dans votre outil de sideload et installez-le.
4. Au premier lancement, iOS bloque l'app : allez dans **Réglages → Général → VPN et gestion de l'appareil** et faites confiance au profil du développeur.
5. Ouvrez Aura et saisissez l'adresse de votre serveur, votre nom d'utilisateur et votre mot de passe.

Installer un nouvel IPA par-dessus un ancien garde vos serveurs, mots de passe, téléchargements et épingles. Avec un
identifiant Apple gratuit, la signature expire au bout de 7 jours et l'outil de sideload doit la renouveler ; c'est une
limite d'iOS, pas d'Aura.

</details>

<details>
<summary><b>Installer l'app Mac</b></summary>

1. Téléchargez [`Aura-mac-2.0.0-build.675.dmg`](https://github.com/adrbn/aura/releases/download/v2.0.0-build.675/Aura-mac-2.0.0-build.675.dmg) depuis la [version Mac](https://github.com/adrbn/aura/releases/tag/v2.0.0-build.675), qui indique sa somme SHA-256, et ouvrez-le.
2. Glissez **Aura** sur **Applications**.
3. Ouvrez Aura. L'app est signée avec un Developer ID et notariée par Apple : elle s'ouvre comme n'importe quelle app.
4. Saisissez l'adresse de votre serveur, votre nom d'utilisateur et votre mot de passe.

L'app Mac est un aperçu : c'est l'app iPhone qui est testée tous les jours.

</details>

<details>
<summary><b>Ce que font Get It et la vérification NetEase</b></summary>

**Get It** va chercher ce qui manque à votre bibliothèque : une sortie du Radar, un résultat Deezer dans la recherche,
les morceaux manquants d'un album que vous n'avez qu'en partie (un par un, ou avec Tout récupérer), ou le cœur sur un
extrait dans En cours de lecture. Aura trouve la sortie sur Soulseek via votre slskd, la télécharge et attend que votre
serveur l'ajoute, en suivant chaque étape à l'écran. Rien ne passe par le serveur de quelqu'un d'autre. Ne téléchargez
que la musique que vous avez le droit d'avoir.

La **vérification NetEase** demande au catalogue de NetEase, par titre, artiste et durée, des paroles minutées sur
l'enregistrement exact, parce que les sources de paroles rangent souvent un remix sous le minutage de l'original.

Les versions hors App Store peuvent aussi suivre une liste de suivi SoulSync depuis le Radar, et écrire sur votre
serveur, en fichiers `.lrc` via File Browser, les paroles que vous avez calées à la main.

</details>

## Compiler depuis les sources

<details>
<summary><b>Cloner, signer, choisir un schéma</b></summary>

```bash
git clone https://github.com/adrbn/aura
cd aura
open Aura/Aura.xcodeproj
```

- Xcode 26 ou plus récent (les archives App Store sont faites avec Xcode 27).
- Choisissez votre propre équipe dans Signing & Capabilities, et donnez au réglage de build `AURA_BUNDLE_BASE`, au niveau du projet, un identifiant de bundle qui vous appartient. Le widget, l'app de la montre et les cibles Mac en tirent le leur.
- Schémas et configurations :
  - **Aura**, avec `Debug` et `Release` : la version à installer soi-même, avec Get It et la vérification NetEase.
  - **Aura-AppStore**, avec `Release-AppStore` : compilée avec le drapeau `APPSTORE_BUILD`, qui retire les fonctions réservées au sideload.
  - **Aura-mac** : l'app Mac.
  - **Aura-tv** : l'app Apple TV.
- CarPlay demande l'autorisation `carplay-audio` d'Apple sur votre propre équipe.
- `scripts/watch-screenshots.sh` dessine les pages de l'app de la montre sur un Mac, sans montre ni simulateur.

Les polices (Vavin et Archivo, toutes deux sous SIL OFL 1.1) sont dans le dépôt : un clone tout neuf compile sans rien
ajouter.

Les illustrations de cette page sont faites par [`docs/assets/make_svgs.py`](docs/assets/make_svgs.py) (Python,
bibliothèque standard seulement) : `python3 docs/assets/make_svgs.py && python3 docs/assets/make_pages.py` régénère tous les SVG à partir des vraies
captures gardées en petit dans `docs/assets/readme-src/`.

</details>

## Confidentialité

Aura n'a pas de compte ni de statistiques d'usage, et n'envoie rien au développeur. Les mots de passe des serveurs sont
gardés dans le trousseau. L'app parle à votre serveur et aux services publics listés dans la
[politique de confidentialité](https://aura.adrbn.dev/privacy.html), qui dit exactement ce que chacun reçoit.

## Comment l'IA a servi

Aura est le projet d'une seule personne, construit avec Claude Code, l'assistant de programmation d'Anthropic, qui a
écrit l'essentiel du code à partir de mes descriptions. J'ai décidé de ce que fait Aura et de son allure, relu les
changements, et testé les versions sur mon propre iPhone, avec ma propre bibliothèque. Chaque changement est dans
l'historique des commits, avec un message qui dit ce qu'il fait et pourquoi.

## Contribuer et soutenir

Bugs et demandes de fonctions : [issues](https://github.com/adrbn/aura/issues) ; ils arrivent à une personne. Les pull
requests sont les bienvenues, et le [journal des modifications](CHANGELOG.md) (en anglais) dit ce qui a changé et
pourquoi. Aura est gratuit, et le restera. S'il mérite sa place sur votre écran d'accueil :

<a href="https://ko-fi.com/adrbn"><img src="docs/assets/btn-tip-fr.svg" height="64" alt="Offrir un café sur Ko-fi"></a>

Une étoile sur le dépôt aide aussi d'autres personnes à le trouver.

### Merci

Aux personnes dont les retours et les idées ont façonné Aura :

- [willvebert](https://github.com/willvebert) : les boutons et le retour dans CarPlay, la recherche Siri, les genres exclus des mix
- [dominak3](https://github.com/dominak3) : le changement automatique de serveur, les boutons du lecteur personnalisables, le téléchargement des favoris, le mini-lecteur qui suit le geste, le tchèque, et de nombreux bugs signalés
- [nClarke0101](https://github.com/nClarke0101) : les en-têtes HTTP personnalisés, les téléchargements sur l'Apple Watch
- [DMcWetty](https://github.com/DMcWetty) : plusieurs dossiers de musique à la fois
- [Dedeham](https://github.com/Dedeham) : les filtres de morceaux qui restent quand on revient
- [iSchack](https://github.com/iSchack) : l'app Apple TV, AirPlay sur le Mac
- [xkd88](https://github.com/xkd88) : AirPlay vers une Apple TV et une paire stéréo de HomePod
- [eibhei](https://github.com/eibhei) : les favoris depuis le widget et l'écran verrouillé
- [vieirabiel](https://github.com/vieirabiel) : le streaming en AAC
- [LuckyRUS38](https://github.com/LuckyRUS38) : la reprise de la file sur un autre appareil
- [robskaar](https://github.com/robskaar) : Google Cast
- [ofopass](https://github.com/ofopass) : le lecteur compact
- [riemannsum41](https://github.com/riemannsum41) : Écoutés souvent en albums
- [myedibleenso](https://github.com/myedibleenso) : la connexion par clé API
- [julihuber0](https://github.com/julihuber0) : les Favoris et les albums à plusieurs disques dans CarPlay, et le correctif des morceaux transcodés qui redémarraient
- [kingchamakh91-ctrl](https://github.com/kingchamakh91-ctrl) : l'import de morceaux depuis Fichiers
- [radenman87](https://github.com/radenman87) : le glissement entre morceaux en paysage
- [starman-jp](https://github.com/starman-jp) : l'interrupteur de lecture automatique
- [fddsmash](https://github.com/fddsmash) : les serveurs qui ont leur propre certificat
- [bluesimusi](https://github.com/bluesimusi) : tous les albums sur Mac au-delà des 500 premiers, et des retours sur Apple TV
- [geraud03](https://github.com/geraud03) : plus d'écran de veille sur Apple TV pendant la lecture
- [ksharizard](https://github.com/ksharizard) : les écoutes hors ligne et les playlists téléchargées sur l'Apple Watch
- [sx273](https://github.com/sx273) : les pochettes animées sur l'écran verrouillé, et les pages d'artiste
- [typowastaken](https://github.com/typowastaken) : des paroles qui s'allument plus en douceur
- [knitz10](https://github.com/knitz10) : trois téléchargements à la fois, des paroles qui suivent votre serveur, et de nombreux retours
- [loverlf](https://github.com/loverlf) : moins de travail pour les serveurs qui convertissent les morceaux
- [xndr78](https://github.com/xndr78) : masquer le cœur dans les listes de morceaux

Et aux personnes dont le code est dans Aura :

- [Wai Han](https://github.com/waihankan) : le clavier de recherche qui se ferme au défilement, le bouton rond pour fermer, la correction de deux erreurs de compilation sous Xcode 26.6, et la progression des téléchargements sur les lignes de morceau
- [rcky844](https://github.com/rcky844) : la prise en charge d'iOS 18 et watchOS 11, la barre du lecteur sur petits écrans, les actions de la bibliothèque en mode édition, et les signalements sur petits écrans
- [AYDJI](https://github.com/AYDJI) : les Découvertes du jour, et le widget playlist
- [joetul](https://github.com/joetul) : les radios internet dans la Bibliothèque et CarPlay
- [santiagocento](https://github.com/santiagocento) : les dossiers de musique
- [robertoroig](https://github.com/robertoroig) : les corrections Apple Watch pour les petites montres, et un En cours de lecture dont le morceau ouvre son album et son artiste
- [maximevaillancourt](https://github.com/maximevaillancourt) : deux corrections pour la télécommande de l'Apple TV
- [giacolees](https://github.com/giacolees) : les liens vers les artistes et les albums, et la barre latérale sur Mac
- [Anotuas](https://github.com/Anotuas) : l'index A–Z des artistes, albums et dossiers, et l'écran verrouillé qui suit le son

Et à toutes les personnes dont les cafés sur [Ko-fi](https://ko-fi.com/adrbn) font vivre Aura.

## Licence

[GPL-3.0](LICENSE) © 2026 adrbn. Vous pouvez partager et modifier Aura sous la même licence ; une version modifiée que
vous distribuez doit rester ouverte, sous GPL-3.0.

<details>
<summary><b>Crédits</b></summary>

- [LRCLIB](https://lrclib.net) pour les paroles, [MusicBrainz](https://musicbrainz.org) pour les crédits des morceaux, le catalogue public de [Deezer](https://www.deezer.com) pour les pochettes, les photos d'artistes, le Radar, les extraits et les liens de partage, et l'API iTunes Search pour les liens de partage aussi.
- En option, avec votre propre clé : [Google Gemini](https://ai.google.dev) pour la traduction des paroles et [Last.fm](https://www.last.fm) pour les statistiques d'écoute.
- Polices : [Archivo](https://github.com/Omnibus-Type/Archivo) et Vavin, toutes deux sous SIL Open Font License 1.1.
- Les images iPhone, montre et Duo sont de vraies captures de l'app sur la bibliothèque du développeur ; les captures Mac viennent du serveur de démo public de Navidrome.

</details>

<sub>Aura n'est affilié ni à Navidrome, ni à Subsonic, ni à Apple. Toutes les marques appartiennent à leurs propriétaires respectifs.</sub>
