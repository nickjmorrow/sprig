import Foundation
import Testing
@testable import SprigCore

func fixtureData(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

func makeItem(
    id: String = UUID().uuidString,
    location: Location = .inbox,
    minutes: Int = 5,
    topics: [String] = [],
    favorite: Bool = false,
    savedAt: Date = Date(timeIntervalSince1970: 1_800_000_000),
    seq: Int = 1
) -> Item {
    Item(
        id: id, url: "https://example.com/\(id)", kind: .article, location: location, status: .ready,
        title: "Title \(id)", author: nil, site: "example.com", publishedAt: nil, savedAt: savedAt,
        excerpt: "", contentHtml: "<p>hi</p>", wordCount: minutes * 238, minutes: minutes, topics: topics,
        topicsSource: "claude", favorite: favorite, progress: 0, feedId: nil, deleted: false, seq: seq
    )
}

@Test func rangeBoundaries() {
    #expect(TimeRange.under5.contains(4))
    #expect(!TimeRange.under5.contains(5))
    #expect(TimeRange.from5to15.contains(5))
    #expect(TimeRange.from5to15.contains(14))
    #expect(TimeRange.from15to30.contains(15))
    #expect(TimeRange.from15to30.contains(29))
    #expect(TimeRange.over30.contains(30))
    #expect(TimeRange.any.contains(500))
    #expect(TimeRange.allCases.map(\.label) == ["Any", "Under 5", "5–15", "15–30", "30+"])
}

@Test func filterMatches() {
    var filter = ItemFilter(location: .inbox)
    #expect(filter.matches(makeItem()))
    #expect(!filter.matches(makeItem(location: .archive)))
    filter.range = .from15to30
    #expect(!filter.matches(makeItem(minutes: 5)))
    #expect(filter.matches(makeItem(minutes: 20)))
    filter.topic = "AI"
    #expect(!filter.matches(makeItem(minutes: 20, topics: ["Science"])))
    #expect(filter.matches(makeItem(minutes: 20, topics: ["Science", "AI"])))
    var favorites = ItemFilter(location: .archive, favoritesOnly: true)
    #expect(!favorites.matches(makeItem(location: .archive)))
    #expect(favorites.matches(makeItem(location: .archive, favorite: true)))
    favorites.favoritesOnly = false
    #expect(favorites.matches(makeItem(location: .archive)))
}

@Test func videosFilterCombinesWithTheTimeRange() throws {
    var short = makeItem(minutes: 8)
    short.kind = .video
    var long = makeItem(minutes: 65)
    long.kind = .video
    let videos = ItemFilter(location: .inbox, range: .from5to15, kind: .video)
    #expect(videos.matches(short))
    #expect(!videos.matches(long))
    #expect(!videos.matches(makeItem(minutes: 8)))
    #expect(ItemFilter(location: .inbox).matches(short))
    #expect(short.videoLength == "8 min" && long.videoLength == "1 hr, 5 min")
    #expect(try JSONDecoder().decode(Kind.self, from: Data(#""video""#.utf8)) == .video)
    let saved = try JSONDecoder().decode(ItemFilter.self, from: JSONEncoder().encode(videos))
    #expect(saved == videos)
    // Filters saved before the Videos chip existed still load.
    let old = Data(#"{"location":"inbox","range":"any","favoritesOnly":false}"#.utf8)
    #expect(try JSONDecoder().decode(ItemFilter.self, from: old).kind == nil)
}

@Test func decodesServerJSON() throws {
    let response = try JSONCoding.decoder.decode(ChangesResponse.self, from: fixtureData("changes"))
    #expect(response.topics.first == "AI")
    #expect(response.feeds.first?.title == "Simon Willison's Weblog")
    let article = try #require(response.items.first { $0.site == "brandur.org" })
    #expect(article.minutes == 16)
    #expect(article.kind == .article && article.location == .inbox && article.status == .ready)
    #expect(article.publishedAt == "2017-08-16")
    #expect(article.savedAt.timeIntervalSince1970 > 1_790_000_000)
    #expect(response.items.contains { $0.status == .webOnly })
    #expect(response.items.contains { $0.kind == .tweet })
}

@Test func patchChangesApplyAndEncodeOnlySetFields() throws {
    var item = makeItem()
    let changes = PatchChanges(location: .archive, favorite: true)
    changes.apply(to: &item)
    #expect(item.location == .archive && item.favorite)
    let json = try #require(String(data: JSONCoding.encoder.encode(changes), encoding: .utf8))
    #expect(json.contains("\"location\":\"archive\"") && !json.contains("progress"))
}

@Test func encodesTimesAsUTCWithZ() throws {
    let body = try JSONCoding.encoder.encode(["at": Date(timeIntervalSince1970: 1_800_000_000.25)])
    #expect(String(data: body, encoding: .utf8) == #"{"at":"2027-01-15T08:00:00.250Z"}"#)
}

@Test func anUnknownKindReadsAsAnArticle() throws {
    #expect(try JSONDecoder().decode([Kind].self, from: Data(#"["pdf", "podcast"]"#.utf8)) == [.pdf, .article])
}

@Test func theFeedLeavesOutPostsThatAreOnlyALink() throws {
    let store = try LocalStore.inMemory()
    var teaser = makeItem(id: "teaser", location: .feed)
    teaser.status = .webOnly
    var blocked = makeItem(id: "blocked", location: .feed)
    blocked.status = .failed
    var saved = makeItem(id: "saved", location: .inbox)
    saved.status = .webOnly
    try store.upsert([makeItem(id: "readable", location: .feed), teaser, blocked, saved])
    #expect(try store.items(ItemFilter(location: .feed)).map(\.id) == ["readable"])
    #expect(try store.items(ItemFilter(location: .inbox)).map(\.id) == ["saved"])
}

/// The Videos chip came up empty because the bar kept its saved "Under 5" time range and no video runs under
/// five minutes. An empty list now says how many stories the time range hides, so the empty state can offer them.
@Test func videosWithASavedUnderFiveRangeShowsTheVideos() throws {
    let store = try LocalStore.inMemory()
    let videos = [19, 63, 524].map { minutes in
        var video = makeItem(minutes: minutes)
        video.kind = .video
        video.status = .webOnly
        return video
    }
    try store.upsert(videos + [makeItem(minutes: 3)])
    // No video runs under 5, so the range would empty the list: every length shows instead, and the bar says so.
    let underFive = ItemFilter(location: .inbox, range: .under5, kind: .video)
    #expect(try store.items(underFive).count == 3)
    #expect(try store.isRangeWidened(underFive))
    // A range that leaves something keeps applying.
    let overThirty = ItemFilter(location: .inbox, range: .over30, kind: .video)
    #expect(try store.items(overThirty).map(\.minutes).sorted() == [63, 524])
    #expect(try !store.isRangeWidened(overThirty))
    #expect(try store.items(ItemFilter(location: .inbox, range: .under5)).map(\.minutes) == [3])
}
