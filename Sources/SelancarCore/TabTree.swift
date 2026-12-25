import Foundation

public struct TabID: Hashable, Sendable, Codable {
    let rawValue: UUID
    public init() { rawValue = UUID() }

    /// How the AI core names it.
    public var text: String { rawValue.uuidString }
    public init?(text: String) {
        guard let value = UUID(uuidString: text) else { return nil }
        rawValue = value
    }
}

public struct BrowserTab: Identifiable, Equatable, Sendable, Codable {
    public let id: TabID
    public var url: URL?
    public var title: String
    public internal(set) var isPinned = false
    /// An App goes back to this address, and stays in its place when it is closed.
    public internal(set) var home: URL?
    public internal(set) var groupID: TabGroup.ID?
    /// Not used for a while. It waits in the Earlier section and keeps its place in the list.
    public internal(set) var isEarlier = false
    public internal(set) var lastUsed = Date.now
    /// The tab whose page opened this one. Closing this tab goes back there.
    var opener: TabID?
    /// What that page was, for suggesting a group.
    public internal(set) var origin: TabOrigin?
    /// The chat AI opened it for. It is listed there and not among the person's tabs. Nil for a tab of the person.
    public internal(set) var task: String?

    public var isApp: Bool { home != nil }
}

extension BrowserTab {
    public var displayTitle: String { title.isEmpty ? (url?.siteName ?? say("New Tab")) : title }
}

public struct TabGroup: Identifiable, Equatable, Sendable, Codable {
    public struct ID: Hashable, Sendable, Codable {
        private let rawValue: UUID
        public init() { rawValue = UUID() }
        /// The same number names it for the web engine, so an extension that groups tabs means the same group.
        public init(_ number: UUID) { rawValue = number }
        public var number: UUID { rawValue }
    }

    public enum Color: String, CaseIterable, Sendable, Codable, Identifiable {
        case blue, teal, green, yellow, orange, pink, purple, grey
        public var id: Self { self }
        public var title: String {
            switch self {
            case .blue: say("Blue")
            case .teal: say("Teal")
            case .green: say("Green")
            case .yellow: say("Yellow")
            case .orange: say("Orange")
            case .pink: say("Pink")
            case .purple: say("Purple")
            case .grey: say("Grey")
            }
        }
    }

    public let id: ID
    public var name: String
    public var color: Color
    public var isFolded = false

    public var displayName: String { name.isEmpty ? say("Group") : name }
}

/// The tab list as it really is: pinned things, then loose tabs and groups. What belongs together cannot
/// come apart, because it is stored together.
struct TabTree: Equatable, Sendable, Codable {
    /// `aside` is saved beside the tree, so a file without it is known to be from before there was one.
    private enum CodingKeys: String, CodingKey { case pinned, items }

    /// One item of the list: a tab, or several in split view.
    struct Unit: Equatable, Sendable, Codable {
        var tabs: [BrowserTab]
        /// Only with two pages or more.
        var split: SplitLayout?

        init(_ tab: BrowserTab) { tabs = [tab] }
        init(_ tabs: [BrowserTab], split: SplitLayout?) {
            self.split = tabs.count > 1 ? split : nil
            let order = split?.panes ?? []
            self.tabs = tabs.sorted { order.firstIndex(of: $0.id) ?? 0 < order.firstIndex(of: $1.id) ?? 0 }
        }

        var ids: [TabID] { tabs.map(\.id) }
        var isVisible: Bool { tabs.contains { !$0.isEarlier } }

        /// Without these tabs, or nil when nothing is left. The other pages fill the space.
        func without(_ gone: Set<TabID>) -> Unit? {
            let left = tabs.filter { !gone.contains($0.id) }
            guard !left.isEmpty else { return nil }
            var layout = split
            for id in ids where gone.contains(id) { layout?.remove(id) }
            return Unit(left, split: layout)
        }
    }

    struct Group: Equatable, Sendable, Codable {
        var group: TabGroup
        var units: [Unit]
        /// An empty one is seen too, while its last tab is dragged.
        var isVisible: Bool { units.isEmpty || units.contains(where: \.isVisible) }
    }

    enum Item: Equatable, Sendable, Codable {
        case unit(Unit)
        case group(Group)

        var units: [Unit] {
            switch self {
            case .unit(let unit): [unit]
            case .group(let group): group.units
            }
        }
        var isVisible: Bool {
            switch self {
            case .unit(let unit): unit.isVisible
            case .group(let group): group.isVisible
            }
        }
        var groupID: TabGroup.ID? { if case .group(let group) = self { group.group.id } else { nil } }
    }

    var pinned: [Unit] = []
    var items: [Item] = []
    /// What AI opened for its tasks. No list shows it.
    var aside: [Unit] = []

    /// The tabs of tasks, in the order they were opened.
    var flatAside: [BrowserTab] {
        aside.flatMap(\.tabs).map {
            var tab = $0
            tab.isPinned = false
            tab.groupID = nil
            tab.home = nil
            tab.isEarlier = false
            return tab
        }
    }

    /// Every tab of the person in the order of the list, with its section and group written on it.
    var flat: [BrowserTab] {
        var result: [BrowserTab] = []
        func add(_ units: [Unit], isPinned: Bool, group: TabGroup.ID?) {
            for var tab in units.lazy.flatMap(\.tabs) {
                tab.isPinned = isPinned
                tab.groupID = group
                if !isPinned { tab.home = nil }
                if isPinned { tab.isEarlier = false }
                tab.task = nil
                result.append(tab)
            }
        }
        add(pinned, isPinned: true, group: nil)
        for item in items { add(item.units, isPinned: false, group: item.groupID) }
        return result
    }

    var groups: [TabGroup] { items.compactMap { if case .group(let group) = $0 { group.group } else { nil } } }

    func unit(of id: TabID) -> Unit? {
        pinned.first { $0.ids.contains(id) } ?? items.lazy.flatMap(\.units).first { $0.ids.contains(id) }
            ?? aside.first { $0.ids.contains(id) }
    }

    /// Changes every unit in place. Nil takes it out.
    mutating func mapUnits(_ body: (Unit) -> Unit?) {
        pinned = pinned.compactMap(body)
        aside = aside.compactMap(body)
        items = items.compactMap { item in
            switch item {
            case .unit(let unit): body(unit).map(Item.unit)
            case .group(var group):
                {
                    group.units = group.units.compactMap(body); return .group(group)
                }()
            }
        }
    }

    mutating func update(_ id: TabID, _ body: (inout BrowserTab) -> Void) {
        mapUnits { unit in
            guard let index = unit.tabs.firstIndex(where: { $0.id == id }) else { return unit }
            var unit = unit
            body(&unit.tabs[index])
            return unit
        }
    }

    mutating func update(_ id: TabGroup.ID, _ body: (inout Group) -> Void) {
        guard let index = items.firstIndex(where: { $0.groupID == id }), case .group(var group) = items[index] else { return }
        body(&group)
        items[index] = .group(group)
    }

    mutating func removeEmptyGroups() { items.removeAll { $0.groupID != nil && $0.units.isEmpty } }

    /// Turns the place among what can be seen into the place among everything.
    static func position<T>(_ index: Int, in values: [T], isVisible: (T) -> Bool) -> Int {
        var left = max(0, index)
        for (position, value) in values.enumerated() where isVisible(value) {
            if left == 0 { return position }
            left -= 1
        }
        return values.count
    }
}
