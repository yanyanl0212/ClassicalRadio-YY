#if os(macOS)
import SwiftUI

/// The captions of what is playing. Recognized captions say so and in which language,
/// and live radio can move them earlier or later.
struct MacCaptionsPanel: View {
    let item: PlaybackItem

    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var transcriber = AudioPlayerManager.shared.transcriber

    @State private var isShowingOptions = false

    var body: some View {
        VStack(spacing: 0) {
            if player.usesSpeechRecognition {
                HStack {
                    languageMenu
                    Spacer()
                    // Only live radio has captions to adjust.
                    if item.isLive {
                        optionsButton
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                Divider()
            }
            MacCaptionList()
        }
    }

    /// Says that nobody wrote these captions, and in which language they are recognized.
    private var languageMenu: some View {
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
            .pickerStyle(.inline)
        } label: {
            Text(verbatim: "\(transcriber.selectedLanguage.label) · 自动生成")
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .fixedSize()
        .help("字幕语言")
    }

    private var optionsButton: some View {
        Button {
            isShowingOptions = true
        } label: {
            Image(systemName: "ellipsis.circle")
                .imageScale(.large)
        }
        .buttonStyle(.borderless)
        .help("更多")
        .accessibilityLabel("更多")
        .popover(isPresented: $isShowingOptions, arrowEdge: .bottom) {
            MacCaptionOptions()
        }
    }
}

/// What the "more" button of the captions offers on live radio.
private struct MacCaptionOptions: View {
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var transcriber = AudioPlayerManager.shared.transcriber

    @State private var isAllCopied = false
    @State private var couldNotCalibrate = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if transcriber.isActive {
                HStack(spacing: 0) {
                    Text("字幕调整")
                        .fontWeight(.semibold)
                    Text(verbatim: "（当前\(CaptionSyncFix.delayText(seconds: transcriber.liveDelaySeconds))）")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                HStack {
                    Button("字幕太早") {
                        transcriber.apply(.tooEarly)
                        couldNotCalibrate = false
                    }
                    .disabled(!transcriber.canApply(.tooEarly))

                    Button("字幕太迟") {
                        transcriber.apply(.tooLate)
                        couldNotCalibrate = false
                    }
                    .disabled(!transcriber.canApply(.tooLate))

                    Button("自动") {
                        couldNotCalibrate = !transcriber.autoCalibrateLiveDelay()
                    }
                }

                // Without it a click that changes nothing would look ignored.
                if couldNotCalibrate {
                    Text("现在还对不了，过一会儿再试")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Divider()
            }

            Button(isAllCopied ? "已复制" : "复制全部字幕") {
                let text = player.copyAllSubtitlesToClipboard()
                guard !text.isEmpty else { return }
                MacPasteboard.copy(text)
                isAllCopied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                    isAllCopied = false
                }
            }
        }
        .padding(14)
        .fixedSize()
    }
}
#endif
