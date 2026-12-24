import CoreGraphics

public enum TabSize: String, CaseIterable, Sendable, Identifiable {
    case comfortable, compact
    public var id: Self { self }
}

/// Where every tab goes. The tab strip draws whatever an arrangement says, so tabs on top need a second
/// arrangement and not a second tab strip.
public protocol TabArrangement: Sendable {
    func frames(_ outline: TabOutline) -> TabFrames
    /// The slot nearest to something that is dragged.
    /// - Parameters:
    ///   - frame: Where it is now.
    ///   - outline: The list without it.
    ///   - current: The slot it has. Two slots can be in the same place, and then it keeps its own.
    ///   - isGroup: A group goes between other things, never into them.
    func slot(for frame: CGRect, in outline: TabOutline, current: TabSlot?, isGroup: Bool) -> TabSlot
    /// How far a dragged tab may go before it starts to resist.
    func dragBounds(contentSize: CGSize) -> CGRect
}

public struct EdgeReach: Equatable, Sendable {
    public var top: CGFloat = 0
    public var left: CGFloat = 0
    public var bottom: CGFloat = 0
    public var right: CGFloat = 0

    public init(top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0) {
        (self.top, self.left, self.bottom, self.right) = (top, left, bottom, right)
    }

    public static func around(_ all: CGFloat) -> EdgeReach { EdgeReach(top: all, left: all, bottom: all, right: all) }
}

public struct TabFrames: Equatable, Sendable {
    public var tabs: [TabID: CGRect] = [:]
    public var rows: [TabOutline.RowID: CGRect] = [:]
    /// The field behind an open group, with its heading.
    public var groups: [TabGroup.ID: CGRect] = [:]
    /// Where a click belongs to a row of the sidebar: the row and half of the space around it, so nothing between two
    /// rows is dead.
    public var touch: [TabOutline.RowID: CGRect] = [:]
    public var newTabButton: CGRect = .zero
    public var size: CGSize = .zero

    /// How far a click reaches outside a tab.
    public func reach(of id: TabID, in row: TabOutline.RowID) -> EdgeReach {
        guard let touch = touch[row], let unit = rows[row], let tab = tabs[id] else { return EdgeReach() }
        return EdgeReach(
            top: tab.minY - touch.minY, left: tab.minX == unit.minX ? tab.minX - touch.minX : 0,
            bottom: touch.maxY - tab.maxY, right: tab.maxX >= unit.maxX - 0.01 ? touch.maxX - tab.maxX : 0)
    }

    public func reach(of row: TabOutline.RowID) -> EdgeReach {
        guard let touch = touch[row], let frame = rows[row] else { return EdgeReach() }
        return EdgeReach(
            top: frame.minY - touch.minY, left: frame.minX - touch.minX, bottom: touch.maxY - frame.maxY,
            right: touch.maxX - frame.maxX)
    }

    /// Where to scroll when the rows get another size, so the tab in view stays where it is on screen. When it is not
    /// in sight, the first row that is keeps its place.
    /// - Parameters:
    ///   - end: Room below the last row.
    public func scrollOffset(
        keeping active: TabOutline.RowID?, from old: TabFrames, at offset: CGFloat, height: CGFloat, end: CGFloat = 0
    ) -> CGFloat {
        let sight = offset...(offset + height)
        func isInSight(_ frame: CGRect) -> Bool { sight.contains(frame.minY) && sight.contains(frame.maxY) }
        var row = active.flatMap { id in old.rows[id].map(isInSight) == true ? id : nil }
        if row == nil {
            row = old.rows.filter { isInSight($0.value) && rows[$0.key] != nil }.min { $0.value.minY < $1.value.minY }?.key
        }
        guard let row, let before = old.rows[row], let after = rows[row] else { return offset }
        return min(max(offset + after.midY - before.midY, 0), max(0, size.height + end - height))
    }

    /// The pages of a split view share the place of their item.
    fileprivate mutating func place(_ unit: TabOutline.Unit, in frame: CGRect, isTile: Bool = false) {
        rows[.unit(unit.id)] = frame
        let count = unit.tabs.count
        let columns = isTile && count > 2 ? 2 : count
        let lines = isTile && count > 2 ? 2 : 1
        let width = frame.width / CGFloat(columns), height = frame.height / CGFloat(lines)
        for (index, id) in unit.tabs.enumerated() {
            tabs[id] = CGRect(
                x: frame.minX + CGFloat(index % columns) * width, y: frame.minY + CGFloat(index / columns) * height,
                width: width, height: height)
        }
    }
}

/// Finds the nearest place along the direction of the list.
private struct Places {
    private var places: [(slot: TabSlot, start: CGFloat)] = []

