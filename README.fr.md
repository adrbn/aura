<p align="center"><img src="docs/assets/readme/2-0.svg" width="100%" align="top" alt="Aura 2.0"></p>

<div align="center">

<img src="docs/assets/icon.png" width="72" height="72" alt="Icône de l'app Aura">

# Aura

**Votre serveur de musique, sur votre iPhone, votre iPad, votre Apple Watch, votre Mac et votre Apple TV.** Un lecteur natif pour Navidrome et Subsonic :
streaming sans perte, paroles qui s'allument mot à mot, mix tirés de ce que vous écoutez vraiment, et toute votre bibliothèque hors ligne.

<a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github"><img src="docs/assets/badge-appstore-fr.svg" alt="Télécharger dans l'App Store" height="48"></a>&nbsp;&nbsp;
<a href="https://ko-fi.com/adrbn"><img src="docs/assets/kofi-support.png" alt="Support me on Ko-fi" height="48"></a>
<br><br>
<a href="https://github.com/adrbn/aura/releases/latest"><img src="docs/assets/btn-download-fr.svg" alt="Télécharger l'IPA" height="40"></a>&nbsp;
<a href="https://github.com/adrbn/aura/releases/tag/v2.0.0-build.676"><img src="docs/assets/btn-mac-fr.svg" alt="Télécharger pour Mac" height="40"></a>
<br>
<a href="#ce-que-fait-aura"><img src="docs/assets/btn-features-fr.svg" alt="Fonctions" height="40"></a>&nbsp;
<a href="#compiler-depuis-les-sources"><img src="docs/assets/btn-source-fr.svg" alt="Compiler" height="40"></a>

<sub><a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github">Sur l'App Store</a> sous le nom <b>Aura: Navidrome Music Player</b> · Gratuit et libre · Avec votre serveur, ou sans</sub>
<br>
<sub>iOS 18 · iPadOS 18 · watchOS 11 · tvOS 26 · macOS 15 · <a href="https://www.navidrome.org/apps/">navidrome.org</a> · <a href="CHANGELOG.md">Changelog</a> · <a href="LICENSE">GPL-3.0</a></sub>

