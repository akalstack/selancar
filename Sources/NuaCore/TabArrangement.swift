import CoreGraphics

public enum TabSize: String, CaseIterable, Sendable, Identifiable {
    case comfortable, compact
    public var id: Self { self }
    public var title: String {
        switch self {
        case .comfortable: say("Comfortable")
        case .compact: say("Compact")
        }
    }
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
            case .heading: continue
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
    public var sectionGap: CGFloat = 10
    /// Of the quiet line over the tabs: just room for its words. At rest it is only the space between the pinned tabs and
    /// the others, so it is no higher than such a space should be.
    public static let headingHeight: CGFloat = 16
    /// Between the pinned tabs and that line.
    private static let headingGap: CGFloat = 2
    /// Around the rows of a group, beside its line.
    public static let groupPadding: CGFloat = 4
    /// Its tabs begin a little further in than its name.
    public static let groupInset: CGFloat = 24

    public init(width: CGFloat, size: TabSize = .comfortable) {
        self.width = width
        rowHeight = size == .compact ? 28 : 34
        tileHeight = size == .compact ? 34 : 38
        gap = 2
    }

    private var columns: Int { max(1, Int((width + tileGap) / (minimumTileWidth + tileGap))) }
    private var tileWidth: CGFloat { (width - tileGap * CGFloat(columns - 1)) / CGFloat(columns) }

    private func tile(_ index: Int) -> CGRect {
        CGRect(
            x: CGFloat(index % columns) * (tileWidth + tileGap), y: CGFloat(index / columns) * (tileHeight + tileGap),
            width: tileWidth, height: tileHeight)
    }

    private func rowsTop(_ outline: TabOutline) -> CGFloat {
        let count = outline.pinned.count
        return count == 0 ? 0 : tile(count - 1).maxY + (outline.rows.first?.id == .heading ? Self.headingGap : sectionGap)
    }

    /// Where one more tile fits beside the others, so nothing below them has to move.
    public func nextTile(_ outline: TabOutline) -> CGRect? {
        let count = outline.pinned.count
        return count % columns == 0 ? nil : tile(count)
    }

    /// The dashed tile that shows where a tab goes to be pinned.
    public struct PinPlace: Equatable, Sendable {
        public var tile: CGRect
        /// A tab is held over it, and letting go pins it.
        public var takes = false
        /// Where a few words stand beside it.
        public var hint: CGRect?
    }

    /// - Parameter held: Tabs in the hand that were not pinned before. Over the tiles the list has them there already.
    public func pinPlace(_ outline: TabOutline, held: [TabID]) -> PinPlace? {
        if let index = outline.pinned.firstIndex(where: { $0.tabs.contains(where: held.contains) }) {
            let isFirst = outline.pinned.allSatisfy { $0.tabs.contains(where: held.contains) }
            return PinPlace(tile: tile(index), takes: true, hint: isFirst ? hint(after: outline.pinned.count - 1) : nil)
        }
        return held.isEmpty ? nil : nextTile(outline).map { PinPlace(tile: $0) }
    }

