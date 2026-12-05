import SharedUI
import SprigCore
import SwiftUI

/// What the app opens on: today's three picks from the Inbox, instead of the whole pile.
struct TodayView: View {
    @Binding var path: [Item]
    let openInbox: () -> Void

    @EnvironmentObject private var engine: SyncEngine
    @State private var pick: DailyPick?

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Today").textRole(.display)
                        Text("Three from your Inbox: one quick, one longer, one for when you have time.")
                            .textRole(.secondary)
                            .foregroundStyle(ThemeColor.dim)
                    }
                    if let pick, !pick.picks.isEmpty {
                        ForEach(pick.picks) { entry in
                            PickCard(
                                pick: entry,
                                read: { path.append(entry.item) },
                                notNow: { notNow(entry.item) },
                                never: { engine.archive(entry.item) }
                            )
                            .padding(Space.l)
                            .cardSurface()
                        }
                        if pick.remaining > 0 {
                            Button("\(pick.remaining) more in your Inbox", systemImage: "tray", action: openInbox)
                                .buttonStyle(.secondary)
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

    private func notNow(_ item: Item) {
        let until = Calendar.current.date(byAdding: .day, value: DailyPick.snoozeDays, to: Date()) ?? Date()
        engine.update(item, PatchChanges(snoozedUntil: until))
    }

    /// Picks again whenever the Inbox changes: an archived or set-aside story is replaced at once.
    private func observe() async {
        pick = try? engine.store.dailyPick()
        while !Task.isCancelled {
            do {
                for try await _ in engine.store.observe(ItemFilter(location: .inbox)) {
                    pick = try? engine.store.dailyPick()
                }
            } catch {
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}
