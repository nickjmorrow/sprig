import Foundation

/// What a typed search means: the parts Sprig recognised (a kind, a length, a topic, a source,
/// a date, a reading state, a tab, an order) and the words left over to look for in the text.
public struct ParsedQuery: Equatable, Sendable {
    public enum Progress: Sendable { case unread, started, finished }
    public enum Scope: Equatable, Sendable { case tab(Location), everywhere }
    public enum Sort: String, Codable, CaseIterable, Sendable {
        case shortest, newest, longest, oldest

        public var label: String {
            switch self {
            case .shortest: "Shortest first"
            case .newest: "Newest first"
            case .longest: "Longest first"
            case .oldest: "Oldest first"
            }
        }
    }

    /// One recognised part, shown under the search field. Its range is where it sits in the
    /// typed text, counted in characters, so removing the chip removes those words.
    public struct Chip: Equatable, Sendable, Identifiable {
        public var label: String
        public var start: Int
        public var end: Int
        /// Loose words to look for, as opposed to something Sprig recognised.
        public var isText = false
        public var id: Int { start }

        public func removed(from query: String) -> String {
            let characters = Array(query)
            guard start <= end, end <= characters.count else { return query }
            let rest = String(characters[..<start]) + " " + String(characters[end...])
            return rest.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
    }

    public var kinds: Set<Kind> = []
    public var excludedKinds: Set<Kind> = []
    public var minMinutes: Int?
    public var maxMinutes: Int?
    public var topics: [String] = []
    public var excludedTopics: [String] = []
    /// A story passes when its site or its author is one of these.
    public var sites: Set<String> = []
    public var authors: Set<String> = []
    public var excludedSites: Set<String> = []
    public var excludedAuthors: Set<String> = []
    public var savedFrom: Date?
    public var savedBefore: Date?
    public var progress: Progress?
    public var favoritesOnly = false
    public var scope: Scope?
    public var sort: Sort?
    /// Each must appear in the story's text; a quoted phrase is one term.
    public var terms: [String] = []
    public var excludedTerms: [String] = []
    public var chips: [Chip] = []

    public init() {}

    public var setsLength: Bool { minMinutes != nil || maxMinutes != nil }
    /// Something other than plain words was recognised, so it's worth showing what.
    public var hasRules: Bool { chips.contains { !$0.isText } }

    /// Everything but the text terms and the tab, which the store checks itself.
    public func matches(_ item: Item) -> Bool {
        if !kinds.isEmpty && !kinds.contains(item.kind) { return false }
        if excludedKinds.contains(item.kind) { return false }
        if let minMinutes, item.minutes < minMinutes { return false }
        if let maxMinutes, item.minutes > maxMinutes { return false }
        if !topics.allSatisfy({ item.topics.contains($0) }) { return false }
        if excludedTopics.contains(where: { item.topics.contains($0) }) { return false }
        let fromSite = item.site.map { sites.contains($0) } ?? false
        let byAuthor = item.author.map { authors.contains($0) } ?? false
        if !(sites.isEmpty && authors.isEmpty) && !fromSite && !byAuthor { return false }
        if item.site.map({ excludedSites.contains($0) }) ?? false { return false }
        if item.author.map({ excludedAuthors.contains($0) }) ?? false { return false }
        if let savedFrom, item.savedAt < savedFrom { return false }
        if let savedBefore, item.savedAt >= savedBefore { return false }
        if favoritesOnly && !item.favorite { return false }
        switch progress {
        case .unread: return item.progress < WidgetPicks.startedProgress
        case .started: return item.progress >= WidgetPicks.startedProgress && !item.isFinished
        case .finished: return item.isFinished
        case nil: return true
        }
    }

    /// The search's own order if it names one, else the list's. By length, stories whose time isn't known go last, and
    /// equal times keep the store's order (newest first).
    public func sorted(_ items: [Item], otherwise listSort: Sort? = nil) -> [Item] {
        switch sort ?? listSort {
        case .newest, nil: items // the store's own order
        case .oldest: items.reversed()
        case .longest: Self.byLength(items, longestFirst: true)
        case .shortest: Self.byLength(items, longestFirst: false)
        }
    }

    private static func byLength(_ items: [Item], longestFirst: Bool) -> [Item] {
        let known = items.enumerated().filter { $0.element.knownMinutes != nil }.sorted { a, b in
            let (x, y) = (a.element.minutes, b.element.minutes)
            return x == y ? a.offset < b.offset : (longestFirst ? x > y : x < y)
        }
        return known.map(\.element) + items.filter { $0.knownMinutes == nil }
    }
}

/// The names a search can refer to, read from the library.
public struct SearchVocabulary: Sendable {
    public var topics: [String]
    public var sites: [String]
    public var authors: [String]

