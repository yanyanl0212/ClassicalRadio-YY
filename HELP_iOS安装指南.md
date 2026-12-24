# ClassicalRadio — iPhone (iOS) 安装指南

> 适用条件：iPhone 系统 **iOS 17.0 及以上**、一根可传数据的数据线、任意免费 Apple ID（无需付费开发者账号）。

---

## 一、安装前准备

1. 用数据线将 iPhone 连接到这台 Mac，手机弹出「信任此电脑」时点 **信任** 并输入锁屏密码。
2. 首次真机调试需在 iPhone 上开启开发者模式：
   - 打开 **设置 → 隐私与安全性 → 开发者模式** → 开启并按提示重启手机。

---

## 二、在 Xcode 中一键安装（5 步）

1. **打开工程**
   双击打开目录中的 `ClassicalRadio/ClassicalRadio.xcodeproj`。

2. **登录免费 Apple ID**（如已登录可跳过）
   顶部菜单栏点击 **Xcode → Settings (设置) → Accounts** → 点左下角 **`+`** → 选择 **Apple Account** 登录你的 Apple ID。

3. **设置签名（关键）**
   - 点击 Xcode 左侧栏最顶部的蓝色项目名 **ClassicalRadio**。
   - 中间点击 **TARGETS → ClassicalRadio**，切换到 **Signing & Capabilities** 标签页。
   - 勾选 **Automatically manage signing**。
   - **Team** 选择你的 `你的名字 (Personal Team)`。
   - 将 **Bundle Identifier**（默认 `com.example.classicalradio`）改成你自己专属的名称，例如：`com.yan.classicalradio`（避免和他人重名报错）。

4. **选择你的 iPhone 并运行**
   - 在 Xcode 顶部中间的设备下拉菜单中，选中你的 **iPhone 名称**（不要选 My Mac 或 Simulator）。
   - 点击左上角的 **▶（运行）** 按钮（或按快捷键 **`⌘ + R`**），等待编译完成并自动装入手机。

5. **首次打开信任开发者证书**（仅第一次需要）
   - 若手机提示「不受信任的开发者」，打开 iPhone 的 **设置 → 通用 → VPN与设备管理**。
   - 在「开发者 App」下点击你的 Apple ID → 点 **信任**。
   - 返回桌面即可正常打开 **ClassicalRadio YY** 收听（拔掉数据线也能离线/后台播放）。

---

## 三、常见问题速查

- **7 天后打不开 / 闪退**：免费 Apple ID 签名有效期为 7 天。到期后连上数据线在 Xcode 里再按一次 **`⌘ + R`** 覆盖安装即可，**原有订阅、收藏曲目和播客队列不会丢失**。
- **提示「Bundle Identifier 不可用」**：回到第 3 步，把 `Bundle Identifier` 末尾多加几个字母或数字（如 `com.yan.classicalradio2026`）再点运行。
- **口播字幕/实时转写无反应**：打开 iPhone **设置 → ClassicalRadio**，确认已允许「语音识别」权限。
