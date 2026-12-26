import AppKit
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing
import WebKit

@testable import Selancar

/// A click on a task always opens its chat, whatever is in view. The table is in docs/PLAN.md under "Tasks".
extension AppTests {
    @Suite struct OpenTaskTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private var store: BrowserStore { shell.store }
        private var stage: StageView { window.stage }
        private var chats: ChatController { shell.chats! }
        private let mine: TabID

        init() {
            (shell, window) = testWindow()
            shell.ai.set(.all)
            AccessibilityTree.listen()
            mine = shell.store.open(URL(string: "https://mine.example/")!, from: .keyboard)
        }

        // MARK: Helpers

        /// A chat, with the page AI opened for it when it has one.
        private func task(_ title: String, page: Bool = true, running: Bool = true) -> (chat: ChatID, page: TabID?) {
            var chat = Chat(question: title, at: .now)
            let url = URL(string: "https://\(title.lowercased()).example/")!
            if page { chat.apply(.step(.open, "\(title)", on: url), at: .now) }
            if !running { chat.finish(failure: nil, at: .now) }
            chats.put(chat)
            guard page else { return (chat.id, nil) }
            let tab = store.open(url, activate: false, task: chats.task(of: chat.id), from: .pointer)
            chats.attach(tab, to: chat.id)
            if running { chats.setPlace(tab, of: chat.id) }
            return (chat.id, tab)
        }

        /// The tabs of the person, in their order.
        private var own: [TabID] { store.tabs.tabs.map(\.id) }

        /// As VoiceOver does. It answers with a yes or no, which `perform` would take for an object.
        private func press(_ element: NSObject?) {
            typealias Press = @convention(c) (NSObject, Selector) -> Bool
            let name = #selector(NSView.accessibilityPerformPress)
            guard let element, let code = element.method(for: name) else { return }
            _ = unsafeBitCast(code, to: Press.self)(element, name)
        }

        enum Way: CaseIterable { case pointer, keyboard, menuBar }

