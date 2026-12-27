<div align="center">

<img src="docs/assets/icon.png" width="72" height="72" alt="Icono de la app Aura">

# Aura

**Tu servidor de música, en tu iPhone, iPad, Apple Watch, Mac y Apple TV.** Un reproductor nativo para Navidrome y Subsonic:
streaming sin pérdida, letras que se iluminan palabra por palabra, mixes hechos con lo que escuchas de verdad y toda tu biblioteca sin conexión.

<a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github"><img src="docs/assets/badge-appstore-en.svg" alt="Descargar en el App Store" height="48"></a>&nbsp;&nbsp;
<a href="https://ko-fi.com/adrbn"><img src="docs/assets/kofi-support.png" alt="Apóyame en Ko-fi" height="48"></a>
<br><br>
<a href="https://github.com/adrbn/aura/releases/latest"><img src="docs/assets/btn-download.svg" alt="Descargar el IPA" height="40"></a>&nbsp;
<a href="https://github.com/adrbn/aura/releases/tag/v2.0.0-build.675"><img src="docs/assets/btn-mac.svg" alt="Descargar para Mac" height="40"></a>
<br>
<a href="#qué-hace"><img src="docs/assets/btn-features.svg" alt="Funciones" height="40"></a>&nbsp;
<a href="#compilar-desde-el-código"><img src="docs/assets/btn-source.svg" alt="Compilar desde el código" height="40"></a>
<br><br>
<img src="docs/assets/pages.svg" alt="Cuatro páginas de Aura, listas, álbumes y el Radar, cada una del color de su portada" width="100%">
<br><br>

