import Foundation

/// A place in the tab list, independent of how the list is drawn.
public struct TabSlot: Equatable, Sendable {
    public enum Section: Hashable, Sendable {
        case pinned
        /// Loose tabs and groups. A group counts as one.
        case list
        case group(TabGroup.ID)
    }

    public var section: Section
    /// Position inside its own section, counted without what is being moved. Earlier tabs do not count.
    public var index: Int
    public var isPinned: Bool { section == .pinned }

    public init(_ section: Section, _ index: Int) {
        self.section = section
        self.index = index
    }

    public init(isPinned: Bool, index: Int) { self.init(isPinned ? .pinned : .list, index) }
}

/// The order, groups, split views and pinning of tabs, and which one is in view.
///
/// Kept free of anything an engine knows: Chromium's own tab model can follow it, or lead it.
public struct TabList: Equatable, Sendable {
    private(set) var tree = TabTree() {
        didSet {
            tabs = tree.flat
            if !tree.aside.isEmpty || !aside.isEmpty { aside = tree.flatAside }
        }
    }
    /// Every tab of the person in order, pinned ones first.
    public private(set) var tabs: [BrowserTab] = []
    /// Tabs AI opened for its tasks. They are listed in their chat, and never in the list.
    public private(set) var aside: [BrowserTab] = []
    /// Saved before tasks had tabs of their own: those may still lie in the list.
    public private(set) var isFromBeforeTasks = false
    public private(set) var activeID: TabID?
    private var recentlyClosed: [ClosedTabs] = []

    /// The list as it was, so everything comes back where it belongs.
    private struct ClosedTabs: Equatable, Sendable {
        var ids: [TabID]
        var before: TabTree
        var active: TabID?
    }

    private static let closedLimit = 20

    public init() {}

    public var active: BrowserTab? { activeID.flatMap { self[$0] } }
    public var pinned: [BrowserTab] { tabs.filter(\.isPinned) }
    public var regular: [BrowserTab] { tabs.filter { !$0.isPinned } }
    public var canReopen: Bool { !recentlyClosed.isEmpty }
    public var groups: [TabGroup] { tree.groups }

    /// With the tabs of tasks.
    public var all: [BrowserTab] { aside.isEmpty ? tabs : tabs + aside }

    public subscript(id: TabID) -> BrowserTab? { tabs.first { $0.id == id } ?? aside.first { $0.id == id } }
    public subscript(group id: TabGroup.ID) -> TabGroup? { groups.first { $0.id == id } }

    public func tabs(in group: TabGroup.ID) -> [TabID] { tabs.filter { $0.groupID == group }.map(\.id) }

    // MARK: Opening and closing

    /// Adds a tab at the end, or next to its opener when a page opened it.
    /// - Parameter task: The chat AI opens it for. Then it stays out of the list.
    @discardableResult
    public mutating func open(
        _ id: TabID = TabID(), url: URL?, title: String = "", opener: TabID? = nil, origin: TabOrigin? = nil,
        task: String? = nil, activate: Bool = true, at now: Date = .now
    ) -> TabID {
        var tab = BrowserTab(id: id, url: url, title: title, lastUsed: now, opener: opener, origin: origin)
        tab.task = task
        if task == nil { insert(TabTree.Unit(tab), nextTo: opener) } else { tree.aside.append(TabTree.Unit(tab)) }
        if activate || activeID == nil { show(tab.id, at: now) }
        return tab.id
    }

    /// Several links opened from one page keep the order they were clicked in.
    private mutating func insert(_ unit: TabTree.Unit, nextTo opener: TabID?) {
        guard let opener, let from = tabs.first(where: { $0.id == opener }) else { return tree.items.append(.unit(unit)) }
        func place(in units: [TabTree.Unit?]) -> Int {
            var next = (units.firstIndex { $0?.ids.contains(opener) ?? false } ?? -1) + 1
            while next < units.count, units[next]?.tabs[0].opener == opener { next += 1 }
            return next
        }
        if let group = from.groupID {
            tree.update(group) { $0.units.insert(unit, at: place(in: $0.units)) }
        } else {
            let loose = tree.items.map { if case .unit(let unit) = $0 { unit } else { nil as TabTree.Unit? } }
            tree.items.insert(.unit(unit), at: place(in: loose))
        }
    }

