#if os(macOS)
import SwiftUI

/// The stations or the podcasts. A click plays a station and opens a podcast, so the window says what a click does.
struct MacSubscriptionList: View {
    let type: SourceType
    let onSelect: (Subscription) -> Void

    @EnvironmentObject private var store: SubscriptionStore

    private var items: [Subscription] {
        type == .radio ? store.radioSubscriptions : store.podcastSubscriptions
    }

    /// Empty unless the app is built with the TEST_STATIONS flag.
    private var tests: [TestStation] {
        type == .radio ? StationCatalog.testStations : StationCatalog.testPodcasts
    }

    var body: some View {
        if items.isEmpty && tests.isEmpty {
            ContentUnavailableView {
                Label(type == .radio ? "还没有电台订阅" : "还没有播客订阅", systemImage: type.systemImage)
            } description: {
                Text(type == .radio ? "点击右上角 + 添加 24 小时古典音乐直播电台。" : "点击右上角 + 添加古典音乐播客 RSS 链接。")
            }
        } else {
            List {
                ForEach(items) { subscription in
                    MacSubscriptionRow(subscription: subscription) {
                        onSelect(subscription)
                    }
                }

                if !tests.isEmpty {
                    Section(type == .radio ? "测试电台" : "测试播客") {
                        ForEach(tests) { test in
                            MacSubscriptionRow(subscription: test.station, testPurpose: test.purpose) {
                                onSelect(test.station)
                            }
                        }
                    }
                }
            }
            .task(id: items.map(\.id)) {
                if type == .podcast {
                    await PodcastCoverStore.shared.fetchMissing(for: items)
                }
            }
        }
    }
}
#endif
