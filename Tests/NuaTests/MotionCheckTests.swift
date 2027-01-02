import AppKit
import NuaCore
import NuaEngine
import NuaWebKit
import SwiftUI
import Testing

@testable import Nua

/// Movements that are stopped, turned around or not seen, and what lights up below the pointer. The rules are in
/// docs/motion.md.
extension AppTests {
    @Suite struct MotionCheckTests: MotionRoom {
        let shell: ShellModel
        let window: BrowserWindow

        init() {
            (shell, window) = Self.room()
        }

        // MARK: On the way

        @Test func `the tabs do not lie over the address on their way to the top`() async throws {
            _ = await page("reef")
            shell.look.set(.horizontal)
            #expect(window.stage.tabs.layer?.animationKeys()?.isEmpty == false, "they come in")
            let start = CACurrentMediaTime()
            CATransaction.flush()
            try await until("the first picture") { window.stage.tabs.layer?.presentation() != nil }
            let seen = window.stage.tabs.layer?.presentation()?.opacity ?? 1, passed = CACurrentMediaTime() - start
            // A slow Mac shows the first picture later, and by then they may have come a little.
            #expect(seen < Float(0.05 + 3 * passed / MotionToken.fade), "\(passed) s")
            await window.rest()
            #expect(window.stage.tabs.layer?.presentation()?.opacity == 1)
        }

        // MARK: The page changes its size

        /// Nothing is left lying on the page.
        private func expectRest(at place: SourceLocation = #_sourceLocation) async throws {
            try await until("the page to have its size", at: place) { !host.isFitting }
            await window.rest()
            #expect(store.activePage?.engine.view.frame.size == layout.pageRest, sourceLocation: place)
            #expect(all(SnapshotView.self, in: host).filter { !$0.isHidden }.isEmpty, sourceLocation: place)
        }

        @Test func `a page that is pressed back and forth ends at the right size`() async throws {
            await pageAndChat()
            for count in 1...10 {
                for _ in 0..<count { shell.toggleAssistant(from: .pointer) }
                try await Task.sleep(for: .milliseconds(count * 7))
                shell.toggleSidebar(from: .keyboard)
            }
            try await expectRest()
        }

        /// Until it has drawn its new width it still shows the old one. At its new place that would leave a white strip at the
        /// other side, where nothing covers it.
        @Test func `a slow page stays where it was until it has drawn what the sidebar covered`() async throws {
            _ = await page("reef")
            let page = try #require(store.activePage?.engine as? PaintedPage), stage = window.stage
            func left() -> CGFloat? {
                guard let whole = stage.layer?.presentation(), let layer = page.view.layer?.presentation() else { return nil }
                return whole.convert(layer.bounds, from: layer).minX
            }
            let before = layout.page.minX
            page.pause = 0.3
            shell.toggleSidebar(from: .pointer)
            #expect(layout.page.minX < before - 100)
            var seen: [CGFloat] = []
            while host.isFitting, seen.count < 200 {
                CATransaction.flush()
                if host.isFitting, let left = left() { seen.append(left) }
                try await Task.sleep(for: .milliseconds(8))
            }
            #expect(seen.count > 1 && seen.allSatisfy { abs($0 - before) < 1 }, "\(before): \(Set(seen).sorted())")
            await window.rest()
            #expect(left().map { abs($0 - layout.page.minX) < 1 } == true, "and then it is at its place")
        }

