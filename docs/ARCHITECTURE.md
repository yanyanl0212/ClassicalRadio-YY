# 架构与工程规范

本文档记录 `ClassicalRadio YY` 的模块职责与核心工程边界，便于后续维护与功能迭代。

## 1. 源码模块划分（`ClassicalRadio/ClassicalRadio/`）

同一个 app target 同时编译 iOS 和 macOS，按目录区分：

| 目录 | 在哪个平台编译 | 放什么 |
| :--- | :--- | :--- |
| `Shared/` | 两边 | 播放、识别、存储，和两边都画的少数界面 |
| `iOS/` | 只有 iOS | iPhone 界面 |
| `macOS/` | 只有 macOS | 第一套 Mac 界面（小窗口） |
| `macOS2/` | 只有 macOS | 第二套 Mac 界面（侧边栏窗口），现在默认用这套 |

平台靠工程文件里每个源文件的 `platformFilter` 区分。两套 Mac 界面都会编译，用哪一套见第 3 节。

### `Shared/` 顶层

| 文件 | 核心职责 |
| :--- | :--- |
| `ClassicalRadioApp.swift` | App 入口、选哪一套 Mac 界面、全局设计色板 `AppTheme` |
| `Models.swift` | 订阅（含自己写的介绍 `summary`）、单集、播放项 `PlaybackItem`、队列与历史、`PlaybackFailure`（播不了的原因）、`TrackTitleParts`、`ResumeTarget`（上次在听）、`SavedVolume`（音量） |
| `SubscriptionStore.swift` | 订阅持久化、预置源初始化、置顶排序、每个电台和播客的介绍与字幕语言 |
| `StationCatalog.swift` | 内置电台和播客的介绍与默认语言 `StationInfo`、后加的 27 个 `laterBuiltIns`、`TEST_STATIONS` 测试电台与测试播客 |
| `SubscriptionEditing.swift` | 两边都画的介绍编辑框和字幕语言选择 |
| `HLSAudioStream.swift` | 按播放速度读取 HLS 电台的音频，供识别和录音使用 |
| `RadioRecorder.swift` | 电台录音，直接保存电台原始音频流；什么时候能开始、停止、删除也在这里 |
| `PodcastAudioCache.swift` | 播客音频文件缓存，超过上限时删最久没用的 |
| `PodcastDownloads.swift` | 单集下载、进度与已下载列表；语音识别要用的音频也从这里下载 |
| `RSSParser.swift` / `TranscriptParser.swift` | 播客 RSS（含节目介绍 `PodcastInfo`）与官方字幕（SRT / VTT / JSON）解析 |
| `EpisodeFavorites.swift` | 收藏单集 |
| `AppBackup.swift` / `AppBackup+Stores.swift` | 备份文件的内容；从各个 store 读出、合并回去，以及两边界面共用的提示语 |
| `Captions.swift` | 字幕页的数据：`CaptionLine`（一句）、`CaptionFollow`（是否跟着播放走）、`CaptionStatus` / `CaptionFailure`（没有字幕时说什么）、`CaptionSyncFix`（太早 / 太迟） |
| `CaptionViews.swift` | 两边都画的字幕部件：一句字幕、状态提示、翻看时中间的虚线 `CaptionBrowseLine` |
| `PodcastEpisodesView.swift` / `AddSubscriptionView.swift` | 单集列表（iPhone 和第一套 Mac 界面用）、单集介绍、播放列表与历史、添加页面 |
| `DeleteConfirmation.swift` | 删除电台或播客前的确认框 |

### `Shared/Player/`：播放

`AudioPlayerManager` 是唯一的播放器（`shared`），界面只读它的 `@Published` 状态、调它的方法。主文件管 `AVPlayer` 的创建和播放、暂停、跳转，其余按职责拆成扩展：

