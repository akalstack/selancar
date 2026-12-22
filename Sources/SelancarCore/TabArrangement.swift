import CoreGraphics

/// Where every tab goes. The tab strip draws whatever an arrangement says, so horizontal tabs
/// need a second arrangement and not a second tab strip.
public protocol TabArrangement: Sendable {
    func frames(pinned: [TabID], regular: [TabID]) -> TabFrames
    /// The slot nearest to a dragged tab. Counts leave out the dragged tab.
    func slot(forCenter center: CGPoint, pinnedCount: Int, regularCount: Int) -> TabSlot
    /// How far a dragged tab may go before it starts to resist.
    func dragBounds(contentSize: CGSize) -> CGRect
}

public struct TabFrames: Equatable, Sendable {
    public var tabs: [TabID: CGRect]
    public var newTabButton: CGRect
    public var size: CGSize
}

/// Tabs in the sidebar: pinned tabs as a grid of tiles, the rest as rows below.
public struct VerticalTabArrangement: TabArrangement, Equatable {
    public var width: CGFloat
    public var rowHeight: CGFloat = 36
    public var tileHeight: CGFloat = 40
    public var minimumTileWidth: CGFloat = 48
    public var gap: CGFloat = 4
    public var sectionGap: CGFloat = 12

    public init(width: CGFloat) { self.width = width }

    private var columns: Int { max(1, Int((width + gap) / (minimumTileWidth + gap))) }
    private var tileWidth: CGFloat { (width - gap * CGFloat(columns - 1)) / CGFloat(columns) }

    private func tile(_ index: Int) -> CGRect {
        CGRect(
            x: CGFloat(index % columns) * (tileWidth + gap),
            y: CGFloat(index / columns) * (tileHeight + gap),
            width: tileWidth,
            height: tileHeight
        )
    }

    private func rowsTop(pinnedCount: Int) -> CGFloat {
        pinnedCount == 0 ? 0 : tile(pinnedCount - 1).maxY + sectionGap
    }

    private func row(_ index: Int, pinnedCount: Int) -> CGRect {
        CGRect(
            x: 0,
            y: rowsTop(pinnedCount: pinnedCount) + CGFloat(index) * (rowHeight + gap),
            width: width,
            height: rowHeight
        )
    }

    public func frames(pinned: [TabID], regular: [TabID]) -> TabFrames {
        var tabs: [TabID: CGRect] = [:]
        for (index, id) in pinned.enumerated() { tabs[id] = tile(index) }
        for (index, id) in regular.enumerated() { tabs[id] = row(index, pinnedCount: pinned.count) }
        let button = row(regular.count, pinnedCount: pinned.count)
        return TabFrames(tabs: tabs, newTabButton: button, size: CGSize(width: width, height: button.maxY))
    }

    public func slot(forCenter center: CGPoint, pinnedCount: Int, regularCount: Int) -> TabSlot {
        // With pinned tabs, the section gap is the border. Without any, pull a tab above the first row.
        let border = pinnedCount == 0 ? 0 : rowsTop(pinnedCount: pinnedCount) - sectionGap / 2
        if center.y < border {
            let column = Int((center.x / (tileWidth + gap)).rounded(.down))
            let line = Int((center.y / (tileHeight + gap)).rounded(.down))
            let index = max(line, 0) * columns + min(max(column, 0), columns - 1)
            return TabSlot(isPinned: true, index: min(index, pinnedCount))
        }
        let index = Int(((center.y - rowsTop(pinnedCount: pinnedCount)) / (rowHeight + gap)).rounded(.down))
        return TabSlot(isPinned: false, index: min(max(index, 0), regularCount))
    }

    public func dragBounds(contentSize: CGSize) -> CGRect {
        CGRect(x: 0, y: -rowHeight, width: width, height: contentSize.height + rowHeight)
    }
}

/// Tabs in a row on top: pinned tabs as small tiles, the rest share the room that is left.
public struct HorizontalTabArrangement: TabArrangement, Equatable {
    public static let height: CGFloat = 34
    public var width: CGFloat
    public var pinnedWidth: CGFloat = 40
    public var widthRange: ClosedRange<CGFloat> = 72...200
    public var gap: CGFloat = 4
    public var sectionGap: CGFloat = 10

    /// - Parameter width: All the room there is. More tabs than fit scroll.
    public init(width: CGFloat) { self.width = width }

    private func rowsLeft(pinnedCount: Int) -> CGFloat {
        pinnedCount == 0 ? 0 : CGFloat(pinnedCount) * (pinnedWidth + gap) - gap + sectionGap
    }

    private func tabWidth(pinnedCount: Int, regularCount: Int) -> CGFloat {
        let room = width - rowsLeft(pinnedCount: pinnedCount) - Self.height - gap
        let share = room / CGFloat(max(regularCount, 1)) - gap
        return min(max(share, widthRange.lowerBound), widthRange.upperBound)
    }

    public func frames(pinned: [TabID], regular: [TabID]) -> TabFrames {
        var tabs: [TabID: CGRect] = [:]
        for (index, id) in pinned.enumerated() {
            tabs[id] = CGRect(x: CGFloat(index) * (pinnedWidth + gap), y: 0, width: pinnedWidth, height: Self.height)
        }
        let left = rowsLeft(pinnedCount: pinned.count)
        let tabWidth = tabWidth(pinnedCount: pinned.count, regularCount: regular.count)
        for (index, id) in regular.enumerated() {
            tabs[id] = CGRect(x: left + CGFloat(index) * (tabWidth + gap), y: 0, width: tabWidth, height: Self.height)
        }
        let button = CGRect(
            x: left + CGFloat(regular.count) * (tabWidth + gap), y: 0, width: Self.height, height: Self.height)
        return TabFrames(tabs: tabs, newTabButton: button, size: CGSize(width: button.maxX, height: Self.height))
    }

    public func slot(forCenter center: CGPoint, pinnedCount: Int, regularCount: Int) -> TabSlot {
        // Without pinned tabs, pull a tab past the left end.
        let border = pinnedCount == 0 ? 0 : rowsLeft(pinnedCount: pinnedCount) - sectionGap / 2
        if center.x < border {
            let index = Int((center.x / (pinnedWidth + gap)).rounded(.down))
            return TabSlot(isPinned: true, index: min(max(index, 0), pinnedCount))
        }
        // Counted with the dragged tab, because the others make room for it.
        let step = tabWidth(pinnedCount: pinnedCount, regularCount: regularCount + 1) + gap
        let index = Int(((center.x - rowsLeft(pinnedCount: pinnedCount)) / step).rounded(.down))
        return TabSlot(isPinned: false, index: min(max(index, 0), regularCount))
    }

    public func dragBounds(contentSize: CGSize) -> CGRect {
        CGRect(x: -widthRange.upperBound * 0.6, y: 0, width: contentSize.width + widthRange.upperBound * 0.6, height: Self.height)
    }
}

public enum Drag {
    /// Follows the pointer exactly inside `range`, then resists more the further it goes.
    public static func rubberBand(_ value: CGFloat, in range: ClosedRange<CGFloat>, reach: CGFloat = 60) -> CGFloat {
        let overshoot = value < range.lowerBound ? value - range.lowerBound : max(0, value - range.upperBound)
        guard overshoot != 0 else { return value }
        let edge = overshoot < 0 ? range.lowerBound : range.upperBound
        return edge + overshoot * reach * 0.55 / (reach + 0.55 * abs(overshoot))
    }
}
