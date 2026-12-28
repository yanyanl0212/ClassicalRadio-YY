import XCTest

final class LookAheadTranscriptTests: XCTestCase {
    private func cue(_ start: Double, _ text: String) -> TranscriptCue {
        TranscriptCue(startTime: start, endTime: start + 2, text: text)
    }

    func testLookAheadTranscript_Merge_KeepsOrderAndExistingIDs() {
        var transcript = LookAheadTranscript()
        transcript.merge([cue(0, "A"), cue(10, "B")], covering: 0..<30)
        transcript.merge([cue(2000, "X")], covering: 2000..<2030)
        let idsBefore = transcript.cues.map(\.id)

        transcript.merge([cue(30, "C"), cue(40, "D")], covering: 30..<630)

        XCTAssertEqual(transcript.cues.map(\.text), ["A", "B", "C", "D", "X"])
        XCTAssertEqual([0, 1, 4].map { transcript.cues[$0].id }, idsBefore)
        XCTAssertEqual(transcript.covered.ranges, [0..<630, 2000..<2030])
    }

    func testLookAheadTranscript_Merge_When_AudioAlreadyCovered_Then_KeepsItsLines() {
        var transcript = LookAheadTranscript()
        transcript.merge([cue(0, "A"), cue(10, "B")], covering: 0..<30)

        transcript.merge([cue(10, "B again"), cue(35, "C")], covering: 5..<60)

        XCTAssertEqual(transcript.cues.map(\.text), ["A", "B", "C"])
        XCTAssertEqual(transcript.covered.ranges, [0..<60])
    }

    func testLookAheadTranscript_Merge_When_NoSpeech_Then_StillCovered() {
        var transcript = LookAheadTranscript()

        transcript.merge([], covering: 0..<30)

        XCTAssertTrue(transcript.cues.isEmpty)
        XCTAssertTrue(transcript.covered.contains(10))
    }

    func testLookAheadTranscript_Playhead() {
        var transcript = LookAheadTranscript()
        transcript.merge([cue(5, "A"), cue(10, "B")], covering: 0..<30)
        transcript.merge([cue(2000, "X")], covering: 2000..<2030)
        let cases: [(name: String, position: Double, wantIndex: Int?, wantRecognized: Bool)] = [
            ("When_BeforeFirstLine_Then_NoActiveLine", 2, nil, true),
            ("When_InsideLine_Then_ThatLine", 6, 0, true),
            ("When_BetweenLines_Then_LastBegunLine", 8, 0, true),
            ("When_InLaterLine_Then_ThatLine", 12, 1, true),
            ("When_PastRecognizedAudio_Then_LastLineButNotRecognized", 500, 1, false),
            ("When_InLaterRecognizedAudio_Then_ItsLine", 2001, 2, true),
            ("When_AtEndOfEpisode_Then_Recognized", 3600, 2, true)
        ]
        for testCase in cases {
            let playhead = transcript.playhead(at: testCase.position, duration: 3600)
            XCTAssertEqual(playhead.activeIndex, testCase.wantIndex, testCase.name)
            XCTAssertEqual(playhead.isRecognized, testCase.wantRecognized, testCase.name)
        }
    }
}
