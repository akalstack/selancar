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

        // MARK: Suggestions

        private final class AnsweringEngine: BrowserEngine {
            var asked: [String] = []
            func makePage() -> any PageEngine { BlankPage() }
            func clearData(since time: Date?) async {}
            func clearData(ofSite site: String) async {}
            func text(of url: URL, limit: Int) async -> Data? {
                asked.append(url.absoluteString)
                return Data(#"["tide", ["tide table", "tide today"]]"#.utf8)
            }
        }

        private func typing(_ words: String, in shell: ShellModel) {
            shell.openBar(.address, from: .keyboard)
            // The address of the page is chosen when it opens, and the first letter replaces it.
            shell.bar.text = ""
            for letter in words { shell.bar.text.append(letter) }
        }

        @Test func `suggestions join below, and Return stays with what was typed`() async throws {
            let engine = AnsweringEngine(), motion = MotionSettings()
            let shell = ShellModel(store: BrowserStore(engine: engine, motion: motion), motion: motion)
            _ = shell.store.open(URL(string: "https://a.example/")!, from: .keyboard)
            shell.space.search.chooseInSetup(.duckDuckGo)
            typing("tide", in: shell)
            let end = ContinuousClock.now + .seconds(10)
            while shell.suggestions.rows(in: .bar).isEmpty, ContinuousClock.now < end {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(shell.suggestions.rows(in: .bar).map(\.title) == ["tide table", "tide today"])
            #expect(engine.asked == ["https://duckduckgo.com/ac/?q=tide&type=list"], "one question for a word typed at once")
            #expect(Array(shell.barItems.suffix(2)) == shell.suggestions.rows(in: .bar))
            #expect(shell.bar.selection == nil && shell.barDestination?.kind == .search)
        }

        @Test func `who chose an engine before is told first, and can say no`() {
            let engine = AnsweringEngine(), motion = MotionSettings()
            let shell = ShellModel(store: BrowserStore(engine: engine, motion: motion), motion: motion)
            _ = shell.store.open(URL(string: "https://a.example/")!, from: .keyboard)
            shell.space.search.choose(.brave)
            typing("ti", in: shell)
            #expect(shell.notice?.text.contains("Brave Search") == true && shell.suggestions.place == nil)
            shell.notice?.action?.run()
            typing("", in: shell)
            shell.bar.text = "t"
            shell.bar.text = "ti"
            #expect(shell.space.search.choice.suggests == false && shell.suggestions.place == nil)
        }

        @Test func `a window may close right after a letter`() async {
            weak var gone: ShellModel?
            do {
                let shell = shell()
                typing("tide", in: shell)
                gone = shell
            }
            await Frame.isOnScreen()
            await Frame.isOnScreen()
            #expect(gone == nil)
        }

        @Test func `every ready engine has its icon`() {
            for engine in SearchEngine.ready { #expect(EngineIcon.image(engine)?.isValid == true, "\(engine.name)") }
        }
    }
}
