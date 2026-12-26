import AppKit
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

/// A letter comes first, and what is looked for because of it comes later, beside the main thread. How long a letter takes
/// depends on the Mac, so these count: searches on the main thread, views built again, and rows of an older text.
extension AppTests {
    @Suite struct TypingTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private var store: BrowserStore { shell.store }
        private var text: InputTextView { window.stage.input.text }

        init() {
            (shell, window) = testWindow()
            shell.ai.set(.all)
        }

        /// Sleeping tabs with names, and one page in view.
        private func open(_ count: Int = 300) async {
            for index in 0..<count {
                store.addSleeping(URL(string: "https://tab\(index).example/")!, title: "Wave report \(index)", asApp: false)
            }
            store.open(URL(string: "https://here.example/")!, from: .keyboard)
            await window.rest()
        }

        private func key(_ character: String, _ code: UInt16 = 200) {
            guard
                let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code)
            else { return }
            window.sendEvent(event)
        }

        /// What it costs to type this, one letter after the other, each in a turn of its own.
        private func type(_ letters: String) async -> (searches: [String: Int], work: WorkCount.Sum) {
            await window.rest()
            WorkCount.start()
            _ = WorkCount.take()
            SearchCount.start()
            for letter in letters {
                key(String(letter))
                await Frame.isOnScreen()
            }
            await window.rest()
            WorkCount.stop()
            return (SearchCount.stop(), WorkCount.take())
        }

        // MARK: Nothing is searched on the main thread

        @Test func `the bar searches beside the main thread, and a letter builds only the bar`() async throws {
            await open()
            shell.openBar(.address, from: .keyboard)
            await window.rest()
            let (searches, work) = await type("report 29")
            #expect(shell.bar.text == "report 29")
            // The window can be at rest before the last search is.
            try await until("its row", sees: { "\(shell.barItems.map(\.title))" }) {
                shell.barItems.contains { $0.title == "Wave report 29" }
            }
            #expect(searches.isEmpty, "\(searches)")
            let others = work.views.filter { !["CommandBarView", "CommandBarRow", "DestinationButton"].contains($0.key) }
            #expect(others.values.allSatisfy { $0 <= 2 }, "\(others)")
        }

        @Test func `the input of a new tab searches beside the main thread, and a letter builds no button again`() async throws {
            await open()
            store.openNewTab(from: .keyboard)
            await window.rest()
            window.makeFirstResponder(text)
            let (searches, work) = await type("report 29")
            #expect(shell.input?.text == "report 29")
            // The window can be at rest before the last search is.
            try await until("its row", sees: { "\(shell.inputRows.map(\.title))" }) {
                shell.inputRows.contains { $0.title == "Wave report 29" }
            }
            #expect(searches.isEmpty, "\(searches)")
            #expect((work.views["InputPills"] ?? 0) <= 2 && (work.views["StartView"] ?? 0) <= 2, "\(work.views)")
        }

        @Test func `the tabs behind an @ are searched beside the main thread`() async throws {
            await open()
            store.openNewTab(from: .keyboard)
            await window.rest()
            window.makeFirstResponder(text)
            let (searches, _) = await type("@tab29")
            #expect(shell.picker.kind == .mention)
            // The window can be at rest before the last search is.
            try await until("its row", sees: { shell.picker.rows.first?.title ?? "" }) {
                shell.picker.rows.first?.title == "Wave report 29"
            }
            #expect(searches.isEmpty, "\(searches)")
        }

        @Test func `the list of tabs is searched beside the main thread`() async throws {
            await open()
            shell.togglePicker(.tabs)
            await window.rest()
            SearchCount.start()
            shell.picker.query = "report 29"
            try await until("its tab", sees: { shell.picker.rows.first?.title ?? "" }) {
                shell.picker.rows.first?.title == "Wave report 29"
            }
            let searches = SearchCount.stop()
            #expect(searches.isEmpty, "\(searches)")
        }

        @Test func `a letter in the search of Settings builds no page, and what it finds follows`() async throws {
            shell.openSettings(.search)
            await window.rest()
            let settings = try #require(shell.settingsTab)
            settings.search()
            // However slow this Mac is, the letters come before that.
            settings.model.patience = .seconds(5)
            await window.rest()
            try #require(window.firstResponder is NSText)
            WorkCount.start()
            _ = WorkCount.take()
            for letter in "ram" {
                key(String(letter))
                await Frame.isOnScreen()
            }
            let work = WorkCount.take()
            WorkCount.stop()
            #expect(settings.model.query == "ram" && settings.model.sought.isEmpty)
            #expect(work.views["SettingsView", default: 0] == 0, "\(work.views)")
            try await until("all pages", sees: { settings.model.reached }) { !settings.model.isSeeking }
            #expect(settings.model.sought == "ram")
            settings.model.query = ""
            #expect(settings.model.sought.isEmpty && !settings.model.isSeeking, "without words its page is there at once")
        }

        // MARK: Keys that come before the rows

        @Test func `Return goes where the text says, also when no row is there yet`() async throws {
            await open(5)
            shell.openBar(.address, from: .keyboard)
            shell.bar.text = "wave"
            try await until("the rows") { shell.barItems.contains { $0.title.hasPrefix("Wave") } }
            shell.bar.text = "https://typed.example/now"
            shell.submitBar(from: .keyboard)
            try await until("the page") { store.activePage?.url == URL(string: "https://typed.example/now") }
        }

        @Test func `an arrow and Return before the rows choose from the new rows, never from the old ones`() async throws {
            await open(30)
            shell.openBar(.address, from: .keyboard)
            shell.bar.text = "report 7"
            try await until("the rows") { shell.barItems.contains { $0.title == "Wave report 7" } }
            shell.bar.text = "report 23"
            // Below the search, which is chosen, and Ask AI.
            shell.pressInBar(.downArrow)
            shell.pressInBar(.downArrow)
            shell.submitBar(from: .keyboard)
            try await until("the tab", sees: { store.tabs.active?.title ?? "" }) { store.tabs.active?.title == "Wave report 23" }
        }

        @Test func `an arrow and Return before the rows work in a new tab too`() async throws {
            await open(30)
            store.openNewTab(from: .keyboard)
            await window.rest()
            window.makeFirstResponder(text)
            text.insertText("report 23", replacementRange: text.selectedRange())
            // Below the search, which is chosen, and Ask AI.
            text.doCommand(by: #selector(NSResponder.moveDown(_:)))
            text.doCommand(by: #selector(NSResponder.moveDown(_:)))
            text.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            try await until("the tab", sees: { store.tabs.active?.title ?? "" }) { store.tabs.active?.title == "Wave report 23" }
        }

        @Test func `the button and the first rows name the search engine, and Tab changes both`() async throws {
            await open(5)
            store.openNewTab(from: .keyboard)
            await window.rest()
            window.makeFirstResponder(text)
            text.insertText("selancar", replacementRange: text.selectedRange())
            let name = shell.space.search.engine.name
            try await until("the rows") { shell.inputRows.count >= 2 && shell.inputKind == .search }
            #expect(shell.inputRows.prefix(2).map(\.title) == ["selancar", "selancar"])
            #expect(shell.inputRows.prefix(2).map(\.detail) == [name, "Ask AI"])
            #expect(shell.returnButton(nil, shell.inputKind, shell.inputTitle).title == "Search with \(name)")
            #expect(shell.inputRows.home(shell.inputKind) == 0)
            let rows = shell.inputRows
            text.doCommand(by: #selector(NSResponder.insertTab(_:)))
            try await until("Ask AI") { shell.inputKind == .ask }
            #expect(shell.inputRows == rows && rows.home(shell.inputKind) == 1, "no row changes its place")
            #expect(shell.returnButton(nil, shell.inputKind, shell.inputTitle).face == .arrow)
        }

        @Test func `Return right after an @ adds the tab and sends nothing`() async throws {
            await open(30)
            shell.toggleAssistant(from: .keyboard)
            await window.rest()
            window.makeFirstResponder(text)
            text.insertText("@tab23", replacementRange: text.selectedRange())
            text.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            try await until("the tab is added", sees: { "\(shell.sharedTabs.map(\.title))" }) {
                shell.sharedTabs.map(\.title) == ["Wave report 23"]
            }
            #expect(shell.chat == nil)
        }

        // MARK: One search at a time

        private func question(_ search: LiveSearch<String, [String]>, _ text: String, _ ran: Ran, wait: Duration = .zero) {
            search.ask(text) {
                {
                    await ran.add(text)
                    try? await Task.sleep(for: wait)
                    return [text]
                }
            }
        }
        private actor Ran {
            var all: [String] = []
            func add(_ text: String) { all.append(text) }
        }

        @Test func `rows for an older text are never shown, and the old ones stay until there are new ones`() async throws {
            let search = LiveSearch<String, [String]>([]), ran = Ran()
            var shown: [[String]] = []
            search.didFind = { shown.append($0) }
            question(search, "a", ran)
            try await until("the first rows") { search.isReady && search.found == ["a"] }
            question(search, "ab", ran, wait: .seconds(30))
            try await until("it searches") { await ran.all.last == "ab" }
            #expect(search.found == ["a"] && !search.isReady)
            question(search, "abc", ran)
            try await until("the last rows") { search.isReady }
            #expect(shown == [["a"], ["abc"]])
        }

        @Test func `many letters in one frame make one search`() async throws {
            let search = LiveSearch<String, [String]>([]), ran = Ran()
            for count in 1...40 { question(search, String(repeating: "a", count: count), ran) }
            try await until("the rows") { search.isReady }
            #expect(await ran.all == [String(repeating: "a", count: 40)])
        }

        @Test func `keys that wait are used in their order, and forgotten with another text`() async throws {
            let search = LiveSearch<String, [String]>([]), ran = Ran()
            var used: [String] = []
            question(search, "a", ran)
            search.whenReady { used.append("for a") }
            question(search, "b", ran)
            search.whenReady { search.whenReady { used.append("one") } }
            search.whenReady { search.whenReady { used.append("two") } }
            try await until("the keys") { search.isReady && !used.isEmpty }
            #expect(used == ["one", "two"])
        }

        // MARK: Input methods

        @Test func `a word that is composed is not taken apart by the search`() async throws {
            await open(5)
            store.openNewTab(from: .keyboard)
            await window.rest()
            window.makeFirstResponder(text)
            for part in ["に", "にほ", "にほん"] {
                text.setMarkedText(
                    part, selectedRange: NSRange(location: part.utf16.count, length: 0), replacementRange: text.markedRange())
                await window.rest()
                #expect(text.hasMarkedText() && text.string == part)
            }
            text.insertText("日本", replacementRange: text.markedRange())
            await window.rest()
            #expect(text.string == "日本" && !text.hasMarkedText() && shell.input?.text == "日本")
        }
    }
}
