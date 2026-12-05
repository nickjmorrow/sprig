import Foundation
import Testing
@testable import SprigCore

@Test func topicsFallIntoGroupsInOrder() {
    let grouped = TopicGroup.grouped(["Money", "AI", "Other", "Science", "Engineering", "Birding"])
    #expect(grouped.map(\.group) == [.techAndWork, .ideas, .life, .more])
    #expect(grouped[0].topics == ["AI", "Engineering"])
    #expect(grouped[3].topics == ["Other", "Birding"])
    #expect(TopicGroup.of("Art & craft") == .makingAndPlay)
}

@Test func topicCountsFollowTheRestOfTheFilter() throws {
    let store = try LocalStore.inMemory()
    try store.upsert([
        makeItem(minutes: 3, topics: ["AI", "Career"]),
        makeItem(minutes: 20, topics: ["AI"]),
        makeItem(location: .feed, minutes: 3, topics: ["AI"]),
    ])
    #expect(try store.topicCounts(ItemFilter(location: .inbox)) == ["AI": 2, "Career": 1])
    // A chosen topic doesn't shrink the others' counts; the time range does.
    #expect(try store.topicCounts(ItemFilter(location: .inbox, range: .under5, topic: "Career")) == ["AI": 1, "Career": 1])
}
