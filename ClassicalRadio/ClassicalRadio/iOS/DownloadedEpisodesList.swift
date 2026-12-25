import SwiftUI

/// 缓存在手机里的播客单集：没网也能听
struct DownloadedEpisodesList: View {
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var downloads = PodcastDownloadStore.shared
    @State private var isConfirmingDeleteAll = false

    var body: some View {
        Group {
            if downloads.episodes.isEmpty && downloads.downloading.isEmpty {
                ContentUnavailableView {
                    Label("还没有缓存的播客", systemImage: "arrow.down.circle")
                } description: {
                    Text("在单集列表里点下载按钮，没网时也能听。")
                }
            } else {
                List {
                    if !downloads.downloading.isEmpty {
                        Section("正在下载") {
                            ForEach(downloads.downloading) { entry in
                                downloadingRow(for: entry)
                            }
                        }
                    }

                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("已用 \(PodcastDownloadStore.sizeText(downloads.totalBytes)) / \(PodcastDownloadStore.sizeText(downloads.limitBytes))")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Button("清空", role: .destructive) {
                                    isConfirmingDeleteAll = true
                                }
                                .font(.subheadline)
                                .buttonStyle(.borderless)
                                .disabled(downloads.episodes.isEmpty)
                            }
                            ProgressView(value: min(1, Double(downloads.totalBytes) / Double(downloads.limitBytes)))
                                .tint(AppTheme.utilitySlate)
                        }
                        .padding(.vertical, 4)
                    } footer: {
                        Text("满了会自动删掉最久没听的。")
                    }

                    Section {
                        ForEach(downloads.episodes) { entry in
                            row(for: entry)
                        }
                        .onDelete { offsets in
                            offsets.map { downloads.episodes[$0] }.forEach(downloads.delete)
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .onAppear {
            downloads.refresh()
        }
        .showsDownloadErrors()
        .alert("清空缓存的播客？", isPresented: $isConfirmingDeleteAll) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                downloads.deleteAll()
            }
        } message: {
            Text("收藏和播放进度会保留，要听时可以重新下载。")
        }
    }

    private func downloadingRow(for entry: DownloadedEpisode) -> some View {
        let progress = downloads.progress[entry.id] ?? 0

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: entry.episode.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(2)
                Text(verbatim: "\(entry.podcastName) · \(Int(progress * 100))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            CancelDownloadButton(progress: progress) {
                downloads.cancelDownload(of: entry.episode)
            }
        }
        .padding(.vertical, 4)
    }

    private func row(for entry: DownloadedEpisode) -> some View {
        let isCurrent = player.currentItem?.subscriptionID == entry.subscriptionID
            && player.currentItem?.episodeID == entry.episode.id
        let position = player.resumePosition(subscriptionID: entry.subscriptionID, episodeID: entry.episode.id)

        return SavedAudioRow(
            title: entry.episode.title,
            detail: [
                entry.podcastName,
                downloads.sizeText(for: entry),
                position.map { "听到 \(AudioPlayerManager.formatTime($0))" }
            ].compactMap { $0 }.joined(separator: " · "),
            tint: AppTheme.podcastPrimary,
            isCurrent: isCurrent,
            isPlaying: isCurrent && player.isPlaying
        ) {
            player.playDownload(entry)
        }
    }
}

/// 下载进度圈，点一下取消
struct CancelDownloadButton: View {
    let progress: Double
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().stroke(AppTheme.utilitySoftBackground, lineWidth: 3)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(AppTheme.utilitySlate, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "stop.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(AppTheme.utilitySlate)
            }
            .frame(width: 24, height: 24)
            .frame(width: 28, height: 28)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("取消下载")
    }
}

extension View {
    func showsDownloadErrors() -> some View {
        modifier(DownloadErrorAlert())
    }
}

private struct DownloadErrorAlert: ViewModifier {
    @ObservedObject private var downloads = PodcastDownloadStore.shared

    func body(content: Content) -> some View {
        content
            .alert("下载失败", isPresented: Binding(
                get: { downloads.errorMessage != nil },
                set: { if !$0 { downloads.errorMessage = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(downloads.errorMessage ?? "")
            }
    }
}

/// 缓存播客和电台录音共用的一行
struct SavedAudioRow: View {
    let title: String
    let detail: String
    let tint: Color
    let isCurrent: Bool
    let isPlaying: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(isCurrent ? tint : AppTheme.textPrimary)
                        .lineLimit(2)
                    Text(verbatim: detail)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle")
                    .font(.system(size: 24))
                    .foregroundStyle(isCurrent ? tint : AppTheme.utilitySlate)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
    }
}