    /// - Parameter remembers: False for a tab that was never used, so reopening skips it.
    public mutating func close(_ id: TabID, remembers: Bool = true) { close([id], remembers: remembers) }

    /// Closes several at once. They also come back together.
    public mutating func close(_ ids: [TabID], remembers: Bool = true) {
        let gone = Set(ids).intersection(all.map(\.id))
        guard !gone.isEmpty else { return }
        if remembers {
            recentlyClosed.append(
                ClosedTabs(ids: all.map(\.id).filter(gone.contains), before: tree, active: activeID))
        }
        if recentlyClosed.count > Self.closedLimit { recentlyClosed.removeFirst() }
        let next = activeID.map { gone.contains($0) ? neighbor(ofClosing: $0, gone) : $0 } ?? nil
        tree.mapUnits { $0.without(gone) }
        tree.removeEmptyGroups()
        activeID = next
        if let next { show(next) }
    }

    /// Closing it leads back there, as if it had been opened from it.
    public mutating func set(opener: TabID, of id: TabID) {
        guard opener != id, self[opener] != nil else { return }
        tree.update(id) { $0.opener = opener }
    }

    /// Where to go when the tab in view closes: another page of its split view, Settings from the page for its rare things,
    /// the page that opened it, the next
    /// tab in the list, or the one before.
    private func neighbor(ofClosing id: TabID, _ gone: Set<TabID>) -> TabID? {
        if let unit = tree.unit(of: id) {
            let mates = unit.ids.filter { !gone.contains($0) }
            // A folded one opens only when there is no other.
            if let mate = mates.first(where: { unit.split?.isFolded($0) != true }) ?? mates.first { return mate }
        }
        if self[id]?.url?.isEngineSettings == true,
            let settings = tabs.first(where: { $0.url?.isSettings == true && !gone.contains($0.id) })
        {
            return settings.id
        }
        if let opener = self[id]?.opener, self[opener] != nil, !gone.contains(opener) { return opener }
        // From the page of a task back to the person's own.
        if self[id]?.task != nil { return lastOwn(without: gone) }
        let visible = outline().tabs
        for order in [visible, tabs.map(\.id)] {
            guard let index = order.firstIndex(of: id) else { continue }
            if let next = order[index...].first(where: { !gone.contains($0) })
                ?? order[..<index].last(where: { !gone.contains($0) })
            {
                return next
            }
        }
        return tabs.first { !gone.contains($0.id) }?.id
    }

    /// The person's tab that was in view last.
    public var lastOwn: TabID? { lastOwn(without: []) }
    private func lastOwn(without gone: Set<TabID>) -> TabID? {
        tabs.filter { !gone.contains($0.id) }.max { $0.lastUsed < $1.lastUsed }?.id
    }

    /// Goes to the tab that would come after closing this one. An App stays in the list.
    public mutating func leave(_ id: TabID) {
        guard id == activeID, let next = neighbor(ofClosing: id, [id]) else { return }
        show(next)
    }

    /// Brings back what was closed last with the same identity, so a closing animation can turn around.
    @discardableResult
    public mutating func reopen() -> [TabID] {
        guard let closed = recentlyClosed.popLast() else { return [] }
        return reopen(closed)
    }

    /// Brings back tabs that were closed together, also when others were closed since. The tab in view stays.
    public mutating func reopen(_ ids: Set<TabID>) -> [TabID] {
        guard let index = recentlyClosed.lastIndex(where: { !ids.isDisjoint(with: $0.ids) }) else { return [] }
        var closed = recentlyClosed.remove(at: index)
        let view = activeID
        closed.active = nil
        let back = reopen(closed)
        activeID = view ?? activeID
        return back
    }

    private mutating func reopen(_ closed: ClosedTabs) -> [TabID] {
        for id in closed.ids where self[id] == nil { restore(id, from: closed.before) }
        let ids = closed.ids.filter { self[$0] != nil }
        // Not for tabs that closed in the background: those come back there.
        if let id = closed.active.flatMap({ ids.contains($0) ? $0 : nil }) ?? (ids.count == 1 ? ids[0] : nil) { show(id) }
        return ids
    }

