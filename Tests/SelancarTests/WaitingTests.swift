import AppKit
import SelancarAI
import SelancarCore
import SelancarWebKit
import Testing

@testable import Selancar

/// Messages sent while AI works: now or when it is done, the keys for both, and the list above the input.
extension AppTests {
    @Suite struct WaitingTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let ai = PretendAI.shared
        private var text: InputTextView { window.stage.input.text }
        private var input: InputModel { get throws { try #require(shell.input) } }

        init() {
            (shell, window) = testWindow(engine: WebKitEngine(), ai: .temporary(api: ai.api))
            shell.ai.set(.all)
        }

        private func finish() async { await shell.profile.end() }

        /// A chat whose AI writes without an end.
        private func atWork() async throws -> ChatModel {
            try await ai.will(.endless)
            shell.ask("Tell me a story")
            let chat = try #require(shell.chat)
            try await until("AI writes") { chat.isRunning && chat.entries.last?.isAnswer == true }
            window.makeFirstResponder(text)
            return chat
        }

        private func type(_ words: String) { text.insertText(words, replacementRange: text.selectedRange()) }

        private func key(_ code: UInt16, _ characters: String = "\r", _ modifiers: NSEvent.ModifierFlags = []) throws {
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
                ))
            if !modifiers.contains(.command) || !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
        }

        private func waits(_ chat: ChatModel) -> [String] { chat.waiting.messages.map(\.text) }
        private func asked(_ chat: ChatModel) -> [String] {
            chat.entries.compactMap { if case .question(let text) = $0.content { text } else { nil } }
        }

        // MARK: Keys

        @Test(arguments: [false, true]) func `Return and Command-Return are the two ways to send while AI works`(
            _ whenDone: Bool
        ) async throws {
            shell.look.setSendsWhenDone(whenDone)
            defer { shell.look.setSendsWhenDone(false) }
            let chat = try await atWork()
            type("With Return")
            try key(36)
            type("With Command")
            try key(36, "\r", .command)
            let (now, later) = whenDone ? ("With Command", "With Return") : ("With Return", "With Command")
            try await until("both are on their way") { waits(chat) == [later] && asked(chat).contains(now) }
            #expect(text.string.isEmpty)
            await finish()
        }

        @Test func `with Return for new lines, Command-Return sends and Shift-Command-Return waits`() async throws {
            shell.look.setReturnMakesNewLine(true)
            defer { shell.look.setReturnMakesNewLine(false) }
            let chat = try await atWork()
            type("One")
            try key(36)
            type("two")
            #expect(text.string == "One\ntwo")
            try key(36, "\r", .command)
            type("Later")
            try key(36, "\r", [.command, .shift])
            try await until("both are on their way") { waits(chat) == ["Later"] && asked(chat).contains("One\ntwo") }
            await finish()
        }

        @Test func `half a word of an input method is never sent`() async throws {
            let chat = try await atWork()
            text.setMarkedText("にほ", selectedRange: NSRange(location: 2, length: 0), replacementRange: text.selectedRange())
            try key(36, "\r", .command)
            #expect(waits(chat).isEmpty && asked(chat).count == 1)
            await finish()
        }

        // MARK: The list

        @Test func `after Stop the messages stay, and Delete all can be undone`() async throws {
            let chat = try await atWork()
            for words in ["One", "Two", "Three"] { shell.ask(words, waits: true) }
            try await until("they wait") { waits(chat) == ["One", "Two", "Three"] }
            #expect(chat.waiting.title == "3 send when AI is done")
            shell.stopAnswer()
            try await until("the list is paused") { !chat.isRunning && chat.waiting.isPaused }
            #expect(waits(chat) == ["One", "Two", "Three"])
            shell.deleteWaiting(chat.waiting.messages.map(\.id))
            try await until("they are gone") { chat.waiting.messages.isEmpty && shell.notice != nil }
            shell.notice?.action?.run()
            try await until("they are back") { waits(chat) == ["One", "Two", "Three"] && chat.waiting.isPaused }
            try await ai.will(.say("1"), .say("2"), .say("3"))
            shell.sendWaiting()
            try await until("all went out") { chat.waiting.messages.isEmpty && !chat.isRunning }
            #expect(asked(chat) == ["Tell me a story", "One", "Two", "Three"])
            await finish()
        }

