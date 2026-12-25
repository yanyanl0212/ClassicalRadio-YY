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

// MARK: - 古典乐 / 影视原声标题解析与精准打分引擎

struct ParsedTrackQuery {
    let rawTitle: String
    let composerOrArtist: String?
    let fullWorkTitle: String
    let exactSearchQuery: String
    let broadSearchQuery: String
    let composerTokens: Set<String>
    let workTokens: Set<String>
    let broadWorkTokens: Set<String>
    let movementNumbers: Set<String>
    let opusNumbers: Set<String>
    let tempoWords: Set<String>
    let wantsMainTheme: Bool
}

enum TrackTitleCleaner {
    private static let removablePatterns: [String] = [
        #"(?i)\bnow\s+playing\s*[:\-–—]?\s*"#,
        #"(?i)\bplaying\s*[:\-–—]\s*"#,
        #"(?i)\bon\s+air\s*[:\-–—]?\s*"#,
        #"(?i)\[\s*live[^\]]*\]"#,
        #"(?i)\(\s*live[^\)]*\)"#,
        #"(?i)\(\s*remastered[^\)]*\)"#,
        #"(?i)\[\s*remastered[^\]]*\]"#,
        #"(?i)\s*[-–—|]\s*(wqxr|classic\s*fm|radio\s*swiss\s*classic|bbc\s*radio\s*3|wfan|wcpe).*$"#,
        #"(?i)^(wqxr|classic\s*fm|radio\s*swiss\s*classic|bbc\s*radio\s*3|wcpe)\s*[:\-–—|]\s*"#
    ]

    private static let genericArtists: Set<String> = [
        "anon", "anonymous", "traditional", "trad", "various", "various artists",
        "unknown", "classical", "orchestra", "choir"
    ]

    private static let stopWords: Set<String> = [
        "the", "of", "in", "a", "an", "and", "from", "for", "to", "by", "on", "at",
        "with", "no", "op", "opus", "major", "minor", "flat", "sharp", "arr", "trans",
        "feat", "ft", "anon", "anonymous", "traditional", "various"
    ]

    private static let tempoVocabulary: Set<String> = [
        "allegro", "adagio", "andante", "largo", "presto", "vivace", "moderato",
        "allegretto", "andantino", "lento", "scherzo", "minuet", "menuetto",
        "rondo", "finale", "maestoso", "molto", "cantabile", "grazioso"
    ]

    static func clean(_ raw: String) -> String {
        parse(raw).exactSearchQuery
    }

    static func broadQuery(from raw: String) -> String {
        parse(raw).broadSearchQuery
    }

