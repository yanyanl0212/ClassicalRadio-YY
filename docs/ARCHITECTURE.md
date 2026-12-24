# 架构与工程规范

本文档记录 `ClassicalRadio YY` 的模块职责与核心工程边界，便于后续维护与功能迭代。

## 1. 源码模块划分（`ClassicalRadio/ClassicalRadio/`）

| 文件 | 核心职责 |
| :--- | :--- |
| `ClassicalRadioApp.swift` | App 入口、窗口尺寸与全局设计色板 `AppTheme` |
| `Models.swift` | 电台/播客订阅模型、单集模型、队列与历史数据结构 |
| `SubscriptionStore.swift` | 本地订阅持久化（`UserDefaults`）与预置电台/播客幂等初始化 |
| `AudioPlayerManager.swift` | `AVPlayer` 播放核心、ICY 元数据实时监听、后台/锁屏控制、睡眠定时、播客 FIFO 队列连播 |
| `ContentView.swift` | 电台与播客双 Tab 主界面、工具栏与右下角悬浮添加入口 |
| `AddSubscriptionView.swift` | 新增电台流或播客 RSS / Apple Podcasts 链接表单 |
| `PodcastEpisodesView.swift` | 播客分集列表、待播列表（队列编辑/重排）与播放历史视图 |
| `MiniPlayerBar.swift` | 底部常驻迷你播放栏、迷你字幕条、AirPlay 音频投送按钮 (`AVRoutePickerView`) |
| `LiveStreamTranscriber.swift` | `Speech` 框架实时语音识别、句子级防抖、电台延迟补偿队列与权限检测 |
| `TranscriptParser.swift` | 播客 `<podcast:transcript>` 官方字幕（SRT / VTT / JSON）解析 |
| `RSSParser.swift` | 播客 XML 解析与 Apple Podcasts 链接自动转换 |
| `LiveSubtitleView.swift` | 电台「实时字幕与曲目」弹窗、播客「字幕与详情」弹窗及独立「单集介绍」面板 |
| `TrackFavorites.swift` / `FavoritesView.swift` | 电台曲目本地收藏、古典乐曲名清洗打分与 Apple Music 匹配跳转 |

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
