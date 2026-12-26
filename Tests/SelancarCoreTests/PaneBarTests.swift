import CoreGraphics
import Testing
@testable import SelancarCore

/// The bar above each of several pages.
struct PaneBarTests {
    let ids = (0..<4).map { _ in TabID() }

    private func layout(
        _ count: Int, width: CGFloat = 1440, tabs: TabLayout = .vertical, sidebar: Bool = true, panel: Bool = false,
        side: SidebarSide = .left, windowButtons: Int = 0, extensions: Int = 0
    ) -> ShellLayout {
        var layout = ShellLayout(
            window: CGSize(width: width, height: 900), tabs: tabs, isSidebarOpen: sidebar, side: side,
            toolbarButtons: windowButtons, isAssistantOpen: panel, extensionCount: extensions)
        layout.hasCards = true
        layout.split = SplitLayout(Array(ids[0..<count]))
        layout.activePane = ids[0]
        layout.paneButtons = PaneBar.ofPage
        return layout
    }

    /// Every way a window with pages side by side can look.
    private var all: [ShellLayout] {
        [760, 900, 1100, 1440, 2200].flatMap { width in
            (2...4).flatMap { count in
                TabLayout.allCases.flatMap { tabs in
                    [(true, false), (false, false), (true, true), (false, true)].flatMap { sidebar, panel in
                        [0, 2].flatMap { buttons in
                            SidebarSide.allCases.map {
                                layout(
                                    count, width: width, tabs: tabs, sidebar: sidebar, panel: panel, side: $0,
                                    windowButtons: buttons, extensions: 5)
                            }
                        }
                    }
                }
            }
        }.filter { $0.split!.fits(in: $0.page.size) }
    }

    private func hasRoom(_ layout: ShellLayout) -> Bool {
        layout.split!.frames(in: layout.page).values.allSatisfy { $0.width >= 300 }
    }

    private func what(_ layout: ShellLayout) -> String {
        let bars = layout.paneBars.values.map { "\($0.frame) \($0.head) \($0.isJoined)" }.sorted()
        return
            "\(layout.window.width) \(layout.tabs) \(layout.side) sidebar \(layout.isSidebarOpen) panel \(layout.isAssistantOpen) \(bars)"
    }

    @Test func `one page has no bar of its own`() {
        var layout = layout(2)
        layout.split = nil
        #expect(layout.paneBars.isEmpty)
    }

    @Test func `the upper bars are the toolbar, each over its page, and the lower ones touch theirs`() throws {
        let layout = layout(4), pages = layout.split!.frames(in: layout.page), bars = layout.paneBars
        #expect(bars.count == 4)
        for (index, id) in ids.enumerated() {
            let bar = try #require(bars[id]), page = try #require(pages[id])
            #expect(bar.isOnTop == (index < 2))
            #expect(abs(bar.addressInWindow.midX - page.midX) < 60)
            if bar.isOnTop {
                #expect(bar.addressInWindow.midY == layout.rowMiddle, "in the row of the window buttons")
            } else {
                #expect(bar.frame.maxY == page.minY && bar.frame.minX == page.minX && bar.frame.width == page.width)
            }
        }
    }

