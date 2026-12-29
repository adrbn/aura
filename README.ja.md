<p align="center"><img src="docs/assets/readme/2-0.svg" width="100%" align="top" alt="Aura 2.0"></p>

<div align="center">

<img src="docs/assets/icon.png" width="72" height="72" alt="Aura のアプリアイコン">

# Aura

**あなたの音楽サーバを、iPhone、iPad、Apple Watch、Mac、Apple TV で。** Navidrome と Subsonic のためのネイティブプレーヤーです。
ロスレスのストリーミング、一語ずつ光る歌詞、実際に聴いている曲から作るミックス、そしてライブラリ全体をオフラインで。

<a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github"><img src="docs/assets/badge-appstore-en.svg" alt="App Store からダウンロード" height="48"></a>&nbsp;&nbsp;
<a href="https://ko-fi.com/adrbn"><img src="docs/assets/kofi-support.png" alt="Ko-fi で支援する" height="48"></a>
<br><br>
<a href="https://github.com/adrbn/aura/releases/latest"><img src="docs/assets/btn-download.svg" alt="IPA をダウンロード" height="40"></a>&nbsp;
<a href="https://github.com/adrbn/aura/releases/tag/v2.0.0-build.679"><img src="docs/assets/btn-mac.svg" alt="Mac 版をダウンロード" height="40"></a>
<br>
<a href="#できること"><img src="docs/assets/btn-features.svg" alt="機能" height="40"></a>&nbsp;
<a href="#ソースからビルド"><img src="docs/assets/btn-source.svg" alt="ソースからビルド" height="40"></a>

<sub><a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github">App Store で配信中</a>、名前は <b>Aura: Navidrome Music Player</b> · 無料でオープンソース · サーバがあっても、なくても</sub>
<br>
<sub>iOS 18 · iPadOS 18 · watchOS 11 · tvOS 26 · macOS 15 · <a href="https://www.navidrome.org/apps/">navidrome.org</a> · <a href="CHANGELOG.md">Changelog</a> · <a href="LICENSE">GPL-3.0</a></sub>