    /// Puts a tab back beside the ones that were its neighbours, wherever those are now.
    private mutating func restore(_ id: TabID, from old: TabTree) {
        guard let unit = old.unit(of: id), let tab = unit.tabs.first(where: { $0.id == id }) else { return }
        // Its split view still has pages.
        if let layout = unit.split, let mate = unit.ids.first(where: { self[$0] != nil }), let now = tree.unit(of: mate),
            Set(now.ids).isSubset(of: unit.ids)
        {
            var next = layout
            for other in layout.panes where other != id && self[other] == nil { next.remove(other) }
            tree.mapUnits { $0.ids.contains(mate) ? TabTree.Unit($0.tabs + [tab], split: next) : $0 }
            return
        }

        func place(among old: [[TabID]], now: [[TabID]]) -> Int {
            let index = old.firstIndex { $0.contains(id) } ?? 0
            for before in old[..<index].reversed() {
                if let place = now.firstIndex(where: { !$0.filter(before.contains).isEmpty }) { return place + 1 }
            }
            return 0
        }
        let alone = TabTree.Unit(tab)
        if old.aside.contains(where: { $0.ids.contains(id) }) { return tree.aside.append(alone) }
        if old.pinned.contains(where: { $0.ids.contains(id) }) {
            return tree.pinned.insert(alone, at: place(among: old.pinned.map(\.ids), now: tree.pinned.map(\.ids)))
        }
        guard let item = old.items.first(where: { $0.units.contains { $0.ids.contains(id) } }) else { return }
        if case .group(let group) = item {
            if self[group: group.group.id] == nil {
                let index = place(
                    among: old.items.map { $0.units.flatMap(\.ids) }, now: tree.items.map { $0.units.flatMap(\.ids) })
                tree.items.insert(.group(TabTree.Group(group: group.group, units: [])), at: index)
            }
            tree.update(group.group.id) {
                $0.units.insert(alone, at: place(among: group.units.map(\.ids), now: $0.units.map(\.ids)))
            }
        } else {
            let index = place(among: old.items.map { $0.units.flatMap(\.ids) }, now: tree.items.map { $0.units.flatMap(\.ids) })
            tree.items.insert(.unit(alone), at: index)
        }
    }

    // MARK: Going to a tab

    /// Every way to a tab ends here. An earlier one returns to its place in the list.
    private mutating func show(_ id: TabID, at now: Date = .now) {
        if let old = activeID, old != id, self[old] != nil { tree.update(old) { $0.lastUsed = now } }
        activeID = id
        tree.mapUnits { unit in
            guard unit.ids.contains(id) else { return unit }
            var unit = unit
            unit.split?.lastActive = id
            // The active page is never a folded one.
            unit.split?.unfold(id)
            for index in unit.tabs.indices {
                unit.tabs[index].isEarlier = false
                unit.tabs[index].lastUsed = now
            }
            return unit
        }
    }

    public mutating func select(_ id: TabID, at now: Date = .now) {
        guard self[id] != nil else { return }
        show(id, at: now)
    }

    /// A click on a split view goes to the page that was used last in it.
    public func landing(for id: TabID) -> TabID {
        guard let split = split(of: id) else { return id }
        if let activeID, split.contains(activeID) { return id }
        return split.lastActive ?? (split.isFolded(id) ? split.open.first : nil) ?? id
    }

    /// Cmd+1 to Cmd+8 pick what stands there in the list, Cmd+9 always the last one.
    public mutating func select(shortcut number: Int) {
        let units = outline().units
        guard !units.isEmpty, (1...9).contains(number) else { return }
        if number == 9 { show(landing(for: units[units.count - 1].tabs[0])) }
        if number <= units.count, number < 9 { show(landing(for: units[number - 1].tabs[0])) }
    }

    /// Goes through what can be seen, also through the pages of a split view.
    public mutating func selectNeighbor(offset: Int) {
        let order = outline().tabs
        guard let activeID, let index = order.firstIndex(of: activeID) else { return lastOwn.map { show($0) } ?? () }
        let count = order.count
        show(order[((index + offset) % count + count) % count])
    }

    // MARK: Moving and pinning

    public func slot(of id: TabID) -> TabSlot? {
        func index(_ units: [TabTree.Unit]) -> Int? { units.filter(\.isVisible).firstIndex { $0.ids.contains(id) } }
        if let index = index(tree.pinned) { return TabSlot(.pinned, index) }
        for case .group(let group) in tree.items {
            if let index = index(group.units) { return TabSlot(.group(group.group.id), index) }
        }
        return tree.items.filter(\.isVisible).firstIndex { $0.units.contains { $0.ids.contains(id) } }.map { TabSlot(.list, $0) }
    }