[![iOS y iPadOS 18+](https://img.shields.io/badge/iOS%20%2F%20iPadOS-18%2B-EB534D?style=flat-square&labelColor=121212&logo=apple&logoColor=white)](#consigue-aura)
[![macOS 26+](https://img.shields.io/badge/macOS-26%2B%20vista%20previa-EB534D?style=flat-square&labelColor=121212&logo=apple&logoColor=white)](#consigue-aura)
[![watchOS 11+](https://img.shields.io/badge/watchOS-11%2B-EB534D?style=flat-square&labelColor=121212&logo=apple&logoColor=white)](#consigue-aura)
[![tvOS 26+](https://img.shields.io/badge/tvOS-26%2B-EB534D?style=flat-square&labelColor=121212&logo=apple&logoColor=white)](#consigue-aura)
[![Navidrome / Subsonic](https://img.shields.io/badge/servidor-Navidrome%20%2F%20Subsonic-EB534D?style=flat-square&labelColor=121212)](#consigue-aura)
[![En navidrome.org](https://img.shields.io/badge/en-navidrome.org-EB534D?style=flat-square&labelColor=121212)](https://www.navidrome.org/apps/)
[![Sin rastreo](https://img.shields.io/badge/rastreo-ninguno-EB534D?style=flat-square&labelColor=121212)](#privacidad)
[![Última versión](https://img.shields.io/github/v/release/adrbn/aura?include_prereleases&filter=v*&style=flat-square&labelColor=121212&color=EB534D&label=versi%C3%B3n)](https://github.com/adrbn/aura/releases/latest)
[![Licencia GPL-3.0](https://img.shields.io/badge/licencia-GPL--3.0-EB534D?style=flat-square&labelColor=121212)](LICENSE)

<sub><a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github">En el App Store</a> como <b>Aura: Navidrome Music Player</b> · Gratis y de código abierto · Usa tu propio servidor</sub>

[English](README.md) · [Français](README.fr.md) · Español · [Deutsch](README.de.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [日本語](README.ja.md) · [简体中文](README.zh-Hans.md) · [한국어](README.ko.md) · [Русский](README.ru.md)

</div>

---

Aura reproduce la música de tu propio servidor. Conéctalo a Navidrome, o a cualquier servidor que hable la API de
Subsonic, y tu biblioteca estará en tu iPhone, tu iPad, tu Apple Watch, en CarPlay, en tu Mac y en tu Apple TV: en su calidad original,
con letras a tiempo, mixes hechos con lo que de verdad escuchas, un Radar de los lanzamientos de tus artistas, y todo lo
que descargues sigue ahí aunque no haya cobertura.

> **Aura es un cliente, no un servicio de música.** Se conecta a un servidor Navidrome o compatible con Subsonic que sea
> tuyo o al que tengas acceso. Reproduce tu biblioteca; no aloja, no proporciona ni busca música por ti.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/aura-hero-light.svg">
    <img src="docs/assets/aura-hero.svg" alt="Aura en un Apple TV, un Mac, un iPad, un Apple Watch, un iPhone Duo abierto y un iPhone, en capturas de la app: Inicio, listas, Reproduciendo, letras sincronizadas y un álbum" width="720">
  </picture>
</p>

## Qué hace

<img src="docs/assets/bands-es.svg" alt="Los álbumes se abren en su portada. De borde a borde, y toda la página toma sus colores. Sin pérdida, desde tu servidor. Tus archivos FLAC y ALAC originales, desde Navidrome o cualquier servidor Subsonic. Las listas también, con tu foto. Ordénalas, fíltralas, o importa una carpeta y escucha sin servidor. Una mezcla nueva cada día. Descubrimientos del día elige treinta canciones para ti. El Radar sigue a tus artistas. Los lanzamientos de quienes escuchas, en un solo lugar. Letras a tiempo con la canción. Palabra por palabra o línea por línea, con la traducción debajo de cada línea." width="100%">

<table>
  <tr>
    <td valign="top" width="50%"><b>Sin pérdida, con un ecualizador de verdad</b><br>FLAC y ALAC se quedan sin pérdida, o a 128, 192 o 320 kbps con una conexión lenta. Diez bandas de 32 Hz a 16 kHz, perfiles AutoEq para tus auriculares, una sola curva que arrastras, 15 preajustes, ReplayGain.</td>
    <td valign="top" width="50%"><b>Letras a tiempo</b><br>Palabra por palabra cuando tu servidor tiene el tiempo de cada palabra, línea por línea si no. Primero de tu servidor, luego de <a href="https://lrclib.net">LRCLIB</a>. Toca una línea para saltar a ella.</td>
  </tr>
  <tr>
    <td valign="top" width="50%"><b>Hecho para ti</b><br>Mixes según la hora del día, el estado de ánimo y el género, cada uno con su portada, y Nonstop, un mix sin fin de canciones que te gustan, cercanas y aún sin escuchar. Mix instantáneo inicia una radio desde cualquier canción o artista. Wrapped cuenta tu año en dieciocho diapositivas, desde ListenBrainz, Last.fm o este iPhone, con una tarjeta para compartir y un enlace para compararlo con un amigo.</td>
    <td valign="top" width="50%"><b>Radar</b><br>Los lanzamientos del mes de los artistas que más escuchas. Lo que tiene tu servidor suena completo; el resto, en fragmentos de 30 segundos.</td>
  </tr>
  <tr>
    <td valign="top" width="50%"><b>Todo, sin conexión</b><br>Descarga una canción, un álbum, una lista o toda la biblioteca, cada uno en su calidad. Sin cobertura, la biblioteca, la búsqueda y la reproducción siguen funcionando.</td>
    <td valign="top" width="50%"><b>Apple Watch y CarPlay</b><br>Reproduciendo, letras, A continuación y la biblioteca en tu muñeca, con la Digital Crown en el volumen. CarPlay en la versión del App Store.</td>
  </tr>
</table>

## Novedades de la 2.0

<img src="docs/assets/two-point-zero.svg" alt="2.0, cada cifra rellena con una portada, sobre tres iPhone: After Hours de The Weeknd, Hurry up, We&#x27;re Dreaming de M83 y una lista" width="100%">
<br><br>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/new-es-light.svg">
  <img src="docs/assets/new-es.svg" alt="Páginas del color de su portada. Álbumes, artistas, listas y mezclas se abren en su imagen, de borde a borde. Sin servidor para empezar. Importa canciones o carpetas enteras desde Archivos. Modo horizontal. La portada, la canción y controles grandes, para el escritorio o el coche. Letras ajustadas de oído. Mueve una línea, su estrofa o todo lo que sigue. Un reproductor nuevo en el Apple Watch. La letra y lo que suena después, a un gesto. Portadas animadas en la pantalla bloqueada. Con iOS 26. 29 idiomas. Árabe, hebreo, indonesio y vietnamita son nuevos." width="100%">
</picture>

[Todas las novedades de Aura 2.0](https://github.com/adrbn/aura/releases/tag/v2.0.0-build.675)

## Todas las funciones

**Escuchar**

- **Una cola en la que ves lo que viene**, en lugar de la portada: reproducir a continuación, añadir al final, arrastrar para reordenar. Cuando termina un álbum o una lista, la reproducción automática sigue con canciones parecidas.
- **Reproducción sin pausas** o un fundido de 1 a 12 segundos, aleatorio, repetir una o todas, y un temporizador que para tras un tiempo fijado o al final de la canción.
- **Cualquier formato de tu servidor**: WMA, APE, WavPack, DSD y otros los convierte tu servidor a MP3. Una calidad aparte para datos móviles, y una caché de streaming del tamaño que elijas.
- **Hecho para ti, a tu manera**: cada mix activado o no, los géneros que usan los mixes por género, y 25, 50 o 100 canciones por mix.
- **Velocidad** de 0,75× a 2×, y **tono** semitono a semitono, como en un tocadiscos. **SharePlay** por FaceTime, todos escuchando desde el mismo servidor.

**Letras**

- **Listas a tiempo**: la letra de la siguiente canción se busca antes de que empiece. Para un dúo, un remix u otra versión, Aura comprueba que coincide con la versión que suena.
- **Tuyas para corregir**: ajusta el tiempo si tus auriculares Bluetooth van con retraso, sincroniza tú mismo la letra de una canción con un toque por línea, o deja que Aura la sincronice de oído: escucha la canción en el iPhone y coloca cada línea y cada palabra, incluso en letras que no tenían tiempos. Si se desajusta, mueve una línea, su estrofa o todo lo que sigue.
- **Traducción**, opcional, bajo cada línea, con Gemini de Google y una clave de API gratuita tuya. Solo se envía la canción en la que tocas traducir: sus líneas, título y artista.

**Tu biblioteca**

- **Una sola búsqueda** en canciones, álbumes, artistas y listas que perdona las erratas, hecha en el iPhone sobre toda tu biblioteca, con `artist:`, `album:`, `genre:` y `year:` a un toque. Pega el enlace de una canción de otro servicio para encontrarla aquí, y filtra las listas de canciones por el idioma de la música. Una línea de la letra también encuentra su canción.
- **Listas a tu manera**: en cuadrícula o en lista, filtros, portadas con tus fotos, carpetas con nombres como `Carpeta/Nombre`, una sección Sugerencias y Añadir canciones, Deshacer y Quitar duplicados, que conserva la primera copia de cada canción. Guarda cualquier radio como lista; los cambios van a tu servidor.
- **Valoraciones, scrobbling y cambios en las listas** van a tu servidor, y esperan en el iPhone mientras estás sin conexión, los favoritos también. Mantén una lista descargada: sus canciones nuevas se descargan solas.
- **Carpetas y listas inteligentes**: explora y reproduce tu música tal como está guardada en el servidor, y escribe listas como reglas (género, artista, años, valoración, reproducciones, favoritos, añadidas recientemente) que Aura rellena. **Estadísticas de escucha** de cualquier mes o año.
- **Varios servidores**, cada uno con una dirección opcional para la red de casa y cabeceras personalizadas, y varias carpetas de música a la vez. Inicio de sesión con contraseña o con una clave de API de OpenSubsonic. También funcionan los servidores con su propio certificado.
- **Páginas del color de su portada**, logotipos de artista sobre las fotos de artista, portadas animadas, álbumes de varios discos, etiquetas de orden, y órdenes que se mantienen. Álbumes, artistas, listas y mezclas se abren sobre su portada, de borde a borde.
- **Tus propios archivos**: importa canciones o carpetas enteras desde Archivos, incluso sin servidor.

**Alrededor del iPhone**

- **iPad**: pensado para la pantalla grande, con la letra o la cola junto a la portada en horizontal, y el widget también.
- **Pantalla bloqueada, Centro de control, Dynamic Island, AirPlay y Google Cast**, con saltos de 15 segundos en la pantalla bloqueada si los prefieres, y widgets Reproduciendo y de lista para la pantalla de inicio.
- **Siri y Atajos**: reproduce un artista, álbum, canción, lista o género por su nombre, añade a la cola, marca como favorito, salta. **Enlaces `aura://`** para Atajos.
- **iPhone, Mac y Apple TV reproducen unos en otros** en la misma Wi-Fi: envía la música de uno a otro, contrólala desde cualquiera (controles, cola, volumen) y ve lo que suena en el otro en un segundo minirreproductor. Tus AirPods se quedan con el dispositivo que suena.
- **Enlaces para compartir** que abren una canción en otros servicios.
- **Horizontal**: la portada, la canción y controles grandes. Desliza para cambiar de canción, toca la hora para ampliarla o lee la letra.
- **A tu gusto**: claro u oscuro, cualquier color de acento, pestañas y secciones de Inicio en tu orden y diseños para el iPhone Duo.
- **29 idiomas**: inglés, francés, italiano, español, catalán, alemán, neerlandés, portugués (Portugal y Brasil), sueco, noruego, danés, finés, polaco, checo, rumano, ucraniano, ruso, griego, turco, tailandés, japonés, coreano, árabe, hebreo, indonesio, vietnamita y chino (simplificado y tradicional).

## En cada dispositivo

**iPhone**

<p align="center">
  <img src="docs/assets/shots-ios.webp" width="100%" alt="La app del iPhone: Reproduciendo, Inicio con mixes, una radio, letras sincronizadas, una página de artista, la Biblioteca, las descargas con CarPlay y Apple Watch, y la privacidad" />
</p>

**Apple Watch**

<p align="center">
  <img src="docs/assets/shots-watch.webp" width="64%" alt="La app del Apple Watch: Reproduciendo, letras, A continuación y la Biblioteca" />
</p>

**CarPlay** (versión del App Store): Inicio con los mixes y el Radar, álbumes en cuadrículas de portadas, tus listas,
todos los artistas de la A a la Z, las emisoras de radio por internet de tu servidor, una pestaña Descargado y tus
listas sin conexión que suenan sin cobertura, y un botón Radio que sigue la canción con música parecida.

**Mac** (macOS 26): hecho con el mismo código que la app del iPhone. Toda la biblioteca en una ventana con
barra lateral; A continuación como panel lateral que reordenas arrastrando, con clic derecho para Reproducir a
continuación, Iniciar radio, valorar y descargar; letras a pantalla completa; Radar, Wrapped, descargas, el ecualizador y un
reproductor en la barra de menús.

<p align="center">
  <img src="docs/assets/mac-1-home.webp" width="49%" alt="Aura para Mac: Inicio con álbumes recientes y los mixes Hecho para ti, la barra lateral y la barra del reproductor" />
  <img src="docs/assets/mac-2-album.webp" width="49%" alt="Aura para Mac: la página de un álbum con el color de su portada, sus canciones y la barra del reproductor" />
</p>

**Apple TV** (tvOS 26, en el App Store): Inicio con los mixes, la Biblioteca con sus orden y filtros, la Búsqueda, las páginas de álbum y de artista, y Reproduciendo a pantalla completa sobre la portada difuminada, con la letra siguiendo la canción. Tras cinco segundos sin tocar el mando, los controles se desvanecen y la pantalla deja solo la portada, la canción y la letra, que se puede agrandar desde la tele, el iPhone o el Mac.

<p align="center">
  <img src="docs/assets/tv-1-lyrics.webp" width="49%" alt="Aura en Apple TV: Reproduciendo con la letra sincronizada, sin controles" />
  <img src="docs/assets/tv-2-ambient.webp" width="49%" alt="Aura en Apple TV: sin letra, portada y canción centradas" /><br>
  <img src="docs/assets/tv-3-home.webp" width="49%" alt="Aura en Apple TV: Inicio con los mixes" />
  <img src="docs/assets/tv-4-library.webp" width="49%" alt="Aura en Apple TV: la Biblioteca" />
</p>

**iPhone Duo**: abierto, Reproduciendo mantiene el reproductor a la izquierda con la letra o la cola al lado.

<p align="center">
  <img src="docs/assets/shots-duo.webp" width="100%" alt="Aura abierto en el iPhone Duo: Reproduciendo con la cola y su encabezado A continuación junto al reproductor, y la página de un álbum con la portada a la izquierda y el título y los botones al lado" />
</p>

## Consigue Aura

Todo gratis, sin cuenta y sin compras dentro de la app.

| | App Store | IPA (sideload) | Mac (vista previa) |
|---|---|---|---|
| Funciona en | iPhone, iPad, Apple Watch, CarPlay, Apple TV | iPhone, iPad, Apple Watch | Mac |
| Requiere | iOS 18, iPadOS 18, watchOS 11, tvOS 26 | iOS 18, iPadOS 18, watchOS 11, una herramienta de sideload | macOS 26, Apple silicon o Intel |
| CarPlay | Sí | No: volver a firmar elimina el permiso de CarPlay de Apple | – |
| Get It (Soulseek con tu propio [slskd](https://github.com/slskd/slskd)) | No | Opcional, Ajustes → Developer Options | Opcional, Ajustes → Developer |
| Comprobación de tiempos de letras con NetEase | No | Sí | Sí |
| Descarga | [App Store](https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github) | [Último IPA](https://github.com/adrbn/aura/releases/latest) | [DMG para Mac](https://github.com/adrbn/aura/releases/download/v2.0.0-build.675/Aura-mac-2.0.0-build.675.dmg) |

¿En iOS 15 a 17? [rcky844](https://github.com/rcky844) mantiene una versión no oficial para dispositivos antiguos: [ancient-ios-support](https://github.com/rcky844/aura/tree/ancient-ios-support).

Para reproducir tu biblioteca en streaming necesitas un servidor [Navidrome](https://www.navidrome.org), o cualquier servidor que hable la API
de Subsonic 1.16.1 (se usan las extensiones de OpenSubsonic cuando las ofrece). ¿Aún no tienes servidor? Prueba la demo
pública de Navidrome: `https://demo.navidrome.org`, usuario `demo`, contraseña `demo`.

<details>
<summary><b>Instalar el IPA</b></summary>

1. Instala una herramienta de sideload en tu iPhone: [AltStore](https://altstore.io), [SideStore](https://sidestore.io) o Feather.
2. Descarga `Aura-v<version>-build.<number>.ipa` desde la [última versión](https://github.com/adrbn/aura/releases/latest). Cada versión indica su suma de comprobación SHA-256.
3. Abre el IPA en tu herramienta de sideload e instálalo.
4. En el primer arranque iOS bloquea la app: ve a **Ajustes → General → VPN y gestión de dispositivos** y confía en el perfil del desarrollador.
5. Abre Aura e introduce la dirección de tu servidor, tu usuario y tu contraseña.

Instalar un IPA nuevo encima de uno anterior conserva tus servidores, contraseñas, descargas y fijados. Con un Apple ID
gratuito, la firma caduca a los 7 días y la herramienta de sideload tiene que renovarla; es un límite de iOS, no de Aura.

</details>

<details>
<summary><b>Instalar la app para Mac</b></summary>

1. Descarga [`Aura-mac-2.0.0-build.675.dmg`](https://github.com/adrbn/aura/releases/download/v2.0.0-build.675/Aura-mac-2.0.0-build.675.dmg) desde la [versión para Mac](https://github.com/adrbn/aura/releases/tag/v2.0.0-build.675), que indica su suma SHA-256, y ábrelo.
2. Arrastra **Aura** a **Aplicaciones**.
3. Abre Aura. La app está firmada con un Developer ID y notarizada por Apple, así que se abre como cualquier otra app.
4. Introduce la dirección de tu servidor, tu usuario y tu contraseña.

La app para Mac es una vista previa: la app del iPhone es la que se prueba cada día.

</details>

<details>
<summary><b>Qué hacen Get It y la comprobación de NetEase</b></summary>

**Get It** consigue lo que le falta a tu biblioteca: un lanzamiento del Radar, un resultado de Deezer en Buscar, las
canciones que faltan de un álbum que solo tienes en parte (una a una, o con Conseguir todo), o el corazón en un
fragmento en Reproduciendo. Aura encuentra el lanzamiento en Soulseek a través de tu slskd, lo descarga y espera a que
tu servidor lo añada, mostrando cada paso en pantalla. Nada pasa por el servidor de nadie más. Descarga solo música
sobre la que tengas derechos.

La **comprobación de NetEase** pide al catálogo de NetEase, por título, artista y duración, letras sincronizadas con la
grabación exacta, porque las fuentes de letras a menudo guardan un remix con los tiempos del original.

Las versiones de sideload también pueden seguir una lista de seguimiento de SoulSync desde el Radar, y escribir en tu
servidor las letras que sincronizas a mano como archivos `.lrc` mediante File Browser.

</details>

## Compilar desde el código

<details>
<summary><b>Clonar, firmar, elegir un esquema</b></summary>

```bash
git clone https://github.com/adrbn/aura
cd aura
open Aura/Aura.xcodeproj
```

- Xcode 26 o posterior (los archivos para el App Store se hacen con Xcode 27).
- Elige tu propio equipo en Signing & Capabilities, y pon en el ajuste de compilación `AURA_BUNDLE_BASE`, a nivel de proyecto, un identificador de bundle que sea tuyo. Los targets del widget, de la app del reloj y del Mac derivan el suyo de él.
- Esquemas y configuraciones:
  - **Aura**, con `Debug` y `Release`: la versión de sideload, con Get It y la comprobación de NetEase.
  - **Aura-AppStore**, con `Release-AppStore`: compilada con el indicador `APPSTORE_BUILD`, que deja fuera las funciones exclusivas del sideload.
  - **Aura-mac**: la app para Mac.
  - **Aura-tv**: la app para Apple TV.
- CarPlay necesita el permiso `carplay-audio` de Apple en tu propio equipo.
- `scripts/watch-screenshots.sh` dibuja las pantallas de la app del reloj en un Mac sin reloj ni simulador.

Las fuentes (Vavin y Archivo, ambas con licencia SIL OFL 1.1) están en el repositorio, así que un clon recién hecho
compila sin añadir nada.

Las imágenes de esta página las genera [`docs/assets/make_svgs.py`](docs/assets/make_svgs.py) (Python, solo la
biblioteca estándar): `python3 docs/assets/make_svgs.py && python3 docs/assets/make_pages.py` vuelve a generar todos los SVG a partir de las capturas reales
guardadas en pequeño en `docs/assets/readme-src/`.

</details>

## Privacidad

Aura no tiene cuenta ni analíticas, y no envía nada al desarrollador. Las contraseñas de los servidores se guardan en el
Llavero. La app habla con tu servidor y con los servicios públicos que figuran en la
[política de privacidad](https://aura.adrbn.dev/privacy.html), que dice exactamente qué recibe cada uno.

## Cómo se usó la IA

Aura es un proyecto de una sola persona, hecho con Claude Code, el asistente de programación de Anthropic, que escribió
la mayor parte del código a partir de mis descripciones. Yo decidí qué hace Aura y cómo se ve, revisé los cambios y probé
las versiones en mi propio iPhone, con mi propia biblioteca. Cada cambio está en el historial de commits, con un mensaje
que dice qué hace y por qué.

## Contribuir y apoyar

Errores y peticiones de funciones: [issues](https://github.com/adrbn/aura/issues); los lee una persona. Las pull requests
son bienvenidas, y el [registro de cambios](CHANGELOG.md) (en inglés) dice qué cambió y por qué. Aura es gratis, y
seguirá siéndolo. Si se gana un sitio en tu pantalla de inicio:

<a href="https://ko-fi.com/adrbn"><img src="docs/assets/btn-tip.svg" height="64" alt="Invítame a un café en Ko-fi"></a>

Una estrella en el repositorio también ayuda a que otras personas lo encuentren.

### Gracias

A las personas cuyos informes e ideas dieron forma a Aura:

- [willvebert](https://github.com/willvebert): los botones y la navegación hacia atrás de CarPlay, la búsqueda con Siri, los géneros excluidos de los mixes
- [dominak3](https://github.com/dominak3): el cambio automático de servidor, los botones personalizables del reproductor, las descargas de Favoritos, el minirreproductor que sigue el gesto, el checo y muchos informes de errores
- [eibhei](https://github.com/eibhei): marcar como favorita la canción en curso desde el widget y la pantalla bloqueada
- [vieirabiel](https://github.com/vieirabiel): el streaming en AAC
- [LuckyRUS38](https://github.com/LuckyRUS38): retomar la cola en otro dispositivo
- [robskaar](https://github.com/robskaar): Google Cast
- [ofopass](https://github.com/ofopass): el reproductor compacto
- [riemannsum41](https://github.com/riemannsum41): Escuchado a menudo por álbumes
- [myedibleenso](https://github.com/myedibleenso): el inicio de sesión con clave de API
- [julihuber0](https://github.com/julihuber0): los Favoritos y los álbumes de varios discos en CarPlay, y la corrección de las canciones transcodificadas que se reiniciaban
- [rcky844](https://github.com/rcky844): la compatibilidad con iOS 18 y watchOS 11, la barra del reproductor en pantallas pequeñas y las acciones de la biblioteca en modo edición
- [AYDJI](https://github.com/AYDJI): los Descubrimientos del día, y el widget de lista
- [joetul](https://github.com/joetul): las radios por internet en la Biblioteca y CarPlay
- [santiagocento](https://github.com/santiagocento): las carpetas de música
- [robertoroig](https://github.com/robertoroig): los arreglos del Apple Watch para relojes pequeños, y un Reproduciendo cuya canción abre su álbum y su artista
- [nClarke0101](https://github.com/nClarke0101): las cabeceras HTTP personalizadas, las descargas en el Apple Watch
- [DMcWetty](https://github.com/DMcWetty): varias carpetas de música a la vez
- [Dedeham](https://github.com/Dedeham): filtros de canciones que se mantienen al volver
- [kingchamakh91-ctrl](https://github.com/kingchamakh91-ctrl): importar canciones desde Archivos
- [radenman87](https://github.com/radenman87): deslizar entre canciones en horizontal
- [starman-jp](https://github.com/starman-jp): el interruptor de reproducción automática
- [fddsmash](https://github.com/fddsmash): los servidores con su propio certificado
- [bluesimusi](https://github.com/bluesimusi): todos los álbumes en el Mac más allá de los 500 primeros, y avisos sobre el Apple TV
- [geraud03](https://github.com/geraud03): sin salvapantallas en el Apple TV mientras suena música
- [ksharizard](https://github.com/ksharizard): las escuchas sin conexión y las listas descargadas en el Apple Watch
- [sx273](https://github.com/sx273): las portadas animadas en la pantalla bloqueada, y las páginas de artista
- [typowastaken](https://github.com/typowastaken): letras que se iluminan con más suavidad
- [knitz10](https://github.com/knitz10): tres descargas a la vez, letras que siguen a tu servidor, y muchos avisos
- [loverlf](https://github.com/loverlf): menos trabajo para los servidores que convierten canciones
- [xndr78](https://github.com/xndr78): ocultar el corazón en las listas de canciones
- [maximevaillancourt](https://github.com/maximevaillancourt): dos arreglos para el mando del Apple TV
- [giacolees](https://github.com/giacolees): los enlaces a artistas y álbumes y la barra lateral en el Mac
- [Anotuas](https://github.com/Anotuas): el índice A–Z de artistas, álbumes y carpetas, y la pantalla de bloqueo que sigue al sonido

Y a todas las personas cuyos cafés en [Ko-fi](https://ko-fi.com/adrbn) mantienen vivo Aura.

## Licencia

[GPL-3.0](LICENSE) © 2026 adrbn. Puedes compartir y modificar Aura bajo la misma licencia; una versión modificada que
distribuyas debe seguir abierta bajo GPL-3.0.

<details>
<summary><b>Créditos</b></summary>

- [LRCLIB](https://lrclib.net) para las letras, [MusicBrainz](https://musicbrainz.org) para los créditos de las canciones, el catálogo público de [Deezer](https://www.deezer.com) para portadas, fotos de artistas, el Radar, los fragmentos y los enlaces para compartir, y la API iTunes Search también para los enlaces para compartir.
- Opcional, con tu propia clave: [Google Gemini](https://ai.google.dev) para traducir letras y [Last.fm](https://www.last.fm) para las estadísticas de escucha.
- Fuentes: [Archivo](https://github.com/Omnibus-Type/Archivo) y Vavin, ambas con la SIL Open Font License 1.1.
- Las imágenes del iPhone, el reloj y el Duo son capturas reales de la app reproduciendo la biblioteca del desarrollador; las capturas del Mac usan el servidor de demostración público de Navidrome.

</details>

<sub>Aura no está afiliada a Navidrome, Subsonic ni Apple. Todas las marcas pertenecen a sus respectivos propietarios.</sub>