    public init(topics: [String] = [], sites: [String] = [], authors: [String] = []) {
        self.topics = topics
        self.sites = sites
        self.authors = authors
    }
}

/// Reads a search the way it was meant, with rules and word lists only: "videos around 20 minutes
/// about using LLMs" is the kind video, 15 to 25 minutes, and the words "using" and "LLMs".
/// A word in quotes is always text, never a rule.
public enum QueryParser {
    public static func parse(
        _ query: String, vocabulary: SearchVocabulary = SearchVocabulary(), now: Date = Date(), calendar: Calendar = .current
    ) -> ParsedQuery {
        var reader = QueryReader(tokens: tokens(in: query), vocabulary: vocabulary, now: now, calendar: calendar)
        return reader.read()
    }

    struct Token {
        /// As typed, without quotes.
        var text: String
        /// Lowercased, without the punctuation that ends a clause.
        var word: String
        var isQuoted: Bool
        var start: Int
        var end: Int
    }

    private static let clausePunctuation = CharacterSet(charactersIn: ",;?!")

    static func tokens(in query: String) -> [Token] {
        let characters = Array(query)
        var tokens: [Token] = []
        var index = 0
        while index < characters.count {
            if characters[index].isWhitespace {
                index += 1
            } else if isQuote(characters[index]) {
                let close = characters[(index + 1)...].firstIndex(where: isQuote) ?? characters.count
                let text = String(characters[(index + 1)..<close])
                let end = min(close + 1, characters.count)
                if !text.trimmingCharacters(in: .whitespaces).isEmpty {
                    tokens.append(Token(text: text, word: text.lowercased(), isQuoted: true, start: index, end: end))
                }
                index = end
            } else {
                var end = index
                while end < characters.count, !characters[end].isWhitespace, !isQuote(characters[end]) { end += 1 }
                var start = index
                // "-word" is "not word": the dash becomes a token of its own.
                if characters[start] == "-", end - start > 1, characters[start + 1].isLetter || characters[start + 1] == "@" {
                    tokens.append(Token(text: "-", word: "-", isQuoted: false, start: start, end: start + 1))
                    start += 1
                }
                let text = String(characters[start..<end])
                var word = text.lowercased().trimmingCharacters(in: clausePunctuation)
                if word.hasSuffix("."), !word.dropLast().contains(".") { word.removeLast() }
                tokens.append(Token(text: text, word: word, isQuoted: false, start: start, end: end))
                index = end
            }
        }
        return tokens
    }

    private static func isQuote(_ character: Character) -> Bool {
        character == "\"" || character == "“" || character == "”"
    }
}

/// What one recognised phrase stands for.
private enum Meaning {
    case kind(Kind)
    case topic(String)
    case source(sites: Set<String>, authors: Set<String>)
    case minutes(min: Int?, max: Int?)
    case saved(from: Date?, before: Date?)
    case progress(ParsedQuery.Progress)
    case favorites
    case scope(ParsedQuery.Scope)
    case sort(ParsedQuery.Sort)
}

private struct Match {
    var count: Int
    var label: String
    var meaning: Meaning
}

private enum Comparison { case around, under, atMost, over, atLeast }

private struct QueryReader {
    let tokens: [QueryParser.Token]
    let vocabulary: SearchVocabulary
    let now: Date
    let calendar: Calendar
    var result = ParsedQuery()
    /// The token whose text chip is still open, so the next loose word joins it.
    var lastTextToken: Int?

    // MARK: Word lists

