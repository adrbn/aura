<p align="center"><img src="docs/assets/readme/2-0.svg" width="100%" align="top" alt="Aura 2.0"></p>

<div align="center">

<img src="docs/assets/icon.png" width="72" height="72" alt="Aura 앱 아이콘">

# Aura

**내 음악 서버를 iPhone, iPad, Apple Watch, Mac, Apple TV에서.** Navidrome과 Subsonic을 위한 네이티브 플레이어예요.
무손실 스트리밍, 단어마다 밝아지는 가사, 실제로 듣는 음악으로 만드는 믹스, 그리고 보관함 전체를 오프라인으로.

<a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github"><img src="docs/assets/badge-appstore-en.svg" alt="App Store에서 다운로드" height="48"></a>&nbsp;&nbsp;
<a href="https://ko-fi.com/adrbn"><img src="docs/assets/kofi-support.png" alt="Ko-fi에서 후원하기" height="48"></a>
<br><br>
<a href="https://github.com/adrbn/aura/releases/latest"><img src="docs/assets/btn-download.svg" alt="IPA 다운로드" height="40"></a>&nbsp;
<a href="https://github.com/adrbn/aura/releases/tag/v2.0.0-build.679"><img src="docs/assets/btn-mac.svg" alt="Mac용 다운로드" height="40"></a>
<br>
<a href="#주요-기능"><img src="docs/assets/btn-features.svg" alt="기능" height="40"></a>&nbsp;
<a href="#소스에서-빌드"><img src="docs/assets/btn-source.svg" alt="소스에서 빌드" height="40"></a>

<sub><a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github">App Store에서</a> <b>Aura: Navidrome Music Player</b>(으)로 제공 · 무료 오픈 소스 · 서버가 있어도, 없어도</sub>
<br>
<sub>iOS 18 · iPadOS 18 · watchOS 11 · tvOS 26 · macOS 15 · <a href="https://www.navidrome.org/apps/">navidrome.org</a> · <a href="CHANGELOG.md">Changelog</a> · <a href="LICENSE">GPL-3.0</a></sub>