    public mutating func move(_ id: TabID, to slot: TabSlot) { move([id], to: slot) }

    /// Moves tabs there together, in the order they have. A split view always moves as a whole.
    /// A tab of a task is the person's own from then on.
    /// - Parameter keepsEmptyGroups: While dragging, a group that lost its last tab waits for it to come back.
    public mutating func move(_ ids: [TabID], to slot: TabSlot, keepsEmptyGroups: Bool = false) {
        let moving = Set(ids)
        var units: [TabTree.Unit] = []
        var next = tree
        next.mapUnits { unit in
            guard !moving.isDisjoint(with: unit.ids) else { return unit }
            var unit = unit
            for index in unit.tabs.indices {
                unit.tabs[index].isEarlier = false
                unit.tabs[index].task = nil
            }
            units.append(unit)
            return nil
        }
        guard !units.isEmpty else { return }
        switch slot.section {
        case .pinned:
            next.pinned.insert(contentsOf: units, at: min(max(slot.index, 0), next.pinned.count))
        case .list:
            let place = TabTree.position(slot.index, in: next.items, isVisible: \.isVisible)
            next.items.insert(contentsOf: units.map(TabTree.Item.unit), at: place)
        case .group(let id):
            guard next.groups.contains(where: { $0.id == id }) else { return }
            next.update(id) {
                $0.units.insert(contentsOf: units, at: TabTree.position(slot.index, in: $0.units, isVisible: \.isVisible))
            }
        }
        if !keepsEmptyGroups { next.removeEmptyGroups() }
        if next != tree { tree = next }
    }

    /// - Parameter index: Among loose tabs and groups, counted without this group.
    public mutating func move(_ id: TabGroup.ID, to index: Int) {
        guard let from = tree.items.firstIndex(where: { $0.groupID == id }) else { return }
        var next = tree
        let item = next.items.remove(at: from)
        next.items.insert(item, at: TabTree.position(index, in: next.items, isVisible: \.isVisible))
        if next != tree { tree = next }
    }

    public mutating func removeEmptyGroups() { tree.removeEmptyGroups() }

    /// Moves to a place counted over all tabs, the way a web engine counts them. Between two tabs of a group
    /// it joins the group.
    public mutating func move(_ id: TabID, toIndex index: Int, isPinned: Bool) {
        let others = tabs.filter { $0.id != id }
        let index = max(index, isPinned ? 0 : others.count(where: \.isPinned))
        guard others.indices.contains(index), others[index].isPinned == isPinned else {
            return move(id, to: isPinned ? TabSlot(.pinned, .max) : TabSlot(.list, .max))
        }
        var rest = self
        rest.tree.mapUnits { $0.ids.contains(id) ? nil : $0 }
        let next = others[index]
        guard let slot = rest.slot(of: next.id) else { return }
        if let group = next.groupID, index == 0 || others[index - 1].groupID != group {
            let place = rest.tree.items.filter(\.isVisible).firstIndex { $0.groupID == group }
            move(id, to: TabSlot(.list, place ?? .max))
        } else {
            move(id, to: slot)
        }
    }

    /// Pinning adds to the end of the pinned tabs. Unpinning puts the tab first in the list.
    public mutating func setPinned(_ isPinned: Bool, _ id: TabID) { setPinned(isPinned, [id]) }

    public mutating func setPinned(_ isPinned: Bool, _ ids: [TabID]) {
        let ids = ids.filter { self[$0].map { $0.isPinned != isPinned } ?? false }
        move(ids, to: TabSlot(isPinned: isPinned, index: isPinned ? pinned.count : 0))
    }

    /// An App is pinned and has an address to go back to. Nil makes it an ordinary pinned tab.
    public mutating func setHome(_ home: URL?, _ id: TabID) {
        if home != nil { setPinned(true, id) }
        tree.update(id) { $0.home = home }
    }

