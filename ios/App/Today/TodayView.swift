import SharedUI
import SprigCore
import SwiftUI

/// What the app opens on: today's three picks from the Library, with the whole Library a tap away.
struct TodayView: View {
    @Binding var path: [Item]
    let openInbox: () -> Void

    @EnvironmentObject private var engine: SyncEngine
    @State private var pick: DailyPick?

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    header
                    if let pick, !pick.picks.isEmpty {
                        ForEach(pick.picks) { entry in
                            PickCard(
                                pick: entry,
                                read: { path.append(entry.item) },
                                notNow: { notNow(entry.item) },
                                never: { engine.archive(entry.item) }
                            )
                            .cardSurface(.regular, edge: ThemeExtra(TopicGroup.of(entry.item.topics.first ?? "").extra))
                        }
                    } else if pick != nil {
                        EmptyState("Nothing to Pick", systemImage: "sun.max",
                                   message: "Share a link to Sprig and it can turn up here.")
                    }
                }
                .padding(Space.l)
                .padding(.bottom, Space.xxl * 2)
            }
            .navigationDestination(for: Item.self) { item in ReaderView(itemID: item.id) }
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await engine.sync() }
            .task { await observe() }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Today").textRole(.display).accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.s)
            Button(action: openInbox) {
                HStack(spacing: Space.xs) {
                    Text("Library")
                    Image(systemName: "chevron.right").textRole(.footnote)
                }
                .textRole(.headline)
                .foregroundStyle(ThemeColor.accent)
                .frame(minHeight: Target.minimum)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Library")
        }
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
    }
}
