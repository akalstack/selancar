import CoreGraphics
import Foundation
import Testing
@testable import SelancarCore

struct SplitLayoutTests {
    let ids = (0..<6).map { _ in TabID() }
    let area = CGRect(x: 100, y: 50, width: 1200, height: 800)

    /// Which page is where, as letters: "ab" is a row, "ab/cd" a grid.
    private func picture(_ layout: SplitLayout) -> String {
        let frames = layout.frames(in: area)
        let rows = Dictionary(grouping: frames) { $0.value.minY == area.minY ? 0 : 1 }
        return [0, 1].compactMap { row in
            rows[row].map {
                $0.sorted { $0.value.minX < $1.value.minX }.map { String("abcdef".map { $0 }[ids.firstIndex(of: $0.key)!]) }
                    .joined()
            }
        }.joined(separator: "/")
    }

    @Test func `two and three stand in a row, four in a grid`() {
        #expect(picture(SplitLayout(Array(ids[0..<2]))) == "ab")
        #expect(picture(SplitLayout(Array(ids[0..<3]))) == "abc")
        #expect(picture(SplitLayout(Array(ids[0..<4]))) == "ab/cd")
        #expect(SplitLayout(Array(ids[0..<4])).panes == Array(ids[0..<4]))
        #expect(SplitLayout(ids).panes.count == 4)
    }