    /// One step up or down in the list, as it is shown: into an open group, through it and out again.
    public mutating func shift(_ ids: [TabID], by offset: Int) {
        guard let first = tabs.first(where: { ids.contains($0.id) }), let slot = slot(of: first.id) else { return }
        let outline = outline(without: Set(tabs.filter { ids.contains($0.id) }.map(\.id)))
        var slots: [TabSlot] = []
        if first.isPinned {
            slots = (0...outline.pinned.count).map { TabSlot(.pinned, $0) }
        } else {
            var top = 0
            // What comes after the New Tab button is Earlier.
            for row in outline.rows.prefix(while: { $0 != .newTab }) {
                switch row {
                case .unit(let unit) where unit.group == nil:
                    slots.append(TabSlot(.list, top))
                    top += 1
                case .group(let id, _, let isFolded, let count):
                    slots.append(TabSlot(.list, top))
                    top += 1
                    guard !isFolded || slot.section == .group(id) else { continue }
                    let units = outline.rows.count { if case .unit(let unit) = $0 { unit.group == id } else { false } }
                    slots += (0...(isFolded ? count : units)).map { TabSlot(.group(id), $0) }
                case .unit, .newTab, .earlier: break
                }
            }
            slots.append(TabSlot(.list, top))
        }
        guard let index = slots.firstIndex(of: slot), slots.indices.contains(index + offset) else { return }
        move(ids, to: slots[index + offset])
    }

    /// Undoes a drag: the order, groups and split views of before, with what the pages did meanwhile.
    public mutating func arrange(like old: TabList) {
        guard Set(old.tabs.map(\.id)) == Set(tabs.map(\.id)) else { return removeEmptyGroups() }
        let now = Dictionary(uniqueKeysWithValues: tabs.map { ($0.id, $0) })
        var next = old.tree
        next.mapUnits { unit in
            var unit = unit
            for index in unit.tabs.indices { unit.tabs[index] = now[unit.tabs[index].id] ?? unit.tabs[index] }
            return unit
        }
        // A task may have opened something meanwhile.
        next.aside = tree.aside
        tree = next
    }

    /// Undoes a change that was made a while ago: everything goes back to its place then. What was closed since stays
    /// closed, and what was opened since comes after the rest.
    public mutating func goBack(to old: TabList) {
        let now = Dictionary(uniqueKeysWithValues: tabs.map { ($0.id, $0) })
        var next = old.tree
        next.mapUnits { unit in
            guard var left = unit.without(Set(unit.ids.filter { now[$0] == nil })) else { return nil }
            for index in left.tabs.indices { left.tabs[index] = now[left.tabs[index].id] ?? left.tabs[index] }
            return left
        }
        next.removeEmptyGroups()
        let known = Set(old.tabs.map(\.id))
        // One that belonged to a task then goes back there.
        let wasAside = Dictionary(uniqueKeysWithValues: old.aside.map { ($0.id, $0.task) })
        next.aside = tree.aside
        for var tab in tabs where !known.contains(tab.id) {
            tab.task = wasAside[tab.id] ?? nil
            if tab.task == nil { next.items.append(.unit(TabTree.Unit(tab))) } else { next.aside.append(TabTree.Unit(tab)) }
        }
        tree = next
    }

    // MARK: Tabs of tasks

    public func tabs(ofTask task: String) -> [TabID] { aside.filter { $0.task == task }.map(\.id) }

    /// Tabs that lie in the list belong to a task from now on. A split view goes along as a whole.
    public mutating func setAside(_ ids: [TabID], for task: String) {
        let moving = Set(ids)
        var units: [TabTree.Unit] = []
        var next = tree
        next.mapUnits { unit in
            guard !moving.isDisjoint(with: unit.ids) else { return unit }
            var unit = unit
            for index in unit.tabs.indices { unit.tabs[index].task = task }
            units.append(unit)
            return nil
        }
        next.removeEmptyGroups()
        next.aside += units
        if next != tree { tree = next }
    }

    /// The person wants to have them. They come beside the tab they were opened from, or at the end.
    public mutating func keep(_ ids: [TabID]) {
        let moving = Set(ids)
        for var unit in tree.aside where !moving.isDisjoint(with: unit.ids) {
            tree.aside.removeAll { $0.ids == unit.ids }
            for index in unit.tabs.indices { unit.tabs[index].task = nil }
            insert(unit, nextTo: unit.tabs.lazy.compactMap(\.opener).first)
        }
    }

    /// Nothing lists these any more: AI is off, or their chat is gone. They become the person's, together in one group.
    /// - Parameter name: What the chat of a task was called.
    public mutating func keepAll(where isLost: (String) -> Bool = { _ in true }, name: (String) -> String) {
        var tasks: [String] = []
        for task in aside.compactMap(\.task) where isLost(task) && !tasks.contains(task) { tasks.append(task) }
        for task in tasks {
            let ids = tabs(ofTask: task)
            move(ids, to: TabSlot(.list, .max))
            if ids.count > 1 { group(ids, name: name(task)) }
        }
    }

