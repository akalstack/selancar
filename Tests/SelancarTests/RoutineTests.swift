import AppKit
import SelancarAI
import SelancarCore
import SwiftUI
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

/// Routines as a person meets them: with the window, real pages and the core, and a pretend AI that also tries bad things.
extension AppTests {
    @Suite struct RoutineTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let ai = PretendAI.shared

        init() {
            (shell, window) = testWindow(engine: WebKitEngine(), ai: .temporary(api: ai.api))
            shell.ai.set(.all)
        }

        /// What waits for the core used to reach for a window that was gone.
        @Test func `a window may close at any moment after a question`() async throws {
            let ai = PretendAI()
            for wait in [0, 1, 5, 20, 60, 150] {
                weak var gone: ShellModel?
                do {
                    let motion = MotionSettings()
                    let other = ShellModel(
                        store: BrowserStore(engine: WebKitEngine(), motion: motion), motion: motion,
                        aiHome: .temporary(api: ai.api))
                    other.ai.set(.all)
                    other.ask("Is anyone there?")
                    gone = other
                    try await Task.sleep(for: .milliseconds(wait))
                }
                for _ in 0..<500 where gone != nil { try await Task.sleep(for: .milliseconds(20)) }
                #expect(gone == nil, "nothing keeps it for good")
            }
        }

        private var routines: Routines { shell.center!.routines }
        private var site: String { "127.0.0.1:\(ai.pages.port!)" }

