import Foundation
import Testing
@testable import SelancarCore

struct TabListTests {
    var list = TabList()

    private func titles(_ list: TabList) -> [String] { list.tabs.map(\.title) }

    private mutating func open(_ titles: String...) -> [TabID] {
        titles.map { list.open(url: nil, title: $0) }
    }

    @Test func `a web engine's index counts pinned tabs too`() {
        var list = TabList()
        let ids = (0..<4).map { _ in list.open(url: nil) }
        list.setPinned(true, ids[0])
        list.move(ids[3], toIndex: 1, isPinned: false)
        #expect(list.tabs.map(\.id) == [ids[0], ids[3], ids[1], ids[2]])
        list.move(ids[2], toIndex: 0, isPinned: true)
        #expect(list.tabs.map(\.id) == [ids[2], ids[0], ids[3], ids[1]])
        #expect(list.pinned.count == 2)
        list.move(ids[2], toIndex: 1, isPinned: false)
        #expect(list.tabs.map(\.id) == [ids[0], ids[2], ids[3], ids[1]])
    }

    @Test func `a web engine moves tabs into, before and behind a group`() {
        var list = TabList()
        let ids = (0..<5).map { _ in list.open(url: nil) }
        let group = list.group([ids[1], ids[2]])
        list.move(ids[4], toIndex: 2, isPinned: false)
        #expect(list.tabs.map(\.id) == [ids[0], ids[1], ids[4], ids[2], ids[3]])
        #expect(list[ids[4]]?.groupID == group)
        list.move(ids[4], toIndex: 1, isPinned: false)
        #expect(list.tabs.map(\.id) == [ids[0], ids[4], ids[1], ids[2], ids[3]])
        #expect(list[ids[4]]?.groupID == nil)
        list.move(ids[0], toIndex: 4, isPinned: false)
        #expect(list.tabs.map(\.id) == [ids[4], ids[1], ids[2], ids[3], ids[0]])
    }

    @Test mutating func `new tabs go last and become active`() {
        let ids = open("a", "b")
        #expect(titles(list) == ["a", "b"])
        #expect(list.activeID == ids[1])
    }

    @Test mutating func `links open next to their page in click order`() {
        let ids = open("a", "b")
        list.open(url: nil, title: "a1", opener: ids[0], activate: false)
        list.open(url: nil, title: "a2", opener: ids[0], activate: false)
        #expect(titles(list) == ["a", "a1", "a2", "b"])
        #expect(list.activeID == ids[1])
    }

    @Test mutating func `closing a tab leads back to the one that led there, also when it was open before`() {
        let ids = open("a", "b", "c")
        list.select(ids[0])
        list.set(opener: ids[2], of: ids[0])
        list.close(ids[0])
        #expect(list.activeID == ids[2] && titles(list) == ["b", "c"])
        // Not to itself, and not to one that is gone.
        list.set(opener: ids[1], of: ids[1])
        list.set(opener: ids[0], of: ids[1])
        list.select(ids[1])
        list.close(ids[1])
        #expect(list.activeID == ids[2])
    }

    @Test mutating func `a link from a pinned tab opens below the pinned tabs`() {
        let ids = open("a", "b", "c")
        list.setPinned(true, ids[0])
        list.setPinned(true, ids[1])
        list.open(url: nil, title: "a1", opener: ids[0])
        #expect(titles(list) == ["a", "b", "a1", "c"])
        #expect(list.active?.isPinned == false)
    }

    @Test mutating func `closing the active tab picks the next one, then the previous`() {
        let ids = open("a", "b", "c")
        list.select(ids[1])
        list.close(ids[1])
        #expect(list.activeID == ids[2])
        list.close(ids[2])
        #expect(list.activeID == ids[0])
        list.close(ids[0])
        #expect(list.activeID == nil)
        #expect(list.tabs.isEmpty)
    }

