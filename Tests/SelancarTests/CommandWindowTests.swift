import AppKit
import SelancarCore
import SelancarWebKit
import Testing

@testable import Selancar

/// The window for commands, and where the eye is led after Return.
extension AppTests {
    @Suite struct CommandWindowTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let ai = PretendAI.shared
        private var stage: StageView { window.stage }
        private var frame: CGRect { CommandBarView.openFrame(in: stage.layout, shell: shell) }

        init() {
            (shell, window) = testWindow(engine: WebKitEngine(), ai: .temporary(api: ai.api))
            shell.ai.set(.all)
            // What travels is what is tested here.
            shell.motion.override(.full)
        }

        private func page() async {
            _ = shell.store.open(ai.pages.appending(path: "bay"), from: .keyboard)
            await window.rest()
        }

        private func key(_ code: UInt16, _ characters: String) throws {
            window.sendEvent(
                try #require(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                        context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false,
                        keyCode: code)))
        }

        @Test func `the box stays where it is while its list changes`() async throws {
            await page()
            shell.openBar(.commands, from: .keyboard)
            let box = CommandBarView.inputFrame(in: stage.layout, shell: shell)
            for text in ["", "e", "zoom in", "xqzxqz", ""] {
                shell.bar.text = text
                try await until("the rows for “\(text)”") { shell.bar.search.isReady }
                #expect(CommandBarView.inputFrame(in: stage.layout, shell: shell) == box, "\(text)")
            }
            #expect(abs(box.midX - stage.bounds.midX) <= 1)
        }

        @Test func `letters typed right after the shortcut arrive`() async throws {
            await page()
            shell.openBar(.commands, from: .keyboard)
            for letter in ["w", "a", "v", "e"] { try key(0, letter) }
            try await until("the letters") { shell.bar.text == "wave" }
        }

        @Test func `an address is on its way before anything moves, and nothing stays behind`() async throws {
            await page()
            shell.openBar(.commands, from: .keyboard)
            let next = ai.pages.appending(path: "tide")
            shell.bar.text = next.absoluteString
            try await until("the rows") { shell.bar.search.isReady }
            shell.run(.go(.open(next)), from: .keyboard)
            #expect(shell.store.activePage?.url == next || shell.store.activePage?.isLoading == true)
            #expect(stage.hasFlight && !shell.bar.isOpen)
            try await until("it has arrived") { !stage.hasFlight }
        }

        @Test func `what is typed in a new tab goes up to the address`() async throws {
            shell.store.openNewTab(from: .keyboard)
            await window.rest()
            shell.input?.text = ai.pages.appending(path: "tide").absoluteString
            shell.submitInput()
            #expect(shell.view == .page && stage.hasFlight)
            try await until("it has arrived") { !stage.hasFlight }
        }

        @Test func `a question over a page becomes the bubble in the panel`() async throws {
            await page()
            shell.openBar(.commands, from: .keyboard)
            shell.bar.text = "Why do waves break?"
            shell.run(.go(.ask("Why do waves break?")), from: .keyboard)
            #expect(shell.hasPanel && !shell.bar.isOpen && !stage.deck.isEmpty)
            #expect(shell.chat?.entries.contains { $0.content == .question("Why do waves break?") } == true)
            try await until("it has arrived") { stage.deck.isEmpty }
        }

        @Test func `with less motion nothing flies`() async throws {
            await page()
            shell.motion.override(.reduced)
            shell.openBar(.commands, from: .keyboard)
            shell.run(.go(.open(ai.pages.appending(path: "tide"))), from: .keyboard)
            #expect(!stage.hasFlight && !shell.bar.isOpen)
        }

        @Test func `ten quick commands leave nothing on the screen`() async throws {
            await page()
            let before = stage.subviews.count
            for path in 0..<10 {
                shell.openBar(.commands, from: .keyboard)
                shell.run(.go(.open(ai.pages.appending(path: "page/\(path)"))), from: .keyboard)
            }
            #expect(stage.subviews.count <= before + 1, "only the last one is on its way")
            try await until("all are gone") { !stage.hasFlight && stage.subviews.count == before }
        }

        @Test func `a click beside it only closes it, and Escape gives the keyboard back`() async throws {
            await page()
            let holder = window.firstResponder
            shell.openBar(.commands, from: .keyboard)
            await window.rest()
            try key(53, "\u{1b}")
            try await until("it is closed") { !shell.bar.isOpen }
            #expect(window.firstResponder === holder)
            shell.openBar(.commands, from: .keyboard)
            await window.rest()
            let point = stage.convert(CGPoint(x: stage.layout.page.midX, y: stage.layout.page.maxY - 6), to: nil)
            let click = try #require(
                NSEvent.mouseEvent(
                    with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            #expect(window.handleClick(click) == nil && !shell.bar.isOpen, "the page never gets it")
        }
    }
}
