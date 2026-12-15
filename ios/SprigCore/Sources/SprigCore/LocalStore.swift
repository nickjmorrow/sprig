import Foundation
import GRDB

public struct PendingPatch: Codable, Sendable, FetchableRecord, MutablePersistableRecord {
    public var id: Int64?
    public var itemId: String
    public var changes: PatchChanges
    public var at: Date

    public static let databaseTableName = "pendingPatch"

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct PendingShare: Codable, Sendable, FetchableRecord, MutablePersistableRecord {
    public var id: Int64?
    public var url: String
    public var createdAt: Date

    public static let databaseTableName = "pendingShare"

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

/// The phone's copy of everything, plus changes and shares waiting to reach the server.
public final class LocalStore: Sendable {
    public let db: any DatabaseWriter

    public init(db: any DatabaseWriter) throws {
        self.db = db
        try Self.migrator.migrate(db)
    }

    public static func inMemory() throws -> LocalStore {
        try LocalStore(db: DatabaseQueue())
    }

    /// The database in the App Group container, so the share extension can queue links in it.
    public static func shared() throws -> LocalStore {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try onDisk(at: container.appending(path: "sprig.sqlite"))
    }

    /// WAL with a busy timeout, so the app and the share extension can write the same file. The path is decoded:
    /// `path()` alone percent-encodes it, and "Application%20Support" is a folder that doesn't exist.
    public static func onDisk(at url: URL) throws -> LocalStore {
        var configuration = Configuration()
        configuration.busyMode = .timeout(5)
        return try LocalStore(db: DatabasePool(path: url.path(percentEncoded: false), configuration: configuration))
    }

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "item") { t in
                t.primaryKey("id", .text)
                t.column("url", .text).notNull()
                t.column("kind", .text).notNull()
                t.column("location", .text).notNull().indexed()
                t.column("status", .text).notNull()
                t.column("title", .text)
                t.column("author", .text)
                t.column("site", .text)
                t.column("publishedAt", .text)
                t.column("savedAt", .datetime).notNull()
                t.column("excerpt", .text).notNull()
                t.column("contentHtml", .text).notNull()
                t.column("wordCount", .integer).notNull()
                t.column("minutes", .integer).notNull()
                t.column("topics", .jsonText).notNull()
                t.column("topicsSource", .text).notNull()
                t.column("favorite", .boolean).notNull()
                t.column("progress", .double).notNull()
                t.column("feedId", .text)
                t.column("deleted", .boolean).notNull()
                t.column("seq", .integer).notNull()
            }
            try db.create(table: "pendingPatch") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("itemId", .text).notNull()
                t.column("changes", .jsonText).notNull()
                t.column("at", .datetime).notNull()
            }
            try db.create(table: "pendingShare") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("url", .text).notNull()
                t.column("createdAt", .datetime).notNull()
            }
            try db.create(table: "kv") { t in
                t.primaryKey("key", .text)
                t.column("value", .text).notNull()
            }
        }
        migrator.registerMigration("v2-snooze") { db in
            try db.alter(table: "item") { t in t.add(column: "snoozedUntil", .datetime) }
        }
        migrator.registerMigration("v3-image") { db in
            try db.alter(table: "item") { t in t.add(column: "imageUrl", .text) }
        }
        return migrator
    }

    // MARK: Items

    /// Every column but the article body, which lists never show and which is most of the bytes.
    private static var listColumns: [any SQLSelectable] {
        [
            "id", "url", "kind", "location", "status", "title", "author", "site", "publishedAt", "savedAt", "excerpt",
            "wordCount", "minutes", "topics", "topicsSource", "favorite", "progress", "feedId", "deleted", "seq",
            "snoozedUntil", "imageUrl",
        ].map { Column($0) } + [SQL("'' AS contentHtml")]
    }

    /// The list for a filter. Where the bar's time range alone would empty it (a saved "Under 5" with Videos on, when
    /// no video runs that short), every length shows instead; `isRangeWidened` says so for the bar to tell him.
    static func fetchItems(_ db: Database, _ filter: ItemFilter, now: Date = Date()) throws -> [Item] {
        let exact = try fetchExactly(db, filter, now: now)
        guard exact.isEmpty, filter.range != .any else { return exact }
        var anyLength = filter
        anyLength.range = .any
        return try fetchExactly(db, anyLength, now: now)
    }

    private static func fetchExactly(_ db: Database, _ filter: ItemFilter, now: Date) throws -> [Item] {
        let parsed = QueryParser.parse(filter.query, vocabulary: try vocabulary(db), now: now)
        var request = Item.select(listColumns).filter(Column("deleted") == false).order(Column("savedAt").desc)
        // The search can name another tab, or all of them.
        var location: Location? = filter.location
        if let scope = parsed.scope {
            if case let .tab(named) = scope { location = named } else { location = nil }
        }
        if let location { request = request.filter(Column("location") == location.rawValue) }
        // A feed post Sprig couldn't read is only a link; it stays out of the way. Saved ones still show.
        let isReadable = [Status.ready.rawValue, Status.pending.rawValue].contains(Column("status"))
        request = request.filter(Column("location") != Location.feed.rawValue || isReadable)
        if filter.favoritesOnly {
            request = request.filter(Column("favorite") == true)
        }
        // Where the search says a length or a kind outright, it wins over the bar's setting for the same thing.
        var bar = filter
        if parsed.setsLength { bar.range = .any }
        if !parsed.kinds.isEmpty { bar.kind = nil }
        let passes = { (item: Item) in bar.passesBar(item) && parsed.matches(item) }
        guard !parsed.terms.isEmpty || !parsed.excludedTerms.isEmpty else {
            return parsed.sorted(try request.fetchAll(db).filter(passes), otherwise: filter.sort)
        }
        // While searching, a list item's excerpt is the passage that matched, for the row to show.
        let matches = try Search.matches(db, location: location, terms: parsed.terms, excluded: parsed.excludedTerms)
        let found = try request.filter(keys: Array(matches.keys)).fetchAll(db).filter(passes).map { item in
            var item = item
            if !parsed.terms.isEmpty { item.excerpt = (matches[item.id] ?? nil) ?? "" }
            return item
        }
        return parsed.sorted(found, otherwise: filter.sort)
    }

    /// The topics, sites and authors a search can name.
    static func vocabulary(_ db: Database) throws -> SearchVocabulary {
        let topics = try String.fetchOne(db, sql: "SELECT value FROM kv WHERE key = 'topics'")
            .flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) } ?? []
        let sites = try String.fetchAll(db, sql: "SELECT DISTINCT site FROM item WHERE deleted = 0 AND site IS NOT NULL")
        let authors = try String.fetchAll(db, sql: "SELECT DISTINCT author FROM item WHERE deleted = 0 AND author IS NOT NULL")
        return SearchVocabulary(topics: topics, sites: sites, authors: authors)
    }

    /// What a typed search means against this library, for showing as chips.
    public func parse(_ query: String) throws -> ParsedQuery {
        try db.read { QueryParser.parse(query, vocabulary: try Self.vocabulary($0)) }
    }

    public func items(_ filter: ItemFilter) throws -> [Item] {
        try db.read { try Self.fetchItems($0, filter) }
    }

    /// True when the time range would empty this list, so it shows every length instead.
    public func isRangeWidened(_ filter: ItemFilter) throws -> Bool {
        guard filter.range != .any else { return false }
        var anyLength = filter
        anyLength.range = .any
        return try db.read { db in
            try Self.fetchExactly(db, filter, now: Date()).isEmpty && !Self.fetchExactly(db, anyLength, now: Date()).isEmpty
        }
    }

    public func observe(_ filter: ItemFilter) -> AsyncValueObservation<[Item]> {
        ValueObservation.tracking { try Self.fetchItems($0, filter) }.values(in: db)
    }

    public func item(id: String) throws -> Item? {
        try db.read { try Item.fetchOne($0, key: id) }
    }

    public func upsert(_ items: [Item]) throws {
        try db.write { db in
            for item in items { try item.upsert(db) }
        }
    }

    public func delete(ids: [String]) throws {
        try db.write { db in _ = try Item.deleteAll(db, keys: ids) }
    }

    public func replaceAll(with items: [Item]) throws {
        try db.write { db in
            _ = try Item.deleteAll(db)
            for item in items { try item.insert(db) }
        }
    }

    // MARK: Sync bookkeeping

    func value<T: Codable>(_ key: String, as _: T.Type) throws -> T? {
        try db.read { db in
            guard let text = try String.fetchOne(db, sql: "SELECT value FROM kv WHERE key = ?", arguments: [key]) else { return nil }
            return try JSONDecoder().decode(T.self, from: Data(text.utf8))
        }
    }

    func setValue<T: Codable>(_ value: T, for key: String) throws {
        let text = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
        try db.write { db in
            try db.execute(sql: "INSERT OR REPLACE INTO kv (key, value) VALUES (?, ?)", arguments: [key, text])
        }
    }

    public func lastSeq() throws -> Int { try value("lastSeq", as: Int.self) ?? 0 }
    public func setLastSeq(_ seq: Int) throws { try setValue(seq, for: "lastSeq") }
    public func topics() throws -> [String] { try value("topics", as: [String].self) ?? [] }
    public func setTopics(_ topics: [String]) throws { try setValue(topics, for: "topics") }
    public func feeds() throws -> [Feed] { try value("feeds", as: [Feed].self) ?? [] }
    public func setFeeds(_ feeds: [Feed]) throws { try setValue(feeds, for: "feeds") }

    // MARK: Queues

    /// Applies the change locally right away and remembers to send it.
    public func change(_ itemID: String, _ changes: PatchChanges, at: Date = Date()) throws {
        try db.write { db in
            guard var item = try Item.fetchOne(db, key: itemID) else { return }
            changes.apply(to: &item)
            try item.update(db)
            var patch = PendingPatch(itemId: itemID, changes: changes, at: at)
            try patch.insert(db)
        }
    }

    public func pendingPatches() throws -> [PendingPatch] {
        try db.read { try PendingPatch.order(Column("id")).fetchAll($0) }
    }

    public func removePatch(_ patch: PendingPatch) throws {
        _ = try db.write { try PendingPatch.deleteOne($0, key: patch.id) }
    }

    @discardableResult
    public func enqueueShare(url: URL) throws -> PendingShare {
        try db.write { db in
            var share = PendingShare(url: url.absoluteString, createdAt: Date())
            try share.insert(db)
            return share
        }
    }

    public func pendingShares() throws -> [PendingShare] {
        try db.read { try PendingShare.order(Column("id")).fetchAll($0) }
    }

    public func removeShare(_ share: PendingShare) throws {
        _ = try db.write { try PendingShare.deleteOne($0, key: share.id) }
    }
}
