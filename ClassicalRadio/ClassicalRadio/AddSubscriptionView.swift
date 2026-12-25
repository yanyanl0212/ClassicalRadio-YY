import SwiftUI

struct AddSubscriptionView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var type: SourceType
    @State private var name = ""
    @State private var urlString = ""
    @State private var isResolving = false
    @State private var validationError: String?

    let initialType: SourceType
    let onSave: (String, String, SourceType) -> Void

    init(initialType: SourceType = .radio, onSave: @escaping (String, String, SourceType) -> Void) {
        self.initialType = initialType
        self.onSave = onSave
        _type = State(initialValue: initialType)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isValidURL: Bool {
        RSSFeedService.makeValidURL(from: urlString) != nil
    }

    private var nameTooltip: String {
        type == .radio ? "例如：BBC Radio 3" : "例如：Classical Classroom - Test"
    }

    private var urlTooltip: String {
        type == .radio
        ? "支持 24 小时网络电台直播流（.mp3 / .aac / .m3u8），兼容 HTTP 明文地址"
        : "支持标准 RSS XML、feed:// 或 Apple Podcasts 播客链接"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("订阅类型") {
                    Picker("类型", selection: $type) {
                        ForEach(SourceType.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    TextField(type == .radio ? "电台名称" : "播客名称", text: $name)
                        .autocorrectionDisabled(true)
                        .help(nameTooltip)

                    TextField(type == .radio ? "直播流地址" : "RSS 链接地址", text: $urlString)
                        #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled(true)
                        .help(urlTooltip)
                } header: {
                    Text("基本信息")
                } footer: {
                    Text(type == .radio ? "支持 .mp3 / .aac / .m3u8 直播流" : "支持 RSS 或 Apple Podcasts 链接")
                        .font(.caption)
                }

                if let validationError {
                    Section {
                        Label(validationError, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(AppTheme.warningAmber)
                    }
                }
            }
            #if os(macOS)
            .formStyle(.grouped)
            .frame(minWidth: 380, minHeight: 260)
            #endif
            .navigationTitle("添加订阅")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await handleSave() }
                    } label: {
                        if isResolving {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("保存")
                        }
                    }
                    .disabled(isResolving)
                }
            }
        }
        .tint(AppTheme.primary(for: type))
    }

    private func handleSave() async {
        validationError = nil

        guard !trimmedName.isEmpty else {
            validationError = "请先填写名称。"
            return
        }
        guard isValidURL else {
            validationError = "链接格式无效，请粘贴完整的 http://、https://、feed:// 或 Apple Podcasts 链接。"
            return
        }

        var finalURL = RSSFeedService.normalizeURLString(urlString)
        if type == .podcast && finalURL.lowercased().contains("podcasts.apple.com") {
            isResolving = true
            finalURL = await RSSFeedService.resolvePodcastFeedURL(from: finalURL)
            isResolving = false
        }

        onSave(trimmedName, finalURL, type)
        dismiss()
    }
}
