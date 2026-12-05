import Foundation
import Testing
@testable import SprigCore

private let vocabulary = SearchVocabulary(
    topics: ["AI", "Engineering", "Cooking & baking", "Science", "News"],
    sites: ["blog.example.com", "youtube.com", "newsletter.deepdives.io", "@ada"],
    authors: ["Ada Lovelace", "Grace Hopper", "Ruby on Rails"]
)

private var utc: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
    calendar.firstWeekday = 2
    return calendar
}

/// Friday 4 December 2026, noon UTC.
private let now = Date(timeIntervalSince1970: 1_796_385_600)

private func parse(_ query: String) -> ParsedQuery {
    QueryParser.parse(query, vocabulary: vocabulary, now: now, calendar: utc)
}

private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
    utc.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
}

@Test func readsTheExampleSentence() {
    let parsed = parse("videos around 20 minutes about using LLMs")
    #expect(parsed.kinds == [.video])
    #expect(parsed.minMinutes == 15 && parsed.maxMinutes == 25)
    #expect(parsed.terms == ["using", "LLMs"])
    #expect(parsed.chips.map(\.label) == ["Videos", "15–25 min", "“using LLMs”"])
}

@Test(arguments: [
    ("20 minutes", 15, 25), ("20 min read", 15, 25), ("about 20 mins", 15, 25), ("~20min", 15, 25), ("20ish minutes", 15, 25),
    ("20-minute", 15, 25), ("roughly an hour", 45, 75), ("half an hour", 23, 38), ("an hour and a half", 68, 113),
    ("1h30m", 68, 113), ("1 hour 30 minutes", 68, 113), ("1.5 hours", 68, 113),
    ("10-20 min", 10, 20), ("10–20min", 10, 20), ("10 to 20 minutes", 10, 20), ("between 10 and 20 minutes", 10, 20),
    ("1-2 hours", 60, 120), ("medium", 5, 15),
])
func readsLengthsWithBothEnds(query: String, low: Int, high: Int) {
    let parsed = parse(query)
    #expect(parsed.minMinutes == low && parsed.maxMinutes == high)
    #expect(parsed.terms.isEmpty && parsed.chips.count == 1)
}

@Test(arguments: [
    ("under 10 minutes", nil, 9, "Under 10 min"), ("under 10", nil, 9, "Under 10 min"), ("<10 min", nil, 9, "Under 10 min"),
    ("less than 5 min", nil, 4, "Under 5 min"), ("shorter than an hour", nil, 59, "Under 1 hr"),
    ("up to 15 min", nil, 15, "Up to 15 min"), ("at most 15 minutes", nil, 15, "Up to 15 min"), ("15 minutes or less", nil, 15, "Up to 15 min"),
    ("10 min max", nil, 10, "Up to 10 min"), ("no more than 10 minutes", nil, 10, "Up to 10 min"),
    ("over an hour", 61, nil, "Over 1 hr"), ("more than 30 minutes", 31, nil, "Over 30 min"), (">30min", 31, nil, "Over 30 min"),
    ("longer than 90 minutes", 91, nil, "Over 1 hr 30 min"),
    ("at least 45 min", 45, nil, "At least 45 min"), ("30+ min", 30, nil, "At least 30 min"), ("30min+", 30, nil, "At least 30 min"),
    ("20 minutes or more", 20, nil, "At least 20 min"), ("two hours or longer", 120, nil, "At least 2 hr"),
    ("short", nil, 5, "Up to 5 min"), ("quick read", nil, 5, "Up to 5 min"), ("long", 30, nil, "At least 30 min"),
] as [(String, Int?, Int?, String)])
func readsLengthsWithOneEnd(query: String, low: Int?, high: Int?, label: String) {
    let parsed = parse(query)
    #expect(parsed.minMinutes == low && parsed.maxMinutes == high)
    #expect(parsed.chips.map(\.label) == [label] && parsed.terms.isEmpty)
}

@Test func lengthWordsAreOnlyLengthsWhereTheyDescribeSomething() {
    #expect(parse("short videos").maxMinutes == 5 && parse("short videos").kinds == [.video])
    #expect(parse("a long read").minMinutes == 30)
    #expect(!parse("long covid symptoms").setsLength && parse("long covid symptoms").terms == ["long", "covid", "symptoms"])
    #expect(!parse("about 2026 elections").setsLength)
    #expect(parse("100% done").terms == ["100%", "done"])
    #expect(parse("append-only log").terms == ["append-only", "log"])
}

