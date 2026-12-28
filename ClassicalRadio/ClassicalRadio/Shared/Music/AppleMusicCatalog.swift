import Foundation

/// What Apple Music has for a track name.
struct AppleMusicLookup: Equatable {
    let level: AppleMusicMatchLevel
    /// The track, or a search page when nothing matched.
    let url: URL?
    /// Track and artist as Apple Music names them. Nil when nothing matched.
    let matchedTitle: String?
    /// The album of the matched track.
    var artworkURL: URL?

    /// The album to show as the cover of this track. A match that may be another recording
    /// has one too: the card says so beside it. A search page names no track, so it has none.
    var coverURL: URL? {
        level == .searchFallback ? nil : artworkURL
    }
}

/// The public song search of Apple Music. It needs no account.
enum AppleMusicCatalog {
    /// Nil means the service could not be reached. An empty list means it found nothing.
    static func candidates(query: String) async -> [CatalogCandidate]? {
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
                    viewURL: item["trackViewUrl"] as? String,
                    artworkURL: artworkURL(fromThumbnail: item["artworkUrl100"] as? String)
                )
            }
        } catch {
            return nil
        }
    }

    /// The search only names a cover 100 pixels wide. The same address with another size in it gives a larger one.
    static func artworkURL(fromThumbnail address: String?) -> URL? {
        guard let address else { return nil }
        return URL(string: address.replacingOccurrences(of: "100x100", with: "600x600"))
    }
}

struct CatalogCandidate {
    let trackName: String
    let artistName: String
    let collectionName: String
    let viewURL: String?
    var artworkURL: URL?
}

struct ScoredCandidate {
    let candidate: CatalogCandidate
    let score: Double
    let level: AppleMusicMatchLevel
    let reason: String?
}

enum CandidateScorer {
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
