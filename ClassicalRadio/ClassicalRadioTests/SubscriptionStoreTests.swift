import XCTest

@MainActor
final class SubscriptionStoreTests: XCTestCase {
    /// Its own, so that two runs of the tests at once do not write over each other.
    private let suiteName = "ClassicalRadioTests-\(UUID().uuidString)"
    private lazy var defaults = UserDefaults(suiteName: suiteName)!
    private let storageKey = "classical_radio_subscriptions_v1"

    override func setUp() async throws {
        clearDefaults()
    }

    override func tearDown() async throws {
        clearDefaults()
        defaults.removePersistentDomain(forName: suiteName)
    }

    /// An update must not lose the stations saved by older versions.
    func testSubscriptionStore_Init_KeepsDataFromOlderVersions() throws {
        let id = UUID()
        let saved = """
        [{"id":"\(id.uuidString)","name":"我的电台","urlString":"https://radio.example/live","type":"radio","dateAdded":780000000}]
        """
        defaults.set(Data(saved.utf8), forKey: storageKey)

        let subscription = try XCTUnwrap(SubscriptionStore(defaults: defaults).subscription(id: id))

        XCTAssertEqual(subscription.name, "我的电台")
        XCTAssertEqual(subscription.urlString, "https://radio.example/live")
        XCTAssertNil(subscription.speechLanguage)
    }

    func testSubscriptionStore_Init_BuiltInStationsHaveInfo() {
        let stations = SubscriptionStore(defaults: defaults).radioSubscriptions

        XCTAssertFalse(stations.isEmpty)
        for station in stations {
            XCTAssertNotNil(StationCatalog.info(for: station.urlString)?.summary, station.name)
        }
    }

    func testSubscriptionStore_SpeechLanguage() throws {
        let store = SubscriptionStore(defaults: defaults)
        store.add(name: "自己加的", urlString: "https://radio.example/live", type: .radio)
        let cases: [(name: String, station: String, want: SpeechLanguage)] = [
            ("When_BuiltInGerman_Then_German", "Radio Swiss Classic", .german),
            ("When_BuiltInChinese_Then_Chinese", "经典947 (FM 94.7)", .chinese),
            ("When_BuiltInPodcast_Then_Preset", "声东击西", .chinese),
            ("When_AddedByUser_Then_English", "自己加的", .english)
        ]
        for testCase in cases {
            let station = try XCTUnwrap(store.subscriptions.first { $0.name == testCase.station }, testCase.name)
            XCTAssertEqual(store.speechLanguage(for: station.id), testCase.want, testCase.name)
        }
        XCTAssertEqual(store.speechLanguage(for: UUID()), .english)
    }

    func testSubscriptionStore_SetSpeechLanguage_SurvivesRestart() throws {
        let store = SubscriptionStore(defaults: defaults)
        let station = try XCTUnwrap(store.subscriptions.first { $0.name == "Radio Swiss Classic" })

        store.setSpeechLanguage(.french, for: station.id)

        XCTAssertEqual(SubscriptionStore(defaults: defaults).speechLanguage(for: station.id), .french)
    }

    func testSubscriptionStore_Add_KeepsChosenLanguage() throws {
        let store = SubscriptionStore(defaults: defaults)

        store.add(name: "中文台", urlString: "https://radio.example/zh", type: .radio, language: .chinese)

        let station = try XCTUnwrap(SubscriptionStore(defaults: defaults).subscriptions.first { $0.name == "中文台" })
        XCTAssertEqual(store.speechLanguage(for: station.id), .chinese)
    }

    func testSubscriptionStore_SetFeedLanguage() throws {
        let cases: [(name: String, chosen: SpeechLanguage?, want: SpeechLanguage)] = [
            ("When_NothingChosen_Then_FeedLanguage", nil, .french),
            ("When_UserChose_Then_Kept", .german, .german)
        ]
        for testCase in cases {
            defaults.removeObject(forKey: storageKey)
            let store = SubscriptionStore(defaults: defaults)
            store.add(name: "播客", urlString: "https://pod.example/rss", type: .podcast, language: testCase.chosen)
            let podcast = try XCTUnwrap(store.subscriptions.first { $0.name == "播客" }, testCase.name)

            store.setFeedLanguage(.french, for: podcast.id)

            XCTAssertEqual(SubscriptionStore(defaults: defaults).speechLanguage(for: podcast.id), testCase.want, testCase.name)
        }
    }

