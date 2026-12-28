import Foundation
import Combine

@MainActor
final class SubscriptionStore: ObservableObject {
    @Published private(set) var subscriptions: [Subscription] = []

    private let storageKey = "classical_radio_subscriptions_v1"
    private let playersBoxSeedKey = "seeded_the_players_box_v1"
    private let playersBoxURL = "https://feeds.megaphone.fm/RHAPSODYVOICES4785850398"
    private let wfanSeedKey = "seeded_wfan_ny_v1"
    private let wfanURL = "https://live.amperwave.net/direct/audacy-wfanamaac-imc"
    private let classicFMSeedKey = "seeded_classic_fm_v1"
    private let classicFMURL = "https://media-ice.musicradio.com/ClassicFMMP3"
    private let nothingMajorSeedKey = "seeded_nothing_major_v1"
    private let nothingMajorURL = "https://www.omnycontent.com/d/playlist/e73c998e-6e60-432f-8610-ae210140c5b1/dbcf7075-b1a5-4f4d-ade0-b4da0135fb2e/3b43a2f1-982b-4fe0-ae8e-b4da0135fb3a/podcast.rss"
    private let classic947SeedKey = "seeded_classic_947_v1"
    private let classic947URL = "https://ls.qingting.fm/live/267.m3u8"
    private let shengdongjixiSeedKey = "seeded_shengdongjixi_v1"
    private let shengdongjixiURL = "https://feeds.fireside.fm/shengdongjixi/rss"
    private let bbcRadio3SeedKey = "seeded_bbc_radio_3_v1"
    private let bbcRadio3URL = "https://as-hls-ww-live.akamaized.net/pool_23461179/live/ww/bbc_radio_three/bbc_radio_three.isml/bbc_radio_three-audio=320000.norewind.m3u8"
    private let franceMusiqueSeedKey = "seeded_france_musique_v1"
    private let franceMusiqueURL = "https://icecast.radiofrance.fr/francemusique-hifi.aac"
    private let wfmtSeedKey = "seeded_wfmt_chicago_v1"
    private let wfmtURL = "https://wfmt-live.streamguys1.com/wfmt256-aac"
    private let symphony924SeedKey = "seeded_symphony_924_v1"
    private let symphony924URL = "https://playerservices.streamtheworld.com/api/livestream-redirect/SYMPHONY924AAC.aac"
    private let rthkRadio4SeedKey = "seeded_rthk_radio_4_v1"
    private let rthkRadio4URL = "https://rthkradio4-live.akamaized.net/hls/live/2040080/radio4/master.m3u8"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    var radioSubscriptions: [Subscription] {
        starredFirst(.radio)
    }

    var podcastSubscriptions: [Subscription] {
        starredFirst(.podcast)
    }

    func add(name: String, urlString: String, type: SourceType, language: SpeechLanguage? = nil) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedURL = RSSFeedService.normalizeURLString(urlString)
        guard !trimmedName.isEmpty, !normalizedURL.isEmpty else { return }

