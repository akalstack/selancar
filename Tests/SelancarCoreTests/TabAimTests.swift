import CoreGraphics
import SelancarCore
import Testing

/// Order, target or nothing: what a tab held over the list is about to do.
struct TabAimTests {
    enum Side: CaseIterable {
        case vertical, horizontal
        var arrangement: any TabArrangement {
            self == .vertical ? VerticalTabArrangement(width: 220) : HorizontalTabArrangement(width: 2400)
        }
    }

    private var list = TabList()
    private var ids: [TabID] = []

    init() { ids = "abcdef".map { list.open(url: nil, title: String($0)) } }

    /// - Parameter part: Of the row, from its start.
    private func aim(
        _ part: CGFloat, of row: TabOutline.RowID, holding held: [TabID], speed: CGFloat = 40, _ side: Side,
        current: TabAim? = nil, takes: (TabOutline.Unit) -> Bool = { _ in true }
    ) throws -> TabAim {
        let outline = list.outline(), frames = side.arrangement.frames(outline)
        let frame = try #require(frames.rows[row])
        let point =
            side == .vertical
            ? CGPoint(x: frame.midX, y: frame.minY + frame.height * part)
            : CGPoint(x: frame.minX + frame.width * part, y: frame.midY)
        return TabAim.find(
            at: point, speed: speed, held: held, in: outline, frames, isVertical: side == .vertical, current: current,
            takes: takes)
    }

    @Test(arguments: Side.allCases) func `the middle of a row is a target, and its edges are for the order`(side: Side) throws {
        let below = TabOutline.RowID.unit(ids[3]), above = TabOutline.RowID.unit(ids[1]), held = [ids[2]]
        for part in [0.3, 0.5, 0.7] {
            #expect(try aim(part, of: below, holding: held, side) == .onto(below))
            #expect(try aim(part, of: above, holding: held, side) == .onto(above))
        }
        // The edge that is reached first waits, so the row can be hit at all.
        #expect(try aim(0.1, of: below, holding: held, side) == .wait && aim(0.9, of: below, holding: held, side) == .order)
        #expect(try aim(0.9, of: above, holding: held, side) == .wait && aim(0.1, of: above, holding: held, side) == .order)
        #expect(try aim(0.5, of: .unit(ids[2]), holding: held, side) == .wait, "its own gap")
    }

    @Test(arguments: Side.allCases) func `a quick hand only changes the order`(side: Side) throws {
        for part in [0.1, 0.5, 0.9] {
            for id in ids {
                #expect(try aim(part, of: .unit(id), holding: [ids[2]], speed: 900, side) == .order)
            }
        }
    }

    @Test(arguments: Side.allCases) func `a target stays one while the hand trembles`(side: Side) throws {
        let row = TabOutline.RowID.unit(ids[3])
        #expect(try aim(0.22, of: row, holding: [ids[2]], speed: 900, side, current: .onto(row)) == .onto(row))
        #expect(try aim(0.95, of: row, holding: [ids[2]], side, current: .onto(row)) == .order)
    }

    @Test(arguments: Side.allCases) mutating func `pinned tabs and names of groups are no target, a tab inside a group is`(
        side: Side
    ) throws {
        list.setPinned(true, ids[0])
        let made = list.group([ids[4], ids[5]], name: "Trip")
        let group = try #require(made)
        #expect(try aim(0.5, of: .group(group), holding: [ids[2]], side) == .order)
        #expect(try aim(0.5, of: .unit(ids[4]), holding: [ids[2]], side) == .onto(.unit(ids[4])))
        #expect(try aim(0.5, of: .unit(ids[0]), holding: [ids[2]], side) == .order)
        #expect(try aim(0.5, of: .unit(ids[2]), holding: [ids[0]], side) == .order, "a pinned one on its way out")
        #expect(try aim(0.5, of: .newTab, holding: [ids[2]], side) == .order)
    }

    @Test(arguments: Side.allCases) func `what cannot share its place makes room as always`(side: Side) throws {
        #expect(try aim(0.5, of: .unit(ids[3]), holding: [ids[2]], side, takes: { _ in false }) == .order)
    }

    /// Whether they fit is said by the split view itself, so the row can say why not.
    @Test mutating func `a split view is one target, also when it is full`() throws {
        list.openSideBySide(Array(ids[2...5]))
        #expect(try aim(0.5, of: .unit(ids[2]), holding: [ids[0]], .vertical) == .onto(.unit(ids[2])))
        #expect(list.splitting([ids[0]], .right, of: ids[5]) == nil)
    }

    @Test(arguments: Side.allCases) mutating func `the target shows its pages as they will be`(side: Side) throws {
        list.openSideBySide([ids[2], ids[3]])
        let outline = list.outline()
        var frames = side.arrangement.frames(outline)
        let unit = try #require(outline.units.first { $0.tabs.count == 2 }), row = try #require(frames.rows[.unit(ids[2])])
        let places = frames.makeRoom(for: 1, in: unit)
        let all = try unit.tabs.map { try #require(frames.tabs[$0]) } + places
        #expect(all.count == 3 && all[0].minX == row.minX && abs(all[2].maxX - row.maxX) < 0.01)
        #expect(zip(all, all.dropFirst()).allSatisfy { abs($0.maxX - $1.minX) < 0.01 && abs($0.width - $1.width) < 0.01 })
    }
}
