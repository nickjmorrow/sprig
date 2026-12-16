import Foundation
import Testing
@testable import SprigCore

private let noon = Date(timeIntervalSince1970: 1_800_000_000)
private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

private func item(_ id: String, progress: Double = 0, status: Status = .ready, minutes: Int = 10, kind: Kind = .article) -> Item {
    var item = makeItem(id: id, minutes: minutes)
    item.kind = kind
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
    #expect(timed(6) == "6m")
    #expect(timed(1, kind: .tweet) == "1m")
    #expect(timed(65, kind: .video, status: .webOnly) == "1h 5m")
    #expect(timed(120, kind: .video, status: .webOnly) == "2h")
    #expect(timed(1, status: .webOnly) == nil)
    #expect(timed(0) == nil)
}

@Test func aShortArticleLeadsWhenThereIsOne() {
    let long = (0..<20).map { item("long\($0)") }
    let inbox = long + [item("tweet", minutes: 1, kind: .tweet), item("short", minutes: 3), item("link", status: .webOnly, minutes: 1)]
    for day in 0..<10 {
        let shown = picks(inbox, at: noon.addingTimeInterval(Double(day) * 86400))
        #expect(shown.first == "short")
        #expect(shown.count == WidgetPicks.size)
    }
}

@Test func aShortTweetLeadsOnlyWhenNoShortArticleOrVideo() {
    let inbox = (0..<20).map { item("long\($0)") } + [item("tweet", minutes: 1, kind: .tweet)]
    #expect(picks(inbox).first == "tweet")
    #expect(picks((0..<20).map { item("long\($0)") }).first?.hasPrefix("long") == true)
}

@Test func theShortLeadHoldsAllDay() {
    let inbox = (0..<20).map { item("long\($0)") } + (0..<5).map { item("short\($0)", minutes: 2) }
    let morning = picks(inbox, at: utc.startOfDay(for: noon).addingTimeInterval(60))
    #expect(morning.first?.hasPrefix("short") == true)
    #expect(picks(inbox, at: noon) == morning)
}

@Test func fiveMinutesIsNotShortButFourIs() {
    let long = (0..<20).map { item("long\($0)") }
    #expect(picks(long + [item("five", minutes: 5)]).first != "five")
    #expect(picks(long + [item("four", minutes: 4)]).first == "four")
}

@Test func aShortVideoCanLead() {
    let inbox = (0..<20).map { item("long\($0)") } + [item("clip", status: .webOnly, minutes: 3, kind: .video)]
    #expect(picks(inbox).first == "clip")
}

@Test func theRestKeepTheDaysRandomOrder() {
    let long = (0..<20).map { item("long\($0)") }
    let withLead = picks(long + [item("short", minutes: 2)])
    #expect(withLead.first == "short")
    #expect(Array(withLead.dropFirst()) == Array(picks(long).prefix(WidgetPicks.size - 1)))
}

@Test func aTweetsHeadlineDropsThePostersName() {
    var tweet = makeItem(id: "t")
    tweet.kind = .tweet
    tweet.author = "Ada Lane"
    tweet.title = "Ada Lane: Most of the work is deciding what not to build"
    #expect(tweet.headline == "Most of the work is deciding what not to build")
    tweet.title = "Someone else: quoted words"
    #expect(tweet.headline == "Someone else: quoted words")
    var article = makeItem(id: "a")
    article.author = "Ada Lane"
    article.title = "Ada Lane: A memoir"
    #expect(article.headline == "Ada Lane: A memoir")
}

@Test func aTweetsHeadlineKeepsItsTitleWhenThereIsNothingToDrop() {
    var tweet = makeItem(id: "t")
    tweet.kind = .tweet
    tweet.title = "Ada Lane: words"
    #expect(tweet.headline == "Ada Lane: words")
    tweet.author = "Ada Lane"
    tweet.title = "Ada Lane: "
    #expect(tweet.headline == "Ada Lane: ")
}

@Test func aStorySetAsideStaysOutUntilItsTimeIsUp() {
    var setAside = item("aside")
    setAside.snoozedUntil = noon.addingTimeInterval(86400)
    var timeUp = item("timeUp")
    timeUp.snoozedUntil = noon.addingTimeInterval(-60)
    var finished = item("finished")
    finished.progress = 1
    #expect(picks([setAside, timeUp, finished]) == ["timeUp"])
}
