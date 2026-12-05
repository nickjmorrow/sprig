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
        VStack(alignment: .leading, spacing: 10) {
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
        .padding(.bottom, 10)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s) {
                if showsFavorites {
                    chip("Favorites", systemImage: "star.fill", isOn: filter.favoritesOnly) { filter.favoritesOnly.toggle() }
                }
                chip("Videos", systemImage: "play.fill", isOn: filter.kind == .video) {
                    filter.kind = filter.kind == .video ? nil : .video
                }
                chip("All topics", isOn: filter.topic == nil) { filter.topic = nil }
                ForEach(topics, id: \.self) { topic in
                    chip(topic, isOn: filter.topic == topic) {
                        filter.topic = filter.topic == topic ? nil : topic
                    }
                }
            }
            .padding(.horizontal, Space.l)
        }
        .scrollClipDisabled()
    }

    private func chip(_ title: String, systemImage: String? = nil, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                if let systemImage { Image(systemName: systemImage).imageScale(.small) }
                Text(title)
            }
            .font(.subheadline.weight(isOn ? .semibold : .regular))
            .foregroundStyle(isOn ? ThemeColor.onAccent : ThemeColor.text)
            .padding(.horizontal, Space.m)
            .padding(.vertical, 6)
            .frame(minHeight: 32)
            .background(isOn ? ThemeColor.accent : ThemeColor.field, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
