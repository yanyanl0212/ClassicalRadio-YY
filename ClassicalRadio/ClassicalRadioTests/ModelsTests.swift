import XCTest

final class TrackTitlePartsTests: XCTestCase {
    func testPodcastPlayHistoryEntry_ResumePosition() {
        let cases: [(name: String, position: Double?, completed: Bool, want: Double?)] = [
            ("When_StoppedInTheMiddle_Then_Continue", 750, false, 750),
            ("When_Finished_Then_StartOver", 750, true, nil),
            ("When_BarelyStarted_Then_StartOver", 0.5, false, nil),
            ("When_SavedByOlderVersion_Then_StartOver", nil, false, nil)
        ]
        for testCase in cases {
            let entry = PodcastPlayHistoryEntry(
                subscriptionID: UUID(),
                podcastName: "A",
                episode: Episode(
                    id: "1",
                    title: "1",
                    audioURL: URL(string: "https://podcast.example/1.mp3")!,
                    pubDate: nil,
                    durationText: nil,
                    summary: nil,
                    artworkURL: nil
                ),
                completed: testCase.completed,
                lastPositionSeconds: testCase.position
            )
            XCTAssertEqual(entry.resumePosition, testCase.want, testCase.name)
        }
    }

    func testTrackTitleParts_Init() {
        let cases: [(name: String, raw: String, title: String, artist: String?)] = [
            ("When_ArtistAndTitle_Then_Split", "Georgy Sviridov - Mysterious Nativity", "Mysterious Nativity", "Georgy Sviridov"),
            ("When_TitleHasDash_Then_KeepsIt", "Jordi Savall - Royal Fireworks - Overture", "Royal Fireworks - Overture", "Jordi Savall"),
            ("When_FieldsAreEmpty_Then_TitleOnly", " - The New York Philharmonic This Week -  -  - ", "The New York Philharmonic This Week", nil),
            ("When_NoSeparator_Then_TitleOnly", "Air on the G String", "Air on the G String", nil),
            ("When_NameHasHyphen_Then_KeepsIt", "Saint-Saëns - The Swan", "The Swan", "Saint-Saëns")
        ]
        for testCase in cases {
            let parts = TrackTitleParts(testCase.raw)
            XCTAssertEqual(parts.title, testCase.title, testCase.name)
            XCTAssertEqual(parts.artist, testCase.artist, testCase.name)
        }
    }

    func testTrackTitleParts_IsStationNotice() {
        XCTAssertTrue(TrackTitleParts.isStationNotice("WQXR - wqxr.org", stationName: "WQXR"))
        XCTAssertFalse(TrackTitleParts.isStationNotice("Bach - Air on the G String", stationName: "WQXR"))
        XCTAssertFalse(TrackTitleParts.isStationNotice("WQXR", stationName: "WQXR"))
    }

    func testTrackTitleParts_IsPlayoutLabel() {
        let cases: [(raw: String, want: Bool)] = [
            ("VT 92-4-FM 2026-12-17 1004", true),
            ("GL 2025 - If music be the food of love, MC S924", true),
            ("TR 2026 - Requests & Dedications", true),
            ("ENGLISH NEWS HEADLINES - MAIN", true),
            ("Morning News - Bulletin", true),
            ("18:00:Nachrichten - Aktuelle Nachrichten rund um die Uhr.", true),
            ("9:05 Kontext - Die Kultursendung", true),
            ("18:00 Nachrichten", true),
            ("18:00:Nachrichten", true),
            // A title that begins this way and comes without a performer is hidden too.
            ("10:15 Saturday Night", true),
            ("John Cage - 4:33", false),
            ("4:33", false),
            ("The Cure - 10:15 Saturday Night", false),
            ("Matthew Halsall - The Temple Within", false),
            ("2Cellos - Thunderstruck", false),
            ("Paul Hindemith - Neues vom Tage (News of the Day)", false),
            ("Sam Newsome - Monk's Dream", false),
            ("MAIN", false),
            ("Chloe Chua, Singapore Symphony Orchestra, Mario Venzago - Violin Concerto No.1 In D, Op.6 - Rondo", false),
            ("Bach - Air on the G String", false),
            ("U2 - 1979", false),
            ("ABBA 1976 Live - Dancing Queen", false),
            ("Vivaldi - Concerto RV 2025", false),
            ("VT Symphony Orchestra - Overture", false),
            ("Symphony No. 5", false)
        ]
        for testCase in cases {
            XCTAssertEqual(TrackTitleParts.isPlayoutLabel(testCase.raw), testCase.want, testCase.raw)
        }
    }

