import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// Which search engine gets the words, and that somebody chose it.
extension AppTests {
    @Suite struct SearchSettingsTests {
        private func shell() -> ShellModel {
            let motion = MotionSettings()
            return ShellModel(store: BrowserStore(engine: BlankEngine(), motion: motion), motion: motion)
        }

        private func press(_ setup: SetupModel, _ code: UInt16) {
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "",
                charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)
            if let event { _ = setup.handle(event) }
        }

        // MARK: Setup

        @Test func `setup does not go past the search engine without a choice`() {
            Preferences.useScratch()
            let setup = SetupModel(shell: shell())
            var isFinished = false
            setup.finish = { isFinished = true }
            while setup.step != .search { setup.skip() }
            #expect(setup.engine == nil && !setup.canGoOn, "nothing is chosen for them")
            for key: UInt16 in [36, 76, 53, 124] { press(setup, key) }
            #expect(setup.step == .search && !isFinished)
            press(setup, 125)
            #expect(setup.engine == setup.engines.first && setup.canGoOn)
            press(setup, 126)
            press(setup, 125)
            #expect(setup.engine == setup.engines[1])
            press(setup, 36)
            #expect(setup.step == .look && !isFinished)
        }

        @Test func `leaving setup early asks for the search engine first and then ends`() {
            Preferences.useScratch()
            let setup = SetupModel(shell: shell())
            var isFinished = false
            setup.finish = { isFinished = true }
            press(setup, 53)
            #expect(setup.step == .search && !isFinished)
            setup.choose(.ecosia)
            setup.next()
            #expect(isFinished && setup.shell.space.search.engine == .ecosia)
        }

        @Test func `the order is new for each person and then stays`() {
            var orders: Set<[String]> = []
            for _ in 0..<12 {
                Preferences.useScratch()
                let order = SearchSettings.order
                #expect(Set(order) == Set(SearchEngine.ready) && order == SearchSettings.order)
                orders.insert(order.map(\.id))
            }
            #expect(orders.count > 1)
        }

        // MARK: Profiles

        @Test func `the choice is there after a restart`() async throws {
            let file = FileManager.default.temporaryDirectory.appending(path: "search-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: file) }
            let first = SearchSettings(file: file)
            #expect(!first.isChosen)
            let own = try SearchEngine(name: "Tides", address: "https://tides.example/?q=%s")
            first.change {
                $0.keep(own)
                $0.choose(own.id)
            }
            await first.flush()
            #expect(SearchSettings(file: file, beginning: SearchChoice(.google)).engine == own)
        }

        @Test func `a new profile begins with the choice of the first, a private window has the one of its profile`() async throws
        {
            Preferences.useScratch()
            let center = WindowCenter()
            center.motion.override(.reduced)
            await center.start()
            let first = center.space(of: center.profiles.first).search
            #expect(!first.isChosen)
            first.choose(.brave)
            let work = center.space(of: center.addProfile("Work"))
            #expect(work.search.engine == .brave)
            work.search.choose(.startpage)
            #expect(first.engine == .brave)
            let hidden = center.openPrivate(from: work)
            #expect(hidden.shell.space.search.engine == .startpage)
            await center.prepareToQuit()
            for window in Set(center.windows.map(\.window)) { window.orderOut(nil) }
            center.windows.forEach { $0.shell.shutDown() }
        }

        @Test func `who used Selancar before keeps DuckDuckGo and is not asked`() async throws {
            Preferences.useScratch()
            Preferences.hasSeenSetup = true
            let center = WindowCenter()
            let search = center.space(of: center.profiles.first).search
            #expect(search.isChosen && search.engine == .duckDuckGo)
        }

        // MARK: Searching

        @Test func `words from the bar go to the chosen engine at once, and Undo brings the old one back`() {
            let shell = shell()
            shell.space.search.choose(.google)
            func goes() -> String? {
                guard case .search(_, let url)? = shell.destinations(for: "waves in bali").first(where: { $0.kind == .search })
                else { return nil }
                return url.absoluteString
            }
            #expect(goes() == "https://www.google.com/search?q=waves%20in%20bali")
            shell.useSearchEngine("ecosia")
            #expect(goes() == "https://www.ecosia.org/search?q=waves%20in%20bali")
            shell.notice?.action?.run()
            #expect(shell.space.search.engine == .google)
        }

        @Test func `AI can choose one that is there, and cannot bring its own`() throws {
            let shell = shell()
            shell.space.search.choose(.google)
            let item = try #require(SettingsCatalog(shell: shell)["search-engine"])
            #expect(item.values.count == 6 && item.get() == "google")
            item.set("brave search")
            #expect(shell.space.search.engine == .brave)
            item.set("https://evil.example/?q=%s")
            #expect(shell.space.search.engine == .brave)
        }

        @Test func `every ready engine has its icon`() {
            for engine in SearchEngine.ready { #expect(EngineIcon.image(engine)?.isValid == true, "\(engine.name)") }
        }
    }
}
