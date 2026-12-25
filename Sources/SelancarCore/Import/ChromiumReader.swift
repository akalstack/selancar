import Foundation

/// Where an update continues. Only numbers and names Chrome gave its own entries, no addresses.
public struct ImportCursor: Equatable, Sendable, Codable {
    /// Chrome numbers its visits.
    public var visit: Int64 = 0
    /// Bookmarks that were brought before. One that was deleted here since stays deleted.
    public var bookmarks: Set<String> = []
    public init() {}
}

/// Reads one profile of Chrome or a browser like it.
///
/// Databases are copied to a folder of our own first: the other browser may be using them, and nothing of it is changed.
public struct ChromiumReader: Sendable {
    let folder: URL

    /// - Parameter folder: Such as ".../Google/Chrome/Default".
    public init(folder: URL) { self.folder = folder }

    /// The one used last first.
    static func profiles(in root: URL) -> [OtherBrowser.Profile] {
        guard let data = try? Data(contentsOf: root.appending(path: "Local State")),
            let state = try? JSONDecoder().decode(LocalState.self, from: data)
        else { return [] }
        let known = state.profile.info_cache.filter { entry in
            // The name comes from a file, so it must not lead anywhere else.
            !entry.key.contains("/") && entry.key != ".."
                && FileManager.default.fileExists(atPath: root.appending(path: entry.key).path)
        }
        return known.map { OtherBrowser.Profile(id: $0.key, name: $0.value.name ?? $0.key) }.sorted {
            if ($0.id == state.profile.last_used) != ($1.id == state.profile.last_used) {
                return $0.id == state.profile.last_used
            }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private struct LocalState: Decodable {
        struct Entry: Decodable { var name: String? }
        struct Profiles: Decodable {
            var info_cache: [String: Entry]
            var last_used: String?
        }
        var profile: Profiles
    }

    /// Slow. Never call it on the main thread.
    /// - Parameter cursor: What was brought before. Moves on to the newest.
    public func read(_ kinds: Set<ImportKind>, after cursor: inout ImportCursor) -> ImportedData {
        var data = ImportedData()
        if kinds.contains(.bookmarks) {
            do { data.bookmarks = try bookmarks(&cursor) } catch { data.problems.append(say("The bookmarks could not be read.")) }
        }
        if kinds.contains(.history) {
            do { data.history = try history(&cursor) } catch { data.problems.append(say("The history could not be read.")) }
        }
        if kinds.contains(.tabs) {
            let session = openTabs()
            data.tabs = session?.tabs ?? []
            data.groups = session?.groups ?? [:]
            if session == nil { data.problems.append(say("The open tabs could not be read.")) }
        }
        data.icons = icons(of: data)
        return data
    }

    func icons(of data: ImportedData) -> [String: Data] { (try? icons(for: data.pagesInView)) ?? [:] }

    // MARK: Bookmarks

    private struct BookmarkFile: Decodable {
        struct Node: Decodable {
            var type: String?
            var name: String?
            var url: String?
            var guid: String?
            var id: String?
            var date_added: String?
            var children: [Node]?
        }
        struct Roots: Decodable {
            var bookmark_bar: Node?
            var other: Node?
            var synced: Node?
        }
        var roots: Roots
    }

    private func bookmarks(_ cursor: inout ImportCursor) throws -> [Bookmark] {
        let file = folder.appending(path: "Bookmarks")
        // Without a single bookmark there is no file.
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let roots = try JSONDecoder().decode(BookmarkFile.self, from: Data(contentsOf: file)).roots
        let known = cursor.bookmarks
        var seen: Set<String> = []

        func convert(_ node: BookmarkFile.Node) -> Bookmark? {
            let added = node.date_added.flatMap(Int64.init).map(Self.date) ?? .now
            if node.type == "folder" || node.children != nil {
                let children = (node.children ?? []).compactMap(convert)
                // Empty folders are left out, also those where nothing is new.
                return children.isEmpty ? nil : Bookmark(folder: node.name ?? "", children, added: added)
            }
            guard let text = node.url, let url = URL(string: text), Self.isPage(url) else { return nil }
            let name = node.guid ?? node.id ?? text
            seen.insert(name)
            return known.contains(name) ? nil : Bookmark(node.name ?? "", url: url, added: added)
        }

        // What is in the bar comes first, as it does there. The rest has a folder of its own.
        var result = (roots.bookmark_bar?.children ?? []).compactMap(convert)
        for (root, name) in [(roots.other, say("Other Bookmarks")), (roots.synced, say("Mobile Bookmarks"))] {
            let children = (root?.children ?? []).compactMap(convert)
            if !children.isEmpty { result.append(Bookmark(folder: name, children)) }
        }
        cursor.bookmarks.formUnion(seen)
        return result
    }

    // MARK: History

    private func history(_ cursor: inout ImportCursor) throws -> [HistoryEntry] {
        try Database.withCopy(of: folder.appending(path: "History")) { database in
            let newest = try database.rows("SELECT MAX(id) FROM visits").first?.first?.number ?? 0
            // Chrome began again from one: its history was replaced.
            let start = newest < cursor.visit ? 0 : cursor.visit
            let rows = try database.rows(
                """
                SELECT urls.url, urls.title, COUNT(visits.id), MAX(visits.visit_time) FROM visits
                JOIN urls ON urls.id = visits.url
                WHERE visits.id > ? AND urls.hidden = 0
                GROUP BY urls.id ORDER BY MAX(visits.visit_time) DESC LIMIT 100000
                """, [.number(start)])
            cursor.visit = newest
            return rows.compactMap { row in
                guard let url = URL(string: row[0].text), History.remembers(url) else { return nil }
                return HistoryEntry(url: url, title: row[1].text, visits: Int(row[2].number), last: Self.date(row[3].number))
            }
        } ?? []
    }

    /// Chrome counts microseconds since 1601.
    static func date(_ time: Int64) -> Date { Date(timeIntervalSince1970: Double(time) / 1_000_000 - 11_644_473_600) }

    // MARK: Tabs

    /// Nil when there is something, but it cannot be read.
    private func openTabs() -> ChromiumSession? {
        let sessions = folder.appending(path: "Sessions")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: sessions.path)) ?? []
        // The number behind the name is a time, so the last one is the newest.
        let names = files.filter { $0.hasPrefix("Session_") }.sorted().reversed()
        if names.isEmpty { return ChromiumSession() }
        var result: ChromiumSession?
        for name in names {
            guard let data = try? Data(contentsOf: sessions.appending(path: name)), let session = ChromiumSession(data) else {
                continue
            }
            if !session.tabs.isEmpty { return session }
            result = session
        }
        return result
    }

    private static func isPage(_ url: URL) -> Bool { ["http", "https", "file"].contains(url.scheme?.lowercased() ?? "") }

    // MARK: Icons

    private func icons(for pages: [URL]) throws -> [String: Data] {
        var wanted: [String: URL] = [:]
        for page in pages where wanted[page.siteName] == nil { wanted[page.siteName] = page }
        guard !wanted.isEmpty else { return [:] }
        return try Database.withCopy(of: folder.appending(path: "Favicons")) { database in
            var icons: [String: Data] = [:]
            for (site, page) in wanted {
                let row = try database.rows(
                    """
                    SELECT favicon_bitmaps.image_data FROM icon_mapping
                    JOIN favicon_bitmaps ON favicon_bitmaps.icon_id = icon_mapping.icon_id
                    WHERE icon_mapping.page_url = ? ORDER BY favicon_bitmaps.width DESC LIMIT 1
                    """, [.text(page.absoluteString)]
                ).first
                if let data = row?.first?.data, !data.isEmpty { icons[site] = data }
            }
            return icons
        } ?? [:]
    }
}
