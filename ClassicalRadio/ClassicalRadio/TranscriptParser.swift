import Foundation

/// 解析播客 RSS 中的官方时间轴字幕（支持 SRT / WebVTT / Podcasting 2.0 JSON，零第三方依赖）
enum TranscriptParser {
    static func fetchAndParse(from url: URL) async throws -> [TranscriptCue] {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("ClassicalRadio/1.0 (iOS; macOS)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            return []
        }

        let mime = (response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Type")?
            .lowercased() ?? ""

        if mime.contains("json") || url.pathExtension.lowercased() == "json" {
            let jsonCues = parseJSON(data)
            if !jsonCues.isEmpty {
                return jsonCues
            }
        }

        let content = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return []
        }

        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            let jsonCues = parseJSON(data)
            if !jsonCues.isEmpty {
                return jsonCues
            }
        }

        return parse(trimmed)
    }

    static func parseJSON(_ data: Data) -> [TranscriptCue] {
        guard let object = try? JSONSerialization.jsonObject(with: data) else {
            return []
        }

        let rawSegments: [[String: Any]]
        if let dict = object as? [String: Any],
           let segments = dict["segments"] as? [[String: Any]] {
            rawSegments = segments
        } else if let array = object as? [[String: Any]] {
            rawSegments = array
        } else {
            return []
        }

        var cues: [TranscriptCue] = []
        for segment in rawSegments {
            let textRaw = (segment["body"] as? String)
                ?? (segment["text"] as? String)
                ?? ""
            let cleaned = cleanCueText(textRaw)
            guard !cleaned.isEmpty else { continue }

            let start = doubleValue(segment["startTime"])
                ?? doubleValue(segment["start"])
                ?? 0
            let end = doubleValue(segment["endTime"])
                ?? doubleValue(segment["end"])
                ?? (start + 4.0)

            let speaker = (segment["speaker"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let displayText: String
            if let speaker, !speaker.isEmpty {
                displayText = "\(speaker): \(cleaned)"
            } else {
                displayText = cleaned
            }

            cues.append(TranscriptCue(startTime: max(0, start), endTime: max(start, end), text: displayText))
        }
        return cues.sorted { $0.startTime < $1.startTime }
    }

    static func parse(_ rawContent: String) -> [TranscriptCue] {
        let normalized = rawContent
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let blocks = normalized.components(separatedBy: "\n\n")
        var cues: [TranscriptCue] = []

        for block in blocks {
            let lines = block
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            guard !lines.isEmpty else { continue }
            if lines.first?.uppercased().hasPrefix("WEBVTT") == true ||
                lines.first?.uppercased().hasPrefix("NOTE") == true ||
                lines.first?.uppercased().hasPrefix("STYLE") == true {
                continue
            }

            guard let timeLineIndex = lines.firstIndex(where: { $0.contains("-->") }) else {
                continue
            }

            let timeParts = lines[timeLineIndex]
                .components(separatedBy: "-->")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard timeParts.count >= 2 else { continue }

            let startToken = timeParts[0].split(separator: " ").first.map(String.init) ?? ""
            let endToken = timeParts[1].split(separator: " ").first.map(String.init) ?? ""

            guard let start = parseTimestamp(startToken),
                  let end = parseTimestamp(endToken),
                  end >= start else {
                continue
            }

            let textLines = lines[(timeLineIndex + 1)...]
            let rawText = textLines.joined(separator: " ")
            let cleanedText = cleanCueText(rawText)
            guard !cleanedText.isEmpty else { continue }

            cues.append(TranscriptCue(startTime: start, endTime: end, text: cleanedText))
        }

        return cues.sorted { $0.startTime < $1.startTime }
    }

    private static func doubleValue(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        if let s = any as? String { return Double(s) }
        return nil
    }

    private static func parseTimestamp(_ token: String) -> Double? {
        let sanitized = token.replacingOccurrences(of: ",", with: ".")
        let parts = sanitized.split(separator: ":").map(String.init)
        if parts.count == 3,
           let hours = Double(parts[0]),
           let minutes = Double(parts[1]),
           let seconds = Double(parts[2]) {
            return hours * 3600 + minutes * 60 + seconds
        }
        if parts.count == 2,
           let minutes = Double(parts[0]),
           let seconds = Double(parts[1]) {
            return minutes * 60 + seconds
        }
        return nil
    }

    private static func cleanCueText(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text
    }
}
