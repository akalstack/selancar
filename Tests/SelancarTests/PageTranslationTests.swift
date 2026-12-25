import AppKit
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

extension AppTests {
    /// Translating a page in place, with a pretend translator that turns words around, so nothing depends on this Mac.
    @Suite struct PageTranslationTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let all = Translations.shared

        /// Puts the marks of a sentence in the opposite order, and writes everything large.
        private struct Turning: Translator {
            var losesMarks = false
            func translate(_ texts: [String], each: (Int, String) async -> Void) async throws {
                for (index, text) in texts.enumerated() {
                    var words = text.uppercased().replacing("<A", with: "<a").replacing("</A", with: "</a")
                    if losesMarks { words = words.replacing("</a1>", with: "") }
                    if words.contains("<a2>"), let pieces = MarkedText.read(words, marks: 2) {
                        words = pieces.reversed().map { $0.mark == 0 ? $0.text : "<a\($0.mark)>\($0.text)</a\($0.mark)>" }
                            .joined()
                    }
                    await each(index, words)
                }
            }
        }

        init() {
            (shell, window) = testWindow(engine: WebKitEngine())
            window.setContentSize(CGSize(width: 1100, height: 760))
            all.known = ["en-US"]
            all.change { $0 = TranslationChoices() }
            all.state = { _, _ in .ready }
            all.makeTranslator = { _, _, _ in Turning() }
        }

        private func open(_ name: String) async throws -> PageModel {
            let id = shell.store.open(PretendAI.shared.pages.appending(path: "languages/\(name)"), from: .keyboard)
            try await until("the language is known") { shell.store.models[id]?.page?.language != nil }
            return try #require(shell.store.models[id]?.page)
        }

        private func run(_ script: String, _ page: PageModel) async throws -> String {
            try await #require(page.engine as? any PageActions).run(script, [:]) ?? ""
        }

        @Test func `a page in another language has a mark, and nothing is translated without a click`() async throws {
            let page = try await open("german")
            #expect(page.language == "de" && shell.showsTranslateMark && !shell.isTranslated)
        }

        @Test func `links go where the other language wants them and lead where they led`() async throws {
            let page = try await open("german")
            shell.perform(.translatePage, from: .pointer)
            let second = "return document.getElementById('p1').innerText"
            try await until("the sentence is there") { (try? await run(second, page))?.contains("LAUWARMES WASSER") == true }
            let order =
                "return [...document.getElementById('p1').children].map(e => e.tagName + (e.getAttribute('href') || '')).join()"
            #expect(try await run(order, page) == "A/page/3,B")
            shell.perform(.translatePage, from: .pointer)
            try await until("the original is back") { (try? await run(second, page))?.contains("lauwarmes Wasser") == true }
            #expect(try await run(order, page) == "B,A/page/3")
        }

        @Test func `a sentence that lost its marks is translated in pieces`() async throws {
            all.makeTranslator = { _, _, _ in Turning(losesMarks: true) }
            let page = try await open("german")
            shell.perform(.translatePage, from: .pointer)
            try await until("the link is translated") {
                (try? await run("return document.querySelector('#p1 a').innerText", page)) == "LAUWARMES WASSER"
            }
            #expect(try await run("return document.querySelector('#p1 b').innerText", page) == "500 GRAMM MEHL")
        }

        @Test func `typed text and protected names stay`() async throws {
            let page = try await open("german")
            shell.perform(.translatePage, from: .pointer)
            try await until("it begins") { page.translation?.hasBegun == true }
            #expect(try await run("return document.getElementById('field').value", page) == "Mein eigener Text")
            #expect(try await run("return document.getElementById('name').innerText", page) == "Haus am Meer")
        }

        @Test func `without macOS the text goes nowhere until the person says so`() async throws {
            all.state = { _, _ in .missing }
            all.change { $0.setAlways(true, "de") }
            _ = try await open("german")
            #expect(!shell.isTranslated)
            shell.toggleTranslation()
            await window.rest()
            #expect(!shell.isTranslated)
        }

        @Test func `Never for this site wins over Always`() async throws {
            let page = try await open("german")
            shell.setAlwaysTranslates(true)
            try await until("it begins") { page.translation != nil }
            shell.setNeverTranslatesHere(true)
            #expect(!shell.isTranslated && !shell.showsTranslateMark)
        }
    }
}
