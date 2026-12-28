import Foundation
import Combine
#if canImport(MusicKit)
import MusicKit
#endif

enum AppleMusicMarkStatus: String, Codable, Equatable {
    case pending
    case matchedLibrary
    case matchedPlaylist
    case needsManualOpen
    case unmatched

    var badgeText: String {
        switch self {
        case .pending:
            return "待匹配"
        case .matchedLibrary:
            return "已加入资料库"
        case .matchedPlaylist:
            return "已加入歌单"
        case .needsManualOpen:
            return "已匹配"
        case .unmatched:
            return "仅搜索兜底"
        }
    }

    var isMarked: Bool {
        self == .matchedLibrary || self == .matchedPlaylist
    }
}

/// 匹配可信度级别，帮助用户明确区分精准命中、近似版本与搜索兜底
enum AppleMusicMatchLevel: String, Codable, Equatable {
    case exactTrack
    case approximateVersion
    case searchFallback

    var shortBadge: String {
        switch self {
        case .exactTrack:
            return "精准单曲"
        case .approximateVersion:
            return "专辑近似"
        case .searchFallback:
            return "仅搜索兜底"
        }
    }

    var detailHint: String {
        switch self {
        case .exactTrack:
            return "精准匹配单曲，可直接前往 Apple Music 确认并收藏。"
        case .approximateVersion:
            return "近似匹配（需核对版本）：可能是同专辑其他乐章/合集收录，建议核对后再点收藏，或点「换词重搜」。"
        case .searchFallback:
            return "未找到高置信度单曲，将直接打开 Apple Music 搜索页方便手动挑选版本。"
        }
    }
}

struct FavoriteTrack: Identifiable, Codable, Equatable {
    var id: UUID
    var rawTitle: String
    var cleanedQuery: String
    var stationName: String
    var savedAt: Date
    var status: AppleMusicMarkStatus
    var matchLevel: AppleMusicMatchLevel?
    var matchedTrackName: String?
    var matchedArtistName: String?
    var matchedCollectionName: String?
    var appleMusicURLString: String?
    /// The album of the matched track. Only an exact match has one.
    var artworkURL: URL?
    var statusNote: String?

    init(
        id: UUID = UUID(),
        rawTitle: String,
        cleanedQuery: String? = nil,
        stationName: String,
        savedAt: Date = Date(),
        status: AppleMusicMarkStatus = .pending,
        matchLevel: AppleMusicMatchLevel? = nil,
        matchedTrackName: String? = nil,
        matchedArtistName: String? = nil,
        matchedCollectionName: String? = nil,
        appleMusicURLString: String? = nil,
        artworkURL: URL? = nil,
        statusNote: String? = nil
    ) {
        self.id = id
        self.rawTitle = rawTitle
        self.cleanedQuery = cleanedQuery ?? TrackTitleCleaner.clean(rawTitle)
        self.stationName = stationName
        self.savedAt = savedAt
        self.status = status
        self.matchLevel = matchLevel
        self.matchedTrackName = matchedTrackName
        self.matchedArtistName = matchedArtistName
        self.matchedCollectionName = matchedCollectionName
        self.appleMusicURLString = appleMusicURLString
        self.artworkURL = artworkURL
        self.statusNote = statusNote
    }

    var effectiveMatchLevel: AppleMusicMatchLevel {
        if let matchLevel { return matchLevel }
        if status.isMarked { return .exactTrack }
        if appleMusicURLString != nil && status == .needsManualOpen {
            return .approximateVersion
        }
        return .searchFallback
    }

    var formattedSavedDate: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: savedAt)
    }

    /// 优先返回匹配到的 Apple Music 曲目链接；若为搜索兜底则返回清洗后的搜索链接
    var appleMusicOpenURL: URL? {
        if effectiveMatchLevel != .searchFallback,
           let direct = appleMusicURLString,
           let url = URL(string: direct) {
            return url
        }
        return appleMusicSearchFallbackURL
    }

    var appleMusicSearchFallbackURL: URL? {
        let query = cleanedQuery.isEmpty ? TrackTitleCleaner.clean(rawTitle) : cleanedQuery
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return nil
        }
        return URL(string: "https://music.apple.com/search?term=\(encoded)")
    }
}

struct AppleMusicPlaylistSummary: Identifiable, Equatable {
    let id: String
    let name: String
    let description: String?
}

struct AppleMusicWriteResult {
    let success: Bool
    let message: String?
}

