import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// Routines after quitting, with the real core, real pages without a window, and a pretend AI that also tries bad things.
/// Nothing here changes the Dock, the menu bar or the login items of this Mac.
extension AppTests {
    @Suite struct BackgroundTests {
        private let center = WindowCenter()
        private let ai = PretendAI.shared
        private var background: Background { center.background }

        init() async throws {
            Preferences.useScratch()
            _ = NSApplication.shared
            center.motion.override(.reduced)
            center.aiHome = .temporary(api: ai.api)
            background.showsOnScreen = false
            background.tell = { true }
            await center.start()
            center.ai.set(.all)
        }

        private var first: ShellModel { center.windows[0].shell }

        private func until(_ what: Comment, _ isTrue: () async -> Bool, at place: SourceLocation = #_sourceLocation) async throws
        {
            let end = ContinuousClock.now + .seconds(12)
            while await !isTrue() {
                if ContinuousClock.now > end {
                    let runs = center.allAIs.flatMap { $0.center?.routines.all.flatMap(\.runs) ?? [] }
                    Issue.record("\(what). \(runs)", sourceLocation: place)
                    throw CancellationError()
                }
                try await Task.sleep(for: .milliseconds(20))
            }
        }

        private func finish() async {
            await center.prepareToQuit()
            for open in center.windows {
                open.window.orderOut(nil)
                open.shell.shutDown()
            }
            for name in ["profiles.json", "session.json"] {
                try? FileManager.default.removeItem(at: AppFolders.root.appending(path: name))
            }
        }

        private func add(_ when: When, in ai: ProfileAI, title: String = "Mail") async throws -> String {
            var plan = Routines.empty
            (plan.title, plan.task, plan.when, plan.sites) = (title, "Read the mail", when, ["127.0.0.1:\(self.ai.pages.port!)"])
            plan.mayAct = true
            let routines = try #require(ai.center?.routines)
            #expect(await routines.save(RoutineDraft(plan: plan)) == nil)
            return try #require(routines.chosenID)
        }

        private var mail: String { ai.pages.appending(path: "mail").absoluteString }

        // MARK: Who quits

        private func quitEvent(_ reason: Int? = nil) -> NSAppleEventDescriptor {
            let event = NSAppleEventDescriptor(
                eventClass: kCoreEventClass, eventID: kAEQuitApplication, targetDescriptor: nil, returnID: -1, transactionID: 0)
            if let reason { event.setAttribute(.init(enumCode: OSType(reason)), forKeyword: kAEQuitReason) }
            return event
        }

        @Test func `only the person can mean to go on, never macOS or another app`() async throws {
            #expect(QuitReason(nil) == .person)
            for reason in [kAELogOut, kAEReallyLogOut, kAEShowRestartDialog, kAERestart, kAEShowShutdownDialog, kAEShutDown] {
                #expect(QuitReason(quitEvent(Int(reason))) == .system)
            }
            let dock: (pid_t) -> String? = { $0 == 77 ? "com.apple.dock" : "com.example.other" }
            #expect(QuitReason(quitEvent(), sender: 77, name: dock) == .person)
            #expect(QuitReason(quitEvent(Int(kAELogOut)), sender: 77, name: dock) == .system)
            #expect(QuitReason(quitEvent(), sender: 1, name: dock) == .others && QuitReason(quitEvent()) == .others)

            let start = NSAppleEventDescriptor(
                eventClass: kCoreEventClass, eventID: kAEOpenApplication, targetDescriptor: nil, returnID: -1, transactionID: 0)
            #expect(!LoginItem.isLogin(nil) && !LoginItem.isLogin(start) && !LoginItem.isLogin(quitEvent()))
            start.setParam(.init(enumCode: keyAELaunchedAsLogInItem), forKeyword: keyAEPropData)
            #expect(LoginItem.isLogin(start))
            await finish()
        }

        // MARK: When it is needed

        @Test func `it stays only for a routine that runs by itself, and only when it is wanted`() async throws {
            #expect(!background.keepsRunning && background.login == .off && background.asksInEditor)
            background.asked(true)
            #expect(background.keepsRunning && background.login == .on && !background.asksInEditor)
            #expect(!background.staysAfterQuit, "there is no routine")
            _ = try await add(.click, in: first.profile)
            #expect(!background.staysAfterQuit, "a click needs a window")
            let id = try await add(.every(minutes: 120), in: first.profile)
            #expect(background.staysAfterQuit)
            first.center?.routines.set(id, isOn: false)
            try await until("it is off") { !background.staysAfterQuit }
            first.center?.routines.set(id, isOn: true)
            try await until("it is on") { background.staysAfterQuit }
            background.setKeepsRunning(false)
            #expect(!background.staysAfterQuit)
            background.setKeepsRunning(true)
            center.ai.set(.routines, false)
            #expect(!background.staysAfterQuit)
            center.ai.set(.routines, true)
            center.ai.set(.chat, false)
            #expect(!background.staysAfterQuit)
            background.setOpensAtLogin(false)
            #expect(background.login == .off)
            await finish()
        }

        @Test func `the note comes once, and quitting for good stays possible`() async throws {
            var told = 0
            background.tell = {
                told += 1
                return false
            }
            #expect(background.agrees() == false && background.agrees() == true && told == 1)
            await finish()
        }

        // MARK: Going and coming back

        @Test func `windows go and come back as they were, and a run goes on once`() async throws {
            let id = try await add(.every(minutes: 120), in: first.profile)
            let known = first.store.tabs.tabs.count
            let page = first.store.open(ai.pages.appending(path: "waves"), from: .keyboard)
            try await ai.will(.say("Hello."))
            let tab = first.store.openNewTab(from: .keyboard)
            first.ask("Say hello")
            try await until("an answer") { first.chat?.isRunning == false }
            first.store.models[tab]?.input.text = "Half a sentence"
            let chat = try #require(first.chat), core = first.chats?.core?.core(chat.id)
            try await ai.will(
                .call("open_page", ["url": mail]), .call("read_page", [:]), .call("scroll", ["to": "down"]),
                .call("find_in_page", ["text": "mail"]), .call("take_picture", [:]), .say("All read."))
            let host = first.profile, routines = try #require(host.center?.routines)
            routines.start(id)
            try await until("it works") { routines[id]?.isRunning == true }
            weak let gone = first
            await background.enter()
            #expect(background.isActive && center.windows.isEmpty && center.front == nil)
            try await until("its words are known") { routines[id]?.runs.first?.endedAt != nil }
            #expect(routines[id]?.runs.count == 1 && routines[id]?.runs.first?.result == "All read.")
            #expect(host.shells.isEmpty, "nothing stays behind")
            try await until("the window is let go") { gone == nil }
            // Selancar is opened again.
            await background.leave()
            #expect(!background.isActive && center.windows.count == 1)
            #expect(first.store.tabs.tabs.count == known + 2 || first.store.tabs.tabs.count == known + 1)
            #expect(first.store.tabs[page]?.url?.path() == "/waves" && first.store.activeID == tab)
            try await until("the chat is back") { first.chat != nil }
            #expect(first.chats?.core?.core(first.chat!.id) == core)
            #expect(first.store.models[tab]?.input.text == "Half a sentence", "neither lost nor twice")
            // As often as somebody likes.
            await background.enter()
            await background.leave()
            try await until("the chat is back") { first.chat != nil }
            #expect(first.store.models[tab]?.input.text == "Half a sentence" && center.windows.count == 1)
            await finish()
        }

        @Test func `a card opens from the icon, in the profile it belongs to`() async throws {
            let work = center.open(center.addProfile("Work")).shell
            let host = work.profile, routines = try #require(work.center?.routines)
            _ = try await work.center?.open()
            let id = try await add(.every(minutes: 120), in: host, title: "Work mail")
            await background.enter()
            // In two hours. Late in the evening that is tomorrow.
            let day = Calendar.current.isDateInToday(.now.addingTimeInterval(120 * 60)) ? "today" : "tomorrow"
            #expect(background.now.sign == .none && background.now.words().hasPrefix("Next: Work mail, \(day) at"))
            try await ai.will(
                .call("open_page", ["url": mail]), .call("read_page", [:]), .call("click", ["element": "Delete all"]),
                .say("Done."))
            routines.start(id)
            try await until("a card") { !background.now.answers.isEmpty }
            #expect(background.now.sign == .needsAnswer && background.now.answers.first?.title == "Work mail")
            let menu = NSMenu()
            StatusIcon.fill(menu, background.now, for: nil)
            #expect(
                menu.items.filter { !$0.isSeparatorItem }.map(\.title) == [
                    "Answer “Work mail”…", "Next: Work mail, \(RoutineInfo.words(background.now.next!.date))", "Open Selancar",
                    "Pause Routines", "Quit Completely",
                ])
            center.openRun(background.now.answers[0].chat)
            try await until("its window") { !background.isActive && center.front?.profile === host }
            try await until("its chat") { center.front?.chat?.needsAnswer == true }
            routines.stop(id)
            try await until("it stops") { routines[id]?.isRunning == false }
            await finish()
        }

