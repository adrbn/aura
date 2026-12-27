<div align="center">

<img src="docs/assets/icon.png" width="72" height="72" alt="Ícone do app Aura">

# Aura

**Seu servidor de música, no seu iPhone, iPad, Apple Watch, Mac e Apple TV.** Um player nativo para Navidrome e Subsonic:
streaming sem perdas, letras que se acendem palavra por palavra, mixes feitos com o que você ouve de verdade e toda a sua biblioteca offline.

<a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github"><img src="docs/assets/badge-appstore-en.svg" alt="Baixar na App Store" height="48"></a>&nbsp;&nbsp;
<a href="https://ko-fi.com/adrbn"><img src="docs/assets/kofi-support.png" alt="Me apoie no Ko-fi" height="48"></a>
<br><br>
<a href="https://github.com/adrbn/aura/releases/latest"><img src="docs/assets/btn-download.svg" alt="Baixar o IPA" height="40"></a>&nbsp;
<a href="https://github.com/adrbn/aura/releases/tag/v2.0.0-build.675"><img src="docs/assets/btn-mac.svg" alt="Baixar para Mac" height="40"></a>
<br>
<a href="#o-que-ele-faz"><img src="docs/assets/btn-features.svg" alt="Recursos" height="40"></a>&nbsp;
<a href="#compilar-a-partir-do-código"><img src="docs/assets/btn-source.svg" alt="Compilar a partir do código" height="40"></a>
<br><br>
<img src="docs/assets/pages.svg" alt="Quatro páginas do Aura lado a lado, playlists, álbuns e o Radar, cada uma na cor da sua capa" width="100%">
<br><br>