        /// The way a person does it.
        private func click(_ id: ChatID, _ way: Way = .pointer, at place: SourceLocation = #_sourceLocation) async throws {
            let title = try #require(chats.models[id]?.title, sourceLocation: place)
            switch way {
            case .pointer:
                shell.openList(from: .pointer)
                try await until("the row \(title)", at: place) { row(title) != nil }
                press(row(title))
            case .keyboard:
                shell.openList(from: .keyboard)
                shell.searchTasks()
                try await until("the field", at: place) { window.firstResponder is NSTextView }
                shell.taskSearch.query = title
                try await until("the search", at: place) {
                    shell.taskSearch.selection == id && window.firstResponder is NSTextView
                }
                (window.firstResponder as? NSTextView)?.insertNewline(nil)
            case .menuBar:
                let menu = NSMenu(), bar = MainMenu(shell: shell)
                bar.menuNeedsUpdate(menu)
                let item = try #require(menu.items.first { $0.title == title }, sourceLocation: place)
                _ = try item.target?.perform(#require(item.action, sourceLocation: place), with: item)
            }
        }

        private func row(_ title: String) -> NSObject? {
            guard let list = stage.list, !list.isHidden else { return nil }
            return AccessibilityTree(list).items.first { $0.role == "Button" && $0.name == title }?.object
        }

        /// Its chat is in the panel, can be answered, and this page is beside it.
        private func expect(_ id: ChatID, beside page: TabID?, _ what: Comment, at place: SourceLocation = #_sourceLocation)
            async throws
        {
            try await until("\(what): the chat", sees: { "\(shell.panel) \(String(describing: shell.chatID))" }, at: place) {
                shell.chatID == id
            }
            #expect(shell.view == .page && shell.isAssistantOpen && !shell.isListOpen, what, sourceLocation: place)
            #expect(shell.shownChat?.id == id && stage.chat?.isHidden == false, what, sourceLocation: place)
            #expect(store.activeID == page, what, sourceLocation: place)
            #expect(isReadyToType, "\(what): the input has the keyboard", sourceLocation: place)
        }

        private var isReadyToType: Bool { window.firstResponder === stage.input.text }

        enum Shape: CaseIterable { case usual, tabsOnTop, hiddenSidebar, narrow }

        private func take(_ shape: Shape) {
            switch shape {
            case .usual: break
            case .tabsOnTop: shell.look.set(TabLayout.horizontal)
            case .hiddenSidebar: shell.toggleSidebar(from: .keyboard)
            case .narrow: window.setContentSize(CGSize(width: 620, height: 600))
            }
        }

        // MARK: The table

        @Test(arguments: Way.allCases, Shape.allCases)
        func `a click opens the chat beside the right page`(way: Way, shape: Shape) async throws {
            take(shape)
            let (a, pageA) = task("Alder"), (b, pageB) = task("Birch"), (c, _) = task("Cedar", page: false)
            let pages = store.loaded, tabs = own

            try await click(a, way)
            try await expect(a, beside: mine, "the person's own page stays")
            shell.showPage(ofTask: try #require(pageA), from: .pointer)
            try await click(a, way)
            try await expect(a, beside: pageA, "a page of the same task stays")
            try await click(b, way)
            try await expect(b, beside: pageB, "the page of another task gives way to its own")
            try await click(c, way)
            try await expect(c, beside: mine, "without a page the person's own comes back")

            #expect(store.loaded == pages && own == tabs, "nothing was loaded again, and the tabs are as before")
            await shell.profile.end()
        }

        @Test func `a task whose page was shown opens again, from wherever the person is`() async throws {
            let (id, tab) = task("Alder"), page = try #require(tab)
            let other = store.open(URL(string: "https://other.example/")!, from: .keyboard)
            for again in ["with the panel open", "with the list open", "after closing the panel", "after another tab"] {
                try await click(id)
                shell.showPage(ofTask: page, from: .pointer)
                #expect(shell.chatID == id && store.activeID == page)
                var beside = page
                switch again {
                case "with the list open": shell.openList(from: .pointer)
                case "after closing the panel":
                    shell.closePanel(from: .pointer)
                    #expect(!shell.hasPanel)
                    beside = other
                case "after another tab":
                    store.select(mine, from: .pointer)
                    store.select(other, from: .pointer)
                    beside = other
                default: break
                }
                try await click(id)
                try await expect(id, beside: beside, "\(again)")
            }
            await shell.profile.end()
        }

        @Test func `from a full chat a task opens in full too, also when it has a page`() async throws {
            let (a, _) = task("Alder"), (b, pageB) = task("Birch"), (past, _) = task("Cedar", page: false, running: false)
            try await click(a)
            shell.openInFull(from: .pointer)
            #expect(shell.view == .chat && shell.chatID == a && !shell.isShowingTask)
            for id in [b, past, a] {
                try await click(id)
                #expect(shell.view == .chat && shell.chatID == id && shell.isListOpen && isReadyToType)
            }
            try await click(b)
            shell.showPage(ofTask: try #require(pageB), from: .pointer)
            try await click(b)
            try await expect(b, beside: pageB, "back beside its page")
            await shell.profile.end()
        }

        @Test func `a task that is open already gets the keyboard, and nothing moves`() async throws {
            let (id, page) = task("Alder")
            try await click(id)
            window.makeFirstResponder(nil)
            let layout = stage.layout
            shell.openChat(id, from: .pointer)
            #expect(stage.layout == layout && isReadyToType)
            shell.openInFull(from: .pointer)
            let count = store.tabs.tabs.count
            try await click(id)
            #expect(shell.view == .chat && shell.chatID == id && shell.isListOpen && isReadyToType)
            #expect(store.tabs.tabs.count == count && page != nil)
            await shell.profile.end()
        }

        @Test func `Open in Full and Show page lead back and forth, also from the keyboard`() async throws {
            let (id, page) = task("Alder")
            try await click(id)
            shell.showPage(ofTask: try #require(page), from: .pointer)
            let before = own.count
            for _ in 0..<2 {
                shell.perform(.toggleFullChat, from: .keyboard)
                #expect(shell.view == .chat && shell.chatID == id && !shell.isShowingTask)
                #expect(shell.isAvailable(.toggleFullChat))
                shell.perform(.toggleFullChat, from: .keyboard)
                try await until("the page") { store.activeID == page && shell.isAssistantOpen }
            }
            #expect(own.count == before + 1, "it uses the same full chat again: \(own)")
            await shell.profile.end()
        }

        @Test func `what was typed for a task comes back with it`() async throws {
            let (a, pageA) = task("Alder"), (b, _) = task("Birch")
            try await click(a)
            shell.input?.text = "and in winter?"
            try await click(b)
            #expect(shell.input?.text == "")
            shell.showPage(ofTask: try #require(pageA), from: .pointer)
            #expect(shell.input?.text == "and in winter?")
            shell.openInFull(from: .pointer)
            #expect(shell.view == .chat && shell.input?.text == "and in winter?")
            try await click(b)
            #expect(shell.view == .chat && shell.input?.text == "")
            try await click(a)
            #expect(shell.input?.text == "and in winter?")
            await shell.profile.end()
        }

        @Test func `a page that was closed can be opened again`() async throws {
            let (id, page) = task("Alder", running: false), closed = try #require(page)
            let url = try #require(store.tabs[closed]?.url)
            #expect(chats.closedPage(of: id) == nil, "it is open")
            shell.closeTabs([closed], from: .pointer)
            try await click(id)
            try await expect(id, beside: mine, "its chat opens without a page")
            #expect(chats.closedPage(of: id) == url)
            await window.rest()
            let chat = try #require(stage.chat)
            #expect(AccessibilityTree(chat).has("Button", "Open page again"))
            shell.reopenPage(of: id, from: .pointer)
            #expect(shell.isShowingTask && store.tabs.active?.url == url && shell.chatID == id && shell.isAssistantOpen)
            #expect(chats.closedPage(of: id) == nil)
            #expect(!own.contains(try #require(store.activeID)), "it belongs to the task, not to the person's tabs")
            await shell.profile.end()
        }

        @Test func `the list marks the task that is open`() async throws {
            let (a, _) = task("Alder"), (b, _) = task("Birch")
            try await click(b)
            shell.openList(from: .keyboard)
            #expect(shell.taskSearch.selection == b)
            shell.closeList(from: .keyboard)
            shell.closePanel(from: .keyboard)
            shell.openList(from: .keyboard)
            #expect(shell.taskSearch.selection == nil && a != b)
            await shell.profile.end()
        }

        @Test func `a second click halfway goes on from there`() async throws {
            shell.motion.override(.full)
            let (a, _) = task("Alder"), (b, pageB) = task("Birch")
            shell.openChat(a, from: .pointer)
            try await until("it moves") { stage.chat.map { !$0.isHidden } == true }
            let before = try #require(stage.chat?.frameOnScreen)
            shell.openChat(b, from: .pointer)
            let after = try #require(stage.chat?.frameOnScreen)
            #expect(abs(before.minX - after.minX) < 30, "\(before) \(after)")
            try await expect(b, beside: mine, "the newest click counts")
            #expect(pageB != nil)
            await shell.profile.end()
        }

        // MARK: What a row says

        enum End: CaseIterable { case done, stopped, failed, answered }

        /// What the rows of the list say, compared with what their tasks do.
        private func wrongRows() -> [String] {
            guard let list = stage.list else { return ["no list"] }
            list.layoutSubtreeIfNeeded()
            let rows = AccessibilityTree(list).items.filter { $0.role == "Button" }
            var wrong = chats.tasks.compactMap { task -> String? in
                let said = rows.filter { $0.name == task.title }.map(\.value)
                return said.count == 1 && said[0].hasPrefix(task.state.words) ? nil : "\(task.title) \(task.state) says \(said)"
            }
            func arcs(_ view: NSView) -> Int {
                view.isHidden ? 0 : (view is WorkArcView ? 1 : 0) + view.subviews.reduce(0) { $0 + arcs($1) }
            }
            let turning = arcs(list), running = chats.tasks.count { $0.state == .working || $0.state == .paused }
            if turning != running { wrong.append("\(turning) arcs for \(running) tasks") }
            return wrong
        }

        private func end(_ id: ChatID, _ how: End) throws {
            var chat = try #require(chats.book[id])
            switch how {
            case .done: chat.finish(failure: nil, at: .now)
            case .stopped: chat.stop(at: .now)
            case .failed: chat.finish(failure: "No connection", at: .now)
            case .answered:
                chat.request(ChatRequest(.question, "Which?", options: ["A", "B"]), at: .now)
                chats.put(chat)
                chat.answerRequest("A")
                chat.finish(failure: nil, at: .now)
            }
            chats.put(chat)
        }

        @Test(arguments: End.allCases, [true, false])
        func `a row says what its task does, also after it went to another part of the list`(how: End, inFull: Bool) async throws
        {
            let ids = ["Alder", "Birch", "Cedar"].map { task($0, page: false).chat }
            _ = task("Elder", page: false, running: false)
            if inFull { shell.openInFull(ids[0], from: .pointer) }
            shell.openList(from: .pointer)
            try await until("the rows", sees: { wrongRows() }) { wrongRows().isEmpty }
            for (index, id) in ids.enumerated() {
                // The last one ends while the list is closed.
                if index == 2 { shell.closeList(from: .pointer) }
                try end(id, how)
                if index == 2 { shell.openList(from: .pointer) }
                try await until("the rows after \(index + 1) ended", sees: { wrongRows() }) { wrongRows().isEmpty }
                #expect(shell.sign == .init(chats.tasks))
            }
            await shell.profile.end()
        }

        @Test func `a letter in the search builds no row, and an arrow right after it chooses from the new rows`() async throws {
            let ids = ["Birch", "Alder1", "Alder2", "Alder3"].map { task($0, page: false, running: false).chat }
            shell.openList(from: .keyboard)
            shell.searchTasks()
            try await until("the field") { window.firstResponder is NSTextView }
            await window.rest()
            func key(_ text: String, _ code: UInt16) throws {
                window.sendEvent(
                    try #require(
                        NSEvent.keyEvent(
                            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                            windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                            isARepeat: false, keyCode: code)))
            }
            for letter in "alder" { try key(String(letter), 200) }
            #expect(shell.taskSearch.query == "alder" && shell.taskSearch.sought.isEmpty, "the letters do not wait for the rows")
            let found = TaskBoard(chats.tasks, order: chats.taskOrder, query: "alder").items.map(\.id)
            #expect(found.count == 3 && !found.contains(ids[0]))
            try key("\u{F701}", 125)
            #expect(shell.taskSearch.sought == "alder" && shell.taskSearch.selection == found[1])
            await window.rest()
            #expect(shell.taskSearch.selection == found[1], "and it stays there")
        }

        // MARK: Beside a full chat

        @Test func `beside a full chat the list stays as it is while one task after the other is chosen`() async throws {
            let ids = (0..<30).map { task("Alder\($0)", page: false, running: false).chat }
            shell.openInFull(ids[0], from: .pointer)
            shell.openList(from: .pointer)
            shell.taskSearch.query = "alder"
            await window.rest()
            let list = try #require(stage.list), place = list.frame
            func scroll(_ view: NSView) -> NSScrollView? { view as? NSScrollView ?? view.subviews.lazy.compactMap(scroll).first }
            let clip = try #require(scroll(list)).contentView
            clip.scroll(to: CGPoint(x: 0, y: 300))
            await window.rest()
            let offset = clip.bounds.minY
            #expect(offset > 100)
            for id in [ids[14], ids[12], ids[16]] {
                press(try #require(row(chats.models[id]!.title)))
                #expect(shell.view == .chat && shell.chatID == id && isReadyToType)
                await window.rest()
                #expect(shell.isListOpen && list.frame == place && clip.bounds.minY == offset, "\(clip.bounds.minY) \(offset)")
                #expect(shell.taskSearch.query == "alder" && shell.taskSearch.isOpen && shell.taskSearch.selection == id)
            }
            // Also when a chat in another tab comes into view. The row goes along.
            shell.openInFull(ids[2], from: .keyboard)
            store.openNewTab(from: .keyboard)
            #expect(shell.isListOpen && shell.taskSearch.selection == nil)
            // Escape in the input is for the chat, and in the search first for its words.
            shell.openInFull(ids[2], from: .keyboard)
            shell.escapeInput()
            #expect(shell.isListOpen)
            shell.endTaskSearch()
            #expect(!shell.isListOpen && shell.chatID == ids[2] && isReadyToType)
            await shell.profile.end()
        }

        @Test func `the arrow keys look through the chats and stay in the list, and Return goes to the input`() async throws {
            let ids = (0..<3).map { task("Alder\($0)", page: false, running: false).chat }
            shell.openInFull(ids[0], from: .keyboard)
            shell.openList(from: .keyboard)
            try await until("the field") { window.firstResponder is NSTextView && !isReadyToType }
            let order = TaskBoard(chats.tasks).items.map(\.id), start = try #require(order.firstIndex(of: ids[0]))
            func key(_ code: UInt16, _ sign: Int) throws {
                let words = String(UnicodeScalar(UInt32(sign))!)
                window.sendEvent(
                    try #require(
                        NSEvent.keyEvent(
                            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                            windowNumber: window.windowNumber, context: nil, characters: words,
                            charactersIgnoringModifiers: words,
                            isARepeat: false, keyCode: code)))
            }
            let down = start < 2, next = order[start + (down ? 1 : -1)]
            try key(down ? 125 : 126, down ? NSDownArrowFunctionKey : NSUpArrowFunctionKey)
            try await until("the next chat") { shell.chatID == next }
            #expect(
                shell.isListOpen && shell.taskSearch.selection == next && !isReadyToType && window.firstResponder is NSTextView)
            try key(36, 13)
            try await until("the input") { isReadyToType }
            #expect(shell.isListOpen && shell.chatID == next)
            await shell.profile.end()
        }

        @Test func `where the list has no room beside the chat it goes with the choice`() async throws {
            window.setContentSize(CGSize(width: 620, height: 600))
            let ids = (0..<2).map { task("Alder\($0)", page: false, running: false).chat }
            shell.openInFull(ids[0], from: .pointer)
            shell.openList(from: .pointer)
            #expect(shell.isListOpen && !shell.listStays)
            shell.openChat(ids[1], from: .pointer)
            #expect(!shell.isListOpen && shell.view == .chat && shell.chatID == ids[1] && isReadyToType)
            await shell.profile.end()
        }

        // MARK: Two windows

        @Test func `a chat that is in full in another window opens there, and the list here stays`() async throws {
            let (a, _) = task("Alder", page: false), (b, _) = task("Birch", page: false)
            shell.openInFull(a, from: .pointer)
            let second = ShellModel(
                store: BrowserStore(engine: BlankEngine(), motion: shell.motion), motion: shell.motion, profile: shell.profile)
            let other = BrowserWindow(shell: second)
            other.setContentSize(CGSize(width: 1100, height: 700))
            other.orderFrontRegardless()
            second.store.openNewTab(from: .keyboard)
            second.openInFull(b, from: .pointer)
            shell.openList(from: .pointer)
            shell.browse(to: b)
            #expect(shell.chatID == a, "the keys do not bring another window to the front")
            shell.openChat(b, from: .pointer)
            #expect(second.chatID == b && second.view == .chat && shell.chatID == a && shell.isListOpen)
            #expect(shell.taskSearch.selection == a)
            other.close()
            await shell.profile.end()
        }

        @Test func `a task opens in the window where it was clicked, though its page is in another one`() async throws {
            let (id, page) = task("Alder")
            shell.showPage(ofTask: try #require(page), from: .pointer)
            let second = ShellModel(
                store: BrowserStore(engine: BlankEngine(), motion: shell.motion), motion: shell.motion, profile: shell.profile)
            let other = BrowserWindow(shell: second)
            other.setContentSize(CGSize(width: 1100, height: 700))
            other.orderFrontRegardless()
            let own = second.store.open(URL(string: "https://second.example/")!, from: .keyboard)
            second.openChat(id, from: .pointer)
            #expect(second.chatID == id && second.isAssistantOpen && second.store.activeID == own)
            #expect(shell.chatID == id && store.activeID == page, "the first window stays as it was")
            other.close()
            await shell.profile.end()
        }

        // MARK: Sound

        @Test func `a tab AI opens is silent until the person turns the sound on, keeps it or works in it`() async throws {
            let (_, tab) = task("Alder"), page = try #require(tab)
            func engine(_ id: TabID) -> (any PageEngine)? { store.models[id]?.page?.engine }
            #expect(engine(page)?.isMuted == true && store.isMuted(page))
            #expect(engine(mine)?.isMuted == false && !store.isMuted(mine), "the person's own is heard, also when AI uses it")
            store.load(URL(string: "https://alder.example/next")!, in: page, fresh: true)
            #expect(engine(page)?.isMuted == true, "also with a new page in it")
            store.setMuted(false, page)
            #expect(engine(page)?.isMuted == false)
            store.setMuted(true, page)
            chats.keepTabs([page], from: .pointer)
            #expect(engine(page)?.isMuted == false && store.tabs[page]?.task == nil, "it is the person's now")
            await shell.profile.end()
        }

        @Test func `the task lists a silent tab with the usual mark, which turns the sound on`() async throws {
            let (id, tab) = task("Alder"), page = try #require(tab)
            try await click(id)
            shell.chat?.folds.toggle("tabs")
            // SwiftUI can ask a text field for its name without end while something comes in.
            await window.rest()
            var button: NSObject? {
                guard let chat = stage.chat else { return nil }
                return AccessibilityTree(chat).items.first { $0.name.hasPrefix("Muted") }?.object
            }
            try await until("the mark") { button != nil }
            press(button)
            try await until("the sound") { !store.isMuted(page) && button == nil }
            await shell.profile.end()
        }

        @Test func `WebKit really mutes a page, before its first address`() throws {
            let page = WebKitEngine().makePage()
            page.isMuted = true
            let view = try #require(page.view as? WKWebView)
            #expect(page.isMuted && view.value(forKey: "_mediaMutedState") as? UInt == 1)
            page.isMuted = false
            #expect(view.value(forKey: "_mediaMutedState") as? UInt == 0)
        }
    }
}
