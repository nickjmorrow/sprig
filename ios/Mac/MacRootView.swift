import SharedUI
import SprigCore
import SwiftUI

/// Sidebar (Today, Library, Feed, Archive), the story list, and the reader.
struct MacRootView: View {
    @EnvironmentObject private var engine: SyncEngine
    @Environment(\.openSettings) private var openSettings
    /// The sidebar's choice: Today, where the app opens, or a place.
    @State private var section: SidebarSection? = .today
    @State private var selectedID: Item.ID?
    @State private var items: [Item] = []
    @State private var isSearchFocused = false
    @State private var isConfigured = ServerSettings.load(from: .standard).isConfigured
    @AppStorage("reader.fontStep") private var fontStep = ArticlePage.defaultFontStep

    var body: some View {
        NavigationSplitView {
            sidebar
        } content: {
            Group {
                if case let .place(location) = section {
                    MacItemList(location: location, selection: $selectedID, items: $items, isSearchFocused: $isSearchFocused)
                        .id(location)
                } else {
                    MacTodayList(selection: $selectedID, items: $items)
                }
            }
            .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 520)
        } detail: {
            detail
        }
        // The Story menu's single-key shortcuts would otherwise fire while typing a search.
        .focusedSceneValue(\.storyActions, isSearchFocused ? nil : actions)
        .onChange(of: section) { selectedID = nil }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            isConfigured = ServerSettings.load(from: .standard).isConfigured
        }
    }

    private var sidebar: some View {
        List(selection: $section) {
            Label("Today", systemImage: "sun.max").tag(SidebarSection.today)
            SidebarRow(title: "Library", systemImage: "books.vertical", location: .inbox, countsUnread: false).tag(SidebarSection.place(.inbox))
            SidebarRow(title: "Feed", systemImage: "dot.radiowaves.up.forward", location: .feed, countsUnread: true)
                .tag(SidebarSection.place(.feed))
            SidebarRow(title: "Archive", systemImage: "archivebox", location: .archive, countsUnread: false)
                .tag(SidebarSection.place(.archive))
        }
        .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 260)
        .toolbar(removing: .sidebarToggle)
        .safeAreaInset(edge: .bottom) { syncStatus }
    }

    private var syncStatus: some View {
        Group {
            if engine.isSyncing {
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Syncing…") }
            } else if let error = engine.lastError {
                Text(error).foregroundStyle(ThemeColor.danger)
            } else if let lastSync = engine.lastSync {
                Text("Synced \(lastSync.formatted(.relative(presentation: .named)))")
            }
        }
        .textRole(.footnote)
        .foregroundStyle(ThemeColor.dim)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.m)
    }

    private var detail: some View {
        ZStack {
            ThemeColor.background.view.ignoresSafeArea()
            if !isConfigured {
                EmptyState("Connect to your Sprig server", systemImage: "server.rack",
                           message: "Add its address and a token in Settings.") {
                    Button("Open Settings") { openSettings() }
                }
            } else if let selectedID {
                MacReaderView(itemID: selectedID)
                    .id(selectedID)
            } else {
                EmptyState("No Story Selected", systemImage: "doc.plaintext", message: "Pick a story from the list.")
            }
        }
    }

    // MARK: Story menu

    private var actions: StoryActions? {
        guard let item = items.first(where: { $0.id == selectedID }) else { return nil }
        let engine = engine
        let archiveItem: Action = { engine.archive(item) }
        let inboxItem: Action = { engine.update(item, PatchChanges(location: .inbox)) }
        let archive: Action? = item.location == .archive ? nil : archiveItem
        let moveToInbox: Action? = item.location == .inbox ? nil : inboxItem
        let toggleStar: Action = { engine.update(item, PatchChanges(favorite: !item.favorite)) }
        let markUnread: Action = { engine.update(item, PatchChanges(progress: 0)) }
        let openOriginal: Action = { if let url = URL(string: item.url) { NSWorkspace.shared.open(url) } }
        let copy: Action = { copyLink(to: item) }
        let next: Action = { step(1) }
        let previous: Action = { step(-1) }
        return StoryActions(
            item: item, archive: archive, moveToInbox: moveToInbox, toggleStar: toggleStar,
            markUnread: markUnread, openOriginal: openOriginal, copyLink: copy, next: next, previous: previous
        )
    }

    private func step(_ offset: Int) {
        guard let index = items.firstIndex(where: { $0.id == selectedID }) else { return }
        let target = index + offset
        if items.indices.contains(target) { selectedID = items[target].id }
    }
}

enum SidebarSection: Hashable {
    case today
    case place(Location)
}

/// A sidebar entry, with a count of the stories you haven't finished where that means something.
private struct SidebarRow: View {
    let title: String
    let systemImage: String
    let location: Location
    let countsUnread: Bool
    @EnvironmentObject private var engine: SyncEngine
    @State private var count = 0

    var body: some View {
        Label(title, systemImage: systemImage)
            .badge(count)
            .task { if countsUnread { await observe() } }
    }

    private func observe() async {
        while !Task.isCancelled {
            do {
                for try await items in engine.store.observe(ItemFilter(location: location)) {
                    count = items.filter { !$0.isFinished }.count
                }
            } catch {
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}