    static let stopwords: Set<String> = [
        "a", "an", "the", "of", "for", "and", "or", "to", "that", "which", "are", "is", "with", "me", "my", "i",
        "show", "find", "give", "some", "any", "stuff", "things", "thing", "something", "anything", "items", "item",
        "stories", "story", "ones", "about", "on", "in", "from", "by", "via", "saved", "added", "read", "reads",
        "containing", "contains", "mentioning", "mentions", "lasting", "it", "not", "no", "without", "-",
    ]
    static let negations: Set<String> = ["not", "no", "without", "except", "excluding", "minus", "-"]
    static let kinds: [String: Kind] = [
        "video": .video, "videos": .video, "talk": .video, "talks": .video, "lecture": .video, "lectures": .video,
        "article": .article, "articles": .article, "essay": .article, "essays": .article, "blog": .article, "blogs": .article,
        "post": .article, "posts": .article,
        "tweet": .tweet, "tweets": .tweet, "thread": .tweet, "threads": .tweet, "twitter": .tweet,
        "pdf": .pdf, "pdfs": .pdf, "paper": .pdf, "papers": .pdf,
    ]
    static let kindLabels: [Kind: String] = [.video: "Videos", .article: "Articles", .tweet: "X posts", .pdf: "PDFs"]
    static let minuteUnits: Set<String> = ["m", "min", "mins", "minute", "minutes"]
    static let hourUnits: Set<String> = ["h", "hr", "hrs", "hour", "hours"]
    static let numberWords: [String: Double] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
        "nine": 9, "ten": 10, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "forty-five": 45, "sixty": 60, "ninety": 90,
    ]
    static let comparisons: [([String], Comparison)] = [
        (["no", "more", "than"], .atMost), (["no", "longer", "than"], .atMost), (["no", "less", "than"], .atLeast),
        (["less", "than"], .under), (["shorter", "than"], .under), (["fewer", "than"], .under),
        (["at", "most"], .atMost), (["up", "to"], .atMost),
        (["more", "than"], .over), (["longer", "than"], .over), (["at", "least"], .atLeast),
        (["under"], .under), (["below"], .under), (["within"], .atMost), (["max"], .atMost), (["maximum"], .atMost),
        (["over"], .over), (["above"], .over), (["min"], .atLeast), (["minimum"], .atLeast),
        (["around"], .around), (["about"], .around), (["roughly"], .around), (["approximately"], .around), (["approx"], .around),
    ]
    static let lengthSuffixes: [([String], Comparison)] = [
        (["or", "less"], .atMost), (["or", "under"], .atMost), (["or", "shorter"], .atMost), (["or", "fewer"], .atMost),
        (["at", "most"], .atMost), (["max"], .atMost), (["tops"], .atMost),
        (["or", "more"], .atLeast), (["or", "longer"], .atLeast), (["or", "over"], .atLeast), (["at", "least"], .atLeast),
        (["plus"], .atLeast), (["minimum"], .atLeast),
    ]
    static let lengthFillers: Set<String> = ["long", "read", "reads", "watch", "watches"]
    /// Words a length adjective can describe: "short videos", "a long read".
    static let lengthNouns: Set<String> = ["read", "reads", "watch", "one", "ones", "thing", "things", "stuff", "item", "items", "story", "stories"]
    static let lengthAdjectives: [String: (min: Int?, max: Int?, label: String)] = [
        "short": (nil, 5, "Up to 5 min"), "quick": (nil, 5, "Up to 5 min"), "brief": (nil, 5, "Up to 5 min"),
        "medium": (5, 15, "5–15 min"),
        "long": (30, nil, "At least 30 min"), "lengthy": (30, nil, "At least 30 min"), "longform": (30, nil, "At least 30 min"),
        "long-form": (30, nil, "At least 30 min"),
    ]
    static let adjectiveReach = 3
    static let months = [
        "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december",
    ]
    static let shortDays = 14 // "recent"
    static let periodUnits: [String: Calendar.Component] = [
        "day": .day, "days": .day, "week": .weekOfYear, "weeks": .weekOfYear, "month": .month, "months": .month, "year": .year, "years": .year,
    ]
    static let progressPhrases: [([String], ParsedQuery.Progress)] = [
        (["not", "read"], .unread), (["not", "started"], .unread), (["haven't", "read"], .unread), (["havent", "read"], .unread),
        (["not", "finished"], .started), (["in", "progress"], .started), (["half", "read"], .started), (["partly", "read"], .started),
        (["already", "read"], .finished), (["i've", "read"], .finished), (["ive", "read"], .finished),
        (["unread"], .unread), (["unstarted"], .unread),
        (["started"], .started), (["unfinished"], .started), (["half-read"], .started),
        (["finished"], .finished), (["completed"], .finished),
    ]
    static let progressLabels: [ParsedQuery.Progress: String] = [.unread: "Unread", .started: "Started", .finished: "Finished"]
    static let favoriteWords: Set<String> = ["starred", "favorites", "favourites", "favorite", "favourite", "faves", "favorited"]
    static let sortPhrases: [([String], ParsedQuery.Sort, String)] = [
        (["most", "recent"], .newest, "Newest first"), (["newest"], .newest, "Newest first"), (["latest"], .newest, "Newest first"),
        (["oldest"], .oldest, "Oldest first"), (["longest"], .longest, "Longest first"),
        (["shortest"], .shortest, "Shortest first"), (["quickest"], .shortest, "Shortest first"),
    ]
    static let tabs: [String: Location] = ["library": .inbox, "inbox": .inbox, "feed": .feed, "archive": .archive]
    static let tabLabels: [Location: String] = [.inbox: "In Library", .feed: "In Feed", .archive: "In Archive"]
    static let everywherePhrases: [[String]] = [["across", "all", "tabs"], ["in", "all", "tabs"], ["all", "tabs"], ["everywhere"], ["anywhere"]]
    static let sourcePrepositions: Set<String> = ["from", "by", "via", "on", "at"]
    static let longestSourceName = 3
    static let shortestTopicAlias = 5

