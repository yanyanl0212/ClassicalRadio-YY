# Changelog

本项目重要版本变更均记录于此。

## [v1.0-baseline] - 2026-12-24

### 新增
- **多平台播放引擎**：支持 iOS 17+ 与 macOS 14+，兼容 24 小时直播电台流（MP3 / AAC / HLS）与 RSS / Apple Podcasts 播客点播。
- **内置精选源**：预置 BBC Radio 3、France Musique、WFMT、Classic FM、WQXR、Radio Swiss Classic、Symphony 924、香港电台第四台、经典947 等电台及播客订阅。
- **实时曲目与双通道字幕**：
  - 电台 ICY 元数据零延迟刷新，「字幕历史」与「曲目历史」独立分页展示。
  - 播客优先解析官方 `<podcast:transcript>` 时间轴字幕，兜底支持本地 `Speech` 实时语音转写，并与「单集介绍」状态完全隔离。
- **播客队列与收听工具**：支持 FIFO 待播列表（插队/删集/调序/自动连播）、播放历史、睡眠定时（15/30/60 分钟）、后台与锁屏控制、AirPlay 系统音频投送。
- **曲目收藏与 Apple Music 匹配**：本地持久化曲目收藏夹，支持古典乐/原声智能清洗打分、Apple Music 深度链接跳转与换词重搜。
- **统一视觉体系**：定制收音机应用图标与 `ClassicalRadio YY` 命名，确立「电台晴空蓝 + 播客暖珊瑚红 + 播放/详情深海蓝灰」配色规范。
