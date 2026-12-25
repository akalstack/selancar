import Foundation

/// A saved page, or a folder with more of them.
public struct Bookmark: Identifiable, Equatable, Sendable, Codable {
    public struct ID: Hashable, Sendable, Codable {
        private let rawValue: UUID
        public init() { rawValue = UUID() }
    }

    public let id: ID
    public var title: String
    /// Nil for a folder.
    public var url: URL?
    public var children: [Bookmark]
    public var added: Date

    public var isFolder: Bool { url == nil }
    public var displayTitle: String { title.isEmpty ? (url?.shortAddress ?? say("Folder")) : title }

    public init(_ title: String, url: URL, added: Date = .now) {
        id = ID()
        self.title = title
        self.url = url
        self.added = added
        children = []
    }

    public init(folder title: String, _ children: [Bookmark] = [], added: Date = .now) {
        id = ID()
        self.title = title
        self.children = children
        self.added = added
    }

    /// Itself and everything in it that has an address.
    public var pages: [Bookmark] { isFolder ? children.flatMap(\.pages) : [self] }
}

/// The bookmarks of one profile. Nil as a folder is the top of the list.
public struct Bookmarks: Equatable, Sendable, Codable {
    public private(set) var items: [Bookmark] = []

    public init(_ items: [Bookmark] = []) { self.items = items }

    /// A bookmark and the folder it is in, for searching.
    public struct Found: Equatable, Sendable {
        public var bookmark: Bookmark
        /// Empty at the top of the list.
        public var folder: String
    }

    public var pages: [Bookmark] { items.flatMap(\.pages) }
    public var isEmpty: Bool { items.isEmpty }

    /// Every page with the name of its folder, in the order of the list.
    public var found: [Found] {
        func all(_ items: [Bookmark], in folder: String) -> [Found] {
            items.flatMap { $0.isFolder ? all($0.children, in: $0.displayTitle) : [Found(bookmark: $0, folder: folder)] }
        }
        return all(items, in: "")
    }

    /// Every folder with how deep it lies, in the order of the list.
    public var folders: [(folder: Bookmark, depth: Int)] {
        func all(_ items: [Bookmark], _ depth: Int) -> [(folder: Bookmark, depth: Int)] {
            items.filter(\.isFolder).flatMap { [($0, depth)] + all($0.children, depth + 1) }
        }
        return all(items, 0)
    }

    public subscript(id: Bookmark.ID) -> Bookmark? {
        func find(_ items: [Bookmark]) -> Bookmark? {
            for item in items { if item.id == id { return item } else if let found = find(item.children) { return found } }
            return nil
        }
        return find(items)
    }

    public func bookmark(of url: URL) -> Bookmark? { pages.first { $0.url == url } }

    /// The folder it is in. Nil at the top.
    public func parent(of id: Bookmark.ID) -> Bookmark.ID? {
        func find(_ items: [Bookmark], _ parent: Bookmark.ID?) -> Bookmark.ID?? {
            for item in items {
                if item.id == id { return parent } else if let found = find(item.children, item.id) { return found }
            }
            return nil
        }
        return find(items, nil) ?? nil
    }

    // MARK: Changing

    /// - Parameter index: Nil adds to the end.
    public mutating func insert(_ new: [Bookmark], in folder: Bookmark.ID? = nil, at index: Int? = nil) {
        guard let folder, self[folder]?.isFolder == true else {
            return items.insert(contentsOf: new, at: min(max(index ?? items.count, 0), items.count))
        }
        update(folder) { $0.children.insert(contentsOf: new, at: min(max(index ?? $0.children.count, 0), $0.children.count)) }
    }

    /// - Returns: What was removed, with everything in it.
    @discardableResult
    public mutating func remove(_ ids: Set<Bookmark.ID>) -> [Bookmark] {
        var removed: [Bookmark] = []
        func without(_ items: [Bookmark]) -> [Bookmark] {
            items.compactMap { item in
                guard !ids.contains(item.id) else {
                    removed.append(item)
                    return nil
                }
                var item = item
                item.children = without(item.children)
                return item
            }
        }
        items = without(items)
        return removed
    }

    /// A folder cannot go into itself.
    public mutating func move(_ ids: Set<Bookmark.ID>, to folder: Bookmark.ID?) {
        if let folder {
            guard self[folder]?.isFolder == true else { return }
            var place: Bookmark.ID? = folder
            while let current = place {
                if ids.contains(current) { return }
                place = parent(of: current)
            }
        }
        insert(remove(ids), in: folder)
    }

    public mutating func rename(_ id: Bookmark.ID, _ title: String) { update(id) { $0.title = title } }
    public mutating func setURL(_ url: URL, of id: Bookmark.ID) { update(id) { if !$0.isFolder { $0.url = url } } }

    private mutating func update(_ id: Bookmark.ID, _ body: (inout Bookmark) -> Void) {
        func changed(_ items: [Bookmark]) -> [Bookmark] {
            items.map { item in
                var item = item
                if item.id == id { body(&item) } else { item.children = changed(item.children) }
                return item
            }
        }
        items = changed(items)
    }

    /// Adds what another browser has. Folders with the same name come together, and a page that is already in its folder is
    /// not added twice.
    /// - Returns: How many pages are new.
    @discardableResult
    public mutating func merge(_ new: [Bookmark]) -> Int {
        let before = pages.count
        func merged(_ old: [Bookmark], _ new: [Bookmark]) -> [Bookmark] {
            var result = old
            // Looked up instead of searched: an import can bring thousands.
            var known = Set(old.compactMap(\.url))
            for item in new {
                if let url = item.url {
                    if known.insert(url).inserted { result.append(item) }
                } else if let index = result.firstIndex(where: { $0.isFolder && $0.title == item.title }) {
                    result[index].children = merged(result[index].children, item.children)
                } else {
                    var folder = item
                    folder.children = merged([], item.children)
                    result.append(folder)
                }
            }
            return result
        }
        items = merged(items, new)
        return pages.count - before
    }
}