    private mutating func add(_ section: TabSlot.Section, _ index: Int, _ start: CGFloat) {
        places.append((TabSlot(section, index), start))
    }

    func nearest(to position: CGFloat) -> TabSlot {
        places.min { abs($0.start - position) < abs($1.start - position) }?.slot ?? TabSlot(.list, 0)
    }

    /// Goes through the list as it closes up without what is dragged. At the end of a group there are two places in
    /// the same row, inside and below. The one it does not have now is half a row further.
    /// - Parameters:
    ///   - gap: Between two rows.
    ///   - step: From one row to the next.
    init(
        _ outline: TabOutline, current: TabSlot?, isGroup: Bool, gap: CGFloat, step: CGFloat,
        start: (TabOutline.RowID) -> CGFloat, end: (TabOutline.RowID) -> CGFloat
    ) {
        var top = 0, inside = 0
        /// The group that ended just above.
        var above: TabGroup.ID?
        func isIn(_ id: TabGroup.ID?) -> Bool { id != nil && current?.section == .group(id!) }
        for (position, row) in outline.rows.enumerated() {
            let begin = start(row.id)
            let shift = isIn(above) ? step / 2 : 0
            func closesGroup(_ id: TabGroup.ID) -> Bool {
                guard outline.rows.indices.contains(position + 1), case .unit(let next) = outline.rows[position + 1] else {
                    return true
                }
                return next.group != id
            }
            /// The place after the last row of a group.
            func addEnd(_ id: TabGroup.ID, _ index: Int) {
                add(.group(id), index, end(row.id) + gap - (isIn(id) ? 0 : step / 2))
            }
            switch row {
            case .unit(let unit):
                guard let group = unit.group else {
                    add(.list, top, begin + shift)
                    top += 1
                    above = nil
                    continue
                }
                // The tab in view, below a folded heading.
                if isGroup || outline.isFolded(group) { continue }
                add(.group(group), inside, begin)
                inside += 1
                if closesGroup(group) {
                    addEnd(group, inside)
                    above = group
                }
            case .group(let id, _, let isFolded, _):
                add(.list, top, begin + shift)
                top += 1
                inside = 0
                above = nil
                if isGroup { continue }
                if isFolded {
                    add(.group(id), .max, begin + step / 2)
                } else if closesGroup(id) {
                    addEnd(id, 0)
                    above = id
                }
            case .newTab:
                add(.list, top, begin + shift)
                return
            case .earlier: return
            }
        }
    }
}

/// Tabs in the sidebar: pinned tabs as a grid of tiles, the rest as rows below.
public struct VerticalTabArrangement: TabArrangement, Equatable {
    public var width: CGFloat
    public var rowHeight: CGFloat
    public var tileHeight: CGFloat
    public var minimumTileWidth: CGFloat = 48
    /// Between two rows.
    public var gap: CGFloat
    /// Between two tiles.
    public var tileGap: CGFloat = 4
    public var sectionGap: CGFloat = 12
    /// Around the rows of a group, inside its field.
    public static let groupPadding: CGFloat = 4

    public init(width: CGFloat, size: TabSize = .comfortable) {
        self.width = width
        rowHeight = size == .compact ? 28 : 36
        tileHeight = size == .compact ? 34 : 40
        gap = size == .compact ? 2 : 4
    }

    private var columns: Int { max(1, Int((width + tileGap) / (minimumTileWidth + tileGap))) }
    private var tileWidth: CGFloat { (width - tileGap * CGFloat(columns - 1)) / CGFloat(columns) }

    private func tile(_ index: Int) -> CGRect {
        CGRect(
            x: CGFloat(index % columns) * (tileWidth + tileGap), y: CGFloat(index / columns) * (tileHeight + tileGap),
            width: tileWidth, height: tileHeight)
    }

    private func rowsTop(_ outline: TabOutline) -> CGFloat {
        outline.pinned.isEmpty ? 0 : tile(outline.pinned.count - 1).maxY + sectionGap
    }