    @Test mutating func `closing a tab returns to the page that opened it`() {
        let ids = open("a", "b", "c")
        let child = list.open(url: nil, title: "a1", opener: ids[0])
        list.close(child)
        #expect(list.activeID == ids[0])
    }

    @Test mutating func `closing a background tab keeps the selection`() {
        let ids = open("a", "b")
        list.close(ids[0])
        #expect(list.activeID == ids[1])
        list.close(ids[0])
        #expect(titles(list) == ["b"])
    }

    @Test mutating func `reopening restores identity, place and pin`() {
        let ids = open("a", "b", "c")
        list.setPinned(true, ids[1])
        list.close(ids[1])
        #expect(list.canReopen)
        let back = list.reopen()
        #expect(back == [ids[1]])
        #expect(titles(list) == ["b", "a", "c"])
        #expect(list[ids[1]]?.isPinned == true)
        #expect(list.activeID == ids[1])
        let nothing = list.reopen()
        #expect(nothing.isEmpty)
    }

    @Test mutating func `number shortcuts`() {
        let ids = open("a", "b", "c")
        list.select(shortcut: 1)
        #expect(list.activeID == ids[0])
        list.select(shortcut: 5)
        #expect(list.activeID == ids[0])
        list.select(shortcut: 9)
        #expect(list.activeID == ids[2])
    }

    @Test mutating func `next and previous wrap around`() {
        let ids = open("a", "b", "c")
        list.selectNeighbor(offset: 1)
        #expect(list.activeID == ids[0])
        list.selectNeighbor(offset: -1)
        #expect(list.activeID == ids[2])
    }

    @Test mutating func `moving, pinning and out of range slots`() {
        let ids = open("a", "b", "c", "d")
        list.move(ids[0], to: TabSlot(isPinned: false, index: 2))
        #expect(titles(list) == ["b", "c", "a", "d"])
        list.move(ids[3], to: TabSlot(isPinned: true, index: 9))
        #expect(titles(list) == ["d", "b", "c", "a"])
        #expect(list.pinned.map(\.id) == [ids[3]])
        list.move(ids[3], to: TabSlot(isPinned: false, index: 99))
        #expect(titles(list) == ["b", "c", "a", "d"])
        list.setPinned(true, ids[0])
        list.setPinned(true, ids[2])
        #expect(titles(list) == ["a", "c", "b", "d"])
        list.setPinned(false, ids[0])
        #expect(titles(list) == ["c", "a", "b", "d"])
    }

    @Test mutating func `an unused tab is not reopened`() {
        let ids = open("a", "b")
        list.close(ids[0])
        list.close(ids[1], remembers: false)
        list.reopen()
        #expect(titles(list) == ["a"])
        #expect(!list.canReopen)
    }

