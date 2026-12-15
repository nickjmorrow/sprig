import SharedUI
import SprigCore
import SwiftUI

/// The filters above every list, in two shared `FilterBar`s: every topic at once, coloured by its group and in the
/// groups' order, each with how many stories it holds here; then Videos and the reading time (and Favorites in the
/// Archive), with the list's order beside them. The caller sets the horizontal padding.
struct ListFilters: View {
    @Binding var filter: ItemFilter
    let topics: [String]
    /// Stories per topic with the rest of the filter as it is; a topic with none here is left out.
    var counts: [String: Int] = [:]
    var showsFavorites = false
    /// The search names a length itself, so the time chips are not what decides it.
    var isLengthFromSearch = false
    /// The time range would have emptied this list, so every length shows; a line under the chips says so.
    var isRangeWidened = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.s) {
                SectionLabel("Topics")
                FilterBar {
                    ForEach(TopicGroup.grouped(shownTopics).flatMap(\.topics), id: \.self) { topic in
                        FilterChip(topic, detail: counts[topic].map(String.init), isOn: filter.topic == topic) {
                            filter.topic = filter.topic == topic ? nil : topic
                        }
                        .tint(TopicGroup.of(topic).extra)
                        .accessibilityHint(filter.topic == topic ? "Shows every topic again" : "Shows only \(topic)")
                    }
                }
            }
            VStack(alignment: .leading, spacing: Space.s) {
                SectionLabel("Format & length")
                FilterBar {
                    // The list's order, shortest first unless he picks another; a search that names an order wins.
                    // The chip reads as the order itself, and lights up once it isn't the usual one.
                    MenuChip(filter.sort.label, systemImage: "arrow.up.arrow.down", selection: $filter.sort,
                             options: ParsedQuery.Sort.allCases, resting: .shortest) { $0.label }
                    if showsFavorites {
                        FilterChip("Favorites", systemImage: "star", isOn: filter.favoritesOnly, look: .outlined) {
                            filter.favoritesOnly.toggle()
                        }
                    }
                    FilterChip("Videos", systemImage: "play", isOn: filter.kind == .video, look: .outlined) {
                        filter.kind = filter.kind == .video ? nil : .video
                    }
                    ForEach(TimeRange.allCases.filter { $0 != .any }, id: \.self) { range in
                        FilterChip(range.label, isOn: filter.range == range, look: .outlined) {
                            filter.range = filter.range == range ? .any : range
                        }
                        .accessibilityLabel("\(range.label) minutes")
                        .disabled(isLengthFromSearch)
                    }
                }
                .sensoryFeedback(.selection, trigger: filter.range)
                if isRangeWidened {
                    Label("No \(filter.kind == .video ? "videos" : "stories") run \(filter.range.label.lowercased()) min, so every length is shown.",
                          systemImage: "info.circle")
                        .textRole(.footnote)
                        .foregroundStyle(ThemeColor.dim)
                }
            }
        }
        .filterBarStyle(.wrapping)
        .filterBarGutter(0)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The topics with something in this list, plus the one in use even if it has nothing now.
    private var shownTopics: [String] {
        topics.filter { counts[$0, default: 0] > 0 || $0 == filter.topic }
    }
}

/// A story's topic as a tag, in its group's colour.
struct TopicChip: View {
    let topic: String
    @Environment(\.self) private var environment

    init(_ topic: String) { self.topic = topic }

    var body: some View {
        Chip(topic, color: ThemeExtra(TopicGroup.of(topic).extra).resolve(in: environment))
    }
}

extension TopicGroup {
    /// The `.sprig` extra each group is drawn in; the topic's name always goes with it.
    var extra: String {
        switch self {
        case .techAndWork: "topicTech"
        case .ideas: "topicIdeas"
        case .life: "topicLife"
        case .makingAndPlay: "topicMaking"
        case .more: "topicOther"
        }
    }
}