        @Test func `the arrow up changes the last message, and what was typed comes back`() async throws {
            let chat = try await atWork()
            shell.ask("One", waits: true)
            shell.ask("Two", waits: true)
            try await until("they wait") { waits(chat).count == 2 }
            try key(126, "\u{F700}")
            #expect(try input.editing != nil)
            #expect(text.string == "Two")
            type(" more")
            try key(36)
            try await until("it is changed") { waits(chat) == ["One", "Two more"] }
            #expect(try input.editing == nil)
            #expect(text.string.isEmpty)

            type("My draft")
            shell.editWaiting(chat.waiting.messages[0].id)
            #expect(text.string == "One")
            try key(53, "\u{1B}")
            #expect(text.string == "My draft" && chat.isRunning, "Escape ends the change and not the work")
            await finish()
        }

        @Test func `a message can be moved, and its new place counts`() async throws {
            let chat = try await atWork()
            for words in ["One", "Two", "Three"] { shell.ask(words, waits: true) }
            try await until("they wait") { waits(chat).count == 3 }
            shell.moveWaiting(chat.waiting.messages[2].id, to: 0)
            #expect(waits(chat) == ["Three", "One", "Two"], "at once")
            let core = try #require(shell.chats?.core), id = try #require(core.core(chat.id))
            let engine = try await core.center.open()
            try await until("in the core too") {
                (try? await engine.chat(chat: id))?.waiting.map(\.text) == ["Three", "One", "Two"]
            }
            await finish()
        }

        // MARK: How it lies

        @Test(arguments: [760, 1280, 2560] as [CGFloat], [1, 3, 5])
        func `the list is right above the input and moves nothing else`(
            _ width: CGFloat, _ count: Int
        ) async throws {
            window.setContentSize(CGSize(width: width, height: 760))
            try await until("the AI core") { shell.chats?.core != nil }
            let chats = try #require(shell.chats)
            var chat = Chat(question: "Hello", at: .now)
            chat.finish(at: .now)
            chats.put(chat)
            shell.openChat(chat.id, from: .keyboard)
            await window.rest()
            let stage = window.stage, place = stage.input.frame
            chat.waiting = WaitingList((0..<count).map { .init(id: "\($0)", text: "Message \($0)") })
            chats.put(chat)
            await window.rest()
            let model = try #require(chats.models[chat.id])
            #expect(stage.input.frame == place, "the input stays")
            #expect(chat.waiting.rows(isOpen: false) == (count > 3 ? 0 : count))
            let closed = ChatStatus.height(model)
            #expect(shell.bottomHeight == stage.layout.chat().maxY - (place.minY - closed), "the text ends above it")
            guard count > 3 else { return }
            model.isWaitingOpen = true
            await window.rest()
            #expect(ChatStatus.height(model) > closed && stage.input.frame == place)
        }

        @Test func `Stop keeps its place when something is typed`() async throws {
            let chat = try await atWork()
            func buttons(_ view: NSView) -> [SpotView] {
                (view as? SpotView).map { [$0] } ?? view.subviews.flatMap(buttons)
            }
            func place(_ label: String) -> CGRect? {
                buttons(window.stage.input).first { $0.label.text == label }.map { $0.convert($0.bounds, to: nil) }
            }
            func stop() throws -> CGRect { try #require(place("Stop")) }
            let before = try stop()
            type("Hello")
            // The answer is still written, word by word, so the window as a whole has no rest here.
            try await until("the buttons to send") { place("Send now") != nil }
            #expect(try stop() == before && chat.isRunning)
            await finish()
        }
    }
}
