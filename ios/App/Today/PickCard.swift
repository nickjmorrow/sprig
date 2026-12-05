import SharedUI
import SprigCore
import SwiftUI

/// One of today's picks: the story, why it was picked, and what to do with it.
struct PickCard: View {
    let pick: DailyPick.Pick
    /// Opens the story; nil on the Mac, where selecting the row does.
    var read: (() -> Void)?
    let notNow: () -> Void
    let never: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ItemRow(item: pick.item)
            Text(pick.reason)
                .textRole(.secondary)
                .foregroundStyle(ThemeColor.dim)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.s) {
                if pick.item.isFinished {
                    Label("Read", systemImage: "checkmark.circle.fill")
                        .textRole(.callout)
                        .foregroundStyle(ThemeColor.done)
                    Spacer(minLength: 0)
                    Button("Archive", systemImage: "archivebox", action: never)
                        .buttonStyle(.secondary)
                } else {
                    if let read {
                        Button(pick.item.kind == .video ? "Watch" : "Read", action: read)
                            .buttonStyle(.primary(compact: true))
                    }
                    Button("Not Now", action: notNow)
                        .buttonStyle(.secondary)
                        .accessibilityHint("Leaves it out of the pick for two weeks")
                    Button("Never", action: never)
                        .buttonStyle(.secondary)
                        .accessibilityHint("Archives it")
                }
            }
        }
    }
}
