import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 「关于和反馈」：承诺、备份和恢复、写邮件
struct AboutView: View {
    private static let feedbackAddresses = ["yanyanl0212@gmail.com", "wangyiming2@outlook.com"]

    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager
    @Environment(\.openURL) private var openURL

    @State private var exportedFile: ExportedFile?
    @State private var isChoosingFile = false
    @State private var pendingBackup: AppBackup?
    @State private var notice: Notice?
    @State private var isShowingAddresses = false

    var body: some View {
        List {
            Section {
                promise
            }

            Section("备份和恢复") {
                actionRow("备份", detail: "订阅、收藏、听过的，存成一个文件", systemImage: "square.and.arrow.up", action: export)
                actionRow("恢复", detail: "从备份文件找回", systemImage: "arrow.down.to.line") {
                    isChoosingFile = true
                }
            }

            Section {
                actionRow("写邮件", detail: "遇到问题或有想法，告诉我们", systemImage: "envelope", action: writeMail)
            } header: {
                Text("反馈")
            } footer: {
                Text("版本 \(Self.appVersion)")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
            }
        }
        .listStyle(.insetGrouped)
        .sheet(item: $exportedFile) { file in
            ActivityView(items: [file.url])
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.json]) { result in
            read(result)
        }
        .alert("从这个备份恢复？", isPresented: Binding(
            get: { pendingBackup != nil },
            set: { if !$0 { pendingBackup = nil } }
        ), presenting: pendingBackup) { backup in
            Button("取消", role: .cancel) {}
            Button("恢复") {
                restore(backup)
            }
        } message: { backup in
            Text(Self.summary(of: backup) + "\n\n手机上已有的会留着，只加进没有的。")
        }
        .alert(item: $notice) { notice in
            Alert(title: Text(notice.title), message: Text(notice.message), dismissButton: .default(Text("好")))
        }
        .alert("发邮件到", isPresented: $isShowingAddresses) {
            Button("复制邮箱") {
                UIPasteboard.general.string = Self.feedbackAddresses.joined(separator: ", ")
            }
            Button("好", role: .cancel) {}
        } message: {
            Text(Self.feedbackAddresses.joined(separator: "\n"))
        }
    }

    private var promise: some View {
        VStack(spacing: 10) {
            Image(systemName: "music.note")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(AppTheme.surfaceBackground)
                .frame(width: 64, height: 64)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppTheme.utilitySlate))

            Text(verbatim: "ClassicalRadio YY")
                .font(.headline)

            Text("不收集任何数据。")
                .font(.title3.weight(.bold))
                .padding(.top, 8)

            Text("没有服务器，没有账号，没有统计。\n你的东西只在这台手机上。")
                .font(.subheadline)
                .foregroundStyle(AppTheme.textPrimary)

            Text("听节目直接连电台和播客。\n字幕和 Apple Music 用苹果的服务。")
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    private func actionRow(
        _ title: String,
        detail: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .frame(width: 42, height: 42)
                    .background(RoundedRectangle(cornerRadius: 10).fill(AppTheme.utilitySoftBackground))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }

                Spacer()
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func export() {
        var backup = AppBackup()
        backup.subscriptions = store.subscriptions
        backup.favoriteTracks = FavoriteTrackStore.shared.tracks
        backup.favoriteEpisodes = FavoriteEpisodeStore.shared.episodes
        backup.trackHistory = TrackHistoryStore.shared.entries
        backup.podcastQueue = player.podcastQueue
        backup.podcastHistory = player.podcastPlayHistory

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(backup.fileName)
        do {
            try backup.encoded().write(to: url, options: .atomic)
            exportedFile = ExportedFile(url: url)
        } catch {
            notice = Notice(title: "没能备份", message: error.localizedDescription)
        }
    }

    private func read(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            // A file from the Files app is outside the app's own folder.
            let isScoped = url.startAccessingSecurityScopedResource()
            defer {
                if isScoped {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            pendingBackup = try AppBackup(data: Data(contentsOf: url))
        } catch {
            notice = Notice(title: "读不了这个文件", message: "请选「备份」存下来的那个文件。")
        }
    }

    private func restore(_ backup: AppBackup) {
        let (added, ids) = store.restore(backup.subscriptions)
        let remapped = backup.remapped(ids)
        let counts: [(Int, String)] = [
            (added.filter { $0.type == .radio }.count, "个电台"),
            (added.filter { $0.type == .podcast }.count, "个播客"),
            (FavoriteTrackStore.shared.restore(remapped.favoriteTracks), "首收藏曲目"),
            (FavoriteEpisodeStore.shared.restore(remapped.favoriteEpisodes), "集收藏"),
            (TrackHistoryStore.shared.restore(remapped.trackHistory), "首听过的曲目"),
            (player.restore(queue: remapped.podcastQueue, history: remapped.podcastHistory), "集听过的播客")
        ]
        let parts = counts.filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
        notice = Notice(
            title: "已恢复",
            message: parts.isEmpty ? "备份里的东西手机上都有了。" : "新增 " + parts.joined(separator: "、")
        )
    }

    private func writeMail() {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = Self.feedbackAddresses.joined(separator: ",")
        components.queryItems = [
            URLQueryItem(name: "subject", value: "ClassicalRadio YY 反馈"),
            URLQueryItem(name: "body", value: "\n\n—\nApp \(Self.appVersion) · iOS \(UIDevice.current.systemVersion) · \(Self.deviceModel)")
        ]
        guard let url = components.url else { return }
        openURL(url) { accepted in
            // No mail account on this phone.
            if !accepted {
                isShowingAddresses = true
            }
        }
    }

    private static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private static var deviceModel: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    private static func summary(of backup: AppBackup) -> String {
        let counts: [(Int, String)] = [
            (backup.subscriptions.filter { $0.type == .radio }.count, "个电台"),
            (backup.subscriptions.filter { $0.type == .podcast }.count, "个播客"),
            (backup.favoriteTracks.count, "首收藏曲目"),
            (backup.favoriteEpisodes.count, "集收藏"),
            (backup.trackHistory.count, "首听过的曲目"),
            (backup.podcastHistory.count, "集听过的播客")
        ]
        let date = backup.exportedAt.formatted(.dateTime.month().day())
        return "\(date)的备份\n" + counts.filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: "、")
    }
}

private struct ExportedFile: Identifiable {
    let url: URL

    var id: URL { url }
}

private struct Notice: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// The system share sheet: save to Files, AirDrop, mail.
private struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
