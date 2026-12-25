import SwiftUI

/// 电台录音：点击播放，左滑删除
struct RecordingsList: View {
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var recorder = RadioRecorder.shared

    var body: some View {
        if recorder.recordings.isEmpty {
            ContentUnavailableView {
                Label("还没有录音", systemImage: "waveform")
            } description: {
                Text("听电台时点播放栏的「录音」，再点一下就保存在这里。")
            }
        } else {
            List {
                Section {
                    ForEach(recorder.recordings) { recording in
                        row(for: recording)
                    }
                    .onDelete { offsets in
                        offsets.map { recorder.recordings[$0] }.forEach(delete)
                    }
                } footer: {
                    Text("共 \(PodcastDownloadStore.sizeText(recorder.totalBytes))。录音不会自动删除，左滑可以删掉。")
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    @ViewBuilder
    private func row(for recording: Recording) -> some View {
        if let duration = recording.duration {
            let isCurrent = player.currentItem?.isPlaying(recording) == true
            SavedAudioRow(
                title: recording.title,
                detail: "\(AudioPlayerManager.formatTime(duration)) · \(recorder.sizeText(for: recording))",
                tint: AppTheme.radioPrimary,
                isCurrent: isCurrent,
                isPlaying: isCurrent && player.isPlaying
            ) {
                player.playRecording(recording)
            }
        } else {
            HStack {
                Text(verbatim: recording.title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text(recorder.startedAt == recording.startedAt ? "正在录" : "正在保存")
                    .font(.caption)
                    .foregroundStyle(AppTheme.liveBadge)
            }
            .padding(.vertical, 8)
            .deleteDisabled(true)
        }
    }

    private func delete(_ recording: Recording) {
        if player.currentItem?.isPlaying(recording) == true {
            player.stop()
        }
        recorder.delete(recording)
    }
}
