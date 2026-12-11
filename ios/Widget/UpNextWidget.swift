import SharedUI
import SprigCore
import SwiftUI
import WidgetKit

/// Home-screen widget: what you were reading, then a few random unread picks. Tapping a row
/// opens it in the app's reader.
@main
struct UpNextWidget: Widget {
    init() { SharedTheme.appDefault = .sprig }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "UpNext", provider: PicksProvider()) { entry in
            // The frame draws the plate and its container background; the theme is for the progress rule's pip.
            PicksView(picks: entry.picks).themeOnly(.sprig)
        }
        .configurationDisplayName("Up next")
        .description("Pick up where you left off, or try something new.")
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

    /// Reloads on the hour so the suggestions turn over (the hour seeds the shuffle); the app
    /// reloads it after each sync.
    func getTimeline(in _: Context, completion: @escaping (Timeline<PicksEntry>) -> Void) {
        let now = Date()
        let nextHour = Calendar.current.dateInterval(of: .hour, for: now)?.end ?? now.addingTimeInterval(3600)
        completion(Timeline(entries: [entry(at: now)], policy: .after(nextHour)))
    }

    private func entry(at date: Date) -> PicksEntry {
        let hour = UInt64(date.timeIntervalSince1970 / 3600)
        let picks = (try? LocalStore.shared().widgetPicks(seed: hour))
        return PicksEntry(date: date, picks: picks ?? WidgetPicks(continueReading: [], suggestions: []))
    }
}

struct PicksView: View {
    let picks: WidgetPicks
    /// The app's plate icon for the element mark; a widget can't load the app icon itself.
    private let icon = Image("Plate")
    @Environment(\.widgetFamily) private var family

    /// Rows that fit under the mark: two on medium, six on large.
    static func rows(for family: WidgetFamily) -> Int { family == .systemLarge ? 6 : 2 }

    var body: some View {
        if family == .systemSmall {
            small
        } else {
            WidgetFrame("Up next", element: .earth, icon: icon, size: family == .systemLarge ? .large : .medium) {
                if isEmpty { clear } else { list(picks.limited(to: Self.rows(for: family))) }
            }
        }
    }

    private var isEmpty: Bool { picks.continueReading.isEmpty && picks.suggestions.isEmpty }

    private var clear: some View {
        Text("Inbox is clear").font(Plate.meta).foregroundStyle(PlateInk.muted)
    }

    @ViewBuilder
    private var small: some View {
        let isStarted = !picks.continueReading.isEmpty
        let item = picks.continueReading.first ?? picks.suggestions.first
        WidgetFrame(item == nil ? "Up next" : isStarted ? "Continue" : "Try this", element: .earth, icon: icon,
                    size: .small) {
            if let item {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.displayTitle)
                        .font(Plate.title(14))
                        .foregroundStyle(isStarted ? PlateInk.brass : PlateInk.bone)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    MetaLine(item: item, showsSource: false)
                    if isStarted { ProgressRule(progress: item.progress) }
                }
                .widgetURL(item.link)
            } else {
                clear
            }
        }
    }

    /// One list, no headings, on an even rhythm: the first row in brass, the rest in bone, with
    /// a brass rule between rows.
    private func list(_ shown: WidgetPicks) -> some View {
        let rows = shown.continueReading + shown.suggestions
        let slots = Self.rows(for: family)
        return VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                if index > 0 { RowRule() }
                PickRow(item: item, isFirst: index == 0)
                    .frame(maxHeight: .infinity)
            }
            // Keep the rhythm when there are fewer items than rows.
            ForEach(rows.count..<max(rows.count, slots), id: \.self) { _ in
                Color.clear.frame(maxHeight: .infinity)
            }
        }
    }
}

private struct PickRow: View {
    let item: Item
    let isFirst: Bool

    var body: some View {
        Link(destination: item.link) {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.displayTitle)
                    .font(Plate.title(15))
                    .foregroundStyle(isFirst ? PlateInk.brass : PlateInk.bone)
                    .lineLimit(1)
                    .truncationMode(.tail)
                MetaLine(item: item)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
    }
}

/// "@handle · 7 min left" or "author · 12 min"; "Read" once it's finished.
private struct MetaLine: View {
    let item: Item
    var showsSource = true

    var body: some View {
        Text(showsSource ? "\(source) · \(time)" : time)
            .font(Plate.meta)
            .foregroundStyle(PlateInk.muted)
            .lineLimit(1)
            .truncationMode(.middle)
    }

    /// Tweets carry the handle as their site; articles show the author when there is one.
    private var source: String {
        if let site = item.site, site.hasPrefix("@") { return site }
        return item.author ?? item.displaySite
    }

    private var time: String {
        if item.isFinished { return "Read" }
        guard item.progress >= WidgetPicks.startedProgress else { return "\(item.minutes) min" }
        let left = (Double(item.minutes) * (1 - item.progress)).rounded(.up)
        return "\(max(1, Int(left))) min left"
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

/// Reading progress as a brass hairline: solid up to where he stopped, ending in a vermilion dot.
private struct ProgressRule: View {
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, y = proxy.size.height / 2
            let end = w * min(max(progress, 0), 1)
            Path { path in
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: w, y: y))
            }
            .stroke(PlateInk.brass.opacity(0.45), lineWidth: 0.4)
            Path { path in
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: end, y: y))
            }
            .stroke(PlateInk.brass, lineWidth: 1)
            Path { path in
                path.addEllipse(in: CGRect(x: end - 1.3, y: y - 1.3, width: 2.6, height: 2.6))
            }
            .fill(Plate.vermilion)
        }
        .frame(height: 2.6)
    }
}

extension Item {
    /// Opens the item in the app's reader.
    var link: URL { URL(string: "sprig://item/\(id)")! }
}
