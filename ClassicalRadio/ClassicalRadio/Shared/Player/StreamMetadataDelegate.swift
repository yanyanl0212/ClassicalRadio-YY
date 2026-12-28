import Foundation
import AVFoundation

final class StreamMetadataDelegate: NSObject, AVPlayerItemMetadataOutputPushDelegate {
    private let onTrackTitle: (String) -> Void

    init(onTrackTitle: @escaping (String) -> Void) {
        self.onTrackTitle = onTrackTitle
    }

    func metadataOutput(
        _ output: AVPlayerItemMetadataOutput,
        didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
        from track: AVPlayerItemTrack?
    ) {
        for group in groups {
            let items = group.items
            Task {
                if let final = await Self.extractTrackTitle(from: items), !final.isEmpty {
                    self.onTrackTitle(final)
                }
            }
        }
    }

    static func extractTrackTitle(from items: [AVMetadataItem]) async -> String? {
        var titlePart: String?
        var artistPart: String?

        for item in items {
            guard isTrackMetadataItem(item) else { continue }
            guard let decoded = await extractCleanString(from: item),
                  !isGarbageOrEncodedBlob(decoded) else {
                continue
            }

            if item.commonKey == .commonKeyArtist ||
                identifierMatches(item, keys: ["tpe1", "artist"]) {
                artistPart = decoded
            } else if titlePart == nil {
                titlePart = decoded
            }
        }

        if let artist = artistPart, let title = titlePart {
            return title.contains(artist) ? title : "\(artist) - \(title)"
        }
        return titlePart ?? artistPart
    }

    /// 严格只接受曲目/标题/演奏者字段，过滤掉 PRIV/GEOB/APIC/广告追踪等私有数据帧
    private static func isTrackMetadataItem(_ item: AVMetadataItem) -> Bool {
        if item.commonKey == .commonKeyTitle || item.commonKey == .commonKeyArtist {
            return true
        }

        let idRaw = (item.identifier?.rawValue ?? "").lowercased()
        let keyRaw = (item.key as? String)?.lowercased() ?? ""

        let blockedFragments = [
            "priv", "geob", "apic", "wxxx", "adswizz", "triton", "scte",
            "timestamp", "duration", "trackid", "guid", "url", "image", "owner",
            "com.apple.streaming", "encoder", "comment", "genre", "album"
        ]
        if blockedFragments.contains(where: { idRaw.contains($0) || keyRaw.contains($0) }) {
            return false
        }

        let allowedFragments = ["streamtitle", "tit2", "tpe1", "title", "artist", "song"]
        return allowedFragments.contains(where: { idRaw.contains($0) || keyRaw.contains($0) })
    }

    private static func identifierMatches(_ item: AVMetadataItem, keys: [String]) -> Bool {
        let idRaw = (item.identifier?.rawValue ?? "").lowercased()
        let keyRaw = (item.key as? String)?.lowercased() ?? ""
        return keys.contains { idRaw.contains($0) || keyRaw.contains($0) }
    }

    private static func extractCleanString(from item: AVMetadataItem) async -> String? {
        if let stringValue = try? await item.load(.stringValue) {
            return cleanAndFixMojibake(stringValue)
        }

        if let rawData = try? await item.load(.dataValue), !rawData.isEmpty {
            let trimmedData = rawData.prefix { $0 != 0 }
            if let utf8 = String(data: trimmedData, encoding: .utf8) {
                return cleanAndFixMojibake(utf8)
            }
            if let cp1252 = String(data: trimmedData, encoding: .windowsCP1252) {
                return cleanAndFixMojibake(cp1252)
            }
            if let latin1 = String(data: trimmedData, encoding: .isoLatin1) {
                return cleanAndFixMojibake(latin1)
            }
        }

        return nil
    }

    private static func cleanAndFixMojibake(_ raw: String) -> String? {
        var text = raw
            .replacingOccurrences(of: "\0", with: "")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // 修复常见的 UTF-8 被误读为 Latin-1 / Windows-1252 的乱码（如 DvoÅ™Ã¡k、â€™、FaurÃ©）
        let mojibakeMarkers = ["Ã", "Å", "Â", "â€", "ï»¿", "Ð", "Ñ"]
        if mojibakeMarkers.contains(where: { text.contains($0) }) {
            if let latin1Data = text.data(using: .isoLatin1),
               let repaired = String(data: latin1Data, encoding: .utf8),
               !repaired.contains("\u{FFFD}") {
                text = repaired
            } else if let cp1252Data = text.data(using: .windowsCP1252),
                      let repaired = String(data: cp1252Data, encoding: .utf8),
                      !repaired.contains("\u{FFFD}") {
                text = repaired
            }
        }

        let entities: [(String, String)] = [
            ("&amp;", "&"),
            ("&apos;", "'"),
            ("&#39;", "'"),
            ("&#039;", "'"),
            ("&quot;", "\""),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&nbsp;", " ")
        ]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }

        text = text.unicodeScalars
            .filter { !CharacterSet.controlCharacters.contains($0) }
            .map(String.init)
            .joined()
            .replacingOccurrences(of: "\u{FFFD}", with: "")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return text.isEmpty ? nil : text
    }

    /// 过滤 Base64 加密/广告追踪串（如 k4Smc3RhdHVz...==）、JSON、URL 和无意义机器码
    private static func isGarbageOrEncodedBlob(_ text: String) -> Bool {
        let lower = text.lowercased()

        // 1. 过滤 URL、JSON、XML、技术键值
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") ||
            lower.hasPrefix("{") || lower.hasPrefix("[") || lower.hasPrefix("<") ||
            lower.contains("adswizz") || lower.contains("streamurl=") ||
            lower.contains("amgtrack") || lower.contains("com.global") {
            return true
        }

        // 2. 过滤 Classic FM / Global Player 等推送的 Base64 串（通常无空格、以 = 结尾或超长字母数字混合）
        let compact = text.replacingOccurrences(of: " ", with: "")
        let hasSpaces = text.contains(" ")

        if !hasSpaces && compact.count >= 24 {
            let base64Chars = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=_-")
            let isBase64Like = compact.unicodeScalars.allSatisfy { base64Chars.contains($0) }
            if isBase64Like || compact.hasSuffix("=") || compact.count >= 36 {
                return true
            }
        }

        // 3. 任何以 "==" 结尾且几乎没有正常分词的长串
        if text.hasSuffix("==") && compact.count >= 20 {
            return true
        }

        // 4. 忽略包含超过 40 个连续非空字符的长 token（正常作曲家/曲名单词不会这么长）
        if text.split(separator: " ").contains(where: { $0.count >= 40 }) {
            return true
        }

        // 5. 过滤几乎没有字母或汉字的纯数字/符号串
        let lettersCount = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        if lettersCount < 2 {
            return true
        }

        return false
    }
}
