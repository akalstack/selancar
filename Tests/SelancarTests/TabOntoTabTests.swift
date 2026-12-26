import AppKit
import SelancarCore
import Testing

@testable import Selancar

/// A tab dropped on another tab in the list, with the mouse in the real window.
extension AppTests {
    @Suite struct TabOntoTabTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private var store: BrowserStore { shell.store }
        private var stage: StageView { window.stage }

        /// Presses are only understood while the app looks at its events, as it always does when it runs.
        private let pointer: RealPointer
        init() {
            (shell, window) = testWindow()
            pointer = RealPointer(in: window)
        }

        private func open(_ count: Int) async -> [TabID] {
            let first = store.tabs.tabs.map(\.id)
            let ids = (0..<count).map { store.open(URL(string: "https://site\($0).example/")!, from: .keyboard) }
            store.select(ids[0], from: .keyboard)
            // The new tab every window begins with is not a part of this.
            first.forEach { store.close($0, from: .keyboard) }
            await window.rest()
            return ids
        }

        /// In the stage, from its top left. The list must be scrolled to its start.
        private func point(_ id: TabID, _ part: CGFloat = 0.5) throws -> CGPoint {
            let frame = try #require(TabArea.arrangement(for: shell).frames(store.outline).tabs[id])
            let list = stage.tabs.frame.origin, isVertical = shell.look.tabs == .vertical
            return CGPoint(
                x: list.x + frame.minX + frame.width * (isVertical ? 0.4 : part),
                y: list.y + frame.minY + frame.height * (isVertical ? part : 0.5))
        }

        private func mouse(_ type: NSEvent.EventType, _ point: CGPoint) async throws {
            pointer.mouse(type, point)
            // No hand is quicker, and SwiftUI on macOS 27 does not count a press that is over in the same moment.
            if type != .leftMouseUp { try await Task.sleep(for: .milliseconds(30)) }
        }