| 文件 | 核心职责 |
| :--- | :--- |
| `+Observation` | 监听 `AVPlayer` 的状态、时间、结束，音频会话与系统事件 |
| `+LiveTrack` | 电台曲目：接 ICY 元数据、过滤台名和广告、写入曲目历史、去 Apple Music 找封面 |
| `+NowPlaying` | 锁屏和控制中心的卡片与按键、当前封面 `currentCover`、播放栏第二行的文字 |
| `+Captions` | 字幕的开关、语言（含认不了的语言）、给界面的 `captionLines` 和 `captionStatus` |
| `+Queue` / `+History` | 播客待播队列；听过的播客、续播位置、上次在听 |
| `+SleepTimer` | 睡眠定时（1~120 分钟） |
| `+PlaybackFailure` | 播放失败时查原因，换成听的人看得懂的话 |
| `StreamMetadataDelegate.swift` | `AVPlayerItemMetadataOutput` 的回调，解析曲目文字 |

### `Shared/Transcription/`：跟着播放识别字幕

`LiveStreamTranscriber` 用 `SFSpeechRecognizer` 把正在放的声音识别成句子，同样按职责拆成扩展：

| 文件 | 核心职责 |
| :--- | :--- |
| `LiveStreamTranscriber.swift` | 状态、开始与停止、每个电台各自的字幕延迟 |
| `+LiveStream` | 电台：取音频流（MP3 / AAC 或 HLS）送去识别 |
| `+Podcast` | 播客：等音频下载好，再决定提前识别还是跟着播放识别 |
| `+LookAhead` | 把 `LookAhead/` 提前识别出的句子接到字幕上 |
| `+Recognition` | 识别任务的创建、42 秒轮换、出错重连 |
| `+Sentences` / `+LiveCaptions` / `+Text` | 断句、电台字幕按延迟排队显示、文字清洗与去重 |
| `StreamAudioDecoder.swift` / `AudioStreamSessionDelegate.swift` | 电台音频流的下载与解码 |
| `SyncedPodcastAudioFeeder.swift` | 按播放位置从播客文件读音频送去识别 |
| `SpeechLanguage.swift` / `TranscriberHealthState.swift` | 支持的语言；识别的状态 |

### `Shared/LookAhead/`：播客字幕提前识别

没有官方字幕的播客，从已下载的音频文件里提前识别，比播放快，所以字幕像官方字幕一样整段出现、能点句跳转。

| 文件 | 核心职责 |
| :--- | :--- |
| `LookAheadSession.swift` | 一集、一种语言的一次识别：一段一段往前识别，结果存盘 |
| `LookAheadPlanner.swift` | 决定下一段识别哪里：开头或跳转后先识别 45 秒，之后每段 10 分钟，播放离已识别的末尾 2 分钟时接下一段 |
| `LookAheadEngine.swift` | 识别引擎的协议，和选哪个引擎 |
| `SpeechAnalyzerLookAheadEngine.swift` | 系统 26 及以上、且这门语言的模型已装在设备上时用 `SpeechAnalyzer`。不会自己去下载模型 |
| `SpeechRecognizerLookAheadEngine.swift` | 其他情况用 `SFSpeechRecognizer`：一次请求不能超过一分钟，所以切成 35~55 秒的小块，在安静处下刀 |
| `LookAheadAudioReader.swift` / `QuietCut.swift` | 从文件任意位置读音频；找安静的地方 |
| `SpeechUtteranceCollector.swift` / `TimedWord.swift` / `LookAheadCueBuilder.swift` | 收集带时间的词，拼成字幕句子 |
| `LookAheadTranscript.swift` / `CoveredRanges.swift` | 已识别的句子，和已识别了哪些时间段 |
| `LookAheadStore.swift` | 存盘：每个「音频地址 + 语言」一个文件 |

### `Shared/Covers/`：封面

| 文件 | 核心职责 |
| :--- | :--- |
| `Cover.swift` | 一样能播的东西的封面：一张图的地址加一个保底色块 |
| `CoverTile.swift` / `CoverTileView.swift` | 没有图时的色块：一种颜色，上面写台名或节目名 |
| `CoverView.swift` | 画封面，两边界面都用 |
| `CoverImageLoader.swift` | 下载图片，缩到 600 像素，存内存和磁盘，30 天没用的删掉 |
| `PodcastCoverStore.swift` | 每个播客在 RSS 里写的封面地址 |
| `VinylRecord.swift` / `RecordSpin.swift` | 电台认出曲子时把专辑封面画成唱片；只在播放时转，点一下可以停转 |

### `Shared/Music/`：曲目

