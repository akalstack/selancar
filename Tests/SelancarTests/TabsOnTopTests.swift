import AppKit
import SelancarCore
import Testing

@testable import Selancar

extension AppTests {
    /// Tabs on top: the first row of the window, and the open one is a part of the sheet below it.
    @Suite struct TabsOnTopTests: MotionRoom {
        let shell: ShellModel
        let window: BrowserWindow
        init() {
            (shell, window) = Self.room()
            shell.look.set(TabLayout.horizontal)
        }

        private var stage: StageView { window.stage }

        /// From the top left of the window.
        private func frame(_ id: TabID) throws -> CGRect {
            try #require(TabArea.arrangement(for: shell).frames(store.outline).tabs[id])
                .offsetBy(dx: stage.tabs.frame.minX, dy: stage.tabs.frame.minY)
        }

        private func mouse(_ type: NSEvent.EventType, _ point: CGPoint) throws {
            let event = try #require(
                NSEvent.mouseEvent(
                    with: type, location: stage.convert(point, to: nil), modifierFlags: [], timestamp: CACurrentMediaTime(),
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            window.sendEvent(event)
        }

        /// The colors of the window as it draws itself, from the top left. That works behind a locked screen too.
        private struct Pixels {
            let bytes: [UInt8], width: Int, height: Int, scale: CGFloat

            @MainActor init(of window: BrowserWindow) throws {
                let view = window.stage
                let drawn = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: drawn)
                let picture = try #require(drawn.cgImage)
                (width, height, scale) = (picture.width, picture.height, CGFloat(picture.width) / view.bounds.width)
                var bytes = [UInt8](repeating: 0, count: width * height * 4)
                let paper = try #require(
                    CGContext(
                        data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                        space: picture.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                paper.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
                self.bytes = bytes
            }

            func at(_ x: CGFloat, _ y: CGFloat) -> [Int] {
                let first = (Int(y * scale) * width + Int(x * scale)) * 4
                return bytes[first..<first + 3].map(Int.init)
            }
            static func far(_ one: [Int], _ other: [Int]) -> Int { zip(one, other).map { abs($0 - $1) }.max() ?? 0 }
        }

        @Test func `the window buttons stand in the middle of the row, and beside the sidebar where they were`() async throws {
            _ = await page("reef")
            func middle() throws -> CGFloat {
                let button = try #require(window.standardWindowButton(.closeButton))
                let place = button.convert(button.bounds, to: nil)
                return window.frame.height - place.midY
            }
            #expect(abs(try middle() - ShellLayout.tabRow / 2) <= 1)
            shell.look.set(TabLayout.vertical)
            await window.rest()
            #expect(abs(try middle() - layout.rowMiddle) <= 1)
            shell.look.set(TabLayout.horizontal)
            await window.rest()
            #expect(abs(try middle() - ShellLayout.tabRow / 2) <= 1)
        }

        @Test func `in full screen the first tab is at the edge, and after it the window buttons are in the middle again`()
            async throws
        {
            let id = await page("reef"), before = try frame(id)
            let note = Notification(name: NSWindow.willEnterFullScreenNotification, object: window)
            window.windowWillEnterFullScreen(note)
            await window.rest()
            let inFull = try frame(id)
            #expect(inFull.minX < before.minX - 40, "\(inFull) \(before) \(layout.tabBar) \(shell.isFullScreen)")
            window.windowWillExitFullScreen(note)
            window.windowDidExitFullScreen(note)
            await window.rest()
            #expect(try frame(id) == before)
            let button = try #require(window.standardWindowButton(.closeButton))
            let middle = window.frame.height - button.convert(button.bounds, to: nil).midY
            #expect(abs(middle - ShellLayout.tabRow / 2) <= 1)
        }

        enum Ground: CaseIterable { case page, theme, coloredTheme }

        @Test(arguments: Ground.allCases, [NSAppearance.Name.aqua, .darkAqua])
        func `there is no line and no other color between the open tab and the toolbar, and its edge can be seen`(
            _ ground: Ground, _ side: NSAppearance.Name
        ) async throws {
            window.appearance = NSAppearance(named: side)
            shell.look.setTakesPageColor(ground == .page)
            if ground == .coloredTheme { shell.space.look.change { $0.colors = .ready(.violet) } }
            defer {
                shell.look.setTakesPageColor(true)
                shell.space.look.change { $0.colors = .ready(.selancar) }
            }
            let ids = [await page("reef"), await page("bay"), await page("dune")]
            var joined = 0
            for id in ids {
                store.select(id, from: .keyboard)
                shell.toggleAssistant(from: .keyboard)
                await window.rest()
                let tab = try frame(id), pixels = try Pixels(of: window)
                // Above the panel there is no toolbar to join. The next test is about that.
                if layout.foot(ofTab: tab).isFree { continue }
                joined += 1
                // Between the edge and the icon, from the middle of the tab down into the toolbar.
                let x = tab.minX + 4, first = pixels.at(x, 24)
                for y in stride(from: 24.0, to: 46, by: 0.5) {
                    #expect(Pixels.far(pixels.at(x, y), first) <= 2, "\(ground), \(y): \(pixels.at(x, y)) and \(first)")
                }
                if ground == .page { #expect(shell.toolbarTint != nil) }
                // From the bare ground beside it into the tab there is a step or a line.
                let beside = pixels.at(tab.minX - 3, 20)
                let line = stride(from: tab.minX - 1, through: tab.minX + 2, by: 0.5).map {
                    Pixels.far(pixels.at($0, 20), beside)
                }
                #expect((line.max() ?? 0) >= 12, "\(ground): \(line)")
            }
            #expect(joined >= 2)
        }

        @Test(arguments: [NSAppearance.Name.aqua, .darkAqua], [false, true])
        func `the open tab stands out in every ready theme, also above a page as black or as white as the window`(
            _ side: NSAppearance.Name, isStrong: Bool
        ) async throws {
            window.appearance = NSAppearance(named: side)
            DisplayNeeds.shared.ask(for: isStrong ? [.contrast] : [])
            let look = shell.space.look, before = look.look
            defer {
                DisplayNeeds.shared.ask(for: [])
                shell.look.setTakesPageColor(true)
                look.goBack(to: before)
            }
            shell.motion.override(.reduced)
            // A page as dark or as bright as the window is the hardest one.
            let pages = [await page(side == .aqua ? "white" : "black")]
            var looks = ReadyTheme.allCases.map { theme in (theme.rawValue, { (look: inout Look) in look.colors = .ready(theme) })
            }
            looks += ThemeScene.allCases.map { scene in
                (scene.rawValue, { (look: inout Look) in look = look.wearing(scene.theme()) })
            }
            var weak: [String] = []
            for (name, change) in looks {
                look.change { change(&$0) }
                for (index, id) in (pages + pages).enumerated() {
                    let takesPage = index < pages.count
                    shell.look.setTakesPageColor(takesPage)
                    store.select(id, from: .keyboard)
                    await window.rest()
                    let tab = try frame(id), pixels = try Pixels(of: window), beside = pixels.at(tab.minX - 5, 20)
                    let steps = stride(from: tab.minX - 1, through: tab.minX + 2, by: 0.5).map {
                        Pixels.far(pixels.at($0, 20), beside)
                    }
                    let most = steps.max() ?? 0
                    if most < (isStrong ? 60 : 12) { weak.append("\(name), \(takesPage ? "page \(index)" : "theme"): \(most)") }
                }
            }
            #expect(weak.isEmpty)
        }

        @Test func `above the panel the open tab is round below, and joins the toolbar only where that is`() async throws {
            shell.look.setTakesPageColor(true)
            var ids: [TabID] = []
            for name in ["reef", "bay", "dune", "cove"] { ids.append(await page(name)) }
            await open(chat("Alpha"))
            var kinds: Set<Bool> = []
            for id in ids {
                store.select(id, from: .keyboard)
                if !shell.isAssistantOpen { shell.toggleAssistant(from: .keyboard) }
                await window.rest()
                let tab = try frame(id), foot = layout.foot(ofTab: tab), pixels = try Pixels(of: window)
                kinds.insert(foot.isFree)
                let first = pixels.at(tab.midX, tab.minY + 4), below = pixels.at(tab.midX, 38)
                #expect((Pixels.far(first, below) > 6) == (tab.midX > layout.sheet.maxX), "\(tab), \(first), \(below)")
            }
            #expect(kinds == [true, false], "one of each in this window")
        }

        @Test func `the open tab always has its cross at the right, and a narrow one that is not open has none`() async throws {
            var ids: [TabID] = []
            for name in ["reef", "bay", "dune"] { ids.append(await page(name)) }
            func press(_ id: TabID) async throws {
                let tab = try frame(id), place = CGPoint(x: tab.maxX - 19, y: tab.midY)
                try mouse(.leftMouseDown, place)
                // Nobody lets go in the same moment, and SwiftUI does not count that as a click.
                try await Task.sleep(for: .milliseconds(30))
                try mouse(.leftMouseUp, place)
                await window.rest()
            }
            let pointer = RealPointer(in: window)
            await pointer.move(to: nil)
            let count = store.tabs.tabs.count
            try await press(ids[2])
            #expect(store.tabs.tabs.count == count - 1 && store.tabs[ids[2]] == nil, "without a pointer over it")
            ids = store.tabs.tabs.map(\.id)
            for index in 0..<9 { ids.append(await page("page\(index)")) }
            let narrow = try frame(ids[3])
            #expect(narrow.width < 90 && narrow.width > 60)
            await pointer.move(to: CGPoint(x: narrow.midX, y: narrow.midY))
            try await press(ids[3])
            #expect(store.tabs.tabs.count == ids.count, "that click is for the tab")
        }

        @Test func `a drag in the row is for a tab, and behind the last one it moves the window`() async throws {
            let id = await page("reef"), tab = try frame(id)
            var view = stage.hitTest(CGPoint(x: tab.midX, y: tab.midY)), holds = false
            while let next = view, next !== stage { (holds, view) = (holds || !next.mouseDownCanMoveWindow, next.superview) }
            #expect(holds)
            #expect(stage.hitTest(CGPoint(x: layout.window.width - 30, y: 20)) is WindowDragView)
            #expect(stage.hitTest(CGPoint(x: stage.tabs.frame.maxX + 6, y: 20)) is WindowDragView)
        }

        @Test func `no tab moves when the chat opens beside the page or takes its place`() async throws {
            var ids: [TabID] = []
            for index in 0..<9 { ids.append(await page("page\(index)")) }
            let before = try ids.map(frame)
            await open(chat("Alpha"))
            #expect(try ids.map(frame) == before && layout.assistantPanel.minY == ShellLayout.tabRow)
            shell.showFullChat(from: .keyboard)
            await window.rest()
            #expect(try ids.map(frame) == before)
        }
    }
}