    public func frames(_ outline: TabOutline) -> TabFrames {
        var frames = TabFrames()
        for (index, unit) in outline.pinned.enumerated() { frames.place(unit, in: tile(index), isTile: true) }

        var y = rowsTop(outline)
        var open: TabGroup.ID?
        let padding = Self.groupPadding
        func closeGroup() {
            guard let id = open else { return }
            open = nil
            // The gap after the last row is inside the field.
            y += padding - gap
            if let top = frames.groups[id]?.minY { frames.groups[id]?.size.height = y - top }
            y += gap
        }
        for row in outline.rows {
            if case .unit(let unit) = row, unit.group != nil, unit.group == open {} else { closeGroup() }
            switch row {
            case .group(let id, _, _, _):
                frames.rows[row.id] = CGRect(x: 0, y: y, width: width, height: rowHeight)
                frames.groups[id] = CGRect(x: 0, y: y, width: width, height: rowHeight)
                open = id
            case .unit(let unit):
                let inset = unit.group == nil ? 0 : padding
                frames.place(unit, in: CGRect(x: inset, y: y, width: width - inset * 2, height: rowHeight))
            case .newTab:
                frames.newTabButton = CGRect(x: 0, y: y, width: width, height: rowHeight)
                frames.rows[row.id] = frames.newTabButton
            case .earlier:
                y += sectionGap - gap
                frames.rows[row.id] = CGRect(x: 0, y: y, width: width, height: rowHeight)
            }
            y += rowHeight + gap
        }
        // A folded group has no rows below its heading, so it needs no room for an end.
        for case .group(let id, _, _, _) in outline.rows {
            if let field = frames.groups[id], field.height < rowHeight + gap + padding {
                frames.groups[id]?.size.height = rowHeight
            }
        }
        frames.size = CGSize(width: width, height: y - gap)
        var top = rowsTop(outline) - gap / 2
        for (index, row) in outline.rows.enumerated() {
            guard let frame = frames.rows[row.id] else { continue }
            let next = outline.rows.indices.contains(index + 1) ? frames.rows[outline.rows[index + 1].id] : nil
            let bottom = next.map { (frame.maxY + $0.minY) / 2 } ?? frame.maxY + gap / 2
            frames.touch[row.id] = CGRect(x: 0, y: top, width: width, height: bottom - top)
            top = bottom
        }
        return frames
    }

    public func slot(for frame: CGRect, in outline: TabOutline, current: TabSlot?, isGroup: Bool) -> TabSlot {
        // With pinned tabs, the section gap is the border. Without any, pull a tab above the first row.
        let count = outline.pinned.count, held = current?.isPinned == true ? 1 : 0
        let border = count + held == 0 ? 0 : tile(count + held - 1).maxY + sectionGap / 2
        if frame.midY < border, !isGroup {
            let column = Int((frame.midX / (tileWidth + tileGap)).rounded(.down))
            let line = Int((frame.midY / (tileHeight + tileGap)).rounded(.down))
            return TabSlot(.pinned, min(max(line, 0) * columns + min(max(column, 0), columns - 1), count))
        }
        let frames = frames(outline)
        return Places(
            outline, current: current, isGroup: isGroup, gap: gap, step: rowHeight + gap,
            start: { frames.rows[$0]?.minY ?? 0 }, end: { frames.rows[$0]?.maxY ?? 0 }
        ).nearest(to: frame.midY - rowHeight / 2)
    }

    public func dragBounds(contentSize: CGSize) -> CGRect {
        CGRect(x: 0, y: -rowHeight, width: width, height: contentSize.height + rowHeight)
    }
}

/// Tabs in a row on top: pinned tabs as small tiles, the rest share the room that is left.
public struct HorizontalTabArrangement: TabArrangement, Equatable {
    public var width: CGFloat
    public var height: CGFloat
    public var pinnedWidth: CGFloat
    public var widthRange: ClosedRange<CGFloat>
    public var gap: CGFloat = 4
    public var sectionGap: CGFloat = 10
    /// Room after the button for a new tab, for another one.
    public var extra: CGFloat = 0

    public static func height(_ size: TabSize) -> CGFloat { size == .compact ? 28 : 34 }

    /// - Parameter width: All the room there is. More tabs than fit scroll.
    public init(width: CGFloat, size: TabSize = .comfortable, extra: CGFloat = 0) {
        self.width = width - extra
        self.extra = extra
        height = Self.height(size)
        pinnedWidth = size == .compact ? 34 : 40
        widthRange = size == .compact ? 60...170 : 72...200
    }

    private func rowsLeft(_ outline: TabOutline) -> CGFloat {
        let count = outline.pinned.count
        return count == 0 ? 0 : CGFloat(count) * (pinnedWidth + gap) - gap + sectionGap
    }

    /// Wide enough for its name, which is measured roughly: names are short, and cut off when they are not.
    private func headingWidth(_ name: String, isFolded: Bool) -> CGFloat {
        min(max(CGFloat(name.count) * 7.4 + 8, 24), 136) + (isFolded ? 60 : 36)
    }

    private func headingWidth(_ row: TabOutline.Row) -> CGFloat {
        switch row {
        case .group(_, let name, let isFolded, _): headingWidth(name, isFolded: isFolded)
        case .earlier: 104
        case .unit, .newTab: 0
        }
    }

