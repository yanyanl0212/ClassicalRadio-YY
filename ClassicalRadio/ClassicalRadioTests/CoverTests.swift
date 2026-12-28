import XCTest

@MainActor
final class CoverTests: XCTestCase {
    private let album = URL(string: "https://img.example/album/600x600bb.jpg")!
    private let episodeImage = URL(string: "https://img.example/episode.jpg")!
    private let podcastImage = URL(string: "https://img.example/podcast.jpg")!

    private func lookup(_ level: AppleMusicMatchLevel) -> AppleMusicLookup {
        AppleMusicLookup(level: level, url: nil, matchedTitle: nil, artworkURL: album)
    }

    // MARK: - Tile

    func testCoverTile_Init_KeepsBuiltInStationColors() {
        let cases: [(name: String, want: UInt32)] = [
            ("BBC Radio 3", 0x2B3A55),
            ("France Musique", 0x3B6E8F),
            ("WQXR New York", 0x8A5A6B),
            ("Classic FM", 0x5F7A61),
            ("WFMT (98.7 FM, Chicago)", 0x9A7B4F),
            ("香港电台第四台 (RTHK Radio 4)", 0x6B6791)
        ]
        for testCase in cases {
            XCTAssertEqual(CoverTile(name: testCase.name).color, testCase.want, testCase.name)
        }
    }

    /// The expected colours are worked out by hand, so a change of the hash shows up here.
    func testCoverTile_Init_GivesOtherNamesAColorThatNeverChanges() {
        let cases: [(name: String, want: Int)] = [
            ("Sticky Notes", 5),
            ("The Player's Box", 2),
            ("声东击西", 0),
            ("Record Review", 4)
        ]
        for testCase in cases {
            XCTAssertEqual(CoverTile(name: testCase.name).color, CoverTile.palette[testCase.want], testCase.name)
        }
    }

    func testCoverTile_Label_LeavesOutWhatIsInBrackets() {
        let cases: [(name: String, want: String)] = [
            ("BBC Radio 3", "BBC Radio 3"),
            ("WFMT (98.7 FM, Chicago)", "WFMT"),
            ("经典947 (FM 94.7)", "经典947"),
            ("香港电台第四台（RTHK Radio 4）", "香港电台第四台"),
            ("(Untitled)", "(Untitled)")
        ]
        for testCase in cases {
            XCTAssertEqual(CoverTile.label(for: testCase.name), testCase.want, testCase.name)
        }
    }

    // MARK: - Which picture

    func testAppleMusicLookup_CoverURL_ForAMatchedTrackOnly() {
        XCTAssertEqual(lookup(.exactTrack).coverURL, album)
        XCTAssertEqual(lookup(.approximateVersion).coverURL, album)
        XCTAssertNil(lookup(.searchFallback).coverURL)
    }

    func testAppleMusicLookup_NeedsMatchNote_OnlyForAnExactMatchWithACover() {
        XCTAssertTrue(lookup(.exactTrack).needsMatchNote)
        XCTAssertFalse(lookup(.approximateVersion).needsMatchNote)
        XCTAssertFalse(lookup(.searchFallback).needsMatchNote)
        XCTAssertFalse(
            AppleMusicLookup(level: .exactTrack, url: nil, matchedTitle: nil, artworkURL: nil).needsMatchNote
        )
    }

    func testCover_Radio_ShowsAlbumOfAMatchedTrack() {
        let cases: [(name: String, track: AppleMusicLookup?, want: URL?)] = [
            ("When_ExactTrack_Then_Album", lookup(.exactTrack), album),
            ("When_OtherRecording_Then_Album", lookup(.approximateVersion), album),
            ("When_NotFound_Then_Tile", lookup(.searchFallback), nil),
            ("When_NoTrackOrNoAnswerYet_Then_Tile", nil, nil)
        ]
        for testCase in cases {
            let cover = Cover.radio(stationName: "Classic FM", track: testCase.track)
            XCTAssertEqual(cover.imageURL, testCase.want, testCase.name)
            XCTAssertEqual(cover.tile, CoverTile(name: "Classic FM"), testCase.name)
        }
    }

    func testCover_Podcast_PrefersEpisodeImageThenPodcastImage() {
        let cases: [(name: String, episode: URL?, podcast: URL?, want: URL?)] = [
            ("When_EpisodeHasImage_Then_EpisodeImage", episodeImage, podcastImage, episodeImage),
            ("When_OnlyPodcastHasImage_Then_PodcastImage", nil, podcastImage, podcastImage),
            ("When_NoImage_Then_Tile", nil, nil, nil)
        ]
        for testCase in cases {
            let cover = Cover.podcast(name: "Sticky Notes", episodeImage: testCase.episode, podcastImage: testCase.podcast)
            XCTAssertEqual(cover.imageURL, testCase.want, testCase.name)
            XCTAssertEqual(cover.tile.label, "Sticky Notes", testCase.name)
        }
    }