`TrackTitle`（拆曲名）、`AppleMusicCatalog`（去 Apple Music 找、打分）、`AppleMusicWords`（两边界面共用的说法）、`FavoriteTrackStore`（收藏曲目、匹配、加入资料库）、`TrackHistory`（听过的曲目）、`MusicRecognizer`（识曲的入口，还没开通，`isAvailable` 为 `false`）。

### `iOS/`

| 文件 | 核心职责 |
| :--- | :--- |
| `ContentView.swift` | 首页：电台、播客、我的三页，置顶、介绍、添加 |
| `MiniPlayerBar.swift` | 底部小条：正在放什么、播放键、「上次在听」。点一下或往上划打开播放页 |
| `PlayerView.swift` | 全屏播放页：封面或唱片、名字、字幕块、按钮 |
| `PlayerNowPlaying.swift` / `PlayerTrackCard.swift` / `PlayerControls.swift` | 播放页的三部分：名字与曲目或介绍、曲目卡片、按钮与进度条 |
| `CaptionBlock.swift` / `CaptionsPage.swift` / `CaptionList.swift` | 播放页里的两句字幕；全部字幕页；字幕列表 |
| `SleepTimerMenuButton.swift` / `LiveTag.swift` | 睡眠定时；台名后面的 LIVE 标记 |
| `LiveTracksView.swift` / `StationInfoView.swift` / `PodcastInfoView.swift` | 曲目列表、电台介绍、节目介绍 |
| `MineView.swift` | 「我的」功能列表，新功能在 `MineSection` 加一项，并放进 `MineGroup` 的一组 |
| `FavoriteTracksView.swift` / `FavoriteEpisodesList.swift` / `PodcastHistoryList.swift` / `DownloadedEpisodesList.swift` / `RecordingsList.swift` / `AboutView.swift` | 「我的」里的子页面（「听过的曲目」在 `LiveTracksView.swift`） |

### `macOS/`：第一套 Mac 界面

`ContentView.swift`、`MiniPlayerBar.swift`、`LiveSubtitleView.swift`、`FavoritesView.swift`：小窗口（默认 460 × 740）的首页、播放栏、字幕页和收藏页。没有录音、下载和备份。

### `macOS2/`：第二套 Mac 界面

类型名都以 `Mac` 开头。

| 文件 | 核心职责 |
| :--- | :--- |
| `MacWindow.swift` | 窗口：侧边栏、选中的那一页、底部播放条、右侧面板；面板什么时候出现；窗口变窄时哪一列收起 |
| `MacSidebar.swift` / `MacPage.swift` | 侧边栏和它能去的页。加一页：在 `MacPage` 加一个 case，放进一组，在 `MacWindow` 给它一个界面 |
| `MacSubscriptionList.swift` / `MacSubscriptionRow.swift` / `MacSubscriptionInfo.swift` | 电台或播客的列表、一行、介绍气泡。列表有三种样子 `MacSubscriptionLayout`：整行、封面加名字、只有封面 |
| `MacPodcastsPage.swift` | 播客页：播客一列，选中那个的单集一列，并排 |
| `MacEpisodeList.swift` / `MacEpisodeRow.swift` | 一个播客的单集；`MacLoadedFeeds` 在窗口开着时留着读过的单集 |
| `MacFavoriteTracksPage.swift` / `MacMinePages.swift` / `MacTrackHistoryList.swift` | 「我的」五页：收藏曲目、收藏单集、听过的曲目、听过的播客、电台录音 |
| `MacPlayerBar.swift` / `MacTransport.swift` / `MacPlayerTools.swift` / `MacSleepTimerButton.swift` / `MacHeartButton.swift` | 播放条：正在放什么、播放与进度、音量、倍速、定时、录音、投送、字幕和列表按钮 |
| `MacPanel.swift` | 右侧面板显示三样之一：正在播放、字幕、曲目列表（电台）或播放列表（播客） |
| `MacNowPlayingPanel.swift` / `MacTrackCard.swift` / `MacCaptionsPanel.swift` / `MacCaptionList.swift` / `MacQueuePanel.swift` | 面板的内容 |
| `MacCommands.swift` | 菜单栏和快捷键 |
| `MacBackup.swift` | 「文件」菜单里的备份和恢复 |
| `MacLastListenedCard.swift` | 侧边栏底部的「上次在听」 |
| `MacRow.swift` / `MacMetrics.swift` | 共用的列表行；按钮尺寸、面板宽度和窗口变窄的几个宽度 |

