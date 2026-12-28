import Foundation

enum SpeechLanguage: String, CaseIterable, Identifiable {
    case englishUK = "en-GB"
    case english = "en-US"
    case chinese = "zh-CN"
    case german = "de-DE"
    case french = "fr-FR"

    var id: String { rawValue }

    /// The language of the phone, or English when subtitles do not support it.
    static var preferred: SpeechLanguage {
        Locale.preferredLanguages.first.flatMap(SpeechLanguage.init(languageTag:)) ?? .english
    }

    /// Reads a tag such as "zh-cn" or "en". Nil for a language subtitles do not support.
    init?(languageTag: String) {
        let tag = languageTag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch tag.prefix(2) {
        case "zh":
            self = .chinese
        case "de":
            self = .german
        case "fr":
            self = .french
        case "en":
            self = tag.hasPrefix("en-gb") ? .englishUK : .english
        default:
            return nil
        }
    }

    var label: String {
        switch self {
        case .englishUK: return "英语 (UK)"
        case .english: return "英语 (US)"
        case .chinese: return "中文"
        case .german: return "德语"
        case .french: return "法语"
        }
    }

    /// For small places. British and American English read the same there.
    var shortLabel: String {
        switch self {
        case .englishUK, .english: return "英语"
        case .chinese, .german, .french: return label
        }
    }

    var localeLanguageCode: String {
        switch self {
        case .englishUK, .english: return "en"
        case .chinese: return "zh-Hans"
        case .german: return "de"
        case .french: return "fr"
        }
    }
}