        // MARK: Ending

        @Test func `it ends by itself when nothing needs it any more, and not before`() async throws {
            let id = try await add(.every(minutes: 120), in: first.profile), routines = first.center!.routines!
            var ended = 0
            background.end = { ended += 1 }
            try await ai.will(.call("open_page", ["url": mail]), .silent)
            routines.start(id)
            try await until("it works") { routines[id]?.isRunning == true }
            await background.enter()
            routines.set(id, isOn: false)
            try await Task.sleep(for: .seconds(2.6))
            #expect(ended == 0, "a run is under way")
            routines.stop(id)
            try await until("it ends") { ended > 0 }
            await finish()
        }

        @Test func `an update waits for the run, and then brings back only the icon`() async throws {
            let id = try await add(.every(minutes: 120), in: first.profile), routines = first.center!.routines!
            var installs = 0
            try await ai.will(.call("open_page", ["url": mail]), .silent)
            routines.start(id)
            try await until("it works") { routines[id]?.isRunning == true }
            await background.enter()
            center.updates.pretend(.ready("9.9")) { installs += 1 }
            try await Task.sleep(for: .seconds(2.6))
            #expect(installs == 0, "a run is under way")
            routines.stop(id)
            try await until("the update") { installs == 1 }
            #expect(Background.returns() && !Background.returns(), "once")
            Background.returnsSoon(.now.addingTimeInterval(-600))
            #expect(!Background.returns(), "somebody opened it much later")
            await finish()
        }