    // MARK: Reading

    mutating func read() -> ParsedQuery {
        var index = 0
        while index < tokens.count {
            if tokens[index].isQuoted {
                addText(at: index, term: tokens[index].text)
                index += 1
            } else if let match = meaning(at: index) {
                apply(match.meaning, isNegated: false)
                addChip(match.label, from: index, count: match.count)
                index += match.count
            } else if let count = negation(at: index) {
                index += count
            } else if Self.stopwords.contains(word(index)) || word(index).isEmpty {
                index += 1
            } else {
                addText(at: index, term: tokens[index].text.trimmingCharacters(in: CharacterSet(charactersIn: ",;")))
                index += 1
            }
        }
        return result
    }

    private func word(_ index: Int) -> String {
        index >= 0 && index < tokens.count && !tokens[index].isQuoted ? tokens[index].word : ""
    }

    private func words(at index: Int, are phrase: [String]) -> Bool {
        phrase.indices.allSatisfy { word(index + $0) == phrase[$0] }
    }

    /// The first rule that reads the words here, most specific first.
    private func meaning(at index: Int) -> Match? {
        scope(at: index) ?? saved(at: index) ?? length(at: index) ?? sort(at: index) ?? progress(at: index)
            ?? favorites(at: index) ?? kind(at: index) ?? topic(at: index) ?? source(at: index)
    }

    /// "not videos", "-twitter", "without AI", or "not kafka" for a plain word. Returns how many tokens it read.
    private mutating func negation(at index: Int) -> Int? {
        guard Self.negations.contains(word(index)), index + 1 < tokens.count else { return nil }
        let next = index + 1
        // A dash only negates the word it is written onto.
        if word(index) == "-", tokens[next].start != tokens[index].end { return nil }
        if !tokens[next].isQuoted, let match = kind(at: next) ?? topic(at: next) ?? source(at: next) {
            apply(match.meaning, isNegated: true)
            addChip("Not " + match.label.lowercasedFirst, from: index, count: match.count + 1)
            return match.count + 1
        }
        if !tokens[next].isQuoted && Self.stopwords.contains(word(next)) { return nil }
        result.excludedTerms.append(tokens[next].text)
        addChip("Not “\(tokens[next].text)”", from: index, count: 2)
        return 2
    }

    private mutating func apply(_ meaning: Meaning, isNegated: Bool) {
        switch meaning {
        case let .kind(kind):
            if isNegated { result.excludedKinds.insert(kind) } else { result.kinds.insert(kind) }
        case let .topic(topic):
            if isNegated { result.excludedTopics.append(topic) } else if !result.topics.contains(topic) { result.topics.append(topic) }
        case let .source(sites, authors):
            if isNegated {
                result.excludedSites.formUnion(sites)
                result.excludedAuthors.formUnion(authors)
            } else {
                result.sites.formUnion(sites)
                result.authors.formUnion(authors)
            }
        case let .minutes(min, max):
            result.minMinutes = min
            result.maxMinutes = max
        case let .saved(from, before):
            result.savedFrom = from
            result.savedBefore = before
        case let .progress(progress): result.progress = progress
        case .favorites: result.favoritesOnly = true
        case let .scope(scope): result.scope = scope
        case let .sort(sort): result.sort = sort
        }
    }

    private mutating func addChip(_ label: String, from index: Int, count: Int) {
        result.chips.append(ParsedQuery.Chip(label: label, start: tokens[index].start, end: tokens[index + count - 1].end))
        lastTextToken = nil
    }

    /// Loose words next to each other share one chip.
    private mutating func addText(at index: Int, term: String) {
        guard !term.isEmpty else { return }
        result.terms.append(term)
        if let last = lastTextToken, last == index - 1, !tokens[index].isQuoted, !tokens[last].isQuoted, var chip = result.chips.popLast() {
            chip.label = "“" + String(chip.label.dropFirst().dropLast()) + " " + term + "”"
            chip.end = tokens[index].end
            result.chips.append(chip)
        } else {
            result.chips.append(ParsedQuery.Chip(label: "“\(term)”", start: tokens[index].start, end: tokens[index].end, isText: true))
        }
        lastTextToken = index
    }

    // MARK: Tab, order, state, kind

