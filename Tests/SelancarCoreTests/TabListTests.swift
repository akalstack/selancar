import Foundation
import Testing
@testable import SelancarCore

struct TabListTests {
    var list = TabList()

    private func titles(_ list: TabList) -> [String] { list.tabs.map(\.title) }

    private mutating func open(_ titles: String...) -> [TabID] {
        titles.map { list.open(url: nil, title: $0) }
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
        #expect(list.reopen() == ids[1])
        #expect(titles(list) == ["b", "a", "c"])
        #expect(list[ids[1]]?.isPinned == true)
        #expect(list.activeID == ids[1])
        #expect(list.reopen() == nil)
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
    let ids = (0..<7).map { _ in TabID() }

    @Test func `rows sit below pinned tiles without overlapping`() {
        let frames = arrangement.frames(pinned: Array(ids[0..<5]), regular: Array(ids[5...]))
        let rects = ids.compactMap { frames.tabs[$0] } + [frames.newTabButton]
        #expect(rects.count == 8)
        for (index, a) in rects.enumerated() {
            for b in rects[(index + 1)...] { #expect(!a.intersects(b)) }
            #expect(a.maxX <= 220.01)
        }
    }

    @Test(arguments: [0, 1, 4, 5])
    func `every resting tab is already in its nearest slot`(pinnedCount: Int) {
        let pinned = Array(ids[0..<pinnedCount]), regular = Array(ids[pinnedCount...])
        let frames = arrangement.frames(pinned: pinned, regular: regular)
        for (index, id) in regular.enumerated() {
            let rect = frames.tabs[id]!
            let slot = arrangement.slot(
                forCenter: CGPoint(x: rect.midX, y: rect.midY), pinnedCount: pinnedCount, regularCount: regular.count - 1)
            #expect(slot == TabSlot(isPinned: false, index: min(index, regular.count - 1)))
        }
        for (index, id) in pinned.enumerated() where pinnedCount > 1 {
            let rect = frames.tabs[id]!
            // The dragged tile is left out of the count, so only slots on the same line are comparable.
            guard pinnedCount <= 4 else { continue }
            let slot = arrangement.slot(
                forCenter: CGPoint(x: rect.midX, y: rect.midY), pinnedCount: pinnedCount - 1, regularCount: regular.count)
            #expect(slot == TabSlot(isPinned: true, index: index))
        }
    }

    @Test func `pulling a row above the list pins it`() {
        let slot = arrangement.slot(forCenter: CGPoint(x: 100, y: -5), pinnedCount: 0, regularCount: 3)
        #expect(slot == TabSlot(isPinned: true, index: 0))
    }

    @Test(arguments: [0, 1, 4], [400.0, 900, 2000])
    func `tabs on top do not overlap and know their slot`(pinnedCount: Int, width: Double) {
        let row = HorizontalTabArrangement(width: width)
        let pinned = Array(ids[0..<pinnedCount]), regular = Array(ids[pinnedCount...])
        let frames = row.frames(pinned: pinned, regular: regular)
        let rects = ids.compactMap { frames.tabs[$0] } + [frames.newTabButton]
        #expect(rects.count == ids.count + 1)
        for (a, b) in zip(rects, rects.dropFirst()) { #expect(a.maxX < b.minX) }
        for (index, id) in regular.enumerated() {
            let rect = frames.tabs[id]!
            let slot = row.slot(
                forCenter: CGPoint(x: rect.midX, y: rect.midY), pinnedCount: pinnedCount, regularCount: regular.count - 1)
            #expect(slot == TabSlot(isPinned: false, index: index))
        }
        #expect(row.slot(forCenter: CGPoint(x: -5, y: 10), pinnedCount: 0, regularCount: 3) == TabSlot(isPinned: true, index: 0))
    }

    @Test func `rubber band is exact inside and never runs away`() {
        #expect(Drag.rubberBand(50, in: 0...100) == 50)
        #expect(Drag.rubberBand(110, in: 0...100) > 100)
        #expect(Drag.rubberBand(110, in: 0...100) < 110)
        #expect(Drag.rubberBand(-10_000, in: 0...100) > -60)
    }
}
