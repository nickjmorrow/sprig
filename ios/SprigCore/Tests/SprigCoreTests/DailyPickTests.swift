import Foundation
import GRDB
import Testing
@testable import SprigCore

private let day = Date(timeIntervalSince1970: 1_800_000_000) // mid-day UTC
private var utc: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private func story(_ id: String, minutes: Int, topic: String = "AI", daysOld: Int = 30, kind: Kind = .article) -> Item {
    var item = makeItem(id: id, minutes: minutes, topics: [topic], savedAt: day.addingTimeInterval(Double(-daysOld) * 86400))
    item.kind = kind
    return item
}

private func library() -> [Item] {
    [
        story("q1", minutes: 4, topic: "AI"), story("q2", minutes: 6, topic: "Science"),
        story("m1", minutes: 12, topic: "AI"), story("m2", minutes: 20, topic: "Philosophy"),
        story("l1", minutes: 45, topic: "AI"), story("v1", minutes: 63, topic: "Engineering", kind: .video),
    ]
}

@Test func picksOneQuickOneMediumOneLongInDifferentTopics() {
    let pick = DailyPick(inbox: library(), now: day, calendar: utc)
    #expect(pick.picks.map(\.slot) == [.quick, .medium, .long])
    #expect(pick.picks[0].item.minutes < 10 && (10..<30).contains(pick.picks[1].item.minutes) && pick.picks[2].item.minutes >= 30)
    #expect(Set(pick.picks.compactMap(\.item.topics.first)).count == 3)
    #expect(pick.remaining == 3)
}

@Test func theSameDayGivesTheSamePickAndAnotherDayCanDiffer() {
    let morning = DailyPick(inbox: library(), now: day, calendar: utc)
    let evening = DailyPick(inbox: library().reversed(), now: day.addingTimeInterval(3600 * 5), calendar: utc)
    #expect(morning.picks.map(\.item.id) == evening.picks.map(\.item.id))
    let week = (1...7).map { DailyPick(inbox: library(), now: day.addingTimeInterval(Double($0) * 86400), calendar: utc) }
    #expect(Set(week.map { $0.picks.map(\.item.id) }).count > 1)
}

@Test func leavesOutSnoozedFinishedAndUnfetchedStories() {
    var snoozed = story("s", minutes: 4)
    snoozed.snoozedUntil = day.addingTimeInterval(86400)
    var finished = story("f", minutes: 4)
    finished.progress = 1
    var failed = story("x", minutes: 4)
    failed.status = .failed
    var snoozeOver = story("o", minutes: 4)
    snoozeOver.snoozedUntil = day.addingTimeInterval(-60)
    let pick = DailyPick(inbox: [snoozed, finished, failed, snoozeOver], now: day, calendar: utc)
    #expect(pick.picks.map(\.item.id) == ["o"])
}

@Test func anEmptyLengthIsFilledFromTheOthers() {
    let pick = DailyPick(inbox: [story("a", minutes: 3), story("b", minutes: 4, topic: "Money"), story("c", minutes: 2)], now: day, calendar: utc)
    #expect(pick.picks.count == 3)
}

@Test func eachPickSaysWhy() {
    var started = story("p", minutes: 12, topic: "Philosophy", daysOld: 63)
    started.progress = 0.4
    let picks = DailyPick(inbox: [story("q", minutes: 4, topic: "Science", daysOld: 3), started, story("v", minutes: 63, topic: "AI", daysOld: 200, kind: .video)], now: day, calendar: utc).picks
    #expect(picks.map(\.reason) == [
        "A quick one on Science, saved 3 days ago.",
        "You're 40% through this one on Philosophy, saved 9 weeks ago.",
        "A video for when you have time, on AI, saved 6 months ago.",
    ])
    #expect(picks.map(\.savedAgo) == ["Saved 3 days ago", "Saved 9 weeks ago", "Saved 6 months ago"])
}

@Test func todaysPickStaysPutAndRefillsWhatYouSetAside() throws {
    let store = try LocalStore.inMemory()
    try store.upsert(library())
    let first = try store.dailyPick(now: day, calendar: utc)
    // Reading one to the end keeps it in today's pick, marked read.
    let read = first.picks[0].item.id
    try store.change(read, PatchChanges(progress: 1), at: day)
    let afterReading = try store.dailyPick(now: day.addingTimeInterval(60), calendar: utc)
    #expect(afterReading.picks.map(\.item.id) == first.picks.map(\.item.id))
    #expect(afterReading.picks[0].item.isFinished)
    // Not now takes one out and another of that length takes its place.
    let setAside = first.picks[1].item.id
    try store.change(setAside, PatchChanges(snoozedUntil: day.addingTimeInterval(14 * 86400)), at: day)
    let refilled = try store.dailyPick(now: day.addingTimeInterval(120), calendar: utc)
    #expect(!refilled.picks.map(\.item.id).contains(setAside))
    #expect(refilled.picks.count == 3 && refilled.picks[1].slot == .medium)
}

/// Counts committed writes, to show a call wrote nothing.
private final class CommitCounter: TransactionObserver, @unchecked Sendable {
    var commits = 0
    func observes(eventsOfKind _: DatabaseEventKind) -> Bool { true }
    func databaseDidChange(with _: DatabaseEvent) {}
    func databaseDidCommit(_: Database) { commits += 1 }
    func databaseDidRollback(_: Database) {}
}

/// Today watches the Inbox, whose query reads the kv table; a pick that wrote on every call set the watch off again,
/// and the app spun at full CPU.
@Test func askingAgainForTheSamePickWritesNothing() throws {
    let store = try LocalStore.inMemory()
    try store.upsert(library())
    _ = try store.dailyPick(now: day, calendar: utc)
    let counter = CommitCounter()
    store.db.add(transactionObserver: counter)
    _ = try store.dailyPick(now: day.addingTimeInterval(60), calendar: utc)
    #expect(counter.commits == 0)
}

@Test func notNowIsSentAsTheServersField() throws {
    let json = try String(decoding: JSONCoding.encoder.encode(PatchChanges(snoozedUntil: day)), as: UTF8.self)
    #expect(json.contains(#""snoozed_until":"2027-01-15T08:00:00"#))
}