    private func scope(at index: Int) -> Match? {
        for phrase in Self.everywherePhrases where words(at: index, are: phrase) {
            return Match(count: phrase.count, label: "Everywhere", meaning: .scope(.everywhere))
        }
        if word(index) == "archived" { return Match(count: 1, label: "In Archive", meaning: .scope(.tab(.archive))) }
        guard ["in", "from"].contains(word(index)) else { return nil }
        let skipped = ["the", "my"].contains(word(index + 1)) ? 1 : 0
        guard let tab = Self.tabs[word(index + 1 + skipped)] else { return nil }
        return Match(count: 2 + skipped, label: Self.tabLabels[tab] ?? "", meaning: .scope(.tab(tab)))
    }

    private func sort(at index: Int) -> Match? {
        for (phrase, sort, label) in Self.sortPhrases where words(at: index, are: phrase) {
            let count = phrase.count + (word(index + phrase.count) == "first" ? 1 : 0)
            return Match(count: count, label: label, meaning: .sort(sort))
        }
        return nil
    }

    private func progress(at index: Int) -> Match? {
        for (phrase, progress) in Self.progressPhrases where words(at: index, are: phrase) {
            return Match(count: phrase.count, label: Self.progressLabels[progress] ?? "", meaning: .progress(progress))
        }
        return nil
    }

    private func favorites(at index: Int) -> Match? {
        Self.favoriteWords.contains(word(index)) ? Match(count: 1, label: "Starred", meaning: .favorites) : nil
    }

    private func kind(at index: Int) -> Match? {
        let first = word(index)
        if ["x", "twitter"].contains(first), ["post", "posts", "thread", "threads"].contains(word(index + 1)) {
            return Match(count: 2, label: "X posts", meaning: .kind(.tweet))
        }
        if first == "blog", ["post", "posts"].contains(word(index + 1)) {
            return Match(count: 2, label: "Articles", meaning: .kind(.article))
        }
        guard let kind = Self.kinds[first] else { return nil }
        return Match(count: 1, label: Self.kindLabels[kind] ?? "", meaning: .kind(kind))
    }

    // MARK: Topics

    private func topic(at index: Int) -> Match? {
        let lead = ["about", "on", "in", "tagged", "topic"].contains(word(index)) ? 1 : 0
        let start = index + lead
        let names = vocabulary.topics + ["Other"]
        for name in names.sorted(by: { $0.count > $1.count }) {
            for spelling in [name, name.replacingOccurrences(of: "&", with: "and")] {
                let phrase = spelling.lowercased().split(separator: " ").map(String.init)
                if !phrase.isEmpty, words(at: start, are: phrase), !(name == "Other" && lead == 0) {
                    return Match(count: lead + phrase.count, label: name, meaning: .topic(name))
                }
            }
        }
        // One half of a two-part topic: "cooking" for "Cooking & baking".
        let single = word(start)
        guard single.count >= Self.shortestTopicAlias else { return nil }
        for name in vocabulary.topics where name.contains("&") {
            let parts = name.lowercased().split(separator: "&").map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.contains(single) { return Match(count: lead + 1, label: name, meaning: .topic(name)) }
        }
        return nil
    }

    // MARK: Sources

    private func source(at index: Int) -> Match? {
        let first = word(index)
        if Self.sourcePrepositions.contains(first) {
            if ["x", "twitter"].contains(word(index + 1)) { return Match(count: 2, label: "X posts", meaning: .kind(.tweet)) }
            for length in stride(from: Self.longestSourceName, through: 1, by: -1) where index + length < tokens.count {
                let name = (1...length).map { tokens[index + $0] }
                if name.contains(where: \.isQuoted) && length > 1 { continue }
                if length == 1, !name[0].isQuoted, Self.stopwords.contains(name[0].word) { continue }
                // "on rails" must not find the author "Ruby on Rails": only "by" and "from" name people.
                let allowsAuthors = ["by", "from"].contains(first)
                if let match = sourceNamed(name.map(\.word), typed: name.map(\.text).joined(separator: " "), allowsAuthors: allowsAuthors) {
                    return Match(count: length + 1, label: match.label, meaning: match.meaning)
                }
            }
            return nil
        }
        // Without "from": only what can't be an ordinary word, a handle or a domain, and YouTube.
        guard first.hasPrefix("@") || first.contains(".") || first == "youtube" else { return nil }
        return sourceNamed([first], typed: tokens[index].text, allowsAuthors: false).map { Match(count: 1, label: $0.label, meaning: $0.meaning) }
    }

