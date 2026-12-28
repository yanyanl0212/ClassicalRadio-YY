import XCTest

final class LookAheadPlannerTests: XCTestCase {
    func testCoveredRanges_Insert_KeepsRangesSortedAndMerged() {
        let cases: [(name: String, insert: [Range<Double>], want: [Range<Double>])] = [
            ("When_Apart_Then_BothKeptInOrder", [100..<200, 0..<30], [0..<30, 100..<200]),
            ("When_Touching_Then_Merged", [0..<30, 30..<630], [0..<630]),
            ("When_Overlapping_Then_Merged", [0..<50, 40..<90], [0..<90]),
            ("When_NewRangeBridgesTwo_Then_OneRange", [0..<30, 60..<90, 30..<60], [0..<90]),
            ("When_SliverBetween_Then_Merged", [0..<30, 30.01..<60], [0..<60]),
            ("When_Empty_Then_Ignored", [5..<5], [])
        ]
        for testCase in cases {
            var covered = CoveredRanges()
            testCase.insert.forEach { covered.insert($0) }
            XCTAssertEqual(covered.ranges, testCase.want, testCase.name)
        }
    }

    func testCoveredRanges_Lookups() {
        let covered = CoveredRanges([0..<30, 100..<200])

        XCTAssertEqual(covered.range(containing: 10), 0..<30)
        XCTAssertNil(covered.range(containing: 30))
        XCTAssertTrue(covered.contains(150))
        XCTAssertFalse(covered.contains(50))
        XCTAssertEqual(covered.nextStart(after: 30), 100)
        XCTAssertNil(covered.nextStart(after: 100))
    }

    func testLookAheadPlanner_NextBlock() {
        typealias Run = LookAheadRun
        let cases: [(name: String, position: Double, covered: [Range<Double>], running: Run?, want: Range<Double>?)] = [
            ("When_NothingRecognized_Then_ShortFirstBlockFromPosition", 0, [], nil, 0..<45),
            ("When_FarFromEndOfRecognized_Then_Nothing", 100, [0..<630], nil, nil),
            ("When_NearEndOfRecognized_Then_FullBlockFromThere", 520, [0..<630], nil, 630..<1230),
            ("When_JumpedIntoGap_Then_ShortBlockFromPosition", 2000, [0..<630], nil, 2000..<2045),
            ("When_JumpedBackIntoRecognized_Then_Nothing", 10, [0..<630, 2000..<2630], nil, nil),
            ("When_NextRecognizedRangeIsClose_Then_BlockStopsThere", 600, [0..<630, 900..<1500], nil, 630..<900),
            ("When_GapBeforeRecognizedRange_Then_ShortBlockStopsThere", 890, [0..<630, 900..<1500], nil, 890..<900),
            ("When_NearEndOfEpisode_Then_BlockStopsAtEnd", 3500, [0..<3550], nil, 3550..<3600),
            ("When_EverythingRecognized_Then_Nothing", 3590, [0..<3600], nil, nil),
            ("When_PositionPastEnd_Then_Nothing", 3600, [], nil, nil),
            ("When_RunningBlockStartedHere_Then_Nothing", 2.5, [], Run(range: 0..<45, cursor: 0), nil),
            ("When_PlaybackGotAheadOfRunningBlock_Then_Nothing", 44, [], Run(range: 0..<45, cursor: 0), nil),
            ("When_PlaybackGotAheadInsideLongRunningBlock_Then_Nothing", 150, [0..<45], Run(range: 45..<645, cursor: 45), nil),
            ("When_RunningBlockIsExtendingRecognized_Then_Nothing", 250, [0..<300], Run(range: 45..<645, cursor: 300), nil),
            ("When_JumpedFarAheadInsideRunningBlock_Then_NewBlock", 400, [0..<75], Run(range: 45..<645, cursor: 75), 400..<445),
            ("When_JumpedPastRunningBlock_Then_NewBlock", 50, [], Run(range: 0..<45, cursor: 0), 50..<95),
            ("When_JumpedBehindRunningBlock_Then_NewBlock", 50, [100..<175], Run(range: 100..<700, cursor: 175), 50..<95),
            ("When_NegativePosition_Then_StartsAtZero", -1, [], nil, 0..<45)
        ]
        for testCase in cases {
            let block = LookAheadPlanner.nextBlock(
                position: testCase.position,
                duration: 3600,
                covered: CoveredRanges(testCase.covered),
                running: testCase.running
            )
            XCTAssertEqual(block?.range, testCase.want, testCase.name)
        }
    }

    func testLookAheadPlanner_NextBlock_QuietEndSearch() {
        let cases: [(name: String, position: Double, covered: [Range<Double>], want: Range<Double>?)] = [
            ("When_FirstBlock_Then_ItsLastSeconds", 0, [], 30..<45),
            ("When_FullBlock_Then_ItsLastSeconds", 520, [0..<630], 1215..<1230),
            ("When_BlockEndsAtRecognizedAudio_Then_None", 600, [0..<630, 900..<1500], nil),
            ("When_BlockEndsWithEpisode_Then_None", 3500, [0..<3550], nil)
        ]
        for testCase in cases {
            let block = LookAheadPlanner.nextBlock(
                position: testCase.position,
                duration: 3600,
                covered: CoveredRanges(testCase.covered),
                running: nil
            )
            XCTAssertNotNil(block, testCase.name)
            XCTAssertEqual(block?.quietEndSearch, testCase.want, testCase.name)
        }
    }

    func testQuietCut_Offset_PicksQuietestWindow() {
        // Loud everywhere except 0.3 s starting at sample 4000.
        var samples = [Float](repeating: 0.5, count: 10_000)
        samples.replaceSubrange(4000..<4300, with: [Float](repeating: 0.001, count: 300))

        let cut = QuietCut.offset(in: samples, searchRange: 1000..<9000, window: 300)

        XCTAssertTrue((4000..<4300).contains(cut), "cut at \(cut)")
    }

    func testQuietCut_Offset_StaysInsideSearchRange() {
        var samples = [Float](repeating: 0.5, count: 10_000)
        samples.replaceSubrange(0..<500, with: [Float](repeating: 0, count: 500))

        let cut = QuietCut.offset(in: samples, searchRange: 6000..<9000, window: 300)

        XCTAssertTrue((6000..<9000).contains(cut), "cut at \(cut)")
    }

    func testQuietCut_Offset_When_RangeShorterThanWindow_Then_CutsAtItsEnd() {
        let samples = [Float](repeating: 0.5, count: 1000)

        XCTAssertEqual(QuietCut.offset(in: samples, searchRange: 900..<5000, window: 300), 1000)
    }
}
