import SharedUI
import SprigCore
import SwiftUI

/// One of today's picks: its topic, when it was saved and how long it is, the story, and what to do with it. The
/// caller draws the card around it.
struct PickCard: View {
    let pick: DailyPick.Pick
    /// Opens the story; nil on the Mac, where selecting the row does.
    var read: (() -> Void)?
    let notNow: () -> Void
    let never: () -> Void

    private var item: Item { pick.item }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                if let topic = item.topics.first { TopicChip(topic) }
                Spacer(minLength: Space.s)
                // Beside a long topic there may be no room for when it was saved; the length always shows.
                ViewThatFits {
                    Text("\(pick.savedAgo) · \(item.minutes) min")
                    Text("\(item.minutes) min")
                }
                .textRole(.footnote)
                .monospacedDigit()
                .foregroundStyle(ThemeColor.dim)
                .lineLimit(1)
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(item.displayTitle)
                    .textRole(.headline)
                    .foregroundStyle(ThemeColor.text)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Space.xs) {
                    if item.kind == .video { Image(systemName: "play").accessibilityHidden(true) }
                    Text("\(item.displaySite) · \(kindLabel)").lineLimit(1)
                }
                .textRole(.footnote)
                .foregroundStyle(ThemeColor.dim)
            }
            .accessibilityElement(children: .combine)
            .accessibilityHint(pick.reason)
            actions
        }
    }

    /// "Quick read", "Medium read", "Long read" or "Video"; how far along, once started.
    private var kindLabel: String {
        if item.progress >= WidgetPicks.startedProgress {
            return "\(Int((item.progress * 100).rounded()))% read"
        }
        if item.kind == .video { return "Video" }
        switch pick.slot {
        case .quick: return "Quick read"
        case .medium: return "Medium read"
        case .long: return "Long read"
        }
    }

    private var actions: some View {
        HStack(spacing: Space.s) {
            if item.isFinished {
                HStack(spacing: Space.s) {
                    CheckCircle(isDone: true)
                    Text("Read").textRole(.callout).foregroundStyle(ThemeColor.done)
                }
                Spacer(minLength: 0)
                Button("Archive", systemImage: "archivebox", action: never)
                    .buttonStyle(.secondary)
            } else {
                if let read {
                    Button(action: read) { Text(item.kind == .video ? "Watch" : "Read").frame(maxWidth: .infinity) }
                        .buttonStyle(.primary)
                }
                Button(action: notNow) { Text("Not Now").frame(maxWidth: .infinity) }
                    .buttonStyle(.secondary)
                    .accessibilityHint("Leaves it out of the pick for two weeks")
                Button(role: .destructive, action: never) { Text("Never").frame(maxWidth: .infinity) }
                    .buttonStyle(.secondary)
                    .accessibilityHint("Archives it")
            }
        }
    }
}