    @Test func `no bar covers another, a page or what belongs to the window`() {
        #expect(all.count > 60)
        for layout in all {
            let bars = Array(layout.paneBars.values), pages = layout.split!.frames(in: layout.page)
            for (index, bar) in bars.enumerated() {
                #expect(bars[(index + 1)...].allSatisfy { !$0.frame.intersects(bar.frame) })
                #expect(pages.values.allSatisfy { !$0.intersects(bar.frame) })
                guard bar.isOnTop else { continue }
                if layout.toolbarButtons > 0 { #expect(!layout.navigation.intersects(bar.frame)) }
                if layout.visibleExtensions > 0 { #expect(!layout.extensionButtons.intersects(bar.frame)) }
                if !layout.isAssistantOpen { #expect(!layout.assistantButton.intersects(bar.frame)) }
                #expect(bar.frame.minX >= 0 && bar.frame.maxX <= layout.window.width)
            }
        }
    }

    @Test func `a bar and its page are one sheet, without a gap, and no two sheets touch`() throws {
        for layout in all {
            let bars = layout.paneBars, pages = layout.split!.frames(in: layout.page)
            for (id, bar) in bars {
                let page = try #require(pages[id])
                #expect(bar.head.contains(bar.addressInWindow))
                #expect(bars.allSatisfy { $0.key == id || !$0.value.head.intersects(bar.head) })
                #expect(layout.sheet.contains(bar.head))
                guard bar.isJoined else { continue }
                #expect(bar.head.maxY == page.minY && bar.head.minX == page.minX && bar.head.width == page.width)
            }
            // Where a page has room for the buttons of the window above it, every one is.
            if hasRoom(layout) { #expect(bars.values.allSatisfy { $0.isJoined }, "\(what(layout))") }
        }
    }

    @Test func `what the window has in the toolbar stands on the sheets at both ends`() throws {
        for layout in all where hasRoom(layout) {
            let bars = layout.paneBars, ends = layout.panesAtEnds
            let start = try #require(ends.start.flatMap { bars[$0]?.head }),
                end = try #require(ends.end.flatMap { bars[$0]?.head })
            if layout.toolbarButtons > 0 { #expect(start.contains(layout.navigation)) }
            if layout.visibleExtensions > 0 { #expect(end.contains(layout.extensionButtons)) }
            if !layout.isAssistantOpen { #expect(end.contains(layout.assistantButton)) }
        }
    }

    @Test func `a folded page at the edge leaves the buttons of the window alone`() throws {
        var layout = layout(2, sidebar: false, windowButtons: 1)
        layout.split!.fold(ids[0])
        let bar = try #require(layout.paneBars[ids[1]]), strip = try #require(layout.paneStrips[ids[0]])
        #expect(!bar.isJoined && layout.panesAtEnds.start == nil && !bar.head.intersects(layout.navigation))
        #expect(strip.minY == layout.page.minY, "the window buttons are above it")
        // With tabs on top nothing is there, so it begins as high as the sheet beside it.
        var top = self.layout(2, tabs: .horizontal)
        top.split!.fold(ids[0])
        let sheet = try #require(top.paneBars[ids[1]])
        #expect(sheet.isJoined && top.paneStrips[ids[0]]?.minY == sheet.head.minY)
    }

    @Test func `a folded page has no bar, and the bars of the others follow their pages`() throws {
        for count in 2...4 {
            for id in ids[0..<count] {
                var layout = layout(count)
                layout.split!.fold(id)
                let bars = layout.paneBars, pages = layout.split!.frames(in: layout.page)
                #expect(Set(bars.keys) == Set(layout.split!.open))
                for (id, bar) in bars {
                    let page = try #require(pages[id])
                    #expect(bar.isOnTop == (page.minY == layout.page.minY))
                    if !bar.isOnTop { #expect(bar.frame.maxY == page.minY && bar.frame.width == page.width) }
                    #expect(bars.allSatisfy { $0.key == id || !$0.value.frame.intersects(bar.frame) })
                }
            }
        }
    }

    @Test func `every bar shows the site, and its parts stay apart`() {
        for layout in all {
            for bar in layout.paneBars.values {
                #expect(bar.address.width >= 76, "\(bar.address.width) in a window \(layout.window.width) wide")
                #expect(bar.grip.minX >= 0 && bar.grip.maxX <= (bar.buttons.isEmpty ? bar.address : bar.navigation).minX)
                #expect(bar.navigation.maxX <= bar.address.minX && bar.address.maxX <= bar.frame.width)
                if !bar.buttons.isEmpty { #expect(bar.address.minX - bar.navigation.maxX == 8, "right after the buttons") }
                if bar.hasMenu || bar.hasClose { #expect(bar.address.maxX <= bar.end.minX) }
            }
        }
    }

    @Test func `a narrow bar loses forward and reload first, then Fold, back, the cross, and the menu last`() {
        func bar(_ width: CGFloat) -> PaneBar {
            PaneBar(frame: CGRect(x: 0, y: 0, width: width, height: 38), isOnTop: false, buttons: PaneBar.ofPage)
        }
        var seen: [String] = []
        for width in stride(from: CGFloat(600), through: 80, by: -1) {
            let bar = bar(width)
            #expect(bar.grip.width > 0 && bar.grip.maxX <= bar.address.minX, "the dots stay")
            let now = "\(bar.buttons.count)\(bar.hasFold ? "f" : "")\(bar.hasClose ? "x" : "")\(bar.hasMenu ? "m" : "")"
            if seen.last != now { seen.append(now) }
        }
        #expect(seen == ["3fxm", "1fxm", "1xm", "0xm", "0m", "0"])
        #expect(bar(240).buttons == [.back], "as narrow as a page can be")
    }

    @Test func `the only page that is open cannot be folded, so its bar has no button for it`() throws {
        var layout = layout(2)
        #expect(layout.paneBars.values.allSatisfy { $0.hasFold })
        layout.split!.fold(ids[0])
        let last = try #require(layout.paneBars[ids[1]])
        #expect(!last.hasFold)
    }

    @Test func `the address that opens is the one of the active page`() throws {
        var layout = layout(4)
        for id in ids {
            layout.activePane = id
            let bar = try #require(layout.paneBars[id])
            #expect(layout.addressBar == bar.addressInWindow)
            let open = layout.openAddressBar(height: 30)
            #expect(open.minY == bar.addressInWindow.minY && open.width >= bar.addressInWindow.width)
            if bar.addressInWindow.width >= 360 { #expect(open == bar.addressInWindow) }
            #expect(layout.addressPanel(height: 2000).maxY <= layout.window.height)
            let panel = layout.sitePanel(size: CGSize(width: 340, height: 420))
            #expect(panel.height == 420 && !panel.intersects(layout.addressBar), "above it where there is no room below")
        }
    }
}