    func testSpeechLanguage_InitLanguageTag() {
        let cases: [(tag: String, want: SpeechLanguage?)] = [
            ("zh-cn", .chinese), ("zh-Hans-CN", .chinese), ("en", .english), ("en-US", .english),
            ("en-GB", .englishUK), (" de-AT ", .german), ("fr", .french), ("ja", nil), ("", nil)
        ]
        for testCase in cases {
            XCTAssertEqual(SpeechLanguage(languageTag: testCase.tag), testCase.want, testCase.tag)
        }
    }

    func testRSSFeedService_ParseFeed_ReadsFeedLanguage() throws {
        let cases: [(name: String, channel: String, want: String?)] = [
            ("When_ChannelHasLanguage_Then_Read", "<language>zh-cn</language>", "zh-cn"),
            ("When_NoLanguage_Then_Nil", "", nil)
        ]
        for testCase in cases {
            let xml = """
            <rss><channel><title>P</title>\(testCase.channel)
            <item><title>E</title><language>ja</language><enclosure url="https://pod.example/e.mp3" type="audio/mpeg"/></item>
            </channel></rss>
            """

            let feed = try RSSFeedService.parseFeed(Data(xml.utf8), baseURL: URL(string: "https://pod.example/rss")!)

            XCTAssertEqual(feed.language, testCase.want, testCase.name)
            XCTAssertEqual(feed.episodes.count, 1, testCase.name)
        }
    }

    func testRSSFeedService_ParseFeed_ReadsWhatThePodcastSaysOfItself() throws {
        let xml = """
        <rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel><title>P</title>
        <description>&lt;p&gt;About &amp;amp;ldquo;tennis&amp;amp;rdquo; &amp;#8212; weekly.&lt;/p&gt;</description>
        <itunes:author>Rhapsody</itunes:author>
        <image><title>P</title><description>logo</description></image>
        <item><title>E1</title><description>first</description><pubDate>Mon, 01 Dec 2025 10:00:00 GMT</pubDate><enclosure url="https://pod.example/1.mp3" type="audio/mpeg"/></item>
        <item><title>E2</title><pubDate>Mon, 08 Dec 2025 10:00:00 GMT</pubDate><enclosure url="https://pod.example/2.mp3" type="audio/mpeg"/></item>
        </channel></rss>
        """

        let info = try RSSFeedService.parseFeed(Data(xml.utf8), baseURL: URL(string: "https://pod.example/rss")!).info

        XCTAssertEqual(info.summary, "About \u{201C}tennis\u{201D} \u{2014} weekly.")
        XCTAssertEqual(info.author, "Rhapsody")
        XCTAssertEqual(info.episodeCount, 2)
        XCTAssertEqual(info.latestEpisodeDate, Date(timeIntervalSince1970: 1_765_188_000))
    }

    func testSubscriptionStore_SpeechLanguage_IgnoresUnknownValue() throws {
        let id = UUID()
        let saved = """
        [{"id":"\(id.uuidString)","name":"A","urlString":"https://radio.example","type":"radio","dateAdded":0,"speechLanguage":"xx"}]
        """
        defaults.set(Data(saved.utf8), forKey: storageKey)

        XCTAssertEqual(SubscriptionStore(defaults: defaults).speechLanguage(for: id), .english)
    }

    func testSubscriptionStore_ToggleStar_MovesToTopAndBack() throws {
        let store = SubscriptionStore(defaults: defaults)
        let original = store.radioSubscriptions.map(\.name)
        let podcasts = store.podcastSubscriptions
        let first = store.radioSubscriptions[3]
        let second = store.radioSubscriptions[5]

        store.toggleStar(first)
        store.toggleStar(second)

        let restarted = SubscriptionStore(defaults: defaults)
        XCTAssertEqual(restarted.radioSubscriptions.prefix(2).map(\.name), [second.name, first.name])
        XCTAssertEqual(
            restarted.radioSubscriptions.dropFirst(2).map(\.name),
            original.filter { $0 != first.name && $0 != second.name }
        )
        XCTAssertEqual(restarted.podcastSubscriptions, podcasts)

        restarted.toggleStar(first)
        restarted.toggleStar(second)
        XCTAssertEqual(restarted.radioSubscriptions.map(\.name), original)
    }

    /// Tests run in their own process, so this never touches the app's data.
    private func clearDefaults() {
        for key in defaults.dictionaryRepresentation().keys
        where key.hasPrefix("classical_radio_") || key.hasPrefix("seeded_") {
            defaults.removeObject(forKey: key)
        }
    }
}
