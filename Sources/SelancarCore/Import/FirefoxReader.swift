import Foundation

/// Reads one profile of Firefox or Zen. Nothing there is changed.
struct FirefoxReader {
    let folder: URL

    /// From "profiles.ini", the one used by default first.
    static func profiles(in root: URL) -> [OtherBrowser.Profile] {
        guard let text = try? String(contentsOf: root.appending(path: "profiles.ini"), encoding: .utf8) else { return [] }
        var sections: [(name: String, values: [String: String])] = []
        for line in text.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("["), let end = line.firstIndex(of: "]") {
                sections.append((String(line[line.index(after: line.startIndex)..<end]), [:]))
            } else if let equals = line.firstIndex(of: "="), !sections.isEmpty {
                sections[sections.count - 1].values[String(line[..<equals])] = String(line[line.index(after: equals)...])
            }
        }
        // Each installed copy remembers its own. The mark on the profile itself is from older versions.
        let usual =
            sections.first { $0.name.hasPrefix("Install") }?.values["Default"]
            ?? sections.first { $0.name.hasPrefix("Profile") && $0.values["Default"] == "1" }?.values["Path"]
        let found = sections.filter { $0.name.hasPrefix("Profile") }.compactMap { _, values -> OtherBrowser.Profile? in
            // One in another place is not looked for.
            guard let path = values["Path"], values["IsRelative"] != "0", !path.contains("..") else { return nil }
            guard FileManager.default.fileExists(atPath: root.appending(path: path).appending(path: "places.sqlite").path) else {
                return nil
            }
            return OtherBrowser.Profile(id: path, name: values["Name"] ?? path)
        }
        return found.filter { $0.id == usual } + found.filter { $0.id != usual }
    }

    func read(_ kinds: Set<ImportKind>) -> ImportedData {
        var data = ImportedData()
        let places = folder.appending(path: "places.sqlite")
        if kinds.contains(.bookmarks) {
            do { data.bookmarks = try Database.withCopy(of: places, bookmarks) ?? [] } catch {
                data.problems.append(say("The bookmarks could not be read."))
            }
        }
        if kinds.contains(.history) {
            do { data.history = try Database.withCopy(of: places, history) ?? [] } catch {
                data.problems.append(say("The history could not be read."))
            }
        }
        if kinds.contains(.tabs) {
            if let session = openTabs() {
                (data.tabs, data.groups) = (session.tabs, session.groups)
            } else {
                data.problems.append(say("The open tabs could not be read."))
            }
        }
        data.icons = (try? icons(for: data.pagesInView)) ?? [:]
        return data
    }

    /// Firefox counts microseconds since 1970.
    private static func date(_ time: Int64) -> Date { Date(timeIntervalSince1970: Double(time) / 1_000_000) }

    // MARK: Bookmarks

    private func bookmarks(_ database: Database) throws -> [Bookmark] {
        let rows = try database.rows(
            """
            SELECT mark.id, mark.parent, mark.type, mark.title, mark.dateAdded, mark.guid, place.url
            FROM moz_bookmarks AS mark LEFT JOIN moz_places AS place ON place.id = mark.fk
            ORDER BY mark.parent, mark.position
            """)
        let children = Dictionary(grouping: rows) { $0[1].number }
        func list(_ parent: Int64, _ depth: Int = 0) -> [Bookmark] {
            guard depth < 40 else { return [] }
            return (children[parent] ?? []).compactMap { row in
                let added = Self.date(row[4].number)
                switch row[2].number {
                case 1:
                    guard let url = URL(string: row[6].text), History.remembers(url) else { return nil }
                    return Bookmark(row[3].text, url: url, added: added)
                case 2:
                    let items = list(row[0].number, depth + 1)
                    return items.isEmpty ? nil : Bookmark(folder: row[3].text, items, added: added)
                default: return nil
                }
            }
        }
        // The roots have the same names in every language. Tags are one of them, and stay out.
        func root(_ guid: String) -> [Bookmark] {
            rows.first { $0[5].text == guid }.map { list($0[0].number) } ?? []
        }
        var result = root("toolbar_____")
        for (guid, name) in [
            ("menu________", say("Bookmarks Menu")), ("unfiled_____", say("Other Bookmarks")),
            ("mobile______", say("Mobile Bookmarks")),
        ] {
            let items = root(guid)
            if !items.isEmpty { result.append(Bookmark(folder: name, items)) }
        }
        return result
    }

    // MARK: History

    private func history(_ database: Database) throws -> [HistoryEntry] {
        // 4 and 8 are parts of other pages, 7 is a download.
        try database.rows(
            """
            SELECT place.url, place.title, COUNT(visit.id), MAX(visit.visit_date) FROM moz_historyvisits AS visit
            JOIN moz_places AS place ON place.id = visit.place_id
            WHERE place.hidden = 0 AND visit.visit_type NOT IN (4, 7, 8)
            GROUP BY place.id ORDER BY MAX(visit.visit_date) DESC LIMIT 100000
            """
        ).compactMap { row in
            guard let url = URL(string: row[0].text), History.remembers(url) else { return nil }
            return HistoryEntry(url: url, title: row[1].text, visits: Int(row[2].number), last: Self.date(row[3].number))
        }
    }

    // MARK: Tabs

    /// Nil when there is something, but it cannot be read.
    private func openTabs() -> FirefoxSession? {
        // Zen keeps its sidebar apart. What it does not have yet is in the file of Firefox.
        let zen = folder.appending(path: "zen-sessions.jsonlz4")
        if let data = try? Data(contentsOf: zen), let session = FirefoxSession(data), !session.tabs.isEmpty { return session }
        // One is written while it runs, the other when it quits.
        let files = ["sessionstore-backups/recovery.jsonlz4", "sessionstore.jsonlz4"].map { folder.appending(path: $0) }
        func age(_ file: URL) -> Date? {
            try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
        }
        let found = files.compactMap { file in age(file).map { (file, $0) } }.sorted { $0.1 > $1.1 }
        if found.isEmpty { return FirefoxSession() }
        for (file, _) in found {
            if let data = try? Data(contentsOf: file), let session = FirefoxSession(data) { return session }
        }
        return nil
    }

    // MARK: Icons

    private func icons(for pages: [URL]) throws -> [String: Data] {
        var wanted: [String: URL] = [:]
        for page in pages where wanted[page.siteName] == nil { wanted[page.siteName] = page }
        guard !wanted.isEmpty else { return [:] }
        return try Database.withCopy(of: folder.appending(path: "favicons.sqlite")) { database in
            var icons: [String: Data] = [:]
            for (site, page) in wanted {
                // Drawings have the width 65535. Only pictures are taken.
                let row = try database.rows(
                    """
                    SELECT icon.data FROM moz_pages_w_icons AS page
                    JOIN moz_icons_to_pages AS link ON link.page_id = page.id JOIN moz_icons AS icon ON icon.id = link.icon_id
                    WHERE page.page_url = ? AND icon.width <= 256 ORDER BY icon.width DESC LIMIT 1
                    """, [.text(page.absoluteString)]
                ).first
                if let data = row?.first?.data, !data.isEmpty { icons[site] = data }
            }
            return icons
        } ?? [:]
    }
}

