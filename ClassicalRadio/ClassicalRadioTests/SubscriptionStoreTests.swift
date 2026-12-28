import XCTest

@MainActor
final class SubscriptionStoreTests: XCTestCase {
    private let defaults = MemoryDefaults()
    private let storageKey = "classical_radio_subscriptions_v1"

    override func setUp() async throws {
        clearDefaults()
    }

    override func tearDown() async throws {
        clearDefaults()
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

    func testSubscriptionStore_Init_AddsLaterBuiltInsBelowTheFirst() {
        let store = SubscriptionStore(defaults: defaults)

        XCTAssertEqual(StationCatalog.laterBuiltIns.count, 27)
        XCTAssertEqual(Set(StationCatalog.laterBuiltIns.map(\.seedKey)).count, 27)
        XCTAssertEqual(store.subscriptions.count, 13 + 27)
        XCTAssertEqual(store.subscriptions.suffix(27).map(\.name), StationCatalog.laterBuiltIns.map(\.name))
        XCTAssertEqual(store.radioSubscriptions.count, 10 + 16)
        XCTAssertEqual(store.podcastSubscriptions.suffix(11).map(\.displayedSummary?.isEmpty), Array(repeating: false, count: 11))
    }

    /// An install from before they existed gets each once, and not the ones it already has by address.
    func testSubscriptionStore_Init_AddsLaterBuiltInsToAnOlderInstall() throws {
        let mine = UUID()
        let saved = """
        [{"id":"\(mine.uuidString)","name":"我加的 P2","urlString":"https://live-icy.dr.dk/A/A04H.mp3","type":"radio","dateAdded":0}]
        """
        defaults.set(Data(saved.utf8), forKey: storageKey)
        for key in ["the_players_box", "wfan_ny", "classic_fm", "nothing_major", "classic_947", "shengdongjixi",
                    "bbc_radio_3", "france_musique", "wfmt_chicago", "symphony_924", "rthk_radio_4"] {
            defaults.set(true, forKey: "seeded_\(key)_v1")
        }

        let store = SubscriptionStore(defaults: defaults)

        XCTAssertEqual(store.subscriptions.count, 27)
        XCTAssertEqual(store.subscriptions.first?.id, mine)
        XCTAssertEqual(store.subscriptions.filter { $0.urlString == "https://live-icy.dr.dk/A/A04H.mp3" }.map(\.name), ["我加的 P2"])

        let klara = try XCTUnwrap(store.subscriptions.first { $0.name == "Klara" })
        store.delete(klara)

        let restarted = SubscriptionStore(defaults: defaults)
        XCTAssertEqual(restarted.subscriptions.count, 26)
        XCTAssertNil(restarted.subscriptions.first { $0.name == "Klara" })
    }

    func testSubscriptionStore_UnsupportedLanguage() throws {
        let store = SubscriptionStore(defaults: defaults)
        store.add(name: "自己加的", urlString: "https://radio.example/live", type: .radio)
        let danish = try XCTUnwrap(store.subscriptions.first { $0.name == "DR P2" })
        let dutchPodcast = try XCTUnwrap(store.subscriptions.first { $0.name == "Klassieke Mysteries" })
        let german = try XCTUnwrap(store.subscriptions.first { $0.name == "Radio Swiss Classic" })
        let mine = try XCTUnwrap(store.subscriptions.first { $0.name == "自己加的" })

        XCTAssertEqual(store.unsupportedLanguage(for: danish.id), "丹麦语")
        XCTAssertEqual(store.unsupportedLanguage(for: dutchPodcast.id), "荷兰语")
        XCTAssertNil(store.unsupportedLanguage(for: german.id))
        XCTAssertNil(store.unsupportedLanguage(for: mine.id))
        XCTAssertNil(store.unsupportedLanguage(for: UUID()))

        // The user's choice wins and is remembered. Forgetting it brings the preset back.
        store.setSpeechLanguage(.german, for: danish.id)
        let restarted = SubscriptionStore(defaults: defaults)
        XCTAssertNil(restarted.unsupportedLanguage(for: danish.id))
        XCTAssertEqual(restarted.speechLanguage(for: danish.id), .german)
        restarted.setSpeechLanguage(nil, for: danish.id)
        XCTAssertEqual(restarted.unsupportedLanguage(for: danish.id), "丹麦语")
    }

    func testSubscriptionStore_SetSummary() throws {
        let store = SubscriptionStore(defaults: defaults)
        store.add(name: "自己加的", urlString: "https://radio.example/live", type: .radio)
        let builtIn = try XCTUnwrap(store.subscriptions.first { $0.name == "DR P2" })
        let mine = try XCTUnwrap(store.subscriptions.first { $0.name == "自己加的" })
        XCTAssertEqual(builtIn.displayedSummary, "丹麦公共广播的古典音乐台。")
        XCTAssertNil(mine.displayedSummary)

        store.setSummary("  哥本哈根的台 \n", for: builtIn.id)
        store.setSummary("我的台", for: mine.id)

        let restarted = SubscriptionStore(defaults: defaults)
        XCTAssertEqual(restarted.subscription(id: builtIn.id)?.displayedSummary, "哥本哈根的台")
        XCTAssertEqual(restarted.subscription(id: mine.id)?.displayedSummary, "我的台")

        restarted.setSummary(" ", for: builtIn.id)
        restarted.setSummary("", for: mine.id)
        XCTAssertEqual(restarted.subscription(id: builtIn.id)?.displayedSummary, "丹麦公共广播的古典音乐台。")
        XCTAssertNil(restarted.subscription(id: mine.id)?.displayedSummary)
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

    func testPodcastInfo_LanguageName() {
        let cases: [(name: String, language: String?, unsupported: String?, want: String?)] = [
            ("When_PlainCode_Then_ChineseName", "nl", nil, "荷兰语"),
            ("When_CodeWithRegion_Then_ChineseName", "da-DK", nil, "丹麦语"),
            ("When_CaptionRowNamesIt_Then_Nil", "nl-NL", "荷兰语", nil),
            ("When_CaptionRowNamesAnother_Then_ChineseName", "it", "荷兰语", "意大利语"),
            ("When_CaptionsSupportIt_Then_Nil", "en-us", nil, nil),
            ("When_FeedNamesNone_Then_Nil", nil, nil, nil),
        ]
        for testCase in cases {
            let info = PodcastInfo(language: testCase.language, episodeCount: 0)
            XCTAssertEqual(info.languageName(unlessNamed: testCase.unsupported), testCase.want, testCase.name)
        }
    }

    func testSubscription_SummaryEdit() {
        let cases: [(name: String, text: String, draft: String, want: String, submitted: Bool)] = [
            ("When_Typed_Then_Kept", "古典音乐台", "古典音乐", "古典音乐台", false),
            ("When_ReturnAddsLine_Then_Submitted", "古典音乐台\n", "古典音乐台", "古典音乐台", true),
            ("When_ReturnInTheMiddle_Then_Submitted", "古典\n音乐台", "古典音乐台", "古典音乐台", true),
            ("When_LinesPasted_Then_JoinedBySpaces", "BBC Radio 3\n  classical and jazz\n\n", "", "BBC Radio 3 classical and jazz", false),
            ("When_LinesPastedIntoText_Then_NothingDropped", "台：one\r\ntwo", "台：", "台：one two", false),
        ]
        for testCase in cases {
            let edit = Subscription.summaryEdit(testCase.text, from: testCase.draft)
            XCTAssertEqual(edit.draft, testCase.want, testCase.name)
            XCTAssertEqual(edit.isSubmitted, testCase.submitted, testCase.name)
        }
    }

    func testSavedVolume_Read() {
        XCTAssertEqual(SavedVolume.read(from: defaults), 1, "When_NeverSaved_Then_Full")

        defaults.set(NSNumber(value: Float(0.25)), forKey: SavedVolume.storageKey)
        XCTAssertEqual(SavedVolume.read(from: defaults), 0.25, "When_Saved_Then_ThatVolume")

        defaults.set(NSNumber(value: Float(0)), forKey: SavedVolume.storageKey)
        XCTAssertEqual(SavedVolume.read(from: defaults), 0, "When_SavedSilent_Then_Silent")
    }

    /// Tests run in their own process, so this never touches the app's data.
    private func clearDefaults() {
        for key in defaults.dictionaryRepresentation().keys
        where key.hasPrefix("classical_radio_") || key.hasPrefix("seeded_") {
            defaults.removeObject(forKey: key)
        }
    }
}
