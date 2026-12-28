import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

@main
struct ClassicalRadioApp: App {
    @StateObject private var store: SubscriptionStore
    @StateObject private var player = AudioPlayerManager.shared

    init() {
        let store = SubscriptionStore()
        _store = StateObject(wrappedValue: store)
        // The older Mac UI has one caption language for everything, chosen in its own picker.
        #if os(iOS) || MAC_UI_2
        // The player goes on with no window open, so it cannot leave this to a view.
        AudioPlayerManager.shared.subscriptions = store
        #endif
        #if os(macOS) && MAC_UI_2
        // A second window in a tab would have its own panel, over the one player.
        NSWindow.allowsAutomaticWindowTabbing = false
        #endif
    }

    var body: some Scene {
        // Two Mac UIs share this app. The MAC_UI_2 build condition picks the one in `macOS2/`.
        #if os(macOS) && MAC_UI_2
        WindowGroup(id: MacWindow.sceneID) {
            MacWindow()
                .environmentObject(store)
                .environmentObject(player)
        }
        .defaultSize(width: 1040, height: 680)
        .commands {
            MacCommands(player: player)
        }
        #else
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(player)
                #if os(macOS)
                .frame(minWidth: 400, minHeight: 600)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 460, height: 740)
        #endif
        #endif
    }
}

// MARK: - 全局统一设计色板（电台晴空蓝 + 播客暖珊瑚红 + 全局共通深海蓝灰 + 柔和心形红，适配浅色/深色模式）

enum AppTheme {
    // 1. 电台专属色（方案 B：晴空蓝系列）
    // Light 主色 #3B82C4 / 高亮底 #EFF6FC  |  Dark 主色 #5FA3E0 / 高亮底 #1B2A38
    static let radioPrimary = dynamicColor(
        light: (0.231, 0.510, 0.769),
        dark: (0.373, 0.639, 0.878)
    )
    static let radioRowHighlight = dynamicColor(
        light: (0.937, 0.965, 0.988),
        dark: (0.106, 0.165, 0.220)
    )
    static let radioIconTileIdle = dynamicColor(
        light: (0.910, 0.945, 0.980),
        dark: (0.118, 0.188, 0.259)
    )
    static let radioIconTileActive = dynamicColor(
        light: (0.835, 0.902, 0.969),
        dark: (0.149, 0.251, 0.349)
    )
    static let radioSoftBackground = radioPrimary.opacity(0.12)
    static let radioCardSoftTint = dynamicColor(
        light: (0.961, 0.980, 0.996),
        dark: (0.094, 0.141, 0.188)
    )

    // 2. 播客专属色（方案 D：暖珊瑚红 / 西柚红系列）
    // Light 主色 #E86A5A / 高亮底 #FDF2F0  |  Dark 主色 #F08375 / 高亮底 #38211E
    static let podcastPrimary = dynamicColor(
        light: (0.910, 0.416, 0.353),
        dark: (0.941, 0.514, 0.459)
    )
    static let podcastRowHighlight = dynamicColor(
        light: (0.992, 0.949, 0.941),
        dark: (0.220, 0.129, 0.118)
    )
    static let podcastIconTileIdle = dynamicColor(
        light: (0.984, 0.918, 0.906),
        dark: (0.251, 0.145, 0.129)
    )
    static let podcastIconTileActive = dynamicColor(
        light: (0.965, 0.847, 0.827),
        dark: (0.329, 0.188, 0.169)
    )
    static let podcastSoftBackground = podcastPrimary.opacity(0.13)
    static let podcastCardSoftTint = dynamicColor(
        light: (0.996, 0.969, 0.965),
        dark: (0.180, 0.110, 0.102)
    )

    // 3. 全局共通组件与工具按钮（深海蓝灰 #2B3A55 / #334155）
    // 用于睡眠定时、音频投送、字幕与曲目详情、播放列表/历史、工具栏通用图标
    static let utilitySlate = dynamicColor(
        light: (0.169, 0.227, 0.333),
        dark: (0.796, 0.835, 0.882)
    )
    static let utilitySlateSecondary = dynamicColor(
        light: (0.200, 0.255, 0.333),
        dark: (0.722, 0.773, 0.839)
    )
    static let utilitySoftBackground = dynamicColor(
        light: (0.929, 0.945, 0.969),
        dark: (0.145, 0.188, 0.259)
    )
    static let utilityActiveBackground = dynamicColor(
        light: (0.863, 0.898, 0.949),
        dark: (0.200, 0.255, 0.333)
    )
    static let utilityCardSoftTint = dynamicColor(
        light: (0.953, 0.965, 0.980),
        dark: (0.110, 0.141, 0.188)
    )

