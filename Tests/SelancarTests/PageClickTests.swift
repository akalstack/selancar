import AppKit
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

extension AppTests {
    /// Every click on a page has to arrive, whatever the window does around it. The page is made like one with a player:
    /// its button comes when the pointer moves, goes after three seconds, and lies in a shadow root over a video.
    @Suite struct PageClickTests {
        private let shell: ShellModel
        private let window: BrowserWindow

        init() {
            (shell, window) = testWindow(engine: WebKitEngine())
            window.setContentSize(CGSize(width: 1280, height: 800))
            shell.motion.override(.full)
        }

        private static let player = """
            document.body.innerHTML = '<div id=player style="position:fixed;inset:0;background:#123"><video style="width:100%;height:100%"></video></div>';
            const player = document.getElementById('player'), root = player.attachShadow({ mode: 'open' });
            root.innerHTML = '<slot></slot><button style="position:absolute;inset:25% 10%;display:none">Play</button>';
            const button = root.querySelector('button');
            let hides;
            player.addEventListener('pointermove', () => {
              button.style.display = 'block';
              clearTimeout(hides);
              hides = setTimeout(() => button.style.display = 'none', 3000);
            });
            const count = name => document.body.dataset[name] = 1 + Number(document.body.dataset[name] || 0);
            button.addEventListener('click', event => { event.stopPropagation(); count('hits'); });
            """

        private func openPlayer() async throws {
            let tab = shell.store.open(PretendAI.shared.pages.appending(path: "page/1"), from: .keyboard)
            try await until("the page") {
                shell.store.models[tab]?.page?.engine.state.isLoading == false && shell.store.tabs[tab]?.title.isEmpty == false
            }
            _ = try await actions().run(
                "const s = document.createElement('script'); s.textContent = source; document.head.append(s); return ''",
                ["source": Self.player])
            await window.rest()
        }

        private func actions() throws -> any PageActions {
            try #require(shell.store.activePage?.engine as? any PageActions)
        }

        private func send(_ type: NSEvent.EventType, at point: CGPoint, _ number: Int) throws {
            let event = try #require(
                NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: number, clickCount: 1,
                    pressure: type == .leftMouseDown ? 1 : 0))
            // The way of a real one: first past what the window does with every click, then through its views.
            let left = type == .leftMouseDown ? window.handleClick(event) : event
            NSApp.sendEvent(try #require(left, "the window kept it"))
        }

        /// In a split view the middle of both is the handle between them.
        private func pageInView() -> CGRect {
            guard let view = shell.store.activePage?.engine.view else { return .zero }
            return window.stage.convert(view.bounds, from: view)
        }

        /// - Returns: How many of the clicks the button of the page got.
        private func click(_ times: Int, before: () async throws -> Void = {}) async throws -> Int {
            let page = try actions()
            let read = "return document.body.dataset.hits || '0'"
            let first = Int(try await page.run(read, [:]) ?? "") ?? 0
            for number in 1...times {
                try await before()
                // The player shows its button. WebKit tells a page of movements only while the app is in front, and a test
                // never is.
                _ = try await page.run(
                    "document.getElementById('player').dispatchEvent(new Event('pointermove')); return ''", [:])
                let area = shell.isInSplit ? pageInView() : window.stage.layout.page
                let middle = window.stage.convert(
                    CGPoint(x: area.midX + CGFloat(number % 7) * 8, y: area.midY + CGFloat(number % 5) * 8), to: nil)
                try send(.leftMouseDown, at: middle, number)
                try await Task.sleep(for: .milliseconds(12))
                try send(.leftMouseUp, at: middle, number)
            }
            var hits = 0
            // Ends as soon as all are there. A busy Mac may count them late, but a lost one never comes.
            for _ in 0..<400 where hits < times {
                try await Task.sleep(for: .milliseconds(25))
                hits = (Int(try await page.run(read, [:]) ?? "") ?? 0) - first
            }
            return hits
        }

        @Test func `every click reaches the button of a player`() async throws {
            try await openPlayer()
            #expect(try await click(60) == 60, "alone")
            shell.toggleAssistant(from: .pointer)
            #expect(try await click(30) == 30, "while the AI panel opens")
            shell.toggleAssistant(from: .pointer)
            #expect(try await click(30) == 30, "while it closes")
        }

        @Test func `clicks arrive right after the address bar closed and right after another tab`() async throws {
            try await openPlayer()
            let first = try #require(shell.store.activeID)
            let afterBar = try await click(20) {
                shell.openBar(.address, from: .pointer)
                try await Task.sleep(for: .milliseconds(30))
                shell.closeBar(from: .pointer)
            }
            #expect(afterBar == 20, "the address bar")
            try await openPlayer()
            let second = try #require(shell.store.activeID)
            let afterTab = try await click(20) {
                shell.store.select(first, from: .pointer)
                shell.store.select(second, from: .pointer)
            }
            #expect(afterTab == 20, "another tab")
            shell.openSideBySide([first, second], from: .pointer)
            await window.rest()
            #expect(try await click(20) == 20, "beside another page")
        }

        @Test func `a click on the page closes the address bar and still counts`() async throws {
            try await openPlayer()
            shell.openBar(.address, from: .pointer)
            await window.rest()
            #expect(try await click(1) == 1)
            #expect(!shell.bar.isOpen)
        }

        @Test func `clicks arrive while the Mac is busy`() async throws {
            try await openPlayer()
            let work = (0..<ProcessInfo.processInfo.activeProcessorCount).map { _ in
                Task.detached(priority: .userInitiated) {
                    var sum = 0.0
                    while !Task.isCancelled { for n in 1...10_000 { sum += sin(Double(n)) } }
                    return sum
                }
            }
            defer { work.forEach { $0.cancel() } }
            #expect(try await click(40) == 40)
        }
    }
}