右侧面板是窗口里自己的一列，不用系统的 `.inspector`（它在窄窗口里会自己退出去）。`MacWindow` 的 `panel` 默认是 `.nowPlaying`，没有东西在放时不显示；用户关掉后为 `nil`，用户再点一个电台或单集时回到 `.nowPlaying`，不保存到下次启动。宽度是窗口的 30%，限制在 250~330（`MacMetrics.panelWidth`），不能拖。

窗口变窄时不藏东西，按 `MacMetrics` 里的宽度一步步收：

| 窗口宽度 | 变化 |
| :--- | :--- |
| 小于 1000（`sidebarNamesMinWindowWidth`） | 侧边栏只留图标，宽 84 |
| 小于 960（`roomyBarMinWindowWidth`） | 播放条的按钮不带字，音量滑杆收进小喇叭 |
| 小于 820（`podcastNamesMinWindowWidth`） | 播客那一列只留封面，宽 80（平时 200） |

窗口最小 640 × 440。

曲目和单集的列表都用 `MacListRow`：封面、标题、下面一行灰字（`details` 加 `status`）、鼠标指到才出现的按钮。行太窄时灰字整项去掉，`MacRowNarrowing` 决定留哪头：曲目留演奏者，单集留听到哪儿。电台和播客的行用 `MacRowText`。

没有下载：侧边栏没有「缓存播客」，单集行没有下载按钮。字幕需要的音频仍会自动下载到缓存。

## 2. 各部分怎么接在一起

### 播放

界面调用 `AudioPlayerManager` 的 `playLive`、`playEpisode`、`playRecording`。它创建 `AVPlayer`，更新 `currentItem`、`isPlaying` 等状态，界面跟着变。播客的音频已在 `PodcastAudioCache` 里时直接读本地文件。

### 电台曲目和封面

`StreamMetadataDelegate` 收到曲目文字 → `+LiveTrack` 过滤掉台名、广告、新闻提要、以钟点开头的节目表（`TrackTitleParts.isPlayoutLabel`）这类不是曲子的 → 更新 `currentTrackTitle`，写入 `TrackHistoryStore` → 去 `AppleMusicCatalog` 找这首曲子，找到就把专辑封面记进曲目历史。

`currentCover` 由 `+NowPlaying` 的 `updateCover` 算出：电台用认出的专辑封面，没有就用色块；单集用自己的图，没有就用节目的图（`PodcastCoverStore`）；录音用色块。小条、播放页、锁屏、Mac 的播放条和面板都用这一个。

### 字幕

字幕语言在 `startPlayback` 里取（`loadCaptionLanguage`），不靠界面，所以窗口关着时换台也对。`AudioPlayerManager.subscriptions` 由 App 入口设好；第一套 Mac 界面不设，它只有一个全局语言。

内置电台说的语言认不了时，`StationInfo.language` 为 `nil`，`unsupportedLanguage` 写语言的名字（如「丹麦语」）。用户没有另选语言时，打开字幕不开始识别，`captionStatus` 直接说原因。

`toggleCaptions` 决定字幕从哪来：

1. **播客有官方字幕**：`TranscriptParser` 下载并解析，按播放时间找当前句。不用识别。
2. **播客没有官方字幕**：`PodcastDownloadStore` 先把这一集下载到 `PodcastAudioCache`，然后
   - 这门语言能在设备上提前识别：建一个 `LookAheadSession`，字幕整段出现。连续失败 3 次，或第一段就失败，退回下一种。
   - 否则：`SyncedPodcastAudioFeeder` 跟着播放位置送音频，放到哪识别到哪。
3. **电台**：取音频流识别。识别出的句子按这个台的延迟（0~25 秒，默认 10 秒，每个台各记各的；没调过的非 HLS 台，开字幕时按播放器的缓冲量一次，量出的值不保存）排队显示，让字和声音对上。
4. **录音**：跟着播放识别，不提前识别。

