# ClassicalRadio YY

极简、无广告、零第三方依赖的古典音乐直播电台与播客客户端，原生支持 **iOS 17+** 与 **macOS 14+**。

![功能全景图](docs/assets/app-map.png)

## 核心功能

- **双源播放**：支持 24 小时直播电台流（MP3 / AAC / HLS `.m3u8`）与标准 RSS / Apple Podcasts 播客订阅。
- **实时曲目与历史**：基于 `AVPlayerItemMetadataOutput` 零延迟解析电台 ICY 曲目元数据，独立保存曲目历史。
- **智能字幕与单集详情**：
  - 播客优先同步 `<podcast:transcript>` 官方时间轴字幕（SRT / VTT / JSON），支持点句跳转；无官方字幕时可切换设备端实时语音转写。
  - 直播电台支持英、中、德、法语实时口播转写、延迟微调补偿，且「字幕历史」与「曲目历史」独立分页、「单集介绍」与字幕状态互不干扰。
- **曲目收藏与 Apple Music 联动**：一键本地收藏电台曲目，智能清洗古典乐曲名并跳转 Apple Music 匹配或换词重搜。
- **离线与录音（iPhone）**：播客单集可下载，缓存上限 500 MB；电台可录音，都在「我的」里管理。
- **完整收听体验**：后台音频播放、锁屏媒体控制、睡眠定时（iPhone 可选 1~120 分钟，Mac 为 15 / 30 / 60 分钟）、AirPlay 音频投送、播客 FIFO 待播队列与播放历史。

## 技术栈

100% Apple 原生框架，**零第三方依赖**：
`SwiftUI` · `AVFoundation` · `AVKit` · `MediaPlayer` · `Speech` · `MusicKit` · `XMLParser`

## 快速开始

- **macOS 预览**：用 Xcode 打开 `ClassicalRadio/ClassicalRadio.xcodeproj`，顶部目标设备选 **My Mac**，按 `⌘ + R` 运行。
- **安装到 iPhone（免费 Apple ID）**：请查看图文教程 👉 **[iOS 安装与真机调试指南](docs/iOS安装指南.md)**。

## 项目结构与文档

```text
.
├── README.md                 # 项目概览与快速开始
├── CHANGELOG.md              # 版本更新记录
├── LICENSE                   # MIT 开源协议
├── docs/
│   ├── iOS安装指南.md         # Xcode 登录 Apple ID 与真机安装看图指南
│   ├── app-map.html          # 功能全景图，下载后用浏览器打开
│   ├── design/               # 每一轮改动的草图，和对应的提交
│   └── ARCHITECTURE.md       # 模块职责、配色规范与核心工程约定
└── ClassicalRadio/           # Xcode 工程与全部 Swift 源码
```

## License

[MIT](LICENSE)
