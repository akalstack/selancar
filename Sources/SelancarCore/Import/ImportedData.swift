import Foundation

/// What another browser gave us. Reading never changes anything there.
public struct ImportedData: Equatable, Sendable {
    public struct Tab: Equatable, Sendable {
        public var url: URL
        public var title: String
        public var isPinned: Bool
        /// Tabs with the same number belong together.
        public var group: Int?
        /// The one that was in view.
        public var isActive: Bool
        /// Pinned with an address to go back to, such as a favorite of Arc.
        public var isApp: Bool

        public init(
            url: URL, title: String, isPinned: Bool = false, group: Int? = nil, isActive: Bool = false, isApp: Bool = false
        ) {
            self.url = url
            self.title = title
            self.isPinned = isPinned
            self.group = group
            self.isActive = isActive
            self.isApp = isApp
        }
    }

    public struct Group: Equatable, Sendable {
        public var name: String
        /// Nil takes one that is free.
        public var color: TabGroup.Color?
        public var isFolded: Bool
        public init(name: String, color: TabGroup.Color? = nil, isFolded: Bool = false) {
            self.name = name
            self.color = color
            self.isFolded = isFolded
        }
    }

    public var bookmarks: [Bookmark] = []
    public var history: [HistoryEntry] = []
    public var tabs: [Tab] = []
    public var groups: [Int: Group] = [:]
    /// Pictures of sites by `siteName`, for tabs and bookmarks that were not opened here yet.
    public var icons: [String: Data] = [:]
    /// What could not be read, in words for the person.
    public var problems: [String] = []

    public init() {}

    public var isEmpty: Bool { bookmarks.isEmpty && history.isEmpty && tabs.isEmpty }

    /// "240 bookmarks, 3,120 pages of history and 12 tabs"
    public static func summary(bookmarks: Int, history: Int, tabs: Int) -> String {
        let parts = [
            bookmarks == 0 ? nil : say(bookmarks, "1 bookmark", "\(bookmarks) bookmarks"),
            history == 0 ? nil : say(history, "1 page of history", "\(history) pages of history"),
            tabs == 0 ? nil : say(tabs, "1 tab", "\(tabs) tabs"),
        ].compactMap { $0 }
        return parts.isEmpty ? say("Nothing new") : say(all: parts)
    }
}

/// What to bring.
public enum ImportKind: String, CaseIterable, Sendable, Codable, Identifiable {
    case bookmarks, history, tabs, passwords, signIns
    public var id: Self { self }
    /// Locked in the other browser, so macOS or the person has to say yes once more.
    public var isSecret: Bool { self == .passwords || self == .signIns }
    public var title: String {
        switch self {
        case .bookmarks: say("Bookmarks")
        case .history: say("History")
        case .tabs: say("Open tabs")
        case .passwords: say("Passwords")
        case .signIns: say("Stay signed in")
        }
    }
}

extension TabList {
    /// Adds tabs from another browser, asleep: nothing loads until it is looked at. What is open already is not added again.
    /// - Returns: The new tabs.
    @discardableResult
    public mutating func add(_ imported: ImportedData, at now: Date = .now) -> [TabID] {
        var known = Set(tabs.compactMap(\.url))
        var ids: [TabID] = [], pinned: [TabID] = [], members: [Int: [TabID]] = [:]
        var apps: [(TabID, URL)] = []
        for tab in imported.tabs where known.insert(tab.url).inserted {
            let id = open(url: tab.url, title: tab.title, activate: false, at: now)
            ids.append(id)
            if tab.isApp { apps.append((id, tab.url)) }
            if tab.isApp || tab.isPinned {
                pinned.append(id)
            } else if let group = tab.group {
                members[group, default: []].append(id)
            }
        }
        setPinned(true, pinned)
        for (id, home) in apps { setHome(home, id) }
        for (number, tabs) in members.sorted(by: { $0.key < $1.key }) {
            let look = imported.groups[number]
            guard let id = group(tabs, name: look?.name ?? "", color: look?.color) else { continue }
            if look?.isFolded == true { setFolded(true, id) }
        }
        return ids
    }
}
