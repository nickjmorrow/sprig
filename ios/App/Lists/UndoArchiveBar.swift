import SharedUI
import SprigCore
import SwiftUI

/// "Archived · Undo", shown for a few seconds under the list after any story is archived,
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
        HStack(spacing: Space.m) {
            Image(systemName: "archivebox.fill")
                .foregroundStyle(ThemeColor.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("Archived")
                    .font(.subheadline.weight(.semibold))
                Text(archived.item.displayTitle)
                    .font(.footnote)
                    .foregroundStyle(ThemeColor.dim)
                    .lineLimit(1)
            }
            Spacer(minLength: Space.s)
            Button { engine.undoArchive() } label: {
                Text("Undo").padding(.vertical, Space.s).padding(.horizontal, 6).contentShape(Rectangle())
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.borderless)
            .tint(Theme.accent)
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .onTapGesture {} // The bar itself swallows taps, so none reach the row underneath.
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(ThemeColor.line.opacity(0.5)))
        .shadow(color: ThemeOverlay.shadowColor.opacity(0.3), radius: 12, y: 4)
        .padding(.horizontal, Space.m)
        .padding(.bottom, Space.s)
    }
}
