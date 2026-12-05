import SharedUI
import SprigCore
import SwiftUI

/// The time control, then the chips above every list: Videos (and Favorites in the Archive), the topic in use, and
/// a Topics button that opens every topic at once, in coloured groups with how many stories each holds here.
struct FilterBar: View {
    @Binding var filter: ItemFilter
    let topics: [String]
    /// Stories per topic with the rest of the filter as it is; a topic with none here is left out of the panel.
    var counts: [String: Int] = [:]
    var showsFavorites = false
    /// The search names a length itself, so the time control is not what decides it.
    var isLengthFromSearch = false
    /// The time range would have emptied this list, so every length shows; a line under the control says so.
    var isRangeWidened = false
    /// Open or shut stays as he left it, on every list.
    @AppStorage("filter.topicsOpen") private var isOpen = false

    var body: some View {
        // The chips carry their own 6 pt of tap area above and below.
        VStack(alignment: .leading, spacing: Space.xs) {
            Picker("Reading time", selection: $filter.range) {
                ForEach(TimeRange.allCases, id: \.self) { range in
                    Text(range.label).tag(range)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(isLengthFromSearch)
            .opacity(isLengthFromSearch ? 0.4 : 1)
            .sensoryFeedback(.selection, trigger: filter.range)
            if isRangeWidened {
                Label("No \(filter.kind == .video ? "videos" : "stories") run \(filter.range.label.lowercased()) min, so every length is shown.",
                      systemImage: "info.circle")
                    .textRole(.footnote)
                    .foregroundStyle(ThemeColor.dim)
            }
            FlowLayout(spacing: Space.s) {
                if showsFavorites {
                    FilterChip("Favorites", systemImage: "star.fill", isOn: filter.favoritesOnly) { filter.favoritesOnly.toggle() }
                }
                FilterChip("Videos", systemImage: "play.fill", isOn: filter.kind == .video) {
                    filter.kind = filter.kind == .video ? nil : .video
                }
                if let topic = filter.topic {
                    FilterChip(topic, systemImage: TopicGroup.of(topic).systemImage, trailingSystemImage: "xmark",
                               detail: counts[topic].map(String.init), isOn: true) { filter.topic = nil }
                        .accessibilityHint("Shows every topic again")
                }
                FilterChip("Topics", trailingSystemImage: isOpen ? "chevron.up" : "chevron.down",
                           detail: String(shownTopics.count), isOn: false, look: .soft) { isOpen.toggle() }
                    .accessibilityHint(isOpen ? "Hides the topics" : "Shows every topic, in groups")
            }
            if isOpen {
                TopicPanel(groups: TopicGroup.grouped(shownTopics), counts: counts, selected: $filter.topic) {
                    isOpen = false // the chosen topic stays in the row above
                }
                    .padding(.top, Space.xs)
                    .enters(from: .top)
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.xs)
        .animate(Motion.standard, value: isOpen)
    }

    /// The topics with something in this list, plus the one in use even if it has nothing now.
    private var shownTopics: [String] {
        topics.filter { counts[$0, default: 0] > 0 || $0 == filter.topic }
    }
}

/// Every topic, one coloured group to a line, wrapping instead of scrolling sideways.
private struct TopicPanel: View {
    let groups: [(group: TopicGroup, topics: [String])]
    let counts: [String: Int]
    @Binding var selected: String?
    let onPick: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            ForEach(groups, id: \.group) { entry in
                VStack(alignment: .leading, spacing: Space.xs) {
                    Label(entry.group.title, systemImage: entry.group.systemImage)
                        .textRole(.label)
                        .foregroundStyle(entry.group.color)
                        .accessibilityAddTraits(.isHeader)
                    FlowLayout(spacing: Space.s) {
                        ForEach(entry.topics, id: \.self) { topic in
                            FilterChip(topic, detail: String(counts[topic, default: 0]), isOn: selected == topic) {
                                selected = selected == topic ? nil : topic
                                if selected != nil { onPick() }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension TopicGroup {
    /// Each group's colour, from the theme's roles; the group's name and symbol always go with it.
    var color: AnyShapeStyle {
        switch self {
        case .techAndWork: AnyShapeStyle(ThemeColor.info)
        case .ideas: AnyShapeStyle(ThemeExtra("indigo"))
        case .life: AnyShapeStyle(ThemeColor.done)
        case .makingAndPlay: AnyShapeStyle(ThemeColor.record)
        case .more: AnyShapeStyle(ThemeColor.dim)
        }
    }
}