@MainActor
final class FavoriteTrackStore: ObservableObject {
    static let shared = FavoriteTrackStore(matchesNewTracks: true)

    static let defaultPlaylistName = "Classical Radio Picks"

    @Published private(set) var tracks: [FavoriteTrack] = []
    @Published private(set) var processingTrackIDs: Set<UUID> = []
    /// What Apple Music had for track names looked up since the app started.
    @Published private(set) var lookups: [String: AppleMusicLookup] = [:]

    private let storageKey = "classical_radio_favorite_tracks_v1"
    private let defaults: UserDefaults
    /// Off for a store made in a test, which would otherwise search the network by itself.
    private let matchesNewTracks: Bool
    private var isMatchingPendingTracks = false
    private var runningLookups: [String: Task<AppleMusicLookup, Never>] = [:]

    init(defaults: UserDefaults = .standard, matchesNewTracks: Bool = false) {
        self.defaults = defaults
        self.matchesNewTracks = matchesNewTracks
        load()
    }

    func existingTrack(rawTitle: String, stationName: String) -> FavoriteTrack? {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return tracks.first {
            $0.rawTitle.caseInsensitiveCompare(trimmed) == .orderedSame &&
            $0.stationName.caseInsensitiveCompare(stationName) == .orderedSame
        }
    }

    /// Adds the tracks of a backup that are not saved yet. Returns how many were added.
    @discardableResult
    func restore(_ backup: [FavoriteTrack]) -> Int {
        let missing = backup.filter { existingTrack(rawTitle: $0.rawTitle, stationName: $0.stationName) == nil }
        tracks.append(contentsOf: missing)
        tracks.sort { $0.savedAt > $1.savedAt }
        save()
        return missing.count
    }

    func isFavorited(rawTitle: String?, stationName: String?) -> Bool {
        guard let rawTitle, !rawTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let stationName else { return false }
        return existingTrack(rawTitle: rawTitle, stationName: stationName) != nil
    }

    @discardableResult
    func saveOrFetch(rawTitle: String, stationName: String) -> FavoriteTrack {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = existingTrack(rawTitle: trimmed, stationName: stationName) {
            return existing
        }
        let item = FavoriteTrack(rawTitle: trimmed, stationName: stationName)
        tracks.insert(item, at: 0)
        save()
        matchNewTrack(item.id)
        return item
    }

    @discardableResult
    func toggleFavorite(rawTitle: String, stationName: String) -> Bool {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if let existing = existingTrack(rawTitle: trimmed, stationName: stationName) {
            delete(existing)
            return false
        }
        let item = FavoriteTrack(rawTitle: trimmed, stationName: stationName)
        tracks.insert(item, at: 0)
        save()
        matchNewTrack(item.id)
        return true
    }

