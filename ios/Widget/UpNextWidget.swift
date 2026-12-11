import SharedUI
import SprigCore
import SwiftUI
import WidgetKit

/// Home-screen widget: a few unread Inbox stories picked at random for the day, as even rows. Tapping a row opens
/// it in the app's reader.
@main
struct UpNextWidget: Widget {
    init() { SharedTheme.appDefault = .sprig }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "UpNext", provider: PicksProvider()) { entry in
            PicksView(picks: entry.picks).themeOnly(.sprig)
        }
        .configurationDisplayName("Up next")
        .description("A few random stories from your Inbox, new each day.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct PicksEntry: TimelineEntry {
    let date: Date
    let picks: WidgetPicks
}

struct PicksProvider: TimelineProvider {
    func placeholder(in _: Context) -> PicksEntry { entry(at: .now) }

    func getSnapshot(in _: Context, completion: @escaping (PicksEntry) -> Void) {
        completion(entry(at: .now))
    }

    /// Reloads at midnight for the new day's draw; the app reloads it after each sync, so archived or finished stories
    /// drop out and the rest keep their places.
    func getTimeline(in _: Context, completion: @escaping (Timeline<PicksEntry>) -> Void) {
        let now = Date()
        let midnight = Calendar.current.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(86400)
        completion(Timeline(entries: [entry(at: now)], policy: .after(midnight)))
    }

    private func entry(at date: Date) -> PicksEntry {
        PicksEntry(date: date, picks: (try? LocalStore.shared().widgetPicks(now: date)) ?? WidgetPicks(items: []))
    }
}

struct PicksView: View {
    let picks: WidgetPicks
    /// The app's plate icon for the element mark; a widget can't load the app icon itself.
    private let icon = Image("Plate")
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .systemSmall:
            WidgetFrame("Up next", element: .earth, icon: icon, size: .small) { rows(2, style: .compact) }
        case .systemMedium:
            // The mark in a column leaves the full height for four rows.
            WidgetFrame(element: .earth, icon: icon, size: .medium) {
                VStack(alignment: .leading, spacing: 6) {
                    WidgetEyebrow("Up next")
                    rows(4, style: .single)
                }
            }
        default:
            WidgetFrame("Up next", element: .earth, icon: icon, size: .large) { rows(WidgetPicks.size, style: .stacked) }
        }
    }

    /// `slots` even rows with a brass rule between them; empty slots keep the rhythm when there are fewer stories.
    @ViewBuilder
    private func rows(_ slots: Int, style: PickRow.Style) -> some View {
        let shown = Array(picks.items.prefix(slots))
        if shown.isEmpty {
            Text("Inbox is clear").font(Plate.meta).foregroundStyle(PlateInk.muted)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { RowRule() }
                    PickRow(item: item, style: style).frame(maxHeight: .infinity)
                }
                ForEach(shown.count..<slots, id: \.self) { _ in
                    Color.clear.frame(maxHeight: .infinity)
                }
            }
        }
    }
}

private struct PickRow: View {
    /// Small: the title over its time. Medium: the title, then its time. Large: the title over its source, then its time.
    enum Style { case compact, single, stacked }

    let item: Item
    let style: Style

    /// Every row says how long it takes, so short ones stand out: at the trailing edge, where the title gives way
    /// first, or on small (too narrow to share a line) under the title.
    var body: some View {
        Link(destination: item.link) {
            Group {
                if style == .compact {
                    VStack(alignment: .leading, spacing: 1) {
                        title(13.5).lineLimit(1)
                        if let time = item.shortTime { meta(time).lineLimit(1) }
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if style == .stacked {
                            VStack(alignment: .leading, spacing: 1) {
                                title(15).lineLimit(1)
                                meta(source).lineLimit(1)
                            }
                        } else {
                            title(14).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if let time = item.shortTime { meta(time).monospacedDigit().fixedSize() }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
    }

    private func meta(_ text: String) -> Text {
        Text(text).font(Plate.meta).foregroundStyle(PlateInk.muted)
    }

    private func title(_ size: CGFloat) -> some View {
        Text(item.displayTitle).font(Plate.title(size)).foregroundStyle(PlateInk.bone).truncationMode(.tail)
    }

    /// Tweets carry the handle as their site; articles show the author when there is one.
    private var source: String {
        if let site = item.site, site.hasPrefix("@") { return site }
        return item.author ?? item.displaySite
    }
}

/// A row rule: brass hairline with a small dot at both ends.
private struct RowRule: View {
    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, y = proxy.size.height / 2
            Path { path in
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: w, y: y))
            }
            .stroke(PlateInk.brass.opacity(0.45), lineWidth: 0.4)
            Path { path in
                for x in [0, w] { path.addEllipse(in: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8)) }
            }
            .fill(PlateInk.brass.opacity(0.8))
        }
        .frame(height: 1.8)
    }
}

extension Item {
    /// Opens the item in the app's reader.
    var link: URL { URL(string: "sprig://item/\(id)")! }
}