    @Test func `pages fill the area without overlapping`() {
        for count in 2...4 {
            let frames = SplitLayout(Array(ids[0..<count])).places(in: area).values.map { $0 }
            #expect(frames.reduce(CGRect.null) { $0.union($1) } == area)
            for (index, a) in frames.enumerated() { for b in frames[(index + 1)...] { #expect(!a.intersects(b)) } }
        }
    }

    @Test(arguments: [
        (SplitEdge.left, "ba"), (.right, "ab"), (.top, "b/a"), (.bottom, "a/b"),
    ])
    func `a page lands on the side it is dropped on`(edge: SplitEdge, expected: String) {
        var layout = SplitLayout([ids[0]])
        layout.insert(ids[1], edge, of: ids[0])
        #expect(picture(layout) == expected)
    }

    @Test func `every way to a fourth page ends in a grid`() {
        for start in ["row", "stack"] {
            for target in 0..<3 {
                for edge in SplitEdge.allCases {
                    var layout = SplitLayout([ids[0], ids[1]])
                    layout.insert(ids[2], start == "row" ? .right : .bottom, of: ids[1])
                    layout.insert(ids[3], edge, of: ids[target])
                    let frames = layout.frames(in: area)
                    #expect(frames.count == 4)
                    #expect(
                        frames.values.allSatisfy { abs($0.width - 597) < 1 && $0.height == 378 },
                        "the bar of the lower ones is no part of a page")
                    let hasRoom = layout.insert(ids[4], .left, of: ids[0])
                    #expect(!hasRoom, "no room for a fifth")
                }
            }
        }
    }

    @Test func `the others fill the space and keep their proportions`() {
        var layout = SplitLayout(Array(ids[0..<3]))
        layout.move(.column(0), to: area.minX + 600, in: area)
        layout.remove(ids[2])
        let frames = layout.frames(in: area)
        #expect(frames[ids[0]]!.width > frames[ids[1]]!.width * 2)
        #expect(frames[ids[1]]!.maxX == area.maxX)
        var grid = SplitLayout(Array(ids[0..<4]))
        grid.remove(ids[3])
        #expect(grid.frames(in: area)[ids[1]]!.height == area.height)
    }

    @Test func `pages trade places and move`() {
        var layout = SplitLayout(Array(ids[0..<3]))
        layout.swap(ids[0], ids[2])
        #expect(picture(layout) == "cba")
        layout.move(ids[2], .right, of: ids[0])
        #expect(picture(layout) == "bac")
        layout.move(ids[1], .bottom, of: ids[2])
        #expect(picture(layout) == "ac/b")
        let before = layout
        layout.move(ids[0], .left, of: ids[2])
        #expect(layout == before, "it is already there")
    }

    @Test func `a line stops before a page gets too small, and a double click makes them equal`() {
        var layout = SplitLayout([ids[0], ids[1]])
        layout.move(.column(0), to: -500, in: area)
        #expect(layout.frames(in: area)[ids[0]]!.width == SplitLayout.minimumPane.width)
        layout.move(.column(0), to: 5000, in: area)
        #expect(layout.frames(in: area)[ids[1]]!.width == SplitLayout.minimumPane.width)
        layout.equalize(.column(0))
        #expect(layout.frames(in: area)[ids[0]]!.width == 597)
        var grid = SplitLayout(Array(ids[0..<4]))
        grid.move(.row(1), to: area.minY + 300, in: area)
        let frames = grid.frames(in: area)
        #expect(frames[ids[1]]!.height == 297 && frames[ids[0]]!.height == 378, "each column has its own line")
        #expect(grid.dividers(in: area).count == 3)
        for (_, frame) in grid.dividers(in: area) {
            #expect(grid.places(in: area).values.allSatisfy { !$0.intersects(frame) })
        }
    }

    @Test func `a narrow window keeps every page usable or says that they do not fit`() {
        var layout = SplitLayout(Array(ids[0..<3]))
        layout.move(.column(1), to: area.maxX - 240, in: area)
        layout.move(.column(0), to: area.minX + 240, in: area)
        let small = CGRect(x: 0, y: 0, width: 820, height: 500)
        #expect(layout.fits(in: small.size))
        #expect(layout.fitted(in: small.size).frames(in: small).values.allSatisfy { $0.width >= 239 })
        #expect(!layout.fits(in: CGSize(width: 700, height: 500)))
        #expect(!SplitLayout(Array(ids[0..<4])).fits(in: CGSize(width: 900, height: 300)))
    }

    @Test func `two pages above each other are never lower than is useful`() {
        var stack = SplitLayout([ids[0]])
        stack.insert(ids[1], .bottom, of: ids[0])
        stack.move(.row(0), to: area.maxY, in: area)
        #expect(stack.frames(in: area)[ids[1]]!.height == SplitLayout.minimumPane.height)
        let small = CGRect(x: 0, y: 0, width: 500, height: 364)
        #expect(stack.fits(in: small.size) && !stack.fits(in: CGSize(width: 500, height: 363)))
        #expect(stack.fitted(in: small.size).frames(in: small).values.allSatisfy { $0.height == SplitLayout.minimumPane.height })
    }

    @Test func `neighbours for the keyboard`() {
        let grid = SplitLayout(Array(ids[0..<4]))
        #expect(grid.neighbor(of: ids[0], .right) == ids[1] && grid.neighbor(of: ids[0], .bottom) == ids[2])
        #expect(grid.neighbor(of: ids[3], .left) == ids[2] && grid.neighbor(of: ids[3], .top) == ids[1])
        #expect(grid.neighbor(of: ids[0], .left) == nil && grid.neighbor(of: ids[2], .bottom) == nil)
    }

    // MARK: Folding

    /// Two, three and four pages, in a row, stacked and in a grid.
    private var shapes: [SplitLayout] {
        var stack = SplitLayout([ids[0]])
        stack.insert(ids[1], .bottom, of: ids[0])
        var corner = SplitLayout([ids[0], ids[1]]), other = corner
        corner.insert(ids[2], .bottom, of: ids[0])
        other.insert(ids[2], .bottom, of: ids[1])
        var grid = SplitLayout(Array(ids[0..<4]))
        grid.move(.row(1), to: area.minY + 300, in: area)
        grid.move(.column(0), to: area.minX + 500, in: area)
        return (2...4).map { SplitLayout(Array(ids[0..<$0])) } + [stack, corner, other, grid]
    }

    /// Every way to fold some of them.
    private var folds: [(before: SplitLayout, after: SplitLayout)] {
        shapes.flatMap { shape in
            (1..<(1 << shape.panes.count) - 1).map { bits in
                var next = shape
                for (index, id) in shape.panes.enumerated() where bits & 1 << index != 0 { next.fold(id) }
                return (shape, next)
            }
        }
    }

    @Test func `however pages are folded, the others and the strips fill the window and never overlap`() {
        for (_, layout) in folds {
            let places = layout.places(in: area), strips = layout.strips(in: area)
            #expect(Set(places.keys) == Set(layout.panes) && Set(strips.keys) == Set(layout.folded))
            #expect(strips.values.allSatisfy { $0.width == SplitLayout.strip })
            var gaps: CGFloat = 0
            for (id, frame) in places {
                #expect(area.contains(frame))
                #expect(places.allSatisfy { $0.key == id || !$0.value.intersects(frame) })
                gaps += frame.width * frame.height
            }
            #expect(gaps > area.width * area.height * 0.97, "nothing stays empty: \(layout.folded.count) folded")
            for (_, line) in layout.dividers(in: area) { #expect(places.values.allSatisfy { !$0.intersects(line) }) }
            #expect(layout.fits(in: area.size) && layout.fitted(in: area.size) == layout)
        }
    }

    @Test func `a page that is opened again is where it was, in its old size`() {
        for (before, after) in folds {
            var layout = after
            for id in after.folded { layout.unfold(id) }
            #expect(layout == before)
        }
    }

    @Test func `in a grid the page beside a folded one gets the whole row, and the strip stands at the edge`() {
        var grid = SplitLayout(Array(ids[0..<4]))
        grid.fold(ids[1])
        let pages = grid.frames(in: area), strip = grid.strips(in: area)[ids[1]]!
        #expect(strip.maxX == area.maxX && strip.minY == area.minY && strip.height == pages[ids[0]]!.height)
        #expect(pages[ids[0]]!.minX == area.minX && pages[ids[0]]!.maxX == strip.minX - SplitLayout.gap)
        #expect(pages[ids[2]]!.width == pages[ids[3]]!.width, "the other row is as it was")
    }

    @Test func `one page always stays open`() {
        var pair = SplitLayout([ids[0], ids[1]])
        pair.fold(ids[0])
        #expect(!pair.canFold(ids[1]))
        pair.fold(ids[1])
        #expect(pair.open == [ids[1]])
        #expect(SplitLayout(Array(ids[0..<3])).openNeighbor(of: ids[2]) == ids[1])
    }

    @Test func `a strip that moves stays folded, and a line beside it still moves pages`() {
        var row = SplitLayout(Array(ids[0..<3]))
        row.fold(ids[1])
        let before = row.frames(in: area)[ids[0]]!.width
        #expect(row.dividers(in: area).map(\.divider) == [.column(0)])
        row.move(.column(0), to: area.minX + before + 80, in: area)
        #expect(abs(row.frames(in: area)[ids[0]]!.width - before - 77) <= 1)
        row.move(ids[1], .left, of: ids[0])
        #expect(row.panes == [ids[1], ids[0], ids[2]] && row.isFolded(ids[1]))
        #expect(row.strips(in: area)[ids[1]]!.minX == area.minX)
    }

    @Test func `folded pages come back after a restart, and what was saved before has none`() throws {
        var row = SplitLayout(Array(ids[0..<3]))
        let old = try JSONEncoder().encode(row)
        #expect(!String(decoding: old, as: UTF8.self).contains("folded"))
        #expect(try JSONDecoder().decode(SplitLayout.self, from: old).folded.isEmpty)
        row.fold(ids[2])
        #expect(try JSONDecoder().decode(SplitLayout.self, from: JSONEncoder().encode(row)) == row)
    }

    @Test func `beside a strip a page is dropped left or right, never above`() {
        let strip = CGRect(x: 100, y: 0, width: 36, height: 800)
        func target(_ x: CGFloat) -> SplitDrop? {
            SplitDrop.target(at: CGPoint(x: x, y: 5), panes: [ids[0]: strip], current: nil, allowsSwap: true, strips: [ids[0]])
        }
        #expect(target(105) == .beside(ids[0], .left) && target(130) == .beside(ids[0], .right))
    }

    // MARK: Dropping

    @Test func `the middle of a page does nothing, its sides do`() {
        let panes = [ids[0]: area]
        func target(_ x: CGFloat, _ y: CGFloat) -> SplitDrop? {
            SplitDrop.target(
                at: CGPoint(x: area.minX + area.width * x, y: area.minY + area.height * y), panes: panes, current: nil)
        }
        #expect(target(0.5, 0.5) == nil)
        #expect(target(0.1, 0.5) == .beside(ids[0], .left) && target(0.9, 0.5) == .beside(ids[0], .right))
        #expect(target(0.5, 0.1) == .beside(ids[0], .top) && target(0.5, 0.95) == .beside(ids[0], .bottom))
        #expect(target(1.2, 0.5) == nil)
        #expect(
            SplitDrop.target(at: CGPoint(x: area.midX, y: area.midY), panes: panes, current: nil, allowsSwap: true)
                == .swap(ids[0]))
    }

    @Test func `the place stays while the pointer is in it, so nothing flickers`() {
        var layout = SplitLayout([ids[0]])
        layout.insert(ids[1], .left, of: ids[0])
        let landing = layout.frames(in: area)[ids[1]]!
        let middle = CGPoint(x: landing.maxX - 5, y: area.midY)
        #expect(SplitDrop.target(at: middle, panes: [ids[0]: area], current: nil) == nil)
        let drop = SplitDrop.beside(ids[0], .left)
        #expect(SplitDrop.target(at: middle, panes: [ids[0]: area], current: (drop, landing)) == drop)
    }
}

struct SplitTabTests {
    var list = TabList()
    var ids: [TabID] = []

