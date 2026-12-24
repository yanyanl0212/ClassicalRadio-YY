# ClassicalRadio YY — iPhone 安装与调试指南

**环境要求：** macOS（已装 Xcode）、iOS 17+ 的 iPhone、数据线、免费 Apple ID（无需付费开发者账号）。

## 看图 6 步安装

![Xcode 登录 Apple ID 并安装到手机（看图 6 步指南）](assets/xcode-ios-install.png)

## 详细步骤对照

1. **连接手机**：用数据线连接 iPhone 与 Mac，在手机弹窗点 **信任此电脑**。
2. **开启开发者模式（仅首次需要）**：在 iPhone 打开 **设置 → 隐私与安全性 → 开发者模式**，开启后按提示重启手机。
3. **打开工程**：双击仓库中的 `ClassicalRadio/ClassicalRadio.xcodeproj`。
4. **登录并配置签名**（对应上图 **① → ⑤**）：
   - 点击左侧蓝色工程名 **ClassicalRadio** → 进入 **Signing & Capabilities**。
   - 勾选 **Automatically manage signing**。
   - 在 **Team** 下拉框点击 **Add an Account...** 登录你的 Apple ID，随后选上 **你的名字 (Personal Team)**。
   - 将 **Bundle Identifier** 改为你自己的唯一名称（如 `com.yourname.classicalradio`）。
5. **一键安装**（对应上图 **⑥**）：在 Xcode 顶部设备栏选中你的 iPhone，点击 **▶**（或按 `⌘ + R`）。
6. **信任开发者证书（仅首次需要）**：若手机打开 App 提示“不受信任的开发者”，前往 iPhone **设置 → 通用 → VPN 与设备管理**，点开你的 Apple ID 并选择 **信任**。

## 常见问题

- **7 天后打不开 App**：免费 Apple ID 签名的有效期为 7 天。重新连线在 Xcode 按一次 `⌘ + R` 覆盖安装即可，本地订阅与收藏曲目不会丢失。
- **提示 Bundle Identifier 不可用**：说明该名字已被注册，在后面加字母或年份即可（如 `com.yourname.classicalradio2026`）。
- **实时字幕无反应**：在 iPhone **设置 → ClassicalRadio YY**（或 macOS **系统设置 → 隐私与安全性 → 语音识别**）中开启语音识别权限。