    // 4. 收藏 / 喜欢语义红（柔和珊瑚红 #E05A5A）
    static let favoriteRed = dynamicColor(
        light: (0.878, 0.353, 0.353),
        dark: (0.941, 0.459, 0.459)
    )
    static let favoriteSoftBackground = favoriteRed.opacity(0.13)

    // 5. 底部 Mini-Player 卡片基底与描边、基础文字与背景
    // Light: 主文字 #1E293B / 次文字 #64748B / 底色 #FFFFFF / 播放栏 #F8FAFC / 描边 #E2E8F0
    // Dark:  主文字 #F1F5F9 / 次文字 #94A3B8 / 底色 #11161D / 播放栏 #18202A / 描边 #2B3544
    static let textPrimary = dynamicColor(
        light: (0.118, 0.161, 0.231),
        dark: (0.945, 0.961, 0.976)
    )
    static let textSecondary = dynamicColor(
        light: (0.392, 0.455, 0.545),
        dark: (0.580, 0.639, 0.722)
    )
    static let surfaceBackground = dynamicColor(
        light: (1.000, 1.000, 1.000),
        dark: (0.067, 0.086, 0.114)
    )
    static let miniPlayerBackground = dynamicColor(
        light: (0.973, 0.980, 0.988),
        dark: (0.094, 0.125, 0.165)
    )
    static let borderSubtle = dynamicColor(
        light: (0.886, 0.910, 0.941),
        dark: (0.169, 0.208, 0.267)
    )
    static let neutralChipBackground = dynamicColor(
        light: (0.945, 0.961, 0.976),
        dark: (0.137, 0.173, 0.231)
    )

    // 6. 克制辅助状态色（直播徽标、警示、正向完成、处理中）
    static let liveBadge = favoriteRed
    static let destructive = dynamicColor(
        light: (0.839, 0.310, 0.310),
        dark: (0.925, 0.420, 0.420)
    )
    static let destructiveSoftBackground = destructive.opacity(0.11)

    static let warningAmber = dynamicColor(
        light: (0.831, 0.533, 0.165),
        dark: (0.910, 0.659, 0.298)
    )
    static let warningSoftBackground = warningAmber.opacity(0.14)

    static let statusPositive = dynamicColor(
        light: (0.247, 0.561, 0.384),
        dark: (0.408, 0.761, 0.549)
    )
    static let statusPositiveSoftBackground = statusPositive.opacity(0.13)

    static let infoSlate = radioPrimary
    static let infoSoftBackground = radioPrimary.opacity(0.13)

    // MARK: - 按源类型路由语义色

    static func primary(for type: SourceType) -> Color {
        type == .radio ? radioPrimary : podcastPrimary
    }

    static func rowHighlight(for type: SourceType) -> Color {
        type == .radio ? radioRowHighlight : podcastRowHighlight
    }

    static func iconTileIdle(for type: SourceType) -> Color {
        type == .radio ? radioIconTileIdle : podcastIconTileIdle
    }

    static func iconTileActive(for type: SourceType) -> Color {
        type == .radio ? radioIconTileActive : podcastIconTileActive
    }

    // MARK: - 平台桥接色（供 AVRoutePickerView 音频投送按钮统一使用深海蓝灰）

    #if os(iOS)
    static var uiUtilitySlate: UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.796, green: 0.835, blue: 0.882, alpha: 1)
                : UIColor(red: 0.169, green: 0.227, blue: 0.333, alpha: 1)
        }
    }

    static var uiUtilityActive: UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.945, green: 0.961, blue: 0.976, alpha: 1)
                : UIColor(red: 0.200, green: 0.255, blue: 0.333, alpha: 1)
        }
    }
    #elseif os(macOS)
    static var nsUtilitySlate: NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark
                ? NSColor(srgbRed: 0.796, green: 0.835, blue: 0.882, alpha: 1)
                : NSColor(srgbRed: 0.169, green: 0.227, blue: 0.333, alpha: 1)
        }
    }

    static var nsUtilityHover: NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark
                ? NSColor(srgbRed: 0.945, green: 0.961, blue: 0.976, alpha: 1)
                : NSColor(srgbRed: 0.118, green: 0.161, blue: 0.231, alpha: 1)
        }
    }

    static var nsUtilityActive: NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark
                ? NSColor(srgbRed: 0.945, green: 0.961, blue: 0.976, alpha: 1)
                : NSColor(srgbRed: 0.200, green: 0.255, blue: 0.333, alpha: 1)
        }
    }
    #endif

    private static func dynamicColor(
        light: (CGFloat, CGFloat, CGFloat),
        dark: (CGFloat, CGFloat, CGFloat)
    ) -> Color {
        #if os(iOS)
        return Color(UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1.0)
        })
        #elseif os(macOS)
        return Color(NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1.0)
        })
        #else
        return Color(red: light.0, green: light.1, blue: light.2)
        #endif
    }
}
