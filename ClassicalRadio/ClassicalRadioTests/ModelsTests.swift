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
}
