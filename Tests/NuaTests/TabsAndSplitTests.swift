import AppKit
import NuaCore
import NuaEngine
import Testing

@testable import Nua

/// Tabs, groups, split view and the sidebar in the real window, with pages that show nothing.
extension AppTests {
    @Suite struct TabsAndSplitTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let menu: MainMenu
        private var store: BrowserStore { shell.store }
        private var stage: StageView { window.stage }

        init() {
            (shell, window) = testWindow()
            menu = MainMenu(shell: shell)
        }

        @discardableResult
        private func open(_ count: Int) -> [TabID] {
            (0..<count).map { store.open(URL(string: "https://site\($0).example/")!, from: .keyboard) }
        }

        private func inWindow(_ point: CGPoint) -> CGPoint { stage.convert(point, to: nil) }

        private func key(_ characters: String, _ flags: NSEvent.ModifierFlags = []) {
            stage.tabs.keyDown(with: AIOffTests.press(characters, flags))
        }

        // MARK: Split view

        @Test func `a tab held at the side of a page opens there, and Escape leaves everything as it was`() {
            let ids = open(3)
            let area = stage.layout.page
            let edge = inWindow(CGPoint(x: area.maxX - 30, y: area.midY))
            #expect(stage.hold(.tabs([ids[2]]), at: edge))
            #expect(store.tabs.activeID == ids[1], "below it is the page the person came from")
            shell.cancelHold?()
            #expect(store.tabs.activeID == ids[2] && !shell.isInSplit)
            #expect(!stage.hold(.tabs([ids[2]]), at: edge), "the hand has to let go first")
            stage.letGo(drops: true)
            #expect(!shell.isInSplit)

            stage.hold(.tabs([ids[2]]), at: edge)
            #expect(stage.letGo(drops: true))
            #expect(store.tabs.split(of: ids[1])?.panes == [ids[1], ids[2]])
            #expect(store.tabs.activeID == ids[2] && stage.pages.split?.panes.count == 2)
        }

        /// Also in the pages beside the active one, several at once, and when the theme changes meanwhile.
        @Test func `a page that could not load lies on its own background, and comes back when it loads`() async throws {
            let ids = open(3)
            shell.openSideBySide(ids, from: .keyboard)
            let area = stage.layout.page
            let frames = try #require(stage.pages.split?.frames(in: area))
            let pages = try ids.map { try #require(store.models[$0]?.page?.engine as? BlankPage) }
            // As a web page that has drawn nothing yet: white in every theme.
            for page in pages {
                page.view.wantsLayer = true
                page.view.layer?.backgroundColor = .white
            }
            for page in pages { page.fail(.couldNotLoad(page.state.url, reason: "No connection.")) }
            try await until("all pages to say so") { ids.allSatisfy { store.models[$0]?.page?.failure != nil } }
            for look in [Appearance.dark, .light, .dark] {
                window.appearance = NSAppearance(named: look == .dark ? .darkAqua : .aqua)
                await window.rest()
                let picture = try #require(stage.bitmapImageRepForCachingDisplay(in: stage.bounds))
                stage.cacheDisplay(in: stage.bounds, to: picture)
                let scale = CGFloat(picture.pixelsWide) / stage.bounds.width
                for (id, page) in zip(ids, pages) {
                    let frame = try #require(frames[id])
                    let color = try #require(
                        picture.colorAt(x: Int((frame.minX + 20) * scale), y: Int((frame.maxY - 30) * scale))?.usingColorSpace(
                            .sRGB))
                    #expect(look == .dark ? color.brightnessComponent < 0.3 : color.brightnessComponent > 0.8, "\(look) \(color)")
                    #expect(page.view.isHiddenOrHasHiddenAncestor, "nothing below it can be clicked or read")
                }
            }
            for page in pages { page.fail(nil) }
            try await until("the pages") { pages.allSatisfy { !$0.view.isHiddenOrHasHiddenAncestor } }
        }

        @Test func `its words stay while it is tried again, until there is a page or another answer`() async throws {
            let ids = open(1), id = ids[0]
            await window.rest()
            let model = try #require(store.models[id]?.page), page = try #require(model.engine as? BlankPage)
            let failure = PageState.Failure.couldNotLoad(page.state.url, reason: "ERR_TIMED_OUT")
            page.fail(failure)
            try await until("the words") { model.trouble == failure }

            store.tryAgain(id)
            page.begin()
            try await until("it to try") { model.failure == nil && model.isLoading }
            #expect(model.trouble == failure && page.view.isHiddenOrHasHiddenAncestor, "nothing flashes in between")
            page.fail(failure)
            try await until("the same answer") { model.failure == failure }
            #expect(model.retried == nil)

            store.tryAgain(id)
            page.begin()
            try await until("it to try once more") { model.failure == nil && model.isLoading }
            page.finish()
            try await until("the page") { model.trouble == nil && !page.view.isHiddenOrHasHiddenAncestor }
        }