    func testCover_Playing_FollowsTheKindOfItem() {
        let station = PlaybackItem.live(subscriptionID: UUID(), name: "Classic FM", url: URL(string: "https://radio.example/a")!)
        let episode = PlaybackItem.episode(
            subscriptionID: UUID(),
            podcastName: "Sticky Notes",
            episode: Episode(
                id: "1",
                title: "Episode",
                audioURL: URL(string: "https://pod.example/1.mp3")!,
                pubDate: nil,
                durationText: nil,
                summary: nil,
                artworkURL: nil
            )
        )

        XCTAssertEqual(
            Cover.playing(station, track: lookup(.exactTrack), podcastImage: nil),
            Cover(name: "Classic FM", imageURL: album)
        )
        // A track answer left from a station must not reach an episode.
        XCTAssertEqual(
            Cover.playing(episode, track: lookup(.exactTrack), podcastImage: podcastImage),
            Cover(name: "Sticky Notes", imageURL: podcastImage)
        )
    }

    // MARK: - Where the picture comes from

    func testAppleMusicCatalog_ArtworkURL_AsksForLargerPicture() {
        XCTAssertEqual(
            AppleMusicCatalog.artworkURL(fromThumbnail: "https://is1-ssl.mzstatic.com/image/thumb/a/b.jpg/100x100bb.jpg"),
            URL(string: "https://is1-ssl.mzstatic.com/image/thumb/a/b.jpg/600x600bb.jpg")
        )
        XCTAssertNil(AppleMusicCatalog.artworkURL(fromThumbnail: nil))
    }

    func testRSSFeedService_ParseFeed_TellsPodcastImageFromEpisodeImage() throws {
        let cases: [(name: String, channel: String, item: String, wantPodcast: String?, wantEpisode: String?)] = [
            (
                "When_BothHaveImages_Then_EachKeepsItsOwn",
                #"<itunes:image href="https://img.example/show.jpg"/>"#,
                #"<itunes:image href="https://img.example/ep.jpg"/>"#,
                "https://img.example/show.jpg",
                "https://img.example/ep.jpg"
            ),
            (
                "When_OnlyPodcastHasImage_Then_EpisodeHasNone",
                #"<itunes:image href="https://img.example/show.jpg"/>"#,
                "",
                "https://img.example/show.jpg",
                nil
            ),
            (
                "When_OnlyPlainRSSImage_Then_Used",
                "<image><url>https://img.example/plain.png</url><title>Show</title></image>",
                "",
                "https://img.example/plain.png",
                nil
            ),
            (
                "When_BothKindsOfPodcastImage_Then_ITunesOne",
                #"<image><url>https://img.example/plain.png</url></image><itunes:image href="https://img.example/show.jpg"/>"#,
                "",
                "https://img.example/show.jpg",
                nil
            ),
            ("When_NoImage_Then_None", "", "", nil, nil)
        ]
        for testCase in cases {
            let xml = """
            <rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel>
            <title>Show</title>\(testCase.channel)
            <item><title>One</title>\(testCase.item)
            <enclosure url="https://pod.example/1.mp3" type="audio/mpeg"/></item>
            </channel></rss>
            """
            let feed = try RSSFeedService.parseFeed(Data(xml.utf8), baseURL: URL(string: "https://pod.example/rss")!)

            XCTAssertEqual(feed.artworkURL?.absoluteString, testCase.wantPodcast, testCase.name)
            XCTAssertEqual(feed.episodes.first?.artworkURL?.absoluteString, testCase.wantEpisode, testCase.name)
        }
    }

    // MARK: - Saved data

    func testTrackHistoryEntry_Decode_ReadsEntrySavedBeforeCovers() throws {
        let json = """
        [{"id":"5B0E8C0A-33A0-4D0B-9C4C-0A2B6A3C1D11","title":"Bach - Air",
        "stationID":"6C1F9D1B-44B1-4E1C-8D5D-1B3C7B4D2E22","stationName":"A","timestamp":700000000}]
        """
        let entries = try JSONDecoder().decode([TrackHistoryEntry].self, from: Data(json.utf8))

        XCTAssertEqual(entries.first?.title, "Bach - Air")
        XCTAssertNil(entries.first?.artworkURL)
    }

