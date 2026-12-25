import AppKit
import SelancarCore
import Testing

@testable import Selancar

/// A link from another app opens alone, and becomes a tab when the person wants to keep it.
extension AppTests {
    @Suite struct LinkWindowTests {
        private let center = WindowCenter()
        private let link = PretendAI.shared.pages.appending(path: "bay")

        private func start() async throws -> ShellModel {
            Preferences.useScratch()
            _ = NSApplication.shared
            center.motion.override(.reduced)
            await center.start()
            return try #require(center.windows.first).shell
        }

        private func end() async {
            await center.prepareToQuit()
            for window in Set(center.windows.map(\.window)) { window.orderOut(nil) }
            center.windows.forEach { $0.shell.shutDown() }
        }

        @Test func `a link opens beside the tabs, on its page and with the keyboard in it`() async throws {
            let main = try await start(), count = main.store.tabs.tabs.count
            let open = center.openLink(link)
            #expect(open.shell.isLinkWindow && open.shell.view == .page)
            #expect(open.shell.store.tabs.tabs.count == 1 && main.store.tabs.tabs.count == count)
            #expect(open.window.firstResponder !== open.stage.input.text)
            #expect(open.shell.chats == nil)
            await end()
        }

        @Test func `Open as Tab moves the same page into the window used last`() async throws {
            let main = try await start()
            let open = center.openLink(link)
            let page = try #require(open.shell.store.activePage)
            open.shell.openLinkAsTab(from: .keyboard)
            #expect(main.store.activePage?.engine === page.engine)
            #expect(main.store.litID == main.store.activeID)
            try await until("the small one to be gone") { center.windows.count == 1 }
            #expect(center.windows.first?.shell === main)
            await end()
        }

        @Test func `a page it opens becomes a tab of the other window`() async throws {
            let main = try await start(), count = main.store.tabs.tabs.count
            let open = center.openLink(link)
            let new = open.shell.store.open(link.deletingLastPathComponent().appending(path: "cove"), from: .pointer)
            center.sendOut(new, of: open.shell, .background)
            #expect(main.store.tabs.tabs.count == count + 1 && main.store.tabs[new] != nil)
            #expect(open.shell.store.tabs.tabs.count == 1)
            await end()
        }

        @Test func `the next start does not bring it back, but the tabs of the others`() async throws {
            let main = try await start()
            _ = main.store.open(link.deletingLastPathComponent().appending(path: "cove"), from: .keyboard)
            center.openLink(link)
            let saved = center.savedNow.windows.flatMap { $0.tabs.all.compactMap(\.url?.lastPathComponent) }
            #expect(saved.contains("cove") && !saved.contains("bay"))
            await end()
        }

        @Test func `another profile gets a new page in the same place`() async throws {
            _ = try await start()
            center.addProfile("Work")
            let open = center.openLink(link), frame = open.window.frame
            let other = try #require(center.profiles.all.first { $0.id != open.shell.space.profile.id })
            open.shell.moveLink(to: other.id)
            try await until("the first one to be gone") { center.windows.count(where: \.shell.isLinkWindow) == 1 }
            let small = center.windows.filter(\.shell.isLinkWindow)
            #expect(small.first?.shell.space.profile.id == other.id)
            #expect(small.first?.window.frame == frame)
            await end()
        }

        @Test func `commands about tabs and AI are not there, those about the page are`() async throws {
            _ = try await start()
            let shell = center.openLink(link).shell
            #expect([.copyAddress, .find, .closeTab, .reload].allSatisfy(shell.isAvailable))
            #expect(![.toggleSidebar, .showGallery, .foldGroup].contains(where: shell.isAvailable))
            await end()
        }

        @Test func `links open small until the person turns it off`() {
            Preferences.useScratch()
            #expect(LookSettings().opensLinksSmall)
            LookSettings().setOpensLinksSmall(false)
            #expect(!LookSettings().opensLinksSmall)
        }
    }
}