    @Test mutating func `a slot read back moves nothing`() throws {
        let ids = open("a", "b", "c")
        list.setPinned(true, ids[2])
        let before = list
        for id in ids { list.move(id, to: try #require(list.slot(of: id))) }
        #expect(list == before)
    }
}

struct TabArrangementTests {
    let arrangement = VerticalTabArrangement(width: 220)

    private func list(pinned: Int, regular: Int) -> TabList {
        var list = TabList()
        for index in 0..<(pinned + regular) {
            let id = list.open(url: nil, title: "\(index)")
            if index < pinned { list.setPinned(true, id) }
        }
        return list
    }

    @Test(arguments: TabSize.allCases) func `rows sit below pinned tiles without overlapping`(size: TabSize) {
        let list = list(pinned: 5, regular: 2)
        let frames = VerticalTabArrangement(width: 220, size: size).frames(list.outline())
        let rects = list.tabs.compactMap { frames.tabs[$0.id] } + [frames.newTabButton]
        #expect(rects.count == 8)
        for (index, a) in rects.enumerated() {
            for b in rects[(index + 1)...] { #expect(!a.intersects(b)) }
            #expect(a.maxX <= 220.01)
        }
    }

    /// Picks up every tab where it rests: it must already be in its own slot, so nothing jumps.
    private func expectResting(_ list: TabList, _ arrangement: any TabArrangement, _ note: Comment) {
        let outline = list.outline()
        let frames = arrangement.frames(outline)
        for unit in outline.units {
            let rect = frames.rows[.unit(unit.id)]!
            let slot = arrangement.slot(
                for: rect, in: list.outline(without: Set(unit.tabs)), current: list.slot(of: unit.id), isGroup: false)
            #expect(slot == list.slot(of: unit.id), note)
        }
        for group in list.groups {
            let folded = list.outline(foldedForDrag: group.id)
            let rect = arrangement.frames(folded).rows[.group(group.id)]!
            let slot = arrangement.slot(for: rect, in: list.outline(withoutGroup: group.id), current: nil, isGroup: true)
            var moved = list
            moved.move(group.id, to: slot.index)
            #expect(slot.section == .list && moved == list, note)
        }
    }

    @Test(arguments: [0, 1, 4], TabSize.allCases)
    func `everything at rest is already in its nearest slot`(pinned: Int, size: TabSize) {
        var list = list(pinned: pinned, regular: 9)
        let ids = list.regular.map(\.id)
        let layouts: [any TabArrangement] = [
            VerticalTabArrangement(width: 220, size: size), HorizontalTabArrangement(width: 2400, size: size),
        ]
        for each in layouts { expectResting(list, each, "loose tabs") }
        list.group([ids[1], ids[2], ids[3]])
        list.group([ids[4], ids[5]])
        list.openSideBySide([ids[6], ids[7]])
        list.select(ids[8])
        for each in layouts { expectResting(list, each, "two groups side by side, and a split view") }
        list.setFolded(true, list.groups[0].id)
        for each in layouts { expectResting(list, each, "a folded group") }
    }

    @Test func `a group has a place inside at its end, and one below it`() throws {
        var list = list(pinned: 0, regular: 5)
        let ids = list.tabs.map(\.id)
        let group = list.group([ids[1], ids[2]])!
        let outline = list.outline(without: [ids[4]])
        let last = arrangement.frames(outline).tabs[ids[2]]!
        func slot(_ distance: CGFloat, from current: TabSlot) -> TabSlot {
            arrangement.slot(for: last.offsetBy(dx: 0, dy: distance), in: outline, current: current, isGroup: false)
        }
        let inside = TabSlot(.group(group), 2), below = TabSlot(.list, 2)
        #expect(slot(0, from: inside) == TabSlot(.group(group), 1))
        #expect(slot(36, from: inside) == inside && slot(43, from: inside) == inside, "it stays inside")
        #expect(slot(52, from: inside) == below, "until it is pulled out")
        #expect(slot(40, from: below) == below && slot(32, from: below) == below, "it stays below")
        #expect(slot(24, from: below) == inside, "until it is pulled in")
        #expect(slot(80, from: below) == TabSlot(.list, 3))
    }

    @Test func `dropping on a folded group puts a tab into it`() throws {
        var list = list(pinned: 0, regular: 5)
        let ids = list.tabs.map(\.id)
        let group = list.group([ids[1], ids[2]])!
        list.setFolded(true, group)
        let outline = list.outline(without: [ids[4]])
        let heading = arrangement.frames(outline).rows[.group(group)]!
        let slot = arrangement.slot(
            for: heading.offsetBy(dx: 0, dy: 18), in: outline, current: list.slot(of: ids[4]), isGroup: false)
        #expect(slot.section == .group(group))
        list.move([ids[4]], to: slot)
        #expect(list.tabs(in: group) == [ids[1], ids[2], ids[4]])
    }

    @Test func `the field of a group holds its rows and nothing else`() throws {
        var list = list(pinned: 1, regular: 6)
        let ids = list.regular.map(\.id)
        let group = list.group([ids[1], ids[2]])!
        for each in [arrangement as any TabArrangement, HorizontalTabArrangement(width: 1400)] {
            let frames = each.frames(list.outline())
            let field = frames.groups[group]!
            for id in ids {
                let isInside = field.contains(frames.tabs[id]!)
                #expect(isInside == [ids[1], ids[2]].contains(id))
                #expect(isInside || !field.intersects(frames.tabs[id]!))
            }
        }
    }

    @Test(arguments: TabSize.allCases) func `rows have the agreed size, and no click falls between them`(size: TabSize) {
        var list = list(pinned: 2, regular: 8)
        let ids = list.regular.map(\.id)
        let group = list.group([ids[1], ids[2]])!
        list.openSideBySide([ids[4], ids[5]])
        let arrangement = VerticalTabArrangement(width: 220, size: size)
        #expect(arrangement.rowHeight == (size == .compact ? 28 : 34) && arrangement.gap == 2)
        let outline = list.outline(), frames = arrangement.frames(outline)
        let touch = outline.rows.compactMap { frames.touch[$0.id] }
        #expect(touch.count == outline.rows.count)
        for (above, below) in zip(touch, touch.dropFirst()) { #expect(above.maxY == below.minY) }
        #expect(touch.allSatisfy { $0.minX == 0 && $0.width == 220 })
        for row in outline.rows { #expect(frames.touch[row.id]!.contains(frames.rows[row.id]!)) }
        // Inside a group a click reaches over the space before it, and between two pages it does not.
        #expect(frames.reach(of: ids[1], in: .unit(ids[1])).left == VerticalTabArrangement.groupInset)
        #expect(frames.reach(of: ids[1], in: .unit(ids[1])).right == VerticalTabArrangement.groupPadding)
        #expect(frames.reach(of: ids[4], in: .unit(ids[4])).right == 0)
        #expect(frames.reach(of: .group(group)).left == 0)
    }

    @Test func `another row size keeps the tab in view where it is on screen`() {
        let list = list(pinned: 0, regular: 60)
        let outline = list.outline(), ids = list.tabs.map(\.id)
        let large = arrangement.frames(outline), small = VerticalTabArrangement(width: 220, size: .compact).frames(outline)
        let row = TabOutline.RowID.unit(ids[30])
        for (old, new) in [(large, small), (small, large)] {
            let offset = old.rows[row]!.midY - 300
            let next = new.scrollOffset(keeping: row, from: old, at: offset, height: 700)
            #expect(abs(new.rows[row]!.midY - next - 300) < 0.01)
            // Out of sight, the first row in sight counts.
            let far = new.scrollOffset(keeping: .unit(ids[0]), from: old, at: offset, height: 700)
            let first = ids.map { TabOutline.RowID.unit($0) }.first { old.rows[$0]!.minY >= offset }!
            #expect(abs((new.rows[first]!.midY - far) - (old.rows[first]!.midY - offset)) < 0.01)
        }
        // At both ends it never scrolls past the list.
        #expect(small.scrollOffset(keeping: .unit(ids[0]), from: large, at: 0, height: 700) == 0)
        let end = large.size.height - 700
        #expect(small.scrollOffset(keeping: .unit(ids[59]), from: large, at: end, height: 700) <= small.size.height - 700)
    }

    @Test func `the pages of a split view share one row`() {
        var list = list(pinned: 0, regular: 6)
        let ids = list.tabs.map(\.id)
        list.openSideBySide(Array(ids[1...4]))
        let frames = arrangement.frames(list.outline())
        let row = frames.rows[.unit(ids[1])]!
        #expect(row.height == arrangement.rowHeight)
        let parts = ids[1...4].map { frames.tabs[$0]! }
        #expect(parts.reduce(CGRect.null) { $0.union($1) } == row)
        list.setPinned(true, ids[1])
        let tile = arrangement.frames(list.outline())
        #expect(ids[1...4].allSatisfy { tile.rows[.unit(ids[1])]!.contains(tile.tabs[$0]!) })
    }

    @Test func `the tabs of a group begin further in than its name, and all of them lie on one field`() {
        var list = list(pinned: 0, regular: 4)
        let ids = list.regular.map(\.id), group = list.group([ids[1], ids[2]])!
        let frames = arrangement.frames(list.outline()), field = frames.groups[group]!, name = frames.rows[.group(group)]!
        for id in ids[1...2] { #expect(field.contains(frames.tabs[id]!) && frames.tabs[id]!.minX >= name.minX + 8) }
        #expect(!field.intersects(frames.tabs[ids[0]]!) && !field.intersects(frames.tabs[ids[3]]!))
    }

    @Test(arguments: TabSize.allCases, [160.0, 220, 360])
    func `an empty tile stands where the first pinned tab will be, and nothing moves when it is there`(
        size: TabSize, width: Double
    ) throws {
        var list = list(pinned: 0, regular: 5), arrangement = VerticalTabArrangement(width: width, size: size)
        #expect(arrangement.pinPlace(list.outline(), held: []) == nil)
        arrangement.showsEmptyTile = true
        let before = arrangement.frames(list.outline()), place = try #require(arrangement.pinPlace(list.outline(), held: []))
        let tile = place.tile, hint = try #require(place.hint)
        let ids = list.tabs.map(\.id)
        #expect(ids.allSatisfy { before.tabs[$0]!.minY > tile.maxY && before.tabs[$0]!.minY > hint.maxY })
        #expect(hint.minX > tile.maxX && hint.maxX == width)
        // A tab over the tile is pinned, one over the rows is not.
        var rest = list
        rest.setPinned(false, ids[0])
        func slot(_ y: CGFloat) -> TabSlot {
            arrangement.slot(
                for: CGRect(x: 0, y: y - 17, width: width, height: 34), in: rest.outline(without: [ids[0]]), current: nil,
                isGroup: false)
        }
        #expect(slot(tile.midY) == TabSlot(.pinned, 0) && slot(before.tabs[ids[3]]!.midY).section == .list)
        list.setPinned(true, ids[0])
        let after = arrangement.frames(list.outline())
        #expect(arrangement.pinPlace(list.outline(), held: []) == nil && after.tabs[ids[0]] == tile)
        #expect(after.tabs[ids[1]]!.minY == before.tabs[ids[0]]!.minY)
    }

    @Test func `one more tile is only offered where it fits beside the others`() {
        var seen: [Bool] = []
        for count in 0...8 {
            let outline = list(pinned: count, regular: 2).outline(), next = arrangement.nextTile(outline)
            seen.append(next != nil)
            guard let next else { continue }
            let frames = arrangement.frames(outline)
            #expect(frames.tabs.values.allSatisfy { !$0.intersects(next) } && next.maxX <= 220.01)
        }
        #expect(seen == [false, true, true, true, false, true, true, true, false])
    }

    @Test func `while a tab is dragged only the tile is left, and over it the tile says that it takes the tab`() throws {
        var list = list(pinned: 0, regular: 5), arrangement = VerticalTabArrangement(width: 220)
        let ids = list.tabs.map(\.id), known = arrangement
        arrangement.showsEmptyTile = true
        let rest = try #require(arrangement.pinPlace(list.outline(), held: []))
        #expect(!rest.takes && rest.hint != nil)
        let elsewhere = try #require(arrangement.pinPlace(list.outline(), held: [ids[2]]))
        #expect(!elsewhere.takes && elsewhere.hint == nil && elsewhere.tile == rest.tile)
        #expect(known.pinPlace(list.outline(), held: []) == nil)
        list.setPinned(true, ids[2])
        // Also for somebody who closed the hint: it answers what the hand does now.
        for arrangement in [arrangement, known] {
            let over = try #require(arrangement.pinPlace(list.outline(), held: [ids[2]]))
            #expect(over.takes && over.tile == rest.tile && over.hint == rest.hint)
        }
        #expect(arrangement.pinPlace(list.outline(), held: []) == nil, "it is pinned")
        list.setPinned(true, ids[0])
        let second = try #require(arrangement.pinPlace(list.outline(), held: [ids[0]]))
        #expect(second.takes && second.hint == nil && second.tile == arrangement.frames(list.outline()).tabs[ids[0]])
        #expect(second.tile.size == rest.tile.size && !second.tile.intersects(rest.tile))
    }

    @Test func `pulling a row above the list pins it`() {
        let slot = arrangement.slot(
            for: CGRect(x: 0, y: -23, width: 220, height: 36), in: list(pinned: 0, regular: 3).outline(), current: nil,
            isGroup: false)
        #expect(slot == TabSlot(.pinned, 0))
    }

    @Test(arguments: [0, 1, 4], [400.0, 900, 2000])
    func `tabs on top do not overlap and know their slot`(pinned: Int, width: Double) {
        let row = HorizontalTabArrangement(width: width)
        let list = list(pinned: pinned, regular: 7 - pinned)
        let frames = row.frames(list.outline())
        let rects = list.tabs.compactMap { frames.tabs[$0.id] } + [frames.newTabButton]
        #expect(rects.count == 8)
        for (a, b) in zip(rects, rects.dropFirst()) { #expect(a.maxX < b.minX) }
        expectResting(list, row, "tabs on top")
        let left = row.slot(
            for: CGRect(x: -80, y: 0, width: 150, height: 34), in: self.list(pinned: 0, regular: 3).outline(), current: nil,
            isGroup: false)
        #expect(left == TabSlot(.pinned, 0))
    }

    // MARK: Tabs on top

    @Test(arguments: [1, 4, 10], [500.0, 900, 2000])
    func `tabs on top share the bar equally up to a largest width, and the button for a new one follows the last`(
        count: Int, width: Double
    ) {
        let list = list(pinned: 0, regular: count), ids = list.tabs.map(\.id)
        let frames = HorizontalTabArrangement(width: width, active: ids[0]).frames(list.outline())
        let widths = ids.map { frames.tabs[$0]!.width }
        #expect(frames.newTabButton.minX == frames.tabs[ids[count - 1]]!.maxX + 4, "right beside the last tab")
        #expect(frames.newTabButton.width == frames.newTabButton.height && frames.size.width == frames.newTabButton.maxX)
        if widths[count - 1] == 36 {
            #expect(frames.size.width >= width, "only icons, and the bar scrolls")
        } else if widths[count - 1] < HorizontalTabArrangement.widest {
            #expect(abs(frames.size.width - width) < 0.01, "from one end to the other")
        } else {
            #expect(frames.size.width < width && widths.max()! == HorizontalTabArrangement.widest)
        }
        if widths.min()! >= 132 { #expect(widths.max()! - widths.min()! < 0.01) }
        #expect(widths[0] >= 132)
    }

    @Test(arguments: TabSize.allCases) func `a click anywhere in the row on top is for a tab, up to the edge of the window`(
        size: TabSize
    ) {
        var list = list(pinned: 2, regular: 8)
        let ids = list.regular.map(\.id)
        list.group([ids[1], ids[2]])
        list.openSideBySide([ids[4], ids[5]])
        let outline = list.outline(), frames = HorizontalTabArrangement(width: 1400, size: size, active: ids[0]).frames(outline)
        let touch = outline.rows.filter { $0.id != .newTab }.compactMap { frames.touch[$0.id] }
        for (left, right) in zip(touch, touch.dropFirst()) { #expect(abs(left.maxX - right.minX) < 0.01) }
        #expect(touch.allSatisfy { $0.minY == 0 && $0.maxY == ShellLayout.tabRow })
        for tab in frames.tabs.values { #expect(tab.midY == ShellLayout.tabRow / 2, "in the middle, as the window buttons are") }
        let tab = frames.tabs[ids[0]]!
        #expect(size == .compact || ShellLayout.tabRow - tab.minY == 34, "the open one with its foot on the toolbar")
        #expect(
            tab.minX >= HorizontalTabArrangement.flare && ShellLayout.tabRow - tab.maxY >= 6,
            "the background of another one does not touch it")
    }

    @Test func `many tabs shrink to their icons, and the one in view keeps its name`() {
        let list = list(pinned: 2, regular: 60), ids = list.regular.map(\.id)
        let bar = HorizontalTabArrangement(width: 900, active: ids[30]), frames = bar.frames(list.outline())
        #expect(frames.tabs[ids[30]]!.width == 132)
        #expect(ids.filter { $0 != ids[30] }.allSatisfy { frames.tabs[$0]!.width == 36 })
        #expect(frames.size.width > 900, "then it scrolls")
        // One that is held over the bar is counted, so nothing changes its width.
        var rest = list
        rest.close(ids[30])
        #expect(bar.share(rest.outline(), isComing: true) == bar.share(list.outline()))
    }

    @Test func `closed one after the other, the next tab comes to the same place`() {
        var list = list(pinned: 0, regular: 8)
        let ids = list.tabs.map(\.id)
        list.select(ids[2])
        var bar = HorizontalTabArrangement(width: 1200, active: ids[2])
        bar.kept = bar.share(list.outline())
        let place = bar.frames(list.outline()).tabs[ids[2]]!
        for next in ids[3...6] {
            list.close(list.activeID!)
            list.select(next)
            bar.active = next
            #expect(bar.frames(list.outline()).tabs[next] == place)
        }
        bar.kept = nil
        #expect(bar.frames(list.outline()).tabs[ids[6]]!.width > place.width, "they grow when the pointer is gone")
    }

    @Test func `a list scrolls by itself only near its ends, faster the closer`() {
        #expect(Drag.scrollSpeed(at: 300, length: 600) == 0 && Drag.scrollSpeed(at: 60, length: 600) == 0)
        #expect(Drag.scrollSpeed(at: 30, length: 600) < 0 && Drag.scrollSpeed(at: 580, length: 600) > 0)
        #expect(Drag.scrollSpeed(at: 5, length: 600) < Drag.scrollSpeed(at: 30, length: 600))
        #expect(Drag.scrollSpeed(at: 900, length: 600) == Drag.scrollSpeed(at: 600, length: 600))
        #expect(Drag.scrollSpeed(at: 0, length: 0) == 0)
    }

    @Test func `rubber band is exact inside and never runs away`() {
        #expect(Drag.rubberBand(50, in: 0...100) == 50)
        #expect(Drag.rubberBand(110, in: 0...100) > 100)
        #expect(Drag.rubberBand(110, in: 0...100) < 110)
        #expect(Drag.rubberBand(-10_000, in: 0...100) > -60)
    }

    @Test func `tabs from another window keep their identity, pins and split view, but not their group`() {
        var old = TabList(), new = TabList()
        let ids = (0..<4).map { old.open(url: URL(string: "https://site\($0).example/")!) }
        old.group([ids[0]], name: "Work")
        old.setPinned(true, ids[3])
        old.openSideBySide([ids[1], ids[2]])
        new.open(url: nil)
        new.take([ids[0], ids[3]].compactMap { old[$0] })
        #expect(new.activeID == ids[0] && new[ids[0]]?.groupID == nil && new.groups.isEmpty)
        #expect(new[ids[3]]?.isPinned == true)
        new.take([ids[1], ids[2]].compactMap { old[$0] }, split: old.split(of: ids[1]))
        #expect(new.split(of: ids[1])?.panes == [ids[1], ids[2]])
        new.take([ids[0]].compactMap { old[$0] })
        #expect(new.tabs.count == 5, "never twice")
    }
}
