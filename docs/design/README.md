# 各轮改动示意图

动手改之前画的草图，按顺序排。后面的轮次会改掉前面的设计，**最终样子以[更新记录](../../CHANGELOG.md)的文字为准**。[功能全景图](../assets/app-map.png)停在第十二轮。

前十二轮每一轮下面写了两样：改动记在更新记录的哪几节（那时的节名是首页、听电台、听播客、字幕、我的，现在都归在「iPhone 版」下面），以及对应哪些提交。

## 第一轮：添加按钮、播放栏

![第一轮：添加按钮、播放栏](round-1.png)

更新记录：首页、听播客

<details><summary>提交</summary>

- `5229c7c` feat(ui): move add button to the navigation bar
- `543a9b8` feat(ui): hide the tab bar inside a podcast
- `4517126` feat(ui): use a timer icon for the sleep timer
- `b837549` feat(ui): split the mini player into title, progress and controls
- `835ef72` feat(ui): label the subtitle toggle with text
- `cfc0366` feat(ui): enlarge the playback buttons in the mini player

</details>

## 第二轮：点标题看介绍，点字幕看字幕

![第二轮：点标题看介绍，点字幕看字幕](round-2.png)

更新记录：听电台、字幕

<details><summary>提交</summary>

- `b10d39b` feat(ui): open episode notes from the title and subtitles from the subtitle button
- `8909d26` feat(ui): give radio tracks their own page

</details>

## 第三轮：iPhone 和 Mac 界面分开

![第三轮：iPhone 和 Mac 界面分开](round-3.png)

更新记录：给开发者、字幕

<details><summary>提交</summary>

- `8ae80ee` refactor(ui): split the iOS and macOS interfaces
- `7d5dcb4` feat(ios): line up the radio and podcast subtitle controls
- `77c6ab4` feat(ios): show the number of favorites on the home screen
- `616ac92` fix(ios): make the language picker match the other subtitle buttons
- `c87ce85` feat(ios): move the sentence lock next to the subtitle line

</details>

## 第四轮：突出曲目、电台介绍、播客字幕

![第四轮：突出曲目、电台介绍、播客字幕](round-4.png)

更新记录：听电台、听播客、字幕

<details><summary>提交</summary>

- `8e0a708` feat: recognize speech on HLS radio stations
- `114fb6b` feat(ios): remember the subtitle language per station
- `63c6e92` feat(ios): make the current track stand out and add station info
- `7c4f841` feat(ios): open subtitles in the small card first
- `7ab1e97` feat(ios): save favorite podcast episodes
- `34b5580` feat(ios): browse podcast subtitles before jumping
- `1150b3b` feat(ios): copy a single subtitle line with a long press
- `40e9936` fix(ios): do not show a station's own name as a track
- `d0ed2f1` fix(ios): center the current podcast line and keep it readable
- `dfb1f89` feat(ios): add test stations behind a build flag

</details>

## 第五轮：顶部标签、删除确认、接着上次听

![第五轮：顶部标签、删除确认、接着上次听](round-5.png)

更新记录：首页、听播客、我的

<details><summary>提交</summary>

- `e45e07f` feat: remember the last station and the podcast position
- `b1f068f` feat: match favorite tracks in the background and add them to Apple Music
- `17bfcbc` feat(ios): pin the current radio line below the subtitle history
- `58d5635` feat(ios): move the tabs to the top and expand details in place
- `d595b82` fix: continue a podcast from where the user stopped
- `43dfba2` fix(ios): keep following the latest subtitle after 200 lines
- `f41ca23` fix: retry Apple Music matching when the network fails
- `8ef6d01` feat(ios): add the Mine page and confirm before deleting

</details>

## 第六轮：原地展开、「我的」、缓存和录音

![第六轮：原地展开、「我的」、缓存和录音](round-6.png)

更新记录：听电台、听播客、我的

<details><summary>提交</summary>

- `0acb46f` fix(ios): expand track and episode details in place
- `1487c1b` feat(ios): download episodes, record radio, and list both under Mine
- `5a9f31a` feat(ios): show episodes being downloaded on the downloads page

</details>

## 第七轮：下载图标、播放按钮、测试播客

![第七轮：下载图标、播放按钮、测试播客](round-7.png)

更新记录：首页、听播客、字幕

<details><summary>提交</summary>

- `4fdd1f6` feat(ios): set the sleep timer to any time up to two hours
- `d117b5f` fix: download an episode only once
- `51ba2dc` feat(ios): add test podcasts behind the test build flag
- `6fcba25` feat(ios): make the play and download buttons easier to recognize

</details>

## 第八轮：字幕页、播放栏、星标

![第八轮：字幕页、播放栏、星标](round-8.png)

更新记录：首页、听播客、字幕

<details><summary>提交</summary>

- `e242b7a` feat(ios): star a station or podcast to move it to the top
- `c7fa2b8` feat(ios): keep playback in the player bar and subtitles on their page

</details>

## 第九轮：电台和播客的播放栏统一

![第九轮：电台和播客的播放栏统一](round-9.png)

更新记录：听电台

<details><summary>提交</summary>

- `3338da4` feat(ios): give radio and podcasts the same player bar layout

</details>

## 第十轮：曲目列表一直保留，红心和曲目对齐

![第十轮：曲目列表一直保留，红心和曲目对齐](round-10.png)

更新记录：听电台、字幕、我的

<details><summary>提交</summary>

- `70a9bd4` feat(ios): keep the track list of every station
- `1cb4a54` feat(ios): put the heart on the track line in the player bar
- `e3ea455` feat(ios): drop the count and source tag from the subtitle pages

</details>

