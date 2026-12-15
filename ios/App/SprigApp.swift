import os
import SharedUI
import SprigCore
import SwiftUI
import WidgetKit

@main
struct SprigApp: App {
    @StateObject private var engine: SyncEngine
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Where no .sharedTheme reaches (a sheet's ground, a widget's background), Sprig's colors still apply.
        SharedTheme.appDefault = .sprig
        #if DEBUG
        Self.applyLaunchSettings()
        #endif
        guard let store = Self.logFailure({ try LocalStore.shared() }) ?? (try? LocalStore.inMemory()) else {
            fatalError("Sprig could not open a database, on disk or in memory.")
        }
        _engine = StateObject(wrappedValue: SyncEngine(store: store, settings: { ServerSettings.load() }))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(engine)
                .sharedTheme(.sprig)
                .task(id: scenePhase) {
                    // Pull every minute while the app is open.
                    while scenePhase == .active && !Task.isCancelled {
                        await engine.sync()
                        try? await Task.sleep(for: .seconds(60))
                    }
                }
                .onChange(of: engine.lastSync) { WidgetCenter.shared.reloadAllTimelines() }
                .onChange(of: scenePhase) {
                    // Catches changes made offline, which don't move lastSync.
                    if scenePhase == .background { WidgetCenter.shared.reloadAllTimelines() }
                }
        }
    }

    #if DEBUG
    /// Simulator runs can point at a local server: SIMCTL_CHILD_SPRIG_SERVER / SIMCTL_CHILD_SPRIG_TOKEN.
    private static func applyLaunchSettings() {
        let environment = ProcessInfo.processInfo.environment
        guard let server = environment["SPRIG_SERVER"], let token = environment["SPRIG_TOKEN"] else { return }
        ServerSettings(baseURL: URL(string: server), token: token).save()
    }
    #endif

    /// The on-disk database, or nil with the reason in the log (Console, subsystem com.nicholai.sprig); the app then
    /// runs from memory, which loses offline changes on quit.
    private static func logFailure(_ open: () throws -> LocalStore) -> LocalStore? {
        do { return try open() } catch {
            Logger(subsystem: "com.nicholai.sprig", category: "store").error("Could not open the database on disk: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var engine: SyncEngine
    /// nil is Today, where the app opens.
    @State private var tab: Location? = Self.launchTab
    @State private var paths: [Location: [Item]] = [:]
    @State private var todayPath: [Item] = []

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "sun.max", value: Location?.none) {
                TodayView(path: $todayPath) { tab = .inbox }
            }
            Tab("Library", systemImage: "books.vertical", value: Location?.some(.inbox)) {
                ItemListView(location: .inbox, title: "Library", path: path(.inbox))
            }
            Tab("Feed", systemImage: "dot.radiowaves.up.forward", value: Location?.some(.feed)) {
                ItemListView(location: .feed, title: "Feed", path: path(.feed))
            }
            Tab("Archive", systemImage: "archivebox", value: Location?.some(.archive)) {
                ItemListView(location: .archive, title: "Archive", path: path(.archive))
            }
        }
        // One bar above the tab bar, on the lists only, so it never covers the reader's toolbar.
        .overlay(alignment: .bottom) {
            if isOnAList {
                UndoArchiveBar().padding(.bottom, 62)
            }
        }
        .onOpenURL(perform: open)
    }

    /// Simulator runs can open on a tab, for screenshots: SIMCTL_CHILD_SPRIG_TAB=inbox (the Library). Today otherwise.
    private static var launchTab: Location? {
        #if DEBUG
        ProcessInfo.processInfo.environment["SPRIG_TAB"].flatMap(Location.init(rawValue:))
        #else
        nil
        #endif
    }

    private var isOnAList: Bool {
        guard let tab else { return todayPath.isEmpty }
        return paths[tab, default: []].isEmpty
    }

    private func path(_ location: Location) -> Binding<[Item]> {
        Binding { paths[location, default: []] } set: { paths[location] = $0 }
    }

    /// sprig://item/<id>, from the widget: opens that item in the reader.
    private func open(_ url: URL) {
        guard url.scheme == "sprig", url.host() == "item",
              let id = url.pathComponents.last, let item = try? engine.store.item(id: id) else { return }
        tab = item.location
        paths[item.location] = [item]
    }
}
