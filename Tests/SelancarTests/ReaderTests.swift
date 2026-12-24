import AppKit
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

extension AppTests {
    /// The reader view on real pages, all of them made up.
    @Suite struct ReaderTests {
        private let shell: ShellModel
        private let window: BrowserWindow

        init() {
            (shell, window) = testWindow(engine: WebKitEngine())
            window.setContentSize(CGSize(width: 1100, height: 760))
        }

        private struct Names: Decodable {
            var articles: [String: [Int]]
            var others: [String]
        }

        private func names() async throws -> Names {
            let (data, _) = try await URLSession.shared.data(from: PretendAI.shared.pages.appending(path: "articles/names"))
            return try JSONDecoder().decode(Names.self, from: data)
        }

        private func open(_ name: String) async throws -> (TabID, PageModel) {
            let id = shell.store.open(PretendAI.shared.pages.appending(path: "articles/\(name)"), from: .keyboard)
            try await until("\(name) is there") {
                shell.store.models[id]?.page?.engine.state.isLoading == false && shell.store.tabs[id]?.title.isEmpty == false
            }
            return (id, try #require(shell.store.models[id]?.page))
        }

        private func run(_ script: String, _ page: PageModel) async throws -> String {
            try await #require(page.engine as? any PageActions).run(script, [:]) ?? ""
        }

        @Test func `the reader keeps every sentence and picture of an article and nothing around it`() async throws {
            let names = try await names()
            #expect(names.articles.count >= 20)
            for (name, counts) in names.articles.sorted(by: { $0.key < $1.key }) {
                let (id, page) = try await open(name)
                #expect(try await run(ReaderScript.glance, page) == "yes", "\(name)")
                let said = try await run(ReaderScript.take, page)
                let article = try #require(PageReader.decode(ReaderScript.Article.self, said), "\(name)")
                for number in 1...counts[0] where !article.html.contains("[k\(number)]") {
                    Issue.record("\(name): sentence \(number) is missing")
                }
                for number in stride(from: 1, through: counts[1], by: 1) where !article.html.contains("keep-\(number).svg") {
                    Issue.record("\(name): picture \(number) is missing")
                }
                #expect(!article.html.contains("[x]"), "\(name)")
                #expect(!article.title.isEmpty, "\(name)")
                shell.store.close(id, from: .keyboard)
            }
        }

        @Test func `shops, lists, mail and short pages are no articles`() async throws {
            for name in try await names().others {
                let (id, page) = try await open(name)
                let glance = try await run(ReaderScript.glance, page)
                let found = glance.isEmpty ? "" : try await run(ReaderScript.take, page)
                #expect(found.isEmpty, "\(name)")
                shell.store.close(id, from: .keyboard)
            }
        }

        @Test func `an article opens in the same tab, and going back finds the page as it was`() async throws {
            let (id, page) = try await open("plain")
            let alive = "return String(document.documentElement.scrollTop) + ' ' + document.body.dataset.mark"
            _ = try await run("scrollTo(0, 300); document.body.dataset.mark = 'here'; return ''", page)
            let before = try await run(alive, page)
            #expect(await shell.store.openReader(id))
            #expect(shell.isReading)
            #expect(shell.store.activePage?.url == page.url && shell.store.tabs[id]?.url == page.url)
            #expect(shell.canGoBack)
            shell.perform(.back, from: .keyboard)
            #expect(!shell.isReading && shell.store.activePage === page)
            #expect(try await run(alive, page) == before)
        }

        @Test func `nothing of the page runs in the reader`() async throws {
            let (id, _) = try await open("hostile")
            #expect(await shell.store.openReader(id))
            let reader = try #require(shell.store.activePage)
            let found = try await run(
                """
                const all = [...document.querySelectorAll('main *')];
                return JSON.stringify([
                  document.querySelectorAll('script, form, input, button, iframe').length,
                  all.filter(e => [...e.attributes].some(a => a.name.startsWith('on') || /^javascript:/i.test(a.value))).length,
                ]);
                """, reader)
            #expect(found == "[0,0]")
        }

        @Test func `a page that goes elsewhere takes the reader away`() async throws {
            let (id, _) = try await open("plain")
            #expect(await shell.store.openReader(id))
            shell.store.load(PretendAI.shared.pages.appending(path: "page/2"), in: id)
            #expect(!shell.isReading)
            try await until("the next page") { shell.store.tabs[id]?.url?.lastPathComponent == "2" }
        }
    }
}