    private func sourceNamed(_ name: [String], typed: String, allowsAuthors: Bool) -> (label: String, meaning: Meaning)? {
        let joined = name.joined().replacingOccurrences(of: " ", with: "")
        let sites = Set(vocabulary.sites.filter { Self.siteNames($0).contains(joined) })
        let authors = allowsAuthors ? Set(vocabulary.authors.filter { Self.contains(Self.nameWords($0), run: name.flatMap(Self.nameWords)) }) : []
        guard !sites.isEmpty || !authors.isEmpty else { return nil }
        var label = "From \(typed)"
        if sites.count == 1, authors.isEmpty, let site = sites.first { label = "From \(site)" }
        if authors.count == 1, sites.isEmpty, let author = authors.first { label = "By \(author)" }
        return (label, .source(sites: sites, authors: authors))
    }

    /// What a site can be called: "blog.example.com" is also "example", "blog" and "blog.example"; "@handle" is also "handle".
    private static func siteNames(_ site: String) -> Set<String> {
        let whole = site.lowercased()
        guard !whole.hasPrefix("@") else { return [whole, String(whole.dropFirst())] }
        let labels = whole.split(separator: ".").map(String.init)
        let withoutEnding = labels.dropLast()
        return Set([whole, withoutEnding.joined(separator: "."), withoutEnding.joined()] + withoutEnding).subtracting(["", "www"])
    }

