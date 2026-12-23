import AppKit
import SelancarCore
import Testing

@testable import Selancar

/// Every movement of the window, judged by pictures of it. They are taken as quickly as the Mac can, so nothing else runs
/// beside these.
extension AppTests {
    @Suite struct MotionFilmTests: MotionRoom {
        let shell: ShellModel
        let window: BrowserWindow

        init() { (shell, window) = Self.room() }

        // MARK: Nothing flashes

        /// Nothing gets darker or lighter than it was before and will be after. And since the window server can draw a moment just
        /// before an animation begins, about once in twenty times, each one shows its beginning then and not its end.
        @Test(arguments: TabLayout.allCases) func `no movement flashes`(
            _ tabs: TabLayout
        ) async throws {
            shell.look.set(tabs)
            let others = [await page("bay"), await page("cove")]
            await pageAndChat()
            var moving = 0
            func look(_ name: String, _ move: () -> Void) async throws {
                let film = try await Film.take(of: window, seconds: 0.45) {
                    move()
                    for (owner, animation) in animations() {
                        moving += 1
                        #expect(animation.fillMode == .backwards || animation.fillMode == .both, "\(name): \(owner)")
                    }
                }.coarse(5)
                #expect(film.pictures.count > 12, "\(name)")
                #expect(film.flashes(tolerance: 0.25) == [], "\(name)")
                await window.rest()
            }
            for move in Move.allCases {
                try await look("\(move)") { move.there(shell, others) }
                try await look("\(move), back") { move.back(shell) }
            }
            shell.openSideBySide(others, from: .keyboard)
            await window.rest()
            try await look("a page of two closes") { shell.closeTabs([others[1]], from: .pointer) }
            #expect(moving > 40)
        }

        // MARK: Switching

        @Test func `another tab is there at once`() async throws {
            let same = chat("Alpha")
            var tabs: [String: TabID] = [:]
            for (name, chat) in [("reef", same), ("bay", same), ("cove", chat("Beta"))] {
                tabs[name] = await page(name)
                await open(chat)
            }
            tabs["dune"] = await page("dune")
            tabs["full"] = store.openNewTab(from: .keyboard)
            shell.openChat(chat("Gamma").id, from: .keyboard)
            await window.rest()
            tabs["new"] = store.openNewTab(from: .keyboard)
            await window.rest()

            let way = ["reef", "bay", "cove", "dune", "full", "reef", "new", "cove", "full", "new", "dune", "bay"]
            for (from, to) in zip([tabs["new"]!] + way.map { tabs[$0]! }, way) {
                #expect(store.activeID == from)
                let before = layout.view == .page ? layout.page : .null
                let film = try await Film.take(of: window, seconds: 0.3) { store.select(tabs[to]!, from: .pointer) }
                // The mark in the list glides, and the old page stays until the new one is drawn.
                let hidden = [window.stage.tabs.frame, before, layout.view == .page ? layout.page : .null]
                #expect(film.between(without: hidden.map { $0.insetBy(dx: -8, dy: -8) }) == [], "to \(to)")
                await window.rest()
            }
        }
    }
}
