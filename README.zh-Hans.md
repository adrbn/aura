<p align="center"><img src="docs/assets/readme/2-0.svg" width="100%" align="top" alt="Aura 2.0"></p>

<div align="center">

<img src="docs/assets/icon.png" width="72" height="72" alt="Aura 应用图标">

# Aura

**你的音乐服务器，装进你的 iPhone、iPad、Apple Watch、Mac 和 Apple TV。** 一款为 Navidrome 和 Subsonic 打造的原生播放器：
无损串流，逐字点亮的歌词，根据你真实收听生成的混音，以及完整的离线资料库。

<a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github"><img src="docs/assets/badge-appstore-en.svg" alt="在 App Store 下载" height="48"></a>&nbsp;&nbsp;
<a href="https://ko-fi.com/adrbn"><img src="docs/assets/kofi-support.png" alt="在 Ko-fi 上支持我" height="48"></a>
<br><br>
<a href="https://github.com/adrbn/aura/releases/latest"><img src="docs/assets/btn-download.svg" alt="下载 IPA" height="40"></a>&nbsp;
<a href="https://github.com/adrbn/aura/releases/tag/v2.0.0-build.676"><img src="docs/assets/btn-mac.svg" alt="下载 Mac 版" height="40"></a>
<br>
<a href="#功能"><img src="docs/assets/btn-features.svg" alt="功能" height="40"></a>&nbsp;
<a href="#从源代码构建"><img src="docs/assets/btn-source.svg" alt="从源代码构建" height="40"></a>

<sub><a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github">App Store 上架</a>，名称为 <b>Aura: Navidrome Music Player</b> · 免费且开源 · 有没有服务器都能用</sub>
<br>
<sub>iOS 18 · iPadOS 18 · watchOS 11 · tvOS 26 · macOS 15 · <a href="https://www.navidrome.org/apps/">navidrome.org</a> · <a href="CHANGELOG.md">Changelog</a> · <a href="LICENSE">GPL-3.0</a></sub>

