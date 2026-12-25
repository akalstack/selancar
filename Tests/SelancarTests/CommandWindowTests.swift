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

        // MARK: The marked row

        /// The rows of the open list, as VoiceOver finds them.
        private func rows() async -> [(item: AccessibilityTree.Item, isMarked: Bool)] {
            AccessibilityTree.listen()
            let found = await AccessibilityTree.settled(stage).items.filter { item in
                let name = Selector(("accessibilityIdentifier"))
                guard item.object.responds(to: name) else { return false }
                return (item.object.perform(name)?.takeUnretainedValue() as? String)?.hasSuffix("row") == true
            }
            // From top to bottom. The screen counts from below.
            return found.sorted { $0.frame.maxY > $1.frame.maxY }.map { item in
                let isSelected = Selector(("isAccessibilitySelected"))
                guard item.object.responds(to: isSelected), let method = item.object.method(for: isSelected) else {
                    return (item, false)
                }
                typealias Getter = @convention(c) (NSObject, Selector) -> Bool
                return (item, unsafeBitCast(method, to: Getter.self)(item.object, isSelected))
            }
        }

        @Test(arguments: ["new tab", "address bar", "command window"])
        func `the row that Return opens is marked from the first letter, and Tab takes the mark along`(_ place: String)
            async throws
        {
            await page()
            if place == "new tab" { shell.store.openNewTab(from: .keyboard) }
            if place == "address bar" { shell.openBar(.address, from: .keyboard) }
            if place == "command window" { shell.openBar(.commands, from: .keyboard) }
            await window.rest()
            func items() -> [CommandBarItem] { shell.bar.isOpen ? shell.barItems : shell.inputRows }
            func kind() -> Destination.Kind? { shell.bar.isOpen ? shell.bar.kind : shell.inputKind }
            for text in ["y", "youtube", "youtube.com", "why do waves break?"] {
                if shell.bar.isOpen { shell.bar.text = text } else { shell.input?.text = text }
                // The search for this text, not the last one that was ready.
                try await until("the rows for \(text)", sees: { "\(items().map(\.title))" }) {
                    items().contains { $0.title == text || $0.typed != nil || $0.way?.kind == .open }
                        && (shell.bar.isOpen ? shell.bar.search.isReady : shell.startSearch.isReady)
                }
                let marks = await rows().map(\.isMarked), index = try #require(shell.markedIndex, "\(text)")
                #expect(marks.count { $0 } == 1 && marks.firstIndex(of: true) == index, "\(text): \(marks), not \(index)")
                if let way = items()[index].way { #expect(way.kind == kind(), "the button and the mark agree: \(text)") }
            }
            let before = kind()
            if shell.bar.isOpen {
                shell.pressInBar(.tab)
            } else {
                window.stage.input.text.doCommand(by: #selector(NSResponder.insertTab(_:)))
            }
            try await until("another way") { kind() != before }
            #expect(shell.markedIndex.map { items()[$0].way?.kind } == kind())
        }

        @Test func `nothing typed marks nothing, and an arrow key does`() async throws {
            shell.store.addSleeping(try #require(URL(string: "https://tides.example/")), title: "Tides", asApp: false)
            await page()
            shell.openBar(.address, from: .keyboard)
            try await until("the rows") { shell.bar.search.isReady && !shell.barItems.isEmpty }
            #expect(shell.markedIndex == nil)
            shell.pressInBar(.downArrow)
            try await until("the mark") { shell.markedIndex == 0 }
        }

        @Test func `a pointer that lies still marks nothing, and one that moves takes the mark and Return along`() async throws {
            for name in ["Wave", "Wave two"] {
                shell.store.addSleeping(
                    try #require(URL(string: "https://\(name.count).example/")), title: name, asApp: false)
            }
            await page()
            var place = CGPoint(x: 400, y: 400)
            shell.pointerPlace = { place }
            shell.openBar(.commands, from: .keyboard)
            shell.bar.text = "wave"
            try await until("the rows") { shell.bar.search.isReady && shell.barItems.count >= 3 }
            await window.rest()
            let rows = await rows(), home = shell.markedIndex
            let other = try #require(rows.indices.last { $0 != home })
            let pointer = Pointer(in: window), box = window.convertFromScreen(rows[other].item.frame)
            let inside = CGPoint(x: box.midX, y: window.contentView!.bounds.height - box.midY)
            // The list came to it.
            pointer.move(to: inside)
            await window.rest()
            #expect(shell.markedIndex == home)
            place.x += 3
            pointer.move(to: CGPoint(x: inside.x + 3, y: inside.y))
            try await until("the mark", sees: { "\(shell.markedIndex ?? -1) of \(rows.count)" }) { shell.markedIndex == other }
            await window.rest()
            #expect(await self.rows().filter(\.isMarked).count == 1, "never two")
            // The keys take over, and the pointer that lies there now does not take it back.
            shell.pressInBar(.upArrow)
            pointer.move(to: CGPoint(x: inside.x + 3, y: inside.y))
            await window.rest()
            #expect(shell.markedIndex == other - 1)
        }

        @Test func `an address that is open in a tab goes to that tab, also before the rows are there`() async throws {
            await page()
            let mine = shell.store.activeID
            shell.store.openNewTab(from: .keyboard)
            await window.rest()
            let count = shell.store.tabs.tabs.count
            shell.input?.text = ai.pages.appending(path: "bay").absoluteString
            shell.submitInput()
            #expect(shell.store.activeID == mine && shell.store.tabs.tabs.count == count - 1, "the empty new tab is gone")
        }

        /// The box flew to the address bar until the owner found that it pulls the eye away from the page.
        @Test func `an address opens in the same step, and nothing travels`() async throws {
            await page()
            shell.openBar(.commands, from: .keyboard)
            let next = ai.pages.appending(path: "tide")
            shell.bar.text = next.absoluteString
            try await until("the rows") { shell.bar.search.isReady }
            let parts = stage.subviews.count
            shell.run(.go(.open(next)), from: .pointer)
            #expect(shell.store.activePage?.url == next || shell.store.activePage?.isLoading == true)
            #expect(!shell.bar.isOpen && shell.bar.progress == 0, "the box is gone and does not fade")
            #expect(stage.subviews.count == parts, "nothing lies over the page")
        }

        @Test func `the ground of a new tab stays until its page has something to show`() async throws {
            shell.store.openNewTab(from: .keyboard)
            await window.rest()
            let page = BlankPage()
            page.begin()
            let model = PageModel(engine: page), backdrop = try #require(stage.subviews.first { $0 is StartBackdrop })
            shell.input?.text = ai.pages.appending(path: "tide").absoluteString
            shell.submitInput()
            stage.keepGround(until: model)
            stage.arrange(nil)
            #expect(shell.view == .page && stage.input.isHidden, "the input is gone at once")
            #expect(!stage.address.isHidden && !backdrop.isHidden && backdrop.alphaValue == 1 && stage.pages.alphaValue == 0)
            try await Task.sleep(for: .milliseconds(400))
            #expect(stage.pages.alphaValue == 0, "also with a slow page")
            page.finish()
            page.load(try #require(URL(string: "https://tide.example/")))
            model.refresh()
            try await until("the page") { stage.pages.alphaValue == 1 && backdrop.isHidden }
        }

        @Test func `another tab does not wait for the page of a new one`() async throws {
            await page()
            let mine = shell.store.activeID
            shell.store.openNewTab(from: .keyboard)
            let slow = BlankPage()
            slow.begin()
            shell.input?.text = ai.pages.appending(path: "tide").absoluteString
            shell.submitInput()
            stage.keepGround(until: PageModel(engine: slow))
            stage.arrange(nil)
            shell.store.select(try #require(mine), from: .keyboard)
            #expect(stage.pages.alphaValue == 1)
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

        @Test func `ten quick commands leave nothing on the screen`() async throws {
            await page()
            let before = stage.subviews.count
            for path in 0..<10 {
                shell.openBar(.commands, from: .keyboard)
                shell.run(.go(.open(ai.pages.appending(path: "page/\(path)"))), from: .keyboard)
            }
            #expect(stage.subviews.count == before)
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
