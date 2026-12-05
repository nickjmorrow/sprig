import Foundation

/// Today's few stories from the Inbox, so the app opens on something to read instead of the whole pile: one quick,
/// one medium and one long (or a video), in different topics, leaning towards things saved long ago, each with a
/// line saying why. The same day gives the same pick on every device; a new day gives a new one.
public struct DailyPick: Equatable, Sendable {
    public enum Slot: Int, CaseIterable, Sendable, Comparable {
        case quick, medium, long

        public init(minutes: Int) {
            switch minutes {
            case ..<10: self = .quick
            case ..<30: self = .medium
            default: self = .long
            }
        }

        public static func < (lhs: Slot, rhs: Slot) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public struct Pick: Equatable, Identifiable, Sendable {
        public let item: Item
        public let slot: Slot
        public let reason: String
        /// "Saved 6 weeks ago", for the card's corner.
        public let savedAgo: String
        public var id: String { item.id }
    }

    public static let size = 3
    /// How long "Not now" keeps a story out of the pick.
    public static let snoozeDays = 14

    public var picks: [Pick]
    /// Inbox stories that could be picked but weren't today.
    public var remaining: Int

    /// `keeping` are stories already in today's pick (one read since stays, marked read); the rest is filled in.
    public init(inbox: [Item], now: Date, calendar: Calendar = .current, keeping: [Item] = []) {
        let seed = UInt64(bitPattern: Int64(calendar.startOfDay(for: now).timeIntervalSince1970))
        let keptIDs = Set(keeping.map(\.id))
        let eligible = inbox.filter { Self.canPick($0, now: now) }
        var pool = eligible
            .filter { !keptIDs.contains($0.id) }
            .map { (item: $0, key: Self.key(for: $0, seed: seed, now: now)) }
            .sorted { $0.key > $1.key }
            .map(\.item)
        var chosen = keeping
        var usedTopics = Set(keeping.compactMap(\.topics.first))

        func take(from candidates: [Item]) {
            guard let item = candidates.first(where: { !usedTopics.contains($0.topics.first ?? "") }) ?? candidates.first else { return }
            chosen.append(item)
            if let topic = item.topics.first { usedTopics.insert(topic) }
            pool.removeAll { $0.id == item.id }
        }

        for slot in Slot.allCases where chosen.count < Self.size && !chosen.contains(where: { Slot(minutes: $0.minutes) == slot }) {
            take(from: pool.filter { Slot(minutes: $0.minutes) == slot })
        }
        while chosen.count < Self.size && !pool.isEmpty {
            take(from: pool)
        }
        picks = chosen
            .map {
                Pick(item: $0, slot: Slot(minutes: $0.minutes), reason: Self.reason(for: $0, now: now, calendar: calendar),
                     savedAgo: "Saved \(Self.age(of: $0.savedAt, now: now, calendar: calendar))")
            }
            .enumerated()
            .sorted { ($0.element.slot, $0.offset) < ($1.element.slot, $1.offset) }
            .map(\.element)
        remaining = pool.count
    }

    /// Ready to read (or a link or video to open), not finished, and not set aside for now.
    static func canPick(_ item: Item, now: Date) -> Bool {
        guard !item.deleted, item.location == .inbox, item.status == .ready || item.status == .webOnly, !item.isFinished else { return false }
        return (item.snoozedUntil ?? .distantPast) <= now
    }

    /// A weighted draw, fixed for the day: older saves and stories already started come up more often.
    private static func key(for item: Item, seed: UInt64, now: Date) -> Double {
        var generator = SeededGenerator(seed: seed ^ fnv1a(item.id))
        let draw = max(Double(generator.next() >> 11) / Double(1 << 53), .leastNonzeroMagnitude)
        let daysOld = max(0, now.timeIntervalSince(item.savedAt) / 86400)
        let started = item.progress >= WidgetPicks.startedProgress ? 4.0 : 1.0
        return pow(draw, 1 / ((1 + daysOld / 14) * started))
    }

    private static func fnv1a(_ text: String) -> UInt64 {
        text.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }

    static func reason(for item: Item, now: Date, calendar: Calendar) -> String {
        let saved = "saved \(age(of: item.savedAt, now: now, calendar: calendar))"
        let topic = item.topics.first
        if item.progress >= WidgetPicks.startedProgress && !item.isFinished {
            let percent = Int((item.progress * 100).rounded())
            return "You're \(percent)% through this one\(topic.map { " on \($0)" } ?? ""), \(saved)."
        }
        switch Slot(minutes: item.minutes) {
        case .quick: return "A quick one\(topic.map { " on \($0)" } ?? ""), \(saved)."
        case .medium: return "A proper read\(topic.map { " on \($0)" } ?? ""), \(saved)."
        case .long:
            let what = item.kind == .video ? "A video" : "A long read"
            return "\(what) for when you have time\(topic.map { ", on \($0)" } ?? ""), \(saved)."
        }
    }

    static func age(of date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ..<1: return "today"
        case 1: return "yesterday"
        case ..<14: return "\(days) days ago"
        case ..<90: return "\(days / 7) weeks ago"
        case ..<365: return "\(days / 30) months ago"
        default: return days < 730 ? "a year ago" : "\(days / 365) years ago"
        }
    }
}

extension LocalStore {
    private struct SavedPick: Codable {
        var day: String
        var ids: [String]
    }

    /// Today's pick, the same all day: a story read since stays in it, one archived or set aside is replaced.
    public func dailyPick(now: Date = Date(), calendar: Calendar = .current) throws -> DailyPick {
        let inbox = try items(ItemFilter(location: .inbox))
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        let today = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let saved = try value("dailyPick", as: SavedPick.self)
        var keeping: [Item] = []
        if let saved, saved.day == today {
            keeping = saved.ids.compactMap { id in
                inbox.first { $0.id == id && !$0.deleted && ($0.snoozedUntil ?? .distantPast) <= now }
            }
        }
        let pick = DailyPick(inbox: inbox, now: now, calendar: calendar, keeping: keeping)
        let picked = SavedPick(day: today, ids: pick.picks.map(\.item.id))
        // Only a changed pick is written: Today redraws on every write to the Inbox's tables, kv among them, so an
        // unconditional write here starts that redraw over and over.
        if picked.day != saved?.day || picked.ids != saved?.ids {
            try setValue(picked, for: "dailyPick")
        }
        return pick
    }
}
