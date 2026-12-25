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
    func setBlocking(isOn: Bool, off: [String]) { said.append(([isOn ? "on" : "off"] + off).joined(separator: " ")) }
    func useBlockingRules(path: String, version: String) { rules.append(version) }
    func blockingVersion() async -> String { rules.last ?? "" }
}

private final class BlockingPage: BlankPage {
    var blocked = 12
    var reloads = 0
    override func blockedCount() -> Int? { blocked }
    override func reload() { reloads += 1 }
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
    }
}
