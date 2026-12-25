import Foundation

/// Reads Safari's own files. macOS only allows it after the person opened the folder to Selancar; without that, Safari
/// can save a file for `ExportedFiles`.
struct SafariReader {
    let library: URL
    private var folder: URL { library.appending(path: "Safari", directoryHint: .isDirectory) }

    static func tabs(in library: URL) -> URL {
        library.appending(path: "Containers/com.apple.Safari/Data/Library/Safari/SafariTabs.db")
    }

    func read(_ kinds: Set<ImportKind>) -> ImportedData {
        var data = ImportedData()
        if kinds.contains(.bookmarks) {
            do { data.bookmarks = try bookmarks() } catch { data.problems.append(say("The bookmarks could not be read.")) }
        }
        if kinds.contains(.history) {
            do {
                data.history = try Database.withCopy(of: folder.appending(path: "History.db"), history) ?? []
            } catch { data.problems.append(say("The history could not be read.")) }
        }
        if kinds.contains(.tabs) {
            let file = Self.tabs(in: library)
            do {
                if let found = try Database.withCopy(of: file, tabs) { (data.tabs, data.groups) = found }
            } catch { data.problems.append(say("The open tabs could not be read.")) }
        }
        return data
    }

    // MARK: Bookmarks

    private struct Node: Decodable {
        struct Names: Decodable { var title: String? }
        var Title: String?
        var URLString: String?
        var URIDictionary: Names?
        var Children: [Node]?
    }

    private func bookmarks() throws -> [Bookmark] {
        let root = try PropertyListDecoder().decode(
            Node.self, from: Data(contentsOf: folder.appending(path: "Bookmarks.plist")))
        func convert(_ node: Node) -> Bookmark? {
            if let children = node.Children {
                let items = children.compactMap(convert)
                return items.isEmpty ? nil : Bookmark(folder: node.Title ?? "", items)
            }
            guard let url = node.URLString.flatMap(URL.init(string:)), History.remembers(url) else { return nil }
            return Bookmark(node.URIDictionary?.title ?? "", url: url)
        }
        // Favorites come first, as they do in other browsers.
        let parts = root.Children ?? []
        let favorites = parts.first { $0.Title == "BookmarksBar" }?.Children ?? []
        return favorites.compactMap(convert)
            + parts.filter { $0.Title != "BookmarksBar" }.compactMap { part in
                var part = part
                switch part.Title {
                case "BookmarksMenu": part.Title = say("Bookmarks Menu")
                case "com.apple.ReadingList": part.Title = say("Reading List")
                default: break
                }
                return convert(part)
            }
    }

    // MARK: History

    private func history(_ database: Database) throws -> [HistoryEntry] {
        // The title belongs to the visit. SQLite takes it from the row with the latest one.
        try database.rows(
            """
            SELECT item.url, visit.title, COUNT(visit.id), MAX(visit.visit_time) FROM history_visits AS visit
            JOIN history_items AS item ON item.id = visit.history_item
            GROUP BY item.id ORDER BY MAX(visit.visit_time) DESC LIMIT 100000
            """
        ).compactMap { row in
            guard let url = URL(string: row[0].text), History.remembers(url) else { return nil }
            return HistoryEntry(
                url: url, title: row[1].text, visits: Int(row[2].number),
                // Counted from 2001.
                last: Date(timeIntervalSinceReferenceDate: row[3].real))
        }
    }

    // MARK: Tabs

    /// Tabs are kept like bookmarks: each window has a folder for its own ones, and each tab group is a folder too.
    /// Apple does not describe this file. When it changes, the person sees that tabs could not be read.
    private func tabs(_ database: Database) throws -> ([ImportedData.Tab], [Int: ImportedData.Group]) {
        let windows = try database.rows("SELECT local_tab_group_id, private_tab_group_id FROM windows WHERE date_closed IS NULL")
        let hidden = Set(windows.map { $0[1].number })
        var tabs: [ImportedData.Tab] = [], groups: [Int: ImportedData.Group] = [:]
        func add(_ parent: Int64, group: Int?) throws {
            for row in try database.rows(
                "SELECT title, url FROM bookmarks WHERE parent = ? AND type = 0 ORDER BY order_index", [.number(parent)])
            {
                guard let url = URL(string: row[1].text), History.remembers(url) else { continue }
                tabs.append(.init(url: url, title: row[0].text, group: group))
            }
        }
        for window in windows where !hidden.contains(window[0].number) { try add(window[0].number, group: nil) }
        // Folders that Safari made for itself have a mark. Those the person named have none.
        let own = Set(windows.map { $0[0].number }).union(hidden)
        let named = try database.rows(
            """
            SELECT folder.id, folder.title FROM bookmarks AS folder
            WHERE folder.type = 1 AND folder.subtype = 0 AND folder.title NOT IN ('', 'Local', 'Private', 'pinned',
                'privatePinned', 'recentlyClosed', 'privateRecentlyClosed')
                AND EXISTS (SELECT 1 FROM bookmarks AS page WHERE page.parent = folder.id AND page.type = 0)
            ORDER BY folder.order_index
            """)
        for (index, row) in named.enumerated() where !own.contains(row[0].number) {
            groups[index + 1] = .init(name: row[1].text, isFolded: true)
            try add(row[0].number, group: index + 1)
        }
        return (tabs, groups)
    }
}
