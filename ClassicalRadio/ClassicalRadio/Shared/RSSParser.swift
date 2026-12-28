import Foundation

enum RSSParserError: LocalizedError {
    case invalidURL
    case networkFailure(String)
    case invalidXML
    case noEpisodesFound

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "链接地址无效，请检查是否以 http:// 或 https:// 开头。"
        case .networkFailure(let message):
            return "无法获取播客内容：\(message)"
        case .invalidXML:
            return "无法解析该 RSS 源，请确认它是一个标准的播客 RSS 链接。"
        case .noEpisodesFound:
            return "未在该播客中找到可播放的音频单集。"
        }
    }
}

final class RSSFeedService {
    static let shared = RSSFeedService()

    private init() {}

    static func normalizeURLString(_ raw: String) -> String {
        var cleaned = raw
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "：", with: ":")
            .replacingOccurrences(of: "／", with: "/")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'<>")))
        guard !cleaned.isEmpty else { return "" }

        let lower = cleaned.lowercased()
        if lower.hasPrefix("feed://") {
            cleaned = "https://" + cleaned.dropFirst("feed://".count)
        } else if lower.hasPrefix("itpc://") {
            cleaned = "https://" + cleaned.dropFirst("itpc://".count)
        } else if !cleaned.contains("://") && cleaned.contains(".") && !cleaned.contains(" ") {
            cleaned = "https://" + cleaned
        }
        return cleaned
    }

    /// 如果用户粘贴的是 Apple Podcasts 链接（podcasts.apple.com/.../id123456），自动通过官方 iTunes Lookup API 解析真实 RSS 链接
    static func resolvePodcastFeedURL(from raw: String) async -> String {
        let normalized = normalizeURLString(raw)
        guard normalized.lowercased().contains("podcasts.apple.com"),
              let range = normalized.range(of: #"/id(\d+)"#, options: .regularExpression) else {
            return normalized
        }
        let idDigits = normalized[range].dropFirst(3)
        guard let lookupURL = URL(string: "https://itunes.apple.com/lookup?id=\(idDigits)&entity=podcast") else {
            return normalized
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: lookupURL)
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let results = json["results"] as? [[String: Any]],
               let feedURL = results.first?["feedUrl"] as? String,
               !feedURL.isEmpty {
                return feedURL
            }
        } catch {
            return normalized
        }
        return normalized
    }

    static func makeValidURL(from raw: String) -> URL? {
        let normalized = normalizeURLString(raw)
        guard !normalized.isEmpty else { return nil }

        if let url = URL(string: normalized),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https",
           url.host != nil {
            return url
        }

        if let encoded = normalized.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed),
           let url = URL(string: encoded),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https",
           url.host != nil {
            return url
        }
        return nil
    }

    func fetchEpisodes(from urlString: String) async throws -> [Episode] {
        try await fetchFeed(from: urlString).episodes
    }

    func fetchFeed(from urlString: String) async throws -> PodcastFeed {
        guard let url = Self.makeValidURL(from: urlString) else {
            throw RSSParserError.invalidURL
        }

        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("ClassicalRadio/1.0 (iOS; macOS)", forHTTPHeaderField: "User-Agent")

        let data: Data
        do {
            let (responseData, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw RSSParserError.networkFailure("服务器返回状态码 \(http.statusCode)")
            }
            data = responseData
        } catch let error as RSSParserError {
            throw error
        } catch {
            throw RSSParserError.networkFailure(error.localizedDescription)
        }

        let feed = try await Task.detached(priority: .userInitiated) {
            try Self.parseFeed(data, baseURL: url)
        }.value

        if feed.episodes.isEmpty {
            throw RSSParserError.noEpisodesFound
        }
        return feed
    }

    nonisolated static func parseFeed(_ data: Data, baseURL: URL) throws -> PodcastFeed {
        let parser = PodcastXMLParser(data: data, baseURL: baseURL)
        let episodes = try parser.parse()
        return PodcastFeed(
            episodes: episodes,
            language: parser.feedLanguage,
            summary: parser.feedSummary,
            author: parser.feedAuthor,
            artworkURL: parser.feedArtworkURL
        )
    }
}

/// What a podcast feed holds. `language` is the feed's own tag, such as "en-us".
struct PodcastFeed {
    let episodes: [Episode]
    let language: String?
    /// The podcast's own words about itself.
    let summary: String?
    let author: String?
    /// The cover of the podcast as a whole. An episode may name its own.
    let artworkURL: URL?

