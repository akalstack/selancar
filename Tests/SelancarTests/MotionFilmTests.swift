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

        @Test(arguments: TabLayout.allCases) func `another tab is there at once`(_ layout: TabLayout) async throws {
            shell.look.set(layout)
            let same = chat("Alpha")
            var tabs: [String: TabID] = [:]
            let beside = await page("mole")
            tabs["split"] = await page("pier")
            shell.openSideBySide([beside, tabs["split"]!], from: .keyboard)
            await window.rest()
            for (name, chat) in [("reef", same), ("bay", same), ("cove", chat("Beta"))] {
                tabs[name] = await page(name)
                await open(chat)
            }
            tabs["dune"] = await page("dune")
            tabs["list"] = await page("wave")
            shell.openList(from: .keyboard)
            tabs["full"] = store.openNewTab(from: .keyboard)
            shell.openChat(chat("Gamma").id, from: .keyboard)
            await window.rest()
            tabs["new"] = store.openNewTab(from: .keyboard)
            await window.rest()

            for to in [
                "reef", "bay", "cove", "split", "dune", "full", "reef", "new", "list", "cove", "full", "new", "dune", "bay",
            ] {
                let before = self.layout.view == .page ? self.layout.page : .null
                let film = try await Film.take(of: window, seconds: 0.25) { store.select(tabs[to]!, from: .pointer) }
                // The mark in the list glides, and the old page stays until the new one is drawn.
                let hidden = [window.stage.tabs.frame, before, self.layout.view == .page ? self.layout.page : .null]
                #expect(film.between(without: hidden.map { $0.insetBy(dx: -8, dy: -8) }) == [], "to \(to)")
                await window.rest()
            }
        }

        @Test func `another profile is there at once`() async throws {
            Preferences.useScratch()
            let center = WindowCenter()
            center.motion.override(.full)
            await center.start()
            let window = try #require(center.windows.first).window
            center.addProfile("Work")
            for number in [1, 0, 1, 0] {
                await window.rest()
                let film = try await Film.take(of: window, seconds: 0.25) {
                    window.shell.perform(BrowserCommand.profiles[number], from: .keyboard)
                }
                #expect(film.between() == [], "to \(number)")
            }
            await center.prepareToQuit()
            window.orderOut(nil)
            center.windows.forEach { $0.shell.shutDown() }
        }

        @Test func `setup opens into the window without a flash`() async throws {
            await pageAndChat()
            window.showSetup()
            while let setup = window.setup, setup.step != .ready { setup.skip() }
            await window.rest()
            let film = try await Film.take(of: window, seconds: 0.6) { window.setup?.skip() }.coarse(5)
            #expect(window.setup == nil && film.pictures.count > 12)
            // The page inside grows out of the middle, so only what lies left of it can be compared.
            #expect(film.flashes(in: CGRect(x: 0, y: 0, width: 240, height: 800), tolerance: 0.35) == [])
        }
    }
}