    private func hint(after index: Int) -> CGRect? {
        let tile = tile(index), left = tile.maxX + 8
        // Several at once may fill the row.
        return width - left < 60 ? nil : CGRect(x: left, y: tile.minY, width: width - left, height: tile.height)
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
            case .heading:
                frames.rows[row.id] = CGRect(x: 0, y: y, width: width, height: Self.headingHeight)
                y += Self.headingHeight
                continue
            case .group(let id, _, _, _):
                frames.rows[row.id] = CGRect(x: 0, y: y, width: width, height: rowHeight)
                frames.groups[id] = CGRect(x: 0, y: y, width: width, height: rowHeight)
                open = id
            case .unit(let unit):
                let left = unit.group == nil ? 0 : Self.groupInset, right = unit.group == nil ? 0 : padding
                frames.place(unit, in: CGRect(x: left, y: y, width: width - left - right, height: rowHeight))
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
        // With pinned tabs the section gap is the border. Without any, pull a tab into the space above the first row.
        let count = outline.pinned.count, tiles = count + (current?.isPinned == true ? 1 : 0)
        let space = outline.rowIDs.contains(.heading) ? Self.headingHeight / 2 : 0
        let border = tiles == 0 ? space : tile(tiles - 1).maxY + sectionGap / 2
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

/// Tabs on top: one row beside the window buttons. They share it equally, with small icons for the pinned ones.
public struct HorizontalTabArrangement: TabArrangement, Equatable {
    public var width: CGFloat
    /// Of a tab, and not of the row around it. The open one reaches down to the toolbar.
    public var height: CGFloat
    /// The thin line between two tabs stands in it.
    public var gap: CGFloat = 4
    public var sectionGap: CGFloat = 8
    /// Room after the last tab, for a button.
    public var extra: CGFloat
    /// It keeps its name and its close button when the others are only icons.
    public var active: TabID?
    /// How wide the tabs were before some were closed with the pointer. They stay so while it is on the bar.
    public var kept: CGFloat?
    /// How wide the name of each group is in the letters of the window. Without it the width is guessed.
    public var names: [TabGroup.ID: CGFloat] = [:]

    /// The curve where the open tab meets the toolbar, on each side of it.
    public static let flare: CGFloat = 8
    /// Before the first tab, for that curve.
    public static let inset: CGFloat = flare
    /// Between the edge of the window and a tab.
    private var above: CGFloat { ShellLayout.tabMiddle - height / 2 }
    private static let widthOfActive: CGFloat = 132
    /// A few tabs do not spread over the whole bar, so the button for a new one stays beside them.
    public static let widest: CGFloat = 240
    /// Between the last tab and the button for a new one.
    private static let beforeButton: CGFloat = 4
    /// How far a tab can be pulled past the left end.
    private static let pull: CGFloat = 120
    private var icon: CGFloat { height + 8 }
    /// What the button for a new tab takes after the last one.
    private var end: CGFloat { Self.beforeButton + height }

    /// - Parameter width: Of the bar. Tabs that do not fit scroll.
    public init(
        width: CGFloat, size: TabSize = .comfortable, extra: CGFloat = 0, active: TabID? = nil, kept: CGFloat? = nil,
        names: [TabGroup.ID: CGFloat] = [:]
    ) {
        self.width = width
        self.extra = extra
        self.active = active
        self.kept = kept
        self.names = names
        height = size == .compact ? 24 : 28
    }

    private func rowsLeft(_ outline: TabOutline) -> CGFloat {
        let count = outline.pinned.count
        return Self.inset + (count == 0 ? 0 : CGFloat(count) * (icon + gap) - gap + sectionGap)
    }

    /// Wide enough for its label. A long name is cut off.
    private func headingWidth(_ row: TabOutline.Row) -> CGFloat {
        switch row {
        case .group(let id, let name, let isFolded, _):
            min(max(names[id] ?? CGFloat(name.count) * 7.4, 10), 128) + (isFolded ? 58 : 24)
        case .earlier: 104
        case .unit, .heading, .newTab: 0
        }
    }

    private func least(_ unit: TabOutline.Unit) -> CGFloat {
        let isActive = active.map(unit.tabs.contains) == true, count = CGFloat(unit.tabs.count)
        if isActive { return max(Self.widthOfActive, count * 44) }
        return count > 1 ? count * icon : icon
    }

    /// What each item gets, unless it needs more than that.
    /// - Parameter isComing: One more is held over the bar, and the others leave room for it.
    public func share(_ outline: TabOutline, isComing: Bool = false) -> CGFloat {
        var least: [CGFloat] = [], room = width - rowsLeft(outline) - end - extra + gap
        var hasActive = active == nil || outline.pinned.contains { $0.tabs.contains(active!) }
        for row in outline.rows {
            if case .unit(let unit) = row {
                least.append(self.least(unit))
                hasActive = hasActive || unit.tabs.contains(active!)
            } else if headingWidth(row) > 0 {
                room -= headingWidth(row) + gap
            }
        }
        // The one that is held is usually the one in view.
        if isComing { least.append(hasActive ? icon : Self.widthOfActive) }
        guard !least.isEmpty else { return icon }
        room -= gap * CGFloat(least.count)
        // Whoever needs more than an equal part gets it, and the rest is shared by the others.
        least.sort(by: >)
        var left = least.count, share: CGFloat = 0
        for need in least {
            share = room / CGFloat(left)
            if need <= share { break }
            room -= need
            left -= 1
            share = need
        }
        return max(icon, min(share, kept ?? .infinity, Self.widest))
    }

    /// Where every row begins and how wide it is.
    private func places(_ outline: TabOutline, isComing: Bool = false) -> [(row: TabOutline.Row, x: CGFloat, width: CGFloat)] {
        let share = share(outline, isComing: isComing)
        var x = rowsLeft(outline)
        return outline.rows.map { row in
            let width: CGFloat =
                switch row {
                case .unit(let unit): max(share, least(unit))
                // The button for a new tab is no tab, and has a place of its own.
                case .heading, .newTab: 0
                case .group, .earlier: headingWidth(row)
                }
            defer { if row.id != .newTab { x += width + gap } }
            return (row, x, width)
        }
    }

    public func frames(_ outline: TabOutline) -> TabFrames {
        var frames = TabFrames()
        for (index, unit) in outline.pinned.enumerated() {
            let x = Self.inset + CGFloat(index) * (icon + gap)
            frames.place(unit, in: CGRect(x: x, y: above, width: icon, height: height), isTile: true)
        }
        var end = outline.pinned.isEmpty ? Self.inset : rowsLeft(outline) - sectionGap
        for (row, x, width) in places(outline) {
            let frame = CGRect(x: x, y: above, width: width, height: height)
            frames.rows[row.id] = frame
            if row.id != .newTab { end = frame.maxX }
            switch row {
            case .unit(let unit):
                frames.place(unit, in: frame)
                if let group = unit.group { frames.groups[group] = frames.groups[group]?.union(frame) }
            case .group(let id, _, _, _): frames.groups[id] = frame
            case .heading, .newTab, .earlier: break
            }
        }
        frames.newTabButton = CGRect(x: end + Self.beforeButton, y: above, width: height, height: height)
        frames.size = CGSize(width: frames.newTabButton.maxX + extra, height: ShellLayout.tabRow + ShellLayout.tabOverlap)
        // A click counts up to the edge of the window and down to the toolbar, and nothing between two tabs is dead.
        for (id, frame) in frames.rows {
            frames.touch[id] = CGRect(
                x: frame.minX - gap / 2, y: 0, width: frame.width + gap, height: ShellLayout.tabRow)
        }
        return frames
    }

    public func slot(for frame: CGRect, in outline: TabOutline, current: TabSlot?, isGroup: Bool) -> TabSlot {
        // Without pinned tabs, pull a tab past the left end. A wide one does not have to go further than others.
        let count = outline.pinned.count, held = current?.isPinned == true ? 1 : 0
        let border = count + held == 0 ? 0 : Self.inset + CGFloat(count + held) * (icon + gap) - gap + sectionGap / 2
        let middle = frame.minX + min(frame.width, 150) / 2
        if middle < border, !isGroup {
            return TabSlot(.pinned, min(max(Int(((middle - Self.inset) / (icon + gap)).rounded(.down)), 0), count))
        }
        // Counted with the dragged tab, because the others make room for it.
        let places = places(outline, isComing: !isGroup)
        let spans = Dictionary(uniqueKeysWithValues: places.map { ($0.row.id, ($0.x, $0.x + $0.width)) })
        return Places(
            outline, current: current, isGroup: isGroup, gap: gap, step: share(outline, isComing: !isGroup) + gap,
            start: { spans[$0]?.0 ?? 0 }, end: { spans[$0]?.1 ?? 0 }
        ).nearest(to: frame.minX)
    }

    public func dragBounds(contentSize: CGSize) -> CGRect {
        CGRect(x: -Self.pull, y: above, width: contentSize.width + Self.pull, height: height)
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