    var info: PodcastInfo {
        PodcastInfo(
            summary: summary,
            author: author,
            language: language,
            episodeCount: episodes.count,
            latestEpisodeDate: episodes.compactMap(\.pubDate).max()
        )
    }
}

/// What the app tells about a podcast. Kept after the first read, so it shows without a wait.
struct PodcastInfo: Codable, Equatable {
    var summary: String?
    var author: String?
    var language: String?
    var episodeCount: Int
    var latestEpisodeDate: Date?

    private static let storageKey = "classical_radio_podcast_info_v1"

    /// The Chinese name of the feed's language, for a row of its own. Nil for a language captions support,
    /// and for the one the caption language row already names as unsupported: that row says it.
    func languageName(unlessNamed unsupportedLanguage: String?) -> String? {
        guard let language, SpeechLanguage(languageTag: language) == nil else { return nil }
        let code = Locale(identifier: language).language.languageCode?.identifier ?? language
        let name = Locale(identifier: "zh-Hans").localizedString(forLanguageCode: code) ?? language
        return name == unsupportedLanguage ? nil : name
    }

    static func saved(for feedURL: String) -> PodcastInfo? {
        all()[feedURL]
    }

    func save(for feedURL: String) {
        var infos = Self.all()
        infos[feedURL] = self
        guard let data = try? JSONEncoder().encode(infos) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }

    private static func all() -> [String: PodcastInfo] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let infos = try? JSONDecoder().decode([String: PodcastInfo].self, from: data) else { return [:] }
        return infos
    }
}

private final class PodcastXMLParser: NSObject, XMLParserDelegate {
    private let data: Data
    private let baseURL: URL
    private var episodes: [Episode] = []
    private(set) var feedLanguage: String?
    private var feedDescription = ""
    private var feedItunesSummary = ""
    private var feedItunesAuthor = ""
    private var feedItunesImage: String?
    private var feedImageURL = ""
    /// Open elements, innermost last. Tells a channel's own description from the one of its image.
    private var elementPath: [String] = []

    var feedSummary: String? {
        let description = Self.stripHTMLPreservingLinks(feedDescription)
        let summary = Self.stripHTMLPreservingLinks(feedItunesSummary)
        let text = description.count >= summary.count ? description : summary
        return text.isEmpty ? nil : text
    }

    var feedAuthor: String? {
        let text = Self.cleanText(feedItunesAuthor)
        return text.isEmpty ? nil : text
    }

    /// Podcast apps read the iTunes image, which is square. The plain RSS one may be a small banner.
    var feedArtworkURL: URL? {
        let address = feedItunesImage ?? feedImageURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return address.isEmpty ? nil : URL(string: address, relativeTo: baseURL)?.absoluteURL
    }

    private var inItem = false
    private var currentElement = ""
    private var currentTitle = ""
    private var currentAudioURLString: String?
    private var currentPubDate = ""
    private var currentDuration = ""
    private var currentDescription = ""
    private var currentItunesSummary = ""
    private var currentGUID = ""
    private var currentArtworkURLString: String?
    private var currentTranscriptURLString: String?
    private var currentTranscriptType: String?

    private static let audioExtensions: Set<String> = [
        "mp3", "m4a", "aac", "wav", "ogg", "flac", "opus", "mp4", "m3u8"
    ]

    init(data: Data, baseURL: URL) {
        self.data = data
        self.baseURL = baseURL
    }

    func parse() throws -> [Episode] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.shouldResolveExternalEntities = false

        guard parser.parse() else {
            if !episodes.isEmpty {
                return episodes
            }
            throw RSSParserError.invalidXML
        }
        return episodes
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = elementName.lowercased()
        currentElement = name
        elementPath.append(name)

        if name == "item" || name == "entry" {
            inItem = true
            currentTitle = ""
            currentAudioURLString = nil
            currentPubDate = ""
            currentDuration = ""
            currentDescription = ""
            currentItunesSummary = ""
            currentGUID = ""
            currentArtworkURLString = nil
            currentTranscriptURLString = nil
            currentTranscriptType = nil
            return
        }

        guard inItem else {
            if name == "itunes:image", elementPath.dropLast().last == "channel",
               let href = attributeDict["href"]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !href.isEmpty {
                feedItunesImage = href
            }
            return
        }