@Test(arguments: [
    ("videos", Kind.video), ("talks", .video), ("articles", .article), ("blog posts", .article), ("essays", .article),
    ("tweets", .tweet), ("threads", .tweet), ("x posts", .tweet), ("on twitter", .tweet), ("from x", .tweet),
    ("pdfs", .pdf), ("papers", .pdf),
])
func readsKinds(query: String, kind: Kind) {
    #expect(parse(query).kinds == [kind] && parse(query).terms.isEmpty)
}

@Test func readsTopics() {
    #expect(parse("AI").topics == ["AI"])
    #expect(parse("about engineering").topics == ["Engineering"])
    #expect(parse("cooking & baking").topics == ["Cooking & baking"])
    #expect(parse("cooking and baking").topics == ["Cooking & baking"])
    #expect(parse("baking").topics == ["Cooking & baking"])
    #expect(parse("AI engineering").topics == ["AI", "Engineering"])
    #expect(parse("on science kafka").topics == ["Science"] && parse("on science kafka").terms == ["kafka"])
    #expect(parse("other").terms == ["other"] && parse("topic other").topics == ["Other"])
    // In quotes a topic's name is just a word to look for.
    #expect(parse("\"science\"").topics.isEmpty && parse("\"science\"").terms == ["science"])
}

@Test func readsSources() {
    #expect(parse("from blog.example.com").sites == ["blog.example.com"])
    #expect(parse("from example").sites == ["blog.example.com"])
    #expect(parse("from deep dives").sites == ["newsletter.deepdives.io"])
    #expect(parse("by ada lovelace").authors == ["Ada Lovelace"])
    #expect(parse("by ada").authors == ["Ada Lovelace"] && parse("by ada").sites == ["@ada"])
    #expect(parse("by Grace").chips.map(\.label) == ["By Grace Hopper"])
    #expect(parse("@ada").sites == ["@ada"])
    #expect(parse("youtube").sites == ["youtube.com"] && parse("on youtube").sites == ["youtube.com"])
    #expect(parse("blog.example.com").sites == ["blog.example.com"])
    // Someone it doesn't know is text, and "on rails" is not the author "Ruby on Rails".
    #expect(parse("by nobody").sites.isEmpty && parse("by nobody").terms == ["nobody"])
    #expect(parse("on rails").authors.isEmpty && parse("on rails").terms == ["rails"])
    #expect(parse("from rails").authors == ["Ruby on Rails"])
}

@Test func readsSavedDates() {
    #expect(parse("today").savedFrom == day(2026, 12, 4) && parse("today").savedBefore == day(2026, 12, 5))
    #expect(parse("saved yesterday").savedFrom == day(2026, 12, 3))
    #expect(parse("this week").savedFrom == day(2026, 11, 30) && parse("this week").savedBefore == day(2026, 12, 7))
    #expect(parse("from last month").savedFrom == day(2026, 11, 1) && parse("from last month").savedBefore == day(2026, 12, 1))
    #expect(parse("saved last year").savedFrom == day(2026 - 1, 1, 1))
    #expect(parse("since october").savedFrom == day(2026, 10, 1) && parse("since october").savedBefore == nil)
    #expect(parse("in october").savedBefore == day(2026, 11, 1))
    #expect(parse("saved in march 2025").savedFrom == day(2025, 3, 1))
    #expect(parse("before november").savedBefore == day(2026, 11, 1) && parse("before november").savedFrom == nil)
    #expect(parse("in 2025").savedFrom == day(2025, 1, 1) && parse("in 2025").savedBefore == day(2026, 1, 1))
    #expect(parse("in the past 3 days").savedFrom == now.addingTimeInterval(-3 * 86400))
    #expect(parse("last 2 weeks").chips.map(\.label) == ["Saved in the past 2 weeks"])
    #expect(parse("since last week").chips.map(\.label) == ["Saved since last week"])
    // A month or a year on its own is a word, not a date.
    #expect(parse("march madness").savedFrom == nil && parse("2025 roadmap").savedFrom == nil)
}