## 第十一轮：「我的」分组、关于和反馈、Apple Music、字幕语言

![第十一轮：「我的」分组、关于和反馈、Apple Music、字幕语言](round-11.png)

更新记录：听电台、听播客、字幕、我的

<details><summary>提交</summary>

- `1dc9103` feat(ios): group the Mine page and list podcasts heard
- `5a1927c` feat(ios): show and choose the subtitle language where it matters
- `fd37be8` feat(ios): add the about page with backup, restore and feedback
- `42204fb` feat(ios): make the way to Apple Music easy to see
- `cf51bb1` fix: send AirPlay as audio, not as video

</details>

## 第十一轮补充：曲目列表、曲目卡片、小字幕卡片、播放速度

![第十一轮补充：曲目列表、曲目卡片、小字幕卡片、播放速度](round-11b.png)

更新记录：听电台、听播客、字幕

<details><summary>提交</summary>

- `82351a8` feat(ios): copy the track list with one plain button
- `214c8aa` feat(ios): say what Apple Music has before leaving for it
- `9b5a62b` feat(ios): mark tracks Apple Music did not have
- `5f0433c` feat(ios): lay the subtitle card in two rows, step the speed with a tap

</details>

## 第十二轮：回到上次听的、图标、播客介绍、识曲入口

![第十二轮：回到上次听的、图标、播客介绍、识曲入口](round-12.png)

更新记录：听电台、听播客、我的

<details><summary>提交</summary>

- `621982b` refactor: gather the music code in one folder
- `d464891` feat: show the app icon on the lock screen card and the about page
- `3e59a7b` feat(ios): put the way back to the last station or episode in the player bar
- `8cb1aa1` feat(ios): introduce each podcast in its own words
- `0d45989` feat(ios): offer to name the piece where a station does not

</details>

## 第十二轮补充：上次在听、识曲、字幕马上显示

![第十二轮补充：上次在听、识曲、字幕马上显示](round-12b.png)

左起：在「电台」页时出现；在「播客」页时不出现；收到左边；识曲按钮。

更新记录：听电台

## 第十三轮起：设计稿

从这一轮开始不再画一张图，改成一页网页，里面有图和说明。下载后用浏览器打开。

| 设计稿 | 定下来的 | 更新记录 |
| :--- | :--- | :--- |
| [第十三轮](round-13-设计稿.html) | 字幕只留靠左一列、带时间的一种；播放栏改成小条，点开是全屏播放页；每个电台、播客、单集都有封面，没有图时用写着名字的色块。 | iPhone 版：首页、播放、字幕 |
| [第十四轮](round-14-设计稿.html) | 星标改成置顶；定时只留在播放页里；「上次在听」改成和小条一个样子，可以收到左边；电台认出曲子时封面画成转动的唱片，曲目卡片直接摊开；播客介绍直接露出几行，进度条挪到播放键上方；电台字幕的调整改成「字幕太早 / 字幕太迟 / 自动」。 | iPhone 版：首页、播放、字幕 |
| [第十五轮](round-15-设计稿.html) | 翻字幕时中间出虚线和「从这里播放」，停手 5 秒回去；识别出来的字幕标上「语言 · 自动生成」，点一下换语言；播客不加「字幕太早 / 太迟」；下载好的单集显示打勾，点它删除下载。 | iPhone 版：播放、字幕 |
| [Mac 版](mac-设计稿.html) | 新做一套 Mac 界面：侧边栏 + 列表 + 底部一直在的播放条 + 右边面板（正在播放、字幕、曲目列表或播放列表），加菜单栏和快捷键；说法和规矩跟 iPhone 一样；要录音，不做下载。 | Mac 版：新界面 |
| [Mac 第二轮](mac-第二轮-设计稿.html) | 点了电台或单集，右边自己打开「正在播放」，去掉只有图标的那个按钮；「我的」里四页用同一种行；「上次在听」可以收起；听过的曲目和播客可以删除、清空；备份和恢复放进「文件」菜单；字幕出不来时用大白话说原因。 | Mac 版：新界面 |
| [Mac 第三轮](mac-第三轮-设计稿.html) | 右边默认显示「正在播放」，再点亮着的「字幕」「曲目列表」是回到它，不是关掉；播客和单集并排，不另开一页；窗口窄了侧边栏收成图标、播客那一列收成封面；所有列表改成标题加一行小字；播放条加音量；每个电台、播客的介绍和字幕语言都能改，认不了的语言照实说；自带的电台和播客变多；钟点开头的节目预告不算曲子。做出来和稿子不一样的：自带的是 40 个，不是 42 个；右边面板不能拖宽窄；侧边栏收成图标后宽 84；刚进「播客」页直接显示第一个播客，没有「选一个播客看它的单集」那句话。 | polish-v0.2.0：Mac 版：窗口、电台和播客 |

## 下一轮想做的

还没设计，先记在这里。

- 个性化：App 的背景可以换颜色或图片。
- 整理界面上的文字，去掉技术词。
- 电台录音可以单独存到手机外面。
- 识曲：入口已经有了，要付费开发者账号才能开通。
- 字幕和声音对齐：现在每个电台各记一个延迟，可以手动调或点「自动」对一次。改成 App 自己一直算。调研结果在第十二轮的图里。
- 电台自己的封面：现在电台只有色块和认出曲子时的专辑封面。
- Mac 版下载单集。
- 上架前查清苹果对 Apple Music 图标和专辑封面的使用规定。现在的红色音符是自己画的，专辑封面被裁成圆形并且会转。
- App 只能在美国区的 Apple Music 里找曲子，少数曲子中国区没有，跳过去会说「内容不可用」。