    /// - Parameter extra: Tabs that will come. The others make room for them.
    private func tabWidth(_ outline: TabOutline, extra: Int = 0) -> CGFloat {
        let units = outline.rows.count { if case .unit = $0 { true } else { false } } + extra
        let headings = outline.rows.reduce(0) { sum, row in headingWidth(row) > 0 ? sum + headingWidth(row) + gap : sum }
        let room = width - rowsLeft(outline) - headings - height - gap
        return min(max(room / CGFloat(max(units, 1)) - gap, widthRange.lowerBound), widthRange.upperBound)
    }

    public func frames(_ outline: TabOutline) -> TabFrames {
        var frames = TabFrames()
        for (index, unit) in outline.pinned.enumerated() {
            frames.place(
                unit, in: CGRect(x: CGFloat(index) * (pinnedWidth + gap), y: 0, width: pinnedWidth, height: height), isTile: true)
        }
        let tabWidth = tabWidth(outline)
        var x = rowsLeft(outline)
        for row in outline.rows {
            let width: CGFloat =
                switch row {
                case .unit(let unit): max(tabWidth, CGFloat(unit.tabs.count) * 44)
                case .newTab: height
                case .group, .earlier: headingWidth(row)
                }
            let frame = CGRect(x: x, y: 0, width: width, height: height)
            frames.rows[row.id] = frame
            switch row {
            case .unit(let unit):
                frames.place(unit, in: frame)
                if let group = unit.group { frames.groups[group] = frames.groups[group]?.union(frame) }
            case .group(let id, _, _, _): frames.groups[id] = frame
            case .newTab: frames.newTabButton = frame
            case .earlier: break
            }
            x += width + gap
        }
        frames.size = CGSize(width: x - gap + extra, height: height)
        return frames
    }

    public func slot(for frame: CGRect, in outline: TabOutline, current: TabSlot?, isGroup: Bool) -> TabSlot {
        // Without pinned tabs, pull a tab past the left end.
        let count = outline.pinned.count, held = current?.isPinned == true ? 1 : 0
        let border = count + held == 0 ? 0 : CGFloat(count + held) * (pinnedWidth + gap) - gap + sectionGap / 2
        if frame.midX < border, !isGroup {
            return TabSlot(.pinned, min(max(Int((frame.midX / (pinnedWidth + gap)).rounded(.down)), 0), count))
        }
        // Counted with the dragged tab, because the others make room for it.
        let tabWidth = tabWidth(outline, extra: isGroup ? 0 : 1)
        var starts: [TabOutline.RowID: CGFloat] = [:], ends: [TabOutline.RowID: CGFloat] = [:]
        var x = rowsLeft(outline)
        for row in outline.rows {
            let width: CGFloat =
                switch row {
                case .unit(let unit): max(tabWidth, CGFloat(unit.tabs.count) * 44)
                case .newTab: height
                case .group, .earlier: headingWidth(row)
                }
            starts[row.id] = x
            ends[row.id] = x + width
            x += width + gap
        }
        return Places(
            outline, current: current, isGroup: isGroup, gap: gap, step: tabWidth + gap, start: { starts[$0] ?? 0 },
            end: { ends[$0] ?? 0 }
        ).nearest(to: frame.minX)
    }

    public func dragBounds(contentSize: CGSize) -> CGRect {
        CGRect(x: -widthRange.upperBound * 0.6, y: 0, width: contentSize.width + widthRange.upperBound * 0.6, height: height)
    }
}

public enum Drag {
    /// How fast a list scrolls by itself while something is held near one of its ends, in points per second. It gets
    /// faster towards the end, and stays fastest beyond it. Negative is towards the start.
    public static func scrollSpeed(at position: CGFloat, length: CGFloat) -> CGFloat {
        let zone = min(48, length / 4)
        guard zone > 0 else { return 0 }
        func speed(_ distance: CGFloat) -> CGFloat {
            let depth = min(max(1 - distance / zone, 0), 1)
            return 900 * depth * depth
        }
        return speed(length - position) - speed(position)
    }

    /// Follows the pointer exactly inside `range`, then resists more the further it goes.
    public static func rubberBand(_ value: CGFloat, in range: ClosedRange<CGFloat>, reach: CGFloat = 60) -> CGFloat {
        let overshoot = value < range.lowerBound ? value - range.lowerBound : max(0, value - range.upperBound)
        guard overshoot != 0 else { return value }
        let edge = overshoot < 0 ? range.lowerBound : range.upperBound
        return edge + overshoot * reach * 0.55 / (reach + 0.55 * abs(overshoot))
    }
}