        /// The first time a panel opens it is built, and it sets off only after that. What stood there must not go before.
        @Test func `the old picture of the page waits for a panel that sets off late`() async throws {
            _ = await page("reef")
            var seen: [CGFloat] = []
            // When the Mac is busy too, the panel can be there before it was looked at three times. Then it opens once more.
            for _ in 1...8 where seen.count <= 2 {
                if shell.isListOpen {
                    shell.closeList(from: .pointer)
                    await window.rest()
                }
                seen = []
                shell.openList(from: .pointer)
                #expect(!window.stage.oldSheet.isHidden)
                // As a slow Mac that is busy for longer than the movement takes.
                usleep(UInt32((try #require(shell.motion.panelSpring()).duration + 0.2) * 1_000_000))
                CATransaction.flush()
                let end = layout.assistantPanel.minX
                for _ in 0..<500 {
                    guard let now = window.stage.list?.frameOnScreen.minX, now > end + 1 else { break }
                    seen.append(now)
                    #expect(!window.stage.oldSheet.isHidden, "the panel is still \(now - end) pt away")
                    if window.stage.oldSheet.isHidden { break }
                    try await Task.sleep(for: .milliseconds(5))
                }
                try await until("the old picture to go") { window.stage.oldSheet.isHidden }
            }
            #expect(seen.count > 2, "it was on its way")
        }

        /// The owner: "the resizing of page should be immediately like Dia do". Only what comes or goes is on its way.
        @Test(arguments: TabLayout.allCases) func `the page has its new size at the click, and only the panel slides`(
            _ tabs: TabLayout
        ) async throws {
            shell.look.set(tabs)
            await pageAndChat()
            let layouts = PageHostView.layoutCount
            var steps: [(String, () -> Void)] = [
                ("the panel closes", { shell.toggleAssistant(from: .pointer) }),
                ("the panel opens", { shell.toggleAssistant(from: .pointer) }),
            ]
            if tabs == .vertical {
                steps += [
                    ("the sidebar closes", { shell.toggleSidebar(from: .pointer) }),
                    ("the sidebar opens", { shell.toggleSidebar(from: .pointer) }),
                ]
            }
            for (name, step) in steps {
                let before = layout
                step()
                #expect(layout.page != before.page, "\(name)")
                #expect(host.frame == layout.page && !host.isMovingOnScreen, "\(name)")
                #expect(!window.stage.address.isMovingOnScreen, "\(name): the toolbar is one with the page")
                let slides: NSView = try name.contains("panel") ? #require(window.stage.chat) : window.stage.sidebar
                #expect(slides.isMovingOnScreen, "\(name)")
                try await expectRest()
            }
            #expect(PageHostView.layoutCount == layouts + steps.count, "laid out once for each")
        }

        @Test func `by keyboard the panel is there at once too`() async throws {
            await pageAndChat()
            for _ in 0..<2 {
                shell.toggleAssistant(from: .keyboard)
                #expect(try !#require(window.stage.chat).isMovingOnScreen)
                #expect(host.frame == layout.page)
                await window.rest()
            }
        }

        /// It needs a moment to draw itself. Until then the room beside its old picture has its own color, and not white.
        @Test func `a slow page has its own color where it is new`() async throws {
            await pageAndChat()
            let engine = try #require(store.activePage?.engine as? PaintedPage)
            let old = engine.view.frame.width
            engine.pause = 0.3
            shell.toggleAssistant(from: .pointer)
            try await until("the new size") { engine.view.frame.width > old }
            let beside = try #require(
                engine.view.superview?.subviews.first { $0 !== engine.view && !$0.isHidden && $0.frame.minX == old })
            #expect(beside.frame.maxX == engine.view.frame.width)
            #expect(beside.layer?.backgroundColor == engine.ground?.cgColor)
            try await expectRest()
            #expect(beside.superview == nil)
        }

        @Test func `going to another tab in the middle leaves nothing behind`() async throws {
            let bay = await page("bay")
            await pageAndChat()
            shell.toggleAssistant(from: .pointer)
            try await until("the new size") { host.isFitting }
            store.select(bay, from: .keyboard)
            #expect(!host.isFitting)
            try await expectRest()
        }

        @Test func `a page that plays a film is not covered by a picture`() async throws {
            await pageAndChat()
            try await expectRest()
            (store.activePage?.engine as? PaintedPage)?.activityNow.isPlayingMedia = true
            shell.toggleAssistant(from: .pointer)
            var covered = 0
            while host.isFitting {
                covered += all(SnapshotView.self, in: host).filter { !$0.isHidden }.count
                try await Task.sleep(for: .milliseconds(2))
            }
            #expect(covered == 0)
            try await expectRest()
        }

        @Test func `what the hand drags follows at once, without a picture over the page`() async throws {
            let others = [await page("bay"), await page("cove")]
            await pageAndChat()
            func drag(_ name: String, _ widths: [CGFloat], _ step: (CGFloat) -> Void, end: () -> Void) async throws {
                for width in widths {
                    step(width)
                    #expect(animations().filter { $0.name.contains("nua") }.map(\.name) == [], "\(name) at \(width)")
                    #expect(all(SnapshotView.self).filter { !$0.isHidden }.isEmpty, "\(name) at \(width)")
                    #expect(all(PageHostView.self).filter { !$0.isHidden && $0.isFitting }.isEmpty, "\(name) at \(width)")
                    try await Task.sleep(for: .milliseconds(8))
                }
                end()
                try await until("the pages to have their size") { !all(PageHostView.self).contains { $0.isFitting } }
                await window.rest()
                #expect(all(SnapshotView.self).filter { !$0.isHidden }.isEmpty, "\(name)")
                for host in all(PageHostView.self) where !host.isHidden {
                    // The pages of before are still in it, hidden, with the size they had.
                    let page = try #require(
                        store.models.values.compactMap(\.page?.engine.view).first { $0.isDescendant(of: host) && !$0.isHidden })
                    #expect(abs(page.frame.width - host.frame.width) < 1, "\(name)")
                }
            }
            try await drag("panel", [380, 410, 450, 430], shell.resizePanel) { shell.finishPanel() }
            #expect(layout.assistantPanel.width == 430)
            try await drag("sidebar", [210, 225, 236, 230], shell.resizeSidebar) { shell.finishSidebar() }
            #expect(layout.sidebarWidth == 230)
            shell.openSideBySide(others, from: .keyboard)
            await window.rest()
            let (divider, line) = try #require(shell.split?.dividers(in: window.stage.pageArea).first)
            try await drag("pages", [20, 60, -30, -50], { shell.drag(divider, to: line.midX + $0) }, end: shell.finishResizing)
        }

        @Test func `a window can close in the middle of a movement`() async throws {
            await pageAndChat()
            let page = try #require(store.activePage?.engine.view)
            shell.toggleAssistant(from: .pointer)
            window.close()
            try await until("nothing to run on") {
                page.window == nil || !page.isDescendant(of: window.contentView!) || !host.isFitting
            }
        }

        @Test func `the paragraph in view stays where it is when the lines wrap anew`() async throws {
            let (shell, window) = testWindow(engine: WebKitEngine())
            shell.motion.override(.full)
            let id = shell.store.open(PretendAI.shared.pages.appending(path: "tall"), from: .keyboard)
            try await until("the page") { shell.store.models[id]?.page?.engine.state.isLoading == false }
            let page = try #require(shell.store.models[id]?.page?.engine as? any PageActions)
            // Paragraphs that wrap differently when the page gets narrower.
            _ = try await page.run(
                """
                const words = i => `Wave ${i} breaks on the reef. `.repeat(14);
                document.body.innerHTML = Array.from({ length: 90 }, (_, i) => `<p id="p${i}">${words(i)}</p>`).join('');
                document.getElementById('p40').scrollIntoView(); scrollBy(0, -150); return '';
                """, [:])
            func top() async throws -> Double {
                Double(try await page.run("return String(document.getElementById('p40').getBoundingClientRect().top)", [:]) ?? "")
                    ?? .nan
            }
            await window.rest()
            let before = try await top(), width = shell.store.activePage?.engine.view.frame.width
            shell.toggleSidebar(from: .pointer)
            await window.rest()
            #expect(shell.store.activePage?.engine.view.frame.width != width)
            try await until("the page to be drawn") { try! await abs(top() - before) < 30 }
            let after = try await top()
            #expect(abs(after - before) < 30, "from \(before) to \(after)")
        }

        // MARK: Movements without an end

        @Test func `what moves without an end stops when nobody sees it`() async throws {
            let room = NSView(frame: CGRect(x: 0, y: 0, width: 200, height: 60))
            let light = LightTextView(), ring = RingView(), arc = WorkArcView()
            window.contentView?.addSubview(room)
            defer { room.removeFromSuperview() }
            for view in [light, ring, arc] {
                room.addSubview(view)
                view.frame = CGRect(x: 0, y: 0, width: 40, height: 20)
            }
            light.show("Thinking", time: "")
            light.isLit = true
            ring.show(isLoading: true, progress: 0.3, spring: shell.motion.layerSpring(.loading))
            arc.turns = true
            room.layoutSubtreeIfNeeded()
            try await until("the window to be seen") { window.occlusionState.contains(.visible) }
            func moving() -> [Bool] { [light.isMoving, ring.isTurning, arc.isTurning] }
            try await until("all to move", sees: moving) { moving() == [true, true, true] }

            room.isHidden = true
            #expect(moving() == [false, false, false], "hidden")
            room.isHidden = false
            #expect(moving() == [true, true, true], "in view again")

            for isSeen in [false, true] {
                window.pretendsToBeSeen = isSeen
                #expect(moving() == [isSeen, isSeen, isSeen], "another window covers it: \(!isSeen)")
            }

            // Reduce Motion while they run.
            light.isLit = false
            ring.show(isLoading: true, progress: 0.4, spring: nil)
            #expect(!light.isMoving && !ring.isTurning)
        }

        // MARK: The light below the pointer

        @Test func `what was lit when it went away comes back dark`() async throws {
            await pageAndChat()
            window.pretendsToBeActive = true
            window.makeFirstResponder(nil)
            let pointer = Pointer(in: window)
            func button(_ label: String) throws -> CGPoint {
                let spot = try #require(
                    all(SpotView.self).first { $0.label.text == label && !$0.isHiddenOrHasHiddenAncestor },
                    "\(all(SpotView.self).map(\.label.text))")
                let place = spot.convert(spot.bounds, to: window.stage)
                return CGPoint(x: place.midX, y: place.midY)
            }
            // They are hidden from the keyboard while the pointer rests on one of their buttons.
            for (move, point) in [
                (Move.panelByKeyboard, try button("Open in Full")), (.panelByKeyboard, try button("Add")),
                (.sidebar, CGPoint(x: layout.sidebar.midX, y: 110)),
            ] {
                pointer.move(to: nil)
                await window.rest()
                let dark = try #require(Film.now(of: window))
                pointer.move(to: point)
                await window.rest()
                try await until("\(move) \(point) lights up") { (try? differences(from: dark).isEmpty) == false }
                move.there(shell, [])
                await window.rest()
                pointer.move(to: nil)
                await window.rest()
                move.back(shell)
                await window.rest()
                // Not the text cursor.
                let left = try differences(from: dark).filter { $0.width > 8 }
                #expect(left == [], "\(move) \(point)")
            }
        }

