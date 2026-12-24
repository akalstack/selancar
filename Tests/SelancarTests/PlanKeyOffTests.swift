import SelancarAI
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

/// Each AI with its plan, with a key, or off.
extension AppTests {
    @Suite struct PlanKeyOffTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let center: AICenter

        init() async throws {
            (shell, window) = testWindow(ai: .temporary(api: PretendAI.shared.api))
            center = try #require(shell.center)
            _ = try await center.open()
            await center.look()
        }

        private func claude(_ way: AISource.Way = .signIn, hasKey: Bool = false) -> AISource {
            var source = AISource(provider: .claude, name: "Claude", isReady: way != .off)
            source.models = [.init(id: "opus", name: "Opus 9", isDefault: true)]
            (source.way, source.hasKey) = (way, hasKey)
            if way == .signIn { source.usage = [.init(name: "5 hours", percent: 32)] }
            return source
        }

        @Test func `the row and the list say who pays, and only the end of a key`() {
            func line(_ source: AISource, _ end: String? = nil) -> String {
                AIList.line(of: source, keyEnd: end, isLooking: false)
            }
            #expect(line(claude()) == "Your Claude plan · 5 hours 32% used")
            #expect(line(claude(.key, hasKey: true), "4711") == "API key ending in 4711")
            #expect(line(claude(.off)) == "Off")
            #expect(AIList.usage(of: claude()) == "5 hours 32% used", "without a key there is nothing to tell apart")
            #expect(AIList.usage(of: claude(hasKey: true)) == "Plan · 5 hours 32% used")
            #expect(AIList.usage(of: claude(.key, hasKey: true)) == "API key")
        }

        @Test func `a chat that needs OpenCode offers it with its size, and nothing is fetched by itself`() async throws {
            #expect(shell.title(of: .getOpenCode) == "Get OpenCode (114 MB)")
            let helper = center.shared.openCode
            #expect(helper.progress == nil && !helper.isHere && helper.state?.isComing == false)
        }

        @Test func `an AI that is off is in no list of models`() {
            let rows = AIList.rows([claude(.off)], isLooking: [], favorites: ["claude opus"], query: "")
            #expect(rows.map(\.kind) == [.addModel])
            #expect(AIList.rows([claude(.off)], isLooking: [], query: "opus").isEmpty)
        }

        @Test func `an app that is not on this Mac is only in Settings while another one can answer`() {
            var muse = AISource(provider: .muse, name: "Muse", problem: "Muse Code is not installed.")
            muse.isInstalled = false
            #expect(!AIList.rows([claude(), muse], isLooking: [], query: "").contains { $0.source?.provider == .muse })
            #expect(AIList.rows([muse], isLooking: [], query: "").first?.kind == .problem("Muse Code is not installed."))
            muse.isInstalled = true
            #expect(AIList.rows([claude(), muse], isLooking: [], query: "").contains { $0.source?.provider == .muse })
            // OpenCode does its work with a key.
            (muse.isInstalled, muse.isReady, muse.way) = (false, true, .key)
            #expect(!muse.isMissing)
        }

        @Test func `the three newer apps say what they need and where it is`() {
            for provider in [AIProvider.grokBuild, .antigravity, .muse] {
                #expect(AIModels.provider(of: AIModels.kind(of: provider)) == provider)
                #expect(provider.installPage?.scheme == "https" || center.shared.programs[provider] != nil)
            }
            #expect(
                AIProvider.antigravity.planNote?.contains("Google") == true && AIProvider.muse.planNote?.contains("Meta") == true)
        }

        @Test func `an app is turned off and on again without starting it`() async throws {
            await center.setOn(false, .codex)
            #expect(center.sources.first { $0.provider == .codex }?.isOff == true)
            #expect(center.shared.way(of: .codex) == .off && center.shared.way(of: .claude) == .signIn)
            await center.setOn(true, .codex)
            #expect(center.shared.way(of: .codex) == .signIn)
        }

        @Test func `a chat with an AI that is off says so, and goes on after Turn on`() async throws {
            let ai = try #require(center.defaultChoice), id = try #require(ai.connection)
            await center.setOn(false, api: id)
            #expect(center.defaultChoice == ai, "nobody else steps in")
            #expect(center.problem(with: .routines)?.contains("is off") == true)

            try await PretendAI.shared.will(.say("Hello again."))
            shell.ask("Are you there?")
            try await until("the end") { shell.chat?.entries.last?.offers.contains(.turnOn) == true }
            let chat = try #require(shell.chat), offers = try #require(chat.entries.last?.offers)
            #expect(shell.possible(offers, in: chat) == [.turnOn, .otherAI])
            let seen = try await PretendAI.shared.seen()
            #expect(!seen.contains("Are you there?"))

            shell.take(.turnOn, in: chat.id)
            try await until("the answer") {
                chat.entries.contains { if case .answer(let text) = $0.content { text.contains("Hello again.") } else { false } }
            }
            #expect(center.sources.first { $0.connection == id }?.isOff == false)
        }

        @Test func `a key is only offered where there is one`() async throws {
            let entry = try #require(
                Transcript.entry(.failed(problem: Problem(kind: .limitReached, text: "Used up", resetsAt: nil))))
            #expect(entry.offers == [.useKey, .otherAI])
            try await PretendAI.shared.will(.say("Yes."))
            shell.ask("Anything")
            try await until("the chat") { shell.chat?.isRunning == false }
            #expect(shell.possible(entry.offers, in: try #require(shell.chat)) == [.otherAI])
        }

        @Test func `Settings has a row and a switch for each app`() async throws {
            let tree = await AccessibilityTree.checkWindow(
                "Plan, key or off",
                SettingsView(shell: shell, center: WindowCenter(), model: SettingsModel(.ai)).frame(width: 900, height: 3000)
                    .environment(shell.motion))
            for app in ["Claude", "Codex", "OpenCode", "Grok Build", "Antigravity", "Muse"] {
                #expect(tree.has("CheckBox", app) || tree.has("Switch", app), "\(tree)")
            }
        }
    }
}
