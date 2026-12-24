import SelancarAI
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

/// Memory that tidies itself, as a person sees it. What of an answer holds is tested in the core.
extension AppTests {
    @Suite struct MemoryTidyingTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let center: AICenter
        private let ai = PretendAI()

        init() async throws {
            (shell, window) = testWindow(ai: .temporary(api: ai.api))
            center = try #require(shell.center)
            _ = try await center.open()
            await center.look()
        }

        private func remember(_ texts: [String]) async throws {
            for text in texts { try #require(await center.memory.add(text)) }
        }

        private let ten = ["Prefers window seats", "Window seats, please"] + (1...8).map { "Fact number \($0)" }
        private let joins = #"{"changes":[{"from":[1,2],"to":"Prefers window seats"}],"conflicts":[]}"#

        @Test func `it is tidied by itself, once, and the person can take it back`() async throws {
            try await remember(ten)
            try await ai.will(.say(joins))
            await center.memory.tidyIfDue(idle: 300, isSaving: false)
            #expect(center.memory.all.count == 9 && center.memory.tidied.summary == "10 became 9")
            #expect(center.memory.tidied.title() == "Tidied today")
            await center.memory.tidyIfDue(idle: 300, isSaving: false)
            #expect(center.memory.tidied.changes.count == 1, "not twice in a day")
            await center.memory.undoTidying(nil, true)
            #expect(Set(center.memory.all) == Set(ten) && center.memory.tidied.summary == "Everything is as it was before")
        }

        @Test func `nothing is tidied while the person works, on a weak battery, or when it is turned off`() async throws {
            try await remember(ten)
            await center.memory.tidyIfDue(idle: 5, isSaving: false)
            await center.memory.tidyIfDue(idle: 300, isSaving: true)
            center.changeSettings { $0.tidiesMemory = false }
            await center.memory.tidyIfDue(idle: 300, isSaving: false)
            #expect(center.memory.all.count == 10 && center.memory.tidied.lastAt == nil)
            #expect(MemoryTidyRows.footer(center) == "AI never changes your memories by itself.")
        }

        @Test func `the review shows what was joined, asks what does not fit, and undoes one change`() async throws {
            try await remember(["Prefers window seats", "Window seats, please", "Lives in Bandung", "Lives in Medan"])
            try await ai.will(
                .say(#"{"changes":[{"from":[1,2],"to":"Prefers window seats"}],"conflicts":[[3,4]]}"#))
            await center.memory.tidy()
            #expect(center.memory.tidied.summary == "4 became 3, and 1 question for you")
            let tree = await AccessibilityTree.checkWindow("What was tidied", TidyReview(memory: center.memory) {})
            #expect(tree.has("Button", "Lives in Bandung") && tree.has("Button", "Undo All"), "\(tree)")
            await center.memory.answer(try #require(center.memory.tidied.questions.first), "Lives in Medan")
            #expect(Set(center.memory.all) == ["Prefers window seats", "Lives in Medan"])
        }

        @Test func `asked for by hand, it says why it could not`() async throws {
            try await remember(ten)
            center.changeSettings {
                $0.modelsApart = true
                $0.quickAi = AiChoice(kind: .api, connection: "gone", model: "small", effort: nil, fast: false)
            }
            await center.memory.tidy()
            #expect(center.memory.problem?.contains("no longer there") == true && center.memory.all.count == 10)
            #expect(MemoryTidyRows.footer(center).hasPrefix("It waits"))
        }
    }
}