        /// In a narrow window the panel lies over the address, and both would light up at once.
        @Test(arguments: [1200, 760]) func `only what the pointer is on lights up`(_ width: Double) async throws {
            window.setContentSize(CGSize(width: width, height: width == 760 ? 480 : 800))
            _ = await page("bay")
            await pageAndChat()
            window.pretendsToBeActive = true
            window.makeFirstResponder(nil)
            await window.rest()
            let pointer = Pointer(in: window), dark = try #require(Film.now(of: window))
            let buttons = all(SpotView.self).filter { !$0.isHiddenOrHasHiddenAncestor }.map {
                $0.convert(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY), to: window.stage)
            }
            // The heading over the tabs is one row: its word lights up with the button at its other end.
            let heading = try #require(TabArea.arrangement(for: shell).frames(shell.store.outline).rows[.heading])
                .offsetBy(dx: window.stage.tabs.frame.minX, dy: window.stage.tabs.frame.minY)
            func isBelow(_ point: CGPoint, _ light: CGRect) -> Bool {
                light.insetBy(dx: -12, dy: -12).contains(point)
                    || heading.contains(point) && heading.insetBy(dx: -12, dy: -12).contains(light)
            }
            // Over the whole address, on the first tab, and on the page.
            let rest = stride(from: layout.addressBar.minX + 8, to: width, by: 24).map {
                CGPoint(x: $0, y: layout.addressBar.midY)
            }
            var lit = 0
            for point in buttons + rest + [CGPoint(x: 100, y: 70), CGPoint(x: 300, y: 300)] {
                pointer.move(to: point)
                await window.rest(quiet: .milliseconds(40))
                var lights: [CGRect] = []
                // The last light may still be on its way out, on a slow Mac for longer.
                for _ in 0..<20 {
                    lights = try differences(from: dark).filter { $0.width > 8 && $0.width < width - 32 }
                    if lights.allSatisfy({ isBelow(point, $0) }) { break }
                    try await Task.sleep(for: .milliseconds(50))
                }
                lit += lights.count
                #expect(lights.allSatisfy { isBelow(point, $0) }, "\(point): \(lights)")
            }
            #expect(lit > 10, "the pointer lights things up at all")
        }

        // MARK: Reduce Motion

        @Test func `with Reduce Motion nothing travels`() async throws {
            shell.motion.override(.reduced)
            let others = [await page("bay"), await page("cove")]
            await pageAndChat()
            func look(_ name: String) async {
                for (owner, animation) in animations() {
                    let path = (animation as? CAPropertyAnimation)?.keyPath ?? "opacity"
                    #expect(
                        ["opacity", "backgroundColor", "borderColor", "contents"].contains(path), "\(name): \(owner) \(path)")
                }
                await window.rest()
            }
            for move in Move.allCases {
                move.there(shell, others)
                await look("\(move)")
                move.back(shell)
                await look("\(move), back")
            }
        }
    }
}