    init() { ids = "abcdef".map { list.open(url: nil, title: String($0)) } }

    private var titles: String { list.tabs.map(\.title).joined() }

    /// Side by side, and the first one folded.
    private mutating func fold() {
        list.select(ids[1])
        list.openSideBySide([ids[0], ids[1], ids[2]])
        var layout = list.split(of: ids[1])!
        layout.fold(ids[0])
        list.setLayout(layout)
    }

    @Test mutating func `going to a folded page opens it, and going to another one does not`() {
        fold()
        list.select(ids[2])
        #expect(list.split(of: ids[1])?.folded == [ids[0]])
        list.select(ids[0])
        #expect(list.split(of: ids[1])?.folded == [])
    }

    @Test mutating func `closing the active page goes to an open one, and a folded one opens only when it is the last`() {
        fold()
        list.close([ids[1]])
        #expect(list.activeID == ids[2] && list.split(of: ids[2])?.folded == [ids[0]])
        list.close([ids[2]])
        #expect(list.activeID == ids[0])
    }

    @Test mutating func `a folded page may sleep while the others are in view`() {
        fold()
        let loaded = Set(ids[0..<3])
        #expect(SleepPlan.others(in: list, loaded: loaded) == [ids[0]])
    }

    @Test mutating func `side by side makes one item where the first tab was`() {
        list.select(ids[4])
        list.openSideBySide([ids[1], ids[4]])
        #expect(titles == "abecdf")
        #expect(list.outline().units.count == 5)
        #expect(list.split(of: ids[4])?.lastActive == ids[4])
        let one = list.openSideBySide([ids[1]]), six = list.openSideBySide(ids)
        #expect(!one && !six, "two to four")
    }

