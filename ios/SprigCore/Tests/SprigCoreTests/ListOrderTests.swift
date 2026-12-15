import Foundation
import Testing
@testable import SprigCore

private func story(_ id: String, minutes: Int, savedAt: Double, status: Status = .ready, kind: Kind = .article) -> Item {
    var item = makeItem(id: id, minutes: minutes, savedAt: Date(timeIntervalSince1970: savedAt))
    item.status = status
    item.kind = kind
    return item
}

@Test func listsOpenShortestFirstWithUnknownTimesLast() throws {
    let store = try LocalStore.inMemory()
    try store.upsert([
        story("long", minutes: 20, savedAt: 4),
        story("linkOnly", minutes: 1, savedAt: 5, status: .webOnly),
        story("short", minutes: 2, savedAt: 1),
        story("video", minutes: 9, savedAt: 2, status: .webOnly, kind: .video),
        story("alsoTwo", minutes: 2, savedAt: 3),
    ])
    let shown = try store.items(ItemFilter(location: .inbox)).map(\.id)
    // Equal times keep newest first; a link-only page has no real time, so it goes last.
    #expect(shown == ["alsoTwo", "short", "video", "long", "linkOnly"])
}

@Test func anotherOrderIsAChoiceAndASearchCanNameItsOwn() throws {
    let store = try LocalStore.inMemory()
    try store.upsert([story("old", minutes: 2, savedAt: 1), story("new", minutes: 30, savedAt: 9)])
    var filter = ItemFilter(location: .inbox)
    filter.sort = .newest
    #expect(try store.items(filter).map(\.id) == ["new", "old"])
    filter.query = "shortest"
    #expect(try store.items(filter).map(\.id) == ["old", "new"])
}

@Test func aFilterSavedBeforeListsHadAnOrderOpensShortestFirst() throws {
    let saved = #"{"location":"inbox","range":"any","favoritesOnly":false}"#
    let filter = try JSONDecoder().decode(ItemFilter.self, from: Data(saved.utf8))
    #expect(filter.sort == .shortest)
    var newest = ItemFilter(location: .feed)
    newest.sort = .newest
    let roundTrip = try JSONDecoder().decode(ItemFilter.self, from: JSONEncoder().encode(newest))
    #expect(roundTrip.sort == .newest)
}

@Test func aSearchCanNameTheLibrary() {
    let parsed = QueryParser.parse("in library", vocabulary: SearchVocabulary())
    #expect(parsed.scope == .tab(.inbox))
}

@Test func aStorysPictureSyncsAndListsCarryIt() throws {
    let response = try JSONCoding.decoder.decode(ChangesResponse.self, from: fixtureData("changes"))
    let withPicture = try #require(response.items.first)
    #expect(withPicture.imageURL == URL(string: "https://example.com/lead.jpg"))
    #expect(response.items.dropFirst().allSatisfy { $0.imageURL == nil })
    let store = try LocalStore.inMemory()
    try store.upsert(response.items)
    let listed = try store.items(ItemFilter(location: withPicture.location)).first { $0.id == withPicture.id }
    #expect(listed?.imageUrl == "https://example.com/lead.jpg")
}
