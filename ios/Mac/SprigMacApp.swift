import os
import SharedUI
import SprigCore
import SwiftUI

@main
struct SprigMacApp: App {
    @StateObject private var engine: SyncEngine
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Where no .sharedTheme reaches (a sheet's ground, a widget's background), Sprig's colors still apply.
        SharedTheme.appDefault = .sprig
        #if DEBUG
        Self.applyLaunchSettings()
        #endif
        guard let store = Self.logFailure({ try Self.openStore() }) ?? (try? LocalStore.inMemory()) else {
            fatalError("Sprig could not open a database, on disk or in memory.")
        }
        _engine = StateObject(wrappedValue: SyncEngine(store: store, settings: { ServerSettings.load(from: .standard) }))
    }

    var body: some Scene {
        Window("Sprig", id: "main") {
            MacRootView()
                .environmentObject(engine)
                .frame(minWidth: 900, minHeight: 560)
                .sharedTheme(.sprig)
                .task(id: scenePhase) {
                    // Pull every minute while the window is in front.
                    while scenePhase == .active && !Task.isCancelled {
                        await engine.sync()
                        try? await Task.sleep(for: .seconds(60))
                    }
                }
        }
        .defaultSize(width: 1200, height: 800)
        // No title bar or toolbar: the sidebar names the section and each article carries its own controls.
        .windowStyle(.hiddenTitleBar)
        .commands {
            StoryCommands()
            CommandGroup(after: .toolbar) {
                Button("Sync Now") { Task { await engine.sync() } }
                    .keyboardShortcut("r")
            }
        }

        Settings {
            MacSettingsView()
                .environmentObject(engine)
                // The settings window keeps the system's own ground.
                .themeOnly(.sprig)
        }
    }

    /// Application Support/Sprig/sprig.sqlite, inside the sandbox container.
    private static func openStore() throws -> LocalStore {
        let folder = try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "Sprig", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try LocalStore.onDisk(at: folder.appending(path: "sprig.sqlite"))
    }

    #if DEBUG
    /// A local server for development: run with SPRIG_SERVER and SPRIG_TOKEN in the environment.
    private static func applyLaunchSettings() {
        let environment = ProcessInfo.processInfo.environment
        guard let server = environment["SPRIG_SERVER"], let token = environment["SPRIG_TOKEN"] else { return }
        ServerSettings(baseURL: URL(string: server), token: token).save(to: .standard)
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