[English](README.md) · Français · [Español](README.es.md) · [Deutsch](README.de.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [日本語](README.ja.md) · [简体中文](README.zh-Hans.md) · [한국어](README.ko.md) · [Русский](README.ru.md)

</div>

<p><img src="docs/assets/readme/columns.svg" width="100%" align="top" alt="Quatre pages d’Aura côte à côte, playlists, albums et Radar, chacune à la couleur de sa pochette"></p>

<p>
<a name="ce-que-fait-aura"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/intro-phone.svg"><img src="docs/assets/readme/fr/intro.svg" width="100%" align="top" alt="Aura lit la musique qui est à vous. Importez des morceaux depuis Fichiers sur votre iPhone ou votre iPad et écoutez, sans serveur. Ou branchez-le sur Navidrome, ou sur n&#x27;importe quel serveur qui parle l&#x27;API Subsonic, et votre bibliothèque est dans votre iPhone, votre iPad, sur votre Apple Watch, dans CarPlay, sur votre Mac et sur votre Apple TV : en qualité d&#x27;origine, avec les paroles en rythme, des mix tirés de ce que vous écoutez vraiment, un Radar des sorties de vos artistes, et tout ce que vous avez téléchargé toujours là quand le réseau tombe. Aura est un lecteur, pas un service de musique. Il lit vos propres fichiers, ou la bibliothèque d&#x27;un serveur Navidrome ou compatible Subsonic qui est à vous, ou auquel vous avez accès. Il n&#x27;héberge pas de musique, n&#x27;en fournit pas et n&#x27;en cherche pas pour vous."></picture>
<a name="toutes-les-fonctions"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/section-1-phone.svg"><img src="docs/assets/readme/fr/section-1.svg" width="100%" align="top" alt="Les albums s’ouvrent sur leur pochette. D’un bord à l’autre, et toute la page prend ses couleurs. Des pages aux couleurs de leur pochette. Des logos d&#x27;artistes sur les photos d&#x27;artistes, des pochettes animées, les albums à plusieurs disques, les tags de tri, et des tris qui restent. Albums, artistes, playlists et mixes s&#x27;ouvrent sur leur pochette, bord à bord. Une seule recherche. Morceaux, albums, artistes et playlists, même avec une faute de frappe, sur l&#x27;iPhone et dans toute votre bibliothèque, avec artist:, album:, genre: et year: à portée de doigt. Collez le lien d&#x27;un morceau venu d&#x27;un autre service pour le retrouver, et filtrez les listes de morceaux par la langue de la musique. Une ligne de paroles retrouve aussi son morceau. Dossiers et playlists intelligentes. Parcourez et lisez votre musique telle qu&#x27;elle est rangée sur le serveur, et écrivez des playlists sous forme de règles (genre, artiste, années, note, écoutes, favoris, ajouts récents) qu&#x27;Aura remplit. Les statistiques d&#x27;écoute de n&#x27;importe quel mois ou année."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/section-2-phone.svg"><img src="docs/assets/readme/fr/section-2.svg" width="100%" align="top" alt="Sans perte, depuis votre serveur. Vos fichiers FLAC et ALAC d’origine, depuis Navidrome ou tout serveur Subsonic. Sans perte, avec un vrai égaliseur. Le FLAC et l&#x27;ALAC restent sans perte, ou en 128, 192 ou 320 kbit/s sur une connexion lente. Dix bandes de 32 Hz à 16 kHz, les profils AutoEq de votre casque, une seule courbe à tirer, 15 préréglages, ReplayGain. Une file d&#x27;attente qui montre la suite. À la place de la pochette : lire ensuite, ajouter à la fin, glisser pour réordonner. Quand un album ou une playlist se termine, la lecture automatique enchaîne des morceaux proches. Lecture sans blanc. Ou un fondu enchaîné de 1 à 12 secondes, aléatoire, répétition d&#x27;un morceau ou de tout, et un minuteur de veille qui coupe après un temps donné ou à la fin du morceau. Tous les formats de votre serveur. WMA, APE, WavPack, DSD et les autres sont convertis en MP3 par votre serveur. Une qualité à part pour le réseau cellulaire, et un cache de streaming jusqu&#x27;à la taille que vous fixez. Vitesse et tonalité. De 0,75× à 2×, et la tonalité un demi-ton à la fois, comme sur une platine. SharePlay sur FaceTime, chacun écoutant depuis le même serveur. Plusieurs serveurs. Chacun avec une adresse de la maison et des en-têtes personnalisés en option, et plusieurs dossiers de musique à la fois. Connexion par mot de passe ou par clé API OpenSubsonic. Les serveurs qui ont leur propre certificat fonctionnent aussi."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/no-server-phone.svg"><img src="docs/assets/readme/fr/no-server.svg" width="100%" align="top" alt="Pas de serveur ? Pas de problème. Importez des morceaux ou des dossiers entiers depuis Fichiers, et écoutez. Ajoutez un serveur Navidrome ou Subsonic quand vous voulez."></picture>
<img src="docs/assets/readme/wing.svg" width="100%" align="top" alt="where did the sun go, goldian">
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/section-3-phone.svg"><img src="docs/assets/readme/fr/section-3.svg" width="100%" align="top" alt="Les playlists aussi, avec votre photo. Triez-les, filtrez-les, ou importez un dossier et écoutez sans serveur. Des playlists à votre façon. En grille ou en liste, des filtres, des pochettes tirées de vos photos, des dossiers nommés Dossier/Nom, une section Suggestions et Ajouter des morceaux, Annuler, et Retirer les doublons, qui garde la première copie de chaque morceau. Enregistrez n&#x27;importe quelle radio comme playlist ; les changements partent sur votre serveur. Notes, scrobbling et modifications de playlists. Envoyés à votre serveur, ou gardés sur l&#x27;iPhone quand vous êtes hors ligne, les favoris aussi. Une playlist gardée téléchargée télécharge ses nouveaux morceaux toute seule. Vos propres fichiers. Importez des morceaux ou des dossiers entiers depuis Fichiers, même sans serveur. Tout, hors ligne. Téléchargez un morceau, un album, une playlist ou toute la bibliothèque, chacun dans sa qualité. Sans réseau, la bibliothèque, la recherche et la lecture continuent."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/section-4-phone.svg"><img src="docs/assets/readme/fr/section-4.svg" width="100%" align="top" alt="Un nouveau mix chaque jour. Découvertes du jour choisit trente titres pour vous. Pour vous. Des mix selon l&#x27;heure, l&#x27;humeur et le genre, chacun avec sa pochette, et Nonstop, un mix sans fin de titres aimés, proches et jamais entendus. Le Mix instantané lance une radio depuis n&#x27;importe quel morceau ou artiste. Le Wrapped raconte votre année en dix-huit slides, à partir de ListenBrainz, de Last.fm ou de cet iPhone, avec une carte à partager et un lien pour comparer avec un ami. Pour vous, à votre goût. Chaque mix activé ou non, les genres des mix par genre, et 25, 50 ou 100 morceaux par mix."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/section-5-phone.svg"><img src="docs/assets/readme/fr/section-5.svg" width="100%" align="top" alt="Le Radar suit vos artistes. Les nouvelles sorties de ceux que vous écoutez, au même endroit. Radar. Les sorties du mois des artistes que vous écoutez le plus. Ce que votre serveur a se lit en entier ; le reste, en extraits de 30 secondes."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/section-6-phone.svg"><img src="docs/assets/readme/fr/section-6.svg" width="100%" align="top" alt="Les paroles en rythme. Mot à mot ou ligne par ligne, avec la traduction sous chaque ligne. Mot à mot quand votre serveur a le minutage de chaque mot, ligne par ligne sinon. D&#x27;abord votre serveur, puis LRCLIB. Touchez une ligne pour y sauter. Prêtes à temps. Les paroles du morceau suivant sont cherchées avant qu&#x27;il commence. Pour un duo, un remix ou une autre version, Aura vérifie qu&#x27;elles correspondent à la version qui joue. À corriger vous-même. Décalez le minutage si votre casque Bluetooth est en retard, calez vous-même les paroles d&#x27;un morceau, un geste par ligne, ou laissez Aura les caler à l&#x27;oreille : il écoute le morceau sur l&#x27;iPhone et place chaque ligne et chaque mot, même pour des paroles sans minutage. Si elles se décalent, recalez une ligne, son couplet ou toute la suite. La traduction. En option, sous chaque ligne, par Gemini de Google avec votre propre clé d&#x27;API gratuite. Seul le morceau que vous traduisez est envoyé : ses lignes, son titre et son artiste."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/section-7-phone.svg"><img src="docs/assets/readme/fr/section-7.svg" width="100%" align="top" alt="Autour de l&#x27;iPhone. Siri, l’écran verrouillé, le mode paysage, et vos autres appareils. Siri et Raccourcis. Lancer un artiste, un album, un morceau, une playlist ou un genre par son nom, mettre en file, aimer, passer. Des liens aura:// pour Raccourcis. Écran verrouillé, Centre de contrôle, Dynamic Island, AirPlay et Google Cast. Avec des sauts de 15 secondes sur l&#x27;écran verrouillé si vous les préférez, et des widgets En cours de lecture et Playlist pour l&#x27;écran d&#x27;accueil. iPhone, Mac et Apple TV jouent l&#x27;un sur l&#x27;autre. Sur le même Wi-Fi : envoyez la musique de l&#x27;un à l&#x27;autre, pilotez-la depuis n&#x27;importe lequel (lecture, file d&#x27;attente, volume), et voyez ce que joue l&#x27;autre dans un second mini lecteur. Vos AirPods restent sur l&#x27;appareil qui joue. iPad. Une mise en page pour le grand écran, avec les paroles ou la file à côté de la pochette en paysage, et le widget aussi. Paysage. La pochette, le morceau et de grandes commandes. Glissez pour changer de morceau, touchez l&#x27;heure pour l&#x27;agrandir, ou lisez les paroles. À votre goût. Clair ou sombre, la couleur d&#x27;accent de votre choix, onglets et sections de l&#x27;accueil dans votre ordre, et des mises en page pour l&#x27;iPhone Duo. Liens de partage. Ils ouvrent un morceau sur d&#x27;autres services. 29 langues. Français, anglais, italien, espagnol, catalan, allemand, néerlandais, portugais (Portugal et Brésil), suédois, norvégien, danois, finnois, polonais, tchèque, roumain, ukrainien, russe, grec, turc, thaï, japonais, coréen, arabe, hébreu, indonésien, vietnamien et chinois (simplifié et traditionnel)."></picture>
<a name="nouveau-dans-la-20"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/new-phone.svg"><img src="docs/assets/readme/fr/new.svg" width="100%" align="top" alt="Nouveau dans la 2.0. Des pages à la couleur de leur pochette. Albums, artistes, playlists et mix s’ouvrent sur leur image, d’un bord à l’autre. Pas besoin de serveur pour commencer. Importez des titres ou des dossiers entiers depuis Fichiers. Mode paysage. La pochette, le titre et de grandes commandes, sur un bureau ou un support de voiture. Des paroles calées à l’oreille. Décalez une ligne, son couplet, ou tout ce qui suit. Un nouveau lecteur sur Apple Watch. Les paroles et la suite de la file sont à un geste. Des pochettes animées sur l’écran verrouillé. Avec iOS 26. 29 langues. L’arabe, l’hébreu, l’indonésien et le vietnamien sont nouveaux."></picture>
<img src="docs/assets/readme/trio.svg" width="100%" align="top" alt="Discovery, Daft Punk. Palaces, Flume. sunset, goldian.">
<a name="sur-chaque-appareil"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/watch-phone.svg"><img src="docs/assets/readme/fr/watch.svg" width="100%" align="top" alt="Sur chaque appareil. Apple Watch. En cours de lecture, les paroles, la file d&#x27;attente et la bibliothèque au poignet, la Digital Crown sur le volume. CarPlay, version App Store. L&#x27;accueil avec les mix et le Radar, les albums en grilles de pochettes, vos playlists, tous vos artistes de A à Z, les radios internet de votre serveur, un onglet Téléchargé et vos playlists hors ligne qui jouent sans connexion, et un bouton Radio qui enchaîne une musique proche du morceau."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/watch-phone.svg"><img src="docs/assets/readme/watch.svg" width="100%" align="top" alt="Apple Watch"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/mac-phone.svg"><img src="docs/assets/readme/fr/mac.svg" width="100%" align="top" alt="Mac. macOS 15. Fait du même code que l&#x27;app iPhone. Toute la bibliothèque dans une fenêtre avec une barre latérale ; À suivre dans un panneau latéral à réordonner en glissant, avec un clic droit pour Lire ensuite, Lancer la radio, la note et le téléchargement ; les paroles en plein écran ; le Radar, le Wrapped, les téléchargements, l&#x27;égaliseur et un lecteur dans la barre des menus."></picture>
<img src="docs/assets/readme/mac.svg" width="100%" align="top" alt="Mac">
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/tv-phone.svg"><img src="docs/assets/readme/fr/tv.svg" width="100%" align="top" alt="Apple TV. tvOS 26, sur l&#x27;App Store. L&#x27;Accueil avec les mix, la Bibliothèque avec ses tris et filtres, la Recherche, les pages d&#x27;album et d&#x27;artiste, et En cours de lecture en plein écran sur la pochette floutée, avec les paroles qui suivent la chanson. Sans toucher la télécommande pendant cinq secondes, les contrôles s&#x27;effacent et l&#x27;écran ne garde que la pochette, la chanson et les paroles, qu&#x27;on peut agrandir depuis la TV, l&#x27;iPhone ou le Mac."></picture>
<img src="docs/assets/readme/tv.svg" width="100%" align="top" alt="Apple TV">
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/duo-phone.svg"><img src="docs/assets/readme/fr/duo.svg" width="100%" align="top" alt="iPhone Duo. Ouvert, En cours de lecture garde le lecteur à gauche avec les paroles ou la file d&#x27;attente à côté."></picture>
<img src="docs/assets/readme/duo.svg" width="100%" align="top" alt="iPhone Duo">
<a name="obtenir-aura"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/get-phone.svg"><img src="docs/assets/readme/fr/get.svg" width="100%" align="top" alt="Obtenir Aura. Tout est gratuit, sans compte et sans achats intégrés."></picture>
<a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&amp;mt=8&amp;ct=github"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/get-app-store-phone.svg"><img src="docs/assets/readme/fr/get-app-store.svg" width="100%" align="top" alt="App Store. App Store. Fonctionne sur. iPhone, iPad, Apple Watch, CarPlay, Apple TV. Demande. iOS 18, iPadOS 18, watchOS 11, tvOS 26. CarPlay. Oui. Get It (Soulseek via votre propre slskd). Non. Vérification NetEase du minutage des paroles."></picture></a>
<a href="https://github.com/adrbn/aura/releases/latest"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/get-ipa-phone.svg"><img src="docs/assets/readme/fr/get-ipa.svg" width="100%" align="top" alt="Dernier IPA. IPA (à installer soi-même). Fonctionne sur. iPhone, iPad, Apple Watch. Demande. iOS 18, iPadOS 18, watchOS 11, un outil de sideload. CarPlay. Non : re-signer fait perdre l&#x27;autorisation CarPlay d&#x27;Apple. Get It (Soulseek via votre propre slskd). À activer, Réglages → Developer Options. Vérification NetEase du minutage des paroles. Oui."></picture></a>
<a href="https://github.com/adrbn/aura/releases/download/v2.0.0-build.676/Aura-mac-2.0.0-build.676.dmg"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/get-mac-phone.svg"><img src="docs/assets/readme/fr/get-mac.svg" width="100%" align="top" alt="DMG Mac. Mac (aperçu). Fonctionne sur. Mac. Demande. macOS 15, Apple silicon ou Intel. Get It (Soulseek via votre propre slskd). À activer, Réglages → Developer. Vérification NetEase du minutage des paroles. Oui."></picture></a>
</p>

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

1. Téléchargez [`Aura-mac-2.0.0-build.676.dmg`](https://github.com/adrbn/aura/releases/download/v2.0.0-build.676/Aura-mac-2.0.0-build.676.dmg) depuis la [version Mac](https://github.com/adrbn/aura/releases/tag/v2.0.0-build.676), qui indique sa somme SHA-256, et ouvrez-le.
2. Glissez **Aura** sur **Applications**.
3. Ouvrez Aura. L'app est signée avec un Developer ID et notariée par Apple : elle s'ouvre comme n'importe quelle app.
4. Saisissez l'adresse de votre serveur, votre nom d'utilisateur et votre mot de passe.

L'app Mac est un aperçu : c'est l'app iPhone qui est testée tous les jours.

</details>

<details>
<summary><b>Ce que font Get It et la vérification NetEase</b></summary>

**Get It** va chercher ce qui manque à votre bibliothèque : une sortie du Radar, un résultat Deezer dans la recherche,
les morceaux manquants d'un album que vous n'avez qu'en partie (un par un, ou avec Tout récupérer), ou le cœur sur un
extrait dans En cours de lecture. Aura trouve la sortie sur Soulseek via votre [slskd](https://github.com/slskd/slskd), la télécharge et attend que votre
serveur l'ajoute, en suivant chaque étape à l'écran. Rien ne passe par le serveur de quelqu'un d'autre. Ne téléchargez
que la musique que vous avez le droit d'avoir.

La **vérification NetEase** demande au catalogue de NetEase, par titre, artiste et durée, des paroles minutées sur
l'enregistrement exact, parce que les sources de paroles rangent souvent un remix sous le minutage de l'original.

Les versions hors App Store peuvent aussi suivre une liste de suivi SoulSync depuis le Radar, et écrire sur votre
serveur, en fichiers `.lrc` via File Browser, les paroles que vous avez calées à la main.

</details>

<a name="compiler-depuis-les-sources"></a>

<details>
<summary><b>Compiler depuis les sources</b>: <b>Cloner, signer, choisir un schéma</b></summary>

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

<p>
<a name="confidentialité"></a><a href="https://aura.adrbn.dev/privacy.html"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/privacy-phone.svg"><img src="docs/assets/readme/fr/privacy.svg" width="100%" align="top" alt="Confidentialité. Aura n&#x27;a pas de compte ni de statistiques d&#x27;usage, et n&#x27;envoie rien au développeur. Les mots de passe des serveurs sont gardés dans le trousseau. L&#x27;app parle à votre serveur et aux services publics listés dans la politique de confidentialité, qui dit exactement ce que chacun reçoit."></picture></a>
<a name="comment-lia-a-servi"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/ai-phone.svg"><img src="docs/assets/readme/fr/ai.svg" width="100%" align="top" alt="Comment l&#x27;IA a servi. Aura est le projet d&#x27;une seule personne, construit avec Claude Code, l&#x27;assistant de programmation d&#x27;Anthropic, qui a écrit l&#x27;essentiel du code à partir de mes descriptions. J&#x27;ai décidé de ce que fait Aura et de son allure, relu les changements, et testé les versions sur mon propre iPhone, avec ma propre bibliothèque. Chaque changement est dans l&#x27;historique des commits, avec un message qui dit ce qu&#x27;il fait et pourquoi."></picture>
<a name="contribuer-et-soutenir"></a><a href="https://github.com/adrbn/aura/issues"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/support-phone.svg"><img src="docs/assets/readme/fr/support.svg" width="100%" align="top" alt="Contribuer et soutenir. Bugs et demandes de fonctions : issues ; ils arrivent à une personne. Les pull requests sont les bienvenues, et le journal des modifications (en anglais) dit ce qui a changé et pourquoi. Aura est gratuit, et le restera. S&#x27;il mérite sa place sur votre écran d&#x27;accueil :"></picture></a>
<a href="https://ko-fi.com/adrbn"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/tip-phone.svg"><img src="docs/assets/readme/fr/tip.svg" width="100%" align="top" alt="Offrir un café sur Ko-fi. Une étoile sur le dépôt aide aussi d&#x27;autres personnes à le trouver."></picture></a>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/fr/thanks-phone.svg"><img src="docs/assets/readme/fr/thanks.svg" width="100%" align="top" alt="Merci: willvebert, dominak3, nClarke0101, DMcWetty, Dedeham, iSchack, xkd88, eibhei, vieirabiel, LuckyRUS38, robskaar, ofopass, riemannsum41, myedibleenso, julihuber0, kingchamakh91-ctrl, radenman87, starman-jp, fddsmash, bluesimusi, geraud03, ksharizard, sx273, typowastaken, knitz10, loverlf, xndr78, Wai Han, rcky844, AYDJI, joetul, santiagocento, robertoroig, maximevaillancourt, giacolees, Anotuas"></picture>
</p>

<div align="center">
<details>
<summary><img src="docs/assets/readme/fr/read.svg" alt="Tout lire en version texte" height="44" align="middle"></summary>
<div align="left">
<br>

Aura lit la musique qui est à vous. Importez des morceaux depuis Fichiers sur votre iPhone ou votre iPad et écoutez, sans serveur. Ou branchez-le sur Navidrome, ou sur n'importe quel serveur qui parle l'API Subsonic, et votre bibliothèque est dans votre iPhone, votre iPad, sur votre Apple Watch, dans CarPlay, sur votre Mac et sur votre Apple TV : en qualité d'origine, avec les paroles en rythme, des mix tirés de ce que vous écoutez vraiment, un Radar des sorties de vos artistes, et tout ce que vous avez téléchargé toujours là quand le réseau tombe.

> Aura est un lecteur, pas un service de musique. Il lit vos propres fichiers, ou la bibliothèque d'un serveur Navidrome ou compatible Subsonic qui est à vous, ou auquel vous avez accès. Il n'héberge pas de musique, n'en fournit pas et n'en cherche pas pour vous.

### L'écoute

- **Sans perte, avec un vrai égaliseur**<br>Le FLAC et l'ALAC restent sans perte, ou en 128, 192 ou 320 kbit/s sur une connexion lente. Dix bandes de 32 Hz à 16 kHz, les profils AutoEq de votre casque, une seule courbe à tirer, 15 préréglages, ReplayGain.
- **Une file d'attente qui montre la suite**<br>À la place de la pochette : lire ensuite, ajouter à la fin, glisser pour réordonner. Quand un album ou une playlist se termine, la lecture automatique enchaîne des morceaux proches.
- **Lecture sans blanc**<br>Ou un fondu enchaîné de 1 à 12 secondes, aléatoire, répétition d'un morceau ou de tout, et un minuteur de veille qui coupe après un temps donné ou à la fin du morceau.
- **Tous les formats de votre serveur**<br>WMA, APE, WavPack, DSD et les autres sont convertis en MP3 par votre serveur. Une qualité à part pour le réseau cellulaire, et un cache de streaming jusqu'à la taille que vous fixez.
- **Pour vous, à votre goût**<br>Chaque mix activé ou non, les genres des mix par genre, et 25, 50 ou 100 morceaux par mix.
- **Vitesse et tonalité**<br>De 0,75× à 2×, et la tonalité un demi-ton à la fois, comme sur une platine. SharePlay sur FaceTime, chacun écoutant depuis le même serveur.

### Les paroles

- **Les paroles en rythme**<br>Mot à mot quand votre serveur a le minutage de chaque mot, ligne par ligne sinon. D'abord votre serveur, puis LRCLIB. Touchez une ligne pour y sauter.
- **Prêtes à temps**<br>Les paroles du morceau suivant sont cherchées avant qu'il commence. Pour un duo, un remix ou une autre version, Aura vérifie qu'elles correspondent à la version qui joue.
- **À corriger vous-même**<br>Décalez le minutage si votre casque Bluetooth est en retard, calez vous-même les paroles d'un morceau, un geste par ligne, ou laissez Aura les caler à l'oreille : il écoute le morceau sur l'iPhone et place chaque ligne et chaque mot, même pour des paroles sans minutage. Si elles se décalent, recalez une ligne, son couplet ou toute la suite.
- **La traduction**<br>En option, sous chaque ligne, par Gemini de Google avec votre propre clé d'API gratuite. Seul le morceau que vous traduisez est envoyé : ses lignes, son titre et son artiste.

### Votre bibliothèque

- **Pour vous**<br>Des mix selon l'heure, l'humeur et le genre, chacun avec sa pochette, et Nonstop, un mix sans fin de titres aimés, proches et jamais entendus. Le Mix instantané lance une radio depuis n'importe quel morceau ou artiste. Le Wrapped raconte votre année en dix-huit slides, à partir de ListenBrainz, de Last.fm ou de cet iPhone, avec une carte à partager et un lien pour comparer avec un ami.
- **Radar**<br>Les sorties du mois des artistes que vous écoutez le plus. Ce que votre serveur a se lit en entier ; le reste, en extraits de 30 secondes.
- **Tout, hors ligne**<br>Téléchargez un morceau, un album, une playlist ou toute la bibliothèque, chacun dans sa qualité. Sans réseau, la bibliothèque, la recherche et la lecture continuent.
- **Une seule recherche**<br>Morceaux, albums, artistes et playlists, même avec une faute de frappe, sur l'iPhone et dans toute votre bibliothèque, avec artist:, album:, genre: et year: à portée de doigt. Collez le lien d'un morceau venu d'un autre service pour le retrouver, et filtrez les listes de morceaux par la langue de la musique. Une ligne de paroles retrouve aussi son morceau.
- **Des playlists à votre façon**<br>En grille ou en liste, des filtres, des pochettes tirées de vos photos, des dossiers nommés Dossier/Nom, une section Suggestions et Ajouter des morceaux, Annuler, et Retirer les doublons, qui garde la première copie de chaque morceau. Enregistrez n'importe quelle radio comme playlist ; les changements partent sur votre serveur.
- **Notes, scrobbling et modifications de playlists**<br>Envoyés à votre serveur, ou gardés sur l'iPhone quand vous êtes hors ligne, les favoris aussi. Une playlist gardée téléchargée télécharge ses nouveaux morceaux toute seule.
- **Dossiers et playlists intelligentes**<br>Parcourez et lisez votre musique telle qu'elle est rangée sur le serveur, et écrivez des playlists sous forme de règles (genre, artiste, années, note, écoutes, favoris, ajouts récents) qu'Aura remplit. Les statistiques d'écoute de n'importe quel mois ou année.
- **Plusieurs serveurs**<br>Chacun avec une adresse de la maison et des en-têtes personnalisés en option, et plusieurs dossiers de musique à la fois. Connexion par mot de passe ou par clé API OpenSubsonic. Les serveurs qui ont leur propre certificat fonctionnent aussi.
- **Des pages aux couleurs de leur pochette**<br>Des logos d'artistes sur les photos d'artistes, des pochettes animées, les albums à plusieurs disques, les tags de tri, et des tris qui restent. Albums, artistes, playlists et mixes s'ouvrent sur leur pochette, bord à bord.
- **Vos propres fichiers**<br>Importez des morceaux ou des dossiers entiers depuis Fichiers, même sans serveur.

### Autour de l'iPhone

- **iPad**<br>Une mise en page pour le grand écran, avec les paroles ou la file à côté de la pochette en paysage, et le widget aussi.
- **Écran verrouillé, Centre de contrôle, Dynamic Island, AirPlay et Google Cast**<br>Avec des sauts de 15 secondes sur l'écran verrouillé si vous les préférez, et des widgets En cours de lecture et Playlist pour l'écran d'accueil.
- **Siri et Raccourcis**<br>Lancer un artiste, un album, un morceau, une playlist ou un genre par son nom, mettre en file, aimer, passer. Des liens aura:// pour Raccourcis.
- **iPhone, Mac et Apple TV jouent l'un sur l'autre**<br>Sur le même Wi-Fi : envoyez la musique de l'un à l'autre, pilotez-la depuis n'importe lequel (lecture, file d'attente, volume), et voyez ce que joue l'autre dans un second mini lecteur. Vos AirPods restent sur l'appareil qui joue.
- **Liens de partage**<br>Ils ouvrent un morceau sur d'autres services.
- **Paysage**<br>La pochette, le morceau et de grandes commandes. Glissez pour changer de morceau, touchez l'heure pour l'agrandir, ou lisez les paroles.
- **À votre goût**<br>Clair ou sombre, la couleur d'accent de votre choix, onglets et sections de l'accueil dans votre ordre, et des mises en page pour l'iPhone Duo.
- **29 langues**<br>Français, anglais, italien, espagnol, catalan, allemand, néerlandais, portugais (Portugal et Brésil), suédois, norvégien, danois, finnois, polonais, tchèque, roumain, ukrainien, russe, grec, turc, thaï, japonais, coréen, arabe, hébreu, indonésien, vietnamien et chinois (simplifié et traditionnel).

### Aura 2.0

- **Des pages à la couleur de leur pochette**<br>Albums, artistes, playlists et mix s’ouvrent sur leur image, d’un bord à l’autre.
- **Pas besoin de serveur pour commencer**<br>Importez des titres ou des dossiers entiers depuis Fichiers.
- **Mode paysage**<br>La pochette, le titre et de grandes commandes, sur un bureau ou un support de voiture.
- **Des paroles calées à l’oreille**<br>Décalez une ligne, son couplet, ou tout ce qui suit.
- **Un nouveau lecteur sur Apple Watch**<br>Les paroles et la suite de la file sont à un geste.
- **Des pochettes animées sur l’écran verrouillé**<br>Avec iOS 26.
- **29 langues**<br>L’arabe, l’hébreu, l’indonésien et le vietnamien sont nouveaux.

### Apple Watch, CarPlay, Mac, Apple TV, iPhone Duo

- **Apple Watch**<br>En cours de lecture, les paroles, la file d'attente et la bibliothèque au poignet, la Digital Crown sur le volume.
- **CarPlay (version App Store)**<br>L'accueil avec les mix et le Radar, les albums en grilles de pochettes, vos playlists, tous vos artistes de A à Z, les radios internet de votre serveur, un onglet Téléchargé et vos playlists hors ligne qui jouent sans connexion, et un bouton Radio qui enchaîne une musique proche du morceau.
- **Mac (macOS 15)**<br>Fait du même code que l'app iPhone. Toute la bibliothèque dans une fenêtre avec une barre latérale ; À suivre dans un panneau latéral à réordonner en glissant, avec un clic droit pour Lire ensuite, Lancer la radio, la note et le téléchargement ; les paroles en plein écran ; le Radar, le Wrapped, les téléchargements, l'égaliseur et un lecteur dans la barre des menus.
- **Apple TV (tvOS 26, sur l'App Store)**<br>L'Accueil avec les mix, la Bibliothèque avec ses tris et filtres, la Recherche, les pages d'album et d'artiste, et En cours de lecture en plein écran sur la pochette floutée, avec les paroles qui suivent la chanson. Sans toucher la télécommande pendant cinq secondes, les contrôles s'effacent et l'écran ne garde que la pochette, la chanson et les paroles, qu'on peut agrandir depuis la TV, l'iPhone ou le Mac.
- **iPhone Duo**<br>Ouvert, En cours de lecture garde le lecteur à gauche avec les paroles ou la file d'attente à côté.

### App Store, IPA, Mac

|  | App Store | IPA (à installer soi-même) | Mac (aperçu) |
| --- | --- | --- | --- |
| **Fonctionne sur** | iPhone, iPad, Apple Watch, CarPlay, Apple TV | iPhone, iPad, Apple Watch | Mac |
| **Demande** | iOS 18, iPadOS 18, watchOS 11, tvOS 26 | iOS 18, iPadOS 18, watchOS 11, un outil de sideload | macOS 15, Apple silicon ou Intel |
| **CarPlay** | Oui | Non : re-signer fait perdre l'autorisation CarPlay d'Apple | – |
| **Get It (Soulseek via votre propre slskd)** | Non | À activer, Réglages → Developer Options | À activer, Réglages → Developer |
| **Vérification NetEase du minutage des paroles** | Non | Oui | Oui |
| **Télécharger** | [App Store](https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github) | [Dernier IPA](https://github.com/adrbn/aura/releases/latest) | [DMG Mac](https://github.com/adrbn/aura/releases/download/v2.0.0-build.676/Aura-mac-2.0.0-build.676.dmg) |

Tout est gratuit, sans compte et sans achats intégrés.

**Confidentialité.** Aura n'a pas de compte ni de statistiques d'usage, et n'envoie rien au développeur. Les mots de passe des serveurs sont gardés dans le trousseau. L'app parle à votre serveur et aux services publics listés dans la politique de confidentialité, qui dit exactement ce que chacun reçoit.

**Comment l'IA a servi.** Aura est le projet d'une seule personne, construit avec Claude Code, l'assistant de programmation d'Anthropic, qui a écrit l'essentiel du code à partir de mes descriptions. J'ai décidé de ce que fait Aura et de son allure, relu les changements, et testé les versions sur mon propre iPhone, avec ma propre bibliothèque. Chaque changement est dans l'historique des commits, avec un message qui dit ce qu'il fait et pourquoi.

**Contribuer et soutenir.** Bugs et demandes de fonctions : issues ; ils arrivent à une personne. Les pull requests sont les bienvenues, et le journal des modifications (en anglais) dit ce qui a changé et pourquoi. Aura est gratuit, et le restera. S'il mérite sa place sur votre écran d'accueil :

</div>
</details>
</div>

<details>
<summary><b>Qui a fait quoi</b></summary>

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

</details>

[GPL-3.0](LICENSE) © 2026 adrbn. Vous pouvez partager et modifier Aura sous la même licence ; une version modifiée que
vous distribuez doit rester ouverte, sous GPL-3.0.

<details>
<summary><b>Crédits</b></summary>

- [LRCLIB](https://lrclib.net) pour les paroles, [MusicBrainz](https://musicbrainz.org) pour les crédits des morceaux, le catalogue public de [Deezer](https://www.deezer.com) pour les pochettes, les photos d'artistes, le Radar, les extraits et les liens de partage, et l'API iTunes Search pour les liens de partage aussi.
- En option, avec votre propre clé : [Google Gemini](https://ai.google.dev) pour la traduction des paroles et [Last.fm](https://www.last.fm) pour les statistiques d'écoute.
- Polices : [Archivo](https://github.com/Omnibus-Type/Archivo) et Vavin, toutes deux sous SIL Open Font License 1.1.
- Les images iPhone, Duo, Mac et Apple TV sont de vraies captures de l'app sur la bibliothèque du développeur ; celles de la montre sont les écrans de l'app, dessinés par `scripts/watch-screenshots.sh`.

</details>

<sub>Aura n'est affilié ni à Navidrome, ni à Subsonic, ni à Apple. Toutes les marques appartiennent à leurs propriétaires respectifs.</sub>