[English](README.md) · [Français](README.fr.md) · [Español](README.es.md) · [Deutsch](README.de.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [日本語](README.ja.md) · [简体中文](README.zh-Hans.md) · 한국어 · [Русский](README.ru.md)

</div>

<p><img src="docs/assets/readme/columns.svg" width="100%" align="top" alt="나란히 놓인 Aura의 네 페이지. 플레이리스트, 앨범, 레이더가 각각 커버의 색으로 물들어 있음"></p>

<p>
<a name="주요-기능"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/intro-phone.svg"><img src="docs/assets/readme/ko/intro.svg" width="100%" align="top" alt="Aura는 내가 가진 음악을 재생해요. iPhone이나 iPad의 파일 앱에서 곡을 가져오면 서버 없이도 들을 수 있어요. Navidrome이나 Subsonic API를 지원하는 서버에 연결하면 보관함이 iPhone, iPad, Apple Watch, CarPlay, Mac, Apple TV에 들어와요. 원래 음질 그대로 스트리밍하고, 가사는 곡에 맞춰 흐르고, 실제로 재생한 곡으로 믹스를 만들고, Radar가 내 아티스트의 신보를 알려 주며, 다운로드한 것은 신호가 없어도 그대로 남아 있어요. Aura는 플레이어이지 음악 서비스가 아니에요. 내 파일을 재생하거나, 직접 소유하거나 접근 권한이 있는 Navidrome 또는 Subsonic 호환 서버의 보관함을 재생해요. 음악을 호스팅하거나 제공하거나 대신 찾아 주지 않아요."></picture>
<a name="모든-기능"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/section-1-phone.svg"><img src="docs/assets/readme/ko/section-1.svg" width="100%" align="top" alt="앨범은 커버로 열립니다. 화면 끝에서 끝까지, 페이지 전체가 커버의 색으로 물듭니다. 아트워크 색으로 물드는 페이지. 아티스트 사진 위의 아티스트 로고, 움직이는 커버, 여러 디스크 앨범, 정렬 태그, 그리고 그대로 유지되는 정렬. 앨범, 아티스트, 플레이리스트, 믹스는 화면을 가득 채운 커버로 열립니다. 하나의 검색. 곡, 앨범, 아티스트, 재생목록을 오타까지 감안해 찾아요. 검색은 iPhone에서 보관함 전체를 대상으로 실행되고, artist:, album:, genre:, year:를 한 번의 탭으로 쓸 수 있어요. 다른 서비스의 곡 링크를 붙여 넣으면 여기서 찾아 주고, 곡 목록을 음악의 언어로 필터링할 수 있어요. 가사 한 줄로도 곡을 찾아요. 폴더와 스마트 재생목록. 서버에 저장된 그대로 음악을 둘러보고 재생하고, 규칙(장르, 아티스트, 연도, 평점, 재생 횟수, 즐겨찾기, 최근 추가)으로 재생목록을 쓰면 Aura가 채워요. 감상 통계는 어떤 달이나 해든 볼 수 있어요."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/section-2-phone.svg"><img src="docs/assets/readme/ko/section-2.svg" width="100%" align="top" alt="내 서버에서 무손실로. 원본 FLAC과 ALAC 파일을 Navidrome이나 Subsonic 서버에서 그대로 재생합니다. 무손실, 제대로 된 이퀄라이저까지. FLAC과 ALAC은 무손실 그대로, 느린 회선에서는 128, 192, 320kbps. 32Hz부터 16kHz까지 10개 밴드, 헤드폰에 맞춘 AutoEq 프로필, 드래그하는 곡선 하나, 프리셋 15개, ReplayGain. 앞으로 나올 곡이 보이는 대기열. 아트워크 자리에: 다음에 재생, 맨 끝에 추가, 드래그로 순서 변경. 앨범이나 재생목록이 끝나면 자동 재생이 비슷한 곡으로 이어 가요. 끊김 없는 재생. 또는 1초에서 12초의 크로스페이드, 셔플, 한 곡 반복과 전체 반복, 정한 시간이 지나거나 곡이 끝나면 멈추는 취침 타이머. 서버에 있는 모든 형식. WMA, APE, WavPack, DSD 등은 서버가 MP3로 변환해요. 셀룰러용 음질을 따로 정할 수 있고, 스트림 캐시는 정한 크기까지 사용해요. 속도와 음높이. 속도는 0.75×에서 2×까지, 음높이는 턴테이블처럼 반음씩. FaceTime으로 SharePlay를 하면 모두가 같은 서버에서 스트리밍해요. 여러 서버. 각각 선택적인 홈 네트워크 주소와 사용자 지정 헤더로 쓸 수 있고, 여러 음악 폴더를 동시에 사용할 수 있어요. 비밀번호나 OpenSubsonic API 키로 로그인할 수 있어요. 자체 인증서를 쓰는 서버도 지원합니다."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/no-server-phone.svg"><img src="docs/assets/readme/ko/no-server.svg" width="100%" align="top" alt="서버가 없나요? 괜찮아요. 파일 앱에서 노래나 폴더를 통째로 가져와 바로 들으세요. Navidrome이나 Subsonic 서버는 원할 때 추가하면 돼요."></picture>
<img src="docs/assets/readme/wing.svg" width="100%" align="top" alt="where did the sun go, goldian">
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/section-3-phone.svg"><img src="docs/assets/readme/ko/section-3.svg" width="100%" align="top" alt="플레이리스트도, 내 사진으로. 정렬하고 필터링하세요. 폴더를 가져오면 서버 없이도 들을 수 있습니다. 내 방식대로 재생목록. 그리드 또는 목록, 필터, 내 사진으로 만든 커버, 폴더/이름 형식의 폴더, 추천 섹션과 곡 추가, 실행 취소, 그리고 곡마다 첫 번째 사본만 남기는 중복 항목 제거. 어떤 라디오든 재생목록으로 저장할 수 있고, 변경 사항은 서버로 가요. 평점, 스크로블, 재생목록 편집. 서버로 전송되고, 오프라인일 때는 iPhone에서 기다려요. 즐겨찾기도 마찬가지예요. 재생목록을 다운로드된 상태로 두면 새로 추가된 곡도 알아서 다운로드돼요. 내 파일. 파일 앱에서 곡이나 폴더를 통째로 가져올 수 있고, 서버가 없어도 됩니다. 전부 오프라인으로. 곡, 앨범, 재생목록 또는 보관함 전체를 각각 원하는 음질로 다운로드하세요. 신호가 없어도 보관함, 검색, 재생이 계속 작동해요."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/section-4-phone.svg"><img src="docs/assets/readme/ko/section-4.svg" width="100%" align="top" alt="매일 새로운 믹스. ‘오늘의 발견’이 서른 곡을 골라 줍니다. Made For You. 시간대, 분위기, 장르별 믹스마다 고유한 커버가 있고, 좋아요한 곡, 가까이에서 들은 곡, 아직 안 들은 곡을 끝없이 이어 주는 믹스 Nonstop도 있어요. 인스턴트 믹스는 어떤 곡이나 아티스트에서든 라디오를 시작해요. Wrapped는 나의 한 해를 18장의 슬라이드로 보여 주고, ListenBrainz, Last.fm 또는 이 iPhone의 기록으로 만들어요. 공유할 카드와 친구와 비교하는 링크도 있어요. Made For You를 내 방식대로. 믹스별 켜기·끄기, 장르 믹스에 쓸 장르, 믹스당 25, 50, 100곡."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/section-5-phone.svg"><img src="docs/assets/readme/ko/section-5.svg" width="100%" align="top" alt="레이더가 아티스트를 따라갑니다. 자주 듣는 아티스트의 새 앨범과 곡이 한곳에 모입니다. Radar. 가장 많이 듣는 아티스트의 이번 달 신보. 서버에 있는 곡은 전체를, 나머지는 30초 미리 듣기로 재생해요."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/section-6-phone.svg"><img src="docs/assets/readme/ko/section-6.svg" width="100%" align="top" alt="노래에 맞춰 흐르는 가사. 단어별로 또는 줄별로, 각 줄 아래에 번역도 볼 수 있습니다. 곡에 맞춘 가사. 서버에 단어별 타이밍이 있으면 단어 단위로, 없으면 줄 단위로. 먼저 내 서버에서, 그다음 LRCLIB에서 가져와요. 줄을 탭하면 그 부분으로 이동해요. 제때 준비. 다음 곡의 가사는 곡이 시작되기 전에 가져와요. 듀엣, 리믹스, 다른 버전이라면 Aura가 재생 중인 버전과 맞는지 확인해요. 직접 고칠 수 있어요. 블루투스 헤드폰이 늦으면 타이밍을 옮기고, 한 줄에 한 번 탭해서 곡의 가사 타이밍을 직접 맞추거나, Aura가 귀로 맞추게 할 수도 있어요. iPhone에서 곡을 듣고 각 줄과 각 단어를 배치하며, 타이밍이 없던 가사도 맞춰요. 어긋나면 한 줄, 그 절, 또는 그 뒤 전체를 옮길 수 있습니다. 번역. 선택 사항이고, 각 줄 아래에 표시되며, 내 무료 API 키로 Google의 Gemini가 번역해요. 번역을 탭한 곡만 전송되고, 그 곡의 가사, 제목, 아티스트만 보내요."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/section-7-phone.svg"><img src="docs/assets/readme/ko/section-7.svg" width="100%" align="top" alt="iPhone 주변. Siri, 잠금 화면, 가로 모드, 그리고 다른 기기까지. Siri와 단축어. 아티스트, 앨범, 곡, 재생목록, 장르를 이름으로 재생하고, 대기열에 추가하고, 좋아요를 누르고, 건너뛰어요. 단축어용 aura:// 링크도 있어요. 잠금 화면, 제어 센터, Dynamic Island, AirPlay, Google Cast. 원하면 잠금 화면에서 15초 건너뛰기, 그리고 홈 화면용 지금 재생 중 위젯과 재생목록 위젯. iPhone, Mac, Apple TV는 서로에게 재생해요. 같은 Wi-Fi에서 한 기기의 음악을 다른 기기로 보내고, 어느 기기에서든 제어하고(재생 제어, 대기열, 음량), 다른 기기에서 재생 중인 곡을 두 번째 미니 플레이어에서 확인하세요. AirPods는 재생 중인 기기에 그대로 연결돼 있어요. iPad. 큰 화면에 맞춘 레이아웃으로, 가로 모드에서는 가사나 대기열을 아트워크 옆에 보여 주고, 위젯도 지원해요. 가로 화면. 커버, 곡, 큰 조작 버튼. 밀어서 곡을 바꾸고, 시간을 탭해 크게 보거나 가사를 읽을 수 있습니다. 원하는 대로 배치. 밝음 또는 어두움, 원하는 강조 색상, 탭과 홈 섹션을 원하는 순서로, iPhone Duo 레이아웃. 공유 링크. 다른 서비스에서 곡을 열 수 있어요. 29개 언어. 영어, 프랑스어, 이탈리아어, 스페인어, 카탈루냐어, 독일어, 네덜란드어, 포르투갈어(포르투갈 및 브라질), 스웨덴어, 노르웨이어, 덴마크어, 핀란드어, 폴란드어, 체코어, 루마니아어, 우크라이나어, 러시아어, 그리스어, 튀르키예어, 태국어, 일본어, 한국어, 아랍어, 히브리어, 인도네시아어, 베트남어, 중국어(간체 및 번체)."></picture>
<a name="20의-새로운-기능"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/new-phone.svg"><img src="docs/assets/readme/ko/new.svg" width="100%" align="top" alt="2.0의 새로운 기능. 커버의 색으로 물드는 페이지. 앨범, 아티스트, 플레이리스트, 믹스가 이미지로 화면 가득 열립니다. 서버 없이 시작하기. ‘파일’ 앱에서 노래나 폴더를 통째로 가져오세요. 가로 모드. 커버와 노래, 큰 버튼. 책상 위나 차량 거치대에 좋습니다. 귀로 맞추는 가사. 한 줄, 그 절, 또는 그 뒤 전체를 옮길 수 있습니다. 새로운 Apple Watch 플레이어. 가사와 다음 곡은 한 번만 쓸어 넘기면 됩니다. 잠금 화면에서 움직이는 커버. iOS 26에서 볼 수 있습니다. 29개 언어. 아랍어, 히브리어, 인도네시아어, 베트남어가 새로 추가되었습니다."></picture>
<img src="docs/assets/readme/trio.svg" width="100%" align="top" alt="Discovery, Daft Punk. Palaces, Flume. sunset, goldian.">
<a name="모든-기기에서"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/watch-phone.svg"><img src="docs/assets/readme/ko/watch.svg" width="100%" align="top" alt="모든 기기에서. Apple Watch. 지금 재생 중, 가사, 다음 재생, 보관함을 손목에서, 음량은 Digital Crown으로. CarPlay, App Store 빌드. 믹스와 Radar가 있는 홈, 커버 그리드로 보이는 앨범, 내 재생목록, A부터 Z까지 모든 아티스트, 서버의 인터넷 라디오 방송국, 다운로드됨 탭과 연결 없이도 재생되는 오프라인 재생목록, 그리고 곡에 이어 비슷한 음악을 틀어 주는 라디오 버튼."></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/watch-phone.svg"><img src="docs/assets/readme/watch.svg" width="100%" align="top" alt="Apple Watch"></picture>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/mac-phone.svg"><img src="docs/assets/readme/ko/mac.svg" width="100%" align="top" alt="Mac. macOS 15. iPhone 앱과 같은 코드로 만들었어요. 사이드바가 있는 창 하나에 보관함 전체가 들어 있어요. 다음 재생은 드래그로 순서를 바꾸는 사이드 패널이고, 오른쪽 클릭으로 다음에 재생, 라디오 시작, 평점, 다운로드를 할 수 있어요. 전체 화면 가사, Radar, Wrapped, 다운로드, 이퀄라이저, 메뉴 막대 플레이어도 있어요."></picture>
<img src="docs/assets/readme/mac.svg" width="100%" align="top" alt="Mac">
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/tv-phone.svg"><img src="docs/assets/readme/ko/tv.svg" width="100%" align="top" alt="Apple TV. tvOS 26, App Store에서. 믹스가 있는 홈, 정렬과 필터가 있는 보관함, 검색, 앨범과 아티스트 페이지, 그리고 흐린 앨범 커버 위에 전체 화면으로 뜨는 지금 재생 중. 가사는 노래에 맞춰 흘러가요. 리모컨을 5초 동안 만지지 않으면 컨트롤이 사라지고 커버, 노래, 가사만 남고, 가사는 TV, iPhone, Mac에서 더 크게 설정할 수 있어요."></picture>
<img src="docs/assets/readme/tv.svg" width="100%" align="top" alt="Apple TV">
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/duo-phone.svg"><img src="docs/assets/readme/ko/duo.svg" width="100%" align="top" alt="iPhone Duo. 펼치면 지금 재생 중이 플레이어를 왼쪽에 두고 옆에 가사나 대기열을 보여 줘요."></picture>
<img src="docs/assets/readme/duo.svg" width="100%" align="top" alt="iPhone Duo">
<a name="aura-받기"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/get-phone.svg"><img src="docs/assets/readme/ko/get.svg" width="100%" align="top" alt="Aura 받기. 모두 무료이고, 계정도 앱 내 구입도 없어요."></picture>
<a href="https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&amp;mt=8&amp;ct=github"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/get-app-store-phone.svg"><img src="docs/assets/readme/ko/get-app-store.svg" width="100%" align="top" alt="App Store. App Store. 지원 기기. iPhone, iPad, Apple Watch, CarPlay, Apple TV. 요구 사항. iOS 18, iPadOS 18, watchOS 11, tvOS 26. CarPlay. 지원. Get It(내 slskd를 통한 Soulseek). 미지원. NetEase 가사 타이밍 확인."></picture></a>
<a href="https://github.com/adrbn/aura/releases/latest"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/get-ipa-phone.svg"><img src="docs/assets/readme/ko/get-ipa.svg" width="100%" align="top" alt="최신 IPA. IPA(사이드로드). 지원 기기. iPhone, iPad, Apple Watch. 요구 사항. iOS 18, iPadOS 18, watchOS 11, 사이드로드 도구. CarPlay. 미지원: 재서명하면 Apple의 CarPlay 권한이 빠져요. Get It(내 slskd를 통한 Soulseek). 선택 사용, 설정 → Developer Options. NetEase 가사 타이밍 확인. 지원."></picture></a>
<a href="https://github.com/adrbn/aura/releases/download/v2.0.0-build.679/Aura-mac-2.0.0-build.679.dmg"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/get-mac-phone.svg"><img src="docs/assets/readme/ko/get-mac.svg" width="100%" align="top" alt="Mac DMG. Mac(미리 보기). 지원 기기. Mac. 요구 사항. macOS 15, Apple 실리콘 또는 Intel. Get It(내 slskd를 통한 Soulseek). 선택 사용, 설정 → Developer. NetEase 가사 타이밍 확인. 지원."></picture></a>
</p>

iOS 15~17을 쓰고 있다면 [rcky844](https://github.com/rcky844) 님이 구형 기기용 비공식 빌드를 관리합니다: [ancient-ios-support](https://github.com/rcky844/aura/tree/ancient-ios-support).

라이브러리를 스트리밍하려면 [Navidrome](https://www.navidrome.org) 서버나 Subsonic API 1.16.1을 지원하는 서버가 필요해요
(OpenSubsonic 확장을 제공하면 사용해요). 아직 서버가 없다면 Navidrome의 공개 데모를 써 보세요:
`https://demo.navidrome.org`, 사용자 `demo`, 암호 `demo`.

<details>
<summary><b>IPA 설치하기</b></summary>

1. iPhone에 사이드로드 도구를 설치하세요: [AltStore](https://altstore.io), [SideStore](https://sidestore.io) 또는 Feather.
2. [최신 릴리스](https://github.com/adrbn/aura/releases/latest)에서 `Aura-v<version>-build.<number>.ipa`를 다운로드하세요. 릴리스마다 SHA-256 체크섬이 적혀 있어요.
3. 사이드로드 도구에서 IPA를 열고 설치하세요.
4. 처음 실행하면 iOS가 앱을 차단해요. **설정 → 일반 → VPN 및 기기 관리**에서 개발자 프로필을 신뢰하세요.
5. Aura를 열고 서버 주소, 사용자 이름, 암호를 입력하세요.

이전에 사이드로드한 버전 위에 새 IPA를 설치해도 서버, 암호, 다운로드, 고정 항목은 그대로 남아요. 무료 Apple 계정으로는
서명이 7일 뒤 만료되어 사이드로드 도구로 갱신해야 해요. 이는 iOS의 제한이지 Aura의 제한이 아니에요.

</details>

<details>
<summary><b>Mac 앱 설치하기</b></summary>

1. [Mac 릴리스](https://github.com/adrbn/aura/releases/tag/v2.0.0-build.679)(SHA-256 체크섬 포함)에서 [`Aura-mac-2.0.0-build.679.dmg`](https://github.com/adrbn/aura/releases/download/v2.0.0-build.679/Aura-mac-2.0.0-build.679.dmg)를 다운로드해 여세요.
2. **Aura**를 **응용 프로그램**으로 드래그하세요.
3. Aura를 여세요. 앱은 Developer ID로 서명되고 Apple의 공증을 받았기 때문에 다른 앱처럼 열려요.
4. 서버 주소, 사용자 이름, 암호를 입력하세요.

Mac 앱은 미리 보기 버전이에요. 매일 테스트하는 것은 iPhone 앱이에요.

</details>

<details>
<summary><b>Get It과 NetEase 확인이 하는 일</b></summary>

**Get It**은 보관함에 없는 것을 가져와요. Radar의 신보, 검색의 Deezer 결과, 일부만 가진 앨범의 빠진 곡(하나씩, 또는
모두 받기로), 지금 재생 중에서 미리 듣기에 누른 하트 등이에요. Aura는 내 [slskd](https://github.com/slskd/slskd)를 통해 Soulseek에서 릴리스를 찾아
다운로드하고, 서버가 추가할 때까지 기다리며, 각 단계를 화면에 보여 줘요. 다른 사람의 서버를 거치는 것은 없어요.
권리가 있는 음악만 다운로드하세요.

**NetEase 확인**은 제목, 아티스트, 길이를 기준으로 정확한 녹음에 맞춘 가사를 NetEase 카탈로그에 요청해요.
가사 소스는 리믹스를 원곡의 타이밍으로 등록해 두는 경우가 많기 때문이에요.

사이드로드 빌드는 Radar에서 SoulSync 관심 목록을 따라가고, 직접 타이밍을 맞춘 가사를 File Browser를 통해 `.lrc`
파일로 서버에 쓸 수도 있어요.

</details>

<a name="소스에서-빌드"></a>

<details>
<summary><b>소스에서 빌드</b>: <b>클론, 서명, 스킴 선택</b></summary>

```bash
git clone https://github.com/adrbn/aura
cd aura
open Aura/Aura.xcodeproj
```

- Xcode 26 이상(App Store 아카이브는 Xcode 27로 만들어요).
- Signing & Capabilities에서 내 팀을 선택하고, 프로젝트 수준의 빌드 설정 `AURA_BUNDLE_BASE`를 내가 소유한 번들 식별자로 지정하세요. 위젯, Watch 앱, Mac 타깃은 여기서 각자의 식별자를 만들어요.
- 스킴과 구성:
  - **Aura**(`Debug`, `Release`): Get It과 NetEase 확인이 포함된 사이드로드 빌드.
  - **Aura-AppStore**(`Release-AppStore`): `APPSTORE_BUILD` 플래그로 빌드되어 사이드로드 전용 기능이 컴파일에서 빠져요.
  - **Aura-mac**: Mac 앱이에요.
  - **Aura-tv**: Apple TV 앱이에요.
- CarPlay에는 내 팀에 Apple의 `carplay-audio` 권한이 필요해요.
- `scripts/watch-screenshots.sh`는 Watch나 시뮬레이터 없이 Mac에서 Watch 앱 화면을 그려요.

글꼴(Vavin과 Archivo, 둘 다 SIL OFL 1.1)은 저장소에 들어 있어서, 새로 클론해도 아무것도 추가하지 않고 빌드돼요.

이 페이지의 그림은 [`docs/assets/make_svgs.py`](docs/assets/make_svgs.py)(Python, 표준 라이브러리만 사용)로 만들어요.
`python3 docs/assets/make_svgs.py && python3 docs/assets/make_pages.py`를 실행하면 `docs/assets/readme-src/`에 작게 보관한 실제 캡처로 모든 SVG를 다시 만들어요.

</details>

<p>
<a name="개인정보-보호"></a><a href="https://aura.adrbn.dev/privacy.html"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/privacy-phone.svg"><img src="docs/assets/readme/ko/privacy.svg" width="100%" align="top" alt="개인정보 보호. Aura에는 계정도 분석도 없고, 개발자에게 아무것도 보내지 않아요. 서버 암호는 키체인에 보관돼요. Aura는 내 서버, 그리고 개인정보 처리방침에 나열된 공개 서비스와만 통신하며, 처리방침에는 각 서비스가 무엇을 받는지 정확히 적혀 있어요."></picture></a>
<a name="ai-활용-방식"></a><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/ai-phone.svg"><img src="docs/assets/readme/ko/ai.svg" width="100%" align="top" alt="AI 활용 방식. Aura는 한 사람이 만드는 프로젝트로, Anthropic의 코딩 어시스턴트인 Claude Code로 만들었고, 코드 대부분은 제 설명을 바탕으로 Claude Code가 작성했어요. Aura가 무엇을 하고 어떻게 보일지는 제가 정했고, 변경 사항을 읽고, 제 iPhone에서 제 보관함을 재생하며 빌드를 테스트했어요. 모든 변경은 커밋 기록에 있고, 무엇을 왜 바꿨는지 메시지에 적혀 있어요."></picture>
<a name="기여와-후원"></a><a href="https://github.com/adrbn/aura/issues"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/support-phone.svg"><img src="docs/assets/readme/ko/support.svg" width="100%" align="top" alt="기여와 후원. 버그와 기능 요청: issues. 사람이 직접 읽어요. 풀 리퀘스트도 환영하며, 변경 기록(영어)에 무엇이 왜 바뀌었는지 적혀 있어요. Aura는 무료이고, 앞으로도 무료예요. 홈 화면에 둘 만하다고 느끼셨다면:"></picture></a>
<a href="https://ko-fi.com/adrbn"><picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/tip-phone.svg"><img src="docs/assets/readme/ko/tip.svg" width="100%" align="top" alt="Ko-fi에서 커피 한 잔 사 주기. 저장소에 별을 눌러 주시면 다른 사람들도 찾기 쉬워져요."></picture></a>
<picture><source media="(max-width: 600px)" srcset="docs/assets/readme/ko/thanks-phone.svg"><img src="docs/assets/readme/ko/thanks.svg" width="100%" align="top" alt="감사의 말: willvebert, dominak3, nClarke0101, DMcWetty, Dedeham, iSchack, xkd88, eibhei, vieirabiel, LuckyRUS38, robskaar, ofopass, riemannsum41, myedibleenso, julihuber0, kingchamakh91-ctrl, radenman87, starman-jp, fddsmash, bluesimusi, geraud03, ksharizard, sx273, typowastaken, knitz10, loverlf, xndr78, Wai Han, rcky844, AYDJI, joetul, santiagocento, robertoroig, maximevaillancourt, giacolees, Anotuas"></picture>
</p>

<div align="center">
<details>
<summary><img src="docs/assets/readme/ko/read.svg" alt="전체 내용을 텍스트로 읽기" height="44" align="middle"></summary>
<div align="left">
<br>

Aura는 내가 가진 음악을 재생해요. iPhone이나 iPad의 파일 앱에서 곡을 가져오면 서버 없이도 들을 수 있어요. Navidrome이나 Subsonic API를 지원하는 서버에 연결하면 보관함이 iPhone, iPad, Apple Watch, CarPlay, Mac, Apple TV에 들어와요. 원래 음질 그대로 스트리밍하고, 가사는 곡에 맞춰 흐르고, 실제로 재생한 곡으로 믹스를 만들고, Radar가 내 아티스트의 신보를 알려 주며, 다운로드한 것은 신호가 없어도 그대로 남아 있어요.

> Aura는 플레이어이지 음악 서비스가 아니에요. 내 파일을 재생하거나, 직접 소유하거나 접근 권한이 있는 Navidrome 또는 Subsonic 호환 서버의 보관함을 재생해요. 음악을 호스팅하거나 제공하거나 대신 찾아 주지 않아요.

### 듣기

- **무손실, 제대로 된 이퀄라이저까지**<br>FLAC과 ALAC은 무손실 그대로, 느린 회선에서는 128, 192, 320kbps. 32Hz부터 16kHz까지 10개 밴드, 헤드폰에 맞춘 AutoEq 프로필, 드래그하는 곡선 하나, 프리셋 15개, ReplayGain.
- **앞으로 나올 곡이 보이는 대기열**<br>아트워크 자리에: 다음에 재생, 맨 끝에 추가, 드래그로 순서 변경. 앨범이나 재생목록이 끝나면 자동 재생이 비슷한 곡으로 이어 가요.
- **끊김 없는 재생**<br>또는 1초에서 12초의 크로스페이드, 셔플, 한 곡 반복과 전체 반복, 정한 시간이 지나거나 곡이 끝나면 멈추는 취침 타이머.
- **서버에 있는 모든 형식**<br>WMA, APE, WavPack, DSD 등은 서버가 MP3로 변환해요. 셀룰러용 음질을 따로 정할 수 있고, 스트림 캐시는 정한 크기까지 사용해요.
- **Made For You를 내 방식대로**<br>믹스별 켜기·끄기, 장르 믹스에 쓸 장르, 믹스당 25, 50, 100곡.
- **속도와 음높이**<br>속도는 0.75×에서 2×까지, 음높이는 턴테이블처럼 반음씩. FaceTime으로 SharePlay를 하면 모두가 같은 서버에서 스트리밍해요.

### 가사

- **곡에 맞춘 가사**<br>서버에 단어별 타이밍이 있으면 단어 단위로, 없으면 줄 단위로. 먼저 내 서버에서, 그다음 LRCLIB에서 가져와요. 줄을 탭하면 그 부분으로 이동해요.
- **제때 준비**<br>다음 곡의 가사는 곡이 시작되기 전에 가져와요. 듀엣, 리믹스, 다른 버전이라면 Aura가 재생 중인 버전과 맞는지 확인해요.
- **직접 고칠 수 있어요**<br>블루투스 헤드폰이 늦으면 타이밍을 옮기고, 한 줄에 한 번 탭해서 곡의 가사 타이밍을 직접 맞추거나, Aura가 귀로 맞추게 할 수도 있어요. iPhone에서 곡을 듣고 각 줄과 각 단어를 배치하며, 타이밍이 없던 가사도 맞춰요. 어긋나면 한 줄, 그 절, 또는 그 뒤 전체를 옮길 수 있습니다.
- **번역**<br>선택 사항이고, 각 줄 아래에 표시되며, 내 무료 API 키로 Google의 Gemini가 번역해요. 번역을 탭한 곡만 전송되고, 그 곡의 가사, 제목, 아티스트만 보내요.

### 보관함

- **Made For You**<br>시간대, 분위기, 장르별 믹스마다 고유한 커버가 있고, 좋아요한 곡, 가까이에서 들은 곡, 아직 안 들은 곡을 끝없이 이어 주는 믹스 Nonstop도 있어요. 인스턴트 믹스는 어떤 곡이나 아티스트에서든 라디오를 시작해요. Wrapped는 나의 한 해를 18장의 슬라이드로 보여 주고, ListenBrainz, Last.fm 또는 이 iPhone의 기록으로 만들어요. 공유할 카드와 친구와 비교하는 링크도 있어요.
- **Radar**<br>가장 많이 듣는 아티스트의 이번 달 신보. 서버에 있는 곡은 전체를, 나머지는 30초 미리 듣기로 재생해요.
- **전부 오프라인으로**<br>곡, 앨범, 재생목록 또는 보관함 전체를 각각 원하는 음질로 다운로드하세요. 신호가 없어도 보관함, 검색, 재생이 계속 작동해요.
- **하나의 검색**<br>곡, 앨범, 아티스트, 재생목록을 오타까지 감안해 찾아요. 검색은 iPhone에서 보관함 전체를 대상으로 실행되고, artist:, album:, genre:, year:를 한 번의 탭으로 쓸 수 있어요. 다른 서비스의 곡 링크를 붙여 넣으면 여기서 찾아 주고, 곡 목록을 음악의 언어로 필터링할 수 있어요. 가사 한 줄로도 곡을 찾아요.
- **내 방식대로 재생목록**<br>그리드 또는 목록, 필터, 내 사진으로 만든 커버, 폴더/이름 형식의 폴더, 추천 섹션과 곡 추가, 실행 취소, 그리고 곡마다 첫 번째 사본만 남기는 중복 항목 제거. 어떤 라디오든 재생목록으로 저장할 수 있고, 변경 사항은 서버로 가요.
- **평점, 스크로블, 재생목록 편집**<br>서버로 전송되고, 오프라인일 때는 iPhone에서 기다려요. 즐겨찾기도 마찬가지예요. 재생목록을 다운로드된 상태로 두면 새로 추가된 곡도 알아서 다운로드돼요.
- **폴더와 스마트 재생목록**<br>서버에 저장된 그대로 음악을 둘러보고 재생하고, 규칙(장르, 아티스트, 연도, 평점, 재생 횟수, 즐겨찾기, 최근 추가)으로 재생목록을 쓰면 Aura가 채워요. 감상 통계는 어떤 달이나 해든 볼 수 있어요.
- **여러 서버**<br>각각 선택적인 홈 네트워크 주소와 사용자 지정 헤더로 쓸 수 있고, 여러 음악 폴더를 동시에 사용할 수 있어요. 비밀번호나 OpenSubsonic API 키로 로그인할 수 있어요. 자체 인증서를 쓰는 서버도 지원합니다.
- **아트워크 색으로 물드는 페이지**<br>아티스트 사진 위의 아티스트 로고, 움직이는 커버, 여러 디스크 앨범, 정렬 태그, 그리고 그대로 유지되는 정렬. 앨범, 아티스트, 플레이리스트, 믹스는 화면을 가득 채운 커버로 열립니다.
- **내 파일**<br>파일 앱에서 곡이나 폴더를 통째로 가져올 수 있고, 서버가 없어도 됩니다.

### iPhone 주변

- **iPad**<br>큰 화면에 맞춘 레이아웃으로, 가로 모드에서는 가사나 대기열을 아트워크 옆에 보여 주고, 위젯도 지원해요.
- **잠금 화면, 제어 센터, Dynamic Island, AirPlay, Google Cast**<br>원하면 잠금 화면에서 15초 건너뛰기, 그리고 홈 화면용 지금 재생 중 위젯과 재생목록 위젯.
- **Siri와 단축어**<br>아티스트, 앨범, 곡, 재생목록, 장르를 이름으로 재생하고, 대기열에 추가하고, 좋아요를 누르고, 건너뛰어요. 단축어용 aura:// 링크도 있어요.
- **iPhone, Mac, Apple TV는 서로에게 재생해요**<br>같은 Wi-Fi에서 한 기기의 음악을 다른 기기로 보내고, 어느 기기에서든 제어하고(재생 제어, 대기열, 음량), 다른 기기에서 재생 중인 곡을 두 번째 미니 플레이어에서 확인하세요. AirPods는 재생 중인 기기에 그대로 연결돼 있어요.
- **공유 링크**<br>다른 서비스에서 곡을 열 수 있어요.
- **가로 화면**<br>커버, 곡, 큰 조작 버튼. 밀어서 곡을 바꾸고, 시간을 탭해 크게 보거나 가사를 읽을 수 있습니다.
- **원하는 대로 배치**<br>밝음 또는 어두움, 원하는 강조 색상, 탭과 홈 섹션을 원하는 순서로, iPhone Duo 레이아웃.
- **29개 언어**<br>영어, 프랑스어, 이탈리아어, 스페인어, 카탈루냐어, 독일어, 네덜란드어, 포르투갈어(포르투갈 및 브라질), 스웨덴어, 노르웨이어, 덴마크어, 핀란드어, 폴란드어, 체코어, 루마니아어, 우크라이나어, 러시아어, 그리스어, 튀르키예어, 태국어, 일본어, 한국어, 아랍어, 히브리어, 인도네시아어, 베트남어, 중국어(간체 및 번체).

### Aura 2.0

- **커버의 색으로 물드는 페이지**<br>앨범, 아티스트, 플레이리스트, 믹스가 이미지로 화면 가득 열립니다.
- **서버 없이 시작하기**<br>‘파일’ 앱에서 노래나 폴더를 통째로 가져오세요.
- **가로 모드**<br>커버와 노래, 큰 버튼. 책상 위나 차량 거치대에 좋습니다.
- **귀로 맞추는 가사**<br>한 줄, 그 절, 또는 그 뒤 전체를 옮길 수 있습니다.
- **새로운 Apple Watch 플레이어**<br>가사와 다음 곡은 한 번만 쓸어 넘기면 됩니다.
- **잠금 화면에서 움직이는 커버**<br>iOS 26에서 볼 수 있습니다.
- **29개 언어**<br>아랍어, 히브리어, 인도네시아어, 베트남어가 새로 추가되었습니다.

### Apple Watch, CarPlay, Mac, Apple TV, iPhone Duo

- **Apple Watch**<br>지금 재생 중, 가사, 다음 재생, 보관함을 손목에서, 음량은 Digital Crown으로.
- **CarPlay (App Store 빌드)**<br>믹스와 Radar가 있는 홈, 커버 그리드로 보이는 앨범, 내 재생목록, A부터 Z까지 모든 아티스트, 서버의 인터넷 라디오 방송국, 다운로드됨 탭과 연결 없이도 재생되는 오프라인 재생목록, 그리고 곡에 이어 비슷한 음악을 틀어 주는 라디오 버튼.
- **Mac (macOS 15)**<br>iPhone 앱과 같은 코드로 만들었어요. 사이드바가 있는 창 하나에 보관함 전체가 들어 있어요. 다음 재생은 드래그로 순서를 바꾸는 사이드 패널이고, 오른쪽 클릭으로 다음에 재생, 라디오 시작, 평점, 다운로드를 할 수 있어요. 전체 화면 가사, Radar, Wrapped, 다운로드, 이퀄라이저, 메뉴 막대 플레이어도 있어요.
- **Apple TV (tvOS 26, App Store에서)**<br>믹스가 있는 홈, 정렬과 필터가 있는 보관함, 검색, 앨범과 아티스트 페이지, 그리고 흐린 앨범 커버 위에 전체 화면으로 뜨는 지금 재생 중. 가사는 노래에 맞춰 흘러가요. 리모컨을 5초 동안 만지지 않으면 컨트롤이 사라지고 커버, 노래, 가사만 남고, 가사는 TV, iPhone, Mac에서 더 크게 설정할 수 있어요.
- **iPhone Duo**<br>펼치면 지금 재생 중이 플레이어를 왼쪽에 두고 옆에 가사나 대기열을 보여 줘요.

### App Store, IPA, Mac

|  | App Store | IPA(사이드로드) | Mac(미리 보기) |
| --- | --- | --- | --- |
| **지원 기기** | iPhone, iPad, Apple Watch, CarPlay, Apple TV | iPhone, iPad, Apple Watch | Mac |
| **요구 사항** | iOS 18, iPadOS 18, watchOS 11, tvOS 26 | iOS 18, iPadOS 18, watchOS 11, 사이드로드 도구 | macOS 15, Apple 실리콘 또는 Intel |
| **CarPlay** | 지원 | 미지원: 재서명하면 Apple의 CarPlay 권한이 빠져요 | – |
| **Get It(내 slskd를 통한 Soulseek)** | 미지원 | 선택 사용, 설정 → Developer Options | 선택 사용, 설정 → Developer |
| **NetEase 가사 타이밍 확인** | 미지원 | 지원 | 지원 |
| **다운로드** | [App Store](https://apps.apple.com/app/apple-store/id6818241470?pt=129146420&mt=8&ct=github) | [최신 IPA](https://github.com/adrbn/aura/releases/latest) | [Mac DMG](https://github.com/adrbn/aura/releases/download/v2.0.0-build.679/Aura-mac-2.0.0-build.679.dmg) |

모두 무료이고, 계정도 앱 내 구입도 없어요.

**개인정보 보호.** Aura에는 계정도 분석도 없고, 개발자에게 아무것도 보내지 않아요. 서버 암호는 키체인에 보관돼요. Aura는 내 서버, 그리고 개인정보 처리방침에 나열된 공개 서비스와만 통신하며, 처리방침에는 각 서비스가 무엇을 받는지 정확히 적혀 있어요.

**AI 활용 방식.** Aura는 한 사람이 만드는 프로젝트로, Anthropic의 코딩 어시스턴트인 Claude Code로 만들었고, 코드 대부분은 제 설명을 바탕으로 Claude Code가 작성했어요. Aura가 무엇을 하고 어떻게 보일지는 제가 정했고, 변경 사항을 읽고, 제 iPhone에서 제 보관함을 재생하며 빌드를 테스트했어요. 모든 변경은 커밋 기록에 있고, 무엇을 왜 바꿨는지 메시지에 적혀 있어요.

**기여와 후원.** 버그와 기능 요청: issues. 사람이 직접 읽어요. 풀 리퀘스트도 환영하며, 변경 기록(영어)에 무엇이 왜 바뀌었는지 적혀 있어요. Aura는 무료이고, 앞으로도 무료예요. 홈 화면에 둘 만하다고 느끼셨다면:

</div>
</details>
</div>

<details>
<summary><b>누가 무엇을 했는지</b></summary>

보고와 아이디어로 Aura를 만들어 준 분들께:

- [willvebert](https://github.com/willvebert): CarPlay의 버튼과 뒤로 가기 탐색, Siri 검색, 믹스의 장르 제외
- [dominak3](https://github.com/dominak3): 자동 서버 전환, 사용자 지정 플레이어 버튼, 즐겨찾기 다운로드, 스와이프를 따라오는 미니 플레이어, 체코어, 그리고 많은 버그 보고
- [eibhei](https://github.com/eibhei): 위젯과 잠금 화면에서 재생 중인 곡을 즐겨찾기
- [vieirabiel](https://github.com/vieirabiel): AAC 스트리밍
- [LuckyRUS38](https://github.com/LuckyRUS38): 다른 기기에서 대기열 이어 듣기
- [robskaar](https://github.com/robskaar): Google Cast
- [ofopass](https://github.com/ofopass): 컴팩트 플레이어
- [riemannsum41](https://github.com/riemannsum41): 자주 재생한 항목의 앨범 보기
- [myedibleenso](https://github.com/myedibleenso): API 키 로그인
- [julihuber0](https://github.com/julihuber0): CarPlay의 즐겨찾기와 여러 디스크 앨범, 트랜스코딩된 곡이 다시 시작되던 문제 수정
- [Wai Han](https://github.com/waihankan): 스크롤하면 사라지는 검색 키보드, 둥근 닫기 버튼, Xcode 26.6의 컴파일 오류 두 개 수정, 곡 목록의 다운로드 진행률
- [rcky844](https://github.com/rcky844): iOS 18 및 watchOS 11 지원, 작은 화면의 플레이어 막대, 편집 모드의 보관함 동작
- [AYDJI](https://github.com/AYDJI): 오늘의 발견, 재생목록 위젯
- [joetul](https://github.com/joetul): 보관함과 CarPlay의 인터넷 라디오
- [santiagocento](https://github.com/santiagocento): 음악 폴더
- [robertoroig](https://github.com/robertoroig): 작은 Apple Watch를 위한 수정, 그리고 곡을 누르면 앨범과 아티스트가 열리는 지금 재생 중
- [nClarke0101](https://github.com/nClarke0101): 사용자 지정 HTTP 헤더, Apple Watch로 다운로드
- [DMcWetty](https://github.com/DMcWetty): 여러 음악 폴더 동시 사용
- [Dedeham](https://github.com/Dedeham): 돌아와도 유지되는 곡 필터
- [iSchack](https://github.com/iSchack): Apple TV 앱, Mac의 AirPlay
- [xkd88](https://github.com/xkd88): Apple TV와 HomePod 스테레오 쌍으로의 AirPlay
- [kingchamakh91-ctrl](https://github.com/kingchamakh91-ctrl): 파일 앱에서 곡 가져오기
- [radenman87](https://github.com/radenman87): 가로 화면에서 밀어서 곡 바꾸기
- [starman-jp](https://github.com/starman-jp): 자동 재생 스위치
- [fddsmash](https://github.com/fddsmash): 자체 인증서를 쓰는 서버
- [bluesimusi](https://github.com/bluesimusi): Mac에서 500장이 넘는 앨범 표시, Apple TV 제보
- [geraud03](https://github.com/geraud03): 음악이 재생되는 동안 Apple TV 화면 보호기가 켜지지 않도록
- [ksharizard](https://github.com/ksharizard): Apple Watch의 오프라인 재생 기록과 플레이리스트 다운로드
- [sx273](https://github.com/sx273): 잠금 화면의 움직이는 커버, 아티스트 페이지
- [typowastaken](https://github.com/typowastaken): 더 부드럽게 밝아지는 가사
- [knitz10](https://github.com/knitz10): 동시에 세 곡 다운로드, 서버 변경을 따라가는 가사, 많은 제보
- [loverlf](https://github.com/loverlf): 곡을 변환하는 서버의 부담 줄이기
- [xndr78](https://github.com/xndr78): 노래 목록의 하트 숨기기
- [maximevaillancourt](https://github.com/maximevaillancourt): Apple TV 리모컨 수정 두 건
- [giacolees](https://github.com/giacolees): Mac의 아티스트와 앨범 링크, 사이드바
- [Anotuas](https://github.com/Anotuas): 아티스트, 앨범, 폴더의 A–Z 색인과 소리를 따라가는 잠금 화면

그리고 [Ko-fi](https://ko-fi.com/adrbn)에서 커피로 Aura를 지탱해 주는 모든 분께.

</details>

[GPL-3.0](LICENSE) © 2026 adrbn. 같은 라이선스로 Aura를 공유하고 수정할 수 있어요. 수정한 버전을 배포한다면
GPL-3.0으로 공개 상태를 유지해야 해요.

<details>
<summary><b>크레딧</b></summary>

- 가사는 [LRCLIB](https://lrclib.net), 곡 크레딧은 [MusicBrainz](https://musicbrainz.org), 커버, 아티스트 사진, Radar, 미리 듣기, 공유 링크는 [Deezer](https://www.deezer.com)의 공개 카탈로그, 공유 링크에는 iTunes Search API도 사용해요.
- 선택 사항(내 키 사용): 가사 번역에 [Google Gemini](https://ai.google.dev), 감상 통계에 [Last.fm](https://www.last.fm).
- 글꼴: [Archivo](https://github.com/Omnibus-Type/Archivo)와 Vavin, 둘 다 SIL Open Font License 1.1.
- iPhone, Duo, Mac, Apple TV 이미지는 개발자 본인의 보관함을 재생하는 앱의 실제 캡처이고, Watch 이미지는 앱의 화면을 `scripts/watch-screenshots.sh`로 그린 거예요.

</details>

<sub>Aura는 Navidrome, Subsonic, Apple과 제휴 관계가 없어요. 모든 상표는 각 소유자에게 있어요.</sub>