    /// Every task of an older version has its tabs now.
    public mutating func didMoveTasks() { isFromBeforeTasks = false }

    // MARK: Groups

    /// Puts tabs into a new group where the first of them is.
    @discardableResult
    public mutating func group(
        _ ids: [TabID], name: String = "", color: TabGroup.Color? = nil, id: TabGroup.ID = TabGroup.ID()
    ) -> TabGroup.ID? {
        move(aside.map(\.id).filter(Set(ids).contains), to: TabSlot(.list, .max))
        let ids = tabs.map(\.id).filter(Set(ids).contains)
        // Whoever groups tabs from Earlier uses them again.
        for id in ids where self[id]?.isEarlier == true { tree.update(id) { $0.isEarlier = false } }
        guard let first = ids.first, let slot = slot(of: first) else { return nil }
        let group = TabGroup(id: id, name: name, color: color ?? nextColor)
        // Beside the group the first one was in, or on top of the list for pinned tabs.
        var index = 0
        switch slot.section {
        case .pinned: break
        case .list: index = tree.items.firstIndex { $0.units.contains { $0.ids.contains(first) } } ?? 0
        case .group(let id): index = (tree.items.firstIndex { $0.groupID == id } ?? -1) + 1
        }
        tree.items.insert(.group(TabTree.Group(group: group, units: [])), at: index)
        move(ids, to: TabSlot(.group(group.id), 0))
        return group.id
    }

    /// The first color no other group has.
    private var nextColor: TabGroup.Color {
        let used = groups.map(\.color)
        return TabGroup.Color.allCases.first { !used.contains($0) }
            ?? TabGroup.Color.allCases[groups.count % TabGroup.Color.allCases.count]
    }

    public mutating func add(_ ids: [TabID], to group: TabGroup.ID) { move(ids, to: TabSlot(.group(group), .max)) }

    /// Takes tabs out of their group and puts them below it.
    public mutating func removeFromGroup(_ ids: [TabID]) {
        for id in ids.reversed() {
            guard let group = self[id]?.groupID,
                let index = tree.items.filter(\.isVisible).firstIndex(where: { $0.groupID == group })
            else { continue }
            move(id, to: TabSlot(.list, index + 1))
        }
    }

    /// The tabs stay where they are, without the group.
    public mutating func ungroup(_ id: TabGroup.ID) {
        tree.items = tree.items.flatMap { $0.groupID == id ? $0.units.map(TabTree.Item.unit) : [$0] }
    }

    public mutating func rename(_ id: TabGroup.ID, _ name: String) { tree.update(id) { $0.group.name = name } }
    public mutating func setColor(_ color: TabGroup.Color, _ id: TabGroup.ID) { tree.update(id) { $0.group.color = color } }
    public mutating func setFolded(_ isFolded: Bool, _ id: TabGroup.ID) { tree.update(id) { $0.group.isFolded = isFolded } }

    /// What an extension made of the groups. `tabs` are the ones the web engine has: the others stay where they are.
    ///
    /// A split view belongs to a group as a whole, so one of its pages takes the others with it.
    public mutating func follow(_ wishes: [GroupWish], of known: Set<TabID>) {
        for wish in wishes {
            let ids = wish.tabs.filter { known.contains($0) && self[$0] != nil }
            guard !ids.isEmpty else { continue }
            if groups.contains(where: { $0.id == wish.id }) {
                add(ids.filter { self[$0]?.groupID != wish.id }, to: wish.id)
            } else {
                group(ids, name: "", color: wish.color, id: wish.id)
            }
            tree.update(wish.id) {
                $0.group.name = wish.name
                $0.group.color = wish.color
                $0.group.isFolded = wish.isFolded
            }
        }
        let wished = Dictionary(
            wishes.flatMap { wish in wish.tabs.map { ($0, wish.id) } }, uniquingKeysWith: { first, _ in first })
        let gone = tabs.filter { tab in
            guard known.contains(tab.id), let group = tab.groupID else { return false }
            return !(tree.unit(of: tab.id)?.ids ?? []).contains { wished[$0] == group }
        }
        removeFromGroup(gone.map(\.id))
    }