        /// Takes a tab to a place as a hand that aims, by the time that passes. In steps of one size, a slow Mac would make a
        /// hand of it that stands still on the way, and then the others make room.
        private func carry(_ id: TabID, to end: CGPoint) async throws {
            let start = try point(id)
            try await mouse(.leftMouseDown, start)
            let began = ContinuousClock.now, takes = max(0.2, hypot(end.x - start.x, end.y - start.y) / 100)
            var part: CGFloat = 0
            while part < 1 {
                part = min((ContinuousClock.now - began) / .seconds(1) / takes, 1)
                let place = CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part)
                try await mouse(.leftMouseDragged, place)
                try await Task.sleep(for: .milliseconds(24))
            }
        }

        /// Takes a tab onto another one, and stays there until that lights up. On a slow Mac it does on the way already.
        private func carry(_ id: TabID, onto end: CGPoint) async throws {
            WorkCount.start()
            defer { WorkCount.stop() }
            _ = WorkCount.take()
            try await carry(id, to: end)
            try await until("the row to light up") { (WorkCount.take().views["JoiningIcons"] ?? 0) > 0 }
        }

        @Test(arguments: [TabLayout.vertical, .horizontal])
        func `a tab let go on another opens beside it, and Undo brings the old order back`(layout: TabLayout) async throws {
            shell.look.set(layout)
            let ids = await open(4), order = store.tabs
            let place = try point(ids[2])
            try await carry(ids[1], onto: place)
            #expect(store.tabs.split(of: ids[2]) == nil && store.tabs.isArranged(like: order), "not before letting go")
            try await mouse(.leftMouseUp, place)
            await window.rest()
            #expect(store.tabs.split(of: ids[1])?.panes == [ids[2], ids[1]])
            #expect(store.tabs.activeID == ids[1] && stage.pages.split?.panes.count == 2)
            let undo = try #require(shell.notice?.action)
            #expect(undo.title == "Undo")
            undo.run()
            #expect(store.tabs.split(of: ids[1]) == nil && store.tabs.tabs.map(\.id) == ids)
        }

        /// Then the app gets many movements of the hand at once, and later than a hand has to be still. It is neither quicker
        /// for that nor still.
        @Test func `a tab also finds the one it is held over while the Mac is busy`() async throws {
            shell.look.set(.horizontal)
            let ids = await open(4), start = try point(ids[1]), end = try point(ids[2])
            WorkCount.start()
            defer { WorkCount.stop() }
            _ = WorkCount.take()
            let order = store.tabs
            try await mouse(.leftMouseDown, start)
            for step in 1...40 {
                // Nothing else happens on the main thread meanwhile.
                usleep(45_000)
                pointer.mouse(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * CGFloat(step) / 40, y: start.y))
                if step.isMultiple(of: 8) { try await Task.sleep(for: .milliseconds(30)) }
            }
            #expect(store.tabs.isArranged(like: order), "the others have not made room")
            try await until("the row to light up") { (WorkCount.take().views["JoiningIcons"] ?? 0) > 0 }
            try await mouse(.leftMouseUp, end)
            await window.rest()
            #expect(store.tabs.split(of: ids[1])?.panes == [ids[2], ids[1]])
        }

        @Test func `Escape over the target leaves everything as it was`() async throws {
            let ids = await open(4)
            let place = try point(ids[2])
            try await carry(ids[1], onto: place)
            shell.cancelHold?()
            try await mouse(.leftMouseUp, place)
            await window.rest()
            #expect(store.tabs.tabs.map(\.id) == ids && store.tabs.split(of: ids[2]) == nil)
            #expect(store.tabs.activeID == ids[0] && shell.notice == nil)
        }

        @Test func `a full split view says why it takes no more`() async throws {
            let ids = await open(6)
            shell.openSideBySide(Array(ids[1...4]), from: .keyboard)
            await window.rest()
            let place = try point(ids[1])
            try await carry(ids[5], to: place)
            try await until("the reason") { shell.labels.isShown && shell.labels.label.text == ShellModel.tooMany }
            try await mouse(.leftMouseUp, place)
            await window.rest()
            #expect(store.tabs.split(of: ids[1])?.panes.count == 4 && !shell.labels.isShown)
        }

        @Test func `a page pressed for a moment leaves the item it shares, a quick hand takes both`() async throws {
            let ids = await open(4)
            shell.openSideBySide([ids[0], ids[1]], from: .keyboard)
            await window.rest()
            let start = try point(ids[1]), end = CGPoint(x: start.x, y: start.y + 90)
            try await mouse(.leftMouseDown, start)
            // Longer than the hand has to be still. Nothing on screen says when that is over.
            try await Task.sleep(for: .seconds(TabAim.pause * 2))
            try await mouse(.leftMouseDragged, end)
            #expect(store.tabs.split(of: ids[1]) == nil)
            shell.cancelHold?()
            try await mouse(.leftMouseUp, end)
            await window.rest()
            #expect(store.tabs.split(of: ids[1]) != nil, "Escape puts it back")

            try await mouse(.leftMouseDown, start)
            try await mouse(.leftMouseDragged, end)
            try await mouse(.leftMouseUp, end)
            await window.rest()
            #expect(store.tabs.split(of: ids[1])?.panes == [ids[0], ids[1]])
        }

        // MARK: The cross

        /// The place to click is as high as the tab and reaches to its edge.
        @Test func `clicks at one place close one tab after the other`() async throws {
            let ids = await open(6)
            let row = try #require(TabArea.arrangement(for: shell).frames(store.outline).tabs[ids[1]])
            let corner = CGPoint(
                x: stage.tabs.frame.minX + row.maxX - 2, y: stage.tabs.frame.minY + row.minY + 3)
            defer { window.pretendPointer = nil }
            await pointer.move(to: corner)
            for left in [5, 4, 3] {
                await window.rest()
                try await mouse(.leftMouseDown, corner)
                try await mouse(.leftMouseUp, corner)
                try await until("one tab less") { store.tabs.tabs.count == left }
            }
            #expect(store.tabs.tabs.map(\.id) == [ids[0], ids[4], ids[5]] && store.tabs.activeID == ids[0])
        }

        @Test func `on top the next cross comes under the pointer, and the tabs grow when it leaves`() async throws {
            shell.look.set(TabLayout.horizontal)
            defer { shell.look.set(TabLayout.vertical) }
            let ids = await open(8)
            func frame(_ id: TabID) throws -> CGRect {
                try #require(TabArea.arrangement(for: shell).frames(store.outline).tabs[id])
            }
            let row = try frame(ids[2])
            let cross = CGPoint(x: stage.tabs.frame.minX + row.maxX - 19, y: stage.tabs.frame.minY + row.midY)
            defer { window.pretendPointer = nil }
            await pointer.move(to: cross)
            for left in [7, 6] {
                await window.rest()
                try await mouse(.leftMouseDown, cross)
                try await mouse(.leftMouseUp, cross)
                try await until("one tab less") { store.tabs.tabs.count == left }
            }
            #expect(try frame(ids[4]) == row)
            shell.releaseTabWidths()
            #expect(try frame(ids[4]).width > row.width)
        }
    }
}
