import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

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
            for kind in PageWarning.Kind.allCases {
                let count = page.openedAnyway
                page.fail(.stopped(page.state.url, PageWarning(kind, canOpen: false)))
                try await until("\(kind)") { model.trouble != nil }
                store.openAnyway(id)
                #expect(page.openedAnyway == count, "\(kind)")
                page.fail(.stopped(page.state.url, PageWarning(kind, canOpen: true)))
                store.openAnyway(id)
                #expect(page.openedAnyway == count + 1, "\(kind)")
                page.fail(nil)
            }
        }

        /// Straight to the handle below the first press: a window that is not in front keeps the first click for itself.
        private func drag(from start: CGPoint, through points: [CGPoint], meanwhile check: () -> Void = {}) async throws {
            let host = try #require(stage.pages.tab(at: start).flatMap { stage.pages.host(of: $0) })
            func handle() -> PaneHandle? { stage.hitTest(stage.superview!.convert(inWindow(start), from: nil)) as? PaneHandle }
            host.handle.pretendPointer(isNear: true)
            try await until("the handle") { handle() != nil }
            let view = try #require(handle())
            view.mouseDown(with: event(.leftMouseDown, start))
            for point in points {
                view.mouseDragged(with: event(.leftMouseDragged, point))
                #expect(!view.isHiddenOrHasHiddenAncestor, "AppKit takes the mouse from a hidden view")
            }
            check()
            view.mouseUp(with: event(.leftMouseUp, points.last!))
        }

        private func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(
                with: type, location: inWindow(point), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }

        @Test func `a page moves by its handle, and the hand keeps it until it lets go`() async throws {
            let ids = open(2)
            shell.openSideBySide(ids, from: .pointer)
            let area = stage.layout.page
            let start = try #require(stage.pages.split?.frames(in: area))
            let first = try #require(start[ids[0]]), second = try #require(start[ids[1]])
            let grip = CGPoint(x: first.midX, y: first.minY + 8)

            // To the middle of the other page: they change places.
            try await drag(from: grip, through: [first.center, second.center, second.center]) {
                #expect(stage.pages.split?.panes == [ids[1], ids[0]], "shown while it is held")
                #expect(store.tabs.split(of: ids[0])?.panes == ids, "not real yet")
            }
            #expect(store.tabs.split(of: ids[0])?.panes == [ids[1], ids[0]])

            // Over the tab list: it leaves the split view.
            try await drag(from: CGPoint(x: second.midX, y: second.minY + 8), through: [second.center, CGPoint(x: 100, y: 300)])
            #expect(!shell.isInSplit && ids.allSatisfy { store.tabs[$0] != nil })
        }

        @Test func `at rest only the active page has a mark, and the handle comes with the pointer`() async throws {
            let ids = open(3)
            shell.openSideBySide(ids, from: .keyboard)
            store.select(ids[0], from: .keyboard)
            await window.rest()
            let hosts = try ids.map { try #require(stage.pages.host(of: $0)) }
            let rest = CGRect(origin: CGPoint(x: (hosts[0].frame.width - 28) / 2, y: 0), size: CGSize(width: 28, height: 3))
            #expect(hosts.map(\.shownMark) == [rest, nil, nil])
            for host in hosts {
                let top = stage.convert(CGPoint(x: host.bounds.midX, y: 8), from: host)
                func hit() -> NSView? { stage.hitTest(stage.superview!.convert(inWindow(top), from: nil)) }
                #expect(!(hit() is PaneHandle), "before it shows, a click is for the page")
                host.handle.pretendPointer(isNear: true)
                try await until("the handle") { host.handle.isShown }
                #expect(hit() === host.handle)
                #expect(host.shownMark?.width == PaneMark.grip.width && host.shownMark?.minY == PaneHandle.gripTop)
                host.handle.pretendPointer(isNear: false)
                #expect(host.handle.isShown, "it does not leave at once")
                try await until("the handle to leave") { !host.handle.isShown }
            }
            #expect(hosts.map(\.shownMark) == [rest, nil, nil])
        }

        @Test func `the line runs over the edge once when another page becomes active`() async throws {
            shell.motion.override(.full)
            let ids = open(2)
            shell.openSideBySide(ids, from: .keyboard)
            store.select(ids[0], from: .keyboard)
            await window.rest()
            let hosts = try ids.map { try #require(stage.pages.host(of: $0)) }
            #expect(hosts.map(\.isMarkRunning) == [false, false])
            store.select(ids[1], from: .keyboard)
            #expect(!hosts[0].isMarkRunning && hosts[1].isMarkRunning)
            var widest: CGFloat = 0
            while hosts[1].isMarkRunning {
                let mark = hosts[1].markOnScreen
                widest = max(widest, mark.width)
                #expect(abs(mark.midX - hosts[1].frame.width / 2) < 1, "from the middle to both sides")
                try await Task.sleep(for: .milliseconds(8))
            }
            #expect(widest > hosts[1].frame.width * 0.9)
            await window.rest()
            #expect(!hosts[1].isMarkRunning && hosts[0].shownMark == nil && hosts[1].shownMark?.width == 28)

            shell.motion.override(.reduced)
            store.select(ids[0], from: .keyboard)
            #expect(!hosts[0].isMarkRunning && hosts[0].shownMark?.width == 28)

            defer { DisplayNeeds.shared.ask(for: []) }
            DisplayNeeds.shared.ask(for: [.contrast])
            try await until("the full line") { hosts[0].shownMark?.width == hosts[0].frame.width }
            #expect(hosts[1].shownMark == nil)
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
            let split = try #require(stage.pages.split), frames = Array(split.frames(in: stage.layout.page).values)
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

        @Test func `an App stays when it is closed`() async {
            let ids = open(2)
            shell.toggleApp(ids[0], from: .keyboard)
            shell.closeTabs([ids[0]], from: .keyboard)
            #expect(store.tabs[ids[0]]?.isApp == true && store.models[ids[0]]?.page == nil)
            store.select(ids[0], from: .keyboard)
            #expect(store.activePage?.engine.state.url == store.tabs[ids[0]]?.home, "it loads its own address again")
        }

        @Test func `unused tabs go to Earlier, but not one that plays sound`() async {
            let ids = open(3)
            (store.models[ids[0]]?.page?.engine as? BlankPage)?.activityNow.isPlayingMedia = true
            await store.sweep(days: 3, now: .now.addingTimeInterval(4 * 86_400))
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
