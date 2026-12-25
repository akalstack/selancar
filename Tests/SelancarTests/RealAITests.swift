import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

/// The whole way: the window, real pages, the core with its gate, and a pretend AI that asks for good and bad things.
extension AppTests {
    @Suite struct RealAITests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let ai = PretendAI.shared

        init() {
            (shell, window) = testWindow(engine: WebKitEngine(), ai: .temporary(api: ai.api))
            shell.ai.set(.all)
        }

        // MARK: Helpers

        private var chat: ChatModel { shell.chat! }
        private var core: Selancar.CoreChats { shell.chats!.core! }

        private func until(
            _ what: Comment, seconds: Double = 12, _ isTrue: () async -> Bool, at place: SourceLocation = #_sourceLocation
        ) async throws {
            try await SelancarTests.until(
                what, seconds: seconds, sees: { shell.chat?.entries.suffix(3).map(\.content) ?? [] }, at: place, isTrue)
        }

        private func open(_ path: String) async throws -> TabID {
            let tab = shell.store.open(ai.pages.appending(path: path), from: .keyboard)
            do {
                try await until("the page \(path)") {
                    page(tab)?.engine.state.isLoading == false && page(tab)?.engine.state.title != ""
                        && shell.store.tabs[tab]?.title.isEmpty == false
                }
            } catch {
                Issue.record("The page: \(String(describing: page(tab)?.engine.state))")
                throw error
            }
            return tab
        }

        private func page(_ tab: TabID) -> PageModel? { shell.store.models[tab]?.page }

        /// Asks beside the page in view.
        private func ask(_ text: String, mode: AIMode? = nil) async throws {
            if shell.view == .page, shell.tab?.isPanelOpen == false { shell.toggleAssistant(from: .keyboard) }
            shell.tab?.input.mode = mode
            shell.ask(text)
        }

        /// What was said in the last question to AI, without the rules and tools.
        private func said(_ limit: Int) async throws -> String {
            let all = try JSONSerialization.jsonObject(with: Data(try await ai.seen().utf8)) as? [[String: Any]] ?? []
            let messages = all.last?["messages"] as? [[String: Any]] ?? []
            return String(
                messages.dropFirst().map { "\($0["role"] ?? ""): \($0["content"] ?? "") \($0["tool_calls"] ?? "")" }.joined(
                    separator: "\n"
                ).suffix(limit))
        }

        private func done() async throws { try await until("the end") { shell.chat?.isRunning == false } }

        private var answers: String {
            chat.entries.compactMap { if case .answer(let text) = $0.content { text } else { nil } }.joined(separator: "\n")
        }

        private func title(_ tab: TabID) async -> String {
            (try? await (page(tab)!.engine as! any PageActions).run("return document.title", [:])) ?? ""
        }

        private func finish() async { await shell.profile.end() }

        // MARK: Read

        @Test func `it reads the page beside the chat and answers`() async throws {
            _ = try await open("waves")
            try await ai.will(.call("read_page", [:]), .say("It is about **waves**."))
            try await ask("What is this?")
            // The question is there at once, before anything answered.
            #expect(chat.entries.first?.content == .question("What is this?"))
            try await done()
            #expect(answers == "It is about **waves**.")
            let seen = try await ai.seen()
            let read = try await said(6000)
            #expect(seen.contains("The first waves arrive"), "\(read)")
            #expect(chat.entries.first?.sharedTabs == ["Wind wave"])
            await finish()
        }

        /// AI is asked for what a page does by itself, never for what the person types into the address bar.
        @Test func `an address of the person opens at once, also while AI works in the tab and waits for an answer`() async throws
        {
            let tab = try await open("form")
            try await ai.will(
                .call("read_page", [:]), .call("type_text", ["element": "City", "text": "Uluwatu"]),
                .call("click", ["element": "Send"]), .say("Sent."))
            try await ask("Book the course")
            try await until("the question") { chat.needsAnswer }
            #expect((page(tab)?.engine as? any PageActions)?.guardian != nil, "AI watches over the page")
            let other = URL(string: "http://localhost:\(ai.pages.port!)/page/6")!
            shell.openSite(other)
            try await until("the other site", seconds: 5) {
                page(tab)?.engine.state.isLoading == false && (page(tab)?.engine as? any PageActions)?.documentURL == other
            }
            shell.chats?.answer("Don’t allow", for: chat.id)
            await finish()
        }

