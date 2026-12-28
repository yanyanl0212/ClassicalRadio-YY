#if os(macOS)
import SwiftUI

/// What the menu bar can do in the window in front.
struct MacWindowActions {
    let page: Binding<MacPage>
    let panel: Binding<MacPanel?>
    let backup: Binding<MacBackupRequest?>
    let add: (SourceType) -> Void
}

extension FocusedValues {
    var macWindow: MacWindowActions? {
        get { self[MacWindowKey.self] }
        set { self[MacWindowKey.self] = newValue }
    }

    /// Set by a page that can fetch its content again.
    var macRefresh: (() -> Void)? {
        get { self[MacRefreshKey.self] }
        set { self[MacRefreshKey.self] = newValue }
    }
}

private struct MacWindowKey: FocusedValueKey {
    typealias Value = MacWindowActions
}

private struct MacRefreshKey: FocusedValueKey {
    typealias Value = () -> Void
}

/// The menu bar: everything the window does with a pointer is also here, with the keys for it.
struct MacCommands: Commands {
    @ObservedObject var player: AudioPlayerManager
    @ObservedObject private var recorder = RadioRecorder.shared

    @FocusedValue(\.macWindow) private var window
    @FocusedValue(\.macRefresh) private var refresh

    private static let sleepMinutes = [15, 30, 45, 60]

    /// Something with a length plays: an episode or a recording.
    private var canSeek: Bool {
        player.currentItem.map { !$0.isLive } ?? false
    }

    private var station: PlaybackItem? {
        player.currentItem.flatMap { $0.isLive ? $0 : nil }
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("添加电台…") {
                window?.add(.radio)
            }
            .keyboardShortcut("n")
            .disabled(window == nil)

            Button("添加播客…") {
                window?.add(.podcast)
            }
            .disabled(window == nil)
        }

        CommandGroup(replacing: .importExport) {
            Button("备份…") {
                window?.backup.wrappedValue = .save
            }
            .disabled(window == nil)

            Button("恢复…") {
                window?.backup.wrappedValue = .restore
            }
            .disabled(window == nil)
        }

        CommandGroup(before: .sidebar) {
            ForEach(Array((MacPage.library + MacPage.mine).enumerated()), id: \.element) { index, page in
                Button(page.title) {
                    window?.page.wrappedValue = page
                }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
            .disabled(window == nil)

            Divider()

            Group {
                Toggle(panelTitle(.nowPlaying), isOn: panelBinding(.nowPlaying, whenOff: nil))
                Toggle(panelTitle(.captions), isOn: Binding(
                    get: { player.currentItem != nil && window?.panel.wrappedValue == .captions },
                    set: { _ in
                        if let window {
                            MacPanel.captionsButtonPressed(panel: window.panel, player: player)
                        }
                    }
                ))
                Toggle(panelTitle(.list), isOn: panelBinding(.list, whenOff: .nowPlaying))
            }
            // The panel is about what plays.
            .disabled(window == nil || player.currentItem == nil)

            Button("关闭右侧面板") {
                window?.panel.wrappedValue = nil
            }
            .disabled(window?.panel.wrappedValue == nil || player.currentItem == nil)

            Divider()

            Button("刷新") {
                refresh?()
            }
            .keyboardShortcut("r")
            .disabled(refresh == nil)

            Divider()
        }

        CommandMenu("控制") {
            // A text field takes the space bar before the menu does, so typing is not disturbed.
            Button(player.isPlaying ? "暂停" : "播放") {
                player.togglePlayPause()
            }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(player.currentItem == nil)

            Divider()

            // The keys Apple's Podcasts uses for the same thing.
            Button("快进 15 秒") {
                player.skip(by: 15)
            }
            .keyboardShortcut(.rightArrow, modifiers: [.command, .shift])
            .disabled(!canSeek)

            Button("快退 15 秒") {
                player.skip(by: -15)
            }
            .keyboardShortcut(.leftArrow, modifiers: [.command, .shift])
            .disabled(!canSeek)

            Button("下一集") {
                player.playNextInQueue()
            }
            .disabled(!canSeek || player.podcastQueue.isEmpty)

            Divider()

            Picker("播放倍速", selection: Binding(
                get: { PlaybackSpeed.all.first { abs($0 - player.playbackRate) < 0.01 } ?? 1 },
                set: { player.setPlaybackRate($0) }
            )) {
                ForEach(PlaybackSpeed.all, id: \.self) { rate in
                    Text(PlaybackSpeed.text(rate)).tag(rate)
                }
            }
            .disabled(!canSeek)

            Button(recorder.startedAt == nil ? "开始录音" : "停止录音") {
                if let station {
                    recorder.toggle(station: station)
                }
            }
            .disabled(station == nil || !recorder.canToggle(isPlaying: player.isPlaying))

            Menu("定时关闭") {
                ForEach(Self.sleepMinutes, id: \.self) { minutes in
                    Toggle("\(minutes) 分钟", isOn: Binding(
                        get: { player.isSleepTimerActive && player.activeSleepMinutes == minutes },
                        set: { player.setSleepTimerMinutes($0 ? minutes : 0) }
                    ))
                }
                Divider()
                Button("关闭定时") {
                    player.setSleepTimerMinutes(0)
                }
                .disabled(!player.isSleepTimerActive)
            }
            .disabled(player.currentItem == nil)
        }
    }

    private func panelBinding(_ kind: MacPanel, whenOff: MacPanel?) -> Binding<Bool> {
        Binding(
            get: { player.currentItem != nil && window?.panel.wrappedValue == kind },
            set: { window?.panel.wrappedValue = $0 ? kind : whenOff }
        )
    }

    /// With nothing playing the list is named as for a podcast.
    private func panelTitle(_ kind: MacPanel) -> String {
        kind.title(isLive: player.currentItem?.isLive ?? false)
    }
}
#endif
