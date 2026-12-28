import SwiftUI

/// The introduction of a station or podcast. A click turns it into a field: Return or leaving it saves,
/// Esc leaves it as it was.
struct SubscriptionSummaryField: View {
    let subscription: Subscription
    /// False for what is not in the user's list, where nothing can be saved.
    let isEditable: Bool

    @EnvironmentObject private var store: SubscriptionStore

    /// Nil while not editing.
    @State private var draft: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        if let draft {
            TextField("写一句介绍", text: Binding(
                get: { draft },
                set: { text in
                    let edit = Subscription.summaryEdit(text, from: draft)
                    if edit.isSubmitted {
                        save(edit.draft)
                    } else {
                        self.draft = edit.draft
                    }
                }
            ), axis: .vertical)
            .focused($isFocused)
            .submitLabel(.done)
            .onSubmit { save(draft) }
            .onAppear { isFocused = true }
            .onChange(of: isFocused) { _, isFocused in
                if !isFocused {
                    saveDraft()
                }
            }
            // A popover or sheet that closes takes the field away without moving the focus first.
            .onDisappear(perform: saveDraft)
            #if os(macOS)
            .textFieldStyle(.roundedBorder)
            .onExitCommand { self.draft = nil }
            #endif
        } else if isEditable {
            Button {
                draft = subscription.displayedSummary ?? ""
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: subscription.displayedSummary ?? "点这里写一句介绍")
                        .multilineTextAlignment(.leading)
                    Image(systemName: "pencil")
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("修改介绍")
            .accessibilityHint("修改介绍")
        } else if let summary = subscription.displayedSummary {
            Text(verbatim: summary)
        }
    }

    /// Nothing to save once Esc or a save has ended the editing.
    private func saveDraft() {
        if let draft {
            save(draft)
        }
    }

    private func save(_ text: String) {
        // Saving the shipped text unchanged would keep it from ever being updated.
        if text != subscription.displayedSummary {
            store.setSummary(text, for: subscription.id)
        }
        draft = nil
    }
}

/// The languages captions can be recognized in. A language they cannot is offered by its name, as "不支持丹麦语".
struct CaptionLanguagePicker: View {
    let unsupportedLanguage: String?
    /// Nil stands for the unsupported language.
    @Binding var selection: SpeechLanguage?

    var body: some View {
        Picker("字幕语言", selection: $selection) {
            if let unsupportedLanguage {
                Text(verbatim: Self.unsupportedLabel(unsupportedLanguage)).tag(SpeechLanguage?.none)
            }
            ForEach(SpeechLanguage.allCases) { language in
                Text(language.label).tag(SpeechLanguage?.some(language))
            }
        }
    }

    static func unsupportedLabel(_ language: String) -> String {
        "不支持\(language)"
    }
}

/// The caption language of a station or podcast, remembered for it.
struct SubscriptionCaptionLanguagePicker: View {
    let subscription: Subscription

    @EnvironmentObject private var store: SubscriptionStore

    var body: some View {
        CaptionLanguagePicker(
            unsupportedLanguage: StationCatalog.info(for: subscription.urlString)?.unsupportedLanguage,
            selection: Binding(
                get: {
                    store.unsupportedLanguage(for: subscription.id) == nil
                        ? store.speechLanguage(for: subscription.id) : nil
                },
                set: { AudioPlayerManager.shared.setCaptionLanguage($0, for: subscription.id, in: store) }
            )
        )
    }
}