    private static func nameWords(_ name: String) -> [String] {
        name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    private static func contains(_ words: [String], run: [String]) -> Bool {
        guard !run.isEmpty, run.count <= words.count else { return false }
        return (0...(words.count - run.count)).contains { Array(words[$0..<($0 + run.count)]) == run }
    }

    // MARK: Length

    private func length(at index: Int) -> Match? {
        if let adjective = lengthAdjective(at: index) { return adjective }
        var comparison: Comparison?
        var cursor = index
        if word(cursor) == "between" { cursor += 1 }
        for (phrase, found) in Self.comparisons where words(at: cursor, are: phrase) {
            comparison = found
            cursor += phrase.count
            break
        }
        // Signs written onto the number: "~20", "<10", ">=30", "20+", "20ish".
        var first = word(cursor)
        for (sign, found) in [("<=", Comparison.atMost), (">=", .atLeast), ("<", .under), (">", .over), ("~", .around)] where first.hasPrefix(sign) {
            comparison = found
            first.removeFirst(sign.count)
            break
        }
        if first.isEmpty, comparison != nil {
            cursor += 1
            first = word(cursor)
        }
        if let range = minuteRange(at: cursor, first: first) {
            let label = Self.rangeLabel(range.low, range.high)
            return Match(count: cursor - index + range.count, label: label, meaning: .minutes(min: range.low, max: range.high))
        }
        guard word(index) != "between" else { return nil }
        // After "under" or "over" a bare number is minutes; after "about" it could be anything.
        let allowsBareNumber = comparison != nil && comparison != .around
        guard let found = amount(at: cursor, first: first, allowsBareNumber: allowsBareNumber) else { return nil }
        if found.isAtLeast { comparison = .atLeast }
        cursor += found.count
        for (phrase, found) in Self.lengthSuffixes where words(at: cursor, are: phrase) {
            comparison = found
            cursor += phrase.count
            break
        }
        if Self.lengthFillers.contains(word(cursor)) { cursor += 1 }
        let (low, high, label) = Self.bounds(for: max(1, found.minutes), comparison ?? .around)
        return Match(count: cursor - index, label: label, meaning: .minutes(min: low, max: high))
    }

    /// "short videos", "a long read", or the adjective as the last word; elsewhere it's just a word ("long covid symptoms").
    private func lengthAdjective(at index: Int) -> Match? {
        guard let adjective = Self.lengthAdjectives[word(index)] else { return nil }
        let next = word(index + 1)
        // The thing described may come a word or two later: "short AI videos".
        let describesSomething = (1...Self.adjectiveReach).contains { Self.kinds[word(index + $0)] != nil || Self.lengthNouns.contains(word(index + $0)) }
        guard describesSomething || index == tokens.count - 1 else { return nil }
        let count = Self.lengthNouns.contains(next) ? 2 : 1
        return Match(count: count, label: adjective.label, meaning: .minutes(min: adjective.min, max: adjective.max))
    }

    private struct Amount {
        var minutes: Int
        var count: Int
        var isAtLeast = false
    }

    /// "20 minutes", "20min", "20-minute", "1.5 hours", "1h30m", "an hour and a half", "half an hour", "two hours".
    private func amount(at index: Int, first: String, allowsBareNumber: Bool) -> Amount? {
        if first == "half", ["a", "an"].contains(word(index + 1)), Self.hourUnits.contains(word(index + 2)) { return Amount(minutes: 30, count: 3) }
        if first == "half", Self.hourUnits.contains(word(index + 1)) { return Amount(minutes: 30, count: 2) }
        if let compound = first.wholeMatch(of: /(\d+)h(?:rs?|ours?)?(\d+)(?:m|mins?|minutes?)?/), let hours = Int(compound.1), let minutes = Int(compound.2) {
            return Amount(minutes: hours * 60 + minutes, count: 1)
        }
        var amount = Amount(minutes: 0, count: 1)
        var number = first
        if number.hasSuffix("+") {
            amount.isAtLeast = true
            number.removeLast()
        }
        if let attached = number.wholeMatch(of: /(\d+(?:\.\d+)?)(-?ish)?(\+)?-?([a-z]+)(\+)?/), Self.isUnit(String(attached.4)), let value = Double(attached.1) {
            amount.minutes = Self.minutes(value, unit: String(attached.4))
            amount.isAtLeast = amount.isAtLeast || attached.3 != nil || attached.5 != nil
            return withHalfOrMinutes(amount, at: index, unit: String(attached.4))
        }
        if number.hasSuffix("ish") { // "20ish" is "around 20", which is what a bare length means anyway
            number.removeLast(3)
            if number.hasSuffix("-") { number.removeLast() }
        }
        guard let value = Double(number) ?? Self.numberWords[number] else { return nil }
        var unit = word(index + 1)
        if unit.hasSuffix("+"), Self.isUnit(String(unit.dropLast())) {
            amount.isAtLeast = true
            unit.removeLast()
        }
        guard Self.isUnit(unit) else {
            guard allowsBareNumber, Double(number) != nil else { return nil }
            amount.minutes = Int(value.rounded())
            return amount
        }
        amount.minutes = Self.minutes(value, unit: unit)
        amount.count = 2
        return withHalfOrMinutes(amount, at: index, unit: unit)
    }

    /// After hours: "and a half", or minutes ("1 hour 30 minutes").
    private func withHalfOrMinutes(_ amount: Amount, at index: Int, unit: String) -> Amount {
        guard Self.hourUnits.contains(unit) else { return amount }
        var amount = amount
        var next = index + amount.count
        if words(at: next, are: ["and", "a", "half"]) {
            amount.minutes += 30
            amount.count += 3
            return amount
        }
        if word(next) == "and" { next += 1 }
        if let minutes = Int(word(next)), Self.minuteUnits.contains(word(next + 1)) {
            amount.minutes += minutes
            amount.count = next + 2 - index
        }
        return amount
    }

    /// "10-20 min", "10–20min", "10 to 20 minutes", "between 10 and 20 minutes".
    private func minuteRange(at index: Int, first: String) -> (low: Int, high: Int, count: Int)? {
        if let attached = first.wholeMatch(of: /(\d+)[-–](\d+)([a-z]*)/), let low = Int(attached.1), let high = Int(attached.2) {
            let unit = attached.3.isEmpty ? word(index + 1) : String(attached.3)
            guard Self.isUnit(unit), low <= high else { return nil }
            return (Self.minutes(Double(low), unit: unit), Self.minutes(Double(high), unit: unit), attached.3.isEmpty ? 2 : 1)
        }
        guard let low = Int(first), ["to", "and", "-", "–"].contains(word(index + 1)), let high = Int(word(index + 2)) else { return nil }
        let unit = word(index + 3)
        guard Self.isUnit(unit), low <= high else { return nil }
        return (Self.minutes(Double(low), unit: unit), Self.minutes(Double(high), unit: unit), 4)
    }

    private static func isUnit(_ word: String) -> Bool { minuteUnits.contains(word) || hourUnits.contains(word) }

    private static func minutes(_ value: Double, unit: String) -> Int {
        Int((hourUnits.contains(unit) ? value * 60 : value).rounded())
    }

    private static let aroundSpread = 0.25 // "around 20 minutes" is 15 to 25

    private static func bounds(for minutes: Int, _ comparison: Comparison) -> (Int?, Int?, String) {
        switch comparison {
        case .around:
            let low = Int((Double(minutes) * (1 - aroundSpread)).rounded())
            let high = Int((Double(minutes) * (1 + aroundSpread)).rounded())
            return (low, high, rangeLabel(low, high))
        case .under: return (nil, minutes - 1, "Under \(spoken(minutes))")
        case .atMost: return (nil, minutes, "Up to \(spoken(minutes))")
        case .over: return (minutes + 1, nil, "Over \(spoken(minutes))")
        case .atLeast: return (minutes, nil, "At least \(spoken(minutes))")
        }
    }

    private static func rangeLabel(_ low: Int, _ high: Int) -> String {
        high < 60 ? "\(low)–\(high) min" : "\(spoken(low)) – \(spoken(high))"
    }

    private static func spoken(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(minutes % 60) min"
    }

    // MARK: Saved dates

    private enum Edge { case during, since, before, after }

    /// "today", "saved last week", "from October", "since March 2026", "in the past 3 days", "before 2026".
    private func saved(at index: Int) -> Match? {
        var cursor = index
        var isAnnounced = false // "saved" or a preposition came first, so a bare month or year is a date
        if ["saved", "added", "shared"].contains(word(cursor)) {
            isAnnounced = true
            cursor += 1
        }
        var edge = Edge.during
        if let named = ["since": Edge.since, "before": .before, "after": .after, "from": .during, "in": .during, "during": .during][word(cursor)] {
            edge = named
            isAnnounced = true
            cursor += 1
        }
        if word(cursor) == "the" { cursor += 1 }
        guard let found = period(at: cursor, isAnnounced: isAnnounced) else { return nil }
        let count = cursor - index + found.count
        switch edge {
        case .during: return Match(count: count, label: "Saved \(found.label)", meaning: .saved(from: found.start, before: found.end))
        case .since: return Match(count: count, label: "Saved since \(found.name)", meaning: .saved(from: found.start, before: nil))
        case .before: return Match(count: count, label: "Saved before \(found.name)", meaning: .saved(from: nil, before: found.start))
        case .after: return Match(count: count, label: "Saved after \(found.name)", meaning: .saved(from: found.end, before: nil))
        }
    }

    private struct Period {
        var start: Date
        var end: Date
        var count: Int
        /// As it reads after "Saved": "today", "last week", "in October".
        var label: String
        /// As it reads after "since": "today", "last week", "October".
        var name: String
    }

    private func period(at index: Int, isAnnounced: Bool) -> Period? {
        let first = word(index)
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int, _ name: String) -> Period? {
            guard let start = calendar.date(byAdding: .day, value: offset, to: today),
                  let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
            return Period(start: start, end: end, count: 1, label: name, name: name)
        }
        if first == "today" { return day(0, "today") }
        if first == "yesterday" { return day(-1, "yesterday") }
        if ["recent", "recently", "lately"].contains(first), let start = calendar.date(byAdding: .day, value: -Self.shortDays, to: today) {
            return Period(start: start, end: .distantFuture, count: 1, label: "recently", name: "recently")
        }
        if ["this", "last", "past"].contains(first) {
            // "last 3 weeks", "past month": counted back from now.
            let number = Int(word(index + 1))
            let unitIndex = index + (number == nil ? 1 : 2)
            guard let unit = Self.periodUnits[word(unitIndex)] else { return nil }
            if number != nil || first == "past", let start = calendar.date(byAdding: unit, value: -(number ?? 1), to: now) {
                let name = "the past " + (number.map { "\($0) " } ?? "") + word(unitIndex)
                return Period(start: start, end: .distantFuture, count: unitIndex - index + 1, label: "in \(name)", name: name)
            }
            // "this week", "last month": the calendar's own week, month or year.
            guard let anchor = calendar.date(byAdding: unit, value: first == "last" ? -1 : 0, to: now),
                  let interval = calendar.dateInterval(of: unit, for: anchor) else { return nil }
            let name = "\(first) \(word(unitIndex))"
            return Period(start: interval.start, end: interval.end, count: 2, label: name, name: name)
        }
        guard isAnnounced else { return nil }
        if let year = Int(first), (2000...2100).contains(year), let start = calendar.date(from: DateComponents(year: year)),
           let interval = calendar.dateInterval(of: .year, for: start) {
            return Period(start: interval.start, end: interval.end, count: 1, label: "in \(year)", name: "\(year)")
        }
        guard let month = Self.months.firstIndex(where: { $0 == first || (first.count == 3 && $0.hasPrefix(first)) }) else { return nil }
        let thisYear = calendar.component(.year, from: now)
        let thisMonth = calendar.component(.month, from: now)
        let named = Int(word(index + 1)).flatMap { (2000...2100).contains($0) ? $0 : nil }
        // Without a year, the last time that month came round.
        let year = named ?? (month + 1 > thisMonth ? thisYear - 1 : thisYear)
        guard let start = calendar.date(from: DateComponents(year: year, month: month + 1)),
              let interval = calendar.dateInterval(of: .month, for: start) else { return nil }
        let name = Self.months[month].capitalized + (named.map { " \($0)" } ?? "")
        return Period(start: interval.start, end: interval.end, count: named == nil ? 1 : 2, label: "in \(name)", name: name)
    }
}

private extension String {
    /// For a label that follows "Not": "Videos" reads "Not videos", but "AI" and "From x.com" keep their capitals only where they are names.
    var lowercasedFirst: String {
        guard let first, dropFirst().first?.isLowercase == true else { return self }
        return first.lowercased() + dropFirst()
    }
}