        @Test func `a warning is passed by the person alone, and only where the engine lets them`() async throws {
            let ids = open(1), id = ids[0]
            let model = try #require(store.models[id]?.page), page = try #require(model.engine as? BlankPage)
            store.openAnyway(id)
            #expect(page.openedAnyway == 0, "there is no warning")
            /// The one before is still there for a moment.
            func warned(_ kind: PageWarning.Kind, canOpen: Bool) async throws {
                try await until("\(kind)") {
                    if case .stopped(_, let warning)? = model.failure {
                        warning.kind == kind && warning.canOpen == canOpen
                    } else {
                        false
                    }
                }
            }
            for kind in PageWarning.Kind.allCases {
                let count = page.openedAnyway
                page.fail(.stopped(page.state.url, PageWarning(kind, canOpen: false)))
                try await warned(kind, canOpen: false)
                store.openAnyway(id)
                #expect(page.openedAnyway == count, "\(kind)")
                page.fail(.stopped(page.state.url, PageWarning(kind, canOpen: true)))
                try await warned(kind, canOpen: true)
                store.openAnyway(id)
                #expect(page.openedAnyway == count + 1, "\(kind)")
                page.fail(nil)
            }
        }

        /// Straight to what is below the first press: a window that is not in front keeps the first click for itself.
        private func drag(from start: CGPoint, through points: [CGPoint], meanwhile check: () -> Void = {}) throws {
            let press = event(.leftMouseDown, start)
            _ = window.handleClick(press)
            let view = try #require(hit(start))
            view.mouseDown(with: press)
            for point in points {
                view.mouseDragged(with: event(.leftMouseDragged, point))
                #expect(!view.isHiddenOrHasHiddenAncestor, "AppKit takes the mouse from a hidden view")
            }
            check()
            view.mouseUp(with: event(.leftMouseUp, points.last!))
        }

