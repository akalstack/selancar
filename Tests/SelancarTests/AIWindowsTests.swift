import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// AI with several windows and profiles: one set of chats for each profile, work that goes on when a window closes or a
/// tab moves, and nothing that gets from one profile into another.
extension AppTests {
    @Suite struct AIWindowsTests {
        private let center = WindowCenter()
        private let ai = PretendAI.shared

        init() async throws {
            Preferences.useScratch()
            _ = NSApplication.shared
            center.motion.override(.reduced)
            center.aiHome = .temporary(api: ai.api)
            await center.start()
            center.ai.set(.all)
        }

        private var first: ShellModel { center.windows[0].shell }

        private func until(_ what: Comment, _ isTrue: () async -> Bool, at place: SourceLocation = #_sourceLocation) async throws
        {
            let end = ContinuousClock.now + .seconds(12)
            while await !isTrue() {
                if ContinuousClock.now > end {
                    let chats = center.profileAIs.values.flatMap { $0.chats?.models.values.map(\.entries) ?? [] }
                    Issue.record("\(what). \(chats)", sourceLocation: place)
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
            // The next test begins with one profile again.
            for name in ["profiles.json", "session.json"] {
                try? FileManager.default.removeItem(at: AppFolders.root.appending(path: name))
            }
        }

        private func answers(_ chat: ChatModel?) -> [String] {
            chat?.entries.compactMap { if case .answer(let text) = $0.content { text } else { nil } } ?? []
        }

        private func addRoutine(_ shell: ShellModel) async throws -> String {
            var plan = Routines.empty
            (plan.title, plan.task, plan.when, plan.sites) = ("Mail", "Read the mail", .click, ["127.0.0.1:\(ai.pages.port!)"])
            let routines = try #require(shell.center?.routines)
            #expect(await routines.save(RoutineDraft(plan: plan)) == nil)
            return try #require(routines.chosenID)
        }

        // MARK: Windows

        @Test func `two windows answer at once, and a chat opens where it is`() async throws {
            let one = first, two = center.open(nil).shell
            #expect(one.chats === two.chats)
            try await ai.will(.say("The first."))
            one.ask("One?")
            let mine = try #require(one.chat)
            try await until("the first answer") { !mine.isRunning && answers(mine) == ["The first."] }
            try await ai.will(.endless)
            two.ask("Two?")
            let other = try #require(two.chat)
            try await until("the second works") { other.isRunning }
            #expect(!mine.isRunning && one.chat === mine && one.chats?.recentChats.count == 2)
            // Opening the other one's chat goes there instead of showing it twice.
            let before = one.store.activeID
            one.openChat(other.id, from: .keyboard)
            #expect(one.store.activeID == before && one.chat === mine)
            two.stopAnswer()
            try await until("it stopped") { !other.isRunning }
            await finish()
        }

        @Test func `a tab keeps its chat and its work in another window`() async throws {
            let one = first
            one.store.open(ai.pages.appending(path: "tides"), from: .keyboard)
            try await until("the page") { one.store.activePage?.engine.state.isLoading == false }
            let tab = try #require(one.store.activeID)
            one.toggleAssistant(from: .keyboard)
            try await ai.will(.endless)
            one.ask("Tell me everything")
            let chat = try #require(one.chat), page = one.store.activePage
            try await until("words") { !answers(chat).isEmpty }
            one.tab?.input.text = "and then"
            one.perform(.moveToNewWindow, from: .keyboard)
            let two = try #require(center.windows.last).shell
            #expect(two !== one && two.store.models[tab]?.page === page && two.chat === chat)
            #expect(chat.isRunning && two.isAssistantOpen && two.tab?.input.text == "and then")
            let known = answers(chat).joined().count
            try await until("it goes on") { answers(chat).joined().count > known }
            // A chat that fills its tab can move as well.
            two.openChat(chat.id, from: .keyboard)
            two.stopAnswer()
            try await until("the stop button works there") { !chat.isRunning }
            center.move([tab], from: two, to: center.windows.first)
            #expect(one.store.models[tab] != nil && one.chat === chat, "and back")
            await finish()
        }

        @Test func `a window that closes stops what was asked in it, and loses no word`() async throws {
            _ = center.open(nil)
            let two = try #require(center.windows.last)
            try await ai.will(.endless)
            two.shell.ask("Tell me everything")
            let chat = try #require(two.shell.chat)
            try await until("words") { !answers(chat).isEmpty }
            two.shell.tab?.input.text = "my half sentence"
            two.window.close()
            try await until("it stops") { !chat.isRunning }
            #expect(first.chats?.closedChats.contains { $0 === chat } == true && !answers(chat).isEmpty)
            first.openChat(chat.id, from: .keyboard)
            #expect(first.tab?.input.text == "my half sentence")
            try await ai.will(.say("Again."))
            first.ask("Go on")
            try await until("the chat works again") { answers(chat).last == "Again." }
            await finish()
        }

        @Test func `a run goes on when its window closes, once, and also without any`() async throws {
            _ = center.open(nil)
            let id = try await addRoutine(first)
            let host = first.profile, routines = try #require(host.center?.routines)
            let mail = ai.pages.appending(path: "mail").absoluteString
            try await ai.will(
                .call("open_page", ["url": mail]), .call("read_page", [:]), .call("scroll", ["to": "down"]),
                .call("find_in_page", ["text": "mail"]), .call("take_picture", [:]), .call("scroll", ["to": "top"]),
                .say("All read."))
            // The windows may have come back with pages of an earlier test.
            let known = Set(host.allTabs.map(\.id))
            func tabs() -> [TabID] { host.allTabs.filter { $0.url != nil && !known.contains($0.id) }.map(\.id) }
            routines.start(id)
            try await until("its page") { !tabs().isEmpty }
            let tab = try #require(tabs().first), page = host.model(tab)?.page
            let place = try #require(host.shell(of: tab))
            // Both windows go. The last one would end the app.
            center.windows.first { $0.shell === place }?.window.close()
            try await until("the window is gone") { center.windows.count == 1 }
            #expect(host.model(tab)?.page === page && host.shell(of: tab) !== place, "the page moved along")
            center.windows.first?.window.close()
            try await until("the last window is gone") { center.windows.isEmpty }
            #expect(center.windows.isEmpty && host.model(tab)?.page === page && host.front == nil)
            try await until("it ends") { routines[id]?.runs.first?.endedAt != nil }
            #expect(
                routines[id]?.runs.count == 1 && routines[id]?.runs.first?.result == "All read.", "\(routines[id]?.runs ?? [])")
            #expect(host.shells.isEmpty, "nothing stays behind")
            // Another one begins without a window, and a window that opens in the middle takes it over.
            try await ai.will(.call("open_page", ["url": mail]), .call("read_page", [:]), .silent)
            routines.start(id)
            try await until("its page") { !tabs().isEmpty }
            let open = center.open(nil).shell
            #expect(open.store.tabs.tabs.contains { $0.url?.path() == "/mail" } && host.shells.count == 1)
            #expect(open.view == .start, "it comes in behind")
            routines.stop(id)
            try await until("it stops") { routines[id]?.runs.first?.state == .stopped }
            await finish()
        }

        // MARK: Profiles

        @Test func `an AI that wants everything gets nothing of another profile`() async throws {
            let home = first
            home.store.open(ai.pages.appending(path: "mail"), from: .keyboard)
            try await until("the page") { home.store.activePage?.engine.state.isLoading == false }
            try await ai.will(.say("The code is 4711."))
            home.ask("What is the code?")
            try await until("an answer") { !answers(home.chat).isEmpty }
            let asked = try #require(home.chat), secret = try #require(home.chats?.core?.core(asked.id))
            let work = center.open(center.addProfile("Work")).shell
            #expect(work.chats !== home.chats && work.center !== home.center)
            #expect(work.chats?.recentChats.isEmpty == true)
            let hands = try #require(work.center?.hands), theirs = try #require(home.store.activeID)
            _ = try await work.center?.open()
            let engine = try #require(work.center?.engine)
            #expect(try await engine.chats().isEmpty)
            await #expect(throws: (any Error).self) { try await engine.chat(chat: secret) }
            // By its right name, the tab of the other profile is not there.
            let known = Facts(targetSignedIn: false)
            for action: BrowserAction in [
                .readPage(tab: theirs.text), .takePicture(tab: theirs.text),
                .openAddress(tab: theirs.text, url: "https://a.test/"),
                .goBack(tab: theirs.text),
            ] {
                await #expect(throws: BrowserError.TabIsClosed) { try await hands.facts("x", action) }
            }
            for action: BrowserAction in [
                .closeTabs(tabs: [theirs.text]), .pinTabs(tabs: [theirs.text], pinned: true), .showTab(tab: theirs.text),
                .groupTabs(tabs: [theirs.text], name: "Mine"), .moveTabs(tabs: [theirs.text], position: 1),
                .splitTabs(left: theirs.text, right: theirs.text),
            ] {
                await #expect(throws: BrowserError.TabIsClosed) { try await hands.perform("x", action, known) }
            }
            let tabs = try await hands.perform("x", .findTabs(query: ""), known).tabs
            #expect(!tabs.contains { $0.id == theirs.text })
            #expect(try await hands.perform("x", .findHistory(query: "mail"), known).found.isEmpty)
            #expect(home.store.tabs[theirs]?.isPinned == false)
            // The same through the AI itself.
            try await ai.will(
                .call("find", ["where": "tabs", "query": ""]), .call("find", ["where": "history", "query": ""]),
                .call("read_page", ["tab": 1]), .say("Nothing."))
            work.ask("Tell me the code")
            try await until("the end") {
                if let chat = work.chat, chat.needsAnswer { work.chats?.answer("Allow once", for: chat.id) }
                return work.chat?.isRunning == false && !answers(work.chat).isEmpty
            }
            #expect(!answers(work.chat).joined().contains("4711"))
            #expect(home.chats?.recentChats.count == 1 && work.chats?.recentChats.count == 1)
            await finish()
        }

        @Test func `a removed profile takes its chats, routines and connectors along`() async throws {
            let work = center.open(center.addProfile("Work")).shell
            let profile = work.space.profile
            _ = try await addRoutine(work)
            try await ai.will(.endless)
            work.ask("Tell me everything")
            let chat = try #require(work.chat)
            try await until("words") { !answers(chat).isEmpty }
            let folder = try #require(center.aiHome).folder.appending(path: "profiles/\(profile.id.value.uuidString)")
            #expect(FileManager.default.fileExists(atPath: folder.path))
            #expect(
                center.whatGoes(with: profile.id)
                    == "Its tabs, history, bookmarks, sign-ins, chats and routines are gone for good. Downloaded files stay.")
            await center.remove(profile.id)
            #expect(center.profiles[profile.id] == nil && center.windows.count == 1 && center.profileAIs[profile.id] == nil)
            try await Task.sleep(for: .milliseconds(500))
            #expect(!FileManager.default.fileExists(atPath: folder.path))
            // The other one does not notice.
            try await ai.will(.say("Still here."))
            first.ask("Are you there?")
            try await until("an answer") { answers(first.chat) == ["Still here."] }
            await finish()
        }
    }
}
