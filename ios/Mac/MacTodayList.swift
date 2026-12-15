import SharedUI
import SprigCore
import SwiftUI

/// The middle column for Today: the day's picks, each with why it was picked; selecting one opens it on the right.
struct MacTodayList: View {
    @Binding var selection: Item.ID?
    @Binding var items: [Item]

    @EnvironmentObject private var engine: SyncEngine
    @State private var pick: DailyPick?

    var body: some View {
        List(selection: $selection) {
            Section {
                ForEach(pick?.picks ?? []) { entry in
                    PickCard(pick: entry, notNow: { notNow(entry.item) }, never: { engine.archive(entry.item) })
                        .controlSize(.small)
                        .padding(.vertical, Space.s)
                        .tag(entry.item.id)
                }
            } header: {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Today").textRole(.title)
                    // A Mac list header keeps to one line.
                    Text("Three picks from your Library, for today.")
                        .textRole(.footnote)
                        .foregroundStyle(ThemeColor.dim)
                }
                .padding(.vertical, Space.s)
            } footer: {
                if let remaining = pick?.remaining, remaining > 0 {
                    Text("\(remaining) more in your Library.")
                        .textRole(.footnote)
                        .foregroundStyle(ThemeColor.dim)
                }
            }
        }
        .listStyle(.inset)
        .overlay {
            if let pick, pick.picks.isEmpty {
                EmptyState("Nothing to Pick", systemImage: "sun.max", message: "Share a link to Sprig and it can turn up here.")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { UndoArchiveBar() }
        .navigationTitle("Today")
        .task { await observe() }
    }

    private func notNow(_ item: Item) {
        let until = Calendar.current.date(byAdding: .day, value: DailyPick.snoozeDays, to: Date()) ?? Date()
        engine.update(item, PatchChanges(snoozedUntil: until))
    }

    /// Picks again whenever the Library changes: an archived or set-aside story is replaced at once.
    private func observe() async {
        refresh()
        while !Task.isCancelled {
            do {
                for try await _ in engine.store.observe(ItemFilter(location: .inbox)) {
                    refresh()
                }
            } catch {
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func refresh() {
        pick = try? engine.store.dailyPick()
        items = pick?.picks.map(\.item) ?? []
    }
}
