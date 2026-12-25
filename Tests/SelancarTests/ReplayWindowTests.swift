import AppKit
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

/// The window of Replay beside the browser: what its buttons lead to, and what is left when it goes.
extension AppTests {
    @Suite struct ReplayWindowTests {
        private let center = WindowCenter()
        private let ai = PretendAI.shared
        private let panel = PanelWindow.ofReplay()

        // MARK: Helpers

        private func start() async throws -> ShellModel {
            Preferences.useScratch()
            center.aiHome = .temporary(api: ai.api)
            center.motion.override(.reduced)
            center.prepare = { [panel] in panel.takeReplay(of: $0.shell) }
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
            let model = try #require(shell.replay)
            try await until("the steps", sees: { model.frames }) { model.frames.count > 1 }
            return (chat, model)
        }

        private func end() async {
            shellsEnd()
            await center.prepareToQuit()
            for window in Set(center.windows.map(\.window)) { window.orderOut(nil) }
            center.windows.forEach { $0.shell.shutDown() }
        }
        private func shellsEnd() { center.windows.forEach { $0.shell.closeReplay() } }

        private func window(of shell: ShellModel) throws -> BrowserWindow {
            try #require(center.windows.first { $0.shell === shell }).window
        }

        private func pages(_ path: String, in shell: ShellModel) -> [BrowserTab] {
            shell.store.tabs.all.filter { $0.url?.path() == "/" + path }
        }

        // MARK: Its buttons

        @Test func `Open Page closes Replay and goes to the tab that still has the page`() async throws {
            let shell = try await start(), (_, model) = try await replay(in: shell)
            let url = try #require(model.frames.compactMap(\.url).first), before = shell.store.tabs.all.count
            #expect(panel.isOpen && pages("page/2", in: shell).count == 1)
            model.togglePlay()
            shell.openFromReplay(url, model)
            shell.openFromReplay(url, model)
            #expect(!panel.isOpen && shell.replay == nil && !model.isPlaying)
            #expect(shell.view == .page && shell.store.tabs.active?.url?.path() == "/page/2")
            #expect(shell.store.tabs.all.count == before, "it was open already")
            await end()
        }

        @Test func `a page that was closed opens in one new tab, however often it is clicked`() async throws {
            let shell = try await start(), (chat, model) = try await replay(in: shell)
            let url = try #require(model.frames.compactMap(\.url).first)
            shell.closeTabs(pages("page/2", in: shell).map(\.id), from: .keyboard)
            #expect(pages("page/2", in: shell).isEmpty)
            for _ in 0..<3 { shell.openFromReplay(url, model) }
            #expect(pages("page/2", in: shell).count == 1 && shell.store.tabs.active?.url == url)
            // Also from a Replay that is opened again.
            shell.replay(chat)
            shell.openFromReplay(url, try #require(shell.replay))
            #expect(pages("page/2", in: shell).count == 1 && !panel.isOpen)
            await end()
        }

        @Test func `the page opens in the profile of the chat, also when the window shows another one`() async throws {
            let shell = try await start(), (_, model) = try await replay(in: shell)
            let url = try #require(model.frames.compactMap(\.url).first), window = try window(of: shell)
            let work = center.addProfile("Work")
            center.show(work.id, in: window, from: .keyboard)
            let other = window.shell, tabs = other.store.tabs
            #expect(other !== shell && panel.isOpen)
            shell.openFromReplay(url, model)
            #expect(window.shell === shell && shell.store.tabs.active?.url == url && !panel.isOpen)
            #expect(other.store.tabs == tabs, "nothing opens in there")
            await end()
        }

        @Test func `the window comes back out of the Dock for the page`() async throws {
            let shell = try await start(), (_, model) = try await replay(in: shell)
            let url = try #require(model.frames.compactMap(\.url).first), window = try window(of: shell)
            window.miniaturize(nil)
            try await until("the window in the Dock") { window.isMiniaturized }
            shell.openFromReplay(url, model)
            try await until("the window again") { !window.isMiniaturized && window.isVisible }
            #expect(!panel.isOpen)
            await end()
        }

        // MARK: What is left when it goes

        @Test func `closing the window stops playing and keeps what was being written`() async throws {
            let shell = try await start(), (chat, model) = try await replay(in: shell)
            let step = try #require(model.frame?.id)
            model.beginDraft()
            model.draft?.text = "It took the wrong page"
            model.togglePlay()
            shell.closeReplay()
            #expect(!model.isPlaying && model.draft == nil && shell.replay == nil)
            shell.replay(chat)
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

        @Test func `Replay of a second chat takes the place of the first, which stops`() async throws {
            let shell = try await start(), (_, first) = try await replay(in: shell)
            first.togglePlay()
            shell.closePanel(from: .keyboard)
            let (_, second) = try await replay("page/3", in: shell)
            #expect(!first.isPlaying && shell.replay === second && panel.isOpen)
            #expect(second.frames.contains { $0.url?.path() == "/page/3" })
            await end()
        }

        @Test func `deleting the chat closes its Replay, and nothing of it is written again`() async throws {
            let shell = try await start(), (chat, model) = try await replay(in: shell)
            let replays = model.replays
            model.beginDraft()
            model.draft?.text = "Gone with it"
            shell.deleteChat(chat.id)
            try await until("the window to close") { !panel.isOpen }
            #expect(model.frames.isEmpty && model.picture == nil && shell.replay == nil)
            await replays.keep(ReplayStep(id: "late"), Data([1]), of: model.chat, in: model.profile)
            await replays.note("late", on: "late", of: model.chat, in: model.profile)
            #expect(await replays.files?.steps(of: model.chat, in: model.profile).isEmpty == true)
            await end()
        }

        @Test func `the arrow keys go through the steps from the first moment, and after writing`() async throws {
            let shell = try await start(), (_, model) = try await replay(in: shell)
            let window = try #require(NSApp.windows.first { $0.title == "Replay" && $0.isVisible })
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
            #expect(model.index == 1)
            model.go(to: 0)
            model.beginDraft()
            try await until("the field") { window.firstResponder is NSTextView }
            model.draft = nil
            try await until("the keyboard again") { !(window.firstResponder is NSTextView) && window.firstResponder !== window }
            try arrow()
            #expect(model.index == 1)
            await end()
        }
    }
}