    @Test mutating func `dropping a tab beside a page, and a fifth is refused`() {
        list.split([ids[3]], .left, of: ids[1])
        #expect(titles == "adbcef")
        list.split([ids[4], ids[5]], .right, of: ids[1])
        #expect(Set(list.split(of: ids[1])!.panes) == [ids[1], ids[3], ids[4], ids[5]])
        #expect(list.splitting([ids[0]], .top, of: ids[1]) == nil)
        list.split([ids[0]], .right, of: ids[1])
        #expect(list.outline().units.count == 3)
    }

    @Test mutating func `a page taken from another split view leaves the rest there`() {
        list.openSideBySide([ids[0], ids[1], ids[2]])
        list.split([ids[1]], .right, of: ids[4])
        #expect(list.split(of: ids[0])?.panes == [ids[0], ids[2]])
        #expect(list.split(of: ids[4])?.panes == [ids[4], ids[1]])
        list.split([ids[0]], .right, of: ids[3])
        #expect(list.split(of: ids[2]) == nil, "one page alone is no split view")
    }

    @Test mutating func `it moves, pins and groups as one`() throws {
        list.openSideBySide([ids[1], ids[2]])
        list.move(ids[2], to: TabSlot(.list, 9))
        #expect(titles == "adefbc" && list.split(of: ids[1]) != nil)
        let group = list.group([ids[1]])!
        #expect(list.tabs(in: group) == [ids[1], ids[2]])
        list.setPinned(true, ids[2])
        #expect(titles == "bcadef" && list.pinned.count == 2 && list.groups.isEmpty)
        list.separate(ids[1])
        #expect(list.pinned.count == 2 && list.split(of: ids[1]) == nil && list.outline().pinned.count == 2)
    }

