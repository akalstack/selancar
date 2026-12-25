import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

private final class BlockingPretender: BlockingEngine {
    /// "on" or "off", with the sites where it is off.
    var said: [String] = []
    var rules: [String] = []
    /// Sites that may open pages on top of a click.
    var opens: [String] = []
    func setBlocking(isOn: Bool, off: [String], opens: [String]) {
        said.append(([isOn ? "on" : "off"] + off).joined(separator: " "))
        self.opens = opens
    }
    func useBlockingRules(path: String, version: String) { rules.append(version) }
    func blockingVersion() async -> String { rules.last ?? "" }
}

private final class BlockingPage: BlankPage {
    var blocked = 12
    var reloads = 0
    override func blockedCount() -> Int? { blocked }
    override func reload() { reloads += 1 }
    func holds(_ address: String?, isWindow: Bool = true) {
        state.held.append(StoppedPage(url: address.flatMap(URL.init(string:)), isWindow: isWindow))
        delegate?.pageDidHold(self)
    }
}

private final class BlockingBrowser: BrowserEngine {
    let blocker = BlockingPretender()
    var blocking: (any BlockingEngine)? { blocker }
    func makePage() -> any PageEngine { BlockingPage() }
    func clearData(since time: Date?) async {}
    func clearData(ofSite site: String) async {}
}

extension AppTests {
    /// Ads and trackers: who turns it off, where, and for how long. What is blocked is in the engine check, part `blocking`,
    /// and the lists are in core/src/blocking.rs.
    @Suite struct BlockingTests {
        private let folder = FileManager.default.temporaryDirectory.appending(path: "blocking-\(UUID().uuidString)")
        private var file: URL { folder.appending(path: "blocking.json") }
        private let engine = BlockingPretender()
        private let lists = BlockLists()
        private let news = URL(string: "https://news.example/today")!

        init() {
            Preferences.useScratch()
            _ = NSApplication.shared
            lists.make = { _ in nil }
        }

        private func blocking(isPrivate: Bool = false) -> Blocking {
            Blocking(engine: engine, file: file, isPrivate: isPrivate, lists: lists)
        }

        @Test func `it is on from the start, and a site stays off after a restart`() {
            defer { try? FileManager.default.removeItem(at: folder) }
            let first = blocking()
            #expect(first.isOn && engine.said == ["on"])
            first.set(false, on: news)
            #expect(engine.said.last == "on news.example")
            engine.said = []
            #expect(blocking().choice.blocks(on: news) == false)
            #expect(engine.said == ["on news.example"], "the engine hears it before the first page")
        }

        @Test func `a private window always blocks, and leaves nothing behind`() {
            defer { try? FileManager.default.removeItem(at: folder) }
            blocking().set(false)
            let hidden = blocking().ofPrivateWindow(engine)
            #expect(engine.said.last == "on")
            hidden.set(false)
            #expect(hidden.isOn, "there is no switch for it")
            hidden.set(false, on: news)
            #expect(engine.said.last == "on news.example")
            #expect(blocking().choice == BlockingChoice(isOn: false), "nothing of it is in the file")
        }

        @Test func `private windows of a profile share their sites, and the last one takes them along`() {
            let profile = Blocking(engine: engine, file: nil, isPrivate: false, lists: lists)
            var first: Blocking? = profile.ofPrivateWindow(engine), second: Blocking? = profile.ofPrivateWindow(engine)
            first?.set(false, on: news)
            #expect(second?.choice.blocks(on: news) == false && second === first)
            #expect(profile.choice == BlockingChoice(), "nothing of it gets into the profile")
            (first, second) = (nil, nil)
            #expect(profile.ofPrivateWindow(engine).choice == BlockingChoice())
        }

        @Test func `rules that were never finished get another name, and finished ones are not made again`() async throws {
            let rules = BlockingRules(path: "/lists", version: UUID().uuidString, count: 3)
            for expected in [rules.version, rules.version + "-1", rules.version + "-2"] {
                // As after a new start.
                let lists = BlockLists(), engine = BlockingPretender()
                lists.make = { _ in rules }
                let blocking = Blocking(engine: engine, file: nil, isPrivate: false, lists: lists)
                try await until("the rules") { !engine.rules.isEmpty }
                #expect(engine.rules == [expected] && blocking.isOn)
                lists.stop()
            }
            let lists = BlockLists(), engine = BlockingPretender()
            engine.rules = [rules.version + "-2"]
            lists.make = { _ in rules }
            let blocking = Blocking(engine: engine, file: nil, isPrivate: false, lists: lists)
            for _ in 0..<20 { await Task.yield() }
            #expect(engine.rules.count == 1 && blocking.isOn)
            lists.stop()
        }

