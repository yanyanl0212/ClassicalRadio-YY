import SwiftUI
import UIKit

/// Every caption of what is playing. Opened from the caption block of the player page.
struct CaptionsPage: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var transcriber = AudioPlayerManager.shared.transcriber

    @State private var isShowingOptions = false
    @State private var isSentenceCopied = false

    var body: some View {
        VStack(spacing: 0) {
            if let item = player.currentItem {
                header(for: item)
                Divider()
                CaptionList(onCopy: copySentence)
                Divider()
                playbackRow(for: item)
            }
        }
        .background(AppTheme.surfaceBackground)
        .overlay(alignment: .top) {
            if isSentenceCopied {
                Label("已复制", systemImage: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.surfaceBackground)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(AppTheme.utilitySlate))
                    .padding(.top, 76)
                    .transition(.opacity)
            }
        }
        .tint(AppTheme.utilitySlate)
        .presentationDragIndicator(.visible)
        // Captions end with the station or episode they belong to.
        .onChange(of: player.captionsAreOn) { _, isOn in
            if !isOn {
                dismiss()
            }
        }
    }

    private func header(for item: PlaybackItem) -> some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("回到播放页")

            if let cover = player.currentCover {
                CoverView(cover: cover)
                    .frame(width: CoverView.smallSide, height: CoverView.smallSide)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Text(verbatim: player.nowPlayingLine)
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                isShowingOptions = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("更多")
            .popover(isPresented: $isShowingOptions, arrowEdge: .top) {
                CaptionOptions(item: item)
                    .presentationCompactAdaptation(.popover)
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .padding(.top, 18)
        .padding(.bottom, 8)
    }

    private func playbackRow(for item: PlaybackItem) -> some View {
        HStack(spacing: 22) {
            if !item.isLive {
                SkipButton(seconds: -15)
            }
            PlayPauseButton(diameter: 50)
            if !item.isLive {
                SkipButton(seconds: 15)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }

    private func copySentence(_ text: String) {
        UIPasteboard.general.string = text
        withAnimation { isSentenceCopied = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation { isSentenceCopied = false }
        }
    }
}

/// What the "more" button of the captions page offers.
private struct CaptionOptions: View {
    let item: PlaybackItem

    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var transcriber = AudioPlayerManager.shared.transcriber

    @State private var isAllCopied = false
    @State private var syncNote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if player.usesSpeechRecognition {
                languageRow
                Divider()
            }

            copyAllRow

            // Only live radio plays behind what is recognized.
            if item.isLive, transcriber.isActive {
                Divider()
                syncSection
            }
        }
        .font(.subheadline)
        .foregroundStyle(AppTheme.textPrimary)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(width: 280)
    }

    private var languageRow: some View {
        Menu {
            Picker("字幕语言", selection: Binding(
                get: { transcriber.selectedLanguage },
                set: { language in
                    store.setSpeechLanguage(language, for: item.subscriptionID)
                    transcriber.selectedLanguage = language
                    transcriber.restartIfActive(url: item.url, isLive: item.isLive)
                }
            )) {
                ForEach(SpeechLanguage.allCases) { language in
                    Text(language.label).tag(language)
                }
            }
        } label: {
            HStack {
                Text("字幕语言")
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Text(transcriber.selectedLanguage.label)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(AppTheme.textSecondary)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
    }

    private var copyAllRow: some View {
        Button {
            let text = player.copyAllSubtitlesToClipboard()
            guard !text.isEmpty else { return }
            UIPasteboard.general.string = text
            isAllCopied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                isAllCopied = false
            }
        } label: {
            HStack {
                Text(isAllCopied ? "已复制" : "复制全部字幕")
                Spacer()
                Image(systemName: isAllCopied ? "checkmark" : "doc.on.doc")
                    .foregroundStyle(isAllCopied ? AppTheme.statusPositive : AppTheme.textSecondary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var syncSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("字幕和声音对不上？")

            HStack(spacing: 8) {
                SyncButton(title: "太早") {
                    transcriber.apply(.tooEarly)
                    syncNote = "已把字幕调晚半秒"
                }
                .disabled(!transcriber.canApply(.tooEarly))

                SyncButton(title: "太晚") {
                    transcriber.apply(.tooLate)
                    syncNote = "已把字幕调早半秒"
                }
                .disabled(!transcriber.canApply(.tooLate))

                SyncButton(title: "自动") {
                    syncNote = transcriber.autoCalibrateLiveDelay() ? "已经自动对好" : "现在还对不了，过一会儿再试"
                }
            }

            if let syncNote {
                Text(syncNote)
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 10)
    }
}

/// A view of its own, so that it can dim itself when disabled.
private struct SyncButton: View {
    let title: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppTheme.utilitySlate)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(Capsule().fill(AppTheme.utilitySoftBackground))
                .opacity(isEnabled ? 1 : 0.35)
        }
        .buttonStyle(.plain)
    }
}
