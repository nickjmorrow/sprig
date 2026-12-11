import Foundation
import Testing
@testable import SprigCore

private let noon = Date(timeIntervalSince1970: 1_800_000_000)
private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

private func item(_ id: String, progress: Double = 0, status: Status = .ready) -> Item {
    var item = makeItem(id: id)
    item.progress = progress
    item.status = status
    return item
}

private func picks(_ inbox: [Item], at date: Date = noon) -> [String] {
    WidgetPicks(inbox: inbox, now: date, calendar: utc).items.map(\.id)
}

@Test func picksSkipWhatCantBeReadNow() {
    var snoozed = item("snoozed")
    snoozed.snoozedUntil = noon.addingTimeInterval(86400)
    let inbox = [item("ready"), item("web", status: .webOnly), item("started", progress: 0.4), item("bounced", progress: 0.02), item("pending", status: .pending),
                 item("failed", status: .failed), item("finished", progress: 1), snoozed]
    #expect(Set(picks(inbox)) == ["ready", "web", "bounced"])
}

@Test func picksStayAllDayAndChangeTheNext() {
    let inbox = (0..<30).map { item("item\($0)") }
    let morning = picks(inbox, at: utc.startOfDay(for: noon).addingTimeInterval(60))
    #expect(morning.count == WidgetPicks.size)
    #expect(picks(inbox, at: noon) == morning)
    #expect(picks(inbox, at: noon.addingTimeInterval(86400)) != morning)
}

@Test func archivingOneKeepsTheOthersInOrder() {
    let inbox = (0..<30).map { item("item\($0)") }
    let before = picks(inbox)
    let after = picks(inbox.filter { $0.id != before[0] })
    #expect(Array(after.prefix(WidgetPicks.size - 1)) == Array(before.dropFirst()))
}

@Test func picksComeFromTheInboxOnly() throws {
    let store = try LocalStore.inMemory()
    try store.upsert([makeItem(id: "inbox"), makeItem(id: "archived", location: .archive), makeItem(id: "feed", location: .feed)])
    #expect(try store.widgetPicks(now: noon).items.map(\.id) == ["inbox"])
}

@Test func shortTimeSaysHowLongToGetThrough() {
    func timed(_ minutes: Int, kind: Kind = .article, status: Status = .ready) -> String? {
        var item = makeItem(id: "x", minutes: minutes)
        item.kind = kind
        item.status = status
        return item.shortTime
    }
    #expect(timed(6) == "6 min")
    #expect(timed(1, kind: .tweet) == "1 min")
    #expect(timed(65, kind: .video, status: .webOnly) == "1 hr 5 min")
    #expect(timed(120, kind: .video, status: .webOnly) == "2 hr")
    #expect(timed(1, status: .webOnly) == nil)
    #expect(timed(0) == nil)
}