    func testFavoriteTrack_Decode_ReadsTrackSavedBeforeCovers() throws {
        let json = """
        [{"id":"5B0E8C0A-33A0-4D0B-9C4C-0A2B6A3C1D11","rawTitle":"Bach - Air","cleanedQuery":"Bach Air",
        "stationName":"A","savedAt":700000000,"status":"needsManualOpen","matchLevel":"exactTrack",
        "matchedTrackName":"Air","appleMusicURLString":"https://music.apple.com/x"}]
        """
        let tracks = try JSONDecoder().decode([FavoriteTrack].self, from: Data(json.utf8))

        XCTAssertEqual(tracks.first?.matchedTrackName, "Air")
        XCTAssertNil(tracks.first?.artworkURL)
    }

    func testAppBackup_Init_ReadsBackupMadeBeforeCovers() throws {
        let json = """
        {"version":1,"exportedAt":700000000,
        "subscriptions":[],"favoriteEpisodes":[],"podcastQueue":[],"podcastHistory":[],
        "favoriteTracks":[{"id":"5B0E8C0A-33A0-4D0B-9C4C-0A2B6A3C1D11","rawTitle":"Bach - Air",
        "cleanedQuery":"Bach Air","stationName":"A","savedAt":700000000,"status":"pending"}],
        "trackHistory":[{"id":"7D2A0E2C-55C2-4F2D-9E6E-2C4D8C5E3F33","title":"Bach - Air",
        "stationID":"6C1F9D1B-44B1-4E1C-8D5D-1B3C7B4D2E22","stationName":"A","timestamp":700000000}]}
        """
        let backup = try AppBackup(data: Data(json.utf8))

        XCTAssertEqual(backup.favoriteTracks.map(\.rawTitle), ["Bach - Air"])
        XCTAssertEqual(backup.trackHistory.map(\.title), ["Bach - Air"])
    }

    func testAppBackup_Remapped_KeepsTrackArtwork() {
        let old = UUID()
        let new = UUID()
        var backup = AppBackup()
        backup.trackHistory = [TrackHistoryEntry(title: "T", stationID: old, stationName: "A", artworkURL: album)]

        let entry = backup.remapped([old: new]).trackHistory.first

        XCTAssertEqual(entry?.stationID, new)
        XCTAssertEqual(entry?.artworkURL, album)
    }

    func testTrackHistoryStore_SetArtwork_MarksTheNewestEntryOfThatTitle() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fileURL = folder.appendingPathComponent("TrackHistory.json")
        let station = UUID()
        let store = TrackHistoryStore(fileURL: fileURL)
        store.add(title: "Bach - Air", stationID: station, stationName: "A")
        store.add(title: "Satie - Gymnopédie", stationID: station, stationName: "A")
        store.add(title: "Bach - Air", stationID: station, stationName: "A")

        store.setArtwork(album, title: "Bach - Air", stationID: station)
        store.setArtwork(album, title: "Bach - Air", stationID: UUID())

        XCTAssertEqual(TrackHistoryStore(fileURL: fileURL).entries.map(\.artworkURL), [album, nil, nil])
    }

    func testRecordSpin_Degrees_TurnsOnlyWhilePlaying() {
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        let quarterTurn = RecordSpin.secondsPerTurn / 4
        var spin = RecordSpin()
        XCTAssertEqual(spin.degrees(at: start.addingTimeInterval(60)), 0, "a record that never played has not turned")

        spin.setTurning(true, at: start)
        XCTAssertEqual(spin.degrees(at: start.addingTimeInterval(quarterTurn)), 90, accuracy: 0.001)

        spin.setTurning(false, at: start.addingTimeInterval(quarterTurn))
        XCTAssertEqual(
            spin.degrees(at: start.addingTimeInterval(quarterTurn + 60)), 90, accuracy: 0.001,
            "a pause keeps the angle"
        )

        spin.setTurning(true, at: start.addingTimeInterval(100))
        XCTAssertEqual(
            spin.degrees(at: start.addingTimeInterval(100 + quarterTurn)), 180, accuracy: 0.001,
            "playing again goes on from where it stopped"
        )
    }

    func testRecordSpin_SetTurning_RepeatedCallsDoNotRestart() {
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        var spin = RecordSpin()
        spin.setTurning(true, at: start)
        spin.setTurning(true, at: start.addingTimeInterval(1))

        XCTAssertEqual(spin.degrees(at: start.addingTimeInterval(RecordSpin.secondsPerTurn / 2)), 180, accuracy: 0.001)
    }

    func testRecordSpin_Degrees_StaysWithinOneTurn() {
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        var spin = RecordSpin()
        spin.setTurning(true, at: start)

        XCTAssertEqual(spin.degrees(at: start.addingTimeInterval(RecordSpin.secondsPerTurn * 5.25)), 90, accuracy: 0.001)
    }
}
