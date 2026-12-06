import SharedUI
import SprigCore
import SwiftUI

/// "Undo archive", shown for a few seconds under the list after any story is archived,
/// including one archived because it was read to the end.
struct UndoArchiveBar: View {
    @EnvironmentObject private var engine: SyncEngine

    var body: some View {
        ZStack {
            if let archived = engine.lastArchived {
                bar(archived)
                    .enters(from: .bottom)
                    .task(id: archived.id) {
                        // Only a timer that ran out hides it; a copy of the bar leaving the screen
                        // (another tab, a pushed reader) cancels its task and must not.
                        do {
                            try await Task.sleep(for: .seconds(8))
                            engine.dismissUndo(archived)
                        } catch {}
                    }
            }
        }
        .animate(value: engine.lastArchived)
    }

    private func bar(_ archived: ArchivedStory) -> some View {
        UndoToast("Undo archive", systemImage: "arrow.uturn.backward") {
            engine.undoArchive()
        } onDismiss: {
            engine.dismissUndo(archived)
        }
        .accessibilityHint("Puts \(archived.item.displayTitle) back")
        .padding(.bottom, Space.s)
    }
}
