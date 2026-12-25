import AppKit
import SelancarAI
import SelancarCore
import Testing

@testable import Selancar

extension AppTests {
    /// With the core and a pretend AI.
    @Suite struct DrawingChatTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let ai = PretendAI.shared

        init() {
            (shell, window) = testWindow(ai: .temporary(api: ai.api))
            shell.ai.set(.all)
        }

        private var questions: [String] {
            (shell.chat?.entries ?? []).compactMap { if case .question(let text) = $0.content { text } else { nil } }
        }

        private func end(after count: Int) async throws {
            try await until("the end") { questions.count == count && shell.chat?.isRunning == false }
        }

        @Test func `AI tries once more when its diagram cannot be read, and not again after that`() async throws {
            let bad = "```mermaid\nflowchart TD\nA -->\n```"
            try await ai.will(.say(bad), .say(bad))
            shell.ask("Draw how tea is made")
            try await end(after: 2)
            #expect(questions[1].contains("Line 2") && shell.chat?.entries.last(where: \.isQuestion)?.asksToDrawAgain == true)
            try await Task.sleep(for: .milliseconds(300))
            #expect(questions.count == 2)
            await shell.profile.end()
        }

        @Test func `a wish changes the same diagram, and Undo goes back`() async throws {
            try await ai.will(
                .say("```mermaid\nflowchart TD\nA --> B\n```"), .say("Here:\n```mermaid\nflowchart TD\nA --> B:::red\n```"))
            shell.ask("Draw two things")
            try await end(after: 1)
            let source = "flowchart TD\nA --> B", chat = try #require(shell.chat)
            let model = LargeDiagramModel(source, try Diagram(reading: source), chat: chat.id, chats: shell.chats!, shell: shell)
            model.draft = "make the second one red"
            model.change()
            #expect(model.isChanging)
            try await until("the new one") { !model.isChanging }
            #expect(
                model.versions.count == 2 && model.now.source.contains(":::red")
                    && questions[1] == "Change the diagram: make the second one red")
            model.undo()
            #expect(model.now.source == source && model.canRedo && !model.canUndo)
            await shell.profile.end()
        }
    }
}
