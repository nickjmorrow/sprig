import SharedUI
import SprigCore
import SwiftUI

/// The middle column: filter bar, then the location's stories, newest first.
struct MacItemList: View {
    let location: Location
    @Binding var selection: Item.ID?
    @Binding var items: [Item]
    @Binding var isSearchFocused: Bool

    @EnvironmentObject private var engine: SyncEngine
    @State private var topics: [String] = []
    @State private var filter: ItemFilter
    @State private var searchText = ""
    /// What the search means, read again on every keystroke so the chips never lag behind the text.
    @State private var parsed = ParsedQuery()
    @State private var hasLoaded = false
    /// Stories the time range keeps out of an empty list, offered by its empty state.
    @State private var hiddenByLength = 0
    /// Stories per topic in this list, for the topic panel.
    @State private var topicCounts: [String: Int] = [:]
    @FocusState private var searchFieldFocus: Bool
    @AppStorage private var savedFilter: String

    init(location: Location, selection: Binding<Item.ID?>, items: Binding<[Item]>, isSearchFocused: Binding<Bool>) {
        self.location = location
        _selection = selection
        _items = items
        _isSearchFocused = isSearchFocused
        _savedFilter = AppStorage(wrappedValue: "", "filter.\(location.rawValue)")
        // Restored here, not after appearing: the bar would otherwise draw once with the defaults and jump.
        _filter = State(initialValue: Self.savedFilter(for: location))
    }

    static func savedFilter(for location: Location) -> ItemFilter {
        guard let data = UserDefaults.standard.string(forKey: "filter.\(location.rawValue)")?.data(using: .utf8),
              var saved = try? JSONDecoder().decode(ItemFilter.self, from: data),
              saved.location == location else { return ItemFilter(location: location) }
        saved.query = ""
        return saved
    }

