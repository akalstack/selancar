import Foundation

/// The tab list as it is shown: what is folded or put away is not in it. Both layouts draw the same outline.
public struct TabOutline: Equatable, Sendable {
    /// One item that can be clicked: a tab, or a split view with its pages.
    public struct Unit: Equatable, Sendable, Identifiable {
        public var tabs: [TabID]
        public var group: TabGroup.ID?
        /// The first tab stands for the item. It stays the same while others join.
        public var id: TabID { tabs[0] }
    }

    public enum Row: Equatable, Sendable {
        case unit(Unit)
        case group(TabGroup.ID, name: String, isFolded: Bool, count: Int)
        case newTab
        /// The folded section with tabs that were not used for a while.
        case earlier(count: Int, isOpen: Bool)

        public var id: RowID {
            switch self {
            case .unit(let unit): .unit(unit.id)
            case .group(let id, _, _, _): .group(id)
            case .newTab: .newTab
            case .earlier: .earlier
            }
        }
    }

    public enum RowID: Hashable, Sendable {
        case unit(TabID), group(TabGroup.ID), newTab, earlier
    }

    public var pinned: [Unit] = []
    public var rows: [Row] = []
    /// The tabs of every group, also of a folded one. A folded group counts as all of them.
    public var members: [TabGroup.ID: [TabID]] = [:]

    /// Every item, without the Earlier section.
    public var units: [Unit] {
        var units = pinned
        for row in rows {
            if case .earlier = row { break }
            if case .unit(let unit) = row { units.append(unit) }
        }
        return units
    }

    /// Every tab that can be seen, without the Earlier section.
    public var tabs: [TabID] { units.flatMap(\.tabs) }

    /// Everything the arrow keys can reach, from the top.
    public var rowIDs: [RowID] { pinned.map { .unit($0.id) } + rows.map(\.id) }

    /// The tabs a row stands for.
    public func tabs(of row: RowID) -> [TabID] {
        switch row {
        case .unit(let id): allUnits.first { $0.id == id }?.tabs ?? []
        case .group(let id): members[id] ?? []
        case .newTab, .earlier: []
        }
    }

    public func row(of tab: TabID) -> RowID? { allUnits.first { $0.tabs.contains(tab) }.map { .unit($0.id) } }

    /// Also those in the Earlier section.
    public var allUnits: [Unit] { pinned + rows.compactMap { if case .unit(let unit) = $0 { unit } else { nil } } }
}

extension TabList {
    /// - Parameters:
    ///   - held: What is being dragged, left out to find the place for it.
    ///   - foldedForDrag: A group that is dragged travels folded.
    public func outline(
        isEarlierOpen: Bool = false, without held: Set<TabID> = [], withoutGroup heldGroup: TabGroup.ID? = nil,
        foldedForDrag: TabGroup.ID? = nil
    ) -> TabOutline {
        var outline = TabOutline()
        func shown(_ units: [TabTree.Unit], in group: TabGroup.ID?) -> [TabOutline.Unit] {
            units.filter { $0.isVisible && held.isDisjoint(with: $0.ids) }.map { TabOutline.Unit(tabs: $0.ids, group: group) }
        }
        outline.pinned = shown(tree.pinned, in: nil)
        for item in tree.items where item.isVisible {
            switch item {
            case .unit(let unit): outline.rows += shown([unit], in: nil).map(TabOutline.Row.unit)
            case .group(let group):
                let id = group.group.id
                guard id != heldGroup else { continue }
                let isFolded = group.group.isFolded || foldedForDrag == id
                let units = shown(group.units, in: id)
                outline.members[id] = group.units.filter(\.isVisible).flatMap(\.ids)
                outline.rows.append(
                    .group(id, name: group.group.displayName, isFolded: isFolded, count: outline.members[id]!.count))
                // The tab in view is never hidden, so it is always clear where one is.
                outline.rows += units.filter { unit in
                    !isFolded || (foldedForDrag != id && activeID.map(unit.tabs.contains) ?? false)
                }
                .map(TabOutline.Row.unit)
            }
        }
        outline.rows.append(.newTab)
        let earlier = tree.items.flatMap(\.units).filter { !$0.isVisible }
        if !earlier.isEmpty {
            outline.rows.append(.earlier(count: earlier.reduce(0) { $0 + $1.tabs.count }, isOpen: isEarlierOpen))
            if isEarlierOpen {
                outline.rows += earlier.filter { held.isDisjoint(with: $0.ids) }.map {
                    .unit(TabOutline.Unit(tabs: $0.ids, group: nil))
                }
            }
        }
        return outline
    }
}