        if name == "enclosure" {
            if let urlStr = attributeDict["url"]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !urlStr.isEmpty {
                let mimeType = attributeDict["type"]?.lowercased() ?? ""
                let ext = URL(string: urlStr)?.pathExtension.lowercased() ?? ""
                if mimeType.isEmpty ||
                    mimeType.contains("audio") ||
                    mimeType.contains("mpeg") ||
                    mimeType.contains("mp4") ||
                    Self.audioExtensions.contains(ext) {
                    currentAudioURLString = urlStr
                }
            }
        } else if name == "link",
                  attributeDict["rel"]?.lowercased() == "enclosure",
                  let href = attributeDict["href"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !href.isEmpty {
            currentAudioURLString = href
        } else if name == "itunes:image" || name == "image" {
            if let href = attributeDict["href"]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !href.isEmpty {
                currentArtworkURLString = href
            }
        } else if name == "podcast:transcript" {
            if let urlStr = attributeDict["url"]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !urlStr.isEmpty {
                let mime = attributeDict["type"]?.lowercased() ?? ""
                let lowerURL = urlStr.lowercased()
                let isSupported = mime.contains("vtt") || mime.contains("srt") || mime.contains("json") ||
                    lowerURL.hasSuffix(".vtt") || lowerURL.hasSuffix(".srt") || lowerURL.hasSuffix(".json")
                if currentTranscriptURLString == nil || isSupported {
                    currentTranscriptURLString = urlStr
                    currentTranscriptType = mime.isEmpty ? nil : mime
                }
            }
        } else if name == "media:content" {
            if currentAudioURLString == nil,
               let urlStr = attributeDict["url"]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !urlStr.isEmpty {
                let mimeType = attributeDict["type"]?.lowercased() ?? ""
                if mimeType.contains("audio") || mimeType.isEmpty {
                    currentAudioURLString = urlStr
                }
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inItem else {
            if currentElement == "language" {
                let text = string.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    feedLanguage = (feedLanguage ?? "") + text
                }
            }
            if elementPath.suffix(3) == ["channel", "image", "url"] {
                feedImageURL += string
            }
            if elementPath.dropLast().last == "channel" {
                switch currentElement {
                case "description":
                    feedDescription += string
                case "itunes:summary":
                    feedItunesSummary += string
                case "itunes:author":
                    feedItunesAuthor += string
                default:
                    break
                }
            }
            return
        }

        switch currentElement {
        case "title":
            currentTitle += string
        case "pubdate", "published", "updated":
            currentPubDate += string
        case "itunes:duration", "duration":
            currentDuration += string
        case "description", "content", "content:encoded":
            currentDescription += string
        case "itunes:summary", "summary":
            currentItunesSummary += string
        case "guid", "id":
            currentGUID += string
        default:
            break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let lower = elementName.lowercased()
        if elementPath.last == lower {
            elementPath.removeLast()
        }
        guard lower == "item" || lower == "entry" else {
            if currentElement == lower {
                currentElement = ""
            }
            return
        }

        inItem = false

        if let audioStr = currentAudioURLString,
           let audioURL = URL(string: audioStr, relativeTo: baseURL)?.absoluteURL {
            let cleanTitle = Self.cleanText(currentTitle)
            let finalTitle = cleanTitle.isEmpty ? "未命名单集" : cleanTitle
            let guid = currentGUID.trimmingCharacters(in: .whitespacesAndNewlines)
            let episodeID = guid.isEmpty ? audioURL.absoluteString : guid
            let descText = Self.stripHTMLPreservingLinks(currentDescription)
            let itunesText = Self.stripHTMLPreservingLinks(currentItunesSummary)
            let summaryText = descText.count >= itunesText.count ? descText : itunesText
            let durationText = Self.formatDuration(currentDuration)
            let artworkURL = currentArtworkURLString.flatMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL }
            let transcriptURL = currentTranscriptURLString.flatMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL }

            let episode = Episode(
                id: episodeID,
                title: finalTitle,
                audioURL: audioURL,
                pubDate: Self.parseDate(currentPubDate),
                durationText: durationText,
                summary: summaryText.isEmpty ? nil : summaryText,
                artworkURL: artworkURL,
                transcriptURL: transcriptURL,
                transcriptType: currentTranscriptType
            )
            episodes.append(episode)
        }
    }