    func testPlaybackItem_IsEpisode() {
        let podcast = UUID()
        let episode = Episode(
            id: "e1", title: "One", audioURL: URL(string: "https://example.com/1.mp3")!,
            pubDate: nil, durationText: nil, summary: nil, artworkURL: nil
        )
        let item = PlaybackItem.episode(subscriptionID: podcast, podcastName: "Show", episode: episode)
        let station = PlaybackItem.live(subscriptionID: podcast, name: "Station", url: URL(string: "https://example.com/live")!)

        XCTAssertTrue(item.isEpisode("e1", of: podcast))
        XCTAssertFalse(item.isEpisode("e2", of: podcast))
        XCTAssertFalse(item.isEpisode("e1", of: UUID()))
        XCTAssertFalse(station.isEpisode("e1", of: podcast))
    }

    func testTranscriptCues_ActiveIndex() {
        let cues = [
            TranscriptCue(startTime: 10, endTime: 12, text: "One"),
            TranscriptCue(startTime: 12, endTime: 15, text: "Two"),
            TranscriptCue(startTime: 30, endTime: 32, text: "Three")
        ]
        let cases: [(name: String, time: Double, want: Int?)] = [
            ("When_BeforeTheFirst_Then_None", 5, nil),
            ("When_InsideACue_Then_ThatCue", 11, 0),
            ("When_TwoCuesMeet_Then_TheLater", 12, 1),
            ("When_JustAfterACue_Then_StillThatCue", 15.4, 1),
            ("When_BetweenCues_Then_TheOneBefore", 20, 1),
            ("When_AfterTheLast_Then_TheLast", 99, 2)
        ]
        for testCase in cases {
            XCTAssertEqual(cues.activeIndex(at: testCase.time), testCase.want, testCase.name)
        }
        XCTAssertNil([TranscriptCue]().activeIndex(at: 5))
    }

    func testPlaybackSpeed_Next() {
        let cases: [(name: String, rate: Float, want: Float)] = [
            ("When_Normal_Then_Faster", 1.0, 1.25),
            ("When_Fastest_Then_WrapsToSlow", 1.5, 0.8),
            ("When_Slow_Then_Normal", 0.8, 1.0),
            ("When_OnlyInLongPressList_Then_Normal", 2.0, 1.0)
        ]
        for testCase in cases {
            XCTAssertEqual(PlaybackSpeed.next(after: testCase.rate), testCase.want, testCase.name)
        }
    }

    func testPlaybackSpeed_Text() {
        XCTAssertEqual(PlaybackSpeed.all.map(PlaybackSpeed.text), ["0.5x", "0.8x", "1x", "1.25x", "1.5x", "1.75x", "2x"])
    }

    func testResumeTarget_Latest() {
        let station = Subscription(name: "A", urlString: "https://radio.example/a", type: .radio)
        let episode = Episode(
            id: "1",
            title: "E",
            audioURL: URL(string: "https://pod.example/1.mp3")!,
            pubDate: nil,
            durationText: "",
            summary: nil,
            artworkURL: nil
        )
        let heardAt = Date(timeIntervalSince1970: 1_000)
        let entry = PodcastPlayHistoryEntry(subscriptionID: UUID(), podcastName: "P", episode: episode, playedAt: heardAt)
        let cases: [(name: String, radio: Subscription?, radioAt: Date?, podcast: PodcastPlayHistoryEntry?, want: ResumeTarget?)] = [
            ("When_Nothing_Then_Nil", nil, nil, nil, nil),
            ("When_OnlyRadio_Then_Radio", station, nil, nil, .radio(station)),
            ("When_OnlyPodcast_Then_Podcast", nil, nil, entry, .podcast(entry)),
            ("When_RadioLater_Then_Radio", station, heardAt.addingTimeInterval(60), entry, .radio(station)),
            ("When_PodcastLater_Then_Podcast", station, heardAt.addingTimeInterval(-60), entry, .podcast(entry)),
            ("When_RadioTimeUnknown_Then_Podcast", station, nil, entry, .podcast(entry))
        ]
        for testCase in cases {
            let got = ResumeTarget.latest(radio: testCase.radio, radioPlayedAt: testCase.radioAt, podcast: testCase.podcast)
            XCTAssertEqual(got, testCase.want, testCase.name)
        }
    }

