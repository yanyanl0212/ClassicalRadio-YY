import Foundation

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