[English](README.md) · [Français](README.fr.md) · [Español](README.es.md) · [Deutsch](README.de.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [日本語](README.ja.md) · 简体中文 · [한국어](README.ko.md) · [Русский](README.ru.md)

</div>

<p><img src="docs/assets/readme/columns.svg" width="100%" align="top" alt="并排的四个 Aura 页面：播放列表、专辑和雷达，各自呈现封面的颜色"></p>

<p>
<a name="功能"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/intro-phone.svg"><img src="docs/assets/readme/zh-Hans/intro.svg" width="100%" align="top" alt="Aura 播放你拥有的音乐。 在 iPhone 或 iPad 上从“文件”导入歌曲即可收听，无需服务器。也可以把它连接到 Navidrome，或任何支持 Subsonic API 的服务器，你的资料库就会出现在 iPhone、iPad、Apple Watch、CarPlay、Mac 和 Apple TV 上：以原始音质串流，歌词随歌曲同步，混音来自你真正播放的内容， Radar 列出你的艺人的新发行，下载过的一切在没有信号时依然可用。 Aura 是播放器，不是音乐服务。 它播放你自己的文件，或你拥有或有权访问的 Navidrome 或兼容 Subsonic 的服务器上的资料库。它不托管、不提供、也不替你寻找音乐。"></picture>
<a name="全部功能"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/section-1-phone.svg"><img src="docs/assets/readme/zh-Hans/section-1.svg" width="100%" align="top" alt="专辑从封面打开。 封面铺满屏幕，整个页面随之换色。 随封面变色的页面。 艺人照片上的艺人标志，动态封面，多碟专辑，排序标签，以及保持不变的排序方式。专辑、艺人、播放列表和混音都以铺满屏幕的封面开场。 一个搜索。 覆盖歌曲、专辑、艺人和播放列表，容忍拼写错误，在 iPhone 上对整个资料库执行，artist:、album:、genre: 和 year: 一点即用。粘贴其他服务的歌曲链接即可在这里找到它，还可以按音乐的语言筛选歌曲列表。输入一句歌词也能找到对应的歌曲。 文件夹和智能播放列表。 按服务器上的存放方式浏览和播放音乐，还能用规则（风格、艺人、年份、评分、播放次数、喜爱、最近添加）编写播放列表，由 Aura 来填充。收听统计可查看任意一个月或一年。"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/section-2-phone.svg"><img src="docs/assets/readme/zh-Hans/section-2.svg" width="100%" align="top" alt="无损音质，来自你自己的服务器。 原始 FLAC 和 ALAC 文件，来自 Navidrome 或任何 Subsonic 服务器。 无损，配真正的均衡器。 FLAC 和 ALAC 保持无损，网速慢时可选 128、192 或 320 kbps。从 32 Hz 到 16 kHz 的十个频段，适配耳机的 AutoEq 配置，一条可拖动的曲线，15 个预设，ReplayGain。 一份能看到后续内容的待播清单。 代替封面显示：接着播放、添加到末尾、拖动排序。专辑或播放列表结束后，自动播放会接上相似的歌曲。 无缝播放。 或 1 到 12 秒的淡入淡出，随机播放，单曲或全部重复，以及在设定时间后或歌曲结束时停止的睡眠定时。 服务器上的任何格式。 WMA、APE、WavPack、DSD 等由你的服务器转换为 MP3。蜂窝网络可单独设置音质，串流缓存大小由你决定。 速度和音调。 速度可在 0.75× 到 2× 之间调节，音调像唱机一样一次调一个半音。通过 FaceTime 使用 SharePlay，所有人从同一台服务器串流。 多台服务器。 每台都可选设置家庭网络地址和自定义请求头，还能同时使用多个音乐文件夹。可用密码或 OpenSubsonic API 密钥登录。使用自有证书的服务器也能连接。"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/no-server-phone.svg"><img src="docs/assets/readme/zh-Hans/no-server.svg" width="100%" align="top" alt="没有服务器？ 没问题。 从“文件”导入歌曲或整个文件夹，马上就能听。想用的时候，再添加 Navidrome 或 Subsonic 服务器。"></picture>
<img src="docs/assets/readme/wing.svg" width="100%" align="top" alt="where did the sun go, goldian">
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/section-3-phone.svg"><img src="docs/assets/readme/zh-Hans/section-3.svg" width="100%" align="top" alt="播放列表也一样，用你自己的照片。 排序、筛选，或导入一个文件夹，没有服务器也能听。 随你安排的播放列表。 网格或列表、筛选、用你的照片做封面、以 文件夹/名称 命名的文件夹、推荐区域，以及添加歌曲、撤销和移除重复项（保留每首歌的第一份）。任何电台都能存为播放列表；更改会同步到你的服务器。 评分、Scrobble 和播放列表编辑。 会发送到你的服务器，离线时先保存在 iPhone 上，喜爱也一样。保持一个播放列表处于已下载状态：其中的新歌会自动下载。 你自己的文件。 从“文件”导入歌曲或整个文件夹，没有服务器也可以。 全部离线。 下载一首歌、一张专辑、一个播放列表或整个资料库，各自使用自己的音质。没有信号时，资料库、搜索和播放照常工作。"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/section-4-phone.svg"><img src="docs/assets/readme/zh-Hans/section-4.svg" width="100%" align="top" alt="每天一份新合辑。 “每日发现”为你挑选三十首歌。 为你推荐。 按时段、心情和风格生成的混音，各有自己的封面，还有 Nonstop，一个把喜欢的、附近的和没听过的歌曲连绵不断混在一起的混音。即时混音可以从任何歌曲或艺人开始一个电台。音乐回顾用十八张幻灯片讲述你的一年，数据来自 ListenBrainz、Last.fm 或这台 iPhone，并附上可分享的卡片和与朋友比较的链接。 为你推荐，随你设置。 每个混音可单独开关，风格混音使用哪些风格，每个混音 25、50 或 100 首歌。"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/section-5-phone.svg"><img src="docs/assets/readme/zh-Hans/section-5.svg" width="100%" align="top" alt="雷达关注你的艺人。 你常听的艺人的新发行，都在一个地方。 Radar。 你最常听的艺人本月的新发行。服务器上有的完整播放，其余以 30 秒试听播放。"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/section-6-phone.svg"><img src="docs/assets/readme/zh-Hans/section-6.svg" width="100%" align="top" alt="歌词跟着歌走。 逐字或逐行，每行下方可显示翻译。 同步歌词。 服务器有逐字时间轴时逐字显示，否则逐行显示。先从你的服务器获取，再从 LRCLIB 获取。轻点一行即可跳转。 按时准备好。 下一首歌的歌词会在它开始前获取。对于对唱、混音版或其他版本，Aura 会检查歌词是否与正在播放的版本一致。 自己动手修正。 蓝牙耳机有延迟时可以平移时间轴，每行轻点一次即可为歌曲歌词自行打轴，或者让 Aura 用耳朵打轴：它在 iPhone 上听歌，放好每一行和每个字，即使原本没有时间轴的歌词也可以。如果时间对不上，可以移动一行、所在段落或之后的全部歌词。 翻译。 可选，显示在每行下方，由 Google 的 Gemini 使用你自己的免费 API 密钥完成。只会发送你点了翻译的那首歌：它的歌词、标题和艺人。"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/section-7-phone.svg"><img src="docs/assets/readme/zh-Hans/section-7.svg" width="100%" align="top" alt="iPhone 周边。 Siri、锁定屏幕、横屏，以及你的其他设备。 Siri 和快捷指令。 按名称播放艺人、专辑、歌曲、播放列表或风格，加入待播、喜爱、跳过。还有供快捷指令使用的 aura:// 链接。 锁定屏幕、控制中心、灵动岛、AirPlay 和 Google Cast。 锁定屏幕上可选 15 秒跳转，以及主屏幕上的正在播放和播放列表小组件。 iPhone、Mac 和 Apple TV 可以互相播放。 只要在同一 Wi-Fi 下：把音乐从一台发送到另一台，在任何一台上控制（播放控制、待播清单、音量），并在第二个迷你播放器中看到另一台设备在播放什么。你的 AirPods 留在正在播放的设备上。 iPad。 为大屏幕设计，横屏时歌词或待播清单显示在封面旁边，也支持小组件。 横屏。 封面、歌曲和大按钮。滑动切歌，轻点时间可放大，也可以看歌词。 随你布置。 浅色或深色，任意强调色，标签页和主页区域按你的顺序排列，以及 iPhone Duo 布局。 分享链接。 可在其他服务中打开一首歌。 29 种语言。 英语、法语、意大利语、西班牙语、加泰罗尼亚语、德语、荷兰语、葡萄牙语（葡萄牙和巴西）、瑞典语、挪威语、丹麦语、芬兰语、波兰语、捷克语、罗马尼亚语、乌克兰语、俄语、希腊语、土耳其语、泰语、日语、韩语、阿拉伯语、希伯来语、印度尼西亚语、越南语和中文（简体和繁体）。"></picture>
<a name="20-新功能"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/new-phone.svg"><img src="docs/assets/readme/zh-Hans/new.svg" width="100%" align="top" alt="2.0 新功能。 页面随封面换色。 专辑、艺人、播放列表和合辑都从图片打开，铺满屏幕。 没有服务器也能开始。 从“文件”导入歌曲或整个文件夹。 横屏。 封面、歌曲和大按钮，适合放在桌上或车载支架上。 凭耳朵校准歌词。 移动一行、一段，或之后的全部歌词。 全新的 Apple Watch 播放器。 歌词和接下来播放的歌，轻扫即达。 锁定屏幕上会动的封面。 需要 iOS 26。 29 种语言。 新增阿拉伯语、希伯来语、印尼语和越南语。"></picture>
<img src="docs/assets/readme/trio.svg" width="100%" align="top" alt="Discovery, Daft Punk. Palaces, Flume. sunset, goldian.">
<a name="每台设备"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/watch-phone.svg"><img src="docs/assets/readme/zh-Hans/watch.svg" width="100%" align="top" alt="每台设备。 Apple Watch。 正在播放、歌词、待播和资料库都在手腕上，用 Digital Crown 调节音量。 CarPlay, App Store 版本。 带混音和 Radar 的主页，以封面网格显示的专辑，你的播放列表，从 A 到 Z 的所有艺人， 服务器上的网络电台，已下载标签页和无需连接即可播放的离线播放列表，以及一个按当前歌曲继续播放相似音乐的电台按钮。"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/watch-phone.svg"><img src="docs/assets/readme/watch.svg" width="100%" align="top" alt="Apple Watch"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/mac-phone.svg"><img src="docs/assets/readme/zh-Hans/mac.svg" width="100%" align="top" alt="Mac。 macOS 15。 与 iPhone 应用同一套代码。整个资料库在一个带边栏的窗口中；待播是一个可拖动排序的侧边面板， 右键可接着播放、开始电台、评分和下载；全屏歌词；雷达、音乐回顾、下载、均衡器和菜单栏播放器。"></picture>
<img src="docs/assets/readme/mac.svg" width="100%" align="top" alt="Mac">
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/tv-phone.svg"><img src="docs/assets/readme/zh-Hans/tv.svg" width="100%" align="top" alt="Apple TV。 tvOS 26，已登陆 App Store。 带混音的首页、可排序和筛选的资料库、搜索、专辑和艺人页面，以及铺在模糊封面上的全屏正在播放，歌词随歌曲滚动。五秒不碰遥控器，控制按钮就会淡出，屏幕上只留下封面、歌曲和歌词，歌词可以在电视、iPhone 或 Mac 上调大。"></picture>
<img src="docs/assets/readme/tv.svg" width="100%" align="top" alt="Apple TV">
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/duo-phone.svg"><img src="docs/assets/readme/zh-Hans/duo.svg" width="100%" align="top" alt="iPhone Duo。 展开时，正在播放把播放器放在左侧，旁边显示歌词或待播清单。"></picture>
<img src="docs/assets/readme/duo.svg" width="100%" align="top" alt="iPhone Duo">
<a name="获取-aura"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/get-phone.svg"><img src="docs/assets/readme/zh-Hans/get.svg" width="100%" align="top" alt="获取 Aura。 全部免费，无需账户，没有 App 内购买。"></picture>
<a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&amp;mt=8&amp;ct=github"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/get-app-store-phone.svg"><img src="docs/assets/readme/zh-Hans/get-app-store.svg" width="100%" align="top" alt="App Store. App Store。 运行于。 iPhone、iPad、Apple Watch、CarPlay、Apple TV。 需要。 iOS 18、iPadOS 18、watchOS 11、tvOS 26。 CarPlay。 有。 Get It（通过你自己的 slskd 使用 Soulseek）。 无。 NetEase 歌词时间轴检查。"></picture></a>
<a href="https://github.com/adrbn/aura/releases/latest"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/get-ipa-phone.svg"><img src="docs/assets/readme/zh-Hans/get-ipa.svg" width="100%" align="top" alt="最新 IPA. IPA（侧载）。 运行于。 iPhone、iPad、Apple Watch。 需要。 iOS 18、iPadOS 18、watchOS 11，一个侧载工具。 CarPlay。 无：重新签名会丢失 Apple 的 CarPlay 授权。 Get It（通过你自己的 slskd 使用 Soulseek）。 需手动开启，设置 → Developer Options。 NetEase 歌词时间轴检查。 有。"></picture></a>
<a href="https://github.com/adrbn/aura/releases/download/v2.0.0-build.676/Aura-mac-2.0.0-build.676.dmg"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/get-mac-phone.svg"><img src="docs/assets/readme/zh-Hans/get-mac.svg" width="100%" align="top" alt="Mac DMG. Mac（预览版）。 运行于。 Mac。 需要。 macOS 15，Apple 芯片或 Intel。 Get It（通过你自己的 slskd 使用 Soulseek）。 需手动开启，设置 → Developer。 NetEase 歌词时间轴检查。 有。"></picture></a>
</p>

还在用 iOS 15 至 17？[rcky844](https://github.com/rcky844) 维护着一个面向旧设备的非官方版本：[ancient-ios-support](https://github.com/rcky844/aura/tree/ancient-ios-support)。

流播放你的音乐库需要一台 [Navidrome](https://www.navidrome.org) 服务器，或任何支持 Subsonic API 1.16.1 的服务器
（服务器提供 OpenSubsonic 扩展时会使用）。还没有服务器？可以试试 Navidrome 的公开演示：
`https://demo.navidrome.org`，用户名 `demo`，密码 `demo`。

<details>
<summary><b>安装 IPA</b></summary>

1. 在 iPhone 上安装一个侧载工具：[AltStore](https://altstore.io)、[SideStore](https://sidestore.io) 或 Feather。
2. 从[最新发布](https://github.com/adrbn/aura/releases/latest)下载 `Aura-v<version>-build.<number>.ipa`。每个发布都列出了 SHA-256 校验和。
3. 在侧载工具中打开 IPA 并安装。
4. 首次启动时 iOS 会阻止该应用：前往 **设置 → 通用 → VPN与设备管理**，信任开发者描述文件。
5. 打开 Aura，输入服务器地址、用户名和密码。

在之前侧载的版本上安装新的 IPA，会保留你的服务器、密码、下载和固定项。使用免费 Apple 账户时，签名 7 天后过期，
需要侧载工具来续签；这是 iOS 的限制，不是 Aura 的。

</details>

<details>
<summary><b>安装 Mac 应用</b></summary>

1. 从 [Mac 版发布](https://github.com/adrbn/aura/releases/tag/v2.0.0-build.676)（列有 SHA-256 校验和）下载 [`Aura-mac-2.0.0-build.676.dmg`](https://github.com/adrbn/aura/releases/download/v2.0.0-build.676/Aura-mac-2.0.0-build.676.dmg) 并打开。
2. 把 **Aura** 拖到 **应用程序**。
3. 打开 Aura。应用使用 Developer ID 签名并经过 Apple 公证，所以和其他应用一样可以直接打开。
4. 输入服务器地址、用户名和密码。

Mac 应用是预览版：每天测试的是 iPhone 应用。

</details>

<details>
<summary><b>Get It 和 NetEase 检查是做什么的</b></summary>

**Get It** 会获取资料库中缺少的内容：Radar 中的新发行、搜索里的 Deezer 结果、你只有部分歌曲的专辑中缺少的歌曲
（逐首获取，或用全部获取），或者正在播放中试听曲目上的红心。Aura 通过你的 [slskd](https://github.com/slskd/slskd) 在 Soulseek 上找到这个发行，
下载它，并等待你的服务器将其加入，每一步都显示在屏幕上。任何内容都不经过他人的服务器。请只下载你有权拥有的音乐。

**NetEase 检查**会按标题、艺人和时长，向 NetEase 的曲库请求与该录音完全对应的时间轴歌词，
因为歌词来源经常把混音版归到原版的时间轴下。

侧载版本还可以从 Radar 跟随 SoulSync 关注列表，并通过 File Browser 把你手动打轴的歌词以 `.lrc` 文件写入服务器。

</details>

<a name="从源代码构建"></a>

<details>
<summary><b>从源代码构建</b>: <b>克隆、签名、选择 scheme</b></summary>

```bash
git clone https://github.com/adrbn/aura
cd aura
open Aura/Aura.xcodeproj
```

- Xcode 26 或更高版本（App Store 归档使用 Xcode 27 制作）。
- 在 Signing & Capabilities 中选择你自己的团队，并在项目级别把构建设置 `AURA_BUNDLE_BASE` 设为你拥有的 bundle identifier。小组件、手表应用和 Mac 目标会由此派生各自的标识符。
- Scheme 和配置：
  - **Aura**，含 `Debug` 和 `Release`：侧载版本，包含 Get It 和 NetEase 检查。
  - **Aura-AppStore**，含 `Release-AppStore`：使用 `APPSTORE_BUILD` 标志构建，编译时去掉仅限侧载的功能。
  - **Aura-mac**：Mac 应用。
  - **Aura-tv**：Apple TV 应用。
- CarPlay 需要在你自己的团队中获得 Apple 的 `carplay-audio` 授权。
- `scripts/watch-screenshots.sh` 可在没有手表和模拟器的 Mac 上绘制手表应用的页面。

字体（Vavin 和 Archivo，均采用 SIL OFL 1.1）已包含在仓库中，因此全新克隆无需添加任何东西即可构建。

本页的图片由 [`docs/assets/make_svgs.py`](docs/assets/make_svgs.py)（Python，仅用标准库）生成：
`python3 docs/assets/make_svgs.py && python3 docs/assets/make_pages.py` 会根据保存在 `docs/assets/readme-src/` 中的缩小版真实截图重新生成所有 SVG。

</details>

<p>
<a name="隐私"></a><a href="https://aura.adrbn.dev/privacy.html"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/privacy-phone.svg"><img src="docs/assets/readme/zh-Hans/privacy.svg" width="100%" align="top" alt="隐私。 Aura 没有账户，没有分析统计，也不向开发者发送任何内容。服务器密码保存在钥匙串中。 它只与你的服务器以及隐私政策中列出的公共服务通信， 隐私政策准确说明了每项服务会收到什么。"></picture></a>
<a name="ai-的使用方式"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/ai-phone.svg"><img src="docs/assets/readme/zh-Hans/ai.svg" width="100%" align="top" alt="AI 的使用方式。 Aura 是一个人的项目，借助 Anthropic 的编程助手 Claude Code 构建，大部分代码由它根据我的描述编写。 Aura 做什么、长什么样由我决定，我阅读每一处更改，并在自己的 iPhone 上播放自己的资料库来测试各个版本。 每一处更改都在提交历史中，附有说明其内容和原因的信息。"></picture>
<a name="参与与支持"></a><a href="https://github.com/adrbn/aura/issues"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/support-phone.svg"><img src="docs/assets/readme/zh-Hans/support.svg" width="100%" align="top" alt="参与与支持。 错误和功能请求：issues；会有真人阅读。欢迎提交 pull request， 更新日志（英文）说明了改了什么以及为什么。Aura 免费，并将一直免费。如果它值得在你的主屏幕上占一个位置："></picture></a>
<a href="https://ko-fi.com/adrbn"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/tip-phone.svg"><img src="docs/assets/readme/zh-Hans/tip.svg" width="100%" align="top" alt="在 Ko-fi 上请我喝杯咖啡. 给仓库点一颗星，也能帮助更多人找到它。"></picture></a>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/zh-Hans/thanks-phone.svg"><img src="docs/assets/readme/zh-Hans/thanks.svg" width="100%" align="top" alt="致谢: willvebert, dominak3, nClarke0101, DMcWetty, Dedeham, iSchack, xkd88, eibhei, vieirabiel, LuckyRUS38, robskaar, ofopass, riemannsum41, myedibleenso, julihuber0, kingchamakh91-ctrl, radenman87, starman-jp, fddsmash, bluesimusi, geraud03, ksharizard, sx273, typowastaken, knitz10, loverlf, xndr78, Wai Han, rcky844, AYDJI, joetul, santiagocento, robertoroig, maximevaillancourt, giacolees, Anotuas"></picture>
</p>

<div align="center">
<details>
<summary><img src="docs/assets/readme/zh-Hans/read.svg" alt="以文字形式阅读全部内容" height="44" align="middle"></summary>
<div align="left">
<br>

Aura 播放你拥有的音乐。在 iPhone 或 iPad 上从“文件”导入歌曲即可收听，无需服务器。也可以把它连接到 Navidrome，或任何支持 Subsonic API 的服务器，你的资料库就会出现在 iPhone、iPad、Apple Watch、CarPlay、Mac 和 Apple TV 上：以原始音质串流，歌词随歌曲同步，混音来自你真正播放的内容， Radar 列出你的艺人的新发行，下载过的一切在没有信号时依然可用。

> Aura 是播放器，不是音乐服务。 它播放你自己的文件，或你拥有或有权访问的 Navidrome 或兼容 Subsonic 的服务器上的资料库。它不托管、不提供、也不替你寻找音乐。

### 收听

- **无损，配真正的均衡器**<br>FLAC 和 ALAC 保持无损，网速慢时可选 128、192 或 320 kbps。从 32 Hz 到 16 kHz 的十个频段，适配耳机的 AutoEq 配置，一条可拖动的曲线，15 个预设，ReplayGain。
- **一份能看到后续内容的待播清单**<br>代替封面显示：接着播放、添加到末尾、拖动排序。专辑或播放列表结束后，自动播放会接上相似的歌曲。
- **无缝播放**<br>或 1 到 12 秒的淡入淡出，随机播放，单曲或全部重复，以及在设定时间后或歌曲结束时停止的睡眠定时。
- **服务器上的任何格式**<br>WMA、APE、WavPack、DSD 等由你的服务器转换为 MP3。蜂窝网络可单独设置音质，串流缓存大小由你决定。
- **为你推荐，随你设置**<br>每个混音可单独开关，风格混音使用哪些风格，每个混音 25、50 或 100 首歌。
- **速度和音调**<br>速度可在 0.75× 到 2× 之间调节，音调像唱机一样一次调一个半音。通过 FaceTime 使用 SharePlay，所有人从同一台服务器串流。

### 歌词

- **同步歌词**<br>服务器有逐字时间轴时逐字显示，否则逐行显示。先从你的服务器获取，再从 LRCLIB 获取。轻点一行即可跳转。
- **按时准备好**<br>下一首歌的歌词会在它开始前获取。对于对唱、混音版或其他版本，Aura 会检查歌词是否与正在播放的版本一致。
- **自己动手修正**<br>蓝牙耳机有延迟时可以平移时间轴，每行轻点一次即可为歌曲歌词自行打轴，或者让 Aura 用耳朵打轴：它在 iPhone 上听歌，放好每一行和每个字，即使原本没有时间轴的歌词也可以。如果时间对不上，可以移动一行、所在段落或之后的全部歌词。
- **翻译**<br>可选，显示在每行下方，由 Google 的 Gemini 使用你自己的免费 API 密钥完成。只会发送你点了翻译的那首歌：它的歌词、标题和艺人。

### 你的资料库

- **为你推荐**<br>按时段、心情和风格生成的混音，各有自己的封面，还有 Nonstop，一个把喜欢的、附近的和没听过的歌曲连绵不断混在一起的混音。即时混音可以从任何歌曲或艺人开始一个电台。音乐回顾用十八张幻灯片讲述你的一年，数据来自 ListenBrainz、Last.fm 或这台 iPhone，并附上可分享的卡片和与朋友比较的链接。
- **Radar**<br>你最常听的艺人本月的新发行。服务器上有的完整播放，其余以 30 秒试听播放。
- **全部离线**<br>下载一首歌、一张专辑、一个播放列表或整个资料库，各自使用自己的音质。没有信号时，资料库、搜索和播放照常工作。
- **一个搜索**<br>覆盖歌曲、专辑、艺人和播放列表，容忍拼写错误，在 iPhone 上对整个资料库执行，artist:、album:、genre: 和 year: 一点即用。粘贴其他服务的歌曲链接即可在这里找到它，还可以按音乐的语言筛选歌曲列表。输入一句歌词也能找到对应的歌曲。
- **随你安排的播放列表**<br>网格或列表、筛选、用你的照片做封面、以 文件夹/名称 命名的文件夹、推荐区域，以及添加歌曲、撤销和移除重复项（保留每首歌的第一份）。任何电台都能存为播放列表；更改会同步到你的服务器。
- **评分、Scrobble 和播放列表编辑**<br>会发送到你的服务器，离线时先保存在 iPhone 上，喜爱也一样。保持一个播放列表处于已下载状态：其中的新歌会自动下载。
- **文件夹和智能播放列表**<br>按服务器上的存放方式浏览和播放音乐，还能用规则（风格、艺人、年份、评分、播放次数、喜爱、最近添加）编写播放列表，由 Aura 来填充。收听统计可查看任意一个月或一年。
- **多台服务器**<br>每台都可选设置家庭网络地址和自定义请求头，还能同时使用多个音乐文件夹。可用密码或 OpenSubsonic API 密钥登录。使用自有证书的服务器也能连接。
- **随封面变色的页面**<br>艺人照片上的艺人标志，动态封面，多碟专辑，排序标签，以及保持不变的排序方式。专辑、艺人、播放列表和混音都以铺满屏幕的封面开场。
- **你自己的文件**<br>从“文件”导入歌曲或整个文件夹，没有服务器也可以。

### iPhone 周边

- **iPad**<br>为大屏幕设计，横屏时歌词或待播清单显示在封面旁边，也支持小组件。
- **锁定屏幕、控制中心、灵动岛、AirPlay 和 Google Cast**<br>锁定屏幕上可选 15 秒跳转，以及主屏幕上的正在播放和播放列表小组件。
- **Siri 和快捷指令**<br>按名称播放艺人、专辑、歌曲、播放列表或风格，加入待播、喜爱、跳过。还有供快捷指令使用的 aura:// 链接。
- **iPhone、Mac 和 Apple TV 可以互相播放**<br>只要在同一 Wi-Fi 下：把音乐从一台发送到另一台，在任何一台上控制（播放控制、待播清单、音量），并在第二个迷你播放器中看到另一台设备在播放什么。你的 AirPods 留在正在播放的设备上。
- **分享链接**<br>可在其他服务中打开一首歌。
- **横屏**<br>封面、歌曲和大按钮。滑动切歌，轻点时间可放大，也可以看歌词。
- **随你布置**<br>浅色或深色，任意强调色，标签页和主页区域按你的顺序排列，以及 iPhone Duo 布局。
- **29 种语言**<br>英语、法语、意大利语、西班牙语、加泰罗尼亚语、德语、荷兰语、葡萄牙语（葡萄牙和巴西）、瑞典语、挪威语、丹麦语、芬兰语、波兰语、捷克语、罗马尼亚语、乌克兰语、俄语、希腊语、土耳其语、泰语、日语、韩语、阿拉伯语、希伯来语、印度尼西亚语、越南语和中文（简体和繁体）。

### Aura 2.0

- **页面随封面换色**<br>专辑、艺人、播放列表和合辑都从图片打开，铺满屏幕。
- **没有服务器也能开始**<br>从“文件”导入歌曲或整个文件夹。
- **横屏**<br>封面、歌曲和大按钮，适合放在桌上或车载支架上。
- **凭耳朵校准歌词**<br>移动一行、一段，或之后的全部歌词。
- **全新的 Apple Watch 播放器**<br>歌词和接下来播放的歌，轻扫即达。
- **锁定屏幕上会动的封面**<br>需要 iOS 26。
- **29 种语言**<br>新增阿拉伯语、希伯来语、印尼语和越南语。

### Apple Watch, CarPlay, Mac, Apple TV, iPhone Duo

- **Apple Watch**<br>正在播放、歌词、待播和资料库都在手腕上，用 Digital Crown 调节音量。
- **CarPlay (App Store 版本)**<br>带混音和 Radar 的主页，以封面网格显示的专辑，你的播放列表，从 A 到 Z 的所有艺人， 服务器上的网络电台，已下载标签页和无需连接即可播放的离线播放列表，以及一个按当前歌曲继续播放相似音乐的电台按钮。
- **Mac (macOS 15)**<br>与 iPhone 应用同一套代码。整个资料库在一个带边栏的窗口中；待播是一个可拖动排序的侧边面板， 右键可接着播放、开始电台、评分和下载；全屏歌词；雷达、音乐回顾、下载、均衡器和菜单栏播放器。
- **Apple TV (tvOS 26，已登陆 App Store)**<br>带混音的首页、可排序和筛选的资料库、搜索、专辑和艺人页面，以及铺在模糊封面上的全屏正在播放，歌词随歌曲滚动。五秒不碰遥控器，控制按钮就会淡出，屏幕上只留下封面、歌曲和歌词，歌词可以在电视、iPhone 或 Mac 上调大。
- **iPhone Duo**<br>展开时，正在播放把播放器放在左侧，旁边显示歌词或待播清单。

### App Store, IPA, Mac

|  | App Store | IPA（侧载） | Mac（预览版） |
| --- | --- | --- | --- |
| **运行于** | iPhone、iPad、Apple Watch、CarPlay、Apple TV | iPhone、iPad、Apple Watch | Mac |
| **需要** | iOS 18、iPadOS 18、watchOS 11、tvOS 26 | iOS 18、iPadOS 18、watchOS 11，一个侧载工具 | macOS 15，Apple 芯片或 Intel |
| **CarPlay** | 有 | 无：重新签名会丢失 Apple 的 CarPlay 授权 | – |
| **Get It（通过你自己的 slskd 使用 Soulseek）** | 无 | 需手动开启，设置 → Developer Options | 需手动开启，设置 → Developer |
| **NetEase 歌词时间轴检查** | 无 | 有 | 有 |
| **下载** | [App Store](https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github) | [最新 IPA](https://github.com/adrbn/aura/releases/latest) | [Mac DMG](https://github.com/adrbn/aura/releases/download/v2.0.0-build.676/Aura-mac-2.0.0-build.676.dmg) |

全部免费，无需账户，没有 App 内购买。

**隐私。**Aura 没有账户，没有分析统计，也不向开发者发送任何内容。服务器密码保存在钥匙串中。 它只与你的服务器以及隐私政策中列出的公共服务通信， 隐私政策准确说明了每项服务会收到什么。

**AI 的使用方式。**Aura 是一个人的项目，借助 Anthropic 的编程助手 Claude Code 构建，大部分代码由它根据我的描述编写。 Aura 做什么、长什么样由我决定，我阅读每一处更改，并在自己的 iPhone 上播放自己的资料库来测试各个版本。 每一处更改都在提交历史中，附有说明其内容和原因的信息。

**参与与支持。**错误和功能请求：issues；会有真人阅读。欢迎提交 pull request， 更新日志（英文）说明了改了什么以及为什么。Aura 免费，并将一直免费。如果它值得在你的主屏幕上占一个位置：

</div>
</details>
</div>

<details>
<summary><b>每个人的贡献</b></summary>

感谢那些用反馈和想法塑造了 Aura 的人：

- [willvebert](https://github.com/willvebert)：CarPlay 的按钮和返回导航、Siri 搜索、混音中的风格排除
- [dominak3](https://github.com/dominak3)：自动切换服务器、可自定义的播放器按钮、喜爱歌曲下载、跟随手指滑动的迷你播放器、捷克语，以及大量错误报告
- [eibhei](https://github.com/eibhei)：在小组件和锁定屏幕上收藏正在播放的歌曲
- [vieirabiel](https://github.com/vieirabiel)：AAC 流媒体
- [LuckyRUS38](https://github.com/LuckyRUS38)：在另一台设备上接着播放队列
- [robskaar](https://github.com/robskaar)：Google Cast
- [ofopass](https://github.com/ofopass)：紧凑播放器
- [riemannsum41](https://github.com/riemannsum41)：按专辑显示的经常播放
- [myedibleenso](https://github.com/myedibleenso)：API 密钥登录
- [julihuber0](https://github.com/julihuber0)：CarPlay 中的收藏和多碟专辑，以及转码歌曲重新开始播放的修复
- [Wai Han](https://github.com/waihankan)：滚动时收起的搜索键盘、圆形关闭按钮、修复 Xcode 26.6 下的两处编译错误，以及歌曲行上的下载进度
- [rcky844](https://github.com/rcky844)：支持 iOS 18 和 watchOS 11、小屏幕上的播放栏、编辑模式下的资料库操作
- [AYDJI](https://github.com/AYDJI)：每日发现，以及播放列表小组件
- [joetul](https://github.com/joetul)：资料库和 CarPlay 中的网络电台
- [santiagocento](https://github.com/santiagocento)：音乐文件夹
- [robertoroig](https://github.com/robertoroig)：小尺寸 Apple Watch 的修复，以及点歌曲就能打开其专辑和艺人的正在播放
- [nClarke0101](https://github.com/nClarke0101)：自定义 HTTP 请求头、下载到 Apple Watch
- [DMcWetty](https://github.com/DMcWetty)：同时使用多个音乐文件夹
- [Dedeham](https://github.com/Dedeham)：返回时仍然保留的歌曲筛选
- [iSchack](https://github.com/iSchack)：Apple TV 应用、Mac 上的 AirPlay
- [xkd88](https://github.com/xkd88)：向 Apple TV 和 HomePod 立体声组合进行 AirPlay
- [kingchamakh91-ctrl](https://github.com/kingchamakh91-ctrl)：从“文件”导入歌曲
- [radenman87](https://github.com/radenman87)：横屏滑动切歌
- [starman-jp](https://github.com/starman-jp)：自动播放开关
- [fddsmash](https://github.com/fddsmash)：使用自有证书的服务器
- [bluesimusi](https://github.com/bluesimusi)：Mac 上显示第 500 张之后的专辑，以及 Apple TV 反馈
- [geraud03](https://github.com/geraud03)：Apple TV 播放时不再出现屏幕保护
- [ksharizard](https://github.com/ksharizard)：Apple Watch 的离线播放记录和播放列表下载
- [sx273](https://github.com/sx273)：锁定屏幕上的动态封面，以及艺人页面
- [typowastaken](https://github.com/typowastaken)：更柔和点亮的歌词
- [knitz10](https://github.com/knitz10)：同时下载三首、跟随服务器更新的歌词，以及许多反馈
- [loverlf](https://github.com/loverlf)：减轻需要转码的服务器的负担
- [xndr78](https://github.com/xndr78)：隐藏歌曲列表中的心形图标
- [maximevaillancourt](https://github.com/maximevaillancourt)：Apple TV 遥控器的两处修复
- [giacolees](https://github.com/giacolees)：Mac 上的艺人和专辑链接，以及边栏
- [Anotuas](https://github.com/Anotuas)：艺人、专辑和文件夹的 A–Z 索引，以及与声音同步的锁定屏幕

也感谢每一位在 [Ko-fi](https://ko-fi.com/adrbn) 上请咖啡、让 Aura 持续下去的朋友。

</details>

[GPL-3.0](LICENSE) © 2026 adrbn。你可以在相同许可证下分享和修改 Aura；你分发的修改版本必须在 GPL-3.0 下保持开源。

<details>
<summary><b>鸣谢</b></summary>

- 歌词来自 [LRCLIB](https://lrclib.net)，歌曲制作人员信息来自 [MusicBrainz](https://musicbrainz.org)，封面、艺人照片、Radar、试听和分享链接来自 [Deezer](https://www.deezer.com) 的公开曲库，分享链接也使用 iTunes Search API。
- 可选，需要你自己的密钥：[Google Gemini](https://ai.google.dev) 用于歌词翻译，[Last.fm](https://www.last.fm) 用于收听统计。
- 字体：[Archivo](https://github.com/Omnibus-Type/Archivo) 和 Vavin，均采用 SIL Open Font License 1.1。
- iPhone、Duo、Mac 和 Apple TV 的图片是应用播放开发者自己资料库时的真实截图；手表的图片是应用自己的界面，由 `scripts/watch-screenshots.sh` 绘制。

</details>

<sub>Aura 与 Navidrome、Subsonic 或 Apple 无隶属关系。所有商标归各自所有者所有。</sub>