[English](README.md) · [Français](README.fr.md) · [Español](README.es.md) · [Deutsch](README.de.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · 日本語 · [简体中文](README.zh-Hans.md) · [한국어](README.ko.md) · [Русский](README.ru.md)

</div>

<p><img src="docs/assets/readme/columns.svg" width="100%" align="top" alt="Aura の 4 つのページ。プレイリスト、アルバム、レーダーが、それぞれのアートワークの色に染まっている"></p>

<p>
<a name="できること"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/intro-phone.svg"><img src="docs/assets/readme/ja/intro.svg" width="100%" align="top" alt="Aura はあなたが持っている音楽を再生します。 iPhone や iPad の「ファイル」から曲を読み込めば、サーバがなくても聴けます。Navidrome、または Subsonic API に対応したサーバを指定すれば、ライブラリが iPhone、iPad、Apple Watch、CarPlay、Mac、Apple TV で使えます。元の音質のままストリーミングし、歌詞は曲に合わせて表示され、 実際に再生した曲からミックスを作り、Radar でお気に入りのアーティストの新作を知らせ、ダウンロードしたものは電波がなくても残ります。 Aura はプレーヤーであり、音楽サービスではありません。 ご自身のファイル、またはご自身が所有する、もしくはアクセス権のある Navidrome や Subsonic 互換サーバのライブラリを再生します。音楽をホストしたり、提供したり、探したりはしません。"></picture>
<a name="すべての機能"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/section-1-phone.svg"><img src="docs/assets/readme/ja/section-1.svg" width="100%" align="top" alt="アルバムはジャケットで開く。 画面の端から端まで。ページ全体がその色に染まります。 アートワークの色に染まるページ。 アーティストの写真の上に重なるアーティストロゴ、アニメーションするカバー、複数ディスクのアルバム、ソート用タグ、そのまま保たれる並び順。アルバム、アーティスト、プレイリスト、ミックスは、画面いっぱいのジャケットから始まります。 ひとつの検索。 曲、アルバム、アーティスト、プレイリストを横断し、入力ミスも許容します。検索は iPhone 上でライブラリ全体に対して行い、artist:、album:、genre:、year: をワンタップで使えます。他のサービスの曲のリンクを貼り付けるとここで見つけられ、曲のリストを音楽の言語で絞り込めます。歌詞の一行からでも曲を見つけられます。 フォルダとスマートプレイリスト。 サーバに保存されているとおりに音楽を見て再生でき、ルール（ジャンル、アーティスト、年、評価、再生回数、お気に入り、最近追加）でプレイリストを書けば Aura が埋めます。再生統計は月でも年でも見られます。"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/section-2-phone.svg"><img src="docs/assets/readme/ja/section-2.svg" width="100%" align="top" alt="サーバーからロスレスで。 元の FLAC や ALAC のまま、Navidrome や Subsonic 対応サーバーから再生。 ロスレス、本格的なイコライザ付き。 FLAC と ALAC はロスレスのまま、回線が遅いときは 128、192、320 kbps。32 Hz から 16 kHz までの 10 バンド、ヘッドホンに合わせる AutoEq プロファイル、ドラッグで動かす 1 本のカーブ、15 のプリセット、ReplayGain。 先が見える再生待ち。 アートワークの代わりに表示：次に再生、最後に追加、ドラッグで並べ替え。アルバムやプレイリストが終わると、自動再生が似た曲を続けます。 ギャップレス再生。 または 1 秒から 12 秒のクロスフェード、シャッフル、1 曲リピートと全曲リピート、指定時間後または曲の終わりで止まるスリープタイマー。 サーバにあるあらゆる形式。 WMA、APE、WavPack、DSD などはサーバが MP3 に変換します。モバイル通信用の別の音質設定と、指定したサイズまでのストリームキャッシュ。 速度とピッチ。 速度は 0.75× から 2× まで、ピッチはターンテーブルのように半音ずつ。FaceTime での SharePlay では、全員が同じサーバからストリーミングします。 複数のサーバ。 それぞれ自宅ネットワーク用のアドレスとカスタムヘッダを任意で設定でき、複数のミュージックフォルダを同時に使えます。パスワードまたは OpenSubsonic の API キーでサインインできます。独自の証明書を使うサーバにも対応。"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/no-server-phone.svg"><img src="docs/assets/readme/ja/no-server.svg" width="100%" align="top" alt="サーバーがない？大丈夫。 「ファイル」から曲やフォルダを丸ごと読み込んで、すぐに聴けます。NavidromeやSubsonicのサーバーは、好きなときに追加できます。"></picture>
<img src="docs/assets/readme/wing.svg" width="100%" align="top" alt="where did the sun go, goldian">
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/section-3-phone.svg"><img src="docs/assets/readme/ja/section-3.svg" width="100%" align="top" alt="プレイリストも、自分の写真で。 並べ替えも絞り込みも。フォルダを読み込めば、サーバーなしでも聴けます。 プレイリストを自分流に。 グリッドまたはリスト、フィルタ、写真から作るカバー、フォルダ/名前 という名前のフォルダ、おすすめセクションと曲を追加、取り消す、そして各曲の最初のコピーを残す重複を削除。どのラジオもプレイリストとして保存でき、変更はサーバに送られます。 評価、Scrobble、プレイリストの編集。 サーバに送られ、オフラインの間は iPhone 上で待機します。お気に入りも同様です。ダウンロードしたままにしたプレイリストは、新しい曲が自動でダウンロードされます。 自分のファイル。 「ファイル」から曲やフォルダごと取り込めます。サーバがなくても使えます。 すべてをオフラインで。 曲、アルバム、プレイリスト、ライブラリ全体を、それぞれ好きな音質でダウンロード。電波がなくても、ライブラリ、検索、再生はそのまま使えます。"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/section-4-phone.svg"><img src="docs/assets/readme/ja/section-4.svg" width="100%" align="top" alt="毎日、新しいミックス。 「今日のディスカバリー」が 30 曲を選びます。 Made For You。 時間帯、気分、ジャンルごとのミックスに、それぞれ専用のカバー。好きな曲、近くの曲、まだ聴いていない曲を延々と流すミックス Nonstop もあります。クイックミックスはどの曲やアーティストからでもラジオを始めます。Wrapped はあなたの 1 年を 18 枚のスライドで振り返ります。ListenBrainz、Last.fm、またはこの iPhone のデータから作り、共有できるカードと、友だちと比べるリンクも付きます。 Made For You を自分好みに。 ミックスごとのオン・オフ、ジャンルミックスで使うジャンル、ミックスあたり 25、50、100 曲。"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/section-5-phone.svg"><img src="docs/assets/readme/ja/section-5.svg" width="100%" align="top" alt="アーティストを追うレーダー。 よく聴くアーティストの新譜が、ひとつの場所に。 Radar。 よく聴くアーティストの今月の新作。サーバにあるものはフルで、それ以外は 30 秒のプレビューで再生します。"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/section-6-phone.svg"><img src="docs/assets/readme/ja/section-6.svg" width="100%" align="top" alt="曲に合わせて進む歌詞。 単語ごと、または行ごとに。各行の下に翻訳も表示できます。 曲に合わせた歌詞。 サーバに単語ごとのタイミングがあれば一語ずつ、なければ一行ずつ。まずサーバから、次に LRCLIB から取得します。行をタップするとそこへ移動します。 時間どおりに準備。 次の曲の歌詞は始まる前に取得されます。デュエット、リミックス、別バージョンの場合は、再生中のバージョンと一致するかを Aura が確認します。 自分で直せる。 Bluetooth ヘッドホンが遅れるならタイミングをずらし、1 行に 1 回のタップで曲の歌詞を自分でタイミング付けし、または Aura に耳で合わせてもらえます。iPhone 上で曲を聴き、タイミングのなかった歌詞でも各行と各単語を配置します。ずれてきたら、1 行だけ、その節、またはそれ以降すべてを動かせます。 翻訳。 オプションで、各行の下に、ご自身の無料 API キーで Google の Gemini が表示します。送信されるのは翻訳をタップした曲だけで、その歌詞、タイトル、アーティストです。"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/section-7-phone.svg"><img src="docs/assets/readme/ja/section-7.svg" width="100%" align="top" alt="iPhone のまわり。 Siri、ロック画面、横向き、そしてほかのデバイスとも。 Siri とショートカット。 アーティスト、アルバム、曲、プレイリスト、ジャンルを名前で再生、再生待ちに追加、お気に入り、スキップ。ショートカット用の aura:// リンク。 ロック画面、コントロールセンター、Dynamic Island、AirPlay、Google Cast。 好みに応じてロック画面での 15 秒スキップ、そしてホーム画面用の再生中ウィジェットとプレイリストウィジェット。 iPhone、Mac、Apple TV で互いに再生。 同じ Wi-Fi 上で使えます。音楽をあるデバイスから別のデバイスに送り、どれからでも操作でき（再生操作、再生待ち、音量）、もう一方で再生中の内容を 2 つ目のミニプレーヤーで確認できます。AirPods は再生中のデバイスにつながったままです。 iPad。 大きな画面向けのレイアウトで、横向きでは歌詞か再生待ちをアートワークの横に表示し、ウィジェットにも対応します。 横向き。 ジャケット、曲名、大きな操作ボタン。スワイプで曲を切り替え、時刻をタップすると大きくなり、歌詞も読めます。 好きなように配置。 ライトまたはダーク、好きなアクセントカラー、タブとホームのセクションを好きな順に、iPhone Duo 用のレイアウト。 共有リンク。 他のサービスの曲を開けます。 29 の言語。 英語、フランス語、イタリア語、スペイン語、カタルーニャ語、ドイツ語、オランダ語、ポルトガル語（ポルトガルとブラジル）、スウェーデン語、ノルウェー語、デンマーク語、フィンランド語、ポーランド語、チェコ語、ルーマニア語、ウクライナ語、ロシア語、ギリシャ語、トルコ語、タイ語、日本語、韓国語、アラビア語、ヘブライ語、インドネシア語、ベトナム語、中国語（簡体字と繁体字）。"></picture>
<a name="20-の新機能"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/new-phone.svg"><img src="docs/assets/readme/ja/new.svg" width="100%" align="top" alt="2.0 の新機能。 アートワークの色に染まるページ。 アルバム、アーティスト、プレイリスト、ミックスが、画像いっぱいに開きます。 サーバーなしで始められる。 「ファイル」から曲やフォルダごと読み込めます。 横向き表示。 ジャケットと曲名と大きなボタン。机の上でも車のホルダーでも。 耳で合わせる歌詞。 1 行だけ、その節、またはそれ以降をまとめてずらせます。 Apple Watch の新しいプレーヤー。 歌詞と次に再生する曲は、スワイプひとつで。 ロック画面で動くジャケット。 iOS 26 で利用できます。 29 の言語。 アラビア語、ヘブライ語、インドネシア語、ベトナム語が加わりました。"></picture>
<img src="docs/assets/readme/trio.svg" width="100%" align="top" alt="Discovery, Daft Punk. Palaces, Flume. sunset, goldian.">
<a name="すべてのデバイスで"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/watch-phone.svg"><img src="docs/assets/readme/ja/watch.svg" width="100%" align="top" alt="すべてのデバイスで。 Apple Watch。 再生中、歌詞、次はこちら、ライブラリを手首で。音量は Digital Crown で。 CarPlay, App Store 版。 ミックスと Radar のあるホーム、カバーのグリッドで並ぶアルバム、プレイリスト、A から Z までの すべてのアーティスト、サーバのインターネットラジオ局、ダウンロード済みタブと接続なしで再生できるオフラインのプレイリスト、 そして曲に続けて似た音楽を流すラジオボタン。"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/watch-phone.svg"><img src="docs/assets/readme/watch.svg" width="100%" align="top" alt="Apple Watch"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/mac-phone.svg"><img src="docs/assets/readme/ja/mac.svg" width="100%" align="top" alt="Mac。 macOS 15。 iPhone アプリと同じコードから作られています。サイドバー付きの 1 つのウインドウにライブラリ全体。 次はこちらはドラッグで並べ替えられるサイドパネルで、右クリックで次に再生、ラジオを開始、評価、ダウンロード。歌詞のフルスクリーン表示、 Radar、Wrapped、ダウンロード、イコライザ、メニューバーのプレーヤー。"></picture>
<img src="docs/assets/readme/mac.svg" width="100%" align="top" alt="Mac">
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/tv-phone.svg"><img src="docs/assets/readme/ja/tv.svg" width="100%" align="top" alt="Apple TV。 tvOS 26、App Store で。 ミックスのあるホーム、並べ替えとフィルタのあるライブラリ、検索、アルバムとアーティストのページ、そしてぼかしたジャケットの上に全画面で表示される再生中画面。歌詞は曲に合わせて進みます。リモコンに5秒触れないとコントロールが消え、ジャケット、曲名、歌詞だけが残り、歌詞は TV、iPhone、Mac から大きくできます。"></picture>
<img src="docs/assets/readme/tv.svg" width="100%" align="top" alt="Apple TV">
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/duo-phone.svg"><img src="docs/assets/readme/ja/duo.svg" width="100%" align="top" alt="iPhone Duo。 開くと、再生中はプレーヤーを左に置き、その横に歌詞か再生待ちを表示します。"></picture>
<img src="docs/assets/readme/duo.svg" width="100%" align="top" alt="iPhone Duo">
<a name="aura-を入手"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/get-phone.svg"><img src="docs/assets/readme/ja/get.svg" width="100%" align="top" alt="Aura を入手。 すべて無料で、アカウント不要、アプリ内課金もありません。"></picture>
<a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&amp;mt=8&amp;ct=github"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/get-app-store-phone.svg"><img src="docs/assets/readme/ja/get-app-store.svg" width="100%" align="top" alt="App Store. App Store。 対応デバイス。 iPhone、iPad、Apple Watch、CarPlay、Apple TV。 必要なもの。 iOS 18、iPadOS 18、watchOS 11、tvOS 26。 CarPlay。 あり。 Get It（ご自身の slskd 経由の Soulseek）。 なし。 NetEase による歌詞タイミングの確認。"></picture></a>
<a href="https://github.com/adrbn/aura/releases/latest"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/get-ipa-phone.svg"><img src="docs/assets/readme/ja/get-ipa.svg" width="100%" align="top" alt="最新の IPA. IPA（サイドロード）。 対応デバイス。 iPhone、iPad、Apple Watch。 必要なもの。 iOS 18、iPadOS 18、watchOS 11、サイドロードツール。 CarPlay。 なし：再署名すると Apple の CarPlay エンタイトルメントが外れます。 Get It（ご自身の slskd 経由の Soulseek）。 オプトイン、設定 → Developer Options。 NetEase による歌詞タイミングの確認。 あり。"></picture></a>
<a href="https://github.com/adrbn/aura/releases/download/v2.0.0-build.679/Aura-mac-2.0.0-build.679.dmg"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/get-mac-phone.svg"><img src="docs/assets/readme/ja/get-mac.svg" width="100%" align="top" alt="Mac 用 DMG. Mac（プレビュー）。 対応デバイス。 Mac。 必要なもの。 macOS 15、Apple シリコンまたは Intel。 Get It（ご自身の slskd 経由の Soulseek）。 オプトイン、設定 → Developer。 NetEase による歌詞タイミングの確認。 あり。"></picture></a>
</p>

iOS 15〜17 をお使いの場合は、[rcky844](https://github.com/rcky844) さんが古いデバイス向けの非公式ビルドを公開しています：[ancient-ios-support](https://github.com/rcky844/aura/tree/ancient-ios-support)。

ライブラリのストリーミングには [Navidrome](https://www.navidrome.org) サーバ、または Subsonic API 1.16.1 に対応したサーバが必要です
（OpenSubsonic 拡張があれば使います）。まだサーバがない場合は Navidrome の公開デモを試せます：
`https://demo.navidrome.org`、ユーザ `demo`、パスワード `demo`。

<details>
<summary><b>IPA をインストール</b></summary>

1. iPhone にサイドロードツールをインストールします：[AltStore](https://altstore.io)、[SideStore](https://sidestore.io)、または Feather。
2. [最新リリース](https://github.com/adrbn/aura/releases/latest)から `Aura-v<version>-build.<number>.ipa` をダウンロードします。各リリースには SHA-256 チェックサムが記載されています。
3. サイドロードツールで IPA を開き、インストールします。
4. 初回起動時に iOS がアプリをブロックします。**設定 → 一般 → VPN とデバイス管理**で開発元のプロファイルを信頼してください。
5. Aura を開き、サーバのアドレス、ユーザ名、パスワードを入力します。

以前にサイドロードした版の上に新しい IPA をインストールしても、サーバ、パスワード、ダウンロード、ピンはそのまま残ります。
無料の Apple Account では署名が 7 日で切れ、サイドロードツールで更新する必要があります。これは iOS の制限で、Aura の制限ではありません。

</details>

<details>
<summary><b>Mac アプリをインストール</b></summary>

1. [Mac 版リリース](https://github.com/adrbn/aura/releases/tag/v2.0.0-build.679)（SHA-256 チェックサム記載）から [`Aura-mac-2.0.0-build.679.dmg`](https://github.com/adrbn/aura/releases/download/v2.0.0-build.679/Aura-mac-2.0.0-build.679.dmg) をダウンロードして開きます。
2. **Aura** を **アプリケーション** にドラッグします。
3. Aura を開きます。アプリは Developer ID で署名され、Apple の公証を受けているので、ほかのアプリと同じように開けます。
4. サーバのアドレス、ユーザ名、パスワードを入力します。

Mac アプリはプレビュー版です。毎日テストしているのは iPhone アプリです。

</details>

<details>
<summary><b>Get It と NetEase の確認がすること</b></summary>

**Get It** はライブラリに足りないものを取ってきます。Radar の新作、検索での Deezer の結果、一部しか持っていない
アルバムの足りない曲（1 曲ずつ、またはすべて入手で）、再生中のプレビューに付いたハートなどです。Aura はあなたの [slskd](https://github.com/slskd/slskd)
を通じて Soulseek でリリースを見つけ、ダウンロードし、サーバに追加されるのを待ち、各段階を画面に表示します。
他人のサーバを経由するものは何もありません。権利を持っている音楽だけをダウンロードしてください。

**NetEase の確認**は、タイトル、アーティスト、長さをもとに、その録音に正確に合わせた歌詞を NetEase のカタログに問い合わせます。
歌詞ソースはリミックスを原曲のタイミングで登録していることが多いためです。

サイドロード版では、Radar から SoulSync のウォッチリストをたどったり、手でタイミングを付けた歌詞を File Browser 経由で
`.lrc` ファイルとしてサーバに書き込んだりもできます。

</details>

<a name="ソースからビルド"></a>

<details>
<summary><b>ソースからビルド</b>: <b>クローン、署名、スキームの選択</b></summary>

```bash
git clone https://github.com/adrbn/aura
cd aura
open Aura/Aura.xcodeproj
```

- Xcode 26 以降（App Store 用のアーカイブは Xcode 27 で作成しています）。
- Signing & Capabilities でご自身のチームを選び、プロジェクトレベルのビルド設定 `AURA_BUNDLE_BASE` にご自身のバンドル ID を設定します。ウィジェット、Watch アプリ、Mac のターゲットはそこから自分の ID を導きます。
- スキームと構成：
  - **Aura**（`Debug` と `Release`）：Get It と NetEase の確認を含むサイドロード版。
  - **Aura-AppStore**（`Release-AppStore`）：`APPSTORE_BUILD` フラグ付きでビルドされ、サイドロード専用の機能は除外されます。
  - **Aura-mac**：Mac アプリ。
  - **Aura-tv**：Apple TV アプリ。
- CarPlay には、ご自身のチームで Apple の `carplay-audio` エンタイトルメントが必要です。
- `scripts/watch-screenshots.sh` は、Watch やシミュレータなしで Mac 上に Watch アプリの画面を描きます。

フォント（Vavin と Archivo、どちらも SIL OFL 1.1）はリポジトリに含まれているので、クローンしたばかりの状態で何も追加せずにビルドできます。

このページの画像は [`docs/assets/make_svgs.py`](docs/assets/make_svgs.py)（Python、標準ライブラリのみ）で作られています。
`python3 docs/assets/make_svgs.py && python3 docs/assets/make_pages.py` を実行すると、`docs/assets/readme-src/` に縮小して保存した実際のキャプチャからすべての SVG を作り直します。

</details>

<p>
<a name="プライバシー"></a><a href="https://aura.adrbn.dev/privacy.html"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/privacy-phone.svg"><img src="docs/assets/readme/ja/privacy.svg" width="100%" align="top" alt="プライバシー。 Aura にはアカウントも解析もなく、開発者には何も送信しません。サーバのパスワードはキーチェーンに保存されます。 通信先はあなたのサーバと、プライバシーポリシーに記載された公開サービスだけで、 ポリシーにはそれぞれが何を受け取るかが正確に書かれています。"></picture></a>
<a name="ai-の使い方"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/ai-phone.svg"><img src="docs/assets/readme/ja/ai.svg" width="100%" align="top" alt="AI の使い方。 Aura は一人で作っているプロジェクトで、Anthropic のコーディングアシスタント Claude Code を使って作られており、 コードの大部分は私の説明をもとに Claude Code が書きました。Aura が何をするか、どう見えるかは私が決め、変更を読み、 自分の iPhone で自分のライブラリを再生してビルドをテストしました。すべての変更はコミット履歴にあり、 それぞれのメッセージに何をなぜ変えたかが書かれています。"></picture>
<a name="貢献とサポート"></a><a href="https://github.com/adrbn/aura/issues"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/support-phone.svg"><img src="docs/assets/readme/ja/support.svg" width="100%" align="top" alt="貢献とサポート。 バグや機能のリクエスト：issues。人が読んでいます。プルリクエストも歓迎です。 変更履歴（英語）に何がなぜ変わったかが書かれています。Aura は無料で、これからも無料です。 ホーム画面に置く価値があると思ったら："></picture></a>
<a href="https://ko-fi.com/adrbn"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/tip-phone.svg"><img src="docs/assets/readme/ja/tip.svg" width="100%" align="top" alt="Ko-fi でコーヒーをおごる. リポジトリにスターを付けると、ほかの人が見つけやすくなります。"></picture></a>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ja/thanks-phone.svg"><img src="docs/assets/readme/ja/thanks.svg" width="100%" align="top" alt="謝辞: willvebert, dominak3, nClarke0101, DMcWetty, Dedeham, iSchack, xkd88, eibhei, vieirabiel, LuckyRUS38, robskaar, ofopass, riemannsum41, myedibleenso, julihuber0, kingchamakh91-ctrl, radenman87, starman-jp, fddsmash, bluesimusi, geraud03, ksharizard, sx273, typowastaken, knitz10, loverlf, xndr78, Wai Han, rcky844, AYDJI, joetul, santiagocento, robertoroig, maximevaillancourt, giacolees, Anotuas"></picture>
</p>

<div align="center">
<details>
<summary><img src="docs/assets/readme/ja/read.svg" alt="すべてテキストで読む" height="44" align="middle"></summary>
<div align="left">
<br>

Aura はあなたが持っている音楽を再生します。iPhone や iPad の「ファイル」から曲を読み込めば、サーバがなくても聴けます。Navidrome、または Subsonic API に対応したサーバを指定すれば、ライブラリが iPhone、iPad、Apple Watch、CarPlay、Mac、Apple TV で使えます。元の音質のままストリーミングし、歌詞は曲に合わせて表示され、 実際に再生した曲からミックスを作り、Radar でお気に入りのアーティストの新作を知らせ、ダウンロードしたものは電波がなくても残ります。

> Aura はプレーヤーであり、音楽サービスではありません。 ご自身のファイル、またはご自身が所有する、もしくはアクセス権のある Navidrome や Subsonic 互換サーバのライブラリを再生します。音楽をホストしたり、提供したり、探したりはしません。

### 聴く

- **ロスレス、本格的なイコライザ付き**<br>FLAC と ALAC はロスレスのまま、回線が遅いときは 128、192、320 kbps。32 Hz から 16 kHz までの 10 バンド、ヘッドホンに合わせる AutoEq プロファイル、ドラッグで動かす 1 本のカーブ、15 のプリセット、ReplayGain。
- **先が見える再生待ち**<br>アートワークの代わりに表示：次に再生、最後に追加、ドラッグで並べ替え。アルバムやプレイリストが終わると、自動再生が似た曲を続けます。
- **ギャップレス再生**<br>または 1 秒から 12 秒のクロスフェード、シャッフル、1 曲リピートと全曲リピート、指定時間後または曲の終わりで止まるスリープタイマー。
- **サーバにあるあらゆる形式**<br>WMA、APE、WavPack、DSD などはサーバが MP3 に変換します。モバイル通信用の別の音質設定と、指定したサイズまでのストリームキャッシュ。
- **Made For You を自分好みに**<br>ミックスごとのオン・オフ、ジャンルミックスで使うジャンル、ミックスあたり 25、50、100 曲。
- **速度とピッチ**<br>速度は 0.75× から 2× まで、ピッチはターンテーブルのように半音ずつ。FaceTime での SharePlay では、全員が同じサーバからストリーミングします。

### 歌詞

- **曲に合わせた歌詞**<br>サーバに単語ごとのタイミングがあれば一語ずつ、なければ一行ずつ。まずサーバから、次に LRCLIB から取得します。行をタップするとそこへ移動します。
- **時間どおりに準備**<br>次の曲の歌詞は始まる前に取得されます。デュエット、リミックス、別バージョンの場合は、再生中のバージョンと一致するかを Aura が確認します。
- **自分で直せる**<br>Bluetooth ヘッドホンが遅れるならタイミングをずらし、1 行に 1 回のタップで曲の歌詞を自分でタイミング付けし、または Aura に耳で合わせてもらえます。iPhone 上で曲を聴き、タイミングのなかった歌詞でも各行と各単語を配置します。ずれてきたら、1 行だけ、その節、またはそれ以降すべてを動かせます。
- **翻訳**<br>オプションで、各行の下に、ご自身の無料 API キーで Google の Gemini が表示します。送信されるのは翻訳をタップした曲だけで、その歌詞、タイトル、アーティストです。

### ライブラリ

- **Made For You**<br>時間帯、気分、ジャンルごとのミックスに、それぞれ専用のカバー。好きな曲、近くの曲、まだ聴いていない曲を延々と流すミックス Nonstop もあります。クイックミックスはどの曲やアーティストからでもラジオを始めます。Wrapped はあなたの 1 年を 18 枚のスライドで振り返ります。ListenBrainz、Last.fm、またはこの iPhone のデータから作り、共有できるカードと、友だちと比べるリンクも付きます。
- **Radar**<br>よく聴くアーティストの今月の新作。サーバにあるものはフルで、それ以外は 30 秒のプレビューで再生します。
- **すべてをオフラインで**<br>曲、アルバム、プレイリスト、ライブラリ全体を、それぞれ好きな音質でダウンロード。電波がなくても、ライブラリ、検索、再生はそのまま使えます。
- **ひとつの検索**<br>曲、アルバム、アーティスト、プレイリストを横断し、入力ミスも許容します。検索は iPhone 上でライブラリ全体に対して行い、artist:、album:、genre:、year: をワンタップで使えます。他のサービスの曲のリンクを貼り付けるとここで見つけられ、曲のリストを音楽の言語で絞り込めます。歌詞の一行からでも曲を見つけられます。
- **プレイリストを自分流に**<br>グリッドまたはリスト、フィルタ、写真から作るカバー、フォルダ/名前 という名前のフォルダ、おすすめセクションと曲を追加、取り消す、そして各曲の最初のコピーを残す重複を削除。どのラジオもプレイリストとして保存でき、変更はサーバに送られます。
- **評価、Scrobble、プレイリストの編集**<br>サーバに送られ、オフラインの間は iPhone 上で待機します。お気に入りも同様です。ダウンロードしたままにしたプレイリストは、新しい曲が自動でダウンロードされます。
- **フォルダとスマートプレイリスト**<br>サーバに保存されているとおりに音楽を見て再生でき、ルール（ジャンル、アーティスト、年、評価、再生回数、お気に入り、最近追加）でプレイリストを書けば Aura が埋めます。再生統計は月でも年でも見られます。
- **複数のサーバ**<br>それぞれ自宅ネットワーク用のアドレスとカスタムヘッダを任意で設定でき、複数のミュージックフォルダを同時に使えます。パスワードまたは OpenSubsonic の API キーでサインインできます。独自の証明書を使うサーバにも対応。
- **アートワークの色に染まるページ**<br>アーティストの写真の上に重なるアーティストロゴ、アニメーションするカバー、複数ディスクのアルバム、ソート用タグ、そのまま保たれる並び順。アルバム、アーティスト、プレイリスト、ミックスは、画面いっぱいのジャケットから始まります。
- **自分のファイル**<br>「ファイル」から曲やフォルダごと取り込めます。サーバがなくても使えます。

### iPhone のまわり

- **iPad**<br>大きな画面向けのレイアウトで、横向きでは歌詞か再生待ちをアートワークの横に表示し、ウィジェットにも対応します。
- **ロック画面、コントロールセンター、Dynamic Island、AirPlay、Google Cast**<br>好みに応じてロック画面での 15 秒スキップ、そしてホーム画面用の再生中ウィジェットとプレイリストウィジェット。
- **Siri とショートカット**<br>アーティスト、アルバム、曲、プレイリスト、ジャンルを名前で再生、再生待ちに追加、お気に入り、スキップ。ショートカット用の aura:// リンク。
- **iPhone、Mac、Apple TV で互いに再生**<br>同じ Wi-Fi 上で使えます。音楽をあるデバイスから別のデバイスに送り、どれからでも操作でき（再生操作、再生待ち、音量）、もう一方で再生中の内容を 2 つ目のミニプレーヤーで確認できます。AirPods は再生中のデバイスにつながったままです。
- **共有リンク**<br>他のサービスの曲を開けます。
- **横向き**<br>ジャケット、曲名、大きな操作ボタン。スワイプで曲を切り替え、時刻をタップすると大きくなり、歌詞も読めます。
- **好きなように配置**<br>ライトまたはダーク、好きなアクセントカラー、タブとホームのセクションを好きな順に、iPhone Duo 用のレイアウト。
- **29 の言語**<br>英語、フランス語、イタリア語、スペイン語、カタルーニャ語、ドイツ語、オランダ語、ポルトガル語（ポルトガルとブラジル）、スウェーデン語、ノルウェー語、デンマーク語、フィンランド語、ポーランド語、チェコ語、ルーマニア語、ウクライナ語、ロシア語、ギリシャ語、トルコ語、タイ語、日本語、韓国語、アラビア語、ヘブライ語、インドネシア語、ベトナム語、中国語（簡体字と繁体字）。

### Aura 2.0

- **アートワークの色に染まるページ**<br>アルバム、アーティスト、プレイリスト、ミックスが、画像いっぱいに開きます。
- **サーバーなしで始められる**<br>「ファイル」から曲やフォルダごと読み込めます。
- **横向き表示**<br>ジャケットと曲名と大きなボタン。机の上でも車のホルダーでも。
- **耳で合わせる歌詞**<br>1 行だけ、その節、またはそれ以降をまとめてずらせます。
- **Apple Watch の新しいプレーヤー**<br>歌詞と次に再生する曲は、スワイプひとつで。
- **ロック画面で動くジャケット**<br>iOS 26 で利用できます。
- **29 の言語**<br>アラビア語、ヘブライ語、インドネシア語、ベトナム語が加わりました。

### Apple Watch, CarPlay, Mac, Apple TV, iPhone Duo

- **Apple Watch**<br>再生中、歌詞、次はこちら、ライブラリを手首で。音量は Digital Crown で。
- **CarPlay (App Store 版)**<br>ミックスと Radar のあるホーム、カバーのグリッドで並ぶアルバム、プレイリスト、A から Z までの すべてのアーティスト、サーバのインターネットラジオ局、ダウンロード済みタブと接続なしで再生できるオフラインのプレイリスト、 そして曲に続けて似た音楽を流すラジオボタン。
- **Mac (macOS 15)**<br>iPhone アプリと同じコードから作られています。サイドバー付きの 1 つのウインドウにライブラリ全体。 次はこちらはドラッグで並べ替えられるサイドパネルで、右クリックで次に再生、ラジオを開始、評価、ダウンロード。歌詞のフルスクリーン表示、 Radar、Wrapped、ダウンロード、イコライザ、メニューバーのプレーヤー。
- **Apple TV (tvOS 26、App Store で)**<br>ミックスのあるホーム、並べ替えとフィルタのあるライブラリ、検索、アルバムとアーティストのページ、そしてぼかしたジャケットの上に全画面で表示される再生中画面。歌詞は曲に合わせて進みます。リモコンに5秒触れないとコントロールが消え、ジャケット、曲名、歌詞だけが残り、歌詞は TV、iPhone、Mac から大きくできます。
- **iPhone Duo**<br>開くと、再生中はプレーヤーを左に置き、その横に歌詞か再生待ちを表示します。

### App Store, IPA, Mac

|  | App Store | IPA（サイドロード） | Mac（プレビュー） |
| --- | --- | --- | --- |
| **対応デバイス** | iPhone、iPad、Apple Watch、CarPlay、Apple TV | iPhone、iPad、Apple Watch | Mac |
| **必要なもの** | iOS 18、iPadOS 18、watchOS 11、tvOS 26 | iOS 18、iPadOS 18、watchOS 11、サイドロードツール | macOS 15、Apple シリコンまたは Intel |
| **CarPlay** | あり | なし：再署名すると Apple の CarPlay エンタイトルメントが外れます | – |
| **Get It（ご自身の slskd 経由の Soulseek）** | なし | オプトイン、設定 → Developer Options | オプトイン、設定 → Developer |
| **NetEase による歌詞タイミングの確認** | なし | あり | あり |
| **ダウンロード** | [App Store](https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github) | [最新の IPA](https://github.com/adrbn/aura/releases/latest) | [Mac 用 DMG](https://github.com/adrbn/aura/releases/download/v2.0.0-build.679/Aura-mac-2.0.0-build.679.dmg) |

すべて無料で、アカウント不要、アプリ内課金もありません。

**プライバシー。**Aura にはアカウントも解析もなく、開発者には何も送信しません。サーバのパスワードはキーチェーンに保存されます。 通信先はあなたのサーバと、プライバシーポリシーに記載された公開サービスだけで、 ポリシーにはそれぞれが何を受け取るかが正確に書かれています。

**AI の使い方。**Aura は一人で作っているプロジェクトで、Anthropic のコーディングアシスタント Claude Code を使って作られており、 コードの大部分は私の説明をもとに Claude Code が書きました。Aura が何をするか、どう見えるかは私が決め、変更を読み、 自分の iPhone で自分のライブラリを再生してビルドをテストしました。すべての変更はコミット履歴にあり、 それぞれのメッセージに何をなぜ変えたかが書かれています。

**貢献とサポート。**バグや機能のリクエスト：issues。人が読んでいます。プルリクエストも歓迎です。 変更履歴（英語）に何がなぜ変わったかが書かれています。Aura は無料で、これからも無料です。 ホーム画面に置く価値があると思ったら：

</div>
</details>
</div>

<details>
<summary><b>だれが何をしたか</b></summary>

報告とアイデアで Aura を形作ってくれた方々へ：

- [willvebert](https://github.com/willvebert)：CarPlay のボタンと戻るナビゲーション、Siri 検索、ミックスからのジャンル除外
- [dominak3](https://github.com/dominak3)：サーバの自動切り替え、カスタマイズできるプレーヤーボタン、お気に入りのダウンロード、スワイプに追従するミニプレーヤー、チェコ語、多数のバグ報告
- [eibhei](https://github.com/eibhei)：ウィジェットとロック画面から再生中の曲をお気に入りに追加
- [vieirabiel](https://github.com/vieirabiel)：AAC でのストリーミング
- [LuckyRUS38](https://github.com/LuckyRUS38)：別のデバイスでキューの続きを再生
- [robskaar](https://github.com/robskaar)：Google Cast
- [ofopass](https://github.com/ofopass)：コンパクトプレーヤー
- [riemannsum41](https://github.com/riemannsum41)：よく再生した項目のアルバム表示
- [myedibleenso](https://github.com/myedibleenso)：API キーによるサインイン
- [julihuber0](https://github.com/julihuber0)：CarPlay のお気に入りと複数ディスクのアルバム、トランスコードした曲が最初から再生される不具合の修正
- [Wai Han](https://github.com/waihankan)：スクロールで閉じる検索キーボード、丸い閉じるボタン、Xcode 26.6 での 2 つのコンパイルエラーの修正、曲の行に出るダウンロードの進み具合
- [rcky844](https://github.com/rcky844)：iOS 18 と watchOS 11 への対応、小さい画面でのプレーヤーバー、編集モードでのライブラリ操作
- [AYDJI](https://github.com/AYDJI)：今日の発見、プレイリストウィジェット
- [joetul](https://github.com/joetul)：ライブラリと CarPlay のインターネットラジオ
- [santiagocento](https://github.com/santiagocento)：ミュージックフォルダ
- [robertoroig](https://github.com/robertoroig)：小さめの Apple Watch での修正、そして曲からアルバムとアーティストを開ける再生中画面
- [nClarke0101](https://github.com/nClarke0101)：カスタム HTTP ヘッダ、Apple Watch へのダウンロード
- [DMcWetty](https://github.com/DMcWetty)：複数のミュージックフォルダの同時使用
- [Dedeham](https://github.com/Dedeham)：戻ってきても残る曲のフィルタ
- [iSchack](https://github.com/iSchack)：Apple TV アプリ、Mac での AirPlay
- [xkd88](https://github.com/xkd88)：Apple TV と HomePod ステレオペアへの AirPlay
- [kingchamakh91-ctrl](https://github.com/kingchamakh91-ctrl)：「ファイル」からの曲の取り込み
- [radenman87](https://github.com/radenman87)：横向きでのスワイプによる曲送り
- [starman-jp](https://github.com/starman-jp)：自動再生のスイッチ
- [fddsmash](https://github.com/fddsmash)：独自の証明書を使うサーバ
- [bluesimusi](https://github.com/bluesimusi)：Mac で 500 枚を超えるアルバムの表示、Apple TV の報告
- [geraud03](https://github.com/geraud03)：Apple TV で再生中にスクリーンセーバーが始まらないように
- [ksharizard](https://github.com/ksharizard)：Apple Watch のオフライン再生の記録とプレイリストのダウンロード
- [sx273](https://github.com/sx273)：ロック画面の動くジャケット、アーティストページ
- [typowastaken](https://github.com/typowastaken)：よりなめらかに光る歌詞
- [knitz10](https://github.com/knitz10)：3 曲同時ダウンロード、サーバの変更に追従する歌詞、多くの報告
- [loverlf](https://github.com/loverlf)：曲を変換するサーバの負荷軽減
- [xndr78](https://github.com/xndr78)：曲リストのハートの非表示
- [maximevaillancourt](https://github.com/maximevaillancourt)：Apple TV のリモコンの修正 2 件
- [giacolees](https://github.com/giacolees)：Mac でのアーティストとアルバムへのリンク、サイドバー
- [Anotuas](https://github.com/Anotuas)：アーティスト、アルバム、フォルダの A–Z 索引、音に合わせて変わるロック画面

そして [Ko-fi](https://ko-fi.com/adrbn) でのコーヒーで Aura を支えてくれているすべての方へ。

</details>

[GPL-3.0](LICENSE) © 2026 adrbn。同じライセンスのもとで Aura を共有、改変できます。改変版を配布する場合は、
GPL-3.0 のもとでオープンにしておく必要があります。

<details>
<summary><b>クレジット</b></summary>

- 歌詞は [LRCLIB](https://lrclib.net)、曲のクレジットは [MusicBrainz](https://musicbrainz.org)、カバー、アーティスト写真、Radar、プレビュー、共有リンクは [Deezer](https://www.deezer.com) の公開カタログ、共有リンクには iTunes Search API も使っています。
- オプション（ご自身のキーで）：歌詞の翻訳に [Google Gemini](https://ai.google.dev)、再生統計に [Last.fm](https://www.last.fm)。
- フォント：[Archivo](https://github.com/Omnibus-Type/Archivo) と Vavin、どちらも SIL Open Font License 1.1。
- iPhone、Duo、Mac、Apple TV の画像は、開発者自身のライブラリを再生しているアプリの実際のキャプチャです。Watch の画像は、アプリ自身の画面を `scripts/watch-screenshots.sh` で描いたものです。

</details>

<sub>Aura は Navidrome、Subsonic、Apple とは提携していません。すべての商標はそれぞれの所有者に帰属します。</sub>
