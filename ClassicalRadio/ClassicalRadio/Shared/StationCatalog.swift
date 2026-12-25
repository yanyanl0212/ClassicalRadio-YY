import Foundation

/// Facts about a built-in station or podcast. They ship with the app, so they are never saved.
struct StationInfo {
    let summary: String?
    let language: SpeechLanguage
    /// Whether the station sends track titles. Nil means unknown.
    var sendsTrackTitles: Bool?
}

/// A real station or podcast for checking a feature by hand.
struct TestStation: Identifiable {
    let station: Subscription
    let purpose: String

    var id: UUID { station.id }
}

enum StationCatalog {
    /// Empty unless the app is built with the TEST_STATIONS flag. A plain debug build does not show them.
    static let testStations: [TestStation] = {
        #if TEST_STATIONS
        return [
            TestStation(
                station: Subscription(
                    name: "BBC World Service",
                    urlString: "https://as-hls-ww-live.akamaized.net/pool_87948813/live/ww/bbc_world_service/bbc_world_service.isml/bbc_world_service-audio=96000.norewind.m3u8",
                    type: .radio
                ),
                purpose: "测人声字幕 · 英语 · HLS"
            ),
            TestStation(
                station: Subscription(
                    name: "Radio Swiss Classic",
                    urlString: "https://stream.srg-ssr.ch/m/rsc_de/mp3_128",
                    type: .radio
                ),
                purpose: "测曲名 · 德语 · MP3"
            ),
            TestStation(
                station: Subscription(name: "WQXR New York", urlString: "https://stream.wqxr.org/wqxr", type: .radio),
                purpose: "测曲名和人声 · 英语 · MP3"
            )
        ]
        #else
        return []
        #endif
    }()

    /// Same flag as `testStations`. The IDs are fixed so progress and downloads still match after a restart.
    static let testPodcasts: [TestStation] = {
        #if TEST_STATIONS
        return [
            TestStation(
                station: Subscription(
                    id: UUID(uuidString: "7E570000-0000-0000-0000-000000000001")!,
                    name: "Podnews Daily",
                    urlString: "https://podnews.net/rss",
                    type: .podcast
                ),
                purpose: "自带字幕 · 英语 · 每集约 3 分钟"
            ),
            TestStation(
                station: Subscription(
                    id: UUID(uuidString: "7E570000-0000-0000-0000-000000000002")!,
                    name: "6 Minute English",
                    urlString: "https://podcasts.files.bbci.co.uk/p02pc9tn.rss",
                    type: .podcast
                ),
                purpose: "没有字幕，测识别 · 英语 · 每集约 6 分钟"
            )
        ]
        #else
        return []
        #endif
    }()

    static func info(for urlString: String) -> StationInfo? {
        infoByURL[urlString.lowercased()]
    }

    private static let infoByURL: [String: StationInfo] = {
        let entries: [(url: String, info: StationInfo)] = [
            ("https://stream.srg-ssr.ch/m/rsc_de/mp3_128", StationInfo(
                summary: "瑞士公共广播的古典音乐台，24 小时播放，主持人话不多，没有广告。",
                language: .german,
                sendsTrackTitles: true
            )),
            ("https://stream.wqxr.org/wqxr", StationInfo(
                summary: "纽约的非商业古典音乐台，由纽约公共广播电台（NYPR）运营。",
                language: .english,
                sendsTrackTitles: true
            )),
            ("https://media-ice.musicradio.com/ClassicFMMP3", StationInfo(
                summary: "英国的全国性古典音乐台，1992 年开播。",
                language: .englishUK,
                sendsTrackTitles: true
            )),
            ("https://playerservices.streamtheworld.com/api/livestream-redirect/SYMPHONY924AAC.aac", StationInfo(
                summary: "新加坡的英语古典音乐台，由新传媒（Mediacorp）运营，也播放跨界音乐和电影配乐。",
                language: .english,
                sendsTrackTitles: true
            )),
            ("https://wfmt-live.streamguys1.com/wfmt256-aac", StationInfo(
                summary: "芝加哥的古典音乐台，和当地公共电视台 WTTW 同属一家公司。",
                language: .english
            )),
            ("https://icecast.radiofrance.fr/francemusique-hifi.aac", StationInfo(
                summary: "法国国家广播电台的音乐台，以古典乐和爵士乐为主，有现场录音。",
                language: .french
            )),
            ("https://as-hls-ww-live.akamaized.net/pool_23461179/live/ww/bbc_radio_three/bbc_radio_three.isml/bbc_radio_three-audio=320000.norewind.m3u8", StationInfo(
                summary: "英国广播公司（BBC）的古典音乐和歌剧台，也有爵士、世界音乐、戏剧和文化节目。",
                language: .englishUK
            )),
            ("https://rthkradio4-live.akamaized.net/hls/live/2040080/radio4/master.m3u8", StationInfo(
                summary: "香港电台的古典音乐台，用英语和粤语主持。",
                language: .english
            )),
            ("https://ls.qingting.fm/live/267.m3u8", StationInfo(
                summary: "上海的古典音乐台，频率 FM 94.7。",
                language: .chinese
            )),
            ("https://live.amperwave.net/direct/audacy-wfanamaac-imc", StationInfo(
                summary: "纽约的体育谈话台，讨论本地球队和比赛。",
                language: .english
            )),
            ("https://as-hls-ww-live.akamaized.net/pool_87948813/live/ww/bbc_world_service/bbc_world_service.isml/bbc_world_service-audio=96000.norewind.m3u8", StationInfo(
                summary: "英国广播公司（BBC）的国际台，以新闻和谈话节目为主。",
                language: .englishUK
            )),
            ("https://feeds.fireside.fm/shengdongjixi/rss", StationInfo(summary: nil, language: .chinese))
        ]
        return Dictionary(uniqueKeysWithValues: entries.map { ($0.url.lowercased(), $0.info) })
    }()
}
