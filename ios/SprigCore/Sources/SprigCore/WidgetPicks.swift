import Foundation

/// What the home-screen widget shows: a few unread Library stories drawn at random, the same all day and new the next.
///
/// The draw is pure random: every unread story (not started, and ready to read and not set aside, as `canPick` says) gets a score from the day and its own id, and the highest come first. So reloads keep the
/// order, and archiving one story moves the rest up without reshuffling them. One exception, since short things invite
/// picking up: the first row is the best-scored story under five minutes, an article or video when there is one, else a
/// tweet.
public struct WidgetPicks: Equatable, Sendable {
    public var items: [Item]

    /// Below this, an opened article only bounced a little: it counts as not started.
    public static let startedProgress = 0.03
    /// The most any widget shows (large).
    public static let size = 7
    /// Under this many minutes, a story is short enough to lead the widget.
    public static let shortMinutes = 5

    public init(items: [Item]) {
        self.items = items
    }

    public init(inbox: [Item], now: Date, calendar: Calendar = .current) {
        let seed = UInt64(bitPattern: Int64(calendar.startOfDay(for: now).timeIntervalSince1970))
        var drawn = inbox
            .filter { $0.progress < Self.startedProgress && Self.canPick($0, now: now) }
            .map { (item: $0, score: Self.score(of: $0.id, seed: seed)) }
            .sorted { $0.score > $1.score }
            .map(\.item)
        let short = drawn.filter { ($0.knownMinutes ?? .max) < Self.shortMinutes }
        if let lead = short.first(where: { $0.kind != .tweet }) ?? short.first,
           let index = drawn.firstIndex(where: { $0.id == lead.id }) {
            drawn.insert(drawn.remove(at: index), at: 0)
        }
        items = Array(drawn.prefix(Self.size))
    }

    /// Ready to read (or a link or video to open), not finished, and not set aside: a story the old Today screen's
    /// "Not now" snoozed stays out until its time is up.
    static func canPick(_ item: Item, now: Date) -> Bool {
        guard !item.deleted, item.location == .inbox, item.status == .ready || item.status == .webOnly, !item.isFinished else { return false }
        return (item.snoozedUntil ?? .distantPast) <= now
    }

    static func fnv1a(_ text: String) -> UInt64 {
        text.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }

    static func score(of id: String, seed: UInt64) -> UInt64 {
        var generator = SeededGenerator(seed: seed ^ Self.fnv1a(id))
        return generator.next()
    }
}

extension Item {
    /// The title as a widget row shows it. A tweet's title leads with the poster's name ("Ada: the tweet"), which the
    /// row has no room to repeat: the words after it say what the tweet is.
    public var headline: String {
        guard kind == .tweet, let author, !author.isEmpty, let title, title.hasPrefix("\(author): ") else {
            return displayTitle
        }
        let rest = title.dropFirst(author.count + 2)
        return rest.isEmpty ? displayTitle : String(rest)
    }

    /// How long it takes to get through, compact for a widget row: "6m", "1h 5m", "2h". A video's length is how long
    /// it runs; everything else's is the server's reading time (words at 238 a minute). Nil when there's no telling: a
    /// link-only page (its few words say nothing about the page) or no time at all.
    public var shortTime: String? {
        guard let minutes = knownMinutes else { return nil }
        guard minutes >= 60 else { return "\(minutes)m" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(rest)m"
    }
}

extension LocalStore {
    public func widgetPicks(now: Date) throws -> WidgetPicks {
        WidgetPicks(inbox: try items(ItemFilter(location: .inbox)), now: now)
    }
}

/// SplitMix64: the same seed gives the same shuffle, so the widget doesn't reshuffle on every reload.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