        @Test func `a broken file is like none`() throws {
            defer { try? FileManager.default.removeItem(at: folder) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("{".utf8).write(to: file)
            #expect(blocking().choice == BlockingChoice())
        }

        @Test func `the engine gets the lists once, and newer ones only when somebody wants them`() async throws {
            let asked = Asked()
            lists.mayFetch = true
            lists.pause = .milliseconds(5)
            lists.make = { renews in
                await asked.add(renews)
                return BlockingRules(path: "/lists", version: renews ? "two" : "one", count: 3)
            }
            let ann = blocking()
            try await until("newer lists") { engine.rules.count == 2 }
            #expect(engine.rules == ["one", "two"])
            ann.set(false)
            try await Task.sleep(for: .milliseconds(30))
            let count = await asked.renewals
            try await Task.sleep(for: .milliseconds(60))
            #expect(await asked.renewals == count, "nobody blocks, so nothing is fetched")
            #expect(engine.rules.count == 2, "the same lists are not given twice")
            lists.stop()
        }

        private actor Asked {
            private(set) var renewals = 0
            func add(_ renews: Bool) { renewals += renews ? 1 : 0 }
        }

        @Test func `the site panel says how many, and the switch there loads the page again`() async throws {
            let browser = BlockingBrowser()
            let (shell, window) = testWindow(engine: browser)
            shell.store.open(news, from: .keyboard)
            await window.rest()
            let page = try #require(shell.store.activePage?.engine as? BlockingPage)
            shell.toggleSitePanel(from: .keyboard)
            #expect(shell.sitePanel.blocked == 12 && shell.blocksAdsOnSite)
            #expect(shell.sitePanel.marked == .blocking)
            #expect(shell.pressInSitePanel(.space))
            #expect(!shell.blocksAdsOnSite && page.reloads == 1 && !shell.sitePanel.isOpen)
            #expect(browser.blocker.said.last == "on news.example")

            shell.space.blocking.set(false)
            shell.toggleSitePanel(from: .keyboard)
            #expect(shell.sitePanel.blocked == nil, "no switch for a site when it is off for all")
        }

        // MARK: One click does one thing. What counts as a trick is in the engine check, part `clicks`.

        private func heldWindow() async throws -> (ShellModel, BlockingPage, BlockingBrowser, NSWindow) {
            let browser = BlockingBrowser()
            let (shell, window) = testWindow(engine: browser)
            shell.store.open(news, from: .keyboard)
            await window.rest()
            return (shell, try #require(shell.store.activePage?.engine as? BlockingPage), browser, window)
        }

        @Test func `a line says what was held back, and Open opens it beside the page`() async throws {
            let (shell, page, _, window) = try await heldWindow()
            let before = shell.store.tabs.tabs.count
            page.holds("https://www.boats.example/win")
            let notice = try #require(shell.notice)
            #expect(notice.text == "Stopped a page from opening: boats.example" && notice.action?.title == "Open")
            #expect(notice.other?.title == "Always Allow on This Site")
            #expect(shell.store.tabs.tabs.count == before, "nothing opens by itself")
            notice.action?.run()
            await window.rest()
            #expect(shell.store.activePage?.url?.host() == "www.boats.example" && shell.store.tabs.tabs.count == before + 1)
            #expect(shell.notice == nil)
        }

        @Test func `what the page itself wanted opens in its place`() async throws {
            let (shell, page, _, _) = try await heldWindow()
            let before = shell.store.tabs.tabs.count
            page.holds("https://boats.example/win", isWindow: false)
            shell.notice?.action?.run()
            try await until("the page goes there") { shell.store.activePage?.url?.host() == "boats.example" }
            #expect(shell.store.tabs.tabs.count == before)
        }

        @Test func `several are one line with a number, and all of them are in the menu of the site`() async throws {
            let (shell, page, _, _) = try await heldWindow()
            page.holds("https://boats.example/")
            page.holds(nil)
            page.holds("https://cars.example/")
            #expect(shell.notice?.text == "Stopped 3 pages from opening" && shell.notice?.action?.title == "Show")
            shell.notice?.action?.run()
            #expect(shell.sitePanel.isOpen && shell.notice == nil)
            #expect(shell.sitePanel.held.map(\.shownName) == ["cars.example", "An empty window", "boats.example"])
            #expect(
                shell.sitePanel.all == [.blocking, .held(0), .held(2), .opens, .data], "an empty window has nothing to press")
        }

        @Test func `an empty window can only be allowed, not opened`() async throws {
            let (shell, page, browser, _) = try await heldWindow()
            page.holds(nil)
            #expect(shell.notice?.action?.title == "Always Allow on This Site" && shell.notice?.other == nil)
            shell.notice?.action?.run()
            #expect(browser.blocker.opens == ["news.example"])
        }

        @Test func `a page that is not in view says nothing, and its menu still knows`() async throws {
            let (shell, page, _, window) = try await heldWindow()
            let tab = try #require(shell.store.activeID)
            shell.store.open(try #require(URL(string: "https://calm.example")), from: .keyboard)
            await window.rest()
            page.holds("https://boats.example/")
            #expect(shell.notice == nil)
            shell.store.select(tab, from: .keyboard)
            shell.toggleSitePanel(from: .keyboard)
            #expect(shell.sitePanel.held.count == 1)
        }

        @Test func `the choice for a site is kept, counts for no other one, and its menu takes it back`() async throws {
            defer { try? FileManager.default.removeItem(at: folder) }
            blocking().setOpens(true, on: news)
            #expect(engine.opens == ["news.example"] && blocking().choice.opens(on: news) == true)
            #expect(blocking().choice.opens(on: try #require(URL(string: "https://boats.example"))) == false)

            let (shell, _, browser, _) = try await heldWindow()
            shell.space.blocking.setOpens(true, on: news)
            shell.toggleSitePanel(from: .keyboard)
            #expect(shell.sitePanel.all == [.blocking, .opens, .data])
            #expect(shell.pressInSitePanel(.downArrow) && shell.pressInSitePanel(.space))
            #expect(browser.blocker.opens.isEmpty && !shell.opensPagesOnSite)
        }
    }
}
