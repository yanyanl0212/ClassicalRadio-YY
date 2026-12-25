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
}