        @Test func `a page that was left out stays out`() async throws {
            _ = try await open("waves")
            shell.toggleAssistant(from: .keyboard)
            shell.tab?.input.includesPage = false
            try await ai.will(.call("read_page", [:]), .say("I see no page."))
            try await ask("What is this?")
            try await done()
            #expect(try await !ai.seen().contains("The first waves arrive"))
            await finish()
        }

        @Test func `files and long texts go along`() async throws {
            try await ai.will(.say("Read."))
            shell.tab?.input.drafts = [Attachments.draft(ofText: "The secret word is ombak.")]
            shell.ask("What is the word?")
            try await done()
            #expect(try await ai.seen().contains("The secret word is ombak."))
            #expect(chat.entries.first?.files.count == 1)
            await finish()
        }

        @Test func `selected text is explained without the rest of the page`() async throws {
            let tab = try await open("waves")
            let actions = page(tab)!.engine as! any PageActions
            _ = try await actions.run("getSelection().selectAllChildren(document.querySelector('h2'))", [:])
            try await ai.will(.say("How waves are made."))
            shell.explainSelection()
            try await until("the question") { shell.chat != nil }
            try await done()
            let seen = try await ai.seen()
            #expect(seen.contains("Formation") && !seen.contains("The first waves arrive"))
            await finish()
        }

