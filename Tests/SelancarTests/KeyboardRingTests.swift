import AppKit
import SelancarCore
import Testing

@testable import Selancar

extension AppTests {
    /// The ring shows where the keyboard is, for who uses it.
    @Suite struct KeyboardRingTests: MotionRoom {
        let shell: ShellModel
        let window: BrowserWindow

        init() {
            (shell, window) = Self.room()
            shell.motion.override(.reduced)
            window.pretendsToBeActive = true
        }

        private func click(_ point: CGPoint) throws {
            let place = CGPoint(x: point.x, y: window.contentView!.bounds.height - point.y)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(
                    try #require(
                        NSEvent.mouseEvent(
                            with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            }
        }

        private func press(_ character: Int, _ code: UInt16) throws {
            let text = String(UnicodeScalar(character)!)
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                window.sendEvent(
                    try #require(
                        NSEvent.keyEvent(
                            with: type, location: .zero, modifierFlags: character > 0xF700 ? [.function, .numericPad] : [],
                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                            characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)))
            }
        }
        private func down() throws { try press(NSDownArrowFunctionKey, 125) }
        private func up() throws { try press(NSUpArrowFunctionKey, 126) }

        @Test func `a click in the list of Settings brings no ring, an arrow key does, and the next click takes it away`()
            async throws
        {
            SettingsPage.last = .general
            shell.openSettings()
            await window.rest()
            // The second one, "Appearance".
            let row = CGPoint(x: layout.card.minX + 80, y: layout.card.minY + 112)
            try click(row)
            await window.rest()
            let model = try #require(shell.settingsTab?.model), page = model.page
            #expect(page != .general, "the click arrived")
            let clicked = try #require(Film.now(of: window))
            func ring() throws -> [CGRect] { try differences(from: clicked) }
            try down()
            try await until("the next page") { model.page != page }
            try up()
            try await until("the page of before") { model.page == page }
            await window.rest()
            #expect(try ring().contains { $0.insetBy(dx: -9, dy: -9).contains(row) }, "at the row that is chosen")
            window.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
            window.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
            await window.rest()
            #expect(try !ring().isEmpty, "the keyboard is still there")
            try click(row)
            await window.rest()
            #expect(try ring() == [], "the click takes it away")
            window.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
            window.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
            await window.rest()
            #expect(try ring() == [], "and it does not come back with the window")
        }

        @Test func `a click takes the ring from the list of tabs, and from views macOS draws it on`() async throws {
            _ = await page("bay")
            await pageAndChat()
            let picture = all(LivePicture.self) as [NSView], handles = all(PaneHandle.self) as [NSView]
            try #require(!handles.isEmpty)
            window.makeFirstResponder(window.stage.tabs)
            try down()
            #expect(store.showsCursor && (picture + handles).allSatisfy { $0.focusRingType == .default })
            try click(CGPoint(x: layout.page.midX, y: layout.page.midY))
            #expect(!store.showsCursor && (picture + handles).allSatisfy { $0.focusRingType == .none })
            window.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
            window.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
            #expect(!store.showsCursor)
        }
    }
}
