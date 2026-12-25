import Foundation

/// A page that was visited, with when and how often.
public struct HistoryEntry: Identifiable, Equatable, Sendable {
    public var url: URL
    public var title: String
    public var visits: Int
    public var last: Date
    public var id: URL { url }

    public init(url: URL, title: String, visits: Int = 1, last: Date) {
        self.url = url
        self.title = title
        self.visits = visits
        self.last = last
    }

    public var displayTitle: String { title.isEmpty ? url.shortAddress : title }
}

/// The history of one profile, in one SQLite file. Each page is listed once, at its last visit.
public actor History {
    private let database: Database?

    /// - Parameter file: Nil keeps nothing: private windows.
    public init(file: URL?) { database = file.flatMap(Self.openOrBegin) }

    private static func openOrBegin(_ file: URL) -> Database? {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let opened = open(file) { return opened }
        // Broken: put aside, and history begins again. Browsing must work in any case.
        let aside = file.appendingPathExtension("broken")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: file, to: aside)
        for ending in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: file.path + ending) }
        return open(file)
    }

    private static func open(_ file: URL) -> Database? {
        guard let database = try? Database(path: file.path) else { return nil }
        do {
            _ = try database.rows("PRAGMA journal_mode = WAL")
            // Deleted pages are overwritten, not only forgotten.
            _ = try database.rows("PRAGMA secure_delete = ON")
            try database.run("PRAGMA synchronous = NORMAL")
            try database.run(
                """
                CREATE TABLE IF NOT EXISTS pages (
                  url TEXT PRIMARY KEY, title TEXT NOT NULL, site TEXT NOT NULL, visits INTEGER NOT NULL, last REAL NOT NULL
                ) WITHOUT ROWID
                """)
            try database.run("CREATE INDEX IF NOT EXISTS pages_last ON pages (last DESC)")
            return database
        } catch {
            return nil
        }
    }

    /// Only pages of the web. Files, empty pages and what an app opens are left out.
    public static func remembers(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "") && url.host()?.isEmpty == false
    }

    // MARK: Writing

    public func visit(_ url: URL, title: String, at time: Date = .now) {
        add([HistoryEntry(url: url, title: title, last: time)])
    }

    /// It sent on to another site at once, so that was no visit. It stays in the list, and one without a visit is not offered.
    public func passed(_ url: URL) {
        try? database?.run("UPDATE pages SET visits = MAX(0, visits - 1) WHERE url = ?", [.text(url.absoluteString)])
    }

    /// Titles arrive after the page.
    public func setTitle(_ title: String, of url: URL) {
        try? database?.run("UPDATE pages SET title = ? WHERE url = ?", [.text(title), .text(url.absoluteString)])
    }

    /// Also for what another browser brings. A page that is known keeps its newer title and adds up its visits.
    /// - Returns: How many pages are new.
    @discardableResult
    public func add(_ entries: [HistoryEntry]) -> Int {
        guard let database else { return 0 }
        let before = count
        try? database.transaction {
            for entry in entries where Self.remembers(entry.url) {
                try database.run(
                    """
                    INSERT INTO pages (url, title, site, visits, last) VALUES (?, ?, ?, ?, ?)
                    ON CONFLICT (url) DO UPDATE SET
                      title = CASE WHEN excluded.title <> '' AND excluded.last >= last THEN excluded.title ELSE title END,
                      visits = visits + excluded.visits, last = MAX(last, excluded.last)
                    """,
                    [
                        .text(entry.url.absoluteString), .text(entry.title), .text(entry.url.siteName),
                        .number(Int64(max(1, entry.visits))), .real(entry.last.timeIntervalSince1970),
                    ])
            }
        }
        return count - before
    }

    public func delete(_ urls: [URL]) {
        try? database?.transaction {
            for url in urls { try database?.run("DELETE FROM pages WHERE url = ?", [.text(url.absoluteString)]) }
        }
        tidy()
    }

    /// - Returns: The pages that were in the list.
    @discardableResult
    public func deleteSite(_ site: String) -> [URL] {
        let pages = entries("WHERE site = ?", [.text(site)]).map(\.url)
        try? database?.run("DELETE FROM pages WHERE site = ?", [.text(site)])
        tidy()
        return pages
    }

    /// - Parameter time: Nil deletes everything.
    public func delete(since time: Date?) {
        if let time {
            try? database?.run("DELETE FROM pages WHERE last >= ?", [.real(time.timeIntervalSince1970)])
        } else {
            try? database?.run("DELETE FROM pages")
        }
        tidy()
    }

    /// The log beside the file would still hold what was deleted.
    private func tidy() { _ = try? database?.rows("PRAGMA wal_checkpoint(TRUNCATE)") }

    // MARK: Reading

    public var count: Int { ((try? database?.rows("SELECT COUNT(*) FROM pages"))?.first?.first?.number).map(Int.init) ?? 0 }

    /// Newest first.
    /// - Parameters:
    ///   - query: Every word has to be in the title or the address.
    ///   - before: For the next part of a long list.
    public func pages(matching query: String = "", before: Date? = nil, limit: Int = 200) -> [HistoryEntry] {
        let words = query.split(whereSeparator: \.isWhitespace).prefix(8)
        var conditions = words.map { _ in "(title LIKE ? ESCAPE '\\' OR url LIKE ? ESCAPE '\\')" }
        var values = words.flatMap { word -> [Database.Value] in
            let pattern = "%" + word.replacing("\\", with: "\\\\").replacing("%", with: "\\%").replacing("_", with: "\\_") + "%"
            return [.text(pattern), .text(pattern)]
        }
        if let before {
            conditions.append("last < ?")
            values.append(.real(before.timeIntervalSince1970))
        }
        let filter = conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND ")
        return entries("\(filter) ORDER BY last DESC LIMIT ?", values + [.number(Int64(limit))])
    }

    /// For the command bar: what was used often and lately comes first.
    public func suggestions(for query: String, limit: Int = 40, now: Date = .now) -> [HistoryEntry] {
        pages(matching: query, limit: 400).map { ($0, Self.weight($0, now: now)) }.sorted { $0.1 > $1.1 }.prefix(limit).map(\.0)
    }

    static func weight(_ entry: HistoryEntry, now: Date) -> Double {
        let days = max(0, now.timeIntervalSince(entry.last) / 86_400)
        return Double(min(entry.visits, 50)) / (1 + days / 7)
    }

    /// When something was last visited on one of these sites, or below them.
    public func lastVisit(on sites: [String]) -> Date? {
        let conditions = sites.map { _ in "site = ? OR site LIKE ? ESCAPE '\\'" }.joined(separator: " OR ")
        let values = sites.flatMap { site -> [Database.Value] in
            [.text(site), .text("%." + site.replacing("%", with: "\\%").replacing("_", with: "\\_"))]
        }
        guard !sites.isEmpty else { return nil }
        let rows = try? database?.rows("SELECT last FROM pages WHERE \(conditions) ORDER BY last DESC LIMIT 1", values)
        return rows?.first.map { Date(timeIntervalSince1970: $0[0].real) }
    }

    /// Sites with at least this many visits, the most visited first.
    public func frequentSites(visits: Int = 3, limit: Int = 300) -> [String] {
        let rows = try? database?.rows(
            "SELECT site FROM pages GROUP BY site HAVING SUM(visits) >= ? ORDER BY SUM(visits) DESC, site LIMIT ?",
            [.number(Int64(visits)), .number(Int64(limit))])
        return rows?.map { $0[0].text } ?? []
    }

    private func entries(_ rest: String, _ values: [Database.Value]) -> [HistoryEntry] {
        let rows = (try? database?.rows("SELECT url, title, visits, last FROM pages \(rest)", values)) ?? []
        return rows.compactMap { row in
            URL(string: row[0].text).map {
                HistoryEntry(
                    url: $0, title: row[1].text, visits: Int(row[2].number), last: Date(timeIntervalSince1970: row[3].real))
            }
        }
    }
}

