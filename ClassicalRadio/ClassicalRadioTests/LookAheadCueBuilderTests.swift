import XCTest

final class LookAheadCueBuilderTests: XCTestCase {
    /// Words 0.3 s long that follow one another without a pause, unless a start is given.
    private func words(_ texts: [String], startingAt start: Double = 0) -> [TimedWord] {
        texts.enumerated().map { index, text in
            TimedWord(text: text, start: start + Double(index) * 0.3, end: start + Double(index + 1) * 0.3)
        }
    }

    func testLookAheadCueBuilder_Cues_StartsNewLine() {
        let afterPause = words(["We", "are", "back"]) + words(["Next", "up"], startingAt: 0.9 + LookAheadCueBuilder.pauseSeconds)
        let cases: [(name: String, words: [TimedWord], want: [String])] = [
            ("When_SentenceEnds_Then_NextWordStartsALine", words(["Oh", "boy.", "Welcome", "back"]), ["Oh boy.", "Welcome back"]),
            ("When_QuestionOrExclamation_Then_NextWordStartsALine", words(["Really?", "Yes!", "Good"]), ["Really?", "Yes!", "Good"]),
            ("When_ChinesePunctuation_Then_NextWordStartsALine", words(["大家", "好。", "欢迎", "回来"]), ["大家好。", "欢迎回来"]),
            ("When_SpeakerPauses_Then_NextWordStartsALine", afterPause, ["We are back", "Next up"]),
            ("When_CommaOnly_Then_SameLine", words(["Keys,", "and", "Jess"]), ["Keys, and Jess"]),
            ("When_WordIsBlank_Then_Skipped", words(["Hello", " ", "there"]), ["Hello there"]),
            ("When_NoWords_Then_NoLines", [], [])
        ]
        for testCase in cases {
            XCTAssertEqual(LookAheadCueBuilder.cues(from: testCase.words).map(\.text), testCase.want, testCase.name)
        }
    }

    func testLookAheadCueBuilder_Cues_BreaksLongSpeechWithoutPunctuation() {
        let cues = LookAheadCueBuilder.cues(from: words(Array(repeating: "word", count: 100)))

        XCTAssertGreaterThan(cues.count, 1)
        XCTAssertTrue(cues.allSatisfy { $0.text.count <= LookAheadCueBuilder.maxCharacters })
        XCTAssertEqual(cues.flatMap { $0.text.split(separator: " ") }.count, 100)
    }

    func testLookAheadCueBuilder_Cues_BreaksLongChineseWithoutSpaces() {
        let cues = LookAheadCueBuilder.cues(from: words(Array(repeating: "今天", count: 100)))

        XCTAssertGreaterThan(cues.count, 1)
        XCTAssertTrue(cues.allSatisfy { $0.text.count <= LookAheadCueBuilder.maxCharacters && !$0.text.contains(" ") })
        XCTAssertEqual(cues.map(\.text).joined().count, 200)
    }

    func testLookAheadCueBuilder_Cues_When_LongLineHasLateComma_Then_BreaksAfterIt() {
        let first = Array(repeating: "word", count: 14) + ["life,"]
        let second = Array(repeating: "more", count: 12) + ["death."]

        let cues = LookAheadCueBuilder.cues(from: words(first + second))

        XCTAssertEqual(cues.map(\.text), [first.joined(separator: " "), second.joined(separator: " ")])
        XCTAssertEqual(cues[1].startTime, 15 * 0.3, accuracy: 0.001)
    }

    func testLookAheadCueBuilder_Cues_When_LongLineHasOnlyEarlyComma_Then_BreaksAtLength() throws {
        let spoken = ["Well,"] + Array(repeating: "word", count: 40)

        let cues = LookAheadCueBuilder.cues(from: words(spoken))

        XCTAssertGreaterThan(try XCTUnwrap(cues.first).text.count, LookAheadCueBuilder.maxCharacters - 10)
        XCTAssertEqual(cues.flatMap { $0.text.split(separator: " ") }.count, 41)
    }

    func testLookAheadCueBuilder_Cues_JoinsChineseAndLatinWords() {
        let cues = LookAheadCueBuilder.cues(from: words(["我", "喜欢", "Mozart", "and", "Bach", "的", "音乐"]))

        XCTAssertEqual(cues.map(\.text), ["我喜欢Mozart and Bach的音乐"])
    }

    func testLookAheadCueBuilder_Cues_TimesSpanFirstToLastWord() {
        let cues = LookAheadCueBuilder.cues(from: words(["One", "two."], startingAt: 10) + words(["Three"], startingAt: 10.6))

        XCTAssertEqual(cues.map(\.startTime), [10, 10.6])
        XCTAssertEqual(cues[0].endTime, 10.6, accuracy: 0.001)
        XCTAssertEqual(cues[1].endTime, 10.9, accuracy: 0.001)
    }
}
