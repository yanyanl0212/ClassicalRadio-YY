import SwiftUI
import UIKit

/// 电台「曲目列表」窗口：这个台与全部听过的曲目
struct LiveTracksView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var player: AudioPlayerManager

    @State private var isHoveringCloseButton = false

    var body: some View {
        NavigationStack {
            TrackHistoryList(stationID: player.currentItem.flatMap { $0.isLive ? $0.subscriptionID : nil })
                .navigationTitle("曲目列表")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        nativeCloseButton
                    }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .tint(AppTheme.utilitySlate)
    }

    /// 与电台、播客字幕详情窗口完全统一的左上角深海蓝灰关闭按钮
    private var nativeCloseButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark.circle.fill")
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(isHoveringCloseButton ? AppTheme.textPrimary : AppTheme.utilitySlate)
                .frame(width: 32, height: 32)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHoveringCloseButton = $0 }
        .help("关闭")
        .accessibilityLabel("关闭")
    }
}

/// Tracks the user heard, by day. With a station, it starts on that station and can switch to all of them.
struct TrackHistoryList: View {
    private enum Scope {
        case station
        case all
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    let stationID: UUID?

    @Environment(\.openURL) private var openURL
    @ObservedObject private var history = TrackHistoryStore.shared
    @ObservedObject private var favorites = FavoriteTrackStore.shared

    @State private var scope = Scope.station
    @State private var isListCopied = false
    @State private var openingAppleMusicID: UUID?
    @State private var isShowingFavorites = false
    @State private var isConfirmingClear = false

    private var shownStationID: UUID? {
        scope == .station ? stationID : nil
    }

    private var entries: [TrackHistoryEntry] {
        if let shownStationID {
            return history.entries(for: shownStationID)
        }
        return history.entries
    }

    private var days: [(day: Date, entries: [TrackHistoryEntry])] {
        Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.timestamp) }
            .sorted { $0.key > $1.key }
            .map { (day: $0.key, entries: $0.value) }
    }

    var body: some View {
        VStack(spacing: 0) {
            if stationID != nil {
                Picker("范围", selection: $scope) {
                    Text("这个台").tag(Scope.station)
                    Text("全部听过").tag(Scope.all)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }

            if entries.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(days, id: \.day) { day in
                        Section(Self.dayTitle(day.day)) {
                            ForEach(day.entries) { entry in
                                row(entry)
                            }
                            .onDelete { offsets in
                                offsets.map { day.entries[$0] }.forEach(history.remove)
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 14) {
                // Plain words, not a menu: nothing here is hidden behind a tap.
                Button(isListCopied ? "已复制" : "复制列表") {
                    UIPasteboard.general.string = listText
                    isListCopied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        isListCopied = false
                    }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(isListCopied ? AppTheme.statusPositive : AppTheme.utilitySlate)
                .disabled(entries.isEmpty)

                Button("清空", role: .destructive) {
                    isConfirmingClear = true
                }
                .font(.footnote.weight(.semibold))
                .disabled(entries.isEmpty)

                Button {
                    isShowingFavorites = true
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(AppTheme.favoriteRed)
                        if !favorites.tracks.isEmpty {
                            Text("\(favorites.tracks.count)")
                                .foregroundStyle(AppTheme.utilitySlate)
                        }
                    }
                    .font(.footnote.weight(.semibold))
                }
                .accessibilityLabel("收藏曲目")
                }
            }
        }
        .sheet(isPresented: $isShowingFavorites) {
            FavoriteTracksView()
        }
        .alert(shownStationID == nil ? "清空听过的曲目？" : "清空这个台听过的曲目？", isPresented: $isConfirmingClear) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                history.clear(stationID: shownStationID)
            }
        } message: {
            Text("收藏的曲目会保留。")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "music.note.list")
                .font(.title3)
                .foregroundStyle(.secondary.opacity(0.6))
            Text("还没有曲目")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
            Text("听电台时，放过的曲目会记在这里。有些电台不提供曲目。")
                .font(.caption2)
                .foregroundStyle(.secondary.opacity(0.8))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var listText: String {
        entries
            .map { "[\($0.timestamp.formatted(date: .numeric, time: .shortened))] \($0.title) — \($0.stationName)" }
            .joined(separator: "\n")
    }

    private func row(_ entry: TrackHistoryEntry) -> some View {
        let track = TrackTitleParts(entry.title)
        let isSaved = favorites.isFavorited(rawTitle: entry.title, stationName: entry.stationName)
        let detail = [track.artist, shownStationID == nil ? entry.stationName : nil]
            .compactMap { $0 }
            .joined(separator: " · ")
        // Known only for rows opened before. Looking every row up ahead would be a request per row.
        let isMissing = favorites.appleMusicLookup(for: entry.title)?.level == .searchFallback

        return HStack(spacing: 10) {
            CoverView(cover: Cover(name: entry.stationName, imageURL: entry.artworkURL))
                .frame(width: CoverView.smallSide, height: CoverView.smallSide)

            Text(Self.timeFormatter.string(from: entry.timestamp))
                .font(.caption.monospacedDigit())
                .foregroundStyle(AppTheme.textSecondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: track.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(2)
                if !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                if isMissing {
                    Text("点过，没找到")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary.opacity(0.8))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                openInAppleMusic(entry)
            } label: {
                Group {
                    if isMissing {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AppTheme.utilitySlate)
                            .frame(width: 20, height: 20)
                            .background(RoundedRectangle(cornerRadius: 5.5, style: .continuous).fill(AppTheme.utilitySoftBackground))
                    } else {
                        AppleMusicBadge(size: 20)
                    }
                }
                    .opacity(openingAppleMusicID == entry.id ? 0.35 : 1)
                    .frame(width: 34, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(openingAppleMusicID == entry.id)
            .accessibilityLabel(isMissing ? "去 Apple Music 搜" : "在 Apple Music 中打开")

            Button {
                favorites.toggleFavorite(rawTitle: entry.title, stationName: entry.stationName)
            } label: {
                Image(systemName: isSaved ? "heart.fill" : "heart")
                    .font(.system(size: 18))
                    .foregroundStyle(isSaved ? AppTheme.favoriteRed : AppTheme.utilitySlate)
                    .frame(width: 34, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isSaved ? "取消收藏曲目" : "收藏曲目")
        }
        .contextMenu {
            Button {
                UIPasteboard.general.string = entry.title
            } label: {
                Label("复制", systemImage: "doc.on.doc")
            }
        }
    }

    private func openInAppleMusic(_ entry: TrackHistoryEntry) {
        openingAppleMusicID = entry.id
        Task {
            let url = await favorites.resolveAppleMusicURLWithoutSaving(rawTitle: entry.title)
            if openingAppleMusicID == entry.id {
                openingAppleMusicID = nil
            }
            if let url {
                openURL(url)
            }
        }
    }

    static func dayTitle(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) {
            return "今天"
        }
        if Calendar.current.isDateInYesterday(day) {
            return "昨天"
        }
        return day.formatted(.dateTime.month().day())
    }
}