    func testResumeTarget_Key_StaysTheSameWhenHeardAgain() {
        let station = Subscription(name: "A", urlString: "https://radio.example/a", type: .radio)
        let podcast = UUID()
        func entry(_ episodeID: String, at seconds: TimeInterval) -> PodcastPlayHistoryEntry {
            let episode = Episode(
                id: episodeID, title: "E", audioURL: URL(string: "https://pod.example/1.mp3")!,
                pubDate: nil, durationText: nil, summary: nil, artworkURL: nil
            )
            return PodcastPlayHistoryEntry(
                subscriptionID: podcast, podcastName: "P", episode: episode, playedAt: Date(timeIntervalSince1970: seconds)
            )
        }

        XCTAssertEqual(ResumeTarget.podcast(entry("1", at: 1)).key, ResumeTarget.podcast(entry("1", at: 2)).key)
        XCTAssertNotEqual(ResumeTarget.podcast(entry("1", at: 1)).key, ResumeTarget.podcast(entry("2", at: 1)).key)
        XCTAssertNotEqual(ResumeTarget.radio(station).key, ResumeTarget.podcast(entry("1", at: 1)).key)
    }

    func testPlaybackFailure_Text() {
        let url = URL(string: "https://radio.example/a")!
        let station = PlaybackItem.live(subscriptionID: UUID(), name: "A", url: url)
        let episode = PlaybackItem.episode(
            subscriptionID: UUID(), podcastName: "P",
            episode: Episode(
                id: "1", title: "E", audioURL: url, pubDate: nil, durationText: nil, summary: nil, artworkURL: nil
            )
        )
        let cases: [(name: String, failure: PlaybackFailure, item: PlaybackItem, want: String)] = [
            ("When_NoNetwork_Then_SaysSo", .noNetwork, station, "网络不通，播不了"),
            ("When_AStationFails_Then_NamesTheStation", .unreachable, station, "这个台现在连不上，过一会儿再试"),
            ("When_AnEpisodeFails_Then_NamesTheEpisode", .unreachable, episode, "这一集现在播不了，过一会儿再试"),
            ("When_AStationIsBlockedHere_Then_SaysSo", .regionBlocked, station, "这个台在你所在的地区听不了"),
            ("When_AnEpisodeIsGone_Then_SaysSo", .gone, episode, "这一集的音频已经不在了")
        ]
        for testCase in cases {
            XCTAssertEqual(testCase.failure.text(for: testCase.item), testCase.want, testCase.name)
        }
    }

    func testPlaybackFailure_InitHTTPStatus() {
        let cases: [(name: String, status: Int, isRegionBlock: Bool, want: PlaybackFailure?)] = [
            ("When_451_Then_RegionBlocked", 451, false, .regionBlocked),
            ("When_403AboutRegion_Then_RegionBlocked", 403, true, .regionBlocked),
            ("When_403Otherwise_Then_Nothing", 403, false, nil),
            ("When_404_Then_Gone", 404, false, .gone),
            ("When_200_Then_Nothing", 200, false, nil)
        ]
        for testCase in cases {
            let got = PlaybackFailure(httpStatus: testCase.status, isRegionBlock: testCase.isRegionBlock)
            XCTAssertEqual(got, testCase.want, testCase.name)
        }
    }
}
