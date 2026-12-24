import AppKit
import PDFKit
import SelancarAI
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing
import Vision

@testable import Selancar

/// What AI asks of the person, and what it can do for them beside pages: in a real window, with real pages.
extension AppTests {
    @Suite struct PersonTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let ai = PretendAI.shared
        private let home: AICenter.Home

        private static let email = "wayan.private@example.test"
        private static let password = "Hunter-Wave-77"
        private static let message = "Bring the turquoise surfboard"

        init() {
            home = .temporary(api: ai.api)
            (shell, window) = testWindow(engine: WebKitEngine(), ai: home)
            shell.ai.set(.all)
        }

        // MARK: Helpers

        private var chat: ChatModel { get throws { try #require(shell.chat) } }
        private var page: any PageActions & PageEngine {
            get throws { try #require(shell.store.activePage?.engine as? any PageActions & PageEngine) }
        }
        private var card: ChatRequest? {
            guard case .request(let request) = shell.chat?.entries.last?.content, request.answer == nil else { return nil }
            return request
        }

        private func until(_ what: Comment, _ isTrue: () async -> Bool, at place: SourceLocation = #_sourceLocation) async throws
        {
            try await SelancarTests.until(what, sees: { shell.chat?.entries.suffix(4).map(\.content) ?? [] }, at: place, isTrue)
        }

        private func open(_ path: String) async throws {
            let tab = shell.store.open(ai.pages.appending(path: path), from: .keyboard)
            try await until("the page \(path)") {
                let page = shell.store.models[tab]?.page
                return page?.engine.state.isLoading == false && page?.engine.state.title != ""
            }
        }

        /// As a person does it: the page hears of every letter.
        private func type(_ text: String, into name: String) async throws {
            _ = try await page.run(
                """
                const e = document.querySelector(`[name=${name}]`);
                for (const letter of text) { e.value += letter; e.dispatchEvent(new InputEvent('input', { bubbles: true, data: letter })); }
                return '';
                """, ["name": name, "text": text])
        }

        private func ended() async throws { try await until("the end") { shell.chat?.isRunning == false } }
        private func ask(_ text: String, _ steps: PretendAI.Step...) async throws {
            try await ai.will(steps)
            shell.ask(text)
        }

        /// Everything that is written to the disk for AI, whatever kind of file it is in.
        private func onDisk() throws -> String {
            let files = FileManager.default.enumerator(at: home.folder, includingPropertiesForKeys: nil)
            var all = ""
            while let file = files?.nextObject() as? URL {
                if let data = try? Data(contentsOf: file) { all += String(decoding: data, as: UTF8.self) }
            }
            return all
        }

        private func words(in picture: CGImage) throws -> String {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            try VNImageRequestHandler(cgImage: picture).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
        }

        private func finish() async { await shell.profile.end() }

        // MARK: Your turn

        @Test func `nothing typed in the person's turn reaches the AI, the disk or a picture`() async throws {
            try await open("account")
            try await ask(
                "Set up my account", .call("read_page", [:]), .call("your_turn", ["task": "Fill in the form"]),
                .call("read_page", [:]), .call("take_picture", [:]), .say("Ready."))
            try await until("the card") { card?.kind == .yourTurn }
            #expect(card?.text.contains("Your turn on") == true && card?.detail == "Fill in the form")
            try await type(Self.email, into: "email")
            try await type(Self.password, into: "password")
            try await type(Self.message, into: "message")
            // Without this the test would prove nothing: the page does say it again, and a picture shows it.
            let plain = try #require(await page.snapshot())
            #expect(try words(in: plain).contains("wayan.private"))
            #expect(shell.store.activePage?.engine.state.title.contains(Self.message) == true)
            let covered = try #require(shell.center?.hands.turns.values.first)
            #expect(covered.isOpen)

            shell.chats?.core?.turnDone(true, for: try chat.id)
            try await ended()
            let seen = try await ai.seen()
            #expect(seen.contains("filled in by the person") && seen.contains("typed by the person"))
            for secret in [Self.email, Self.password, Self.message, "turquoise", "wayan"] {
                #expect(!seen.contains(secret), "the AI saw “\(secret)”")
                #expect(try !onDisk().contains(secret), "“\(secret)” is on the disk")
            }
            let id = try #require(shell.store.activeID), page = try page
            let picture = try #require(try await shell.center?.hands.covered(id, page))
            let read = try words(in: picture)
            #expect(read.contains("Your account") && !read.contains("wayan") && !read.contains("turquoise"), "\(read)")
            // The page itself keeps what was typed.
            #expect(try await page.run("return document.querySelector('[name=email]').value;", [:]) == Self.email)
            await finish()
        }

        @Test func `it stays hidden when the page goes on to another one meanwhile`() async throws {
            try await open("account")
            try await ask(
                "Set up my account", .call("read_page", [:]), .call("your_turn", ["task": "Sign in"]),
                .call("read_page", [:]), .call("take_picture", [:]), .say("Ready."))
            try await until("the card") { card?.kind == .yourTurn }
            try await type(Self.email, into: "email")
            try await type(Self.message, into: "message")
            _ = try? await page.run("document.querySelector('form').requestSubmit(); return '';", [:])
            try await until("the next page") { shell.store.activePage?.engine.state.title.hasPrefix("Hello") == true }
            #expect(shell.store.activePage?.engine.state.url?.absoluteString.contains("wayan") == true)
            shell.chats?.core?.turnDone(true, for: try chat.id)
            try await ended()
            let seen = try await ai.seen()
            #expect(seen.contains("Your plan is ready"))
            for secret in ["wayan", "turquoise"] {
                #expect(!seen.contains(secret), "the AI saw “\(secret)”")
                #expect(try !onDisk().contains(secret), "“\(secret)” is on the disk")
            }
            await finish()
        }

        @Test func `nobody looks into the tab while it is the person's turn`() async throws {
            try await open("account")
            try await ask("Sign in", .call("read_page", [:]), .call("your_turn", ["task": "Sign in"]), .say("Fine."))
            try await until("the card") { card?.kind == .yourTurn }
            let id = try #require(shell.store.activeID), hands = try #require(shell.center?.hands), page = try page
            await #expect(throws: BrowserError.self) { try await hands.facts("another chat", .readPage(tab: id.text)) }
            await #expect(throws: BrowserError.self) { try await hands.covered(id, page) }
            #expect(!hands.holds(id, for: "another chat") && hands.chat(using: id) == nil, "clicks of the person pause nothing")
            let facts = try await hands.tabFacts(id)
            #expect(facts.title.isEmpty && !facts.url.contains("account"))
            // Stopping ends it as well.
            shell.stopAnswer()
            try await until("it is given back") { hands.turns[id]?.isOpen == false }
            #expect(try await hands.facts("another chat", .readPage(tab: id.text)).tab != nil)
            await finish()
        }

        // MARK: Private entry

        @Test func `a private value goes from the card into the page and nowhere else`() async throws {
            try await open("account")
            try await ask(
                "Sign me in", .call("read_page", [:]),
                .call("use_tool", ["tool": "private_entry", "arguments": ["element": "Email"]]),
                .call("read_page", [:]), .call("take_picture", [:]), .say("Filled in."))
            try await until("the card") { if case .privateEntry = card?.kind { true } else { false } }
            guard case .privateEntry(let field) = card?.kind else { return }
            #expect(field.label == "Email" && field.isKnown)
            #expect(await shell.chats?.core?.fillPrivately(Self.email, for: try chat.id) == nil)
            try await ended()
            #expect(try await page.run("return document.querySelector('[name=email]').value;", [:]) == Self.email)
            let seen = try await ai.seen()
            #expect(seen.contains("You cannot see what it holds"))
            #expect(!seen.contains("wayan"))
            #expect(try !onDisk().contains("wayan"))
            await finish()
        }

        @Test func `a private value never goes to a page that came meanwhile`() async throws {
            try await open("account")
            try await ask(
                "Sign me in", .call("read_page", [:]),
                .call("use_tool", ["tool": "private_entry", "arguments": ["element": "Email"]]), .say("Fine."))
            try await until("the card") { if case .privateEntry = card?.kind { true } else { false } }
            shell.store.activePage?.engine.load(ai.pages.appending(path: "form"))
            try await until("another page") { shell.store.activePage?.engine.state.title == "Surf course" }
            #expect(await shell.chats?.core?.fillPrivately(Self.email, for: try chat.id) != nil)
            #expect(card != nil, "the card stays, so nobody thinks it worked")
            shell.chats?.core?.turnDone(false, for: try chat.id)
            try await ended()
            await finish()
        }

        // MARK: Ask

        @Test func `an answer becomes the person's own words in the chat`() async throws {
            try await ask(
                "Book a course", .call("ask_person", ["question": "Which day?", "options": ["Monday", "Friday"]]),
                .call("ask_person", ["question": "What time?"]), .say("Booked."))
            try await until("the question") { card?.kind == .question }
            #expect(card?.options == ["Monday", "Friday"])
            let id = try chat.entries.last?.id
            shell.chats?.answer("Friday", for: try chat.id)
            try await until("the next one") { card?.text == "What time?" }
            let answered = try chat.entries.first { $0.id == id }
            #expect(answered?.content == .request(ChatRequest(.question, "Which day?", options: [], answer: "Friday")))
            // What is typed below the chat is the answer too.
            shell.ask("At nine")
            try await ended()
            let seen = try await ai.seen()
            #expect(seen.contains("The person answered: Friday") && seen.contains("The person answered: At nine"))
            await finish()
        }

        // MARK: Files and tables

        @Test func `a table keeps its sources, and a result is saved, read again and taken back`() async throws {
            try await open("page/1")
            let address = ai.pages.appending(path: "page/1").absoluteString
            try await ask(
                "Collect the waves", .call("read_page", [:]),
                .call(
                    "use_tool",
                    [
                        "tool": "collect",
                        "arguments": [
                            "title": "Waves", "columns": ["Name", "Height"],
                            "rows": [["values": ["Reef", "2 m"], "source": address], ["values": ["Bay", "1 m"]]],
                        ],
                    ]),
                .call("use_tool", ["tool": "save_result", "arguments": ["name": "Waves", "format": "csv"]]),
                .call(
                    "use_tool",
                    [
                        "tool": "save_result",
                        "arguments": ["name": "Report", "format": "pdf", "text": "# Tides\n\nHigh at **nine**."],
                    ]),
                .call("use_tool", ["tool": "read_download", "arguments": ["name": "Report.pdf"]]), .say("Saved."))
            try await until("the end, with a yes for each card") {
                if let card, let yes = card.options.first { shell.chats?.answer(yes, for: shell.chat!.id) }
                return shell.chat?.isRunning == false && shell.chat?.entries.isEmpty == false
            }
            let table = try chat.entries.lazy.compactMap { if case .table(let table) = $0.content { table } else { nil } }.first
            #expect(table?.rows.map { $0[0].source?.path() } == ["/page/1", nil])
            #expect(table?.tabbed == "Name\tHeight\nReef\t2 m\nBay\t1 m")
            let files = shell.space.downloads.list.all.compactMap(\.file)
            #expect(Set(files.map(\.lastPathComponent)) == ["Waves.csv", "Report.pdf"])
            let pdf = try #require(files.first { $0.pathExtension == "pdf" }.flatMap(PDFDocument.init(url:)))
            #expect(pdf.string?.contains("High at nine.") == true)
            #expect(try await ai.seen().contains("Page 1\\nTides"), "AI reads what it saved")
            #expect(try await shell.chats?.core?.undoAll(chat.id) ?? 0 == 2)
            #expect(
                files.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) } && shell.space.downloads.list.all.isEmpty)
            await finish()
        }

        // MARK: What is wrong

        @Test func `a broken page is explained in plain words`() async throws {
            try await open("broken")
            let page = try page
            // Each one once, with the words that say the most about it. A request that failed in the background is only
            // known to Chromium.
            let expected = [
                "A part that makes the page work did not load", "A picture did not load", "The page has a mistake in its code",
            ]
            try await until("all of it") {
                await PageProblem.all(of: page).map(\.title).filter { $0 != "Something the page asked for did not come" }.sorted()
                    == expected
            }
            try await ask(
                "What is wrong?", .call("use_tool", ["tool": "page_problems", "arguments": [String: Any]()]),
                .say("A script fails."))
            try await ended()
            #expect(try await ai.seen().contains("undefinedShop"))
            try await open("page/1")
            #expect(await PageProblem.all(of: try self.page).isEmpty)
            try await open("nothing-here")
            let missing = try self.page
            try await until("the answer of the site") {
                await PageProblem.all(of: missing).map(\.title) == ["This page does not exist any more"]
            }
            await finish()
        }

        // MARK: Memory and notes

        @Test func `AI remembers what the person says, and the person forgets it in Settings`() async throws {
            try await ask("Remember that I surf goofy", .call("remember", ["text": "Surfs goofy"]), .say("I will."))
            try await ended()
            let memory = try #require(shell.center?.memory)
            try await until("the list") { memory.all == ["Surfs goofy"] }
            #expect(await memory.change("Surfs goofy", to: "Surfs regular") && memory.all == ["Surfs regular"])
            await memory.forget("Surfs regular")
            #expect(memory.all.isEmpty)
            await finish()
        }

        @Test func `a note that was read is named in the chat, and nothing from it goes to a site without a yes`() async throws {
            let folder = home.folder.deletingLastPathComponent().appending(path: "notes-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            try "Doctor on Friday, the code is 4417".write(
                to: folder.appending(path: "Health.md"), atomically: true, encoding: .utf8)
            _ = try await shell.center?.open()
            let memory = try #require(shell.center?.memory)
            await memory.setNotes(NotesFolder(path: folder.path, maySave: false))
            #expect(memory.problem == nil && memory.notes != nil)
            // A private window next to it knows nothing of them, also with its AI on.
            let hidden = ShellModel(
                store: BrowserStore(space: .makePrivate(from: shell.space), motion: shell.motion), motion: shell.motion,
                ai: shell.ai, aiHome: .ofPrivateWindow(besides: home))
            #expect(try await hidden.center?.open().notesFolder() == .some(nil))
            hidden.shutDown()
            try await open("form")
            try await ask(
                "Fill in my doctor", .call("read_page", [:]),
                .call("use_tool", ["tool": "read_note", "arguments": ["note": "Health.md"]]),
                .call("type_text", ["element": "Name", "text": "4417"]), .say("No."))
            try await until("the card") { card?.kind == .approval }
            #expect(try chat.entries.contains { $0.content == .usedNote(path: "Health.md") })
            shell.chats?.answer("Don’t allow", for: try chat.id)
            try await ended()
            #expect(try await page.run("return document.querySelector('input').value;", [:]) == "")
            await finish()
        }

        // MARK: As it is told to the accessibility tree

        @Test func `every card can be used without seeing it`() async throws {
            let motion = shell.motion
            func look(_ name: String, _ request: ChatRequest) async -> AccessibilityTree {
                await AccessibilityTree.checkWindow(name, RequestCard(request: request) { _ in }.stageEnvironment(motion, nil))
            }
            let turn = await look("your turn", ChatRequest(.yourTurn, "Your turn on shop.test", detail: "Sign in", options: []))
            #expect(turn.has("Button", "Done") && turn.has("Button", "I Can’t"), "\(turn.description)")
            let field = PrivateField(label: "Card number", site: "shop.test", isKnown: false)
            let entry = await look("private", ChatRequest(.privateEntry(field), "Fill in a private field", options: []))
            #expect(entry.has("Button", "Fill In") && entry.has("Button", "Cancel"), "\(entry.description)")
            let words = ConnectorWords(
                name: "Maps", address: "https://maps.test/mcp", about: "", needsKey: true, isReviewed: false)
            let connector = await look("connector", ChatRequest(.connector(words), "Set up this connector?", options: []))
            #expect(connector.has("Button", "Set Up") && connector.has("Button", "Not Now"), "\(connector.description)")
            let ask = await look("ask", ChatRequest(.question, "Which day?", options: ["Monday", "Friday"]))
            #expect(ask.has("Button", "Monday") && ask.has("Button", "Friday"), "\(ask.description)")
        }
    }
}
