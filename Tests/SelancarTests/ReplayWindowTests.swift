import AppKit
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

/// Replay as the page of a tab: where it opens, what its buttons lead to, and what is left when it goes.
extension AppTests {
    @Suite struct ReplayWindowTests {
        private let center = WindowCenter()
        private let ai = PretendAI.shared

        // MARK: Helpers

        private func start() async throws -> ShellModel {
            Preferences.useScratch()
            center.aiHome = .temporary(api: ai.api)
            center.motion.override(.reduced)
            await center.start()
            let shell = try #require(center.windows.first).shell
            shell.ai.set(.all)
            try await open("page/1", in: shell)
            return shell
        }

        @discardableResult
        private func open(_ path: String, in shell: ShellModel) async throws -> TabID {
            let tab = shell.store.open(ai.pages.appending(path: path), from: .keyboard)
            try await until("the page \(path)") { shell.store.models[tab]?.page?.engine.state.isLoading == false }
            return tab
        }

        /// A chat that opened and read one page, and its Replay.
        private func replay(_ path: String = "page/2", in shell: ShellModel) async throws -> (chat: ChatModel, model: ReplayModel)
        {
            try await ai.will(
                .call("open_page", ["url": ai.pages.appending(path: path).absoluteString]), .call("read_page", [:]),
                .say("Done with it."))
            shell.openList(from: .keyboard)
            // The site is allowed because the page of the person is part of the question.
            shell.input?.includesPage = true
            shell.ask("Look around")
            let chat = try #require(shell.chat)
            try await until("the end of the task") { !chat.isRunning && shell.canReplay(chat) }
            shell.replay(chat)
            try await until("Replay") { shell.replay != nil }
            let model = try #require(shell.replay)
            try await until("the steps", sees: { model.frames }) { model.frames.count > 1 }
            return (chat, model)
        }

        private func end() async {
            await center.prepareToQuit()
            for window in Set(center.windows.map(\.window)) { window.orderOut(nil) }
            center.windows.forEach { $0.shell.shutDown() }
        }

        private func window(of shell: ShellModel) throws -> BrowserWindow {
            try #require(center.windows.first { $0.shell === shell }).window
        }

        private func pages(_ path: String, in shell: ShellModel) -> [BrowserTab] {
            shell.store.tabs.all.filter { $0.url?.path() == "/" + path }
        }

        private func replays(in shell: ShellModel) -> [BrowserTab] { shell.store.tabs.tabs.filter { $0.url?.isReplay == true } }

        // MARK: Its tab

