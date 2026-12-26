import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

/// Tests with which a site wants to know that a person is there. All of them are made up and come from this Mac.
extension AppTests {
    @Suite struct SolveTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let ai = PretendAI.shared

        init() {
            (shell, window) = testWindow(engine: WebKitEngine(), ai: .temporary(api: ai.api))
            shell.ai.set(.all)
            // No other test has a page that asks for a person.
            BrowserHands.checkPause = .milliseconds(50)
        }

        private var checks: PersonChecks { get throws { try #require(shell.chats?.checks) } }
        private var panel: CheckPanel? { (shell.stage as? StageView)?.checkPanel }
        private var card: ChatRequest? {
            guard case .request(let request) = shell.chat?.entries.last?.content, request.answer == nil else { return nil }
            return request
        }

        /// AI opens the page in a tab of its own, while the person reads another one.
        private func begin() async throws {
            let mine = shell.store.open(ai.pages.appending(path: "page/1"), from: .keyboard)
            try await until("the person's page") { shell.store.models[mine]?.page?.engine.state.title.isEmpty == false }
            try await ai.will([
                .call("open_page", ["url": ai.pages.appending(path: "hands/wall").absoluteString]), .call("read_page", [:]),
                .say("Read it."),
            ])
            shell.ask("Look at the shop")
            try await until("the card", sees: { "\(shell.chat?.entries.map(\.content) as Any)" }) {
                if case .personCheck = card?.kind { true } else { false }
            }
        }

        private func solve() async throws {
            let tab = try #require(try checks.items.first?.tab)
            let page = try #require(shell.store.models[tab]?.page?.engine as? any PageActions)
            _ = try? await page.run("location.href = '/page/2'; return '';", [:])
        }

        @Test func `the task goes on by itself when the person has done the test`() async throws {
            try await begin()
            guard case .personCheck(let words) = card?.kind else { return }
            #expect(words.maker == "Cloudflare" && words.times == 1)
            #expect(panel == nil, "it never opens by itself")
            try await solve()
            try await until("the end") { shell.chat?.isRunning == false }
            #expect(try checks.items.isEmpty)
            #expect(try await ai.seen().contains("Reef map"))
            await shell.profile.end()
        }

        @Test func `the small window shows the real page over the person's, and leaves both as they were`() async throws {
            try await begin()
            let mine = shell.store.activeID, item = try #require(try checks.items.first)
            let view = try #require(shell.store.models[item.tab]?.page?.engine.view), size = view.frame.size
            let before = try #require(shell.store.activePage?.engine.view.frame)
            try checks.solve(item.chat, in: shell)
            let panel = try #require(panel)
            #expect(view.isDescendant(of: panel) && view.frame.size == size, "the site sees no other window")
            #expect(shell.store.activeID == mine && shell.store.activePage?.engine.view.frame == before)
            // The button stands at the left edge of a wide page.
            try await until("the place of the button", sees: { "\((try? checks.items) as Any)" }) {
                (try? self.checks)?.items.first?.place != nil
            }
            await window.rest()
            let place = try #require(try checks.items.first?.place)
            let hole = try #require(view.superview)
            #expect(hole.bounds.contains(view.convert(place, to: hole)), "the button can be pressed")
            #expect(panel.frame.minX >= 0 && window.contentView!.bounds.contains(panel.frame))
            #expect(
                shell.chat?.isRunning == true && shell.chat?.isPaused == false)

            // Escape puts it away. The test still waits.
            window.sendEvent(
                try #require(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                        context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
            )
            let left = try checks.items.count
            #expect(self.panel == nil && left == 1 && !view.isDescendant(of: panel))
            try checks.solve(item.chat, in: shell)
            try await solve()
            try await until("it is gone") { self.panel == nil }
            try await until("the end") { shell.chat?.isRunning == false }
            await shell.profile.end()
        }

        @Test func `the person can leave the site`() async throws {
            try await begin()
            let item = try #require(try checks.items.first)
            try checks.solve(item.chat, in: shell)
            try checks.skip()
            try await until(
                "the end",
                sees: {
                    "\((try? checks.openID) as Any) \((try? checks.items) as Any) \(shell.chat?.entries.map(\.content) as Any)"
                }
            ) { shell.chat?.isRunning == false }
            #expect(panel == nil)
            #expect(try await ai.seen().contains("Do not try this site again"))
            await shell.profile.end()
        }

        @Test func `AI presses nothing in a test`() async throws {
            let tab = shell.store.open(ai.pages.appending(path: "hands/check/letters"), from: .keyboard)
            try await until("the page") { shell.store.models[tab]?.page?.engine.state.title == "check letters" }
            try await ai.will([
                .call("read_page", [:]), .call("type_text", ["element": "Letters in the captcha", "text": "XK4P"]),
                .say("I cannot."),
            ])
            shell.ask("Sign me up")
            try await until("the end") { shell.chat?.isRunning == false }
            let page = try #require(shell.store.activePage?.engine as? any PageActions)
            #expect(try await page.run("return document.querySelector('[name=captcha_code]').value;", [:]) == "")
            #expect(try await ai.seen().contains("Only the person does it"))
            await shell.profile.end()
        }
    }
}
