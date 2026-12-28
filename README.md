# ClassicalRadio YY

极简、无广告、零第三方依赖的古典音乐直播电台与播客客户端，原生支持 **iOS 17+** 与 **macOS 14+**。

## 核心功能

### iPhone 和 Mac 都有

- **电台和播客**：24 小时直播电台（MP3 / AAC / HLS `.m3u8`），标准 RSS / Apple Podcasts 播客。自带一批古典音乐电台和播客，也可以自己加。常听的可以置顶。
- **正在放什么**：电台发来曲目时，台名下面写着曲名。在 Apple Music 里找到这首曲子时，封面换成专辑封面，画成一张转动的唱片。听过的曲目自动记下，每个台最多 100 首。
- **收藏**：电台的曲目和播客的单集都能点红心收藏。收藏的曲目会自动去 Apple Music 找，找到了可以直接跳过去。
- **字幕**：
  - 播客自带字幕时直接用，整篇都在，可以从任意一句开始播。
  - 播客没有字幕时，在设备上识别。先下载这一集，再提前识别后面的内容，识别过的会存下来，下次不用重来。
  - 电台的主持人说话时实时识别。字和声音对不上，可以点「字幕太早」「字幕太迟」或「自动」，每个台各记各的。
  - 识别支持英语（英 / 美）、中文、德语、法语，一次只能识别一种。
- **接着听**：播客从上次停下的地方继续。换去听别的之后，有一处「上次在听」可以一下回去。
- **电台录音**：听电台时可以录下来，一段最长 3 小时，不会自动删除。暂停或换台时自动保存。
- **其他**：睡眠定时 1~120 分钟、播放倍速 0.5~2 倍、播客待播列表、AirPlay 投送、系统的播放卡片和媒体键、备份和恢复（订阅、收藏、听过的、播客待播列表）。

### 只有 iPhone 有

- **下载单集**：没网也能听。最多占 500 MB，满了自动删最久没听的。
- 「我的 → 关于和反馈」：写邮件反馈。

### 只有 Mac 有

- 一个窗口里同时看：左边侧边栏，中间列表，底部播放条，右边面板（正在播放、字幕、曲目列表或播放列表）。
- 菜单栏里有常用功能和快捷键：空格播放 / 暂停，`⌘1`~`⌘7` 换页，`⌘N` 添加电台，`⌘R` 刷新单集列表，`⇧⌘←` / `⇧⌘→` 快退 / 快进 15 秒。
- 备份和恢复在菜单栏「文件」里。

### 现在还做不到的

- Mac 版不能下载单集。
- 识曲还没开通：按钮是灰的，点了只会说明原因。
- Mac 版的安装包没有经过苹果公证，第一次打开要手动放行（见下面）。
- iPhone 版没有安装包，要用 Xcode 和 Apple ID 自己装。
- 播客字幕的提前识别有两处还没在真机上试过：中文；以及系统 26 以前、或系统没装这门语言的识别模型时走的那条路。

## 功能全景图

iPhone 和 Mac 各自怎么用、能做什么。网页版在 [docs/功能全景图.html](docs/功能全景图.html)（下载后用浏览器打开）。

![功能全景图](docs/assets/功能全景图.png)

## 安装 Mac 版

1. 到本仓库的 **Releases** 页，下载 `ClassicalRadio-YM-mac-….zip`。适用于 macOS 14 及以上。
2. 双击 zip 解开，把 **ClassicalRadio YM** 拖进「应用程序」。
3. 第一次打开会被系统拦住：先点「完成」，再打开 **系统设置 → 隐私与安全性**，往下找到「已阻止 ClassicalRadio YM」，点 **仍要打开**。之后正常双击就行。
4. 想用字幕，要先打开听写：**系统设置 → 键盘 → 听写**。不开也能正常听电台和播客。

## 安装到 iPhone

需要一台装了 Xcode 的 Mac 和一个 Apple ID（免费的就行）。请看图文教程 👉 **[iOS 安装与真机调试指南](docs/iOS安装指南.md)**。

## 自己构建 Mac 版

用 Xcode 打开 `ClassicalRadio/ClassicalRadio.xcodeproj`，顶部目标设备选 **My Mac**，按 `⌘ + R` 运行。

仓库里有两套 Mac 界面：

| | 样子 | 怎么运行 |
| :--- | :--- | :--- |
| 第二套（默认） | 侧边栏 + 列表 + 底部播放条 + 右边面板的普通窗口 | 直接运行 |
| 第一套 | 放在桌面一角的小窗口 | 点左侧蓝色工程名 → **ClassicalRadio** target → **Build Settings**，搜 `Active Compilation Conditions`，把 Debug 和 Release 里的 `MAC_UI_2` 删掉，再运行 |

第一套没有录音、备份，睡眠定时是 15 / 30 / 60 分钟。

## 运行测试

在 Xcode 里目标设备选 **My Mac**，按 `⌘ + U`。或者在终端：

```bash
cd ClassicalRadio
xcodebuild -project ClassicalRadio.xcodeproj -scheme ClassicalRadio \
  -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test
```

共 159 个测试，几秒钟跑完。

## 技术栈

100% Apple 原生框架，**零第三方依赖**：
`SwiftUI` · `AVFoundation` · `AVKit` · `MediaPlayer` · `Speech` · `MusicKit` · `XMLParser`

## 项目结构与文档

```text
.
├── README.md                 # 项目概览与快速开始
├── CHANGELOG.md              # 版本更新记录
├── LICENSE                   # MIT 开源协议
├── docs/
│   ├── iOS安装指南.md         # Xcode 登录 Apple ID 与真机安装看图指南
│   ├── 古典音乐资源.md        # 古典音乐电台与播客清单，App 自带的和其他值得听的
│   ├── 功能全景图.html        # 功能全景图网页版，下载后用浏览器打开
│   ├── app-map.html          # iPhone 版较早的功能全景图，现在的功能以本页文字为准
│   ├── design/               # 每一轮改动的草图，和对应的提交
│   └── ARCHITECTURE.md       # 模块职责、两套 Mac 界面、测试、发版与核心工程约定
├── .github/workflows/        # 推 polish-v* 的 tag 时自动构建 Mac 版
└── ClassicalRadio/           # Xcode 工程与全部 Swift 源码
```

## License

[MIT](LICENSE)
