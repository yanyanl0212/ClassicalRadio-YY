#if os(macOS)
import SwiftUI

/// Tracks the user heard, by day. With a station it starts on that station and can switch to all of them.
struct MacTrackHistoryList: View {
    private enum Scope {
        case station
        case all
    }

    let stationID: UUID?

    @Environment(\.openURL) private var openURL
    @ObservedObject private var history = TrackHistoryStore.shared
    @ObservedObject private var favorites = FavoriteTrackStore.shared

    @State private var scope = Scope.station
    @State private var isListCopied = false

    private var shownStationID: UUID? {
        scope == .station ? stationID : nil
    }

    /// The page has room for a column. In the panel the station goes after the performer.
    private var hasStationColumn: Bool {
        stationID == nil
    }

    private var entries: [TrackHistoryEntry] {
        shownStationID.map(history.entries(for:)) ?? history.entries
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if stationID != nil {
                    Picker("范围", selection: $scope) {
                        Text("这个台").tag(Scope.station)
                        Text("全部听过").tag(Scope.all)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                Spacer()
                Button(isListCopied ? "已复制" : "复制列表") {
                    MacPasteboard.copy(listText)
                    isListCopied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        isListCopied = false
                    }
                }
                .disabled(entries.isEmpty)
            }
            .controlSize(.small)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            if entries.isEmpty {
                ContentUnavailableView {
                    Label("还没有曲目", systemImage: "music.note.list")
                } description: {
                    Text("听电台时，放过的曲目会记在这里。有些电台不提供曲目。")
                }
            } else {
                List {
                    ForEach(MacDay.group(entries, by: \.timestamp), id: \.day) { day in
                        Section(MacDay.title(day.day)) {
                            ForEach(day.items, content: row)
                        }
                    }
                }
            }
        }
    }

    private var listText: String {
        entries
            .map { "[\($0.timestamp.formatted(date: .numeric, time: .shortened))] \($0.title) — \($0.stationName)" }
            .joined(separator: "\n")
    }

    private func row(for entry: TrackHistoryEntry) -> some View {
        let track = TrackTitleParts(entry.title)
        let isSaved = favorites.isFavorited(rawTitle: entry.title, stationName: entry.stationName)

        return MacRow { _ in
            HStack(spacing: 10) {
                Text(entry.timestamp, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute())
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
                CoverView(cover: Cover(name: entry.stationName, imageURL: entry.artworkURL))
                    .frame(width: 36, height: 36)
                MacRowText(
                    title: track.title,
                    detail: [track.artist, shownStationID == nil && !hasStationColumn ? entry.stationName : nil]
                        .compactMap { $0 }
                        .joined(separator: " · ")
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                if hasStationColumn {
                    Text(verbatim: entry.stationName)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(width: 150, alignment: .leading)
                }
            }
        } actions: { isHovered in
            HStack(spacing: 8) {
                if isHovered {
                    Button {
                        openInAppleMusic(entry)
                    } label: {
                        Image(systemName: "arrow.up.right")
                    }
                    .help("在 Apple Music 中打开")
                }
                if isHovered || isSaved {
                    MacHeartButton(isSaved: isSaved, label: isSaved ? "取消收藏曲目" : "收藏曲目") {
                        favorites.toggleFavorite(rawTitle: entry.title, stationName: entry.stationName)
                    }
                }
            }
            // Room kept for both, so the station column stays in line whichever show.
            .frame(width: 52, alignment: .trailing)
        }
        .contextMenu {
            Button(isSaved ? "取消收藏曲目" : "收藏曲目") {
                favorites.toggleFavorite(rawTitle: entry.title, stationName: entry.stationName)
            }
            Button("在 Apple Music 中打开") {
                openInAppleMusic(entry)
            }
            Button("复制曲名") {
                MacPasteboard.copy(entry.title)
            }
        }
    }

    private func openInAppleMusic(_ entry: TrackHistoryEntry) {
        Task {
            if let url = await favorites.resolveAppleMusicURLWithoutSaving(rawTitle: entry.title) {
                openURL(url)
            }
        }
    }
}
#endif
