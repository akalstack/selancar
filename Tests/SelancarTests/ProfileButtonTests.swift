import AppKit
import SelancarCore
import Testing

@testable import Selancar

/// One click and the other profile is there: letters at the bottom of the sidebar, or in the toolbar without one.
extension AppTests {
    @Suite struct ProfileButtonTests {
        private let center = WindowCenter()

        private func start(_ count: Int) async throws -> BrowserWindow {
            Preferences.useScratch()
            center.motion.override(.reduced)
            await center.start()
            let window = try #require(center.windows.first).window
            for index in 1..<max(count, 1) { center.addProfile("Life \(index)") }
            await window.rest()
            return window
        }

        private func end() async {
            await center.prepareToQuit()
            for window in Set(center.windows.map(\.window)) { window.orderOut(nil) }
            center.windows.forEach { $0.shell.shutDown() }
        }

        private func click(_ point: CGPoint, in window: BrowserWindow) throws {
            let place = CGPoint(x: point.x, y: window.contentView!.bounds.height - point.y)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try #require(
                    NSEvent.mouseEvent(
                        with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                window.sendEvent(event)
            }
        }

        /// The middle of a letter in the row.
        private func letter(_ index: Int, in window: BrowserWindow) -> CGPoint {
            let frame = window.stage.layout.profileRow
            let row = ProfileRow(
                center.profiles.all.map(\.id), current: window.shell.space.profile.id, width: frame.width)
            let places = row.shown.count + (row.rest.isEmpty ? 0 : 1)
            return CGPoint(
                x: frame.midX + (CGFloat(index) + 0.5 - CGFloat(places) / 2) * row.slot, y: frame.midY)
        }

        @Test func `a click on a letter shows its profile, and quick clicks end at the last one`() async throws {
            let window = try await start(3), all = center.profiles.all.map(\.id)
            func here() -> Profile.ID { window.shell.space.profile.id }
            #expect(window.shell.letters == 0, "not in the toolbar as well")
            try click(letter(1, in: window), in: window)
            try await until("the second") { here() == all[1] }
            await window.rest()
            #expect(!window.stage.profiles.isHidden && window.stage.profiles.frame == window.stage.layout.profileRow)
            for index in [0, 1, 2] { try click(letter(index, in: window), in: window) }
            try await until("the third") { here() == all[2] }
            await window.rest()
            #expect(here() == all[2] && Set(center.windows.map(\.window)).count == 1)
            try click(letter(2, in: window), in: window)
            await window.rest()
            #expect(here() == all[2], "the one in view does nothing")
            await end()
        }

        @Test(arguments: [1, 2, 3, 4, 9]) func `the letters are in the sidebar or in the toolbar, never in both`(
            _ count: Int
        ) async throws {
            let window = try await start(count), shell = window.shell
            let inToolbar = count == 1 ? 0 : count > 3 ? 1 : count
            #expect(shell.hasProfileRow == (count > 1) && shell.letters == 0)
            let withoutRow = window.stage.layout.sidebar.maxY - window.stage.tabs.frame.maxY
            #expect(withoutRow == (count > 1 ? ShellLayout.profileRowHeight : 0))
            shell.toggleSidebar(from: .keyboard)
            await window.rest()
            #expect(shell.letters == inToolbar && window.stage.profiles.isHidden)
            shell.setPeeking(true, from: .keyboard)
            await window.rest()
            #expect(window.stage.profiles.isHidden == (count == 1), "it slides out with the sidebar")
            shell.setPeeking(false, from: .keyboard)
            shell.toggleSidebar(from: .keyboard)
            center.look.set(TabLayout.horizontal)
            await window.rest()
            #expect(shell.letters == 0 && !shell.hasProfileRow && window.stage.profiles.isHidden)
            let first = window.stage.layout.tabBadge
            #expect(first.width == (count == 1 ? 0 : ShellLayout.button), "one letter")
            #expect(count == 1 || first.maxX <= window.stage.tabs.frame.minX, "before the first tab")
            center.look.set(TabLayout.vertical)
            await end()
        }

        @Test func `six letters have a gap between them in the narrowest sidebar, and fit beside the buttons`() throws {
            let narrow = ShellLayout(
                window: CGSize(width: 900, height: 600), isSidebarOpen: true, sidebarWidth: ShellLayout.sidebarWidths.lowerBound,
                isAssistantOpen: false, hasProfileRow: true)
            let ids = (0..<6).map { _ in Profile.ID() }
            let row = ProfileRow(ids, current: ids[0], width: narrow.profileRow.width)
            #expect(row.shown.count == 6 && row.slot - ProfileFace.size >= 3, "\(row.slot)")
            #expect(ProfileFace.size + 6 <= narrow.profileRow.height && ProfileFace.size < ShellLayout.button)
        }

        @Test func `a profile that is open in another window comes forward there`() async throws {
            let window = try await start(2), all = center.profiles.all.map(\.id)
            center.openApart(all[1])
            await window.rest()
            try click(letter(1, in: window), in: window)
            await window.rest()
            #expect(window.shell.space.profile.id == all[0] && center.windows.count == 2)
            await end()
        }

        @Test func `a private window shows its sign and no letters`() async throws {
            let window = try await start(3)
            let hidden = center.openPrivate(from: window.shell.space)
            await hidden.window.rest()
            #expect(
                !hidden.shell.hasProfileRow && hidden.shell.toolbarProfiles.isEmpty
                    && hidden.shell.letters == SpaceBadge.privatePlaces)
            center.look.set(TabLayout.horizontal)
            await hidden.window.rest()
            #expect(hidden.shell.letters == 0 && hidden.stage.layout.tabBadge.width > ShellLayout.button * 2)
            center.look.set(TabLayout.vertical)
            await end()
        }
    }
}
