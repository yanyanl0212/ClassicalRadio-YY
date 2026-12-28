import XCTest

@MainActor
final class CaptionsTests: XCTestCase {
    private func cue(_ start: Double, _ text: String) -> TranscriptCue {
        TranscriptCue(startTime: start, endTime: start + 4, text: text)
    }

    private func spoken(_ label: String, _ text: String, seekTime: Double? = nil) -> SubtitleHistoryItem {
        SubtitleHistoryItem(timestampLabel: label, text: text, sourceLabel: "", seekTime: seekTime)
    }

    func testCaptionLine_LinesFromCues_Phases() {
        let cues = [cue(0, "A"), cue(751, "B"), cue(760, "C")]
        let cases: [(name: String, active: Int?, want: [CaptionLine.Phase])] = [
            ("When_MiddleIsActive_Then_PastCurrentUpcoming", 1, [.past, .current, .upcoming]),
            ("When_NothingSpokenYet_Then_AllUpcoming", nil, [.upcoming, .upcoming, .upcoming]),
            ("When_LastIsActive_Then_NoneUpcoming", 2, [.past, .past, .current])
        ]
        for testCase in cases {
            let lines = CaptionLine.lines(cues: cues, activeIndex: testCase.active)
            XCTAssertEqual(lines.map(\.phase), testCase.want, testCase.name)
        }
    }

    func testCaptionLine_LinesFromCues_When_ActiveIsNotCurrent_Then_ActiveIsPast() {
        let cues = [cue(0, "A"), cue(751, "B"), cue(2000, "C")]

        let lines = CaptionLine.lines(cues: cues, activeIndex: 1, activeIsCurrent: false)

        XCTAssertEqual(lines.map(\.phase), [.past, .past, .upcoming])
    }

    func testCaptionLine_LinesFromCues_KeepsTimeAndSeekTime() {
        let lines = CaptionLine.lines(cues: [cue(751, "B")], activeIndex: 0)

        XCTAssertEqual(lines.first?.time, "12:31")
        XCTAssertEqual(lines.first?.seekTime, 751)
        XCTAssertEqual(lines.first?.text, "B")
    }

    func testCaptionLine_LinesFromHistory_CurrentSentence() {
        let history = [spoken("14:02:10", "Played by Martin Fröst."), spoken("14:03:05", "Coming up next")]
        let cases: [(name: String, current: String, wantTexts: [String], wantPhases: [CaptionLine.Phase])] = [
            (
                "When_NoCurrent_Then_AllPast",
                "",
                ["Played by Martin Fröst.", "Coming up next"],
                [.past, .past]
            ),
            (
                "When_CurrentIsLastEntry_Then_ThatEntryIsCurrent",
                "Coming up next",
                ["Played by Martin Fröst.", "Coming up next"],
                [.past, .current]
            ),
            (
                "When_CurrentExtendsLastEntry_Then_ShowsLongerTextInPlace",
                "Coming up next, a symphony by Haydn.",
                ["Played by Martin Fröst.", "Coming up next, a symphony by Haydn."],
                [.past, .current]
            ),
            (
                "When_CurrentIsTailOfLastEntry_Then_KeepsLastEntry",
                "up next",
                ["Played by Martin Fröst.", "Coming up next"],
                [.past, .current]
            ),
            (
                "When_CurrentIsNew_Then_AddedAtTheEnd",
                "You're listening to Radio 3.",
                ["Played by Martin Fröst.", "Coming up next", "You're listening to Radio 3."],
                [.past, .past, .current]
            )
        ]
        for testCase in cases {
            let lines = CaptionLine.lines(history: history, current: testCase.current, position: nil)
            XCTAssertEqual(lines.map(\.text), testCase.wantTexts, testCase.name)
            XCTAssertEqual(lines.map(\.phase), testCase.wantPhases, testCase.name)
        }
    }

    func testCaptionLine_LinesFromHistory_WhenCurrentExtendsLastEntry_Then_KeepsItsIdentity() {
        let history = [spoken("14:03:05", "Coming up next")]

        let lines = CaptionLine.lines(history: history, current: "Coming up next, a symphony.", position: nil)

        XCTAssertEqual(lines.map(\.id), history.map(\.id))
        XCTAssertEqual(lines.first?.time, "14:03")
    }