        var newItem = Subscription(
            name: trimmedName,
            urlString: normalizedURL,
            type: type
        )
        newItem.speechLanguage = language?.rawValue
        subscriptions.insert(newItem, at: 0)
        save()
    }

    func delete(_ subscription: Subscription) {
        subscriptions.removeAll { $0.id == subscription.id }
        save()
    }

    func delete(from list: [Subscription], at offsets: IndexSet) {
        let idsToDelete = offsets.map { list[$0].id }
        subscriptions.removeAll { idsToDelete.contains($0.id) }
        save()
    }

    func subscription(id: UUID) -> Subscription? {
        subscriptions.first { $0.id == id }
            ?? StationCatalog.testStations.first { $0.id == id }?.station
    }

    /// The user's choice, then the preset for built-in stations, then English.
    func speechLanguage(for id: UUID) -> SpeechLanguage {
        guard let subscription = subscription(id: id) else { return .english }
        return subscription.speechLanguage.flatMap(SpeechLanguage.init(rawValue:))
            ?? StationCatalog.info(for: subscription.urlString)?.language
            ?? .english
    }

    /// The name of the language spoken, when captions cannot recognise it and the user has picked no other.
    func unsupportedLanguage(for id: UUID) -> String? {
        guard let subscription = subscription(id: id), subscription.speechLanguage == nil else { return nil }
        return StationCatalog.info(for: subscription.urlString)?.unsupportedLanguage
    }

    /// Nil forgets the user's choice.
    func setSpeechLanguage(_ language: SpeechLanguage?, for id: UUID) {
        guard let index = subscriptions.firstIndex(where: { $0.id == id }) else { return }
        subscriptions[index].speechLanguage = language?.rawValue
        save()
    }

    /// Empty text brings back the introduction the app ships with.
    func setSummary(_ text: String, for id: UUID) {
        guard let index = subscriptions.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        subscriptions[index].summary = trimmed.isEmpty ? nil : trimmed
        save()
    }

    /// Uses the language a podcast feed names, unless the user has chosen one.
    func setFeedLanguage(_ language: SpeechLanguage, for id: UUID) {
        guard let index = subscriptions.firstIndex(where: { $0.id == id }),
              subscriptions[index].speechLanguage == nil else { return }
        subscriptions[index].speechLanguage = language.rawValue
        save()
    }

    /// Adds the stations and podcasts of a backup that are not here yet, matched by address.
    /// One that is here takes the introduction written in the backup, unless it has its own.
    /// `ids` tells which ID here each backup entry has, because built-in stations get a new ID on every install.
    func restore(_ backup: [Subscription]) -> (added: [Subscription], ids: [UUID: UUID]) {
        var added: [Subscription] = []
        var ids: [UUID: UUID] = [:]
        for item in backup {
            if let index = subscriptions.firstIndex(where: { $0.type == item.type && $0.urlString == item.urlString }) {
                ids[item.id] = subscriptions[index].id
                if subscriptions[index].summary == nil {
                    subscriptions[index].summary = item.summary
                }
            } else {
                subscriptions.append(item)
                added.append(item)
                ids[item.id] = item.id
            }
        }
        save()
        return (added, ids)
    }

    func toggleStar(_ subscription: Subscription) {
        guard let index = subscriptions.firstIndex(where: { $0.id == subscription.id }) else { return }
        subscriptions[index].starredAt = subscriptions[index].starredAt == nil ? Date() : nil
        save()
    }

    /// The last starred comes first, so starring again is a way to reorder. The rest keep their order.
    private func starredFirst(_ type: SourceType) -> [Subscription] {
        let items = subscriptions.filter { $0.type == type }
        let starred = items
            .filter { $0.starredAt != nil }
            .sorted { ($0.starredAt ?? .distantPast) > ($1.starredAt ?? .distantPast) }
        return starred + items.filter { $0.starredAt == nil }
    }

    private func load() {
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([Subscription].self, from: data) {
            subscriptions = decoded
        } else {
            subscriptions = [
                Subscription(
                    name: "Radio Swiss Classic",
                    urlString: "https://stream.srg-ssr.ch/m/rsc_de/mp3_128",
                    type: .radio
                ),
                Subscription(
                    name: "WQXR New York",
                    urlString: "https://stream.wqxr.org/wqxr",
                    type: .radio
                )
            ]
        }

        // 仅自动预置一次 The Player's Box，之后若用户手动删除则不再重新添加
        var didModify = false
        if !defaults.bool(forKey: playersBoxSeedKey) {
            if !subscriptions.contains(where: { $0.urlString == playersBoxURL }) {
                subscriptions.insert(
                    Subscription(
                        name: "The Player's Box",
                        urlString: playersBoxURL,
                        type: .podcast
                    ),
                    at: 0
                )
            }
            defaults.set(true, forKey: playersBoxSeedKey)
            didModify = true
        }

        // 仅自动预置一次 WFAN Sports Radio (66 AM / 101.9 FM, New York)
        if !defaults.bool(forKey: wfanSeedKey) {
            if !subscriptions.contains(where: { $0.urlString == wfanURL }) {
                subscriptions.insert(
                    Subscription(
                        name: "WFAN Sports Radio (66 AM / 101.9 FM, New York)",
                        urlString: wfanURL,
                        type: .radio
                    ),
                    at: 0
                )
            }
            defaults.set(true, forKey: wfanSeedKey)
            didModify = true
        }

        // 仅自动预置一次 Classic FM
        if !defaults.bool(forKey: classicFMSeedKey) {
            if !subscriptions.contains(where: { $0.urlString.caseInsensitiveCompare(classicFMURL) == .orderedSame }) {
                subscriptions.insert(
                    Subscription(
                        name: "Classic FM",
                        urlString: classicFMURL,
                        type: .radio
                    ),
                    at: 0
                )
            }
            defaults.set(true, forKey: classicFMSeedKey)
            didModify = true
        }

        // 仅自动预置一次 Nothing Major 网球播客
        if !defaults.bool(forKey: nothingMajorSeedKey) {
            if !subscriptions.contains(where: { $0.urlString.caseInsensitiveCompare(nothingMajorURL) == .orderedSame }) {
                subscriptions.insert(
                    Subscription(
                        name: "Nothing Major",
                        urlString: nothingMajorURL,
                        type: .podcast
                    ),
                    at: 0
                )
            }
            defaults.set(true, forKey: nothingMajorSeedKey)
            didModify = true
        }

        // 仅自动预置一次 经典947 电台
        if !defaults.bool(forKey: classic947SeedKey) {
            if !subscriptions.contains(where: { $0.urlString.caseInsensitiveCompare(classic947URL) == .orderedSame }) {
                subscriptions.insert(
                    Subscription(
                        name: "经典947 (FM 94.7)",
                        urlString: classic947URL,
                        type: .radio
                    ),
                    at: 0
                )
            }
            defaults.set(true, forKey: classic947SeedKey)
            didModify = true
        }

        // 仅自动预置一次 声东击西 播客
        if !defaults.bool(forKey: shengdongjixiSeedKey) {
            if !subscriptions.contains(where: { $0.urlString.caseInsensitiveCompare(shengdongjixiURL) == .orderedSame }) {
                subscriptions.insert(
                    Subscription(
                        name: "声东击西",
                        urlString: shengdongjixiURL,
                        type: .podcast
                    ),
                    at: 0
                )
            }
            defaults.set(true, forKey: shengdongjixiSeedKey)
            didModify = true
        }

        // 仅自动预置一次 5 个国际/华语古典音乐电台（按倒序插入，确保列表按请求顺序展示在顶部）
        let newRadioSeeds: [(key: String, name: String, url: String)] = [
            (rthkRadio4SeedKey, "香港电台第四台 (RTHK Radio 4)", rthkRadio4URL),
            (symphony924SeedKey, "Symphony 924", symphony924URL),
            (wfmtSeedKey, "WFMT (98.7 FM, Chicago)", wfmtURL),
            (franceMusiqueSeedKey, "France Musique", franceMusiqueURL),
            (bbcRadio3SeedKey, "BBC Radio 3", bbcRadio3URL)
        ]
        for seed in newRadioSeeds {
            if !defaults.bool(forKey: seed.key) {
                if !subscriptions.contains(where: { $0.urlString.caseInsensitiveCompare(seed.url) == .orderedSame }) {
                    subscriptions.insert(
                        Subscription(
                            name: seed.name,
                            urlString: seed.url,
                            type: .radio
                        ),
                        at: 0
                    )
                }
                defaults.set(true, forKey: seed.key)
                didModify = true
            }
        }

        for builtIn in StationCatalog.laterBuiltIns where !defaults.bool(forKey: builtIn.seedKey) {
            if !subscriptions.contains(where: { $0.urlString.caseInsensitiveCompare(builtIn.urlString) == .orderedSame }) {
                subscriptions.append(Subscription(name: builtIn.name, urlString: builtIn.urlString, type: builtIn.type))
            }
            defaults.set(true, forKey: builtIn.seedKey)
            didModify = true
        }

        if didModify {
            save()
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(subscriptions) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
