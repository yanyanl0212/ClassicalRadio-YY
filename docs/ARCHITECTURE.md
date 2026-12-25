# 架构与工程规范

本文档记录 `ClassicalRadio YY` 的模块职责与核心工程边界，便于后续维护与功能迭代。

## 1. 源码模块划分（`ClassicalRadio/ClassicalRadio/`）

同一个 app target 同时编译 iOS 和 macOS，按目录区分：`Shared/` 两边共用，`iOS/` 和 `macOS/` 各自只在对应平台编译（工程里的 `platformFilter`）。改 iPhone 界面不会影响 Mac。

### `Shared/`：播放、识别、存储

| 文件 | 核心职责 |
| :--- | :--- |
| `ClassicalRadioApp.swift` | App 入口、窗口尺寸与全局设计色板 `AppTheme` |
| `Models.swift` | 订阅、单集、播放项、队列与历史数据结构 |
| `SubscriptionStore.swift` | 订阅持久化（`UserDefaults`）、预置源初始化、星标排序、每个电台的字幕语言 |
| `StationCatalog.swift` | 内置电台的介绍与默认语言、`TEST_STATIONS` 测试电台与测试播客 |
| `AudioPlayerManager.swift` | `AVPlayer` 播放核心、ICY 元数据、后台/锁屏控制、睡眠定时、播客队列与续播 |
| `LiveStreamTranscriber.swift` | `Speech` 实时语音识别、句子级防抖、电台延迟补偿 |
| `HLSAudioStream.swift` | 按播放速度读取 HLS 电台的音频，供识别和录音使用 |
| `RadioRecorder.swift` | 电台录音，直接保存电台原始音频流 |
| `PodcastAudioCache.swift` | 播客音频文件缓存，超过上限时删最久没用的 |
| `PodcastDownloads.swift` | 单集下载、进度与已下载列表；语音识别要用的音频也从这里下载 |
| `TranscriptParser.swift` / `RSSParser.swift` | 官方字幕（SRT / VTT / JSON）与播客 RSS 解析 |
| `Music/` | 和曲子有关的都在这：`TrackTitle`（拆曲名）、`AppleMusicCatalog`（去 Apple Music 找、打分）、`FavoriteTrackStore`（收藏曲目、加入资料库）、`TrackHistory`（听过的曲目） |
| `EpisodeFavorites.swift` | 收藏单集 |
| `AppBackup.swift` | 备份文件的内容。各个 store 的 `restore` 负责合并，不覆盖 |
| `PodcastEpisodesView.swift` / `AddSubscriptionView.swift` | 两边共用的单集列表、播放列表与添加页面 |

### `iOS/`

| 文件 | 核心职责 |
| :--- | :--- |
| `ContentView.swift` | 首页：电台、播客、我的三个标签，续听抽屉 |
| `MiniPlayerBar.swift` | 底部播放栏、小字幕卡片、原地展开的介绍与曲目、录音按钮 |
| `LiveSubtitleView.swift` / `LiveTracksView.swift` / `StationInfoView.swift` | 完整字幕页、曲目页、电台介绍 |
| `MineView.swift` | 「我的」功能列表，新功能在 `MineSection` 加一项，并放进 `MineGroup` 的一组 |
| `PodcastHistoryList.swift` / `AboutView.swift` | 听过的播客；关于、备份和恢复、写邮件 |
| `FavoriteTracksView.swift` / `FavoriteEpisodesList.swift` / `DownloadedEpisodesList.swift` / `RecordingsList.swift` | 「我的」里的子页面（「听过的曲目」在 `LiveTracksView.swift`） |
| `DeleteConfirmation.swift` | 删除前的确认弹窗 |

### `macOS/`

`ContentView.swift`、`MiniPlayerBar.swift`、`LiveSubtitleView.swift`、`FavoritesView.swift`：Mac 版的首页、播放栏、字幕页和收藏页。

### 数据存在哪里

| 数据 | 位置 | 上限 |
| :--- | :--- | :--- |
| 订阅、收藏、播放记录、下载与录音列表 | `UserDefaults` | 播放记录 100 条 |
| 播客音频 | `Caches`，系统空间不足时可能清掉 | 500 MB |
| 电台录音 | `Application Support`，不自动删除 | 单段 3 小时 |
| 识别出的字幕 | 只在内存 | 200 条 |

## 2. 配色作用域规范（`AppTheme`）

- **专属色仅限列表主界面**：
  - 电台列表：晴空蓝 `#3B82C4`（选中行底色 `#EFF6FC`）
  - 播客列表：暖珊瑚红 `#E86A5A`（选中行底色 `#FDF2F0`）
- **播放与详情统一共通色**：
  - 底部播放栏、小型字幕条、睡眠定时、投送、电台/播客字幕详情窗口统一使用**深海蓝灰 `#2B3A55`**（浅灰白卡片底 `#F8FAFC` + 描边 `#E2E8F0`）。
- **状态驱动语义色**：
  - 心形收藏按钮：未收藏为 `#2B3A55`，已收藏切换为柔和红 `#E05A5A`。

## 3. 核心工程红线（迭代时勿破坏）

1. **曲目元数据与字幕管线解耦**：`AVPlayerItemMetadataOutput`（`advanceIntervalForDelegateInvocation = 0`）收到 ICY 曲目信息后直接在主线程更新播放栏与 `trackHistory`，绝不经过语音字幕的延迟队列。
2. **历史与介绍状态隔离**：电台「字幕历史」与「曲目历史」分属独立数组；播客「单集介绍」使用独立状态叠加展示，不清空或打断实时转写与滚动位置。
3. **macOS 本地调试需带签名构建**：命令行构建 macOS 版时使用 `CODE_SIGN_IDENTITY=-` 本地签名（勿传 `CODE_SIGNING_ALLOWED=NO`），确保沙盒 `UserDefaults` 容器与语音识别 TCC 权限弹窗正常工作。
4. **录音只在播放时进行**：停止播放后 iOS 会让 App 休眠，所以暂停、换台时必须同时停止并保存录音。
5. **下载列表以文件为准**：缓存上限和 iOS 都可能删掉音频文件，显示前要用 `refresh()` 去掉文件已不在的单集。
