import CoreGraphics

/// What a tab that is held over the list is about to do. Over the pages, `SplitDrop` says it.
public enum TabAim: Equatable, Sendable {
    /// The others make room for it.
    case order
    /// Nothing yet. The order changes when the hand is still or lets go.
    case wait
    /// The pointer is in the middle of this row, which stays where it is. After a moment it becomes the target.
    case onto(TabOutline.RowID)

    /// In points per second. Whoever goes through the list faster than this wants to change the order.
    public static let slow: CGFloat = 300
    /// In seconds, with a hand that is nearly still.
    public static let pause = 0.3
    /// How far a hand moves that is nearly still.
    public static let tremble: CGFloat = 4

    /// - Parameters:
    ///   - point: The pointer, in the list.
    ///   - speed: Of the pointer, in points per second.
    ///   - held: What is dragged. Its gap is a row of the list.
    ///   - current: What was found last. A row that is aimed at stays so for a little longer, so it does not flicker.
    ///   - takes: Whether something can lie side by side with this item at all: an empty tab cannot.
    public static func find(
        at point: CGPoint, speed: CGFloat, held: [TabID], in outline: TabOutline, _ frames: TabFrames, isVertical: Bool,
        current: TabAim? = nil, takes: (TabOutline.Unit) -> Bool = { _ in true }
    ) -> TabAim {
        // The pinned tiles are small and close to each other, so they only change their order.
        if outline.pinned.contains(where: { !Set($0.tabs).isDisjoint(with: held) }) { return .order }
        func range(_ id: TabOutline.RowID) -> ClosedRange<CGFloat>? {
            frames.rows[id].map { isVertical ? $0.minY...$0.maxY : $0.minX...$0.maxX }
        }
        let position = isVertical ? point.y : point.x
        var own: CGFloat?
        var under: TabOutline.Row?
        var isInside = false
        for row in outline.rows {
            guard let range = range(row.id) else { continue }
            // What comes after them is no place for a tab.
            if row.id == .newTab {
                isInside = isInside && position < range.lowerBound
                break
            }
            if position >= range.lowerBound { isInside = true }
            if range.contains(position) { under = row }
            if case .unit(let unit) = row, !Set(unit.tabs).isDisjoint(with: held) {
                own = (range.lowerBound + range.upperBound) / 2
            }
        }
        guard isInside else { return .order }
        // Between two rows.
        guard let under else { return speed < slow ? .wait : .order }
        guard case .unit(let unit) = under, let range = range(under.id) else { return .order }
        let part = (position - range.lowerBound) / max(range.upperBound - range.lowerBound, 1)
        if current == .onto(under.id), (0.2...0.8).contains(part) { return .onto(under.id) }
        guard speed < slow else { return .order }
        if !Set(unit.tabs).isDisjoint(with: held) { return .wait }
        guard takes(unit) else { return .order }
        if (0.25...0.75).contains(part) { return .onto(under.id) }
        // Past its middle, seen from where the held tab comes from, it changes places as always. Before it, the hand may
        // be on its way to the middle.
        guard let own else { return .order }
        let isPast = own < range.lowerBound ? part > 0.75 : part < 0.25
        return isPast ? .order : .wait
    }
}

extension TabFrames {
    /// Shows an item as it will look when more pages lie in it.
    /// - Returns: Where the new ones will be.
    public mutating func makeRoom(for count: Int, in unit: TabOutline.Unit) -> [CGRect] {
        guard let frame = rows[.unit(unit.id)] else { return [] }
        let width = frame.width / CGFloat(unit.tabs.count + count)
        func part(_ index: Int) -> CGRect {
            CGRect(x: frame.minX + CGFloat(index) * width, y: frame.minY, width: width, height: frame.height)
        }
        for (index, id) in unit.tabs.enumerated() { tabs[id] = part(index) }
        return (0..<count).map { part(unit.tabs.count + $0) }
    }
}
