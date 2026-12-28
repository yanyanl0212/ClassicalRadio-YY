import Foundation

/// Facts about a built-in station or podcast. They ship with the app, so they are never saved.
struct StationInfo {
    let summary: String?
    /// Nil when captions cannot be recognised in the language spoken.
    let language: SpeechLanguage?
    /// The name of that language, as in "丹麦语".
    var unsupportedLanguage: String?
    /// Whether the station sends track titles. Nil means unknown.
    var sendsTrackTitles: Bool?
}

/// A station or podcast the app adds by itself, once.
struct BuiltIn {
    /// Remembers that it was added, so deleting it is final.
    let seedKey: String
    let name: String
    let type: SourceType
    let urlString: String
    let info: StationInfo

    init(
        _ key: String, _ name: String, _ type: SourceType, _ urlString: String,
        summary: String, language: SpeechLanguage? = nil, unsupportedLanguage: String? = nil
    ) {
        seedKey = "seeded_\(key)_v1"
        self.name = name
        self.type = type
        self.urlString = urlString
        info = StationInfo(summary: summary, language: language, unsupportedLanguage: unsupportedLanguage)
    }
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

    /// Added after the first built-ins and listed below them, in this order.
    static let laterBuiltIns: [BuiltIn] = [
        BuiltIn(
            "radio_classique", "Radio Classique", .radio, "https://radioclassique.ice.infomaniak.ch/radioclassique-high.mp3",
            summary: "法国的商业古典音乐台，选曲通俗。", language: .french
        ),
        BuiltIn(
            "br_klassik", "BR-KLASSIK", .radio, "https://dispatcher.rndfnk.com/br/brklassik/live/mp3/high",
            summary: "巴伐利亚广播的古典音乐台，常播自家乐团的音乐会。", language: .german
        ),
        BuiltIn(
            "oe1", "Ö1", .radio, "https://orf-live.ors-shoutcast.at/oe1-q2a",
            summary: "奥地利公共广播的文化台，古典音乐占很大比重。", language: .german
        ),
        BuiltIn(
            "srf_2_kultur", "Radio SRF 2 Kultur", .radio, "https://stream.srg-ssr.ch/srgssr/srf2/mp3/128",
            summary: "瑞士德语区的文化台，古典音乐加文化谈话。", language: .german
        ),
        BuiltIn(
            "npo_klassiek", "NPO Klassiek", .radio, "https://icecast.omroep.nl/radio4-bb-mp3",
            summary: "荷兰公共广播的古典音乐台。", unsupportedLanguage: "荷兰语"
        ),
        BuiltIn(
            "klara", "Klara", .radio, "https://icecast.vrtcdn.be/klara-high.mp3",
            summary: "比利时荷语区公共广播的古典音乐台。", unsupportedLanguage: "荷兰语"
        ),
        BuiltIn(
            "dr_p2", "DR P2", .radio, "https://live-icy.dr.dk/A/A04H.mp3",
            summary: "丹麦公共广播的古典音乐台。", unsupportedLanguage: "丹麦语"
        ),
        BuiltIn(
            "nrk_klassisk", "NRK Klassisk", .radio, "https://lyd.nrk.no/nrk_radio_klassisk_mp3_h",
            summary: "挪威公共广播的古典音乐频道，全天播放。", unsupportedLanguage: "挪威语"
        ),
        BuiltIn(
            "rai_radio_3_classica", "Rai Radio 3 Classica", .radio, "https://icestreaming.rai.it/5.mp3",
            summary: "意大利公共广播的古典音乐频道。", unsupportedLanguage: "意大利语"
        ),
        BuiltIn(
            "radio_clasica", "Radio Clásica", .radio, "https://dispatcher.rndfnk.com/crtve/rnerc/main/mp3/high",
            summary: "西班牙国家广播的古典音乐台。", unsupportedLanguage: "西班牙语"
        ),
        BuiltIn(
            "kusc", "Classical California (KUSC)", .radio, "https://playerservices.streamtheworld.com/api/livestream-redirect/KUSCMP256.mp3",
            summary: "洛杉矶和旧金山两家公共古典音乐台合办。", language: .english
        ),
        BuiltIn(
            "yourclassical", "YourClassical", .radio, "https://cms.stream.publicradio.org/cms.mp3",
            summary: "明尼苏达公共广播的古典音乐台，另有多个分类频道。", language: .english
        ),
        BuiltIn(
            "ici_musique_classique", "ICI Musique Classique", .radio, "https://rcavliveaudio.akamaized.net/hls/live/2007000/MUSE/master.m3u8",
            summary: "加拿大广播公司法语台的古典音乐网络频道。", language: .french
        ),
        BuiltIn(
            "abc_classic", "ABC Classic", .radio, "https://mediaserviceslive.akamaized.net/hls/live/2038316/classicfmnsw/index.m3u8",
            summary: "澳大利亚公共广播的古典音乐台。", language: .englishUK
        ),
        BuiltIn(
            "rnz_concert", "RNZ Concert", .radio, "https://stream-ice.radionz.co.nz/Concert_aac128",
            summary: "新西兰公共广播的古典音乐台。", language: .englishUK
        ),
        BuiltIn(
            "ottava", "OTTAVA", .radio, "https://ottava2.out.airtime.pro/ottava2_a",
            summary: "日本的古典音乐网络电台。", unsupportedLanguage: "日语"
        ),
        BuiltIn(
            "sticky_notes", "Sticky Notes", .podcast, "https://rss.libsyn.com/shows/94145/destinations/477278.xml",
            summary: "一位指挥家每集讲透一部作品，适合边听边学。", language: .english
        ),
        BuiltIn(
            "composer_of_the_week", "Composer of the Week", .podcast, "https://podcasts.files.bbci.co.uk/p02nrvd3.rss",
            summary: "BBC Radio 3 的老节目，每周讲一位作曲家的生平和作品。", language: .englishUK
        ),
        BuiltIn(
            "aria_code", "Aria Code", .podcast, "https://feeds.simplecast.com/hiClsTmV",
            summary: "每集讲一首歌剧咏叹调，由 WQXR 和大都会歌剧院合作。", language: .english
        ),
        BuiltIn(
            "open_ears_project", "The Open Ears Project", .podcast, "https://feeds.simplecast.com/3nFw1Et0",
            summary: "每集一位嘉宾讲一首对自己很重要的古典乐曲，篇幅很短。", language: .english
        ),
        BuiltIn(
            "classical_classroom", "Classical Classroom", .podcast, "https://rss.libsyn.com/shows/115848/destinations/659681.xml",
            summary: "请音乐人给外行讲古典音乐，休斯敦公共媒体出品。", language: .english
        ),
        BuiltIn(
            "classical_breakdown", "Classical Breakdown", .podcast, "https://weta-rss.streamguys1.com/classicalbreakdown/classical-breakdown-itunes.xml",
            summary: "华盛顿的古典音乐台 WETA 出品，每集拆解一部作品或一个话题。", language: .english
        ),
        BuiltIn(
            "composers_datebook", "Composers Datebook", .podcast, "https://feeds.publicradio.org/public_feeds/composers-datebook",
            summary: "每天两分钟，讲音乐史上的今天。", language: .english
        ),
        BuiltIn(
            "musicopolis", "Musicopolis", .podcast, "https://radiofrance-podcast.net/podcast09/podcast_ad9fa60c-dab6-4a2b-b39a-3d9a0b65cec7.xml",
            summary: "France Musique 的节目，讲一部作品诞生时的城市和年代。", language: .french
        ),
        BuiltIn(
            "le_bach_du_dimanche", "Le Bach du dimanche", .podcast, "https://radiofrance-podcast.net/podcast09/podcast_b740edf1-9161-4039-9db2-e10c0ec76328.xml",
            summary: "France Musique 每周日专门讲巴赫。", language: .french
        ),
        BuiltIn(
            "diskothek", "Diskothek", .podcast, "https://www.srf.ch/feed/podcast/sd/fbadcdef-a98b-44b1-abcc-32b75904cbac.xml",
            summary: "两位嘉宾盲听同一部作品的几版录音，一轮轮选出最好的。", language: .german
        ),
        BuiltIn(
            "klassieke_mysteries", "Klassieke Mysteries", .podcast, "https://podcast.npo.nl/feed/klassieke-mysteries.xml",
            summary: "NPO Klassiek 出品，讲作曲家生平里的谜团。", unsupportedLanguage: "荷兰语"
        )
    ]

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
        let later = laterBuiltIns.map { (url: $0.urlString, info: $0.info) }
        return Dictionary(uniqueKeysWithValues: (entries + later).map { ($0.url.lowercased(), $0.info) })
    }()
}
