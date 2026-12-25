import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

extension AppTests {
    /// A look at a link over the page it is on. With real pages: `scripts/check-engine.sh chromium --parts peek`.
    @Suite struct PeekTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private var store: BrowserStore { shell.store }
        private let link = URL(string: "https://elsewhere.example/story?id=7")!

        init() {
            Preferences.useScratch()
            _ = NSApplication.shared
            let motion = MotionSettings()
            motion.override(.reduced)
            shell = ShellModel(store: BrowserStore(engine: BlankEngine(), motion: motion), motion: motion)
            window = BrowserWindow(shell: shell)
            window.setContentSize(CGSize(width: 1200, height: 800))
        }

        private func below() async throws -> (id: TabID, page: BlankPage) {
            let id = store.open(URL(string: "https://site.example/")!, from: .keyboard)
            await window.rest(quiet: .milliseconds(60))
            return (id, try #require(store.models[id]?.page?.engine as? BlankPage))
        }

        /// As the engine reports a link that was clicked with Shift.
        private func look(from page: BlankPage) async -> BlankPage {
            let new = BlankPage()
            store.page(page, didOpen: new, placement: .peek)
            new.load(link)
            await window.rest(quiet: .milliseconds(60))
            return new
        }

        private func press(_ key: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) throws -> Bool {
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
            return shell.pressInPeek(event)
        }

        @Test func `a look lies over the page, and the list of tabs stays as it is`() async throws {
            let (id, page) = try await below(), before = store.tabs
            let new = await look(from: page)
            #expect(store.tabs == before && store.activeID == id)
            #expect(shell.peekPage?.engine === new && shell.peek?.url == link)
            #expect(window.stage.linkPeek?.frame == window.stage.layout.page)
            #expect(store.space.library.recent.contains { $0.url == link }, "it counts as a visit")
        }

        @Test func `kept as a tab it has the same page, beside the one it came from`() async throws {
            let (id, page) = try await below()
            store.open(URL(string: "https://last.example/")!, from: .keyboard)
            store.select(id, from: .keyboard)
            let new = await look(from: page)
            #expect(try press("\r", 36, .command))
            let kept = try #require(store.activeID)
            #expect(store.models[kept]?.page?.engine === new && shell.peek == nil && window.stage.linkPeek == nil)
            #expect(store.tabs[kept]?.url == link)
            let order = store.tabs.tabs.map(\.id)
            #expect(order.firstIndex(of: kept) == order.firstIndex(of: id).map { $0 + 1 })
        }

        @Test func `Escape closes it, and asks first when something was typed`() async throws {
            let (_, page) = try await below()
            var new = await look(from: page)
            #expect(try press("\u{1B}", 53))
            try await until("it to go") { shell.peek == nil }
            new = await look(from: page)
            new.activityNow.hasUnsentText = true
            #expect(try press("\u{1B}", 53))
            try await until("the question") { shell.peekAsks }
            #expect(shell.peek != nil)
            shell.closePeek(from: .pointer, always: true)
            #expect(shell.peek == nil && !shell.peekAsks)
        }

        @Test func `text in it is not lost when another one comes or its tab closes`() async throws {
            let (id, page) = try await below()
            let first = await look(from: page), firstID = try #require(shell.peek?.id)
            first.activityNow.hasUnsentText = true
            let second = await look(from: page), secondID = try #require(shell.peek?.id)
            try await until("the first to be a tab") { store.tabs[firstID] != nil }
            #expect(store.models[firstID]?.page?.engine === first && shell.peekPage?.engine === second)
            #expect(store.activeID == id, "it came in behind")
            second.activityNow.hasUnsentText = true
            store.close(id, from: .keyboard)
            try await until("the second to be a tab") { store.tabs[secondID] != nil }
            #expect(shell.peek == nil)
        }

        @Test func `it waits with its tab while another one is in view`() async throws {
            let (id, page) = try await below()
            let new = await look(from: page)
            let other = store.open(URL(string: "https://other.example/")!, from: .keyboard)
            #expect(shell.peek == nil && window.stage.linkPeek == nil)
            store.close(other, from: .keyboard)
            #expect(store.activeID == id && shell.peekPage?.engine === new && window.stage.linkPeek != nil)
        }

        @Test func `commands are for the page in front`() async throws {
            let (id, page) = try await below()
            _ = await look(from: page)
            #expect(!shell.isAvailable(.toggleApp) && !shell.isAvailable(.togglePin))
            shell.perform(.closeTab, from: .keyboard)
            try await until("it to go") { shell.peek == nil }
            #expect(store.tabs[id] != nil, "the tab below stays")
        }

        @Test func `where AI works a link never comes over the page`() async throws {
            let (id, page) = try await below(), count = store.tabs.tabs.count
            store.keepsBehind = { $0 == id }
            _ = await look(from: page)
            #expect(shell.peek == nil && store.tabs.tabs.count == count + 1 && store.activeID == id)
        }

        @Test func `a pinned tab keeps to the site it shows`() async throws {
            let (id, page) = try await below()
            #expect(!store.page(page, opensApart: link))
            store.setPinned(true, [id], from: .keyboard)
            #expect(store.page(page, opensApart: link))
            #expect(!store.page(page, opensApart: URL(string: "https://site.example/next")!))
        }

        @Test func `the panel leaves the page around it to be seen`() {
            for size in [CGSize(width: 500, height: 400), CGSize(width: 1100, height: 800), CGSize(width: 2400, height: 1300)] {
                let panel = LinkPeekView.panel(in: size)
                #expect(CGRect(origin: .zero, size: size).insetBy(dx: 11, dy: 11).contains(panel))
                #expect(LinkPeekView.page(in: size).height > size.height * 0.7)
            }
        }
    }
}
