/// Several tabs chosen at once, as files are in Finder. The page in view does not change.
public struct TabSelection: Equatable, Sendable {
    public private(set) var ids: Set<TabID> = []
    /// Where a range begins.
    private var anchor: TabOutline.RowID?
    /// Where the arrow keys are, while the tab list has the keyboard.
    public private(set) var cursor: TabOutline.RowID?

    public init() {}

    public var isEmpty: Bool { ids.isEmpty }

    /// What an action on this tab is about: the whole selection when the tab is in it, else its own item.
    public func targets(for id: TabID, in outline: TabOutline) -> [TabID] {
        ids.contains(id) ? Array(ids) : outline.row(of: id).map(outline.tabs(of:)) ?? [id]
    }

    // MARK: Pointer

    /// Shift-click: everything from the tab in view, or from the last tab that was added, to this row.
    public mutating func extend(to row: TabOutline.RowID, in outline: TabOutline, active: TabID?) {
        let start = anchor ?? active.flatMap(outline.row(of:)) ?? row
        anchor = start
        cursor = row
        ids = Set(Self.range(from: start, to: row, in: outline))
    }

    /// Command-click: adds a row or takes it away. The first one joins the tab in view.
    public mutating func toggle(_ row: TabOutline.RowID, in outline: TabOutline, active: TabID?) {
        let tabs = Set(outline.tabs(of: row))
        guard !tabs.isEmpty else { return }
        let current = active.flatMap(outline.row(of:))
        if ids.isEmpty, let current, current != row { ids = Set(outline.tabs(of: current)) }
        if tabs.isSubset(of: ids) { ids.subtract(tabs) } else { ids.formUnion(tabs) }
        anchor = row
        cursor = row
        // Only the tab in view is left: that is no selection.
        if let current, ids == Set(outline.tabs(of: current)) { ids = [] }
    }

    public mutating func selectAll(in outline: TabOutline) { ids = Set(outline.tabs) }

    public mutating func clear() {
        ids = []
        anchor = nil
    }

    // MARK: Keyboard

    public mutating func beginKeyboard(in outline: TabOutline, active: TabID?) {
        if cursor == nil || !outline.rowIDs.contains(cursor!) {
            cursor = active.flatMap(outline.row(of:)) ?? outline.rowIDs.first
        }
    }

    public mutating func endKeyboard() { cursor = nil }

    public mutating func point(at row: TabOutline.RowID) { cursor = row }

    /// The arrow keys. With Shift they take along what they pass.
    public mutating func moveCursor(by offset: Int, extending: Bool, in outline: TabOutline, active: TabID?) {
        beginKeyboard(in: outline, active: active)
        let rows = outline.rowIDs
        guard let cursor, let index = rows.firstIndex(of: cursor) else { return }
        let next = rows[min(max(index + offset, 0), rows.count - 1)]
        if extending {
            if anchor == nil || ids.isEmpty { anchor = cursor }
            ids = Set(Self.range(from: anchor!, to: next, in: outline))
        } else {
            clear()
        }
        self.cursor = next
    }

    /// Tabs that are gone are not selected any more.
    public mutating func keep(_ existing: Set<TabID>, in outline: TabOutline) {
        ids.formIntersection(existing)
        if let row = cursor, !outline.rowIDs.contains(row) { cursor = nil }
        if let row = anchor, !outline.rowIDs.contains(row) { anchor = nil }
    }

    private static func range(from a: TabOutline.RowID, to b: TabOutline.RowID, in outline: TabOutline) -> [TabID] {
        let rows = outline.rowIDs
        guard let first = rows.firstIndex(of: a), let last = rows.firstIndex(of: b) else { return outline.tabs(of: b) }
        return rows[min(first, last)...max(first, last)].flatMap { row -> [TabID] in
            // The heading of an open group stands for its tabs only when it is an end of the range.
            if case .group(let id) = row, row != a, row != b, !outline.isFolded(id) { return [] }
            return outline.tabs(of: row)
        }
    }
}

extension TabOutline {
    public func isFolded(_ id: TabGroup.ID) -> Bool {
        rows.contains { if case .group(id, _, let isFolded, _) = $0 { isFolded } else { false } }
    }
}
