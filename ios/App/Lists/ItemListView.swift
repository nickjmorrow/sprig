import SharedUI
import SprigCore
import SwiftUI

/// Library, Feed or Archive: the filter bar, then the matching items, shortest first unless he picks another order.
struct ItemListView: View {
    let location: Location
    let title: String
    @Binding var path: [Item]

    @EnvironmentObject private var engine: SyncEngine
    @State private var items: [Item] = []
    @State private var topics: [String] = []
    @State private var filter: ItemFilter
    @State private var searchText = ""
    /// The plain words of the search, for rows to pick out; the rest of it was read as rules.
    @State private var searchTerms: [String] = []
    @State private var showingSettings = false
    /// False until the first read from the database, so a full list never flashes its empty state.
    @State private var hasLoaded = false
    /// The time range would have emptied the list, so it shows every length; the bar says so.
    @State private var isRangeWidened = false
    /// Stories per topic in this list, for the topic panel.
    @State private var topicCounts: [String: Int] = [:]
    @FocusState private var isSearching: Bool
    @AppStorage private var savedFilter: String

    init(location: Location, title: String, path: Binding<[Item]>) {
        self.location = location
        self.title = title
        _path = path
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
        NavigationStack(path: $path) {
            list
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(ThemeColor.background)
            .navigationTitle(title)
            .toolbar(.hidden, for: .navigationBar)
            .task(id: searchText) { await applySearch() }
            .navigationDestination(for: Item.self) { item in ReaderView(itemID: item.id) }
            .sheet(isPresented: $showingSettings) { SettingsView() }
            .refreshable { await engine.sync() }
            .task(id: filter) { await observe() }
            .onChange(of: filter) { saveFilter() }
            .onChange(of: engine.lastSync) { loadTopics() }
            .onAppear {
                // Read once before the first frame, so switching tabs shows the list at once.
                loadTopics()
                if !hasLoaded {
                    items = (try? engine.store.items(filter)) ?? []
                    hasLoaded = true
                }
            }
        }
    }

    private var list: some View {
        List {
            // The title, search and filters scroll away with the list, as a large title would.
            header
                .listRowInsets(EdgeInsets(top: Space.s, leading: Space.l, bottom: Space.xl, trailing: Space.l))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            Section {
                ForEach(items) { item in
                    // A hidden link under the row keeps the tap target without List's chevron.
                    ItemRow(item: item, searchTerms: searchTerms)
                        .background { NavigationLink(value: item) { EmptyView() }.opacity(0) }
                        .overlay(alignment: .top) { if item.id != items.first?.id { RowSeparator() } }
                        .contextMenu { Button("Copy Link", systemImage: "link") { copyLink(to: item) } }
                        .swipeActions(edge: .leading) { leadingSwipe(item) }
                        .swipeActions(edge: .trailing) { trailingSwipe(item) }
                        .listRowBackground(cardSlice(for: item))
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: Space.l, bottom: 0, trailing: Space.l))
                }
                if hasLoaded && items.isEmpty {
                    emptyState
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
        }
    }

