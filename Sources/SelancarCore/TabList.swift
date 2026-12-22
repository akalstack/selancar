import Foundation

public struct TabID: Hashable, Sendable {
    private let rawValue = UUID()
    public init() {}
}

public struct BrowserTab: Identifiable, Equatable, Sendable {
    public let id: TabID
    public var url: URL?
    public var title: String
    public fileprivate(set) var isPinned: Bool
    /// The tab whose page opened this one. Closing this tab goes back there.
    fileprivate var opener: TabID?

    /// Written out for the tests: before Swift 6.4 the generated one is as private as `opener`.
    init(id: TabID, url: URL?, title: String, isPinned: Bool, opener: TabID? = nil) {
        self.id = id
        self.url = url
        self.title = title
        self.isPinned = isPinned
        self.opener = opener
    }
}

/// A place in the tab list, independent of how the list is drawn.
public struct TabSlot: Equatable, Sendable {
    public var isPinned: Bool
    /// Position inside its own section, counted without the tab being moved.
    public var index: Int

    public init(isPinned: Bool, index: Int) {
        self.isPinned = isPinned
        self.index = index
    }
}

/// The order, selection and pinning of tabs.
///
/// Kept thin on purpose: in Stage 0B Chromium's own tab model becomes the source of truth.
/// Pinned tabs always come first.
public struct TabList: Equatable, Sendable {
    public private(set) var tabs: [BrowserTab] = []
    public private(set) var activeID: TabID?
    private var recentlyClosed: [ClosedTab] = []

    private struct ClosedTab: Equatable, Sendable {
        var tab: BrowserTab
        var slot: TabSlot
    }

    private static let closedLimit = 20

    public init() {}

    public var active: BrowserTab? { activeID.flatMap { self[$0] } }
    public var pinned: [BrowserTab] { tabs.filter(\.isPinned) }
    public var regular: [BrowserTab] { tabs.filter { !$0.isPinned } }
    public var canReopen: Bool { !recentlyClosed.isEmpty }

    public subscript(id: TabID) -> BrowserTab? { tabs.first { $0.id == id } }

    // MARK: Opening and closing

    /// Adds a tab at the end, or next to its opener when a page opened it.
    @discardableResult
    public mutating func open(url: URL?, title: String = "", opener: TabID? = nil, activate: Bool = true) -> TabID {
        let tab = BrowserTab(id: TabID(), url: url, title: title, isPinned: false, opener: opener)
        tabs.insert(tab, at: insertionIndex(opener: opener))
        if activate || activeID == nil { activeID = tab.id }
        return tab.id
    }

    /// Several links opened from one page keep the order they were clicked in.
    private func insertionIndex(opener: TabID?) -> Int {
        guard let opener, let index = tabs.firstIndex(where: { $0.id == opener }) else { return tabs.count }
        var next = max(index + 1, pinned.count)
        while next < tabs.count, tabs[next].opener == opener { next += 1 }
        return next
    }

    /// - Parameter remembers: False for a tab that was never used, so reopening skips it.
    public mutating func close(_ id: TabID, remembers: Bool = true) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let tab = tabs[index]
        if remembers { recentlyClosed.append(ClosedTab(tab: tab, slot: slot(of: id)!)) }
        if recentlyClosed.count > Self.closedLimit { recentlyClosed.removeFirst() }
        tabs.remove(at: index)
        guard activeID == id else { return }
        if let opener = tab.opener, self[opener] != nil {
            activeID = opener
        } else if tabs.isEmpty {
            activeID = nil
        } else {
            activeID = tabs[min(index, tabs.count - 1)].id
        }
    }

    /// Brings back the last closed tab with the same identity, so a closing animation can turn around.
    @discardableResult
    public mutating func reopen() -> TabID? {
        guard let closed = recentlyClosed.popLast() else { return nil }
        tabs.append(closed.tab)
        move(closed.tab.id, to: closed.slot)
        activeID = closed.tab.id
        return closed.tab.id
    }

    // MARK: Selecting

    public mutating func select(_ id: TabID) {
        guard self[id] != nil else { return }
        activeID = id
    }

    /// Cmd+1 to Cmd+8 pick that tab, Cmd+9 always picks the last one.
    public mutating func select(shortcut number: Int) {
        guard !tabs.isEmpty, (1...9).contains(number) else { return }
        if number == 9 {
            activeID = tabs[tabs.count - 1].id
        } else if number <= tabs.count {
            activeID = tabs[number - 1].id
        }
    }

    public mutating func selectNeighbor(offset: Int) {
        guard let activeID, let index = tabs.firstIndex(where: { $0.id == activeID }) else { return }
        let count = tabs.count
        self.activeID = tabs[((index + offset) % count + count) % count].id
    }

    // MARK: Moving and pinning

    public func slot(of id: TabID) -> TabSlot? {
        guard let tab = self[id] else { return nil }
        let section = tab.isPinned ? pinned : regular
        return section.firstIndex { $0.id == id }.map { TabSlot(isPinned: tab.isPinned, index: $0) }
    }

    public mutating func move(_ id: TabID, to slot: TabSlot) {
        guard let from = tabs.firstIndex(where: { $0.id == id }) else { return }
        var tab = tabs.remove(at: from)
        tab.isPinned = slot.isPinned
        let pinnedCount = pinned.count
        let index =
            slot.isPinned
            ? min(max(slot.index, 0), pinnedCount)
            : min(pinnedCount + max(slot.index, 0), tabs.count)
        tabs.insert(tab, at: index)
    }

    /// Pinning adds to the end of the pinned tabs. Unpinning puts the tab first in the list.
    public mutating func setPinned(_ isPinned: Bool, _ id: TabID) {
        guard let tab = self[id], tab.isPinned != isPinned else { return }
        move(id, to: TabSlot(isPinned: isPinned, index: isPinned ? pinned.count : 0))
    }

    // MARK: Page updates

    public mutating func update(_ id: TabID, url: URL?, title: String) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        if tabs[index].url != url { tabs[index].url = url }
        if tabs[index].title != title { tabs[index].title = title }
    }
}

extension BrowserTab {
    public var displayTitle: String { title.isEmpty ? (url?.siteName ?? "New Tab") : title }
}
