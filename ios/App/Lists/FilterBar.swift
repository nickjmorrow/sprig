import SharedUI
import SprigCore
import SwiftUI

/// The time control and the topic chips above every list.
struct FilterBar: View {
    @Binding var filter: ItemFilter
    let topics: [String]
    var showsFavorites = false
    /// The search names a length itself, so the time control is not what decides it.
    var isLengthFromSearch = false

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
            .padding(.horizontal, Space.l)
            .disabled(isLengthFromSearch)
            .opacity(isLengthFromSearch ? 0.4 : 1)
            .sensoryFeedback(.selection, trigger: filter.range)
            chips
        }
        .padding(.top, Space.xs)
        .padding(.bottom, Space.xs)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s) {
                if showsFavorites {
                    FilterChip("Favorites", systemImage: "star.fill", isOn: filter.favoritesOnly) { filter.favoritesOnly.toggle() }
                }
                FilterChip("Videos", systemImage: "play.fill", isOn: filter.kind == .video) {
                    filter.kind = filter.kind == .video ? nil : .video
                }
                FilterChip("All topics", isOn: filter.topic == nil) { filter.topic = nil }
                ForEach(topics, id: \.self) { topic in
                    FilterChip(topic, isOn: filter.topic == topic) {
                        filter.topic = filter.topic == topic ? nil : topic
                    }
                }
            }
            .padding(.horizontal, Space.l)
        }
        .scrollClipDisabled()
    }
}