        private func hit(_ point: CGPoint) -> NSView? { stage.hitTest(stage.superview!.convert(inWindow(point), from: nil)) }
        private func bar(_ id: TabID) throws -> PaneBarView { try #require(stage.pages.host(of: id)).bar }
        private func address(_ id: TabID) throws -> CGRect { try #require(stage.layout.paneBars[id]).addressInWindow }

        private func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(
                with: type, location: inWindow(point), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }

        @Test func `a page moves by its address at once, and the hand keeps it until it lets go`() throws {
            let ids = open(2)
            shell.openSideBySide(ids, from: .pointer)
            let frames = try #require(stage.pages.split?.frames(in: stage.layout.page))
            let first = try #require(frames[ids[0]]), second = try #require(frames[ids[1]])

            // To the middle of the other page: they change places. Nothing had to appear before the press.
            try drag(from: try address(ids[0]).center, through: [first.center, second.center, second.center]) {
                #expect(stage.pages.split?.panes == [ids[1], ids[0]], "shown while it is held")
                #expect(stage.layout.paneBars[ids[1]]?.frame.minX ?? .infinity < second.minX, "and the bars with them")
                #expect(store.tabs.split(of: ids[0])?.panes == ids, "not real yet")
            }
            #expect(store.tabs.split(of: ids[0])?.panes == [ids[1], ids[0]] && !shell.bar.isOpen)

            // Over the tab list: it leaves the split view.
            try drag(from: try address(ids[0]).center, through: [second.center, CGPoint(x: 100, y: 300)])
            #expect(!shell.isInSplit && ids.allSatisfy { store.tabs[$0] != nil })
        }

        @Test func `a press that stays where it is opens the address, and a page is not taken out in the row it is in`() throws {
            shell.look.set(TabLayout.horizontal)
            let ids = open(2)
            shell.openSideBySide(ids, from: .pointer)
            let place = try address(ids[1]).center
            try drag(from: place, through: [CGPoint(x: place.x + 3, y: place.y + 2)])
            #expect(shell.bar.isOpen && store.activeID == ids[1], "a hand is never quite still")
            shell.closeBar(from: .pointer)

            // At once, while the bar is still on its way back.
            try drag(from: place, through: [CGPoint(x: place.x - 60, y: place.y)])
            #expect(shell.isInSplit && !shell.bar.isOpen, "it is still held over its own row")
            try drag(from: place, through: [CGPoint(x: place.x, y: stage.layout.tabBar.midY)])
            #expect(!shell.isInSplit)
        }

        @Test func `every page has its own address and buttons, also in the lower row and while they change places`() throws {
            let ids = open(4)
            shell.openSideBySide(ids, from: .keyboard)
            func check(_ what: String) throws {
                for (index, id) in ids.enumerated() {
                    let bar = try bar(id), shown = try #require(bar.bar)
                    #expect(!bar.isHidden && bar.accessibilityLabel() == "site\(index).example", "\(what)")
                    #expect((bar.address.accessibilityValue() as? String)?.hasPrefix("site\(index).example") == true, "\(what)")
                    #expect(bar.frame == shown.frame && shown.frame == stage.layout.paneBars[id]?.frame, "\(what)")
                    #expect(shown.buttons == PaneBar.ofPage && !bar.navigation.isHidden && !bar.end.isHidden, "\(what)")
                }
            }
            try check("at rest")
            stage.hold(.pane(ids[0]), at: inWindow(try #require(stage.pages.host(of: ids[3])).frame.center))
            #expect(stage.pages.split?.panes == [ids[3], ids[1], ids[2], ids[0]])
            for id in ids[1...] {
                let said = try bar(id).address.accessibilityValue() as? String
                #expect(said?.hasPrefix(store.models[id]?.page?.url?.host() ?? "none") == true)
            }
            stage.letGo(drops: true)
            try check("after they changed places")
        }

        @Test func `six dots at the start of a bar move its page, and Fold makes a strip of it`() async throws {
            let ids = open(2)
            shell.openSideBySide(ids, from: .keyboard)
            await window.rest()
            let bar = try bar(ids[0]), grip = bar.grip
            #expect(grip.frame.minX <= bar.address.frame.minX && !grip.isHidden && bar.bar?.hasFold == true)
            #expect(grip.accessibilityLabel()?.isEmpty == false && grip.accessibilityRole() == .menuButton)
            let start = stage.convert(grip.bounds.center, from: grip), other = try #require(stage.pages.host(of: ids[1]))
            #expect(hit(start) === grip)
            try drag(from: start, through: [CGPoint(x: start.x + 40, y: start.y), other.frame.center])
            #expect(stage.pages.split?.panes == [ids[1], ids[0]])
            shell.foldPage(ids[0], from: .keyboard)
            let last = try self.bar(ids[1]).bar
            #expect(last?.hasFold == false, "the last open page stays open")
        }

        @Test func `another active page changes only the ink of the bars, and with more contrast a line stands below its bar`()
            async throws
        {
            let ids = open(3)
            shell.openSideBySide(ids, from: .keyboard)
            store.select(ids[0], from: .keyboard)
            await window.rest()
            let bars = try ids.map(bar), frames = bars.map(\.frame), addresses = bars.map(\.address.frame)
            func fields() -> [Bool] { bars.map { $0.address.border != nil } }
            #expect(fields() == [true, false, false])
            store.select(ids[1], from: .keyboard)
            #expect(fields() == [false, true, false] && bars.map(\.frame) == frames && bars.map(\.address.frame) == addresses)
            let isInPlace = stage.layout.addressBar == (try address(ids[1]))
            #expect(bars.allSatisfy(\.line.isHidden) && isInPlace)

            defer { DisplayNeeds.shared.ask(for: []) }
            DisplayNeeds.shared.ask(for: [.contrast])
            try await until("the line") { bars.map(\.line.isHidden) == [true, false, true] }
        }

        @Test func `the address opens where the active page has it, also low in the window`() throws {
            let ids = open(4)
            shell.openSideBySide(ids, from: .keyboard)
            for id in ids {
                store.select(id, from: .keyboard)
                shell.openBar(.address, from: .keyboard)
                #expect(CommandBarView.inputFrame(in: stage.layout, shell: shell).contains(try address(id)))
                #expect(shell.bar.text.contains("site"), "its own address")
                #expect(try ids.map { try bar($0).address.isHidden } == ids.map { $0 == id }, "the open one stands in its place")
                #expect(!stage.addressHead.isHidden)
                shell.closeBar(from: .keyboard)
            }
        }

        @Test func `one page alone has the whole toolbar again`() async throws {
            let ids = open(2)
            let alone = stage.layout
            shell.openSideBySide(ids, from: .keyboard)
            #expect(shell.isDivided && stage.addressHead.isHidden && stage.layout.toolbarButtons == 0)
            shell.takeOut(ids[1], from: .keyboard)
            await window.rest()
            #expect(!shell.isDivided && !stage.addressHead.isHidden && stage.layout == alone)
            #expect(ids.allSatisfy { stage.pages.host(of: $0)?.bar.isHidden != false })
        }

        /// The bar was a field of its own once, with a gap and round corners between it and its page.
        @Test(arguments: TabLayout.allCases) func `a bar and its page are one piece, in the color of the page`(
            _ layout: TabLayout
        ) async throws {
            shell.look.set(layout)
            let ids = open(2)
            shell.openSideBySide(ids, from: .keyboard)
            await window.rest()
            let hosts = try ids.map { try #require(stage.pages.host(of: $0)) }
            for (host, hex) in zip(hosts, [0x0B7A75, 0xF6EEDD] as [UInt32]) { host.pane.tint = Shade(hex) }
            hosts.forEach { $0.bar.showTint() }
            stage.showTint()
            for host in hosts {
                #expect(host.bar.head.color == host.pane.tint && host.bar.head.frame.maxY == host.frame.minY)
                #expect(host.bar.head.frame.width == host.frame.width)
                #expect(host.corners == .lower && host.bar.head.corners == .upper && host.border == nil)
            }
            #expect(shell.toolbarEndTints == .init(start: Shade(0x0B7A75), end: Shade(0xF6EEDD)))
            #expect(shell.toolbarTint == nil, "the tab has the color of the ground they lie on")
            shell.takeOut(ids[1], from: .keyboard)
            await window.rest()
            #expect(hosts.allSatisfy { $0.bar.head.isHidden })
        }

        @Test func `the space beside an address moves the window above, and the page in the lower row`() throws {
            let ids = open(4)
            shell.openSideBySide(ids, from: .keyboard)
            let top = try #require(stage.layout.paneBars[ids[0]]), low = try #require(stage.layout.paneBars[ids[2]])
            #expect(hit(CGPoint(x: top.frame.minX + top.address.minX - 3, y: 26))?.isDescendant(of: stage.pages) != true)
            let beside = CGPoint(x: low.frame.minX + low.address.minX - 3, y: low.frame.midY)
            let bar = try bar(ids[2])
            #expect(hit(beside) === bar && stage.pages.tab(at: beside) == ids[2])
        }

        @Test func `what has no room in a narrow bar is in its menu, for that page`() throws {
            let ids = open(3)
            shell.openSideBySide(ids, from: .keyboard)
            func titles(_ id: TabID) throws -> [String] { try bar(id).makeMenu().items.map(\.title) }
            window.setContentSize(CGSize(width: 1600, height: 800))
            #expect(try !titles(ids[0]).contains("Reload Page"))
            for title in ["Take Out of Split View", "Close Page"] { #expect(try titles(ids[0]).contains(title)) }
            window.setContentSize(CGSize(width: 760, height: 600))
            shell.takeOut(ids[2], from: .keyboard)
            let shown = try #require(try bar(ids[1]).bar)
            #expect(!shown.buttons.contains(.reload) && shown.hasMenu)
            #expect(try titles(ids[1]).contains("Reload Page") && store.activeID == ids[1], "its commands are about this page")
        }

        @Test func `a question stands below the icon of the page that asks, and the active one is asked first`() async throws {
            let ids = open(2)
            shell.openSideBySide(ids, from: .keyboard)
            store.select(ids[0], from: .keyboard)
            Task { await shell.ask(ids[1], [.location], "https://site1.example") }
            try await until("the question") { shell.question?.tab == ids[1] }
            func isBelowIcon(_ id: TabID) throws -> Bool {
                let places = PageTools.frames(in: stage.layout, shell: shell).filter { $0.width > 0 }
                let card = try #require(places.first), page = try #require(stage.pages.host(of: id)).frame
                let bar = try #require(stage.layout.paneBars[id]).addressInWindow
                return places.count == 1 && card.minX >= page.minX && card.maxX <= page.maxX && card.minX <= bar.minX
                    && card.minY == bar.maxY + 6
            }
            #expect(try isBelowIcon(ids[1]))
            Task { await shell.ask(ids[0], [.location], "https://site0.example") }
            try await until("the other question") { shell.question?.tab == ids[0] }
            #expect(try isBelowIcon(ids[0]))
        }

        @Test func `a link held at the side of a page opens beside it, and in the middle it is left to the page`() {
            let ids = open(1)
            let page = store.activePage!.engine
            let area = stage.layout.page
            let url = URL(string: "https://link.example/")!
            #expect(page.linkCatcher?.holdLink(url, over: page, at: inWindow(area.center)) == false)
            #expect(page.linkCatcher?.dropLink() == false)
            #expect(page.linkCatcher?.holdLink(url, over: page, at: inWindow(CGPoint(x: area.minX + 20, y: area.midY))) == true)
            #expect(page.linkCatcher?.dropLink() == true)
            let split = store.tabs.split(of: ids[0])
            #expect(split?.panes.count == 2 && split?.panes.last == ids[0])
            #expect(store.activePage?.engine.state.url == url)
        }

        @Test func `pages side by side share the side panel, and Back stays inside the page`() {
            shell.ai.set(.all)
            let ids = open(2)
            shell.openSideBySide(ids, from: .keyboard)
            #expect(store.tabs.activeID == ids[1])
            shell.toggleAssistant(from: .keyboard)
            shell.activate(ids[0])
            #expect(shell.isAssistantOpen)
            #expect(!shell.canGoBack && !shell.isAvailable(.toggleFullChat))
            shell.perform(.separatePages, from: .keyboard)
            #expect(!shell.isInSplit && stage.pages.split == nil)
        }

        @Test func `the keyboard moves and resizes pages, and closing one leaves the rest`() throws {
            let ids = open(3)
            shell.openSideBySide(ids, from: .keyboard)
            #expect(stage.pages.split?.panes == ids)
            shell.perform(.movePageLeft, from: .keyboard)
            #expect(shell.split?.panes == [ids[0], ids[2], ids[1]])
            func width() throws -> CGFloat {
                try #require(stage.pages.split?.frames(in: stage.layout.page)[ids[2]]).width
            }
            let before = try width()
            shell.perform(.widenPage, from: .keyboard)
            #expect(try width() > before)
            shell.closeTabs([ids[1]], from: .pointer)
            #expect(stage.pages.split?.panes == [ids[0], ids[2]])
            shell.perform(.closeTab, from: .keyboard)
            #expect(stage.pages.split == nil && store.tabs.activeID == ids[0])
        }

        @Test func `a folded page is a strip, keeps its page and its size, and comes back by a click`() async throws {
            let ids = open(3)
            shell.openSideBySide(ids, from: .keyboard)
            await window.rest()
            let page = try #require(store.models[ids[0]]?.page?.engine), size = page.view.frame.size
            shell.activate(ids[0])
            shell.perform(.foldPage, from: .keyboard)
            await window.rest()
            #expect(store.tabs.activeID == ids[1], "its neighbour is the active one")
            #expect(stage.pages.host(of: ids[0]) == nil && !store.isInView(ids[0]))
            let strip = try #require(stage.pages.strips.first { !$0.isHidden })
            #expect(strip.tab == ids[0] && strip.frame.width == SplitLayout.strip)
            #expect(store.models[ids[0]]?.page?.engine === page && page.view.frame.size == size, "it is not laid out again")
            #expect(strip.accessibilityPerformPress())
            await window.rest()
            #expect(store.tabs.activeID == ids[0] && strip.isHidden)
            #expect(stage.pages.host(of: ids[0])?.frame.size == size && page.view.frame.size == size)
        }

        @Test func `the pages of a split are never all folded, and one command opens them again`() async throws {
            let ids = open(2)
            shell.openSideBySide(ids, from: .keyboard)
            await window.rest()
            shell.foldPage(ids[1], from: .pointer)
            #expect(!shell.isAvailable(.foldPage) && shell.isAvailable(.unfoldPages))
            shell.foldPage(ids[0], from: .pointer)
            #expect(shell.split?.open == [ids[0]])
            shell.perform(.unfoldPages, from: .keyboard)
            #expect(shell.split?.folded.isEmpty == true)
        }

        @Test func `where the pages do not fit, only the active one shows and nothing is lost`() throws {
            let ids = open(4)
            shell.openSideBySide(ids, from: .keyboard)
            #expect(stage.pages.split?.panes.count == 4)
            window.setContentSize(CGSize(width: 760, height: 480))
            stage.frame = window.contentView!.bounds
            let fits = try #require(store.tabs.split(of: ids[0])).fits(in: stage.layout.page.size)
            #expect((stage.pages.split != nil) == fits)
            #expect(store.tabs.split(of: ids[0])?.panes.count == 4)
        }

        // MARK: Several tabs

        @Test func `closing several tabs can be undone at once`() {
            let ids = open(4)
            store.arrange { $0.group([ids[1], ids[2]], name: "Work") }
            shell.closeTabs([ids[1], ids[2], ids[3]], from: .pointer)
            #expect(shell.notice?.action?.title == "Undo")
            shell.notice?.action?.run()
            #expect(ids.allSatisfy { store.tabs[$0] != nil } && store.tabs.groups.first?.name == "Work")
        }

        @Test(arguments: [2, 3, 4]) func `the handle between pages is in the middle of the gap`(count: Int) async throws {
            let ids = open(count)
            window.setContentSize(CGSize(width: 1500, height: 900))
            shell.openSideBySide(ids, from: .keyboard)
            await window.rest()
            let split = try #require(stage.pages.split), frames = Array(split.places(in: stage.layout.page).values)
            let shown = stage.pages.dividers.filter { !$0.isHidden }
            #expect(shown.count == (count == 4 ? 3 : count - 1))
            for divider in shown {
                let handle = divider.line.convert(divider.line.bounds, to: stage.pages)
                // From the handle to the nearest page on both sides.
                func gaps(_ low: (CGRect) -> CGFloat, _ high: (CGRect) -> CGFloat) -> (CGFloat, CGFloat) {
                    (
                        low(handle) - (frames.map(high).filter { $0 <= low(handle) }.max() ?? 0),
                        (frames.map(low).filter { $0 >= high(handle) }.min() ?? 0) - high(handle)
                    )
                }
                let space = divider.divider.isVertical ? gaps(\.minX, \.maxX) : gaps(\.minY, \.maxY)
                #expect(space.0 == space.1 && space.0 > 0, "\(space)")
                let along = divider.divider.isVertical ? handle.midY - divider.frame.midY : handle.midX - divider.frame.midX
                #expect(abs(along) <= 0.5)
            }
        }

        @Test(arguments: SidebarSide.allCases) func `the handles of the sidebar and the panel are in the middle`(
            side: SidebarSide
        )
            async throws
        {
            shell.ai.set(.all)
            _ = open(1)
            shell.look.set(side)
            defer { shell.look.set(.left) }
            shell.toggleAssistant(from: .keyboard)
            await window.rest()
            let layout = stage.layout
            for (edge, gap) in [(stage.sidebarEdge, layout.sidebarGap), (try #require(stage.panelEdge), layout.panelGap)] {
                let handle = edge.line.convert(edge.line.bounds, to: stage)
                // The toolbar belongs to the sheet of the page.
                #expect(handle.midX == gap.midX && abs(handle.midY - layout.sheet.midY) <= 0.5)
            }
        }

        @Test func `the ring shows only for who moves in the list with the keyboard`() async {
            let ids = open(3)
            #expect(!store.showsCursor)
            // As a new window does it.
            window.makeFirstResponder(stage.tabs)
            #expect(!store.showsCursor)
            key("\u{F700}")
            #expect(store.showsCursor)
            window.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
            #expect(!store.showsCursor, "not in a window behind")
            window.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
            #expect(store.showsCursor)
            key("\u{1B}")
            #expect(!store.showsCursor)
            store.select(ids[0], from: .pointer)
            #expect(!store.showsCursor)
            shell.perform(.focusTabs, from: .keyboard)
            #expect(store.showsCursor)
        }

        @Test func `the tab list works with the keyboard alone`() {
            let ids = open(4)
            shell.perform(.focusTabs, from: .keyboard)
            #expect(window.firstResponder === stage.tabs && store.selection.cursor == .unit(ids[3]))
            key("\u{F700}", .shift)
            key("\u{F700}", .shift)
            #expect(store.selection.ids == [ids[1], ids[2], ids[3]])
            #expect(store.tabs.activeID == ids[3], "the page in view stays")
            shell.perform(.groupTabs, from: .keyboard)
            #expect(store.tabs.groups.count == 1 && store.renamedGroup != nil)
            shell.finishRenaming("Reef")
            #expect(store.tabs.groups.first?.name == "Reef")

            shell.perform(.focusTabs, from: .keyboard)
            key("\u{F700}")
            key("\r")
            #expect(store.tabs.activeID == ids[2])
            shell.perform(.focusTabs, from: .keyboard)
            key("\u{7F}")
            #expect(store.tabs[ids[2]] == nil && window.firstResponder === stage.tabs)
            key("\u{1B}")
            #expect(window.firstResponder !== stage.tabs && store.selection.cursor == nil)
        }

        @Test func `a long list follows the tab in view, and another row size does not move it`() async throws {
            let ids = open(60)
            func settle() async { await window.rest() }
            func find(in view: NSView) -> NSScrollView? {
                view as? NSScrollView ?? view.subviews.lazy.compactMap { find(in: $0) }.first
            }
            await settle()
            let scroll = try #require(find(in: stage.tabs))
            /// The middle of the row on screen, from the top of the list.
            func place(of id: TabID) -> CGFloat? {
                let frame = TabArea.arrangement(for: shell).frames(store.outline).tabs[id]
                return frame.map { $0.midY + shell.list.slide - scroll.contentView.bounds.minY }
            }
            try await until("the last tab, opened below") { scroll.contentView.bounds.minY > 0 }
            await settle()
            let height = scroll.contentView.bounds.height
            store.select(ids[0], from: .keyboard)
            await settle()
            #expect(try (0...height).contains(#require(place(of: ids[0]))))
            store.select(ids[40], from: .keyboard)
            await settle()
            #expect(try (0...height).contains(#require(place(of: ids[40]))))
            store.select(ids[0], from: .keyboard)
            shell.stage?.focusTabs()
            for _ in 0..<45 { stage.tabs.keyDown(with: AIOffTests.press("\u{F701}", [])) }
            await settle()
            #expect(try (0...height).contains(#require(place(of: ids[45]))), "the arrow keys")
            store.select(ids[40], from: .keyboard)
            await settle()
            let before = try #require(place(of: ids[40]))
            for size in [TabSize.compact, .comfortable] {
                shell.look.set(size)
                await settle()
                #expect(abs(try #require(place(of: ids[40])) - before) < 1.5, "\(size)")
            }
            // At rest it is scrolled, not shifted.
            try await until("the end of the shift") { shell.list.slide == 0 && shell.list.room == 0 }
            await settle()
            #expect(abs(try #require(place(of: ids[40])) - before) < 1.5)
        }

        @Test func `closing a pinned tab closes only its page, and a click opens its address again`() async throws {
            let ids = open(3), home = try #require(store.tabs[ids[0]]?.url), count = store.tabs.tabs.count
            store.setPinned(true, [ids[0]], from: .keyboard)
            store.select(ids[1], from: .keyboard)
            store.select(ids[0], from: .keyboard)
            let away = try #require(URL(string: "https://away.example/article"))
            store.load(away, in: ids[0])
            try await until("the other address") { store.tabs[ids[0]]?.url == away }
            shell.perform(.closeTab, from: .keyboard)
            #expect(store.tabs[ids[0]]?.isClosed == true && store.models[ids[0]]?.page == nil)
            #expect(store.activeID == ids[1] && store.tabs.tabs.count == count, "the tab used last comes, and no new one")
            shell.closeTabs([ids[0]], from: .keyboard)
            #expect(store.tabs[ids[0]]?.isPinned == true, "closing it again removes nothing")
            store.select(ids[0], from: .keyboard)
            #expect(store.activePage?.engine.state.url == home, "it loads its own address again")
        }

        @Test func `with only closed pinned tabs left there is one new tab, however often it is closed`() async throws {
            let ids = open(2)
            store.setPinned(true, ids, from: .keyboard)
            for tab in store.tabs.tabs where !ids.contains(tab.id) { store.close(tab.id, from: .keyboard) }
            shell.perform(.closeTab, from: .keyboard)
            shell.perform(.closeTab, from: .keyboard)
            let new = try #require(store.activeID)
            #expect(!ids.contains(new) && store.tabs.pinned.map(\.id) == ids)
            for _ in 0..<3 { shell.perform(.closeTab, from: .keyboard) }
            #expect(store.activeID == new && store.tabs.tabs.count == 3)
        }

        @Test func `a pinned tab is removed only on purpose, and Undo brings it back`() async throws {
            let ids = open(3)
            store.setPinned(true, [ids[0], ids[1]], from: .keyboard)
            store.close(ids[0], from: .keyboard)
            shell.removePins([ids[0]], from: .keyboard)
            #expect(store.tabs[ids[0]] == nil && store.models[ids[0]] == nil)
            let undo = try #require(shell.notice?.action)
            undo.run()
            #expect(store.tabs.pinned.map(\.id) == [ids[0], ids[1]] && store.tabs[ids[0]]?.isClosed == true)
            #expect(store.activeID == ids[2])
            store.setPinned(false, [ids[0]], from: .keyboard)
            #expect(store.tabs[ids[0]] == nil, "a closed one has nothing to show in the list")
            store.setPinned(false, [ids[1]], from: .keyboard)
            #expect(store.tabs[ids[1]]?.isPinned == false, "one with a page goes there")
        }

        @Test func `a pinned tab goes back to its address, or takes the page it shows`() async throws {
            let id = open(1)[0], home = try #require(store.tabs[id]?.url)
            store.setPinned(true, [id], from: .keyboard)
            #expect(!shell.isAvailable(.backToPin) && !shell.isAvailable(.pinThisPage))
            let away = try #require(URL(string: "https://away.example/article"))
            store.load(away, in: id)
            try await until("the other address") { shell.isAvailable(.backToPin) }
            shell.perform(.backToPin, from: .keyboard)
            try await until("its own address") { store.tabs[id]?.url == home }
            store.load(away, in: id)
            try await until("the other address again") { shell.isAvailable(.pinThisPage) }
            shell.perform(.pinThisPage, from: .keyboard)
            #expect(store.tabs[id]?.home == away && !shell.isAvailable(.pinThisPage))
            shell.notice?.action?.run()
            #expect(store.tabs[id]?.home == home)
        }

        @Test func `unused tabs go to Earlier, but not one that plays sound`() async {
            let ids = open(3)
            (store.models[ids[0]]?.page?.engine as? BlankPage)?.activityNow.isPlayingMedia = true
            await store.sweep(hours: 72, now: .now.addingTimeInterval(4 * 86_400))
            #expect(store.tabs[ids[0]]?.isEarlier == false && store.tabs[ids[1]]?.isEarlier == true)
            #expect(store.tabs[ids[2]]?.isEarlier == false, "the one in view stays")
        }

        // MARK: Sidebar

        @Test func `a hidden sidebar slides out over the page and nothing makes room`() async throws {
            open(1)
            shell.perform(.toggleSidebar, from: .keyboard)
            #expect(!shell.isSidebarOpen && LookSettings().hidesSidebar)
            let page = stage.layout.page
            stage.pointer(at: CGPoint(x: 1, y: 300))
            try await until("the sidebar") { shell.isPeeking && !stage.sidebar.isHidden }
            #expect(stage.layout.page == page)
            stage.pointer(at: page.center)
            try await until("it to go away") { !shell.isPeeking && stage.sidebar.isHidden }
            shell.perform(.switchSidebarSide, from: .keyboard)
            shell.perform(.toggleSidebar, from: .keyboard)
            #expect(stage.layout.sidebar.minX > stage.layout.page.maxX)
        }

        // MARK: Commands

        @Test func `new keys work at once and the old ones do nothing`() {
            open(1)
            shell.look.changeShortcuts { $0.set(Shortcut("k"), for: .newTab) }
            let count = store.tabs.tabs.count
            #expect(!menu.handleShortcut(AIOffTests.press("t", .command)))
            #expect(menu.handleShortcut(AIOffTests.press("k", .command)))
            #expect(store.tabs.tabs.count == count + 1)
        }

        /// Many keyboards have a key for it, without Shift, and so has the number pad.
        @Test func `the plus key zooms in, unless the person gave it to something else`() {
            open(1)
            #expect(menu.handleShortcut(AIOffTests.press("+", .command)) && store.activePage?.engine.zoom == 1.1)
            shell.look.changeShortcuts { $0.set(Shortcut("+"), for: .newTab) }
            let count = store.tabs.tabs.count
            #expect(menu.handleShortcut(AIOffTests.press("+", .command)) && store.tabs.tabs.count == count + 1)
        }

        @Test func `every command runs in every place without trouble`() {
            for prepare in [
                {}, { _ = open(3) }, { shell.openSideBySide(Array(store.tabs.tabs.suffix(2).map(\.id)), from: .keyboard) },
            ] {
                prepare()
                for command in BrowserCommand.allCases where ![.setup, .settings, .closeTab, .closeOtherTabs].contains(command) {
                    shell.perform(command, from: .keyboard)
                    shell.finishRenaming(nil)
                    shell.closeBar(from: .keyboard)
                }
            }
            #expect(!store.tabs.tabs.isEmpty && store.active != nil)
        }
    }
}