    // MARK: Split view

    /// The split view this tab is in.
    /// The pages of every split view, by each of its tabs. For all tabs at once: `split(of:)` goes through the whole list.
    var splitPanes: [TabID: [TabID]] {
        var found: [TabID: [TabID]] = [:]
        func add(_ units: [TabTree.Unit]) {
            for unit in units { if let panes = unit.split?.panes { for id in unit.ids { found[id] = panes } } }
        }
        add(tree.pinned)
        for item in tree.items { add(item.units) }
        add(tree.aside)
        return found
    }

    public func split(of id: TabID?) -> SplitLayout? { id.flatMap { tree.unit(of: $0)?.split } }

    /// Puts tabs side by side where the first of them is. They must be two to four.
    @discardableResult
    public mutating func openSideBySide(_ ids: [TabID]) -> Bool {
        let known = ids.filter { self[$0] != nil }
        guard (2...SplitLayout.limit).contains(known.count), Set(known).count == known.count else { return false }
        join(known, layout: SplitLayout(known), at: known[0])
        return true
    }

    /// Puts a tab, or a whole split view, beside a page.
    @discardableResult
    public mutating func split(_ ids: [TabID], _ edge: SplitEdge, of target: TabID) -> Bool {
        guard let layout = splitting(ids, edge, of: target) else { return false }
        join(layout.panes, layout: layout, at: target)
        return true
    }

    /// What `split` would make, for showing it before letting go.
    public func splitting(_ ids: [TabID], _ edge: SplitEdge, of target: TabID) -> SplitLayout? {
        guard self[target] != nil, !ids.isEmpty, ids.allSatisfy({ self[$0] != nil }) else { return nil }
        var layout = split(of: target) ?? SplitLayout([target])
        if ids.count == 1, layout.contains(ids[0]) {
            layout.move(ids[0], edge, of: target)
            return layout
        }
        guard !ids.contains(where: layout.contains), layout.panes.count + ids.count <= SplitLayout.limit else { return nil }
        // Later ones follow the first, so they keep their order.
        var last = target
        for (index, id) in ids.enumerated() {
            guard layout.insert(id, index == 0 ? edge : edge == .left ? .right : edge == .top ? .bottom : edge, of: last) else {
                return nil
            }
            last = id
        }
        return layout
    }

    private mutating func join(_ ids: [TabID], layout: SplitLayout, at place: TabID) {
        // Beside a page of the person, the page of a task is theirs too.
        if self[place]?.task != nil, ids.contains(where: { self[$0]?.task == nil }) { keep([place]) }
        let members = ids.compactMap { self[$0] }
        var layout = layout
        layout.lastActive = activeID.flatMap { layout.contains($0) ? $0 : nil }
        let others = Set(ids).subtracting([place])
        tree.mapUnits { unit in
            // The place keeps its own unit, which takes in the others.
            guard let rest = unit.without(others) else { return nil }
            guard unit.ids.contains(place) else { return rest }
            return TabTree.Unit(members, split: layout)
        }
        tree.removeEmptyGroups()
        // Pages in view are in use.
        if let activeID, layout.contains(activeID) { show(activeID) }
    }

    /// Turns a split view back into tabs, where it was.
    public mutating func separate(_ id: TabID) {
        guard let unit = tree.unit(of: id), unit.split != nil else { return }
        let alone = unit.tabs.map { TabTree.Unit($0) }
        func apart(_ units: [TabTree.Unit]) -> [TabTree.Unit] { units.flatMap { $0 == unit ? alone : [$0] } }
        tree.pinned = apart(tree.pinned)
        tree.items = tree.items.flatMap { item -> [TabTree.Item] in
            switch item {
            case .unit(let other): return other == unit ? alone.map(TabTree.Item.unit) : [item]
            case .group(var group):
                group.units = apart(group.units)
                return [.group(group)]
            }
        }
    }

    /// Takes one page out of its split view. It becomes a tab right after it.
    public mutating func takeOut(_ id: TabID) {
        guard let unit = tree.unit(of: id), unit.split != nil, let tab = unit.tabs.first(where: { $0.id == id }),
            let rest = unit.without([id])
        else { return }
        func apart(_ units: [TabTree.Unit]) -> [TabTree.Unit] { units.flatMap { $0 == unit ? [rest, TabTree.Unit(tab)] : [$0] } }
        tree.pinned = apart(tree.pinned)
        tree.items = tree.items.flatMap { item -> [TabTree.Item] in
            switch item {
            case .unit(let other): return other == unit ? [.unit(rest), .unit(TabTree.Unit(tab))] : [item]
            case .group(var group):
                group.units = apart(group.units)
                return [.group(group)]
            }
        }
    }