[![iOS e iPadOS 18+](https://img.shields.io/badge/iOS%20%2F%20iPadOS-18%2B-EB534D?style=flat-square&labelColor=121212&logo=apple&logoColor=white)](#baixe-o-aura)
[![macOS 26+](https://img.shields.io/badge/macOS-26%2B%20pr%C3%A9via-EB534D?style=flat-square&labelColor=121212&logo=apple&logoColor=white)](#baixe-o-aura)
[![watchOS 11+](https://img.shields.io/badge/watchOS-11%2B-EB534D?style=flat-square&labelColor=121212&logo=apple&logoColor=white)](#baixe-o-aura)
[![tvOS 26+](https://img.shields.io/badge/tvOS-26%2B-EB534D?style=flat-square&labelColor=121212&logo=apple&logoColor=white)](#baixe-o-aura)
[![Navidrome / Subsonic](https://img.shields.io/badge/servidor-Navidrome%20%2F%20Subsonic-EB534D?style=flat-square&labelColor=121212)](#baixe-o-aura)
[![Listado em navidrome.org](https://img.shields.io/badge/listado%20em-navidrome.org-EB534D?style=flat-square&labelColor=121212)](https://www.navidrome.org/apps/)
[![Sem rastreamento](https://img.shields.io/badge/rastreamento-nenhum-EB534D?style=flat-square&labelColor=121212)](#privacidade)
[![Versão mais recente](https://img.shields.io/github/v/release/adrbn/aura?include_prereleases&filter=v*&style=flat-square&labelColor=121212&color=EB534D&label=vers%C3%A3o)](https://github.com/adrbn/aura/releases/latest)
[![Licença GPL-3.0](https://img.shields.io/badge/licen%C3%A7a-GPL--3.0-EB534D?style=flat-square&labelColor=121212)](LICENSE)

<sub><a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github">Na App Store</a> como <b>Aura: Navidrome Music Player</b> · Gratuito e de código aberto · Use seu próprio servidor</sub>

[English](README.md) · [Français](README.fr.md) · [Español](README.es.md) · [Deutsch](README.de.md) · [Italiano](README.it.md) · Português (Brasil) · [日本語](README.ja.md) · [简体中文](README.zh-Hans.md) · [한국어](README.ko.md) · [Русский](README.ru.md)

</div>

---

O Aura toca a música do seu próprio servidor. Conecte-o ao Navidrome, ou a qualquer servidor que fale a API do Subsonic,
e sua biblioteca fica no seu iPhone, no seu iPad, no seu Apple Watch, no CarPlay, no seu Mac e na sua Apple TV: em streaming na qualidade
original, com letras no tempo certo, mixes feitos com o que você realmente toca, um Radar dos lançamentos dos seus
artistas, e tudo o que você baixa continua lá mesmo sem sinal.

> **O Aura é um cliente, não um serviço de música.** Conecte-o a um servidor Navidrome ou compatível com Subsonic que
> seja seu ou ao qual você tenha acesso. Ele toca sua biblioteca; não hospeda, não fornece e não procura música para você.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/aura-hero-light.svg">
    <img src="docs/assets/aura-hero.svg" alt="Aura em uma Apple TV, um Mac, um iPad, um Apple Watch, um iPhone Duo aberto e um iPhone, em capturas do app: Início, playlists, Tocando agora, letras sincronizadas e um álbum" width="720">
  </picture>
</p>

## O que ele faz

<img src="docs/assets/bands-pt-BR.svg" alt="Os álbuns abrem na capa. De ponta a ponta, e a página inteira ganha as cores dela. Sem perdas, do seu servidor. Seus arquivos FLAC e ALAC originais, do Navidrome ou de qualquer servidor Subsonic. Playlists também, com a sua foto. Ordene, filtre, ou importe uma pasta e ouça sem servidor. Um mix novo todo dia. Descobertas do dia escolhe trinta músicas para você. O Radar segue seus artistas. Os lançamentos de quem você ouve, em um só lugar. Letras no tempo da música. Palavra por palavra ou linha por linha, com a tradução embaixo de cada linha." width="100%">

<table>
  <tr>
    <td valign="top" width="50%"><b>Sem perdas, com um equalizador de verdade</b><br>FLAC e ALAC continuam sem perdas, ou 128, 192 ou 320 kbps numa conexão lenta. Dez bandas de 32 Hz a 16 kHz, perfis AutoEq para seus fones, uma única curva para arrastar, 15 presets, ReplayGain.</td>
    <td valign="top" width="50%"><b>Letras no tempo certo</b><br>Palavra por palavra quando seu servidor tem o tempo de cada palavra, linha por linha caso contrário. Primeiro do seu servidor, depois do <a href="https://lrclib.net">LRCLIB</a>. Toque numa linha para pular até ela.</td>
  </tr>
  <tr>
    <td valign="top" width="50%"><b>Made For You</b><br>Mixes por hora do dia, humor e gênero, cada um com sua capa, e o Nonstop, um mix sem fim de músicas que você curtiu, próximas de você e ainda não ouvidas. O Mix instantâneo começa uma rádio a partir de qualquer música ou artista. O Wrapped conta o seu ano em dezoito slides, a partir do ListenBrainz, do Last.fm ou deste iPhone, com um cartão para compartilhar e um link para comparar com um amigo.</td>
    <td valign="top" width="50%"><b>Radar</b><br>Os lançamentos do mês dos artistas que você mais ouve. O que seu servidor tem toca inteiro; o resto toca como prévias de 30 segundos.</td>
  </tr>
  <tr>
    <td valign="top" width="50%"><b>Tudo offline</b><br>Baixe uma música, um álbum, uma playlist ou a biblioteca inteira, cada um na sua qualidade. Sem sinal, a biblioteca, a busca e a reprodução continuam funcionando.</td>
    <td valign="top" width="50%"><b>Apple Watch e CarPlay</b><br>Tocando agora, letras, A seguir e a biblioteca no pulso, com a Digital Crown no volume. CarPlay na versão da App Store.</td>
  </tr>
</table>

## Novidades da 2.0

<img src="docs/assets/two-point-zero.svg" alt="2.0, cada dígito preenchido com uma capa, acima de três iPhones: After Hours de The Weeknd, Hurry up, We&#x27;re Dreaming de M83 e uma playlist" width="100%">
<br><br>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/new-pt-BR-light.svg">
  <img src="docs/assets/new-pt-BR.svg" alt="Páginas na cor da capa. Álbuns, artistas, playlists e mixes abrem na sua imagem, de ponta a ponta. Sem servidor para começar. Importe músicas ou pastas inteiras do app Arquivos. Paisagem. A capa, a música e controles grandes, para a mesa ou o suporte do carro. Letras ajustadas de ouvido. Mova uma linha, a estrofe ou tudo o que vem depois. Um player novo no Apple Watch. A letra e o que toca a seguir ficam a um gesto. Capas animadas na Tela Bloqueada. Com o iOS 26. 29 idiomas. Árabe, hebraico, indonésio e vietnamita são novos." width="100%">
</picture>

[Todas as novidades do Aura 2.0](https://github.com/adrbn/aura/releases/tag/v2.0.0-build.675)

## Todos os recursos

**Ouvir**

- **Uma fila em que você vê o que vem**, no lugar da capa: tocar a seguir, adicionar ao final, arrastar para reordenar. Quando um álbum ou uma playlist termina, a reprodução automática continua com músicas parecidas.
- **Reprodução sem pausas** ou um crossfade de 1 a 12 segundos, aleatório, repetir uma ou todas, e um timer de repouso que para depois de um tempo definido ou no fim da música.
- **Qualquer formato do seu servidor**: WMA, APE, WavPack, DSD e outros são convertidos em MP3 pelo seu servidor. Uma qualidade separada para dados celulares, e um cache de streaming do tamanho que você definir.
- **Made For You, do seu jeito**: cada mix ligado ou desligado, os gêneros usados pelos mixes por gênero, e 25, 50 ou 100 músicas por mix.
- **Velocidade** de 0,75× a 2×, e **tom** um semitom por vez, como num toca-discos. **SharePlay** pelo FaceTime, todos ouvindo do mesmo servidor.

**Letras**

- **Prontas a tempo**: a letra da próxima música é buscada antes de ela começar. Para um dueto, um remix ou outra versão, o Aura verifica se ela corresponde à versão que está tocando.
- **Para você corrigir**: ajuste o tempo se seus fones Bluetooth atrasam, sincronize você mesmo a letra de uma música com um toque por linha, ou deixe o Aura sincronizá-la de ouvido: ele escuta a música no iPhone e posiciona cada linha e cada palavra, mesmo em letras que não tinham tempos. Se sair do tempo, mova uma linha, a estrofe ou tudo o que vem depois.
- **Tradução**, opcional, abaixo de cada linha, pelo Gemini do Google com uma chave de API gratuita sua. Só a música em que você toca em traduzir é enviada: as linhas, o título e o artista.

**Sua biblioteca**

- **Uma só busca** em músicas, álbuns, artistas e playlists que perdoa erros de digitação, feita no iPhone sobre toda a sua biblioteca, com `artist:`, `album:`, `genre:` e `year:` a um toque. Cole o link de uma música de outro serviço para encontrá-la aqui, e filtre as listas de músicas pelo idioma da música. Uma linha da letra também encontra a sua música.
- **Playlists do seu jeito**: em grade ou em lista, filtros, capas com suas fotos, pastas com nomes como `Pasta/Nome`, uma seção Sugestões e Adicionar músicas, Desfazer e Remover duplicatas, que mantém a primeira cópia de cada música. Salve qualquer rádio como playlist; as mudanças vão para o seu servidor.
- **Avaliações, scrobbling e edições de playlists** vão para o seu servidor, e esperam no iPhone enquanto você está offline, as favoritas também. Mantenha uma playlist baixada: as músicas novas dela são baixadas sozinhas.
- **Pastas e playlists inteligentes**: navegue e toque sua música como ela está guardada no servidor, e escreva playlists como regras (gênero, artista, anos, avaliação, reproduções, favoritas, adicionadas recentemente) que o Aura preenche. **Estatísticas de audição** de qualquer mês ou ano.
- **Vários servidores**, cada um com um endereço opcional para a rede de casa e cabeçalhos personalizados, e várias pastas de música ao mesmo tempo. Login com senha ou com uma chave de API do OpenSubsonic. Servidores com certificado próprio também funcionam.
- **Páginas na cor da capa**, logos de artistas sobre as fotos de artistas, capas animadas, álbuns com vários discos, tags de ordenação, e ordenações que ficam. Álbuns, artistas, playlists e mixes abrem sobre a capa, de borda a borda.
- **Seus próprios arquivos**: importe músicas ou pastas inteiras do app Arquivos, mesmo sem servidor.

**Em volta do iPhone**

- **iPad**: pensado para a tela maior, com a letra ou a fila ao lado da capa na horizontal, e o widget também.
- **Tela Bloqueada, Central de Controle, Dynamic Island, AirPlay e Google Cast**, com saltos de 15 segundos na Tela Bloqueada se você preferir, e widgets Tocando agora e de playlist para a Tela de Início.
- **Siri e Atalhos**: toque um artista, álbum, música, playlist ou gênero pelo nome, adicione à fila, curta, pule. **Links `aura://`** para Atalhos.
- **iPhone, Mac e Apple TV tocam uns nos outros** na mesma Wi-Fi: envie a música de um para o outro, controle-a a partir de qualquer um (controles, fila, volume) e veja o que o outro está tocando num segundo miniplayer. Seus AirPods ficam com o aparelho que está tocando.
- **Links de compartilhamento** que abrem uma música em outros serviços.
- **Paisagem**: a capa, a música e controles grandes. Deslize para trocar de música, toque na hora para ampliá-la ou leia a letra.
- **Do seu jeito**: claro ou escuro, qualquer cor de destaque, abas e seções do Início na sua ordem e layouts para o iPhone Duo.
- **29 idiomas**: inglês, francês, italiano, espanhol, catalão, alemão, holandês, português (Portugal e Brasil), sueco, norueguês, dinamarquês, finlandês, polonês, tcheco, romeno, ucraniano, russo, grego, turco, tailandês, japonês, coreano, árabe, hebraico, indonésio, vietnamita e chinês (simplificado e tradicional).

## Em cada aparelho

**iPhone**

<p align="center">
  <img src="docs/assets/shots-ios.webp" width="100%" alt="O app do iPhone: Tocando agora, Início com mixes, uma rádio, letras sincronizadas, uma página de artista, a Biblioteca, os downloads com CarPlay e Apple Watch, e a privacidade" />
</p>

**Apple Watch**

<p align="center">
  <img src="docs/assets/shots-watch.webp" width="64%" alt="O app do Apple Watch: Tocando agora, letras, A seguir e a Biblioteca" />
</p>

**CarPlay** (versão da App Store): Início com os mixes e o Radar, álbuns em grades de capas, suas playlists, todos os
artistas de A a Z, as estações de rádio online do seu servidor, uma aba Baixadas e suas playlists offline que tocam
sem conexão, e um botão Rádio que continua a música com sons parecidos.

**Mac** (macOS 26): feito com o mesmo código do app do iPhone. A biblioteca inteira numa janela com barra
lateral; A seguir como painel lateral que você reordena arrastando, com clique direito para Tocar a seguir, Iniciar
rádio, avaliar e baixar; letras em tela cheia; Radar, Wrapped, downloads, o equalizador e um player na barra de menus.

<p align="center">
  <img src="docs/assets/mac-1-home.webp" width="49%" alt="Aura para Mac: Início com álbuns recentes e os mixes Made For You, a barra lateral e a barra do player" />
  <img src="docs/assets/mac-2-album.webp" width="49%" alt="Aura para Mac: a página de um álbum na cor da capa, com suas músicas e a barra do player" />
</p>

**Apple TV** (tvOS 26, na App Store): Início com os mixes, a Biblioteca com ordenações e filtros, a Busca, as páginas de álbum e de artista, e o Tocando agora em tela cheia sobre a capa desfocada, com a letra acompanhando a música. Depois de cinco segundos sem tocar no controle, os botões somem e a tela fica só com a capa, a música e a letra, que podem ser ampliadas pela TV, pelo iPhone ou pelo Mac.

<p align="center">
  <img src="docs/assets/tv-1-lyrics.webp" width="49%" alt="Aura na Apple TV: Tocando agora com a letra sincronizada, sem controles" />
  <img src="docs/assets/tv-2-ambient.webp" width="49%" alt="Aura na Apple TV: sem letra, capa e música centralizadas" /><br>
  <img src="docs/assets/tv-3-home.webp" width="49%" alt="Aura na Apple TV: Início com os mixes" />
  <img src="docs/assets/tv-4-library.webp" width="49%" alt="Aura na Apple TV: a Biblioteca" />
</p>

**iPhone Duo**: aberto, o Tocando agora mantém o player à esquerda com a letra ou a fila ao lado.

<p align="center">
  <img src="docs/assets/shots-duo.webp" width="100%" alt="Aura aberto no iPhone Duo: Tocando agora com a fila e seu cabeçalho A seguir ao lado do player, e a página de um álbum com a capa à esquerda e o título e os botões ao lado" />
</p>

## Baixe o Aura

Tudo gratuito, sem conta e sem compras dentro do app.

| | App Store | IPA (sideload) | Mac (prévia) |
|---|---|---|---|
| Funciona em | iPhone, iPad, Apple Watch, CarPlay, Apple TV | iPhone, iPad, Apple Watch | Mac |
| Requer | iOS 18, iPadOS 18, watchOS 11, tvOS 26 | iOS 18, iPadOS 18, watchOS 11, uma ferramenta de sideload | macOS 26, Apple silicon ou Intel |
| CarPlay | Sim | Não: assinar de novo remove a permissão de CarPlay da Apple | – |
| Get It (Soulseek pelo seu próprio [slskd](https://github.com/slskd/slskd)) | Não | Opcional, Ajustes → Developer Options | Opcional, Ajustes → Developer |
| Verificação de tempo das letras pela NetEase | Não | Sim | Sim |
| Download | [App Store](https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github) | [IPA mais recente](https://github.com/adrbn/aura/releases/latest) | [DMG para Mac](https://github.com/adrbn/aura/releases/download/v2.0.0-build.675/Aura-mac-2.0.0-build.675.dmg) |

No iOS 15 a 17? [rcky844](https://github.com/rcky844) mantém uma versão não oficial para aparelhos antigos: [ancient-ios-support](https://github.com/rcky844/aura/tree/ancient-ios-support).

Para ouvir sua biblioteca por streaming, você precisa de um servidor [Navidrome](https://www.navidrome.org), ou de qualquer servidor que fale a API
do Subsonic 1.16.1 (as extensões OpenSubsonic são usadas quando oferecidas). Ainda não tem servidor? Experimente a demo
pública do Navidrome: `https://demo.navidrome.org`, usuário `demo`, senha `demo`.

<details>
<summary><b>Instalar o IPA</b></summary>

1. Instale uma ferramenta de sideload no seu iPhone: [AltStore](https://altstore.io), [SideStore](https://sidestore.io) ou Feather.
2. Baixe `Aura-v<version>-build.<number>.ipa` da [versão mais recente](https://github.com/adrbn/aura/releases/latest). Cada versão informa seu checksum SHA-256.
3. Abra o IPA na sua ferramenta de sideload e instale-o.
4. Na primeira abertura o iOS bloqueia o app: vá em **Ajustes → Geral → VPN e Gerenciamento de Dispositivos** e confie no perfil do desenvolvedor.
5. Abra o Aura e digite o endereço do seu servidor, seu usuário e sua senha.

Instalar um IPA novo por cima de um sideload anterior mantém seus servidores, senhas, downloads e fixados. Com um Apple
ID gratuito, a assinatura expira depois de 7 dias e a ferramenta de sideload precisa renová-la; é um limite do iOS, não
do Aura.

</details>

<details>
<summary><b>Instalar o app para Mac</b></summary>

1. Baixe [`Aura-mac-2.0.0-build.675.dmg`](https://github.com/adrbn/aura/releases/download/v2.0.0-build.675/Aura-mac-2.0.0-build.675.dmg) da [versão para Mac](https://github.com/adrbn/aura/releases/tag/v2.0.0-build.675), que informa seu checksum SHA-256, e abra-o.
2. Arraste o **Aura** para **Aplicativos**.
3. Abra o Aura. O app é assinado com um Developer ID e notarizado pela Apple, então abre como qualquer outro app.
4. Digite o endereço do seu servidor, seu usuário e sua senha.

O app para Mac é uma prévia: o app do iPhone é o que é testado todos os dias.

</details>

<details>
<summary><b>O que fazem o Get It e a verificação da NetEase</b></summary>

O **Get It** busca o que falta na sua biblioteca: um lançamento do Radar, um resultado do Deezer em Buscar, as músicas
que faltam de um álbum que você tem só em parte (uma a uma, ou com Obter tudo), ou o coração numa prévia no Tocando
agora. O Aura encontra o lançamento no Soulseek pelo seu slskd, baixa e espera seu servidor adicioná-lo, mostrando cada
etapa na tela. Nada passa pelo servidor de outra pessoa. Baixe apenas músicas sobre as quais você tem direitos.

A **verificação da NetEase** pede ao catálogo da NetEase, por título, artista e duração, letras sincronizadas com a
gravação exata, porque as fontes de letras costumam guardar um remix com os tempos do original.

As versões de sideload também podem seguir uma watchlist do SoulSync a partir do Radar, e gravar no seu servidor as
letras que você sincroniza à mão como arquivos `.lrc` pelo File Browser.

</details>

## Compilar a partir do código

<details>
<summary><b>Clonar, assinar, escolher um scheme</b></summary>

```bash
git clone https://github.com/adrbn/aura
cd aura
open Aura/Aura.xcodeproj
```

- Xcode 26 ou mais recente (os arquivos para a App Store são feitos com o Xcode 27).
- Escolha seu próprio time em Signing & Capabilities, e defina a configuração de build `AURA_BUNDLE_BASE`, no nível do projeto, com um bundle identifier seu. Os targets do widget, do app do Watch e do Mac derivam o deles dele.
- Schemes e configurações:
  - **Aura**, com `Debug` e `Release`: a versão de sideload, com Get It e a verificação da NetEase.
  - **Aura-AppStore**, com `Release-AppStore`: compilada com a flag `APPSTORE_BUILD`, que deixa de fora os recursos exclusivos do sideload.
  - **Aura-mac**: o app para Mac.
  - **Aura-tv**: o app para Apple TV.
- O CarPlay precisa da permissão `carplay-audio` da Apple no seu próprio time.
- `scripts/watch-screenshots.sh` desenha as telas do app do Watch num Mac, sem relógio nem simulador.

As fontes (Vavin e Archivo, ambas sob SIL OFL 1.1) estão no repositório, então um clone novo compila sem precisar
adicionar nada.

As imagens desta página são feitas por [`docs/assets/make_svgs.py`](docs/assets/make_svgs.py) (Python, só a biblioteca
padrão): `python3 docs/assets/make_svgs.py && python3 docs/assets/make_pages.py` gera de novo todos os SVGs a partir das capturas reais guardadas em tamanho
pequeno em `docs/assets/readme-src/`.

</details>

## Privacidade

O Aura não tem conta nem análises, e não envia nada ao desenvolvedor. As senhas dos servidores ficam guardadas nas Chaves
(Keychain). O app fala com o seu servidor e com os serviços públicos listados na
[política de privacidade](https://aura.adrbn.dev/privacy.html), que diz exatamente o que cada um recebe.

## Como a IA foi usada

O Aura é um projeto de uma pessoa só, feito com o Claude Code, o assistente de programação da Anthropic, que escreveu a
maior parte do código a partir das minhas descrições. Eu decidi o que o Aura faz e como ele é, li as mudanças e testei as
versões no meu próprio iPhone, com a minha própria biblioteca. Cada mudança está no histórico de commits, com uma
mensagem que diz o que ela faz e por quê.

## Contribuir e apoiar

Bugs e pedidos de recursos: [issues](https://github.com/adrbn/aura/issues); quem lê é uma pessoa. Pull requests são
bem-vindos, e o [registro de mudanças](CHANGELOG.md) (em inglês) diz o que mudou e por quê. O Aura é gratuito, e vai
continuar assim. Se ele merecer um lugar na sua Tela de Início:

<a href="https://ko-fi.com/adrbn"><img src="docs/assets/btn-tip.svg" height="64" alt="Me pague um café no Ko-fi"></a>

Uma estrela no repositório também ajuda outras pessoas a encontrá-lo.

### Obrigado

Às pessoas cujos relatos e ideias deram forma ao Aura:

- [willvebert](https://github.com/willvebert): os botões e a navegação de volta no CarPlay, a busca pela Siri, os gêneros excluídos dos mixes
- [dominak3](https://github.com/dominak3): a troca automática de servidor, os botões personalizáveis do player, os downloads das Favoritas, o miniplayer que acompanha o gesto, o tcheco e muitos relatos de bugs
- [eibhei](https://github.com/eibhei): favoritar a música tocando pelo widget e pela tela bloqueada
- [vieirabiel](https://github.com/vieirabiel): o streaming em AAC
- [LuckyRUS38](https://github.com/LuckyRUS38): retomar a fila em outro aparelho
- [robskaar](https://github.com/robskaar): Google Cast
- [ofopass](https://github.com/ofopass): o player compacto
- [riemannsum41](https://github.com/riemannsum41): Mais ouvidas por álbum
- [myedibleenso](https://github.com/myedibleenso): o login com chave de API
- [julihuber0](https://github.com/julihuber0): os Favoritos e os álbuns com vários discos no CarPlay, e a correção das músicas transcodificadas que recomeçavam
- [rcky844](https://github.com/rcky844): o suporte ao iOS 18 e watchOS 11, a barra do player em telas pequenas e as ações da biblioteca no modo de edição
- [AYDJI](https://github.com/AYDJI): as Descobertas do dia, e o widget de playlist
- [joetul](https://github.com/joetul): as rádios de internet na Biblioteca e no CarPlay
- [santiagocento](https://github.com/santiagocento): as pastas de música
- [robertoroig](https://github.com/robertoroig): as correções do Apple Watch para relógios menores, e um Tocando agora cuja música abre o álbum e o artista dela
- [nClarke0101](https://github.com/nClarke0101): os cabeçalhos HTTP personalizados, os downloads no Apple Watch
- [DMcWetty](https://github.com/DMcWetty): várias pastas de música ao mesmo tempo
- [Dedeham](https://github.com/Dedeham): filtros de músicas que continuam quando você volta
- [kingchamakh91-ctrl](https://github.com/kingchamakh91-ctrl): importar músicas do app Arquivos
- [radenman87](https://github.com/radenman87): deslizar entre músicas em paisagem
- [starman-jp](https://github.com/starman-jp): o botão de reprodução automática
- [fddsmash](https://github.com/fddsmash): servidores com certificado próprio
- [bluesimusi](https://github.com/bluesimusi): todos os álbuns no Mac além dos 500 primeiros, e relatos sobre a Apple TV
- [geraud03](https://github.com/geraud03): sem protetor de tela na Apple TV enquanto a música toca
- [ksharizard](https://github.com/ksharizard): as reproduções offline e as playlists baixadas no Apple Watch
- [sx273](https://github.com/sx273): as capas animadas na Tela Bloqueada, e as páginas de artista
- [typowastaken](https://github.com/typowastaken): letras que acendem com mais suavidade
- [knitz10](https://github.com/knitz10): três downloads por vez, letras que acompanham o seu servidor, e muitos relatos
- [loverlf](https://github.com/loverlf): menos trabalho para servidores que convertem músicas
- [xndr78](https://github.com/xndr78): ocultar o coração nas listas de músicas
- [maximevaillancourt](https://github.com/maximevaillancourt): duas correções para o controle da Apple TV
- [giacolees](https://github.com/giacolees): os links de artistas e álbuns e a barra lateral no Mac
- [Anotuas](https://github.com/Anotuas): o índice A–Z de artistas, álbuns e pastas, e a Tela Bloqueada que acompanha o som

E a todas as pessoas cujos cafés no [Ko-fi](https://ko-fi.com/adrbn) mantêm o Aura vivo.

## Licença

[GPL-3.0](LICENSE) © 2026 adrbn. Você pode compartilhar e modificar o Aura sob a mesma licença; uma versão modificada que
você distribuir precisa continuar aberta sob GPL-3.0.

<details>
<summary><b>Créditos</b></summary>

- [LRCLIB](https://lrclib.net) para as letras, [MusicBrainz](https://musicbrainz.org) para os créditos das músicas, o catálogo público do [Deezer](https://www.deezer.com) para capas, fotos de artistas, o Radar, as prévias e os links de compartilhamento, e a API iTunes Search também para os links de compartilhamento.
- Opcionais, com sua própria chave: [Google Gemini](https://ai.google.dev) para a tradução das letras e [Last.fm](https://www.last.fm) para as estatísticas de audição.
- Fontes: [Archivo](https://github.com/Omnibus-Type/Archivo) e Vavin, ambas sob a SIL Open Font License 1.1.
- As imagens do iPhone, do Watch e do Duo são capturas reais do app tocando a biblioteca do desenvolvedor; as capturas do Mac usam o servidor de demonstração público do Navidrome.

</details>

<sub>O Aura não tem afiliação com Navidrome, Subsonic ou Apple. Todas as marcas pertencem aos seus respectivos donos.</sub>
