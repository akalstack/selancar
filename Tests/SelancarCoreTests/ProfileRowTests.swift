import CoreGraphics
import Testing

@testable import SelancarCore

struct ProfileRowTests {
    private let ids = (0..<9).map { _ in Profile.ID() }

    @Test(arguments: [2, 6, 7, 9], [164, 224, 384] as [CGFloat])
    func `every profile has a place, or is behind the last one`(count: Int, width: CGFloat) {
        let all = Array(ids.prefix(count))
        for current in all {
            let row = ProfileRow(all, current: current, width: width)
            #expect(row.shown.contains(current) && Set(row.shown + row.rest) == Set(all))
            let places = row.shown.count + (row.rest.isEmpty ? 0 : 1)
            #expect(CGFloat(places) * row.slot <= width && places >= min(count, 6))
            #expect(row.slot >= 27, "a target that is easy to hit")
            // Whoever is in view, the others stand where they stood.
            #expect(row.shown.dropLast() == ProfileRow(all, current: all[0], width: width).shown.dropLast())
        }
    }

    @Test func `a profile goes to the place of another`() {
        var list = ProfileList()
        let first = list.first.id, second = list.add(name: "Work").id, third = list.add(name: "Club").id
        list.move(first, to: third)
        #expect(list.all.map(\.id) == [second, third, first])
        list.move(first, to: second)
        #expect(list.all.map(\.id) == [first, second, third])
    }

    @Test(arguments: SidebarSide.allCases, [180, 240, 400] as [CGFloat])
    func `the row is below the tabs at the bottom of the sidebar`(side: SidebarSide, width: CGFloat) {
        func layout(_ hasRow: Bool, open: Bool = true) -> ShellLayout {
            ShellLayout(
                window: CGSize(width: 1400, height: 800), isSidebarOpen: open, isSidebarPeeking: !open, side: side,
                sidebarWidth: width, isAssistantOpen: false, hasProfileRow: hasRow)
        }
        for open in [true, false] {
            let with = layout(true, open: open)
            #expect(with.sidebar.contains(with.profileRow) && with.profileRow.maxY == with.sidebar.maxY)
            #expect(with.tabArea(contentWidth: 0).maxY == with.profileRow.minY)
            #expect(layout(false, open: open).tabArea(contentWidth: 0).maxY == with.sidebar.maxY, "no empty space without it")
        }
    }
}