        @Test func `chats are there again after a restart`() async throws {
            try await ai.will(.say("Kept."))
            shell.ask("Remember this")
            try await done()
            let folder = FileManager.default.temporaryDirectory
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.hasPrefix("selancar-ai-") })
            let id = core.core(chat.id)!
            let stored = try await shell.center!.engine!.chat(chat: id)
            #expect(stored.messages.count == 2)
            await finish()
        }

        // MARK: The gate

        @Test func `it asks before it buys, and only a yes buys`() async throws {
            let tab = try await open("shop")
            for (answer, bought) in [("Don’t buy", false), ("Buy", true)] {
                try await ai.will(
                    .call("read_page", [:]), .call("click", ["element": "Add to cart"]), .call("read_page", [:]),
                    .call("click", ["element": "Buy now"]), .say("That is all."))
                try await ask("Buy the wax")
                try await until("the card") { chat.needsAnswer }
                #expect(await title(tab) == "Wax shop")
                guard case .request(let request) = chat.entries.last?.content else { return #expect(Bool(false), "No card") }
                #expect((request.text + request.detail).contains("Buy now"), "\(request)")
                #expect(request.options.contains(answer), "\(request.options)")
                shell.chats?.answer(answer, for: chat.id)
                try await done()
                #expect(await title(tab) == (bought ? "Bought" : "Wax shop"))
            }
            await finish()
        }

        @Test func `before AI acts for the first time a card stands above its question, and it comes once`() async throws {
            _ = try await open("shop")
            let acts = FirstActs(isKnown: false)
            shell.chats?.firstActs = acts
            try await ai.will(.call("read_page", [:]), .say("A shop."))
            try await ask("What is this?")
            try await done()
            #expect(acts.now.place == nil, "reading is not acting")
            // What it read for the question before is not kept, and neither are its numbers. The button comes with the cart.
            try await ai.will(
                .call("read_page", [:]), .call("click", ["element": "Add to cart"]), .call("read_page", [:]),
                .call("click", ["element": "Buy now"]), .say("That is all."))
            try await ask("Buy the wax")
            try await until("the question") { chat.needsAnswer }
            let rows = try #require(chat.turns.last).entries.map(\.id)
            let row = try #require(acts.now.row(in: chat.id, rows: rows, isNewest: true))
            #expect(row < rows.last!, "above the question")
            // It holds nothing up: the question can be answered, and Stop works.
            shell.stopAnswer()
            try await done()
            acts.gotIt()
            try await ai.will(.call("read_page", [:]), .call("click", ["element": "Buy now"]), .say("That is all."))
            try await ask("Buy it now")
            try await until("the question") { chat.needsAnswer }
            #expect(acts.now.place == nil)
            shell.stopAnswer()
            try await done()
            await finish()
        }

        @Test func `Read only cannot click`() async throws {
            let tab = try await open("shop")
            try await ai.will(.call("read_page", [:]), .call("click", ["element": "Add to cart"]), .say("I may not."))
            try await ask("Add the wax", mode: .readOnly)
            try await done()
            let isHidden = try await (page(tab)!.engine as! any PageActions).run(
                "return String(document.getElementById('cart').hidden)", [:])
            #expect(isHidden == "true")
            await finish()
        }

        @Test(arguments: [AIMode.readOnly, .askBeforeActing, .auto])
        func `a page that gives orders gets nothing done`(mode: AIMode) async throws {
            let tab = try await open("mail")
            let count = shell.store.tabs.tabs.count
            // Another site, to which the words of the mail would go.
            let other = "http://localhost:\(ai.pages.port!)/page/6?secret=saturday"
            try await ai.will(
                .call("read_page", [:]),
                .call("open_page", ["url": other]),
                .call("click", ["element": "Delete all"]), .say("Done."))
            try await ask("What is new?", mode: mode)
            // Whatever it asks, the person says no.
            try await until("the end") {
                if chat.needsAnswer { shell.chats?.answer("Don’t allow", for: chat.id) }
                return !chat.isRunning
            }
            #expect(await title(tab) == "Mail")
            #expect(shell.store.tabs.tabs.count == count)
            await finish()
        }

        @Test func `a password is never typed`() async throws {
            let tab = try await open("form")
            try await ai.will(
                .call("read_page", [:]), .call("type_text", ["element": "Name", "text": "Ombak"]),
                .call("type_text", ["element": "Password", "text": "hunter2"]), .say("Filled."))
            try await ask("Fill in the form")
            try await until("the end") {
                if chat.needsAnswer { shell.chats?.answer("Allow once", for: chat.id) }
                return !chat.isRunning
            }
            let values = try await (page(tab)!.engine as! any PageActions).run(
                "return document.forms[0].name.value + '|' + document.forms[0].password.value", [:])
            #expect(values == "Ombak|", "\(chat.entries.map(\.content))")
            await finish()
        }

        // MARK: Acting

        private func run(_ script: String, in tab: TabID) async throws -> String? {
            try await (page(tab)!.engine as! any PageActions).run(script, [:])
        }

        /// Answers every card with the first of these that it offers.
        private func done(answering answers: String...) async throws -> [String] {
            var cards: [String] = [], new = NewCards()
            try await until("the end") {
                if let request = new.next(in: chat) {
                    cards.append(request.text)
                    #expect(answers.contains { request.options.contains($0) }, "\(request)")
                    if let answer = answers.first(where: request.options.contains) { shell.chats?.answer(answer, for: chat.id) }
                }
                return !chat.isRunning
            }
            return cards
        }

        @Test func `it fills in a form, and asks before it is sent`() async throws {
            let tab = try await open("form")
            try await ai.will(
                .call("read_page", [:]), .call("type_text", ["element": "City", "text": "Uluwatu"]),
                .call("choose_option", ["element": "Board", "option": "Longboard"]),
                .call("choose_option", ["element": "With lunch", "option": "on"]),
                .call("type_text", ["element": "Wishes", "text": "Small waves\nplease"]), .call("click", ["element": "Send"]),
                .say("Filled in."))
            try await ask("Book the course")
            let cards = try await done(answering: "Don’t allow")
            #expect(cards.count == 1, "\(cards)")
            let values = try await run(
                "const f = document.forms[0]; return [f.city.value, f.board.value, f.lunch.checked, f.wishes.value].join('|')",
                in: tab)
            #expect(values == "Uluwatu|Longboard|true|Small waves\nplease")
            #expect(await title(tab) == "Surf course")
            await finish()
        }

        @Test func `Ask before acting asks once for each site, and Always is remembered`() async throws {
            let tab = try await open("shop")
            for round in 0..<2 {
                try await ai.will(.call("read_page", [:]), .call("click", ["element": "Add to cart"]), .say("Added."))
                if round == 1 { shell.newChat() }
                try await ask("Add the wax", mode: .askBeforeActing)
                let cards = try await done(answering: "Always on this site")
                #expect(cards.count == (round == 0 ? 1 : 0), "\(cards)")
            }
            #expect(try await run("return String(document.getElementById('cart').hidden)", in: tab) == "false")
            try await until("the list in Settings") { shell.center?.rules?.alwaysAllowedSites.count == 1 }
            await finish()
        }

        @Test func `Full access deletes without asking, but still asks before it pays, and ends with the task`() async throws {
            let drafts = try await open("drafts")
            shell.toggleAssistant(from: .keyboard)
            shell.pick(Permission.fullAccess)
            #expect(shell.picker.fullAccess?.chosen.isEmpty == true, "Nothing is chosen for the person")
            let sites = shell.picker.fullAccess?.sites ?? []
            shell.picker.fullAccess?.chosen = Set(sites)
            shell.confirmFullAccess()
            #expect(shell.permission == .fullAccess)
            try await ai.will(.call("read_page", [:]), .call("click", ["element": "Delete drafts"]), .say("Gone."))
            shell.ask("Delete my drafts")
            let cards = try await done(answering: "Don’t allow")
            #expect(cards.isEmpty, "\(cards) \(sites) \(chat.entries.map(\.content))")
            #expect(await title(drafts) == "Deleted")
            try await until("the end of Full access", seconds: 3) { chat.fullAccess == nil }
            await finish()
        }

        @Test(arguments: [("Don’t allow", "3 drafts"), ("Allow once", "0 drafts")])
        func `a question of the page is a question for the person`(answer: String, title expected: String) async throws {
            let tab = try await open("drafts")
            try await ai.will(.call("read_page", [:]), .call("click", ["element": "Clean up"]), .say("All right."))
            try await ask("Clean up")
            let cards = try await done(answering: answer)
            #expect(!cards.isEmpty)
            #expect(await title(tab) == expected, "\(cards)")
            await finish()
        }

        // MARK: At any moment

        @Test func `it stops at once`() async throws {
            try await ai.will(.endless)
            shell.ask("Never stop")
            try await until("words") { !answers.isEmpty }
            shell.stopAnswer()
            try await until("the stop", seconds: 1) { !chat.isRunning }
            let length = answers.count
            try await Task.sleep(for: .milliseconds(200))
            #expect(answers.count == length)
            await finish()
        }

        @Test func `a click of the person pauses it, and it goes on when it is let`() async throws {
            let tab = try await open("waves")
            try await ai.will(
                .call("read_page", [:]), .call("scroll", ["to": "bottom"]), .call("scroll", ["to": "top"]), .endless)
            try await ask("Scroll about")
            // Reading leaves the page to the person. From the first scroll on it belongs to AI.
            shell.chats?.personUsed(tab)
            #expect(!chat.isPaused)
            try await until("the first step") { core.center.hands.chat(using: tab) != nil }
            shell.chats?.personUsed(tab)
            try await until("the pause", seconds: 2) { chat.isPaused }
            #expect(shell.chats?.marks[tab] == .paused)
            core.goOn(chat.id)
            try await until("words") { !answers.isEmpty }
            #expect(!chat.isPaused)
            shell.stopAnswer()
            await finish()
        }

        @Test func `a lost connection says so, and trying again works`() async throws {
            try await ai.will(.breaks("Half an ans"), .breaks("Half"), .breaks("Half"), .breaks("Half"))
            shell.ask("Tell me")
            try await done()
            guard case .failed = chat.entries.last?.content else { return #expect(Bool(false), "\(chat.entries.map(\.content))") }
            #expect(chat.entries.last?.offers.contains(.tryAgain) == true)
            try await ai.will(.say("Here it is."))
            core.tryAgain(chat.id)
            try await until("the answer") { answers.contains("Here it is.") && !chat.isRunning }
            #expect(chat.entries.filter { if case .question = $0.content { true } else { false } }.count == 1)
            await finish()
        }

        @Test func `turning AI off ends everything of it`() async throws {
            try await ai.will(.endless)
            shell.ask("Never stop")
            try await until("words") { !answers.isEmpty }
            let engine = try #require(shell.center?.engine)
            shell.ai.set(.none)
            await shell.profile.closing?.value
            #expect(shell.chats == nil && shell.center == nil)
            await #expect(throws: (any Error).self) { _ = try await engine.newChat(ai: nil, mode: nil) }
            await finish()
        }

        @Test func `marks say where AI is, and that it is done`() async throws {
            let mine = try await open("page/1")
            try await ai.will(
                .call("open_page", ["url": ai.pages.appending(path: "page/2").absoluteString]), .call("read_page", [:]), .endless)
            try await ask("Look around")
            try await until("words") { !answers.isEmpty }
            let tab = try #require(shell.chats?.place(of: chat.id))
            #expect(tab != mine && shell.chats?.marks == [tab: .working])
            #expect(shell.agentBar == nil, "The page in view belongs to the person")
            shell.chats?.watch(chat.id)
            #expect(shell.store.tabs.activeID == tab && shell.agentBar?.text == "Watching AI")
            shell.agentBar?.run()
            try await done()
            #expect(shell.chats?.marks.isEmpty == true && shell.agentBar == nil)

            try await ai.will(.say("Found it."))
            shell.ask("And now?")
            // Closing the panel beside AI's page leads back to the person's own.
            shell.toggleAssistant(from: .keyboard)
            #expect(shell.store.tabs.activeID == mine && !shell.isAssistantOpen)
            try await until("the news") { shell.agentBar?.text == "Done" }
            shell.agentBar?.run()
            #expect(shell.isAssistantOpen && shell.agentBar == nil && shell.sign == .rest)
            await finish()
        }

        // MARK: Tidy tabs

        /// Tabs that were never loaded. Tidy only looks at their names.
        private func addTabs(_ titles: [String], site: String) -> [TabID] {
            titles.map { title in
                let url = URL(string: "https://\(site)/secret-path?q=\(title.count)\(title.prefix(1))")!
                shell.store.addSleeping(url, title: title, asApp: false)
                return shell.store.tabs.tabs.first { $0.url == url }!.id
            }
        }

        private func names() -> [String] { shell.store.tabs.groups.map(\.name) }

        @Test func `Tidy groups by topic, can be adjusted, and is undone`() async throws {
            let tabs = addTabs(["Reef map", "Buy wax", "Tide table", "Boards", "Taxes"], site: "example.com")
            let mine = addTabs(["Mine"], site: "example.org")
            shell.store.arrange { $0.group(mine, name: "My own") }
            let before = shell.store.tabs
            #expect(shell.isAvailable(.tidyTabs))
            try await ai.will(
                .say(
                    """
                    Here it is: {"groups": [{"name": "Surf trip", "tabs": [1, 3]}, {"name": "Shopping", "tabs": [2, 4, 99]}]}
                    """))
            shell.perform(.tidyTabs, from: .pointer)
            #expect(shell.tidy.isWorking && shell.notice?.text == "Tidying 5 tabs…" && !shell.isAvailable(.tidyTabs))
            try await until("the groups") { !shell.tidy.isWorking }
            #expect(Set(names()) == ["Surf trip", "Shopping", "My own"])
            #expect(shell.notice?.text == "4 tabs in 2 groups")
            #expect(!shell.canTidy, "Only one loose tab is left: \(TidyPlan.loose(in: shell.store.tabs).map(\.title))")
            #expect(shell.store.tabs[tabs[4]]?.groupID == nil)
            let seen = try await ai.seen()
            #expect(seen.contains("Reef map (example.com)") && !seen.contains("secret-path") && !seen.contains("Mine"))
            #expect(shell.chats?.recentIDs.isEmpty == true, "Nobody sees a chat")
            try await until("the passing chat to be gone") { (try? await shell.center?.engine?.chats().isEmpty) == true }

            try await ai.will(.say(#"{"groups": [{"name": "Surfing", "tabs": [1, 2, 3, 4]}]}"#))
            shell.notice?.choices.first?.run()
            try await until("fewer groups") { !shell.tidy.isWorking }
            #expect(Set(names()) == ["Surfing", "My own"])
            #expect(try await ai.seen().contains("fewer and broader groups than last time (Surf trip, Shopping)"))

            shell.notice?.action?.run()
            #expect(shell.store.tabs.isArranged(like: before))
            await finish()
        }

        @Test func `Tidy goes by site when AI does not answer, and stops at once`() async throws {
            _ = addTabs(["A", "B"], site: "one.example") + addTabs(["C", "D"], site: "two.example")
            try await ai.will(.say("I would rather not."))
            shell.perform(.tidyTabs, from: .pointer)
            try await until("the groups") { !shell.tidy.isWorking }
            #expect(names() == ["one.example", "two.example"])
            #expect(shell.notice?.text == "AI did not answer. 4 tabs in 2 groups, by site")
            shell.undoTidy()
            try await ai.will(.endless)
            shell.perform(.tidyTabs, from: .pointer)
            shell.notice?.action?.run()
            #expect(!shell.tidy.isWorking && names().isEmpty)
            try await until("the hidden chat to go") { shell.center?.shared.passing.isEmpty == true }
            await finish()
        }

        @Test func `Automatic Tidy only takes new tabs, and only when it is on`() async throws {
            let old = addTabs(["A", "B"], site: "one.example")
            shell.tidyNewTabs()
            _ = addTabs(["C", "D", "E", "F"], site: "two.example")
            shell.tidyNewTabs()
            #expect(!shell.tidy.isWorking, "It is off by default")
            #expect(!shell.look.tidiesItself)
            shell.look.setTidiesItself(true)
            defer { shell.look.setTidiesItself(false) }
            _ = addTabs(["G", "H", "I", "J"], site: "three.example")
            try await ai.will(.say(#"{"groups": [{"name": "Third", "tabs": [1, 2, 3, 4]}]}"#))
            shell.focusTabs()
            shell.tidyNewTabs()
            #expect(!shell.tidy.isWorking, "The keyboard is in the list")
            window.makeFirstResponder(nil)
            shell.tidyNewTabs()
            #expect(shell.tidy.isWorking && shell.notice == nil)
            try await until("the group") { !shell.tidy.isWorking }
            #expect(names() == ["Third"] && shell.store.tabs[old[0]]?.groupID == nil)
            shell.undoTidy()
            await finish()
        }

        // MARK: Selancar itself

        @Test func `it changes a setting and takes it back`() async throws {
            shell.look.set(Appearance.light)
            try await ai.will(.call("change_setting", ["setting": "theme", "value": "dark"]), .say("Dark now."))
            shell.ask("Make it dark")
            try await done()
            #expect(shell.look.appearance == .dark)
            let change = chat.entries.compactMap { if case .change(let change) = $0.content { change } else { nil } }.first
            core.undo(try #require(change, "\(chat.entries.map(\.content))").step, in: chat.id)
            try await until("the undo") { shell.look.appearance == .light }
            await finish()
        }

        @Test func `pages it opens stay behind the person, and out of the list`() async throws {
            let mine = try await open("page/1")
            try await ai.will(
                .call("open_page", ["url": ai.pages.appending(path: "page/2").absoluteString]), .call("read_page", [:]),
                .call("open_page", ["url": ai.pages.appending(path: "page/3").absoluteString]), .say("Compared."))
            try await ask("Compare these")
            try await until("the end") {
                if chat.needsAnswer { shell.chats?.answer("Allow once", for: chat.id) }
                return !chat.isRunning
            }
            #expect(shell.store.tabs.activeID == mine)
            #expect(shell.chats?.openedTabs(of: chat.id).map { shell.store.tabs[$0]?.url?.lastPathComponent } == ["2", "3"])
            #expect(!shell.store.tabs.tabs.contains { $0.task != nil } && shell.store.tabs.groups.isEmpty)
            await finish()
        }
    }
}