@Test func readsStateTabAndOrder() {
    #expect(parse("unread").progress == .unread && parse("not read").progress == .unread)
    #expect(parse("in progress").progress == .started && parse("finished").progress == .finished)
    #expect(parse("starred").favoritesOnly && parse("my favorites").favoritesOnly)
    #expect(parse("in archive").scope == .tab(.archive) && parse("from the feed").scope == .tab(.feed))
    #expect(parse("archived").scope == .tab(.archive) && parse("everywhere").scope == .everywhere)
    #expect(parse("longest").sort == .longest && parse("oldest first").sort == .oldest && parse("most recent").sort == .newest)
    #expect(parse("rss feed").scope == nil)
}

@Test func readsExclusionsAndQuotes() {
    #expect(parse("not videos").excludedKinds == [.video] && parse("not videos").kinds.isEmpty)
    #expect(parse("-twitter").excludedKinds == [.tweet])
    #expect(parse("without AI").excludedTopics == ["AI"])
    #expect(parse("not from youtube").excludedSites == ["youtube.com"])
    #expect(parse("kafka -streams").terms == ["kafka"] && parse("kafka -streams").excludedTerms == ["streams"])
    #expect(parse("kafka - streams").terms == ["kafka", "streams"])
    #expect(parse("\"using LLMs\" videos").terms == ["using LLMs"] && parse("\"using LLMs\" videos").kinds == [.video])
    #expect(parse("\"videos\"").kinds.isEmpty && parse("\"videos\"").terms == ["videos"])
    #expect(parse("not \"data lake\"").excludedTerms == ["data lake"])
}

@Test func readsWholeSentences() {
    let first = parse("unread articles from example saved this week, longest first")
    #expect(first.progress == .unread && first.kinds == [.article] && first.sites == ["blog.example.com"])
    #expect(first.savedFrom == day(2026, 11, 30) && first.sort == .longest && first.terms.isEmpty)

    let second = parse("show me short AI videos on youtube not about news")
    #expect(second.maxMinutes == 5 && second.topics == ["AI"] && second.kinds == [.video])
    #expect(second.sites == ["youtube.com"] && second.excludedTopics == ["News"] && second.terms.isEmpty)

    let third = parse("starred pdfs over 30 minutes about transformers in archive")
    #expect(third.favoritesOnly && third.kinds == [.pdf] && third.minMinutes == 31)
    #expect(third.terms == ["transformers"] && third.scope == .tab(.archive))

    #expect(parse("").chips.isEmpty && parse("   ").terms.isEmpty)
    #expect(parse("kafka log").terms == ["kafka", "log"] && parse("kafka log").chips.map(\.label) == ["“kafka log”"])
}

@Test func removingAChipRemovesItsWords() {
    let query = "videos  around 20 minutes about using LLMs"
    let chips = parse(query).chips
    #expect(chips[0].removed(from: query) == "around 20 minutes about using LLMs")
    #expect(chips[1].removed(from: query) == "videos about using LLMs")
    #expect(chips[2].removed(from: query) == "videos around 20 minutes about")
    #expect(parse("kafka not videos").chips[1].removed(from: "kafka not videos") == "kafka")
}

@Test func matchesItems() {
    var video = makeItem(minutes: 20, topics: ["AI"])
    video.kind = .video
    video.site = "youtube.com"
    video.author = "Ada Lovelace"
    video.savedAt = day(2026, 12, 2)
    #expect(parse("videos around 20 minutes").matches(video))
    #expect(!parse("articles").matches(video) && !parse("not videos").matches(video))
    #expect(!parse("over an hour").matches(video) && parse("under 21").matches(video))
    #expect(parse("AI").matches(video) && !parse("science").matches(video) && !parse("without AI").matches(video))
    #expect(parse("by ada").matches(video) && parse("on youtube").matches(video) && !parse("from example").matches(video))
    #expect(parse("this week").matches(video) && !parse("last month").matches(video) && parse("since november").matches(video))
    #expect(parse("unread").matches(video) && !parse("finished").matches(video) && !parse("starred").matches(video))
    video.progress = 0.5
    #expect(parse("in progress").matches(video) && !parse("unread").matches(video))
    let short = makeItem(id: "short", minutes: 3)
    let long = makeItem(id: "long", minutes: 40)
    #expect(parse("longest").sorted([short, long]).map(\.id) == ["long", "short"])
    #expect(parse("oldest").sorted([short, long]).map(\.id) == ["long", "short"])
}