/// The open tabs of Firefox, and the sidebar of Zen, which is written the same way.
struct FirefoxSession {
    var tabs: [ImportedData.Tab] = []
    var groups: [Int: ImportedData.Group] = [:]

    init() {}

    private struct File: Decodable {
        struct Entry: Decodable {
            var url: String?
            var title: String?
        }
        struct Tab: Decodable {
            var entries: [Entry]?
            /// Counted from one.
            var index: Int?
            var pinned: Bool?
            var groupId: String?
            var zenWorkspace: String?
            var zenEssential: Bool?
            var zenIsEmpty: Bool?
        }
        struct Group: Decodable {
            var id: String?
            var name: String?
            var color: String?
            var collapsed: Bool?
        }
        struct Window: Decodable {
            var tabs: [Tab]?
            var groups: [Group]?
            var selected: Int?
            var isPrivate: Bool?
        }
        struct Space: Decodable {
            var uuid: String?
            var name: String?
        }
        var windows: [Window]?
        var selectedWindow: Int?
        // Zen has these without windows.
        var tabs: [Tab]?
        var groups: [Group]?
        var spaces: [Space]?
    }

    init?(_ data: Data) {
        guard let json = MozillaLZ4.unpack(data), let file = try? JSONDecoder().decode(File.self, from: json) else { return nil }
        let windows = file.windows ?? [File.Window(tabs: file.tabs, groups: file.groups)]
        let spaces = (file.spaces ?? []).filter { $0.uuid != nil }
        var numbers: [String: Int] = [:]
        for (place, window) in windows.enumerated() where window.isPrivate != true {
            for (index, tab) in (window.tabs ?? []).enumerated() where tab.zenIsEmpty != true {
                let entries = tab.entries ?? []
                let current = (tab.index ?? entries.count) - 1
                guard let entry = entries.indices.contains(current) ? entries[current] : entries.last,
                    let url = entry.url.flatMap(URL.init(string:)), History.remembers(url)
                else { continue }
                var group: Int?
                if let id = tab.groupId, let look = window.groups?.first(where: { $0.id == id }) {
                    let number = numbers[id] ?? numbers.count + 1
                    numbers[id] = number
                    groups[number] = .init(
                        name: look.name ?? "", color: Self.color(look.color), isFolded: look.collapsed ?? false)
                    group = number
                } else if spaces.count > 1, let space = spaces.firstIndex(where: { $0.uuid == tab.zenWorkspace }) {
                    let id = "space " + spaces[space].uuid!
                    let number = numbers[id] ?? numbers.count + 1
                    numbers[id] = number
                    groups[number] = .init(name: spaces[space].name ?? "", isFolded: space > 0)
                    group = number
                }
                let isApp = tab.zenEssential == true
                // Pins of one space of several stay with their space.
                let isPinned = isApp || (tab.pinned == true && (group == nil || spaces.count < 2))
                tabs.append(
                    .init(
                        url: url, title: entry.title ?? "", isPinned: isPinned, group: group,
                        isActive: place + 1 == file.selectedWindow && index + 1 == window.selected, isApp: isApp))
            }
        }
    }

