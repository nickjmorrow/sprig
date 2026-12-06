import SharedUI
import SprigCore
import SwiftUI

/// Pick 1–3 topics for an item. Your picks also teach the tagger.
struct TopicsSheet: View {
    let item: Item
    @EnvironmentObject private var engine: SyncEngine
    @Environment(\.dismiss) private var dismiss
    @State private var selected: [String] = []

    private static let maxTopics = 3

    var body: some View {
        NavigationStack {
            ScrollView {
                FilterBar {
                    ForEach(((try? engine.store.topics()) ?? []) + ["Other"], id: \.self) { topic in
                        FilterChip(topic, isOn: selected.contains(topic)) { toggle(topic) }
                    }
                }
                .filterBarStyle(.wrapping)
                .filterBarGutter(0)
                .padding(20)
                Text("Pick up to \(Self.maxTopics).")
                    .textRole(.footnote).foregroundStyle(ThemeColor.dim)
            }
            .background(ThemeColor.background)
            .navigationTitle("Topics")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .sheetActions(doneTitle: "Save", doneDisabled: selected.isEmpty || selected == item.topics) {
                dismiss()
            } onDone: {
                engine.update(item, PatchChanges(topics: selected))
                dismiss()
            }
        }
        #if os(iOS)
        .presentationDetents([.medium])
        #else
        .frame(minWidth: 420, minHeight: 320)
        #endif
        .onAppear { selected = item.topics }
    }

    private func toggle(_ topic: String) {
        if let index = selected.firstIndex(of: topic) {
            selected.remove(at: index)
        } else if selected.count < Self.maxTopics {
            selected.append(topic)
        }
    }
}