    @Test mutating func `closing the page in view stays in the split view`() {
        list.openSideBySide([ids[1], ids[2], ids[3]])
        list.select(ids[2])
        list.close(ids[2])
        #expect(list.activeID == ids[1])
        #expect(list.split(of: ids[1])?.panes == [ids[1], ids[3]])
        list.close(ids[1])
        #expect(list.split(of: ids[3]) == nil && list.activeID == ids[3])
        list.reopen()
        list.reopen()
        #expect(list.split(of: ids[2])?.panes == [ids[1], ids[2], ids[3]], "and comes back whole")
    }

    @Test mutating func `taking a page out puts it right after`() {
        list.openSideBySide([ids[1], ids[2], ids[3]])
        list.takeOut(ids[1])
        #expect(titles == "acdbef" && list.split(of: ids[2])?.panes == [ids[2], ids[3]])
        list.takeOut(ids[2])
        #expect(list.split(of: ids[3]) == nil && titles == "adcbef")
    }

    @Test mutating func `a number goes to the page used last`() {
        list.openSideBySide([ids[1], ids[2]])
        list.select(ids[2])
        list.select(ids[5])
        list.select(shortcut: 2)
        #expect(list.activeID == ids[2])
        #expect(list.landing(for: ids[1]) == ids[1], "inside it, a click goes to that page")
    }

    @Test mutating func `a layout with other pages is refused`() {
        list.openSideBySide([ids[1], ids[2]])
        var layout = list.split(of: ids[1])!
        layout.swap(ids[1], ids[2])
        list.setLayout(layout)
        #expect(titles == "acbdef")
        layout.remove(ids[1])
        list.setLayout(layout)
        #expect(list.split(of: ids[1])?.panes.count == 2)
    }

    @Test mutating func `a split view goes to Earlier only as a whole`() {
        let start = Date(timeIntervalSince1970: 0)
        list = TabList()
        ids = "abc".map { list.open(url: nil, title: String($0), at: start) }
        list.openSideBySide([ids[0], ids[1]])
        list.sweep(olderThan: 10, now: start + 100, keeping: [ids[0]])
        #expect(list.tabs.allSatisfy { !$0.isEarlier })
        list.sweep(olderThan: 10, now: start + 100)
        #expect(list.tabs.filter(\.isEarlier).count == 2)
    }
}