    /// The stories sit on one card with the shared card corners (the system's grouped list rounds them more): each
    /// row draws its slice of it, the first and last with the corners.
    private func cardSlice(for item: Item) -> some View {
        let top = item.id == items.first?.id ? Radius.card : 0
        let bottom = item.id == items.last?.id ? Radius.card : 0
        return UnevenRoundedRectangle(
            topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top,
            style: .continuous
        )
        .fill(ThemeColor.card)
        .padding(.horizontal, Space.l)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.m) {
                titleRow
                searchRow
            }
            ListFilters(filter: $filter, topics: chipTopics, counts: topicCounts, showsFavorites: location == .archive,
                      isRangeWidened: isRangeWidened)
        }
    }

    /// The title with how many stories it holds beside it, and Settings at the far end. The Library shows no count:
    /// it is a shelf to pick from, not a pile to clear.
    private var titleRow: some View {
        HStack(alignment: .center, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text(title).textRole(.display).accessibilityAddTraits(.isHeader)
                if hasLoaded && location != .inbox {
                    Text(items.count, format: .number)
                        .textRole(.figureMedium)
                        .foregroundStyle(ThemeColor.dim)
                        .accessibilityLabel("\(items.count) stories")
                }
            }
            Spacer(minLength: Space.s)
            Button("Settings", systemImage: "gearshape") { showingSettings = true }
                .labelStyle(.iconOnly)
                .buttonStyle(.icon)
        }
    }

    private var searchRow: some View {
        HStack(spacing: Space.s) {
            SearchField("Search \(title)", text: $searchText)
                .focused($isSearching)
                .textInputAutocapitalization(.never)
            if isSearching {
                Button("Cancel") {
                    searchText = ""
                    isSearching = false
                }
            }
        }
        .animate(value: isSearching)
    }

    /// His topics, and the tagger's fallback; the bar leaves out any with nothing in this list.
    private var chipTopics: [String] {
        topics + ["Other"]
    }

    private var emptyState: some View {
        EmptyState(emptyTitle, systemImage: emptySymbol, message: emptyMessage)
            .padding(.top, Space.xxl)
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
    }

    private var isFiltered: Bool {
        filter.isSearching || filter.range != .any || filter.topic != nil || filter.kind != nil || filter.favoritesOnly
    }

    private var emptySymbol: String {
        if isFiltered { return filter.isSearching ? "magnifyingglass" : "line.3.horizontal.decrease" }
        switch location {
        case .inbox: return "books.vertical"
        case .feed: return "dot.radiowaves.up.forward"
        case .archive: return "archivebox"
        }
    }

    private var emptyTitle: String {
        if filter.isSearching { return "No Results" }
        if isFiltered { return "Nothing Matches" }
        switch location {
        case .inbox: return "Nothing Saved Yet"
        case .feed: return "All Caught Up"
        case .archive: return "Nothing Archived"
        }
    }

    private var emptyMessage: String {
        if filter.isSearching { return "No stories in this tab match your search." }
        if isFiltered { return "Try another reading time or topic." }
        switch location {
        case .inbox: return "Share a link to Sprig to save it here."
        case .feed: return "No new posts. Add feeds in Settings."
        case .archive: return "Stories you archive land here."
        }
    }

    @ViewBuilder
    private func leadingSwipe(_ item: Item) -> some View {
        switch location {
        case .inbox:
            Button { engine.archive(item) } label: { Label("Archive", systemImage: "archivebox") }
                .tint(ThemeColor.warning)
        case .feed:
            Button { engine.update(item, PatchChanges(location: .inbox)) } label: { Label("Keep", systemImage: "books.vertical") }
                .tint(Theme.accent)
        case .archive:
            Button { engine.update(item, PatchChanges(location: .inbox)) } label: { Label("Library", systemImage: "books.vertical") }
                .tint(ThemeColor.info)
        }
    }

    @ViewBuilder
    private func trailingSwipe(_ item: Item) -> some View {
        switch location {
        case .inbox, .archive:
            Button { engine.update(item, PatchChanges(favorite: !item.favorite)) } label: {
                Label(item.favorite ? "Unstar" : "Star", systemImage: item.favorite ? "star.slash" : "star")
            }
            .tint(Theme.star)
        case .feed:
            Button { engine.archive(item) } label: { Label("Archive", systemImage: "archivebox") }
                .tint(ThemeColor.warning)
        }
    }

    private func observe() async {
        // Keep showing the last good list if the database hiccups, and start watching again.
        while !Task.isCancelled {
            do {
                for try await latest in engine.store.observe(filter) {
                    items = latest
                    isRangeWidened = (try? engine.store.isRangeWidened(filter)) ?? false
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
        searchTerms = (try? engine.store.parse(searchText))?.terms ?? []
    }

    private func loadTopics() {
        topics = (try? engine.store.topics()) ?? []
    }

    private func saveFilter() {
        savedFilter = String(decoding: (try? JSONEncoder().encode(filter)) ?? Data(), as: UTF8.self)
    }
}