    static func parse(_ raw: String) -> ParsedTrackQuery {
        var text = raw
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "“", with: "\"")
            .replacingOccurrences(of: "”", with: "\"")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        for pattern in removablePatterns {
            text = text.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // 拆分成「作曲家/艺人」与「完整作品/乐章名」
        let parts = text
            .components(separatedBy: " - ")
            .map { $0.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "'\""))) }
            .filter { !$0.isEmpty }

        var composer: String?
        var workFull: String

        if parts.count >= 2 {
            let firstCandidate = parts[0]
            let rest = parts.dropFirst().joined(separator: " ")
            if genericArtists.contains(firstCandidate.lowercased()) {
                composer = nil
                workFull = rest
            } else {
                composer = firstCandidate
                workFull = rest
            }
        } else if let colonRange = text.range(of: ":") {
            let left = String(text[..<colonRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let right = String(text[colonRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !left.isEmpty, !right.isEmpty, left.split(separator: " ").count <= 4,
               !genericArtists.contains(left.lowercased()) {
                composer = left
                workFull = right
            } else {
                composer = nil
                workFull = text
            }
        } else {
            composer = nil
            workFull = text
        }

        workFull = workFull
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "|", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let lowerFull = workFull.lowercased()
        let wantsMainTheme = lowerFull.contains("main theme")
            || lowerFull.contains("main title")
            || lowerFull.contains("theme from")
            || lowerFull.split(separator: " ").contains("theme")

        // 去掉括号注释、乐章编号（I./II./2nd Movement/Allegro 等）和副标题，构造「换词重搜」精简词
        let broadWork = stripMovementsAndSubtitles(from: workFull)

        let exactQuery: String = {
            let joined = [composer, workFull].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
            return limitLength(joined, maxLen: 96)
        }()

        let broadQuery: String = {
            let targetWork = broadWork.isEmpty ? workFull : broadWork
            let joined: String
            if let composer, !composer.isEmpty {
                let surname = composer.split(separator: " ").last.map(String.init) ?? composer
                joined = "\(surname) \(targetWork)"
            } else {
                joined = targetWork
            }
            return limitLength(joined, maxLen: 72)
        }()

        let composerTokens = significantTokens(from: composer ?? "")
        let workTokens = significantTokens(from: workFull)
        let broadWorkTokens = significantTokens(from: broadWork.isEmpty ? workFull : broadWork)
        let movementNumbers = extractMovementNumbers(from: workFull)
        let opusNumbers = extractOpusOrCatalogNumbers(from: workFull)
        let tempoWords = Set(rawWords(from: workFull).filter { tempoVocabulary.contains($0) })

        return ParsedTrackQuery(
            rawTitle: raw,
            composerOrArtist: composer,
            fullWorkTitle: workFull,
            exactSearchQuery: exactQuery.isEmpty ? raw : exactQuery,
            broadSearchQuery: broadQuery.isEmpty ? exactQuery : broadQuery,
            composerTokens: composerTokens,
            workTokens: workTokens,
            broadWorkTokens: broadWorkTokens,
            movementNumbers: movementNumbers,
            opusNumbers: opusNumbers,
            tempoWords: tempoWords,
            wantsMainTheme: wantsMainTheme
        )
    }

    private static func stripMovementsAndSubtitles(from text: String) -> String {
        var result = text
        let stripPatterns: [String] = [
            #"\([^)]*\)"#,
            #"\[[^\]]*\]"#,
            #"(?i)\b(mvt\.?|mov\.?|movement)\s*[0-9ivx]+\b.*$"#,
            #"(?i)\b(1st|2nd|3rd|4th|5th)\s+movement\b.*$"#,
            #"(?i)\b(i|ii|iii|iv|v)\.\s*[a-zA-Z\s]+$"#,
            #"(?i)[,:]\s*(allegro|adagio|andante|largo|presto|vivace|moderato|scherzo|rondo|finale|molto|allegretto).*$"#,
            #"(?i)\b(op\.?|bwv|k\.?|kv|hob\.?|rv|d\.?)\s*[0-9a-zA-Z]+.*$"#
        ]
        for pattern in stripPatterns {
            result = result.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        result = result
            .replacingOccurrences(of: " - ", with: " ")
            .replacingOccurrences(of: ":", with: " ")
            .replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // 若清理后太短则退回前 5 个词
        if result.count < 4 {
            let words = text.split(separator: " ").prefix(5).map(String.init)
            return words.joined(separator: " ")
        }
        return result
    }

    private static func limitLength(_ text: String, maxLen: Int) -> String {
        guard text.count > maxLen else { return text }
        let prefix = String(text.prefix(maxLen))
        if let lastSpace = prefix.lastIndex(of: " ") {
            return String(prefix[..<lastSpace])
        }
        return prefix
    }

    static func rawWords(from text: String) -> [String] {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let cleaned = folded.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(cleaned)
            .split(separator: " ")
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    static func significantTokens(from text: String) -> Set<String> {
        Set(rawWords(from: text).filter { $0.count >= 2 && !stopWords.contains($0) })
    }

    static func extractMovementNumbers(from text: String) -> Set<String> {
        let lower = text.lowercased()
        var found = Set<String>()
        let romanMap: [(String, String)] = [
            (#"\b(i\.|1st\s+movement|movement\s+1|mvt\.?\s*1)\b"#, "1"),
            (#"\b(ii\.|2nd\s+movement|movement\s+2|mvt\.?\s*2)\b"#, "2"),
            (#"\b(iii\.|3rd\s+movement|movement\s+3|mvt\.?\s*3)\b"#, "3"),
            (#"\b(iv\.|4th\s+movement|movement\s+4|mvt\.?\s*4)\b"#, "4"),
            (#"\b(v\.|5th\s+movement|movement\s+5|mvt\.?\s*5)\b"#, "5")
        ]
        for (pattern, num) in romanMap {
            if lower.range(of: pattern, options: .regularExpression) != nil {
                found.insert(num)
            }
        }
        return found
    }

    static func extractOpusOrCatalogNumbers(from text: String) -> Set<String> {
        let lower = text.lowercased()
        let pattern = #"\b(?:no\.?|op\.?|bwv|kv?|rv|hob\.?)\s*(\d+)\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsRange = NSRange(lower.startIndex..., in: lower)
        var results = Set<String>()
        for match in regex.matches(in: lower, range: nsRange) {
            if let range = Range(match.range, in: lower) {
                let normalized = lower[range].replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
                    .replacingOccurrences(of: ".", with: "")
                results.insert(normalized)
            }
        }
        return results
    }
}

private struct CatalogCandidate {
    let trackName: String
    let artistName: String
    let collectionName: String
    let viewURL: String?
}

private struct ScoredCandidate {
    let candidate: CatalogCandidate
    let score: Double
    let level: AppleMusicMatchLevel
    let reason: String?
}

private enum CandidateScorer {
    private static let compilationKeywords = [
        "essential", "greatest hits", "best of", "100 ", "50 ", "top 50", "top 100",
        "anthology", "ultimate", "collection", "complete works", "moods", "relaxing classical"
    ]

    static func selectBest(
        from candidates: [CatalogCandidate],
        query: ParsedTrackQuery
    ) -> ScoredCandidate? {
        guard !candidates.isEmpty else { return nil }

        let scored: [ScoredCandidate] = candidates.map { evaluate($0, query: query) }
        guard let best = scored.max(by: { $0.score < $1.score }) else { return nil }

        // 分数过低时宁可降为「仅搜索兜底」，也不误把毫不相干的曲子当成命中
        if best.score < 36 {
            return nil
        }
        return best
    }

    private static func evaluate(_ candidate: CatalogCandidate, query: ParsedTrackQuery) -> ScoredCandidate {
        var score: Double = 0
        var demoteToApproximate = false
        var demoteReason: String?

        let trackTokens = TrackTitleCleaner.significantTokens(from: candidate.trackName)
        let artistTokens = TrackTitleCleaner.significantTokens(from: candidate.artistName)
        let collectionTokens = TrackTitleCleaner.significantTokens(from: candidate.collectionName)
        let allCandidateTokens = trackTokens.union(artistTokens).union(collectionTokens)

        let lowerTrack = candidate.trackName.lowercased()
        let lowerCollection = candidate.collectionName.lowercased()

        // 1. 作曲家 / 艺人匹配（最高 +24 分）
        if !query.composerTokens.isEmpty {
            let composerHits = query.composerTokens.intersection(allCandidateTokens).count
            let ratio = Double(composerHits) / Double(query.composerTokens.count)
            score += ratio * 24.0
            if composerHits == 0 {
                score -= 12.0
                demoteToApproximate = true
                demoteReason = "作曲家/演奏者名称未完全一致"
            }
        }

        // 2. 核心作品名匹配（曲名本身权重远高于专辑名，防止同专辑错配）
        let targetWorkTokens = query.workTokens.isEmpty ? query.broadWorkTokens : query.workTokens
        let workHitsInTrack = targetWorkTokens.intersection(trackTokens).count
        let workHitsInCollection = targetWorkTokens.intersection(collectionTokens).count

        if !targetWorkTokens.isEmpty {
            let trackCoverage = Double(workHitsInTrack) / Double(targetWorkTokens.count)
            let collectionCoverage = Double(workHitsInCollection) / Double(targetWorkTokens.count)

            score += trackCoverage * 48.0
            score += collectionCoverage * 14.0

            // 曲名本身几乎没有作品关键词命中（例如只靠 "Anon" 或专辑名碰上），强烈降权
            if workHitsInTrack == 0 {
                if workHitsInCollection > 0 {
                    score -= 18.0
                    demoteToApproximate = true
                    demoteReason = "仅专辑名匹配，曲名与电台播报不一致"
                } else {
                    // 曲名和专辑名都没命中任何核心作品词，直接判低分淘汰
                    return ScoredCandidate(candidate: candidate, score: 5, level: .searchFallback, reason: nil)
                }
            } else if trackCoverage < 0.45 {
                demoteToApproximate = true
                demoteReason = "部分曲名关键词未命中，建议核对版本"
            }
        }

        // 3. 影视原声 Main Theme / Theme 专项优先与纠偏
        if query.wantsMainTheme {
            let hasMainTheme = lowerTrack.contains("main theme") || lowerTrack.contains("main title")
            let hasTheme = lowerTrack.contains("theme")
            if hasMainTheme {
                score += 28.0
            } else if hasTheme {
                score += 16.0
            } else {
                // 同专辑其他配乐不能冒充 Main Theme
                score -= 26.0
                demoteToApproximate = true
                demoteReason = "电台播报为主旋律（Main Theme），候选曲目不含 Theme 字样"
            }
        }

        // 4. 古典乐编号（No. / Op. / BWV / K.）与乐章编号一致性校验
        if !query.opusNumbers.isEmpty {
            let candOpus = TrackTitleCleaner.extractOpusOrCatalogNumbers(from: "\(candidate.trackName) \(candidate.collectionName)")
            if !candOpus.isEmpty {
                if !query.opusNumbers.intersection(candOpus).isEmpty {
                    score += 16.0
                } else {
                    score -= 24.0
                    demoteToApproximate = true
                    demoteReason = "作品编号（Op./No./BWV/K.）不一致"
                }
            }
        }

        if !query.movementNumbers.isEmpty {
            let candMovements = TrackTitleCleaner.extractMovementNumbers(from: candidate.trackName)
            if !candMovements.isEmpty {
                if !query.movementNumbers.intersection(candMovements).isEmpty {
                    score += 14.0
                } else {
                    score -= 24.0
                    demoteToApproximate = true
                    demoteReason = "乐章编号不一致，请核对版本"
                }
            } else {
                demoteToApproximate = true
                demoteReason = "候选曲目未标明乐章编号"
            }
        }

        if !query.tempoWords.isEmpty {
            let candTempos = Set(TrackTitleCleaner.rawWords(from: candidate.trackName))
            if !query.tempoWords.intersection(candTempos).isEmpty {
                score += 8.0
            }
        }

        // 5. 整张合集 / 精选集标记降级提示
        let isCompilation = compilationKeywords.contains { lowerCollection.contains($0) }
        if isCompilation && score < 82 {
            demoteToApproximate = true
            if demoteReason == nil {
                demoteReason = "来自合集/精选专辑，请核对演奏版本"
            }
        }

        let level: AppleMusicMatchLevel
        if score >= 68 && !demoteToApproximate {
            level = .exactTrack
        } else {
            level = .approximateVersion
        }

        return ScoredCandidate(
            candidate: candidate,
            score: score,
            level: level,
            reason: level == .approximateVersion ? (demoteReason ?? "近似匹配（需核对版本）") : nil
        )
    }
}

struct AppleMusicOpenResult {
    let urlToOpen: URL?
    let didWriteDirectly: Bool
}

/// What Apple Music has for a track name.
struct AppleMusicLookup: Equatable {
    let level: AppleMusicMatchLevel
    /// The track, or a search page when nothing matched.
    let url: URL?
    /// Track and artist as Apple Music names them. Nil when nothing matched.
    let matchedTitle: String?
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
    static let shared = FavoriteTrackStore()

    static let defaultPlaylistName = "Classical Radio Picks"

    @Published private(set) var tracks: [FavoriteTrack] = []
    @Published private(set) var processingTrackIDs: Set<UUID> = []
    /// What Apple Music had for track names looked up since the app started.
    @Published private(set) var lookups: [String: AppleMusicLookup] = [:]

    private let storageKey = "classical_radio_favorite_tracks_v1"
    private var isMatchingPendingTracks = false

    init() {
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
            guard let fetched = await fetchITunesCandidates(query: q) else {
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
            let fetched = await fetchITunesCandidates(query: q)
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
                    .joined(separator: " — ")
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
            let fetched = await fetchITunesCandidates(query: q) ?? []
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
            track.statusNote = useBroadQueryOnly
                ? "已用精简词「\(activeQuery)」重搜，未命中可靠单曲，将直接打开搜索页。"
                : "未找到高置信度单曲，将直接打开 Apple Music 搜索页。"
        }
        let searchURL = tracks.first(where: { $0.id == trackID })?.appleMusicSearchFallbackURL
        return AppleMusicOpenResult(urlToOpen: searchURL, didWriteDirectly: false)
    }

    private func matchNewTrack(_ trackID: UUID) {
        #if os(iOS)
        Task { await matchTrackInBackground(trackID: trackID, useBroadQueryOnly: false) }
        #endif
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
                    viewURL: $0.url?.absoluteString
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

    /// Nil means the service could not be reached. An empty list means it found nothing.
    private func fetchITunesCandidates(query: String) async -> [CatalogCandidate]? {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://itunes.apple.com/search?term=\(encoded)&media=music&entity=song&limit=15") else {
            return []
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return nil
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["results"] as? [[String: Any]] else {
                return nil
            }
            return results.compactMap { item in
                guard let trackName = item["trackName"] as? String else { return nil }
                return CatalogCandidate(
                    trackName: trackName,
                    artistName: (item["artistName"] as? String) ?? "",
                    collectionName: (item["collectionName"] as? String) ?? "",
                    viewURL: item["trackViewUrl"] as? String
                )
            }
        } catch {
            return nil
        }
    }

    private func updateTrack(id: UUID, mutate: (inout FavoriteTrack) -> Void) {
        guard let idx = tracks.firstIndex(where: { $0.id == id }) else { return }
        mutate(&tracks[idx])
        save()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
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
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}
