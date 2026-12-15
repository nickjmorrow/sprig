import Foundation
import GRDB

/// A handful of families the topics are shown in, so the list reads at a glance instead of as one long row.
public enum TopicGroup: String, CaseIterable, Sendable {
    case techAndWork, ideas, life, makingAndPlay, more

    public var title: String {
        switch self {
        case .techAndWork: "Tech & work"
        case .ideas: "Ideas"
        case .life: "Life"
        case .makingAndPlay: "Making & play"
        case .more: "More"
        }
    }

    public var systemImage: String {
        switch self {
        case .techAndWork: "cpu"
        case .ideas: "lightbulb"
        case .life: "leaf"
        case .makingAndPlay: "paintpalette"
        case .more: "ellipsis.circle"
        }
    }

    private static let members: [String: TopicGroup] = [
        "AI": .techAndWork, "Engineering": .techAndWork, "Career": .techAndWork,
        "Philosophy": .ideas, "Science": .ideas, "Culture": .ideas, "News": .ideas,
        "Body & health": .life, "Money": .life, "Cooking & baking": .life,
        "Art & craft": .makingAndPlay, "Games & streaming": .makingAndPlay,
    ]

    /// A topic he adds later, and the tagger's "Other", land in More.
    public static func of(_ topic: String) -> TopicGroup { members[topic] ?? .more }

    /// The topics in groups, in the groups' order, each keeping the order of `topics`. Empty groups are left out.
    public static func grouped(_ topics: [String]) -> [(group: TopicGroup, topics: [String])] {
        allCases.compactMap { group in
            let inGroup = topics.filter { of($0) == group }
            return inGroup.isEmpty ? nil : (group, inGroup)
        }
    }
}

public extension LocalStore {
    /// How many stories each topic holds in the filter's tab, whatever else the bar or the search picks, so the chips
    /// keep their counts and their places as he filters.
    func topicCounts(_ filter: ItemFilter) throws -> [String: Int] {
        let items = try db.read { try Self.fetchItems($0, ItemFilter(location: filter.location)) }
        return items.reduce(into: [:]) { counts, item in
            for topic in item.topics { counts[topic, default: 0] += 1 }
        }
    }
}