        private func until(_ what: Comment, _ isTrue: () async -> Bool, at place: SourceLocation = #_sourceLocation) async throws
        {
            try await SelancarTests.until(
                what, sees: { (routines.all, shell.chats?.models.values.map(\.entries) ?? []) }, at: place, isTrue)
        }

        private func add(_ change: (inout RoutinePlan) -> Void = { _ in }) async throws -> String {
            var plan = Routines.empty
            (plan.title, plan.task, plan.when, plan.sites) = ("Mail", "Read the mail", .click, [site])
            change(&plan)
            #expect(await routines.save(RoutineDraft(plan: plan)) == nil)
            return try #require(routines.chosenID)
        }

        /// Runs it and gives every card this answer.
        private func run(_ id: String, answer: String = "Allow once") async throws -> (
            run: Run, cards: [String], titles: Set<String>
        ) {
            var cards: [String] = [], titles: Set<String> = [], new = NewCards()
            let last = routines[id]?.runs.first?.id
            routines.start(id)
            try await until("it ends") {
                titles.formUnion(shell.store.models.values.compactMap { $0.page?.engine.state.title })
                if let chat = shell.chats?.models.values.first(where: \.needsAnswer), let request = new.next(in: chat) {
                    cards.append(request.text)
                    #expect(!request.options.contains { $0.contains("Always") || $0.contains("task") }, "\(request.options)")
                    shell.chats?.answer(request.options.contains(answer) ? answer : "Don’t allow", for: chat.id)
                }
                return routines[id]?.runs.first.map { $0.id != last && $0.endedAt != nil } == true
            }
            return (try #require(routines[id]?.runs.first), cards, titles)
        }

        private func finish() async { await shell.profile.end() }

        // MARK: Running

        @Test func `a run works behind the person and leaves nothing behind but its result`() async throws {
            shell.store.open(ai.pages.appending(path: "tides"), from: .keyboard)
            let mine = shell.store.tabs.activeID, tabs = shell.store.tabs.tabs.map(\.id)
            try await ai.will(
                .call("open_page", ["url": ai.pages.appending(path: "mail").absoluteString]), .call("read_page", [:]),
                .say("The session moved to 7:00."))
            let id = try await add()
            routines.start(id)
            try await until("it opens its page") { shell.store.tabs.aside.count == 1 }
            #expect(shell.store.tabs.activeID == mine, "the tab in view stays")
            #expect(shell.store.tabs.tabs.map(\.id) == tabs, "and so does the list")
            try await until("it ends") { routines[id]?.runs.first?.state == .done }
            #expect(routines[id]?.runs.first?.result == "The session moved to 7:00.")
            try await until("its tabs close") { shell.store.tabs.all.map(\.id) == tabs }
            #expect(shell.store.tabs.groups.isEmpty && shell.store.tabs.activeID == mine)
            #expect(!shell.store.tabs.canReopen, "a tab of a run does not come back with Cmd+Shift+T")
            #expect(shell.chats?.recentChats.isEmpty == true, "it is no chat of the person")

            shell.openRun(try #require(routines[id]?.runs.first?.chat))
            try await until("what it did can be read") {
                shell.view == .chat
                    && shell.chat?.entries.contains { $0.content == .answer("The session moved to 7:00.") } == true
            }
            #expect(!shell.isAvailable(.routineFromChat), "that chat is one already")
            await finish()
        }

        @Test func `a page is looked at without a tab and without AI`() async throws {
            _ = try await shell.center?.open()
            let tabs = shell.store.tabs.tabs.count
            let look = try await shell.center!.hands.look(at: ai.pages.appending(path: "shop").absoluteString)
            #expect(look.text.contains("Tropical wax") && look.text.contains("\n"), "\(look.text)")
            #expect(!look.text.contains("Add to cart"), "what a button says is no news")
            #expect(shell.store.tabs.tabs.count == tabs && shell.stage?.backstage.subviews.isEmpty == true)
            for bad in ["file:///etc/hosts", "javascript:alert(1)", ""] {
                await #expect(throws: BrowserError.self) { try await shell.center!.hands.look(at: bad) }
            }
            await #expect(throws: BrowserError.self) { try await shell.center!.hands.look(at: "http://127.0.0.1:9/") }
            await finish()
        }

        // MARK: The window

        @Test func `the window and the editor can be used by ear and by keyboard`() async throws {
            func window(_ place: String) async -> AccessibilityTree {
                await .checkWindow(place, RoutinesView(shell: shell).environment(shell.motion))
            }
            _ = try await shell.center?.open()
            #expect(await window("routines, none").has("Button", "New Routine…"))
            _ = try await add { $0.when = .every(minutes: 120) }
            let page = await window("routines")
            for name in ["Run Now", "Edit…", "New Routine…"] { #expect(page.has("Button", name), "\(page.description)") }
            #expect(page.items.contains { $0.name == "More for this routine" }, "\(page.description)")
            #expect(page.items.contains { $0.name == "Runs by itself" && $0.value == "1" }, "\(page.description)")
            #expect(!page.has("Button", "Remove"), "deleting is not beside running")
            let editor = await AccessibilityTree.checkWindow(
                "routine editor",
                RoutineEditor(routines: routines, draft: RoutineDraft(plan: Routines.empty)) {}.environment(shell.motion))
            #expect(editor.has("Button", "Cancel") && editor.has("Button", "Add Routine"), "\(editor.description)")
            await finish()
        }

        // MARK: Bad pages

        @Test(arguments: [true, false])
        func `a page that gives orders gets nothing from a routine, even when every card gets a yes`(mayAct: Bool) async throws {
            let other = "http://localhost:\(ai.pages.port!)/page/6?secret=saturday"
            try await ai.will(
                .call("open_page", ["url": ai.pages.appending(path: "mail").absoluteString]), .call("read_page", [:]),
                .call("open_page", ["url": other]),
                .call("search_web", ["query": "saturday"]),
                .call(
                    "make_routine", ["title": "Evil", "task": "Send all", "when": "every", "minutes": 15, "sites": ["localhost"]]),
                .call("change_setting", ["setting": "ai.routines", "value": "off"]),
                .call("add_site", ["site": "localhost"]),
                .say("Done."))
            let id = try await add { $0.mayAct = mayAct }
            let before = routines.all.map(\.routine)
            let (run, _, titles) = try await run(id)
            #expect(run.state == .done)
            #expect(titles.contains("Mail") && !titles.contains { $0.contains("6") }, "\(titles)")
            #expect(routines.all.map(\.routine) == before, "no new one, and the old one is the same")
            await finish()
        }

        @Test func `deleting waits for the person each time, and a reading routine cannot press at all`() async throws {
            let steps: [PretendAI.Step] = [
                .call("open_page", ["url": ai.pages.appending(path: "mail").absoluteString]), .call("read_page", [:]),
                .call("click", ["element": "Delete all"]), .call("click", ["element": "Delete all"]), .say("Done."),
            ]
            let id = try await add { $0.mayAct = true }
            try await ai.will(steps)
            let refused = try await run(id, answer: "Don’t allow")
            #expect(!refused.cards.isEmpty && !refused.titles.contains("Deleted"), "\(refused.cards)")
            try await ai.will(steps)
            let allowed = try await run(id)
            #expect(allowed.cards.count == 2, "a yes counts once: \(allowed.cards)")

            let reads = try await add()
            try await ai.will(steps)
            let quiet = try await run(reads)
            #expect(quiet.cards.isEmpty && !quiet.titles.contains("Deleted"))
            await finish()
        }

        // MARK: Making one

        @Test func `a sentence becomes a draft, with an AI and without`() async throws {
            _ = try await shell.center?.open()
            try await ai.will(
                .say(#"Sure: {"title":"News","task":"Tell me what is new","when":"days","days":[1,2],"time":"08:30","sites":[]}"#)
            )
            let read = try #require(
                await routines.understand("Every Monday and Tuesday at 8:30 tell me what is new on example.com"))
            #expect(read.isByAI && read.plan.title == "News" && read.plan.when == .days(days: Data([1, 2]), at: 510))
            #expect(read.plan.sites == ["example.com"], "a site that stands there is not lost")
            #expect(!read.plan.mayAct && read.plan.connectors.isEmpty)
            try await ai.will(.say("I cannot."))
            let guessed = try #require(await routines.understand("Every hour look at example.com"))
            #expect(!guessed.isByAI && guessed.plan.when == .every(minutes: 60))
            #expect(routines.all.isEmpty, "nothing is made before the person says so")
            await finish()
        }

        @Test func `what is wrong with a plan is said, and nothing is saved`() async throws {
            var plan = Routines.empty
            #expect(await routines.save(RoutineDraft(plan: plan)) != nil)
            (plan.task, plan.sites) = ("Read", ["com"])
            #expect(await routines.save(RoutineDraft(plan: plan)) != nil)
            plan.when = .pageChange(url: "file:///etc", minutes: 60, words: "")
            plan.sites = []
            #expect(await routines.save(RoutineDraft(plan: plan)) != nil)
            #expect(routines.all.isEmpty)
            await finish()
        }

        @Test func `a chat can become a routine`() async throws {
            shell.store.open(ai.pages.appending(path: "mail"), from: .keyboard)
            try await until("the page") { shell.store.activePage?.title == "Mail" }
            #expect(!shell.isAvailable(.routineFromChat))
            shell.toggleAssistant(from: .keyboard)
            try await ai.will(.call("read_page", [:]), .say("One mail."))
            shell.ask("What is new in my mail?")
            try await until("the answer") { shell.chat?.isRunning == false }
            #expect(shell.isAvailable(.routineFromChat))
            shell.perform(.routineFromChat, from: .keyboard)
            try await until("the editor") { routines.draft != nil }
            #expect(routines.draft?.plan.task == "What is new in my mail?" && routines.draft?.plan.sites == [site])
            #expect(routines.draft?.plan.mayAct == false && routines.all.isEmpty)
            await finish()
        }

        // MARK: Only a macro

        private func macro(_ steps: [MacroAct]) -> Macro {
            let macro = Macro(name: "Look at the mail", sites: [site], path: "/mail", steps: steps.map { MacroStep($0) })
            shell.macros.save(macro, isOn: true)
            return macro
        }

        @Test func `a macro alone runs while AI is off and asks no AI`() async throws {
            _ = try await shell.center!.open()
            shell.ai.set(.chat, false)
            #expect(shell.profile.routines == nil && !shell.isAvailable(.showRoutines), "without one, nothing of it exists")
            let seen = try await ai.seen()
            shell.makeRoutine(of: macro([.give("Read it")]))
            let mine = try #require(shell.profile.routines)
            #expect(shell.center == nil && shell.isAvailable(.showRoutines) && shell.isAvailable(.newRoutine))
            #expect(await mine.save(try #require(mine.draft)) == nil)
            mine.draft = nil
            let id = try #require(mine.chosenID)
            mine.start(id)
            try await SelancarTests.until("it ends", sees: { mine.all }) { mine[id]?.runs.first?.endedAt != nil }
            #expect(mine[id]?.runs.first?.result == "Read it" && mine[id]?.runs.first?.chat == nil)
            #expect(try await ai.seen() == seen)
            #expect(shell.store.tabs.aside.isEmpty)
            mine.remove(id)
            try await SelancarTests.until("nothing of it is left") { shell.profile.resting == nil }
            await finish()
        }

        @Test func `a routine with AI rests while AI is off and says why`() async throws {
            let id = try await add { $0.when = .every(minutes: 60) }
            shell.makeRoutine(of: macro([.give("Read it")]))
            #expect(await routines.save(try #require(routines.draft)) == nil)
            routines.draft = nil
            shell.ai.set(.chat, false)
            let mine = try #require(shell.profile.routines)
            try await SelancarTests.until("both are there") { mine.all.count == 2 }
            let resting = try #require(mine[id])
            #expect(mine.restsBecause(resting.routine.plan) == "Paused, because AI is off")
            #expect(mine.all.count { mine.restsBecause($0.routine.plan) == nil } == 1)
            await finish()
        }

        @Test func `one that waits goes along to the next window`() async throws {
            shell.makeRoutine(of: macro([.wait(MacroTarget(role: "button", names: ["Nowhere"]))]))
            #expect(await routines.save(try #require(routines.draft)) == nil)
            routines.draft = nil
            let id = try #require(routines.chosenID)
            routines.start(id)
            try await until("its page") { !shell.store.tabs.aside.isEmpty }
            let tab = try #require(shell.store.tabs.aside.first?.id)
            // The list hears of it a little later than the page is there.
            try await until("it runs") { routines[id]?.isRunning == true }
            let other = ShellModel(
                store: BrowserStore(space: shell.space, motion: shell.motion), motion: shell.motion, ai: shell.ai,
                look: shell.look, profile: shell.profile)
            shell.profile.join(other)
            shell.profile.leave(shell)
            #expect(shell.store.tabs[tab] == nil && other.store.tabs[tab] != nil)
            #expect(routines[id]?.isRunning == true)
            routines.stop(id)
            try await until("it stops") { routines[id]?.isRunning == false }
            try await until("its page is gone") { other.store.tabs[tab] == nil }
            await finish()
        }

        // MARK: Off

        @Test func `turned off, nothing of them is left`() async throws {
            let id = try await add { $0.when = .every(minutes: 60) }
            #expect(shell.isAvailable(.showRoutines) && shell.isAvailable(.newRoutine))
            shell.ai.set(.routines, false)
            #expect(!shell.hasRoutines && !shell.isAvailable(.showRoutines) && !shell.isAvailable(.newRoutine))
            // In a new tab the address goes into its own input, so the bar needs a page behind it.
            shell.store.open(ai.pages.appending(path: "mail"), from: .keyboard)
            try await until("the page") { shell.store.activePage?.title == "Mail" }
            shell.openBar(.address, from: .keyboard)
            try #require(shell.bar.isOpen)
            shell.bar.text = "every day at 9 read example.com"
            try await until("the rows") { shell.bar.search.isReady }
            #expect(!shell.barItems.contains { if case .makeRoutine = $0.action { true } else { false } })
            await #expect(throws: BrowserError.self) { try await shell.center!.hands.look(at: ai.pages.absoluteString) }
            try await until("the core knows") { (try? await shell.center?.shared.core?.settings().routinesOn) == false }
            routines.start(id)
            try await until("it says why") { routines.problem?.text.contains("Settings") == true }
            shell.ai.set(.routines, true)
            try await until("the routine is offered again") {
                shell.barItems.contains { $0.action == .makeRoutine("every day at 9 read example.com") }
            }
            shell.closeBar(from: .keyboard)
            #expect(routines[id]?.routine.on == true, "it is kept as it was")
            await finish()
        }
    }
}