        @Test func `Replay is one tab, with the chat beside it`() async throws {
            let shell = try await start(), (chat, model) = try await replay(in: shell)
            #expect(replays(in: shell).count == 1 && shell.view == .page && shell.chat === chat)
            // However often it is asked for, also from another tab.
            shell.replay(chat)
            shell.store.select(try #require(pages("page/1", in: shell).first).id, from: .keyboard)
            shell.replay(chat)
            #expect(replays(in: shell).count == 1 && shell.replay === model)
            await end()
        }

        @Test func `a step of the chat opens the film at that step`() async throws {
            let shell = try await start(), (chat, model) = try await replay(in: shell)
            let last = try #require(model.frames.last)
            shell.closeReplay()
            shell.replay(chat, at: last.id)
            try await until("the step") { shell.replay?.frame?.id == last.id }
            #expect(shell.replay !== model)
            await end()
        }

        @Test func `a private window has none, and its page says so`() async throws {
            let shell = try await start(), (_, model) = try await replay(in: shell)
            let hidden = center.openPrivate(from: shell.space).shell
            hidden.store.open(ReplayAddress.of(model.chat), from: .keyboard)
            #expect(hidden.ownTab is ReplayTab && hidden.replay == nil)
            await end()
        }

        @Test func `a page cannot find or print in it, and no small picture is made of it`() async throws {
            let shell = try await start(), _ = try await replay(in: shell)
            #expect(!shell.isAvailable(.find) && !shell.isAvailable(.printPage) && !shell.isAvailable(.takePicture))
            #expect(await shell.ownTab?.snapshot() == nil)
            await end()
        }

        // MARK: Its buttons

        @Test func `Open Page goes to the tab that still has the page, and closing it leads back to the step`() async throws {
            let shell = try await start(), (_, model) = try await replay(in: shell)
            let url = try #require(model.frames.compactMap(\.url).first), before = shell.store.tabs.all.count
            #expect(pages("page/2", in: shell).count == 1)
            model.go(to: 1)
            model.togglePlay()
            shell.openFromReplay(url, model)
            shell.openFromReplay(url, model)
            #expect(!model.isPlaying && shell.view == .page && shell.store.tabs.active?.url?.path() == "/page/2")
            #expect(shell.store.tabs.all.count == before, "it was open already")
            shell.closeTabs([try #require(shell.store.activeID)], from: .keyboard)
            #expect(shell.replay === model && model.index == 1)
            await end()
        }

        @Test func `a page that was closed opens in one new tab beside Replay, however often it is clicked`() async throws {
            let shell = try await start(), (chat, model) = try await replay(in: shell)
            let url = try #require(model.frames.compactMap(\.url).first)
            shell.closeTabs(pages("page/2", in: shell).map(\.id), from: .keyboard)
            shell.replay(chat)
            #expect(pages("page/2", in: shell).isEmpty)
            for _ in 0..<3 { shell.openFromReplay(url, model) }
            #expect(pages("page/2", in: shell).count == 1 && shell.store.tabs.active?.url == url)
            let tabs = shell.store.tabs.tabs.map(\.id), from = try #require(replays(in: shell).first).id
            #expect(tabs.firstIndex(of: try #require(shell.store.activeID)) == tabs.firstIndex(of: from).map { $0 + 1 })
            // Back in Replay it is the same tab again.
            shell.replay(chat)
            shell.openFromReplay(url, model)
            #expect(pages("page/2", in: shell).count == 1)
            shell.closeTabs(pages("page/2", in: shell).map(\.id), from: .keyboard)
            #expect(shell.replay === model)
            await end()
        }

        @Test func `a window of another profile has nothing of it`() async throws {
            let shell = try await start(), (_, model) = try await replay(in: shell)
            let window = try window(of: shell), work = center.addProfile("Work")
            center.show(work.id, in: window, from: .keyboard)
            let other = window.shell
            other.ai.set(.all)
            other.store.open(ReplayAddress.of(model.chat), from: .keyboard)
            let theirs = try #require(other.replay)
            await theirs.read()
            #expect(theirs.hasRead && theirs.frames.isEmpty && theirs.title.isEmpty)
            await end()
        }

        // MARK: What is left when it goes

        @Test func `closing the tab stops playing and keeps what was being written`() async throws {
            let shell = try await start(), (chat, model) = try await replay(in: shell)
            let step = try #require(model.frame?.id)
            model.togglePlay()
            model.beginDraft()
            model.draft?.text = "It took the wrong page"
            shell.closeReplay()
            #expect(!model.isPlaying && model.draft == nil && shell.replay == nil)
            shell.replay(chat)
            try await until("Replay") { shell.replay != nil }
            let again = try #require(shell.replay)
            try await until("the words") { again.frames.first { $0.id == step }?.kept?.note == "It took the wrong page" }
            await end()
        }

        @Test func `going to another step while writing keeps the words at their step`() async throws {
            let shell = try await start(), (_, model) = try await replay(in: shell)
            model.beginDraft()
            model.draft?.text = "Not this one"
            model.go(to: 1)
            #expect(model.draft == nil && model.index == 1)
            try await until("the words") { model.frames[0].kept?.note == "Not this one" }
            #expect(model.frames[1].kept?.note == nil && model.index == 1)
            // Only Cancel throws them away.
            model.beginDraft()
            model.draft?.text = "Never mind"
            model.draft = nil
            model.go(to: 0)
            #expect(model.frames[1].kept?.note == nil)
            await end()
        }

        @Test func `another tab in front stops the film`() async throws {
            let shell = try await start(), (_, model) = try await replay(in: shell)
            model.togglePlay()
            shell.store.select(try #require(pages("page/1", in: shell).first).id, from: .keyboard)
            try await until("the film to stop", sees: { "\(shell.view) \(shell.store.activePage?.url?.path() ?? "")" }) {
                !model.isPlaying
            }
            await end()
        }

        @Test func `deleting the chat closes its Replay, and nothing of it is written again`() async throws {
            let shell = try await start(), (chat, model) = try await replay(in: shell)
            let replays = model.replays
            model.beginDraft()
            model.draft?.text = "Gone with it"
            shell.deleteChat(chat.id)
            try await until("the tab to close") { self.replays(in: shell).isEmpty }
            #expect(model.frames.isEmpty && model.player.pictures.small.isEmpty)
            await replays.keep(ReplayStep(id: "late"), Data([1]), of: model.chat, in: model.profile)
            await replays.note("late", on: "late", of: model.chat, in: model.profile)
            #expect(await replays.files?.steps(of: model.chat, in: model.profile).isEmpty == true)
            await end()
        }

        @Test func `the arrow keys go through the steps from the first moment, and after writing`() async throws {
            let shell = try await start(), (_, model) = try await replay(in: shell)
            let window = try window(of: shell)
            func arrow() throws {
                let right = String(UnicodeScalar(NSRightArrowFunctionKey)!)
                window.sendEvent(
                    try #require(
                        NSEvent.keyEvent(
                            with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad], timestamp: 0,
                            windowNumber: window.windowNumber, context: nil, characters: right,
                            charactersIgnoringModifiers: right,
                            isARepeat: false, keyCode: 124)))
            }
            try await until("the keyboard") { window.firstResponder !== window }
            try arrow()
            try await until("the next step") { model.index == 1 }
            model.go(to: 0)
            model.beginDraft()
            try await until("the field") { window.firstResponder is NSTextView }
            model.draft = nil
            try await until("the keyboard again") { !(window.firstResponder is NSTextView) && window.firstResponder !== window }
            try arrow()
            try await until("the next step again") { model.index == 1 }
            await end()
        }
    }
}