/// History as it is listed: by day, newest first.
public struct HistoryDay: Identifiable, Equatable, Sendable {
    public var day: Date
    public var entries: [HistoryEntry]
    public var id: Date { day }

    public static func days(_ entries: [HistoryEntry], calendar: Calendar = .current) -> [HistoryDay] {
        var days: [HistoryDay] = []
        for entry in entries {
            let day = calendar.startOfDay(for: entry.last)
            if days.last?.day == day {
                days[days.count - 1].entries.append(entry)
            } else {
                days.append(.init(day: day, entries: [entry]))
            }
        }
        return days
    }
}

/// How far back something is deleted.
public enum HistoryRange: String, CaseIterable, Sendable, Identifiable {
    case hour, day, week, all
    public var id: Self { self }

    public var title: String {
        switch self {
        case .hour: say("Last hour")
        case .day: say("Last 24 hours")
        case .week: say("Last 7 days")
        case .all: say("All time")
        }
    }

    /// Before it is cleared.
    public var question: String {
        switch self {
        case .hour: say("Clear the last hour?")
        case .day: say("Clear the last 24 hours?")
        case .week: say("Clear the last 7 days?")
        case .all: say("Clear everything?")
        }
    }

    /// Nil is the beginning of time.
    public func start(now: Date = .now) -> Date? {
        switch self {
        case .hour: now.addingTimeInterval(-3_600)
        case .day: now.addingTimeInterval(-86_400)
        case .week: now.addingTimeInterval(-7 * 86_400)
        case .all: nil
        }
    }
}
