#if os(macOS)
import SwiftUI

/// How much a station or podcast says of itself in its list.
enum MacSubscriptionLayout {
    /// Cover, name, a line about it, and the buttons under the pointer.
    case rows
    /// The narrow list beside the episodes: cover and name.
    case names
    case covers
}

/// The stations or the podcasts. A click plays a station and shows the episodes of a podcast.
struct MacSubscriptionList: View {
    let type: SourceType
    var layout = MacSubscriptionLayout.rows
    /// The podcast whose episodes show beside the list.
    var selectedID: UUID?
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
                    MacSubscriptionRow(subscription: subscription, layout: layout, isSelected: subscription.id == selectedID) {
                        onSelect(subscription)
                    }
                }

                if !tests.isEmpty {
                    Section {
                        ForEach(tests) { test in
                            MacSubscriptionRow(
                                subscription: test.station,
                                testPurpose: test.purpose,
                                layout: layout,
                                isSelected: test.station.id == selectedID
                            ) {
                                onSelect(test.station)
                            }
                        }
                    } header: {
                        if layout != .covers {
                            Text(type == .radio ? "测试电台" : "测试播客")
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
