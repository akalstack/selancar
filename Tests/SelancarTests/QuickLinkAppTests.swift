import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// What Return and AI do with Quick Links, and what a private window leaves behind.
extension AppTests {
    @Suite struct QuickLinkAppTests {
        private let page = URL(string: "https://example.atlassian.net/browse/PROJ-120")!

        private func shell() -> ShellModel {
            let motion = MotionSettings()
            return ShellModel(store: BrowserStore(engine: BlankEngine(), motion: motion), motion: motion)
        }

        private func learn(_ links: QuickLinks) {
            links.arrived(page, title: "[PROJ-120] Tides - Jira", in: TabID(), isNew: true, besides: .duckDuckGo)
        }

        @Test func `a code goes to its page and not to the search engine`() {
            let shell = shell()
            #expect(shell.destinations(for: "PROJ-300").first?.kind == .search)
            learn(shell.space.quickLinks)
            let first = shell.destinations(for: "PROJ-300").first
            #expect(first?.title == "Open PROJ-300 · Jira" && first?.kind == .open)
        }

        @Test func `a private window knows them and learns nothing`() {
            let links = QuickLinks()
            learn(links)
            let hidden = QuickLinks(copying: links)
            #expect(hidden.book.matches("PROJ-1").count == 1)
            let before = hidden.book
            hidden.arrived(
                URL(string: "https://b.example/t/WAVE-1")!, title: "WAVE-1", in: TabID(), isNew: true, besides: .duckDuckGo)
            for number in 1...4 { hidden.wasTyped(URL(string: "https://b.example/orders/\(number)")!, in: TabID()) }
            #expect(hidden.book == before && links.book == before)
        }

        @Test func `a page that wants a sign-in still teaches what was typed`() {
            let links = QuickLinks(), tab = TabID()
            links.wasTyped(page, in: tab)
            links.arrived(URL(string: "https://id.example/login")!, title: "Sign in", in: tab, isNew: true, besides: .duckDuckGo)
            #expect(links.book.matches("PROJ-1").first?.isSure == true)
        }

        @Test func `clicked links make no suggestion, typed ones do`() {
            let links = QuickLinks(), orders = (1...4).map { URL(string: "https://a.example/orders/\($0)")! }
            for url in orders { links.arrived(url, title: "Order", in: TabID(), isNew: true, besides: .duckDuckGo) }
            #expect(links.book.suggestion() == nil)
            for url in orders { links.wasTyped(url, in: TabID()) }
            #expect(links.book.suggestion()?.word == "order")
        }

        @Test(arguments: [
            (#"{"parts": ["5734"], "name": "Orders", "word": "order"}"#, true),
            (#"Here: {"parts": ["5734"], "name": "Orders", "word": "order"} done"#, true),
            (#"{"parts": ["orders"], "name": "Orders", "word": "order"}"#, false),
            (#"{"parts": ["9999"], "name": "Orders", "word": "order"}"#, false),
            (#"{"parts": ["5734"], "name": "", "word": "order"}"#, false), ("I cannot say.", false),
        ]) func `an answer of AI counts only when it leads to exactly these addresses`(answer: String, isGood: Bool) {
            let urls = ["https://a.example/orders/5734", "https://a.example/orders/5735"].map { URL(string: $0)! }
            #expect((QuickLinks.read(answer, for: urls) != nil) == isGood)
        }
    }
}