    private static func cleanText(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let namedEntities: [String: String] = [
        "amp": "&", "apos": "'", "quot": "\"", "lt": "<", "gt": ">", "nbsp": " ",
        "ldquo": "\u{201C}", "rdquo": "\u{201D}", "lsquo": "\u{2018}", "rsquo": "\u{2019}",
        "hellip": "\u{2026}", "mdash": "\u{2014}", "ndash": "\u{2013}"
    ]

    /// Feeds often escape twice, so `&amp;ldquo;` has to become a quote mark. Two passes cover that.
    static func decodeEntities(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "&(#[0-9]+|#[xX][0-9a-fA-F]+|[a-zA-Z]+);") else { return text }
        var result = text
        for _ in 0..<2 {
            let source = result as NSString
            var decoded = ""
            var position = 0
            for match in regex.matches(in: result, range: NSRange(location: 0, length: source.length)) {
                decoded += source.substring(with: NSRange(location: position, length: match.range.location - position))
                let name = source.substring(with: match.range(at: 1))
                decoded += character(forEntity: name) ?? source.substring(with: match.range)
                position = match.range.location + match.range.length
            }
            decoded += source.substring(from: position)
            if decoded == result {
                break
            }
            result = decoded
        }
        return result
    }

    private static func character(forEntity name: String) -> String? {
        guard name.hasPrefix("#") else { return namedEntities[name.lowercased()] }
        let digits = name.dropFirst()
        let code = digits.lowercased().hasPrefix("x") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        return code.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
    }

    /// 清理单集介绍 HTML，同时保留段落换行与外链 URL，方便在独立「单集介绍」面板阅读和点击打开
    private static func stripHTMLPreservingLinks(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        var text = raw

        // 保留 <a href="https://...">文案</a> 中的外链 URL
        if let linkRegex = try? NSRegularExpression(
            pattern: #"<a\s+[^>]*href\s*=\s*["'](https?://[^"']+)["'][^>]*>(.*?)</a>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) {
            let nsString = text as NSString
            let matches = linkRegex.matches(in: text, range: NSRange(location: 0, length: nsString.length))
            for match in matches.reversed() {
                let urlText = nsString.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                let labelRaw = nsString.substring(with: match.range(at: 2))
                let labelText = labelRaw
                    .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let replacement: String
                if labelText.isEmpty || labelText.caseInsensitiveCompare(urlText) == .orderedSame {
                    replacement = urlText
                } else if labelText.contains(urlText) {
                    replacement = labelText
                } else {
                    replacement = "\(labelText) (\(urlText))"
                }
                text = (text as NSString).replacingCharacters(in: match.range, with: replacement)
            }
        }

        // 将常见块级结束标签和换行标签转为真实换行，保留可读分段
        let breakPatterns = [
            #"(?i)<\s*br\s*/?\s*>"#,
            #"(?i)</\s*p\s*>"#,
            #"(?i)</\s*div\s*>"#,
            #"(?i)</\s*li\s*>"#,
            #"(?i)</\s*h[1-6]\s*>"#
        ]
        for pattern in breakPatterns {
            text = text.replacingOccurrences(of: pattern, with: "\n", options: .regularExpression)
        }
        text = text.replacingOccurrences(of: #"(?i)<\s*li[^>]*>"#, with: "• ", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)

        text = decodeEntities(text)

        text = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let lines = text
            .components(separatedBy: "\n")
            .map { $0.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }

        // 压缩连续超过 2 个空行，保留自然段落间距
        var collapsed: [String] = []
        var emptyStreak = 0
        for line in lines {
            if line.isEmpty {
                emptyStreak += 1
                if emptyStreak == 1 && !collapsed.isEmpty {
                    collapsed.append("")
                }
            } else {
                emptyStreak = 0
                collapsed.append(line)
            }
        }
        while collapsed.last == "" {
            collapsed.removeLast()
        }
        return collapsed.joined(separator: "\n")
    }

    private static func formatDuration(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.contains(":") {
            return trimmed
        }

        guard let seconds = Int(trimmed), seconds > 0 else { return nil }
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let secs = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    private static func parseDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "EEE, dd MMM yyyy HH:mm Z",
            "dd MMM yyyy HH:mm:ss Z",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd'T'HH:mm:ss.SSSZ"
        ]

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) {
                return date
            }
        }
        return nil
    }
}
