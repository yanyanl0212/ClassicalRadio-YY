import Foundation

extension LiveStreamTranscriber {
    // MARK: - 文本分段与相似度工具

    static func splitIntoReadableSegments(
        _ text: String,
        maxLength: Int,
        splitOnClausePunctuation: Bool = false
    ) -> [String] {
        var sentences: [String] = []
        var buffer = ""

        for ch in text {
            buffer.append(ch)
            let isSentenceEnd = ".?!。？！".contains(ch)
            let isClauseBreak = splitOnClausePunctuation && ",;—，；".contains(ch) && buffer.count >= 48
            if isSentenceEnd || isClauseBreak {
                let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    sentences.append(trimmed)
                }
                buffer = ""
            }
        }
        let remainder = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !remainder.isEmpty {
            sentences.append(remainder)
        }

        // 如果某句过长（无标点长独白），按空格/逗号自然切分成易读短段
        var result: [String] = []
        for sentence in sentences {
            if sentence.count <= maxLength {
                result.append(sentence)
                continue
            }
            let words = sentence.split(separator: " ")
            if words.count <= 1 {
                // 中文无空格长句按字符长度分段
                var start = sentence.startIndex
                while start < sentence.endIndex {
                    let end = sentence.index(start, offsetBy: maxLength, limitedBy: sentence.endIndex) ?? sentence.endIndex
                    result.append(String(sentence[start..<end]))
                    start = end
                }
            } else {
                var chunk = ""
                for word in words {
                    let candidate = chunk.isEmpty ? String(word) : "\(chunk) \(word)"
                    if candidate.count > maxLength && !chunk.isEmpty {
                        result.append(chunk)
                        chunk = String(word)
                    } else {
                        chunk = candidate
                    }
                }
                if !chunk.isEmpty {
                    result.append(chunk)
                }
            }
        }
        return result
    }

    static func normalizeForComparison(_ text: String) -> String {
        text.lowercased()
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) || CharacterSet.whitespaces.contains($0) }
            .map(String.init)
            .joined()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isHighlySimilarOrRelated(_ a: String, _ b: String) -> Bool {
        let na = normalizeForComparison(a)
        let nb = normalizeForComparison(b)
        if na.isEmpty || nb.isEmpty { return false }
        if na == nb || na.contains(nb) || nb.contains(na) { return true }
        return wordOverlapRatio(na, nb) >= 0.55
    }

    static func wordOverlapRatio(_ normA: String, _ normB: String) -> Double {
        let wordsA = Set(normA.split(separator: " ").map(String.init))
        let wordsB = Set(normB.split(separator: " ").map(String.init))
        if wordsA.isEmpty || wordsB.isEmpty {
            // CJK 无空格文本按二元组（bigram）相似度计算
            let biA = bigrams(normA)
            let biB = bigrams(normB)
            guard !biA.isEmpty, !biB.isEmpty else { return 0 }
            let inter = biA.intersection(biB).count
            return Double(inter) / Double(min(biA.count, biB.count))
        }
        let intersection = wordsA.intersection(wordsB).count
        return Double(intersection) / Double(min(wordsA.count, wordsB.count))
    }

    private static func bigrams(_ s: String) -> Set<String> {
        let chars = Array(s)
        guard chars.count >= 2 else { return Set([s]) }
        var set = Set<String>()
        for i in 0..<(chars.count - 1) {
            set.insert(String(chars[i...i + 1]))
        }
        return set
    }

    /// 判断是否为直播识别中刚开始跳出的极短单词碎片（等待凑成有意义的短语再刷新）
    static func isJitteryShortFragment(_ text: String) -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.contains(" ") {
            let words = cleaned.split(separator: " ")
            return words.count < 2 && cleaned.count < 8
        }
        // 单个英文短词 (< 8 字符) 视为未稳定碎片；中文 3 字以上可显示
        let isASCIIOnly = cleaned.unicodeScalars.allSatisfy { $0.isASCII }
        return isASCIIOnly ? cleaned.count < 8 : cleaned.count < 3
    }

    static func isNoiseOrFiller(_ text: String, isLive: Bool = false) -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = cleaned.lowercased()
        let letterCount = cleaned.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        if letterCount < (isLive ? 3 : 2) {
            return true
        }
        let fillerSet: Set<String> = [
            "uh", "um", "umm", "hm", "hmm", "ah", "oh", "eh", "mmm",
            "[music]", "(music)", "music", "applause", "[applause]"
        ]
        if fillerSet.contains(lower) {
            return true
        }
        if isLive {
            let liveNoiseSet: Set<String> = [
                "advert", "advertisement", "commercial", "sponsor",
                "thank you", "okay", "yeah", "yes", "no", "well", "so"
            ]
            if liveNoiseSet.contains(lower) {
                return true
            }
        }
        return false
    }

    static func wallClockString() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: Date())
    }

    static func formatPlaybackTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}