界面不关心来源，只读 `captionLines` 和 `captionStatus`。一台设备同时只跑一个识别任务，所以提前识别进行时没有跟着播放的识别。

提前识别的结果存在 `LookAheadStore`，下次打开同一集、同一种语言直接用。存的文件带版本号和音频文件大小，任一个对不上就当没有。设备发烫时暂停开始新的一段。

**没在真机上跑过的**：切小块的 `SpeechRecognizerLookAheadEngine` 这条路，和中文的提前识别。

### 数据存在哪里

| 数据 | 谁管 | 位置 | 上限 |
| :--- | :--- | :--- | :--- |
| 订阅、置顶、字幕语言、自己写的介绍 | `SubscriptionStore` | `UserDefaults` | |
| 音量（静音不存） | `AudioPlayerManager` | `UserDefaults` | |
| 收藏曲目、收藏单集 | `FavoriteTrackStore`、`FavoriteEpisodeStore` | `UserDefaults` | |
| 播客队列、听过的播客、上次听的电台 | `AudioPlayerManager` | `UserDefaults` | 听过的播客 100 条 |
| 每个电台的字幕延迟 | `LiveStreamTranscriber` | `UserDefaults` | |
| 节目介绍、播客封面地址、下载与录音的列表 | `PodcastInfo`、`PodcastCoverStore`、`PodcastDownloadStore`、`RadioRecorder` | `UserDefaults` | |
| 听过的曲目 | `TrackHistoryStore` | `Application Support/TrackHistory.json` | 每个台 100 首 |
| 电台录音 | `RadioRecorder` | `Application Support/Recordings/`，不自动删除 | 单段 3 小时 |
| 播客音频 | `PodcastAudioCache` | `Caches/ClassicalRadioPodcastAudio/` | 500 MB |
| 提前识别的字幕 | `LookAheadStore` | `Caches/ClassicalRadioLookAheadCaptions/` | 20 MB |
| 封面图片 | `CoverImageLoader` | `Caches/ClassicalRadioCovers/` | 30 天没用的删掉 |
| 跟着播放识别的字幕 | `LiveStreamTranscriber` | 只在内存 | 200 条 |

`Caches` 里的东西，系统空间不足时可能被清掉。备份（`AppBackup`）包含订阅（连同自己写的介绍）、收藏曲目、收藏单集、听过的曲目、播客队列、听过的播客；不含音频文件和缓存。恢复只加进没有的，不覆盖；已有的电台或播客没写过介绍时，用备份里的介绍。

## 3. 两套 Mac 界面

`Shared/ClassicalRadioApp.swift` 里按编译条件 `MAC_UI_2` 选：

- 有 `MAC_UI_2`：`macOS2/` 的 `MacWindow`，加菜单栏 `MacCommands`。
- 没有：`macOS/` 的 `ContentView`。

app target 的 Debug 和 Release 配置都在 `SWIFT_ACTIVE_COMPILATION_CONDITIONS` 里设了 `MAC_UI_2`，所以默认是第二套。要用第一套，在 Xcode 的 Build Settings → Active Compilation Conditions 里去掉 `MAC_UI_2`；命令行构建时传 `SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG` 效果相同。

再加一套界面的规矩：

1. 新建一个自己的目录（如 `macOS3/`），文件在工程里登记成只在 macOS 编译，并用 `#if os(macOS)` 包住。
2. 所有 Mac 目录会一起编译，类型名不能和别的目录重名。给这一套一个统一的前缀。
3. 加一个自己的编译条件，在 `ClassicalRadioApp.swift` 里加一个分支。不改别人的分支。
4. 只依赖 `Shared/`，不引用另一套界面目录里的类型。两套都要用的东西挪进 `Shared/`。
5. 不为了自己的界面改 `Shared/` 里已有的行为；需要新行为就加新的，并写测试。

## 4. 纯逻辑和测试

- 不画界面的规则（怎么断句、下一段识别哪里、封面用哪张、备份怎么合并、录音什么时候能停）写在 `Shared/`，界面只负责显示。这样两个平台、几套界面用的是同一条规则。
- 测试在 `ClassicalRadio/ClassicalRadioTests/`，共 170 个，在 macOS 上跑：

  ```bash
  cd ClassicalRadio
  xcodebuild -project ClassicalRadio.xcodeproj -scheme ClassicalRadio \
    -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test
  ```