    private static func color(_ name: String?) -> TabGroup.Color? {
        switch name {
        case "gray": .grey
        case "cyan": .teal
        case "red": .pink
        default: name.flatMap(TabGroup.Color.init(rawValue:))
        }
    }
}

/// Mozilla packs its files with LZ4: eight bytes "mozLz40\0", the size of the content, then one block.
enum MozillaLZ4 {
    private static let mark = Data("mozLz40\0".utf8)
    /// No list of tabs is larger. A file that says so is broken.
    private static let limit = 256 << 20

    /// Nil when this is not such a file, or it is damaged.
    static func unpack(_ data: Data) -> Data? {
        guard data.count > 12, data.prefix(8) == mark else { return nil }
        let bytes = [UInt8](data.dropFirst(8))
        let size = (0..<4).reduce(0) { $0 | Int(bytes[$1]) << (8 * $1) }
        guard size <= limit else { return nil }
        var result: [UInt8] = []
        result.reserveCapacity(size)
        var place = 4

        /// A length of 15 goes on in the next bytes, as long as they are 255.
        func length(_ start: Int) -> Int? {
            var length = start
            guard start == 15 else { return length }
            while true {
                guard place < bytes.count else { return nil }
                let next = Int(bytes[place])
                place += 1
                length += next
                if next < 255 { return length }
            }
        }

        while place < bytes.count {
            let token = Int(bytes[place])
            place += 1
            guard let literals = length(token >> 4), literals <= bytes.count - place, literals <= size - result.count else {
                return nil
            }
            result += bytes[place..<place + literals]
            place += literals
            // The last part is only text.
            if place == bytes.count { break }
            guard bytes.count - place >= 2 else { return nil }
            let back = Int(bytes[place]) | Int(bytes[place + 1]) << 8
            place += 2
            guard back > 0, back <= result.count, let more = length(token & 15), more + 4 <= size - result.count else {
                return nil
            }
            // It may repeat what it just wrote.
            for _ in 0..<more + 4 { result.append(result[result.count - back]) }
        }
        return result.count == size ? Data(result) : nil
    }
}