    /// Changes sizes and places inside a split view. It must have the same pages.
    public mutating func setLayout(_ layout: SplitLayout) {
        tree.mapUnits { unit in
            guard let old = unit.split, old.id == layout.id, Set(old.panes) == Set(layout.panes) else { return unit }
            var next = layout
            next.lastActive = old.lastActive
            return TabTree.Unit(unit.tabs, split: next)
        }
    }

    // MARK: Earlier

    /// Moves what was not used for `age` to the Earlier section. Nothing is closed, and pinned tabs stay.
    /// - Parameters:
    ///   - age: Nil turns it off, and everything returns to its place.
    ///   - keeping: Tabs that are busy: playing, in a call, or with unsent text.
    public mutating func sweep(olderThan age: TimeInterval?, now: Date = .now, keeping: Set<TabID> = []) {
        var next = tree
        next.mapUnits { unit in
            var unit = unit
            let isOld =
                age.map { age in unit.tabs.allSatisfy { now.timeIntervalSince($0.lastUsed) >= age } } ?? false
                && !unit.ids.contains { $0 == activeID || keeping.contains($0) }
            for index in unit.tabs.indices { unit.tabs[index].isEarlier = isOld }
            return unit
        }
        if next.flat != tabs { tree = next }
    }

    /// The tabs a sweep would move, to ask first whether they are busy.
    public func old(olderThan age: TimeInterval, now: Date = .now) -> [TabID] {
        tabs.filter { !$0.isPinned && !$0.isEarlier && $0.id != activeID && now.timeIntervalSince($0.lastUsed) >= age }.map(\.id)
    }

    // MARK: From another window

    /// Tabs that were in another window, with the same identity. Pinned ones stay pinned, a split view stays together.
    /// - Parameters:
    ///   - activates: Shows the first one.
    ///   - keepsTasks: The task moves, and its tabs with it. Otherwise the person moved them, and has them now.
    public mutating func take(
        _ moved: [BrowserTab], split: SplitLayout? = nil, activates: Bool = true, keepsTasks: Bool = false, at now: Date = .now
    ) {
        let moved = moved.filter { self[$0.id] == nil }
        guard let first = moved.first else { return }
        for var tab in moved {
            let isPinned = tab.isPinned
            tab.isPinned = false
            tab.groupID = nil
            tab.isEarlier = false
            tab.opener = nil
            if keepsTasks, tab.task != nil {
                tree.aside.append(TabTree.Unit(tab))
                continue
            }
            tab.task = nil
            tree.items.append(.unit(TabTree.Unit(tab)))
            if isPinned { setPinned(true, tab.id) }
        }
        let ids = moved.map(\.id)
        if let split, Set(split.panes) == Set(ids) { join(ids, layout: split, at: first.id) }
        if activates { show(split.map(\.lastActive).flatMap { $0 } ?? first.id, at: now) }
    }

    // MARK: Page updates

    public mutating func update(_ id: TabID, url: URL?, title: String) {
        guard let tab = self[id], tab.url != url || tab.title != title else { return }
        tree.update(id) {
            $0.url = url
            $0.title = title
        }
    }
}

// MARK: - Saving

/// What a restart needs. Stage 1B decides when it is written.
extension TabList: Codable {
    private enum CodingKeys: String, CodingKey { case tree, active, aside }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        tree = try values.decode(TabTree.self, forKey: .tree)
        let aside = try values.decodeIfPresent([TabTree.Unit].self, forKey: .aside)
        isFromBeforeTasks = aside == nil
        tree.aside = aside ?? []
        tabs = tree.flat
        self.aside = tree.flatAside
        activeID = try values.decodeIfPresent(TabID.self, forKey: .active).flatMap { id in
            tree.unit(of: id) == nil ? nil : id
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(tree, forKey: .tree)
        if !isFromBeforeTasks || !tree.aside.isEmpty { try values.encode(tree.aside, forKey: .aside) }
        try values.encodeIfPresent(activeID, forKey: .active)
    }
}