- 测试 target 不依赖 app，而是把要测的 `Shared/` 源文件直接编进自己。所以被测的文件不能依赖没编进测试 target 的类型。
- 工程文件不会自动收录新文件。新加一个源文件，要手动在 `project.pbxproj` 里登记：文件引用、所在的组、app target 的 Sources（界面文件带上平台过滤）；要测的 `Shared/` 文件再加进测试 target 的 Sources。
- 测试里用到 `UserDefaults` 的 store 都从初始化参数传入，测试用 `MemoryDefaults`（只在内存），不碰真实数据。
- 编译时加上 `TEST_STATIONS`，会多出几个测试电台和测试播客，正常编译看不到。

## 5. 怎么发版

只发 Mac 版。iPhone 版不提供安装包，要用 Xcode 自己装（见 [iOS 安装指南](iOS安装指南.md)）。

1. 推一个 `polish-v*` 的 tag（如 `polish-v0.1.0`）。
2. `.github/workflows/release.yml` 在 macOS 机器上跑测试，再构建 Release 版：
   - 用 ad-hoc 签名（`CODE_SIGN_IDENTITY=-`），不需要苹果开发者账号，沙盒照常生效。**没有经过苹果公证**，用户第一次打开要在系统设置里放行。
   - App 名字改成 `ClassicalRadio YM`，bundle id 改成 `com.classicalradio.ym`。这两样只在构建时改，仓库里的 `Info.plist` 和工程设置不变。这样它能和从 `main` 构建的 App 并排安装，数据互不相干。
   - 版本号取 tag 里 `polish-v` 后面的部分。
3. 打成 `ClassicalRadio-YM-mac-v….zip`，建一个**草稿** GitHub Release，带上安装说明。
4. 人看过之后手动发布。

`polish-v0.1.0` 是在本机按同样的步骤手动构建、上传的，因为当时没有 macOS 的 runner 接这个任务。

## 6. 配色作用域规范（`AppTheme`）

- **专属色仅限列表主界面**：
  - 电台列表：晴空蓝 `#3B82C4`（选中行底色 `#EFF6FC`）
  - 播客列表：暖珊瑚红 `#E86A5A`（选中行底色 `#FDF2F0`）
- **播放与详情统一共通色**：
  - 播放栏、播放页、字幕、睡眠定时、投送统一使用**深海蓝灰 `#2B3A55`**（浅灰白卡片底 `#F8FAFC` + 描边 `#E2E8F0`）。
- **状态驱动语义色**：
  - 心形收藏按钮：未收藏为 `#2B3A55`，已收藏切换为柔和红 `#E05A5A`。
- 每种颜色都有深色模式的一版，定义在 `AppTheme` 里。第二套 Mac 界面的侧边栏、列表、菜单用系统自带的样式和颜色。

## 7. 核心工程红线（迭代时勿破坏）

1. **曲目元数据与字幕管线解耦**：`AVPlayerItemMetadataOutput`（`advanceIntervalForDelegateInvocation = 0`）收到 ICY 曲目信息后直接在主线程更新播放栏与曲目历史，绝不经过语音字幕的延迟队列。曲目历史和字幕是两份数据，互不写入。
2. **macOS 本地调试需带签名构建**：命令行构建 macOS 版时使用 `CODE_SIGN_IDENTITY=-` 本地签名（勿传 `CODE_SIGNING_ALLOWED=NO`），确保沙盒 `UserDefaults` 容器与语音识别 TCC 权限弹窗正常工作。只跑测试时可以不签名。
3. **录音只在播放时进行**：停止播放后 iOS 会让 App 休眠，所以暂停、换台时必须同时停止并保存录音。
4. **下载列表以文件为准**：缓存上限和系统都可能删掉音频文件，显示前要用 `refresh()` 去掉文件已不在的单集。
5. **一台设备同时只跑一个识别任务**：提前识别进行时不开跟着播放的识别；`LookAheadSession` 开始新的一段前，先等上一段结束或取消。
6. **提前识别不下载模型、不整集识别**：只识别播放位置往后的内容，模型没装就退回跟着播放识别。
