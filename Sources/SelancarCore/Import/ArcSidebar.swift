import Foundation

/// The sidebar of Arc, from the one file it keeps it in.
///
/// Arc has no usual bookmarks: what is pinned in a space, often in folders, is both. So it comes twice here, as bookmarks
/// with all folders, and as tabs. Favorites become Apps, and each space becomes a group. With a single space there is no
/// group: its pins are pinned tabs. Pages inside a folder only come as bookmarks, because there can be hundreds.
struct ArcSidebar {
    private(set) var bookmarks: [Bookmark] = []
    private(set) var tabs: [ImportedData.Tab] = []
    private(set) var groups: [Int: ImportedData.Group] = [:]

    private struct Item {
        var title: String
        var url: URL?
        var children: [String]
        var isFolder: Bool
        var added: Date
    }

    /// Nil when this is not such a file.
    /// - Parameter profile: The folder of a person. Each space belongs to one.
    init?(_ data: Data, profile: String) {
        guard let file = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let sidebar = file["sidebar"] as? [String: Any], let containers = sidebar["containers"] as? [[String: Any]],
            let container = containers.first(where: { $0["spaces"] is [Any] && $0["items"] is [Any] })
        else { return nil }

        // Both lists hold an identifier before each entry.
        let entries = (container["items"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
        let items = Dictionary(entries.compactMap { Self.item($0) }, uniquingKeysWith: { _, last in last })
        let spaces = (container["spaces"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }.filter {
            Self.folder(of: $0["profile"]) == profile
        }

        for (owner, list) in Self.pairs(container["topAppsContainerIDs"]) where Self.folder(of: owner) == profile {
            for (title, url) in Self.pages(in: list, of: items) {
                tabs.append(.init(url: url, title: title, isPinned: true, isApp: true))
            }
        }
        bookmarks = tabs.map { Bookmark($0.title, url: $0.url) }
        if !bookmarks.isEmpty { bookmarks = [Bookmark(folder: say("Favorites"), bookmarks)] }

        for (index, space) in spaces.enumerated() {
            let name = (space["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? say("Space \(index + 1)")
            var parts: [String: String] = [:]
            for list in ["containerIDs", "newContainerIDs"] {
                for (key, id) in Self.pairs(space[list]) {
                    // Older files write a word, newer ones an object with the word as its key.
                    let word = key as? String ?? (key as? [String: Any])?.keys.first ?? ""
                    parts[word] = id
                }
            }
            if let pinned = parts["pinned"] {
                let marks = Self.bookmarks(in: pinned, of: items)
                if !marks.isEmpty { bookmarks.append(Bookmark(folder: name, marks)) }
                for (title, url) in Self.pages(in: pinned, of: items) {
                    tabs.append(.init(url: url, title: title, isPinned: spaces.count == 1, group: index + 1))
                }
            }
            if let today = parts["unpinned"] {
                for (title, url) in Self.pages(in: today, of: items) {
                    tabs.append(.init(url: url, title: title, group: spaces.count == 1 ? nil : index + 1))
                }
            }
            if spaces.count > 1 { groups[index + 1] = .init(name: name, isFolded: index > 0) }
        }
        bookmarks = bookmarks.isEmpty ? [] : [Bookmark(folder: "Arc", bookmarks)]
    }

    private static func item(_ entry: [String: Any]) -> (String, Item)? {
        guard let id = entry["id"] as? String else { return nil }
        let data = entry["data"] as? [String: Any] ?? [:]
        let tab = data["tab"] as? [String: Any]
        let own = entry["title"] as? String ?? ""
        let url = (tab?["savedURL"] as? String).flatMap(URL.init(string:)).flatMap { History.remembers($0) ? $0 : nil }
        // Counted from 2001, as usual on a Mac.
        let added = (entry["createdAt"] as? Double).map(Date.init(timeIntervalSinceReferenceDate:)) ?? .now
        return (
            id,
            Item(
                title: own.isEmpty ? tab?["savedTitle"] as? String ?? "" : own, url: url,
                children: entry["childrenIds"] as? [String] ?? [], isFolder: data["list"] != nil, added: added)
        )
    }

    /// An entry and the identifier behind it.
    private static func pairs(_ value: Any?) -> [(Any, String)] {
        let list = value as? [Any] ?? []
        return stride(from: 0, to: list.count - 1, by: 2).compactMap { index in
            (list[index + 1] as? String).map { (list[index], $0) }
        }
    }

    /// `{"default": true}`, or `{"custom": {"_0": {"directoryBasename": "Profile 1"}}}`.
    private static func folder(of owner: Any?) -> String {
        let custom = (owner as? [String: Any])?["custom"] as? [String: Any]
        return (custom?["_0"] as? [String: Any])?["directoryBasename"] as? String ?? "Default"
    }

    /// Those right in the list, and the parts of a split view in it, but not what lies in folders.
    private static func pages(in list: String, of items: [String: Item], depth: Int = 0) -> [(String, URL)] {
        guard depth < 4 else { return [] }
        return (items[list]?.children ?? []).flatMap { id -> [(String, URL)] in
            guard let item = items[id], !item.isFolder else { return [] }
            return item.url.map { [(item.title, $0)] } ?? pages(in: id, of: items, depth: depth + 1)
        }
    }

    /// - Parameter depth: A folder that says it holds itself ends somewhere.
    private static func bookmarks(in list: String, of items: [String: Item], depth: Int = 0) -> [Bookmark] {
        guard depth < 12 else { return [] }
        return (items[list]?.children ?? []).flatMap { id -> [Bookmark] in
            guard let item = items[id] else { return [] }
            if let url = item.url { return [Bookmark(item.title, url: url, added: item.added)] }
            let children = bookmarks(in: id, of: items, depth: depth + 1)
            guard item.isFolder, !children.isEmpty else { return children }
            return [Bookmark(folder: item.title.isEmpty ? say("Folder") : item.title, children, added: item.added)]
        }
    }
}