    func testCaptionLine_LinesFromHistory_Times() {
        var calendar = Calendar.current
        calendar.timeZone = .current
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 9, minute: 5, second: 40))!

        let radio = CaptionLine.lines(
            history: [spoken("14:02:10", "A")],
            current: "B",
            position: nil,
            now: now
        )
        XCTAssertEqual(radio.map(\.time), ["14:02", "09:05"], "radio shows clock time without seconds")
        XCTAssertEqual(radio.map(\.seekTime), [nil, nil], "live radio cannot jump")

        let podcast = CaptionLine.lines(
            history: [spoken("12:31", "A", seekTime: 751)],
            current: "B",
            position: 760,
            now: now
        )
        XCTAssertEqual(podcast.map(\.time), ["12:31", "12:40"], "a podcast shows the position in the episode")
        XCTAssertEqual(podcast.map(\.seekTime), [751, 760])
    }

    func testCaptionFollow_Target() {
        let lines = CaptionLine.lines(cues: [cue(0, "A"), cue(5, "B"), cue(10, "C")], activeIndex: 1)
        let spokenOnly = CaptionLine.lines(history: [spoken("14:02:10", "A"), spoken("14:02:20", "B")], current: "", position: nil)
        let notStarted = CaptionLine.lines(cues: [cue(3, "A"), cue(5, "B")], activeIndex: nil)

        var follow = CaptionFollow()
        XCTAssertEqual(follow.target(in: lines), lines[1].id, "follows the current sentence")
        XCTAssertEqual(follow.target(in: spokenOnly), spokenOnly[1].id, "without one, the last sentence spoken")
        XCTAssertEqual(follow.target(in: notStarted), notStarted[0].id, "before the first sentence, the top")
        XCTAssertNil(follow.target(in: []))

        follow.userScrolled()
        XCTAssertFalse(follow.isFollowing)
        XCTAssertNil(follow.target(in: lines), "a scroll by hand stops the following")

        follow.resume()
        XCTAssertEqual(follow.target(in: lines), lines[1].id)
    }

    func testCaptionFollow_Target_When_LinesAheadArrive_Then_Unchanged() {
        let known = [cue(0, "A"), cue(5, "B")]
        let before = CaptionLine.lines(cues: known, activeIndex: 1)
        let after = CaptionLine.lines(cues: known + [cue(10, "C"), cue(15, "D")], activeIndex: 1)

        var follow = CaptionFollow()
        XCTAssertEqual(follow.target(in: after), follow.target(in: before), "nothing to scroll to again")
        XCTAssertEqual(after.prefix(2).map(\.id), before.map(\.id), "the lines there keep their place in the list")

        follow.userScrolled()
        XCTAssertEqual(follow.target(in: after), follow.target(in: before), "a reader who browses is never moved")
    }

    func testCaptionFollow_SecondsBeforeFollowing() {
        let cases: [(name: String, elapsed: TimeInterval, isHeld: Bool, wantsToFollowNow: Bool)] = [
            ("When_JustScrolled_Then_Waits", 1, false, false),
            ("When_LeftAloneLongEnough_Then_Follows", 5, false, true),
            ("When_ThePointerIsOverTheList_Then_NeverFollows", 600, true, false)
        ]
        for testCase in cases {
            let rest = CaptionFollow.secondsBeforeFollowing(sinceLastScroll: testCase.elapsed, isHeld: testCase.isHeld)
            XCTAssertEqual(rest <= 0, testCase.wantsToFollowNow, testCase.name)
        }
    }

    func testCaptionFollow_LineNearest_PicksTheLineClosestToThePoint() {
        let above = UUID(), below = UUID()

        XCTAssertEqual(CaptionFollow.line(nearest: 300, among: [above: 250, below: 380]), above)
        XCTAssertEqual(CaptionFollow.line(nearest: 300, among: [above: 180, below: 340]), below)
        XCTAssertNil(CaptionFollow.line(nearest: 300, among: [:]), "nothing on screen can be played from")
    }

    func testCaptionStatus_UnsupportedText() {
        let station = PlaybackItem.live(subscriptionID: UUID(), name: "DR P2", url: URL(string: "https://radio.example")!)
        let episode = PlaybackItem.episode(
            subscriptionID: UUID(), podcastName: "P",
            episode: Episode(
                id: "1", title: "E", audioURL: URL(string: "https://pod.example/1.mp3")!,
                pubDate: nil, durationText: nil, summary: nil, artworkURL: nil
            )
        )

        XCTAssertEqual(CaptionStatus.unsupportedText(language: "丹麦语", item: station), "这个台说的是丹麦语，字幕还认不了。")
        XCTAssertEqual(CaptionStatus.unsupportedText(language: "荷兰语", item: episode), "这个播客说的是荷兰语，字幕还认不了。")
    }

    func testCaptionStatus_Make() {
        struct Input {
            var isLoadingTranscript = false
            var hasTranscript = false
            var hasCurrentLine = false
            var health = TranscriberHealthState.listening(onDevice: true)
            var needsSettings = false
            var hasPendingCaptions = false
        }
        let cases: [(name: String, input: Input, want: CaptionStatus?)] = [
            (
                "When_TranscriptIsLoading_Then_SaysSo",
                Input(isLoadingTranscript: true),
                CaptionStatus(text: "正在加载字幕…")
            ),
            (
                "When_SentenceIsShown_Then_Nothing",
                Input(hasCurrentLine: true),
                nil
            ),
            (
                "When_TranscriptHasNotStarted_Then_Listening",
                Input(hasTranscript: true, health: .idle),
                CaptionStatus(text: "正在听", isListening: true)
            ),
            (
                "When_MusicIsPlaying_Then_SaysSo",
                Input(health: .silenceOrMusic),
                CaptionStatus(text: "正在放音乐，主持人说话时会出现字幕")
            ),
            (
                "When_Paused_Then_SaysSo",
                Input(health: .paused),
                CaptionStatus(text: "已暂停")
            ),
            (
                "When_Preparing_Then_ShowsItsMessage",
                Input(health: .preparing("正在连接电台音频流…")),
                CaptionStatus(text: "正在连接电台音频流…")
            ),
            (
                "When_CaptionsAreWaitingForTheirTime_Then_SaysTheyAreComing",
                Input(hasPendingCaptions: true),
                CaptionStatus(text: "字幕马上出来…")
            ),
            (
                "When_ListeningWithNothingSaid_Then_Listening",
                Input(),
                CaptionStatus(text: "正在听", isListening: true)
            ),
            (
                "When_RecognitionStopped_Then_OffersRetryEvenWithASentence",
                Input(hasCurrentLine: true, health: .interrupted("断了")),
                CaptionStatus(text: "断了", canRetry: true)
            ),
            (
                "When_PermissionIsMissing_Then_OffersSettings",
                Input(health: .interrupted("没有权限"), needsSettings: true),
                CaptionStatus(text: "没有权限", canRetry: true, needsSettings: true)
            ),
            (
                "When_TranscriptExists_Then_RecognitionErrorIsIgnored",
                Input(hasTranscript: true, hasCurrentLine: true, health: .interrupted("断了")),
                nil
            )
        ]
        for testCase in cases {
            let got = CaptionStatus.make(
                isLoadingTranscript: testCase.input.isLoadingTranscript,
                hasTranscript: testCase.input.hasTranscript,
                hasCurrentLine: testCase.input.hasCurrentLine,
                health: testCase.input.health,
                needsSettings: testCase.input.needsSettings,
                hasPendingCaptions: testCase.input.hasPendingCaptions
            )
            XCTAssertEqual(got, testCase.want, testCase.name)
        }
    }

    func testCaptionStatus_Make_When_DictationIsOff_Then_SaysSoAndOffersTheSetting() {
        let got = CaptionStatus.make(
            isLoadingTranscript: false,
            hasTranscript: false,
            hasCurrentLine: false,
            health: .interrupted(CaptionFailure.dictationOff.text),
            needsSettings: false,
            needsDictation: true,
            hasPendingCaptions: false
        )
        XCTAssertEqual(
            got,
            CaptionStatus(text: "字幕需要先打开电脑的听写", canRetry: true, needsDictation: true)
        )
    }

    func testCaptionFailure_Init() {
        let dictation = "Siri and Dictation are disabled"
        let cases: [(name: String, error: Error, want: CaptionFailure)] = [
            ("When_SpeechSaysDictationIsOff_Then_DictationOff",
             NSError(domain: "kLSRErrorDomain", code: 201, userInfo: [NSLocalizedDescriptionKey: dictation]), .dictationOff),
            ("When_AnotherDomainSaysTheSame_Then_DictationOff",
             NSError(domain: "kAFAssistantErrorDomain", code: 1, userInfo: [NSLocalizedDescriptionKey: dictation]), .dictationOff),
            ("When_TheNetworkFails_Then_NoNetwork", URLError(.notConnectedToInternet), .noNetwork),
            ("When_TheStationStreamIsBad_Then_Stream", HLSError.badStatus(404), .stream(.badStatus(404))),
            ("When_Unknown_Then_Unknown", NSError(domain: "kAFAssistantErrorDomain", code: 1107), .unknown)
        ]
        for testCase in cases {
            let got = CaptionFailure(testCase.error)
            XCTAssertEqual(got, testCase.want, testCase.name)
        }
        XCTAssertEqual(CaptionFailure.unknown.text, "字幕暂时出不来")
        XCTAssertEqual(CaptionFailure.noNetwork.text, "网络不通，字幕停了")
        XCTAssertEqual(CaptionFailure.stream(.badStatus(503)).text, "字幕暂时出不来")
        XCTAssertEqual(CaptionFailure.stream(.invalidPlaylist).text, "字幕暂时出不来")
        XCTAssertEqual(CaptionFailure.stream(.unsupportedFormat).text, "这个台出不了字幕")
    }

    func testLiveStreamTranscriber_LiveDelayForBuffer() {
        let cases: [(name: String, buffer: Double?, want: Double?)] = [
            ("When_ThePlayerCannotTell_Then_None", nil, nil),
            ("When_TheBufferIsTooShortToTrust_Then_None", 0.6, nil),
            ("When_NotANumber_Then_None", .nan, nil),
            ("When_Short_Then_AtLeastTwoSeconds", 1.0, 2.0),
            ("When_Usual_Then_OneSecondMore", 7.5, 8.5),
            ("When_Long_Then_AtMostTwentyTwo", 40, 22)
        ]
        for testCase in cases {
            XCTAssertEqual(LiveStreamTranscriber.liveDelay(forBuffer: testCase.buffer), testCase.want, testCase.name)
        }
    }

    func testCaptionSyncFix_DelayChange() {
        XCTAssertEqual(CaptionSyncFix.tooEarly.delayChange, 0.5, "captions that come too early are shown later")
        XCTAssertEqual(CaptionSyncFix.tooLate.delayChange, -0.5, "captions that come too late are shown sooner")
    }

    func testCaptionSyncFix_DelayText() {
        let cases: [(name: String, seconds: Double, want: String)] = [
            ("When_NoDelay_Then_ZeroSeconds", 0, "延后 0 秒"),
            ("When_HalfStep_Then_OneDecimal", 2.5, "延后 2.5 秒"),
            ("When_WholeSeconds_Then_NoDecimal", 25, "延后 25 秒")
        ]
        for testCase in cases {
            XCTAssertEqual(CaptionSyncFix.delayText(seconds: testCase.seconds), testCase.want, testCase.name)
        }
    }

    func testLiveStreamTranscriber_Apply_MovesTheDelayAndStopsAtTheLimit() {
        let transcriber = LiveStreamTranscriber()
        XCTAssertEqual(transcriber.liveDelaySeconds, 0)
        XCTAssertFalse(transcriber.canApply(.tooLate), "the delay cannot go below zero")
        XCTAssertTrue(transcriber.canApply(.tooEarly))

        transcriber.apply(.tooEarly)
        XCTAssertEqual(transcriber.liveDelaySeconds, 0.5)
        XCTAssertTrue(transcriber.canApply(.tooLate))

        transcriber.apply(.tooLate)
        XCTAssertEqual(transcriber.liveDelaySeconds, 0)
    }
}