    func delete(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) {
            tracks.remove(at: index)
        }
        save()
    }

    func delete(_ track: FavoriteTrack) {
        tracks.removeAll { $0.id == track.id }
        save()
    }

    func copyText(for track: FavoriteTrack) -> String {
        "\(track.rawTitle) — \(track.stationName)"
    }

    // MARK: - 一键匹配并打开 Apple Music（支持换词重搜）

    /// 标准打开/匹配流程：若已有有效匹配链接直接返回；否则执行两级精准匹配
    func openOrMarkInAppleMusic(trackID: UUID, addToPlaylist: Bool = false) async -> AppleMusicOpenResult {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else {
            return AppleMusicOpenResult(urlToOpen: nil, didWriteDirectly: false)
        }

        let existing = tracks[index]
        #if os(macOS)
        if existing.matchLevel != nil,
           existing.effectiveMatchLevel != .searchFallback,
           let direct = existing.appleMusicURLString,
           let url = URL(string: direct) {
            return AppleMusicOpenResult(urlToOpen: url, didWriteDirectly: false)
        }
        #endif

        return await runSearchAndMark(trackID: trackID, useBroadQueryOnly: false, addToPlaylist: addToPlaylist)
    }

    /// 仅在后台执行 Apple Music / iTunes 曲库检索与打分，不弹窗请求写入权限、不自动跳转 App
    /// Returns false when the search service could not be reached. The track then stays pending.
    @discardableResult
    func matchTrackInBackground(trackID: UUID, useBroadQueryOnly: Bool) async -> Bool {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else { return true }
        // A new search would drop the record that the track is already in the library.
        guard !tracks[index].status.isMarked, !processingTrackIDs.contains(trackID) else { return true }

        processingTrackIDs.insert(trackID)
        defer { processingTrackIDs.remove(trackID) }

        let parsed = TrackTitleCleaner.parse(tracks[index].rawTitle)
        let activeQuery = useBroadQueryOnly ? parsed.broadSearchQuery : parsed.exactSearchQuery
        updateTrack(id: trackID) { track in
            track.cleanedQuery = activeQuery
        }

        let queries: [String] = useBroadQueryOnly
            ? [parsed.broadSearchQuery]
            : Array(NSOrderedSet(array: [parsed.exactSearchQuery, parsed.broadSearchQuery]).compactMap { $0 as? String })

        var allCandidates: [CatalogCandidate] = []
        var seenURLs = Set<String>()

        for q in queries where !q.isEmpty {
            guard let fetched = await AppleMusicCatalog.candidates(query: q) else {
                updateTrack(id: trackID) { track in
                    track.status = .pending
                    track.matchLevel = nil
                    track.statusNote = "没连上 Apple Music，下次打开这页会自动再查。"
                }
                return false
            }
            for item in fetched {
                let dedupKey = item.viewURL ?? "\(item.trackName)|\(item.artistName)"
                if seenURLs.insert(dedupKey).inserted {
                    allCandidates.append(item)
                }
            }
            if let earlyBest = CandidateScorer.selectBest(from: allCandidates, query: parsed),
               earlyBest.level == .exactTrack {
                _ = applyScoredResult(earlyBest, trackID: trackID, fallbackQuery: activeQuery)
                return true
            }
        }

        if let best = CandidateScorer.selectBest(from: allCandidates, query: parsed) {
            _ = applyScoredResult(best, trackID: trackID, fallbackQuery: activeQuery)
            return true
        }

        updateTrack(id: trackID) { track in
            track.status = .unmatched
            track.matchLevel = .searchFallback
            track.matchedTrackName = nil
            track.matchedArtistName = nil
            track.matchedCollectionName = nil
            track.appleMusicURLString = nil
            track.artworkURL = nil
            track.statusNote = useBroadQueryOnly
                ? "已用简化曲名「\(activeQuery)」重搜，未找到可靠单曲。"
                : "Apple Music 里没有找到这首。"
        }
        return true
    }

    /// 供「已收藏曲目」页进入时补跑尚无结果的条目
    /// One at a time, and stops at the first failure, because the search service limits requests.
    func matchPendingTracksIfNeeded() async {
        guard !isMatchingPendingTracks else { return }
        isMatchingPendingTracks = true
        defer { isMatchingPendingTracks = false }

        let pendingIDs = tracks.filter { $0.status == .pending && $0.matchLevel == nil }.map(\.id)
        for id in pendingIDs {
            guard await matchTrackInBackground(trackID: id, useBroadQueryOnly: false) else { return }
        }
    }

    #if os(iOS) && canImport(MusicKit)
    /// 请求 Apple Music 权限并读取用户已有歌单列表（用于加入指定歌单选择器）
    func loadUserPlaylists() async -> Result<[AppleMusicPlaylistSummary], Error> {
        let authStatus = await MusicAuthorization.request()
        guard authStatus == .authorized else {
            return .failure(NSError(
                domain: "ClassicalRadio.MusicKit",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "未获得 Apple Music 权限，请在系统设置中允许访问资料库。"]
            ))
        }
        do {
            let request = MusicLibraryRequest<Playlist>()
            let response = try await request.response()
            let summaries = response.items
                .filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .map {
                    AppleMusicPlaylistSummary(
                        id: $0.id.rawValue,
                        name: $0.name,
                        description: $0.standardDescription
                    )
                }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            return .success(summaries)
        } catch {
            return .failure(error)
        }
    }

    /// 将指定收藏曲目写入 Apple Music 总资料库（playlistID == nil）或指定歌单
    func addTrackToAppleMusic(trackID: UUID, playlistID: String?) async -> AppleMusicWriteResult {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else {
            return AppleMusicWriteResult(success: false, message: "未找到该曲目记录。")
        }
        guard !processingTrackIDs.contains(trackID) else {
            return AppleMusicWriteResult(success: false, message: "正在处理中，请稍候。")
        }

        processingTrackIDs.insert(trackID)
        defer { processingTrackIDs.remove(trackID) }

        let authStatus = await MusicAuthorization.request()
        guard authStatus == .authorized else {
            return AppleMusicWriteResult(success: false, message: "未获得 Apple Music 权限，请在系统设置中允许访问资料库。")
        }

        let parsed = TrackTitleCleaner.parse(tracks[index].rawTitle)
        do {
            let subscription = try await MusicSubscription.current
            guard subscription.canPlayCatalogContent else {
                return AppleMusicWriteResult(success: false, message: "当前账号没有 Apple Music 订阅，无法直接写入；请点「打开」前往操作。")
            }

            var searchRequest = MusicCatalogSearchRequest(term: parsed.exactSearchQuery, types: [Song.self])
            searchRequest.limit = 10
            var songs = Array(try await searchRequest.response().songs)
            if songs.isEmpty && !parsed.broadSearchQuery.isEmpty && parsed.broadSearchQuery != parsed.exactSearchQuery {
                var broadRequest = MusicCatalogSearchRequest(term: parsed.broadSearchQuery, types: [Song.self])
                broadRequest.limit = 10
                songs = Array(try await broadRequest.response().songs)
            }
            guard !songs.isEmpty else {
                return AppleMusicWriteResult(success: false, message: "未在 Apple Music 中找到可写入的单曲。")
            }

            let candidates = songs.map {
                CatalogCandidate(
                    trackName: $0.title,
                    artistName: $0.artistName,
                    collectionName: $0.albumTitle ?? "",
                    viewURL: $0.url?.absoluteString
                )
            }
            guard let best = CandidateScorer.selectBest(from: candidates, query: parsed),
                  best.level == .exactTrack,
                  let matchedSong = songs.first(where: { $0.url?.absoluteString == best.candidate.viewURL }) else {
                return AppleMusicWriteResult(success: false, message: "未匹配到足够准确的单曲，请点「打开」手动确认。")
            }

            if let playlistID {
                let playlistRequest = MusicLibraryRequest<Playlist>()
                let playlists = try await playlistRequest.response().items
                guard let target = playlists.first(where: { $0.id.rawValue == playlistID }) else {
                    return AppleMusicWriteResult(success: false, message: "未找到所选歌单，可能已被删除。")
                }
                try await MusicLibrary.shared.add(matchedSong, to: target)
                updateTrack(id: trackID) { track in
                    track.status = .matchedPlaylist
                    track.matchLevel = .exactTrack
                    track.matchedTrackName = matchedSong.title
                    track.matchedArtistName = matchedSong.artistName
                    track.matchedCollectionName = matchedSong.albumTitle
                    track.appleMusicURLString = matchedSong.url?.absoluteString
                    track.artworkURL = matchedSong.artwork?.url(width: 600, height: 600)
                    track.statusNote = "已加入歌单：\(target.name)"
                }
                return AppleMusicWriteResult(success: true, message: "已加入歌单「\(target.name)」。")
            } else {
                try await MusicLibrary.shared.add(matchedSong)
                updateTrack(id: trackID) { track in
                    track.status = .matchedLibrary
                    track.matchLevel = .exactTrack
                    track.matchedTrackName = matchedSong.title
                    track.matchedArtistName = matchedSong.artistName
                    track.matchedCollectionName = matchedSong.albumTitle
                    track.appleMusicURLString = matchedSong.url?.absoluteString
                    track.artworkURL = matchedSong.artwork?.url(width: 600, height: 600)
                    track.statusNote = nil
                }
                return AppleMusicWriteResult(success: true, message: "已加入 Apple Music 资料库。")
            }
        } catch {
            let nsError = error as NSError
            print("[AppleMusicWrite] error=\(String(describing: error)) domain=\(nsError.domain) code=\(nsError.code) userInfo=\(nsError.userInfo)")
            let detail: String
            if let desc = nsError.userInfo[NSLocalizedFailureReasonErrorKey] as? String, !desc.isEmpty {
                detail = desc
            } else if nsError.localizedDescription.isEmpty || nsError.localizedDescription == "未知错误" {
                detail = "无法写入（\(nsError.domain) \(nsError.code)）。免费 Apple ID 签名通常缺少 MusicKit 权限，请先点「打开」到 Apple Music 中手动添加。"
            } else {
                detail = nsError.localizedDescription
            }
            return AppleMusicWriteResult(success: false, message: detail)
        }
    }
    #endif

    /// 「换词重搜（去掉乐章/副标题）」：强制使用精简作品词重新打分检索并更新匹配状态
    func retryWithBroadQuery(trackID: UUID) async -> AppleMusicOpenResult {
        await runSearchAndMark(trackID: trackID, useBroadQueryOnly: true, addToPlaylist: false)
    }

    /// Looks a track up in Apple Music without saving it or touching the saved tracks.
    func resolveAppleMusicURLWithoutSaving(rawTitle: String) async -> URL? {
        await lookUpInAppleMusic(rawTitle: rawTitle)?.url
    }

    func appleMusicLookup(for rawTitle: String) -> AppleMusicLookup? {
        lookups[rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)]
    }

    /// Tries the full name, then the name without movement and subtitle. Nil only for an empty name.
    @discardableResult
    func lookUpInAppleMusic(rawTitle: String) async -> AppleMusicLookup? {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let known = lookups[trimmed] {
            return known
        }
        // The player asks for every new track, and the track card may ask for the same one meanwhile.
        if let running = runningLookups[trimmed] {
            return await running.value
        }
        let task = Task { await search(trimmed) }
        runningLookups[trimmed] = task
        let lookup = await task.value
        runningLookups[trimmed] = nil
        return lookup
    }

    private func search(_ trimmed: String) async -> AppleMusicLookup {
        let parsed = TrackTitleCleaner.parse(trimmed)
        let queries = Array(
            NSOrderedSet(array: [parsed.exactSearchQuery, parsed.broadSearchQuery])
                .compactMap { $0 as? String }
        ).filter { !$0.isEmpty }

        var allCandidates: [CatalogCandidate] = []
        var seenURLs = Set<String>()
        var didReachService = true
        var best: ScoredCandidate?

        for q in queries {
            let fetched = await AppleMusicCatalog.candidates(query: q)
            didReachService = didReachService && fetched != nil
            for item in fetched ?? [] {
                let dedupKey = item.viewURL ?? "\(item.trackName)|\(item.artistName)"
                if seenURLs.insert(dedupKey).inserted {
                    allCandidates.append(item)
                }
            }
            best = CandidateScorer.selectBest(from: allCandidates, query: parsed)
            if best?.level == .exactTrack {
                break
            }
        }

        let lookup: AppleMusicLookup
        if let best, best.level != .searchFallback, let url = best.candidate.viewURL.flatMap(URL.init(string:)) {
            lookup = AppleMusicLookup(
                level: best.level,
                url: url,
                matchedTitle: [best.candidate.trackName, best.candidate.artistName]
                    .filter { !$0.isEmpty }
                    .joined(separator: " — "),
                artworkURL: best.candidate.artworkURL
            )
        } else {
            // The short name finds more in Apple Music's own search than one with a movement number.
            let query = parsed.broadSearchQuery.isEmpty ? trimmed : parsed.broadSearchQuery
            let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            lookup = AppleMusicLookup(
                level: .searchFallback,
                url: URL(string: "https://music.apple.com/search?term=\(encoded)"),
                matchedTitle: nil
            )
        }
        // An answer from a failed request is not kept, so the next try asks again.
        if didReachService {
            lookups[trimmed] = lookup
        }
        return lookup
    }

    private func runSearchAndMark(
        trackID: UUID,
        useBroadQueryOnly: Bool,
        addToPlaylist: Bool
    ) async -> AppleMusicOpenResult {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else {
            return AppleMusicOpenResult(urlToOpen: nil, didWriteDirectly: false)
        }
        guard !processingTrackIDs.contains(trackID) else {
            return AppleMusicOpenResult(urlToOpen: tracks[index].appleMusicOpenURL, didWriteDirectly: false)
        }

        processingTrackIDs.insert(trackID)
        defer { processingTrackIDs.remove(trackID) }

        let parsed = TrackTitleCleaner.parse(tracks[index].rawTitle)
        let activeQuery = useBroadQueryOnly ? parsed.broadSearchQuery : parsed.exactSearchQuery
        updateTrack(id: trackID) { track in
            track.cleanedQuery = activeQuery
        }

        // 1. iOS 端且用户有付费 MusicKit 直写能力时，先尝试精准匹配并写入资料库/歌单
        #if os(iOS) && canImport(MusicKit)
        if !useBroadQueryOnly {
            let authStatus = await MusicAuthorization.request()
            if authStatus == .authorized {
                if let directResult = await tryMusicKitDirectWrite(
                    trackID: trackID,
                    parsed: parsed,
                    addToPlaylist: addToPlaylist
                ) {
                    return directResult
                }
            }
        }
        #endif

        // 2. 两级曲库检索 + 候选打分校验（先精确「作曲家 + 完整曲目/乐章名」，再退化为「作品名 + 精简关键词」）
        let queries: [String] = useBroadQueryOnly
            ? [parsed.broadSearchQuery]
            : Array(NSOrderedSet(array: [parsed.exactSearchQuery, parsed.broadSearchQuery]).compactMap { $0 as? String })

        var allCandidates: [CatalogCandidate] = []
        var seenURLs = Set<String>()

        for q in queries where !q.isEmpty {
            let fetched = await AppleMusicCatalog.candidates(query: q) ?? []
            for item in fetched {
                let dedupKey = item.viewURL ?? "\(item.trackName)|\(item.artistName)"
                if !seenURLs.contains(dedupKey) {
                    seenURLs.insert(dedupKey)
                    allCandidates.append(item)
                }
            }
            // 第一轮精确查询就出现高分精准单曲时，无需再做退化查询
            if let earlyBest = CandidateScorer.selectBest(from: allCandidates, query: parsed),
               earlyBest.level == .exactTrack {
                return applyScoredResult(earlyBest, trackID: trackID, fallbackQuery: activeQuery)
            }
        }

        if let best = CandidateScorer.selectBest(from: allCandidates, query: parsed) {
            return applyScoredResult(best, trackID: trackID, fallbackQuery: activeQuery)
        }

        // 无高置信度候选：明确标记为「仅搜索兜底」，跳转 Apple Music 搜索页
        updateTrack(id: trackID) { track in
            track.status = .unmatched
            track.matchLevel = .searchFallback
            track.matchedTrackName = nil
            track.matchedArtistName = nil
            track.matchedCollectionName = nil
            track.appleMusicURLString = nil
            track.artworkURL = nil
            track.statusNote = useBroadQueryOnly
                ? "已用精简词「\(activeQuery)」重搜，未命中可靠单曲，将直接打开搜索页。"
                : "未找到高置信度单曲，将直接打开 Apple Music 搜索页。"
        }
        let searchURL = tracks.first(where: { $0.id == trackID })?.appleMusicSearchFallbackURL
        return AppleMusicOpenResult(urlToOpen: searchURL, didWriteDirectly: false)
    }

    private func matchNewTrack(_ trackID: UUID) {
        guard matchesNewTracks else { return }
        Task { await matchTrackInBackground(trackID: trackID, useBroadQueryOnly: false) }
    }

    private func applyScoredResult(
        _ best: ScoredCandidate,
        trackID: UUID,
        fallbackQuery: String
    ) -> AppleMusicOpenResult {
        updateTrack(id: trackID) { track in
            track.status = .needsManualOpen
            track.matchLevel = best.level
            track.matchedTrackName = best.candidate.trackName
            track.matchedArtistName = best.candidate.artistName
            track.matchedCollectionName = best.candidate.collectionName
            track.appleMusicURLString = best.candidate.viewURL
            track.artworkURL = best.level == .exactTrack ? best.candidate.artworkURL : nil
            track.statusNote = best.reason
            if track.cleanedQuery.isEmpty {
                track.cleanedQuery = fallbackQuery
            }
        }

        let targetURL = best.candidate.viewURL.flatMap(URL.init(string:))
            ?? tracks.first(where: { $0.id == trackID })?.appleMusicSearchFallbackURL
        return AppleMusicOpenResult(urlToOpen: targetURL, didWriteDirectly: false)
    }

    #if os(iOS) && canImport(MusicKit)
    private func tryMusicKitDirectWrite(
        trackID: UUID,
        parsed: ParsedTrackQuery,
        addToPlaylist: Bool
    ) async -> AppleMusicOpenResult? {
        do {
            var searchRequest = MusicCatalogSearchRequest(term: parsed.exactSearchQuery, types: [Song.self])
            searchRequest.limit = 10
            let songs = Array(try await searchRequest.response().songs)
            guard !songs.isEmpty else { return nil }

            let candidates = songs.map {
                CatalogCandidate(
                    trackName: $0.title,
                    artistName: $0.artistName,
                    collectionName: $0.albumTitle ?? "",
                    viewURL: $0.url?.absoluteString,
                    artworkURL: $0.artwork?.url(width: 600, height: 600)
                )
            }
            guard let best = CandidateScorer.selectBest(from: candidates, query: parsed),
                  let matchedSong = songs.first(where: { $0.url?.absoluteString == best.candidate.viewURL }) else {
                return nil
            }

            // 只有「精准单曲」才自动静默写入资料库；「专辑近似」交由用户跳转核对后再手动点收藏
            let subscription = try await MusicSubscription.current
            guard subscription.canPlayCatalogContent, best.level == .exactTrack else {
                return applyScoredResult(best, trackID: trackID, fallbackQuery: parsed.exactSearchQuery)
            }

            if addToPlaylist {
                try await addSongToClassicalPlaylist(matchedSong)
                updateTrack(id: trackID) { track in
                    track.status = .matchedPlaylist
                    track.matchLevel = .exactTrack
                    track.matchedTrackName = matchedSong.title
                    track.matchedArtistName = matchedSong.artistName
                    track.matchedCollectionName = matchedSong.albumTitle
                    track.appleMusicURLString = matchedSong.url?.absoluteString
                    track.artworkURL = matchedSong.artwork?.url(width: 600, height: 600)
                    track.statusNote = nil
                }
            } else {
                try await MusicLibrary.shared.add(matchedSong)
                updateTrack(id: trackID) { track in
                    track.status = .matchedLibrary
                    track.matchLevel = .exactTrack
                    track.matchedTrackName = matchedSong.title
                    track.matchedArtistName = matchedSong.artistName
                    track.matchedCollectionName = matchedSong.albumTitle
                    track.appleMusicURLString = matchedSong.url?.absoluteString
                    track.artworkURL = matchedSong.artwork?.url(width: 600, height: 600)
                    track.statusNote = nil
                }
            }
            return AppleMusicOpenResult(urlToOpen: nil, didWriteDirectly: true)
        } catch {
            return nil
        }
    }

    private func addSongToClassicalPlaylist(_ song: Song) async throws {
        var playlistRequest = MusicLibraryRequest<Playlist>()
        playlistRequest.filter(matching: \.name, equalTo: Self.defaultPlaylistName)
        let response = try await playlistRequest.response()

        if let existingPlaylist = response.items.first {
            try await MusicLibrary.shared.add(song, to: existingPlaylist)
        } else {
            _ = try await MusicLibrary.shared.createPlaylist(
                name: Self.defaultPlaylistName,
                description: "Saved from ClassicalRadio",
                items: [song]
            )
        }
    }
    #endif
    private func updateTrack(id: UUID, mutate: (inout FavoriteTrack) -> Void) {
        guard let idx = tracks.firstIndex(where: { $0.id == id }) else { return }
        mutate(&tracks[idx])
        save()
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              var decoded = try? JSONDecoder().decode([FavoriteTrack].self, from: data) else {
            return
        }
        // 为旧版本升级来的收藏曲目补充清晰状态，清理旧技术提示
        var didMigrate = false
        for idx in decoded.indices {
            if let note = decoded[idx].statusNote,
               note.contains("令牌") || note.contains("未授予") || note.contains("签名账号") {
                decoded[idx].statusNote = nil
                didMigrate = true
            }
            if decoded[idx].matchLevel == nil && decoded[idx].matchedTrackName != nil {
                // 用新版打分器即时重评旧匹配，避免旧误匹配继续显示为精准命中
                let parsed = TrackTitleCleaner.parse(decoded[idx].rawTitle)
                let cand = CatalogCandidate(
                    trackName: decoded[idx].matchedTrackName ?? "",
                    artistName: decoded[idx].matchedArtistName ?? "",
                    collectionName: decoded[idx].matchedCollectionName ?? "",
                    viewURL: decoded[idx].appleMusicURLString
                )
                if let reScored = CandidateScorer.selectBest(from: [cand], query: parsed) {
                    decoded[idx].matchLevel = reScored.level
                    decoded[idx].statusNote = reScored.reason
                } else {
                    decoded[idx].matchLevel = .searchFallback
                    decoded[idx].status = .unmatched
                    decoded[idx].matchedTrackName = nil
                    decoded[idx].matchedArtistName = nil
                    decoded[idx].appleMusicURLString = nil
                    decoded[idx].statusNote = "旧匹配可信度较低，已切为搜索兜底；可点「换词重搜」重新匹配。"
                }
                didMigrate = true
            }
        }
        tracks = decoded
        if didMigrate {
            save()
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(tracks) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
