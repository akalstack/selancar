import SelancarCore
import Testing

@testable import Selancar

/// The step of setup with every AI.
extension AppTests {
    @Suite struct YourAIsTests {
        private let shell: ShellModel
        private let window: BrowserWindow

        init() { (shell, window) = testWindow(ai: .temporary(api: PretendAI.shared.api)) }

        private func source(_ provider: AIProvider, ready: Bool = false, _ trouble: AISource.Trouble? = nil) -> AISource {
            var source = AISource(provider: provider, name: provider.title, isInstalled: true, isReady: ready)
            (source.trouble, source.problem) = (trouble, ready ? nil : "A reason.")
            return source
        }

        @Test func `every state offers one thing to press`() {
            #expect(AIList.step(for: .claude, nil) == .toggle, "nobody has looked yet")
            #expect(AIList.step(for: .claude, source(.claude, ready: true)) == .toggle)
            #expect(AIList.step(for: .codex, source(.codex, .signedOut)) == .signIn)
            #expect(AIList.step(for: .codex, source(.codex, .signedOut), isSigningIn: true) == .stopSigningIn)
            #expect(AIList.step(for: .claude, source(.claude, .signedOut)) == .copy("claude"))
            #expect(AIList.step(for: .antigravity, source(.antigravity, .notAvailable)) == .nothing)
            var missing = source(.openCode)
            missing.isInstalled = false
            for provider in [AIProvider.openCode, .grokBuild, .antigravity] {
                missing.provider = provider
                #expect(AIList.step(for: provider, missing) == .get)
            }
            #expect(AIList.step(for: .grokBuild, source(.grokBuild, .signedOut)) == .signIn)
            #expect(AIList.step(for: .antigravity, source(.antigravity, .signedOut)) == .signIn)
            #expect(AIList.step(for: .openCode, missing, isGetting: true) == .stopGetting)
            for provider in [AIProvider.claude, .codex, .muse] {
                missing.provider = provider
                guard case .install(let page) = AIList.step(for: provider, missing) else {
                    Issue.record("\(provider) has no page")
                    continue
                }
                #expect(page.scheme == "https")
            }
            missing.way = .off
            #expect(AIList.step(for: .muse, missing) == .toggle, "it can be turned on again")
        }

        @Test func `one that is not available says so with the reason`() {
            let line = AIList.line(of: source(.antigravity, .notAvailable), keyEnd: nil, isLooking: false)
            #expect(line == "Not available yet. A reason.")
        }

        @Test func `those that work come first, and the others keep their order`() {
            var off = source(.codex, ready: true)
            off.way = .off
            let order = AIList.order(AICore.apps, known: [source(.muse, ready: true), off, source(.claude)])
            #expect(order == [.muse, .claude, .codex, .openCode, .grokBuild, .antigravity])
        }

        @Test func `setup shows all of them, and no AI skips the step both ways`() throws {
            #expect(shell.center != nil)
            let setup = SetupModel(shell: shell)
            while setup.step != .ai { setup.skip() }
            setup.skip()
            #expect(setup.step == .apps && Set(setup.apps) == Set(AICore.apps))
            setup.back()
            let count = setup.steps.count
            setup.choose(SetupModel.AIChoice.none)
            #expect(setup.steps.count == count - 1)
            setup.skip()
            #expect(setup.step == .search)
            setup.back()
            #expect(setup.step == .ai)
        }

        @Test func `the last row says what was found`() {
            #expect(AppsStep.found([], added: []).contains("Settings"))
            #expect(AppsStep.found(["Ollama"], added: ["Work", "Ollama"]) == "Found: Work, Ollama. Add more in Settings")
        }

        @Test func `new ones are told once`() {
            Preferences.store.removeObject(forKey: "knownAIApps")
            #expect(AICore.newApps() == [.grokBuild, .antigravity, .muse])
            AICore.rememberApps()
            #expect(AICore.newApps().isEmpty)
        }
    }
}
