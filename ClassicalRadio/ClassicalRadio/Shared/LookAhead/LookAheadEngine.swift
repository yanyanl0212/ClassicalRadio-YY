import Foundation

/// What was recognised in one stretch of an episode. A stretch without speech has no words.
struct LookAheadPiece: Sendable {
    let range: Range<Double>
    let words: [TimedWord]
}

/// Recognises a stretch of an audio file faster than it plays.
protocol LookAheadEngine: Sendable {
    /// Calls `onPiece` in order with pieces that follow one another and together cover `range`.
    func recognize(
        file: URL,
        range: Range<Double>,
        onPiece: @escaping @Sendable (LookAheadPiece) async -> Void
    ) async throws
}

enum LookAheadEngines {
    /// Nil when the language cannot be recognised on this device without a download.
    static func engine(for language: SpeechLanguage) async -> (any LookAheadEngine)? {
        let locale = Locale(identifier: language.rawValue)
        if #available(iOS 26, macOS 26, *), let engine = await SpeechAnalyzerLookAheadEngine.make(locale: locale) {
            return engine
        }
        return SpeechRecognizerLookAheadEngine.make(locale: locale)
    }
}