        @Test func `waiting to end holds nothing that is gone`() async throws {
            weak var gone: Background?
            do {
                let other = WindowCenter()
                (other.aiHome, other.background.showsOnScreen) = (nil, false)
                other.background.end = {}
                await other.start(behind: true)
                // Nothing to do, so it is about to end.
                other.background.begin()
                gone = other.background
                await other.prepareToQuit()
            }
            try await until("it is let go") { gone == nil }
            await finish()
        }

        // MARK: At login

        @Test func `at login nothing opens, and what was open waits`() async throws {
            _ = try await add(.every(minutes: 120), in: first.profile)
            let page = first.store.open(ai.pages.appending(path: "waves"), from: .keyboard)
            // As after a crash: nobody quit.
            center.saveSession()
            let file = AppFolders.root.appending(path: "session.json")
            try await until("it is saved") { (try? String(contentsOf: file, encoding: .utf8))?.contains("waves") == true }
            let next = WindowCenter()
            (next.aiHome, next.background.showsOnScreen) = (.temporary(api: ai.api), false)
            await next.start(behind: true)
            next.background.end = {}
            next.background.begin()
            #expect(next.windows.isEmpty && next.background.isActive)
            await next.prepareToQuit()
            // Quitting from the icon does not hide that the windows had crashed.
            let last = WindowCenter()
            (last.aiHome, last.background.showsOnScreen) = (nil, false)
            await last.start(behind: true)
            last.background.end = {}
            last.background.begin()
            await last.background.leave()
            #expect(last.windows.first?.shell.store.tabs[page]?.url?.path() == "/waves")
            #expect(last.front?.notice?.text == "Selancar closed unexpectedly. Your tabs are back")
            await last.prepareToQuit()
            for open in last.windows {
                open.window.orderOut(nil)
                open.shell.shutDown()
            }
            await finish()
        }

        // MARK: Pause

        @Test func `pausing holds for every profile, and a click still works`() async throws {
            let id = try await add(.every(minutes: 120), in: first.profile), routines = first.center!.routines!
            await background.enter()
            background.setPaused(true)
            try await until("it is paused") { background.now.isPaused }
            #expect(background.now.words() == "Routines are paused" && routines.arePaused && background.hasWork)
            #expect(routines[id]?.status(needsAnswer: false, isPaused: routines.arePaused) == "Paused")
            try await ai.will(.say("By hand."))
            routines.start(id)
            try await until("it ends") { routines[id]?.runs.first?.result == "By hand." }
            routines.resume()
            #expect(!background.now.isPaused)
            await finish()
        }

        // MARK: Bad intentions

        @Test func `without a window an AI reaches nothing of another profile, and opens none`() async throws {
            first.store.open(ai.pages.appending(path: "mail"), from: .keyboard)
            try await until("the page") { first.store.activePage?.engine.state.isLoading == false }
            _ = try await add(.every(minutes: 120), in: first.profile, title: "Secret plan")
            let work = center.open(center.addProfile("Work")).shell, host = work.profile
            _ = try await work.center?.open()
            let id = try await add(.every(minutes: 120), in: host), routines = try #require(host.center?.routines)
            await background.enter()
            try await ai.will(
                .call("find", ["where": "tabs", "query": ""]), .call("find", ["where": "history", "query": ""]),
                .call("read_page", ["tab": 1]), .call("open_page", ["url": mail]), .call("read_page", [:]), .say("Nothing."))
            routines.start(id)
            try await until("the end") { routines[id]?.runs.first?.endedAt != nil }
            let seen = try await ai.seen()
            #expect(!seen.contains("Secret plan"))
            #expect(center.windows.isEmpty && background.isActive, "no page and no AI opens a window")
            #expect(center.allAIs[0].center?.routines.all.first?.runs.isEmpty == true)
            await finish()
        }

        // MARK: The icon

        @Test func `every sign is another picture, without a color`() async throws {
            let pictures = StatusIcon.Sign.allCases.map { StatusIcon.image($0) }
            #expect(pictures.allSatisfy { $0.isTemplate && $0.size == CGSize(width: 18, height: 18) })
            #expect(Set(pictures.compactMap(\.tiffRepresentation)).count == 3)
            await finish()
        }
    }
}