    var body: some View {
        List(selection: $selection) {
            ForEach(items) { item in
                ItemRow(item: item, searchTerms: parsed.terms)
                    .tag(item.id)
                    .contextMenu { menu(for: item) }
            }
        }
        .listStyle(.inset)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                searchField
                if parsed.hasRules {
                    QueryChips(chips: parsed.chips) { searchText = $0.removed(from: searchText) }
                        .padding(.top, Space.s)
                }
                FilterBar(
                    filter: $filter, topics: chipTopics, counts: topicCounts, showsFavorites: location == .archive,
                    isLengthFromSearch: parsed.setsLength
                )
            }
            .background(.bar)
        }
        .overlay {
                if hasLoaded && items.isEmpty {
                    if hiddenByLength > 0 {
                        LengthHint(hidden: hiddenByLength, kind: filter.kind, range: $filter.range)
                    } else {
                        emptyState
                    }
                }
            }
        .safeAreaInset(edge: .bottom, spacing: 0) { UndoArchiveBar() }
        .navigationTitle(title)
        .onChange(of: searchFieldFocus) { isSearchFocused = searchFieldFocus }
        .onChange(of: searchText) { parsed = (try? engine.store.parse(searchText)) ?? ParsedQuery() }
        .task(id: searchText) { await applySearch() }
        .task(id: filter) { await observe() }
        .onChange(of: filter) { saveFilter() }
        .onChange(of: items.map(\.id)) { old, new in advanceSelection(old: old, new: new) }
        .onChange(of: engine.lastSync) { loadTopics() }
        .onAppear {
            // Read before the first frame: the list would otherwise show the last section's stories, then swap.
            loadTopics()
            items = (try? engine.store.items(filter)) ?? []
            hasLoaded = true
        }
    }

    /// Sits right above the list it narrows. ⌘F jumps here; Escape clears it and goes back to the list.
    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(ThemeColor.dim)
            TextField("Search \(title)", text: $searchText)
                .textFieldStyle(.plain)
                .focused($searchFieldFocus)
                .onExitCommand {
                    searchText = ""
                    searchFieldFocus = false
                }
            if !searchText.isEmpty {
                Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(ThemeColor.dim)
            }
        }
        .textRole(.body)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(ThemeColor.field, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
        .padding(.horizontal, Space.l)
        .padding(.top, 10)
        .background {
            Button("Find") { searchFieldFocus = true }
                .keyboardShortcut("f")
                .hidden()
        }
    }

    private var title: String {
        switch location {
        case .inbox: "Inbox"
        case .feed: "Feed"
        case .archive: "Archive"
        }
    }

    /// His topics, and the tagger's fallback; the bar leaves out any with nothing in this list.
    private var chipTopics: [String] {
        topics + ["Other"]
    }

    private var emptyState: some View {
        EmptyState(
            filter.isSearching ? "No Results" : title,
            systemImage: filter.isSearching ? "magnifyingglass" : emptySymbol,
            message: emptyMessage
        )
        .allowsHitTesting(false)
    }

    private var emptySymbol: String {
        switch location {
        case .inbox: "tray"
        case .feed: "dot.radiowaves.up.forward"
        case .archive: "archivebox"
        }
    }

    private var emptyMessage: String {
        if filter.isSearching { return parsed.scope == nil ? "No stories in this tab match your search." : "No stories match your search." }
        if filter.range != .any || filter.topic != nil || filter.kind != nil || filter.favoritesOnly { return "Nothing matches this filter." }
        switch location {
        case .inbox: return "Share a link to Sprig to save it here."
        case .feed: return "No new posts. Add feeds in Settings."
        case .archive: return "Stories you archive land here."
        }
    }

    @ViewBuilder
    private func menu(for item: Item) -> some View {
        switch item.location { // not the tab's: a search can show stories from another tab
        case .inbox:
            Button("Archive", systemImage: "archivebox") { engine.archive(item) }
        case .feed:
            Button("Keep in Inbox", systemImage: "tray.and.arrow.down") { engine.update(item, PatchChanges(location: .inbox)) }
            Button("Archive", systemImage: "archivebox") { engine.archive(item) }
        case .archive:
            Button("Move to Inbox", systemImage: "tray") { engine.update(item, PatchChanges(location: .inbox)) }
        }
        Button(item.favorite ? "Unstar" : "Star", systemImage: item.favorite ? "star.slash" : "star") {
            engine.update(item, PatchChanges(favorite: !item.favorite))
        }
        Button("Mark as Unread", systemImage: "circlebadge") { engine.update(item, PatchChanges(progress: 0)) }
        Button("Open Original", systemImage: "safari") {
            if let url = URL(string: item.url) { NSWorkspace.shared.open(url) }
        }
        Button("Copy Link", systemImage: "link") { copyLink(to: item) }
    }

    /// When the selected story is archived or moved, select the one after it. A story that only
    /// dropped out because the filter changed just clears the selection.
    private func advanceSelection(old: [String], new: [String]) {
        guard let selected = selection, !new.contains(selected) else { return }
        let moved = (try? engine.store.item(id: selected)).flatMap { $0 }.map { $0.location != location || $0.deleted } ?? true
        selection = moved ? nextSelection(after: selected, old: old, new: new) : nil
    }

    private func observe() async {
        // Keep showing the last good list if the database hiccups, and start watching again.
        while !Task.isCancelled {
            do {
                for try await latest in engine.store.observe(filter) {
                    items = latest
                    hiddenByLength = latest.isEmpty ? (try? engine.store.countHiddenByTimeRange(filter)) ?? 0 : 0
                    topicCounts = (try? engine.store.topicCounts(filter)) ?? [:]
                }
            } catch {
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// Waits for a pause in typing, so a fast typist doesn't search the whole tab on every key.
    private func applySearch() async {
        if !searchText.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
        guard !Task.isCancelled else { return }
        filter.query = searchText
    }

    private func loadTopics() {
        topics = (try? engine.store.topics()) ?? []
    }

    private func saveFilter() {
        savedFilter = String(decoding: (try? JSONEncoder().encode(filter)) ?? Data(), as: UTF8.self)
    }
}
