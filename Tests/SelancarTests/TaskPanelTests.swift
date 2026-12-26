import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import SelancarWebKit
import SwiftUI
import Testing

@testable import Selancar

/// Your pages on the left, AI on the right: the button, the list of all tasks, a task beside a page, its live picture and
/// its tabs.
extension AppTests {
    @Suite struct TaskPanelTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let ai = PretendAI.shared
        private var store: BrowserStore { shell.store }
        private var stage: StageView { window.stage }
        private var chats: ChatController { shell.chats! }

        init() {
            (shell, window) = testWindow(engine: WebKitEngine(), ai: .temporary(api: ai.api))
            shell.ai.set(.all)
        }

        // MARK: Helpers

        private func until(_ what: Comment, _ isTrue: () async -> Bool, at place: SourceLocation = #_sourceLocation) async throws
        {
            try await SelancarTests.until(
                what, sees: { "\(shell.panel) \(shell.chats?.tasks ?? [])" }, at: place, isTrue)
        }

        private func open(_ path: String) async throws -> TabID {
            let tab = store.open(ai.pages.appending(path: path), from: .keyboard)
            try await until("the page \(path)") {
                store.models[tab]?.page?.engine.state.isLoading == false && store.tabs[tab]?.title.isEmpty == false
            }
            return tab
        }

        /// Past and running chats without any AI.
        @discardableResult
        private func pretend(_ count: Int, running: Bool = false, asks: Bool = false, from start: Int = 0) -> [ChatID] {
            (start..<start + count).map { index in
                var chat = Chat(
                    question: "Task \(index)", at: Date(timeIntervalSinceReferenceDate: 1000 - Double(index)))
                if asks { chat.request(ChatRequest(.question, "Which?", options: ["A", "B"]), at: .now) }
                if !running, !asks { chat.finish(failure: nil, at: Date(timeIntervalSinceReferenceDate: 1000 - Double(index))) }
                chats.put(chat)
                return chat.id
            }
        }

        /// A task from the list that opened one page and goes on.
        private func beginTask() async throws -> (chat: ChatModel, page: TabID) {
            try await ai.will(
                .call("open_page", ["url": ai.pages.appending(path: "page/2").absoluteString]), .call("read_page", [:]), .endless)
            shell.openList(from: .keyboard)
            // The site is allowed because the page of the person is part of the question.
            shell.input?.includesPage = true
            shell.ask("Look around")
            let chat = try #require(shell.chat)
            // The page of the person goes on without it, and it is one task in the list.
            shell.newChat()
            shell.openTask(chat.id, from: .keyboard)
            // Until it opened its own it is on the page of the person, which was part of the question.
            try await until("AI is on its page") {
                chat.isRunning && chats.places[chat.id].flatMap { store.tabs[$0]?.task } != nil
            }
            let page = try #require(chats.places[chat.id])
            try await until("the page is there") { store.models[page]?.page?.engine.state.isLoading == false }
            return (chat, page)
        }

        private func finish() async { await shell.profile.end() }
        private func inWindow(_ point: CGPoint) -> CGPoint { stage.convert(point, to: nil) }

        // MARK: The button

        @Test func `the button says what the tasks do, and the address bar makes room`() async throws {
            _ = try await open("page/1")
            #expect(shell.sign == .rest && stage.layout.assistantButton.width == ShellLayout.button)
            let running = pretend(10, running: true)
            #expect(shell.sign == .working(10))
            try await until("room") { stage.layout.assistantButton.width == AssistantSign.working(10).width }
            #expect(!stage.layout.addressBar.intersects(stage.layout.assistantButton))
            pretend(1, asks: true, from: 20)
            #expect(shell.sign == .needsAnswer(1))
            // The list comes first when another task needs an answer.
            shell.pressAssistantButton()
            #expect(shell.isListOpen && stage.layout.assistantButton.width == ShellLayout.button)
            shell.pressAssistantButton()
            #expect(!shell.hasPanel)
            chats.deleteAll()
            #expect(shell.sign == .rest && !running.isEmpty)
            shell.pressAssistantButton()
            #expect(shell.isListOpen, "a page without a chat begins with the list")
            await finish()
        }

        @Test func `one sign moves for each task, and none while its words are read`() async throws {
            _ = try await open("page/1")
            let task = try #require(pretend(1, running: true).first)
            func moving() -> [Bool] {
                [shell.buttonMoves, shell.moves(task, at: .list), shell.moves(task, at: .tab)]
            }
            #expect(moving() == [true, false, false], "nothing of AI is open")
            shell.pressAssistantButton()
            #expect(shell.isListOpen && moving() == [false, true, false], "the list")
            shell.openChat(task, from: .keyboard)
            #expect(shell.chatID == task && moving() == [false, false, false], "its chat is read")
            shell.chats?.deleteAll()
        }

        @Test func `a task that ended has a quiet dot until it is opened`() async throws {
            _ = try await open("page/1")
            try await ai.will(.say("Done with it."))
            shell.openList(from: .keyboard)
            shell.ask("Quick one")
            let chat = try #require(shell.chat)
            shell.closePanel(from: .keyboard)
            try await until("the end") { !chat.isRunning }
            #expect(shell.sign == .news && chat.hasNews)
            shell.openTask(chat.id, from: .keyboard)
            #expect(shell.sign == .rest && !chat.hasNews)
            await finish()
        }

        // MARK: The list is the start

        @Test func `a question below the list begins a new chat, and leaves the others alone`() async throws {
            let mine = try await open("page/1"), old = pretend(2)
            shell.toggleAssistant(from: .keyboard)
            #expect(shell.isListOpen && shell.panel == .page && window.firstResponder is NSTextView)
            let input = try #require(shell.input)
            #expect(input === shell.tab?.input && input.includesPage && !shell.taskSearch.isOpen)
            try await ai.will(.say("Two things."))
            input.text = "What is new?"
            shell.submitInput()
            let new = try #require(shell.chatID)
            #expect(!shell.isListOpen && chats.owners[mine] == new && !old.contains(new))
            await window.rest()
            #expect(stage.chat?.isHidden == false && stage.list?.isHidden == true)
            shell.closePanel(from: .keyboard)
            shell.toggleAssistant(from: .keyboard)
            #expect(shell.chatID == new && !shell.isListOpen, "a page with a chat opens that")
            // From the list a second one begins, also then.
            shell.openList(from: .keyboard)
            try await ai.will(.say("Three things."))
            shell.input?.text = "And now?"
            shell.submitInput()
            let second = try #require(shell.chatID)
            #expect(second != new && !old.contains(second) && chats.models[new] != nil)
            await finish()
        }

        @Test func `what is typed below the list stays there while a chat is opened`() async throws {
            _ = try await open("page/1")
            let id = pretend(1)[0]
            shell.toggleAssistant(from: .keyboard)
            shell.input?.text = "Half a que"
            shell.openChat(id, from: .pointer)
            #expect(shell.chatID == id && shell.input?.text == "")
            shell.openList(from: .pointer)
            #expect(shell.input?.text == "Half a que")
            await finish()
        }

        @Test func `New Chat and a deleted chat lead to the list, and Escape closes it`() async throws {
            let mine = try await open("page/1"), id = pretend(1)[0]
            chats.attach(mine, to: id)
            shell.toggleAssistant(from: .keyboard)
            #expect(!shell.isListOpen && shell.chatID == id)
            shell.newChat()
            await window.rest()
            #expect(shell.isListOpen && stage.list?.isHidden == false && stage.input.isHidden == false)
            chats.attach(mine, to: id)
            try await until("its chat") { stage.list?.isHidden == true && stage.chat?.isHidden == false }
            shell.deleteChat(id)
            try await until("the list") { stage.list?.isHidden == false }
            shell.escapeInput()
            #expect(!shell.hasPanel)
            await finish()
        }

        @Test func `the search opens with Command-F and closes with Escape`() async throws {
            _ = try await open("page/1")
            pretend(3)
            shell.toggleAssistant(from: .keyboard)
            shell.perform(.find, from: .keyboard)
            #expect(shell.taskSearch.isOpen)
            shell.endTaskSearch()
            #expect(!shell.taskSearch.isOpen && shell.isListOpen && window.firstResponder is NSTextView)
            await finish()
        }

        // MARK: The list

        @Test(arguments: [0, 1, 10]) func `the list has every task, and the tabs do not change`(count: Int) async throws {
            let mine = try await open("page/1"), tabs = store.tabs
            pretend(count, running: true)
            shell.perform(.showTasks, from: .keyboard)
            #expect(shell.isListOpen && stage.list?.isHidden == false && store.activeID == mine)
            await window.rest()
            #expect(stage.list?.rows.frames.count == count)
            #expect(store.tabs == tabs)
            shell.perform(.showTasks, from: .keyboard)
            #expect(!shell.hasPanel && stage.list?.isHidden == true)
            await finish()
        }

        @Test func `a running task goes up and down without a mouse`() async throws {
            _ = try await open("page/1")
            let ids = pretend(3, running: true)
            func order() -> [ChatID] { TaskBoard(chats.tasks, order: chats.taskOrder).items.map(\.id) }
            let before = order()
            #expect(Set(before) == Set(ids))
            shell.moveTask(before[0], by: 1)
            #expect(order() == [before[1], before[0], before[2]])
            shell.moveTask(before[1], by: -1)
            #expect(order() == [before[1], before[0], before[2]], "it is at the end already")
            await finish()
        }

        @Test func `the list opens on a new tab and beside a full chat too`() async throws {
            pretend(2)
            #expect(shell.view == .start)
            shell.pressAssistantButton()
            await window.rest()
            #expect(shell.isListOpen && stage.list?.isHidden == false)
            #expect(!stage.layout.card.intersects(stage.layout.assistantPanel))
            let id = try #require(chats.recentIDs.first)
            shell.openChat(id, from: .pointer)
            #expect(shell.view == .chat && shell.chat?.id == id && shell.isListOpen, "it stays open for the next one")
            await finish()
        }

        @Test func `deleting the task in the panel leads to the list`() async throws {
            _ = try await open("page/1")
            let id = pretend(2)[0]
            shell.openChat(id, from: .pointer)
            #expect(shell.panel == .task(id))
            shell.deleteChat(id)
            #expect(shell.isListOpen && chats.tasks.count == 1)
            await finish()
        }

        // MARK: A task beside a page

        @Test func `the sign on the live picture waits until the pointer stays`() async throws {
            _ = try await open("page/1")
            _ = try await beginTask()
            let picture = try #require(stage.picture)
            try await until("the picture") { picture.isLive && !picture.isHidden }
            let sign = try #require(picture.subviews.last), place = picture.convert(picture.bounds, to: nil)
            let on = CGPoint(x: place.midX, y: window.contentView!.bounds.height - place.midY)
            for _ in 0..<3 {
                MotionBench.hover(on, in: window)
                try await Task.sleep(for: .milliseconds(100))
                #expect(sign.alphaValue == 0)
                MotionBench.hover(CGPoint(x: 400, y: 400), in: window)
            }
            try await Task.sleep(for: .milliseconds(400))
            #expect(sign.alphaValue == 0, "leaving ended the wait")
            MotionBench.hover(on, in: window)
            try await until("the sign") { sign.alphaValue == 1 }
            await finish()
        }

        @Test func `a task from the list works beside the page, with its live picture`() async throws {
            let mine = try await open("page/1"), tabs = store.tabs.tabs
            let (chat, page) = try await beginTask()
            #expect(store.activeID == mine && store.tabs.tabs == tabs && store.tabs.aside.map(\.id) == [page])
            #expect(shell.panel == .task(chat.id) && chats.openedTabs(of: chat.id) == [page])
            let picture = try #require(stage.picture)
            try await until("the picture") { picture.isLive && !picture.isHidden && picture.tab == page }
            let view = try #require(store.models[page]?.page?.engine.view)
            #expect(view.isDescendant(of: picture) && view.frame.size == stage.layout.page.size, "as large as it will be")
            #expect(stage.layout.assistantPanel.contains(picture.frame))
            let responder = window.firstResponder as? NSView
            #expect(responder?.isDescendant(of: view) != true, "the picture takes no keyboard")
            await finish()
        }

        @Test func `the picture leads to the page, and the way back too`() async throws {
            let mine = try await open("page/1")
            let (chat, page) = try await beginTask()
            let picture = try #require(stage.picture)
            try await until("the picture") { picture.isLive }
            #expect(picture.accessibilityPerformPress())
            #expect(store.activeID == page && shell.isShowingTask && shell.panel == .task(chat.id))
            #expect(shell.pictured == nil && !picture.isLive, "the page is in view itself")
            shell.showOwnPage(from: .pointer)
            #expect(store.activeID == mine && shell.panel == .task(chat.id))
            try await until("the picture again") { picture.isLive && picture.tab == page }
            // Closing the panel from AI's page leads back as well.
            shell.showPage(ofTask: page, from: .keyboard)
            shell.closePanel(from: .keyboard)
            #expect(store.activeID == mine && !shell.hasPanel && chat.isRunning)
            await window.rest()
            #expect(picture.isHidden && !picture.isLive, "out of sight nothing of it is left to do")
            await finish()
        }

        /// The way of a real click, from the window on.
        private func click(_ picture: LivePicture) throws {
            let place = picture.convert(picture.bounds.center, to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(
                    try #require(
                        NSEvent.mouseEvent(
                            with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            }
        }

        /// Its first page is in the tab of the chat itself, so there is no other tab to go to.
        @Test func `in a chat that began on a new tab, a click on the picture shows its first page, ready to type`() async throws
        {
            window.setContentSize(CGSize(width: 1500, height: 800))
            store.openNewTab(from: .keyboard)
            let home = try #require(store.activeID)
            try await ai.will(
                .call("open_page", ["url": ai.pages.appending(path: "page/2").absoluteString]), .call("read_page", [:]), .endless)
            shell.ask("Look at \(ai.pages.appending(path: "page/2").absoluteString)")
            let chat = try #require(shell.chat), picture = try #require(stage.picture)
            try await until("the picture") { picture.isLive && !picture.isHidden && chat.isRunning }
            // AI shows its page by itself when nobody is in the text. The person goes back to it.
            try await until("the page") { shell.view == .page }
            shell.showFullChat(from: .pointer)
            try await until("the picture again") { picture.isLive && !picture.isHidden }
            #expect(shell.view == .chat && picture.tab == home && store.activeID == home && chat.isRunning)
            try click(picture)
            #expect(shell.view == .page && store.activeID == home && shell.isAssistantOpen && shell.chatID == chat.id)
            let page = try #require(store.models[home]?.page?.engine.view)
            #expect((window.firstResponder as? NSView)?.isDescendant(of: page) == true, "the keyboard is in the page")
            // The full chat, and Watch where the picture has no room.
            shell.showFullChat(from: .pointer)
            #expect(shell.view == .chat)
            shell.showPage(ofTask: home, from: .keyboard)
            #expect(shell.view == .page && shell.isAssistantOpen)
            await finish()
        }

        @Test func `a page that is gone opens again from its address`() async throws {
            _ = try await open("page/1")
            let (chat, page) = try await beginTask()
            let url = try #require(store.tabs[page]?.url)
            try await until("the step") { chats.book[chat.id]?.lastPage != nil }
            shell.stopAnswer()
            try await until("the end") { !chat.isRunning }
            shell.closeTabs([page], from: .keyboard)
            shell.showPage(ofTask: page, from: .pointer)
            let again = try #require(store.activeID)
            #expect(again != page && store.tabs[again]?.url == url, "the page it was on")
            #expect(shell.isShowingTask && shell.chatID == chat.id)
            await finish()
        }

        /// A chat, a new tab and Settings are no page to go back to.
        @Test(arguments: ["chat", "new tab", "settings"])
        func `beside AI's page without a page of the person, closing takes only the panel away`(last: String) async throws {
            _ = try await open("page/1")
            let (chat, page) = try await beginTask()
            switch last {
            case "chat": shell.openInFull(chat.id, from: .pointer)
            case "new tab": store.openNewTab(from: .pointer)
            default: shell.openSettings()
            }
            let own = try #require(store.activeID)
            for close in ["the button", "Escape", "the shortcut"] {
                shell.showPage(ofTask: page, from: .pointer)
                #expect(shell.isShowingTask && shell.isAssistantOpen && store.tabs.lastOwn == own)
                #expect(shell.ownPage == nil, "so no button says there is a way back")
                switch close {
                case "the button": shell.pressAssistantButton()
                case "Escape": shell.closePanel(from: .keyboard)
                default: shell.toggleAssistant(from: .keyboard)
                }
                #expect(store.activeID == page && shell.view == .page && !shell.hasPanel, "\(close)")
                // The list over it changes nothing about that.
                shell.openList(from: .pointer)
                shell.closeList(from: .pointer)
                #expect(store.activeID == page && !shell.hasPanel)
                shell.pressAssistantButton()
                #expect(shell.chatID == chat.id && shell.isAssistantOpen && !shell.isListOpen, "its chat is there again")
                store.select(own, from: .keyboard)
            }
            await finish()
        }

        @Test func `the way back says which page it leads to, and fits into the narrowest panel`() async throws {
            let mine = try await open("page/1")
            let (chat, page) = try await beginTask()
            shell.showPage(ofTask: page, from: .pointer)
            #expect(shell.ownPage?.id == mine)
            let url = store.tabs[mine]?.url, width = ShellLayout.assistantWidths.lowerBound
            for title in ["A document with a very long name that goes on and on", "Docs"] {
                store.arrange { $0.update(mine, url: url, title: title) }
                let row = NSHostingView(
                    rootView: TaskTabs(shell: shell, chats: chats, chat: chat).environment(shell.motion).frame(width: width))
                row.frame = CGRect(x: 0, y: 0, width: width, height: 40)
                row.layoutSubtreeIfNeeded()
                #expect(row.fittingSize.width <= width && row.fittingSize.height < 34, "\(title): \(row.fittingSize)")
            }
            await finish()
        }

        @Test func `a new chat beside AI's page without a page of the person begins in a new tab`() async throws {
            _ = try await open("page/1")
            let (chat, page) = try await beginTask()
            shell.openInFull(chat.id, from: .pointer)
            shell.showPage(ofTask: page, from: .pointer)
            shell.newChat()
            #expect(shell.view == .start && shell.chat == nil && chats.models[chat.id] != nil)
            await finish()
        }

        @Test func `in a full chat the live picture is at the top right, and a button leads there where it has no room`()
            async throws
        {
            window.setContentSize(CGSize(width: 1500, height: 800))
            _ = try await open("page/1")
            let (chat, page) = try await beginTask()
            let picture = try #require(stage.picture)
            try await until("the picture") { picture.isLive }
            shell.openChat(chat.id, from: .pointer)
            shell.showFullChat(from: .pointer)
            try #require(shell.view == .chat && shell.shownChat === chat)
            // It comes last, when the edge of the chat has passed.
            try await until("the picture in the full chat") {
                picture.isLive && !picture.isHidden && picture.tab == page && picture.frame == stage.layout.chatPicture
            }
            #expect(shell.watchable == nil)
            let text = CGRect(x: stage.layout.card.midX - 320, y: 0, width: 640, height: 800)
            #expect(!picture.frame.intersects(text))
            #expect(picture.accessibilityLabel()?.hasPrefix("Watch: ") == true)
            // The text does not end earlier for it.
            #expect(shell.bottomHeight == stage.layout.chat().maxY - stage.layout.input(height: shell.inputHeight).minY)
            // Too narrow: nothing of the picture is left to do, and a button is there instead.
            window.setContentSize(CGSize(width: 900, height: 700))
            try await until("the button") { shell.watchable == page && !picture.isLive && picture.isHidden }
            window.setContentSize(CGSize(width: 1500, height: 800))
            try await until("the picture again") { picture.isLive && picture.frame == stage.layout.chatPicture }
            // The page itself, and back.
            #expect(picture.accessibilityPerformPress())
            try await until("the page") { stage.layout.view == .page && !picture.isLive }
            #expect(shell.view == .page && store.activeID == page && !picture.isLive)
            #expect(store.models[page]?.page?.engine.view.window != nil, "the page is in view itself")
            shell.showFullChat(from: .pointer)
            try await until("the picture once more") {
                shell.view == .chat && picture.isLive && picture.tab == page && !picture.isHidden
            }
            #expect(picture.frame == stage.layout.chatPicture && !picture.isHidden)
            shell.stopAnswer()
            try await until("the picture to go") { picture.isHidden && !picture.isLive }
            await finish()
        }

        @Test func `the pages of a task are icons, and beside each other they keep to the place of the page`() async throws {
            window.setContentSize(CGSize(width: 1500, height: 900))
            let mine = try await open("page/1")
            try await ai.will(
                .call("open_page", ["url": ai.pages.appending(path: "page/2").absoluteString]),
                .call("open_page", ["url": ai.pages.appending(path: "page/3").absoluteString]), .endless)
            shell.showPagePanel(from: .keyboard)
            shell.input?.includesPage = true
            shell.ask("Look around")
            let chat = try #require(shell.chat), picture = try #require(stage.picture)
            try await until("two pages") { chats.taskPages[chat.id]?.count == 2 && picture.isLive }
            try await until("the icons to be there") { stage.pageIcons != nil }
            let icons = try #require(stage.pageIcons)
            try await until("the icons") { !icons.isHidden && icons.frame.minY >= picture.frame.maxY }
            // A click on an icon brings its page into the picture, and leaves the view alone.
            let other = try #require(chats.taskPages[chat.id]?.map(\.id).first { $0 != picture.tab })
            chats.keepPicture(on: other, of: chat.id)
            try await until("the other page") { picture.tab == other }
            #expect(store.activeID == mine)

            shell.showAllPages(of: chat.id, from: .keyboard)
            let grid = try #require(stage.allPages)
            #expect(grid.frame == stage.layout.page && grid.pictures.count == 2 && grid.pictures.allSatisfy(\.isLive))
            #expect(store.activeID == mine)
            let escape = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
            window.sendEvent(escape)
            try await until("it closes") { stage.allPages == nil }
            #expect(grid.pictures.allSatisfy { !$0.isLive } && shell.pagesTogether.isEmpty)
            // Another tab ends it as well, and so does the end of the task.
            shell.showAllPages(of: chat.id, from: .keyboard)
            let one = try #require(stage.allPages?.pictures.first)
            #expect(one.accessibilityPerformPress())
            #expect(stage.allPages == nil && chats.taskPages[chat.id]?.map(\.id).contains(store.activeID ?? mine) == true)
            shell.showAllPages(of: chat.id, from: .keyboard)
            shell.stopAnswer()
            try await until("the end") { stage.allPages == nil && icons.isHidden }
            await finish()
        }

        @Test func `a task keeps going when the person changes the tab`() async throws {
            let mine = try await open("page/1"), other = try await open("page/3")
            let (chat, _) = try await beginTask()
            store.select(mine, from: .pointer)
            #expect(shell.panel == .task(chat.id) && shell.chat === chat && store.activeID == mine)
            store.select(other, from: .pointer)
            #expect(shell.panel == .task(chat.id) && chat.isRunning)
            await finish()
        }

        @Test func `what is typed for a task and for the page stays apart`() async throws {
            _ = try await open("page/1")
            let id = pretend(1)[0]
            shell.toggleAssistant(from: .keyboard)
            shell.input?.text = "For the page"
            shell.openTask(id, from: .keyboard)
            #expect(shell.input?.text == "" && shell.input?.includesPage == false)
            shell.input?.text = "For the task"
            shell.openList(from: .keyboard)
            #expect(shell.input?.text == "For the page", "the page has no chat yet, so a question from the list is about it")
            shell.closeList(from: .keyboard)
            #expect(shell.input?.text == "For the task")
            shell.closePanel(from: .keyboard)
            shell.toggleAssistant(from: .keyboard)
            #expect(shell.input?.text == "For the page")
            await finish()
        }

        // MARK: Its tabs

        @Test func `a page is kept as a tab, and stays in its chat`() async throws {
            _ = try await open("page/1")
            let (chat, page) = try await beginTask()
            chats.keepTabs([page], from: .keyboard)
            #expect(store.tabs.tabs.contains { $0.id == page } && store.tabs.aside.isEmpty)
            #expect(chats.owners[page] == chat.id && chats.openedTabs(of: chat.id).isEmpty)
            await finish()
        }

        @Test(arguments: TabLayout.allCases) func `a page of a task is dragged into the list of tabs, or not`(tabs: TabLayout)
            async throws
        {
            _ = try await open("page/1")
            shell.look.set(tabs)
            defer { shell.look.set(TabLayout.vertical) }
            let (_, page) = try await beginTask()
            let area = stage.layout.tabArea(contentWidth: 200)
            stage.hold(.tabs([page]), at: inWindow(area.center))
            shell.cancelHold?()
            #expect(store.tabs.aside.map(\.id) == [page], "Escape leaves it where it was")
            stage.letGo(drops: true)
            stage.hold(.tabs([page]), at: inWindow(area.center))
            stage.hold(.tabs([page]), at: inWindow(area.center))
            #expect(stage.letGo(drops: true))
            #expect(store.tabs.aside.isEmpty && store.tabs.tabs.contains { $0.id == page })
            await finish()
        }

        @Test func `a tab is given to a task by hand and by menu`() async throws {
            let one = try await open("page/1"), two = try await open("page/3")
            store.select(one, from: .keyboard)
            let id = pretend(1)[0]
            shell.openList(from: .keyboard)
            await window.rest()
            let list = try #require(stage.list), row = try #require(list.rows.frames[id])
            let place = inWindow(CGPoint(x: list.frame.minX + row.midX, y: list.frame.minY + row.midY))
            #expect(stage.hold(.tabs([two]), at: place) && list.rows.aimedAt == id)
            shell.cancelHold?()
            #expect(list.rows.aimedAt == nil && shell.isListOpen)
            stage.letGo(drops: true)
            stage.hold(.tabs([two]), at: place)
            stage.hold(.tabs([two]), at: place)
            #expect(stage.letGo(drops: true))
            #expect(shell.panel == .task(id) && shell.input?.sharedTabs == [two])
            // The page in view goes along with its own switch.
            shell.give([one], to: id)
            #expect(shell.input?.includesPage == true)
            await finish()
        }

        // MARK: Around it

        @Test func `AI off takes the panel away, and no tab gets lost`() async throws {
            _ = try await open("page/1")
            let (_, page) = try await beginTask()
            shell.ai.set(.none)
            #expect(!shell.hasPanel && stage.list == nil && stage.picture == nil)
            #expect(store.tabs.tabs.contains { $0.id == page } && store.tabs.aside.isEmpty)
            #expect(!shell.isAvailable(.showTasks))
            await shell.profile.closing?.value
            await finish()
        }

        @Test func `in a narrow window the panel lies over the page and moves nothing`() async throws {
            _ = try await open("page/1")
            window.setContentSize(CGSize(width: 780, height: 560))
            let before = stage.layout
            shell.openPanel(from: .keyboard)
            #expect(stage.layout.isPanelFloating)
            #expect(stage.layout.page == before.page && stage.layout.addressBar == before.addressBar)
            await finish()
        }

        @Test func `the panel gets wider and narrower without a mouse`() async throws {
            _ = try await open("page/1")
            defer { shell.look.setPanelWidth(ShellLayout.assistantWidth) }
            #expect(!shell.isAvailable(.widenPanel))
            shell.openPanel(from: .keyboard)
            let before = stage.layout.assistantPanel.width
            shell.perform(.widenPanel, from: .keyboard)
            #expect(stage.layout.assistantPanel.width == before + 40)
            for _ in 0..<30 where shell.isAvailable(.narrowPanel) { shell.perform(.narrowPanel, from: .keyboard) }
            #expect(stage.layout.assistantPanel.width == ShellLayout.assistantWidths.lowerBound)
            await finish()
        }

        @Test func `pages AI opened before tasks had tabs of their own move into their task`() async throws {
            let mine = try await open("page/1")
            let (chat, page) = try await beginTask()
            shell.closePanel(from: .keyboard)
            // The core notes it when the step is over.
            let core = try #require(store.tabs[page]?.task)
            try await until("the core knows which page is its own") {
                (try? await chats.core?.center.engine?.chat(chat: core).aiTabs) == [page.text]
            }
            // As the version before wrote it: its page is in a group among the tabs, and there is no list of such pages.
            store.arrange { list in
                list.keep([page])
                list.group([page], name: "Look around")
            }
            var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(store.tabs)) as? [String: Any])
            json["aside"] = nil
            let old = try JSONDecoder().decode(TabList.self, from: JSONSerialization.data(withJSONObject: json))
            store.arrange { $0 = old }
            #expect(store.tabs.isFromBeforeTasks && store.tabs.tabs.contains { $0.id == page })
            await chats.core?.load()
            #expect(store.tabs.aside.map(\.id) == [page])
            #expect(store.tabs.groups.isEmpty && store.activeID == mine)
            #expect(chats.openedTabs(of: chat.id) == [page])
            #expect(!store.tabs.isFromBeforeTasks)
            await finish()
        }

        // MARK: Windows, profiles and private windows

        @Test func `a width that changes in one window is the width of all of them, with the tabs in it`() async throws {
            let center = WindowCenter()
            center.motion.override(.reduced)
            await center.start()
            let one = try #require(center.windows.first).shell, two = center.open(nil).shell
            let hidden = center.openPrivate(from: one.space).shell
            one.ai.set(.all)
            for shell in [one, two] { shell.toggleAssistant(from: .keyboard) }
            defer {
                one.look.setSidebarWidth(ShellLayout.sidebarWidth)
                one.look.setPanelWidth(ShellLayout.assistantWidth)
                one.look.setHidesSidebar(false)
            }
            func check(_ place: String) {
                for shell in [one, two, hidden] {
                    guard let stage = shell.stage as? StageView else { return _ = Issue.record("no stage") }
                    let tabs = TabArea.arrangement(for: shell).frames(shell.store.outline).size.width
                    #expect(stage.layout == shell.layout(in: stage.bounds.size), "\(place): the window follows")
                    #expect(tabs <= stage.tabs.frame.width, "\(place): no tab is wider than the list")
                    #expect(stage.tabs.frame.maxX <= stage.layout.sidebar.maxX, "\(place): the list is in the sidebar")
                    #expect(stage.layout.sidebarWidth == one.sides.sidebar, "\(place)")
                }
            }
            for width in [180.0, 240, 400, 180] {
                one.finishSidebar(at: width)
                check("\(width)")
            }
            two.finishSidebar(at: ShellLayout.sidebarWidth)
            check("the other window")
            one.resizeSidebar(to: 300)
            #expect(two.sides.sidebar == 240, "while the hand moves only its own window follows")
            let stage = try #require(two.stage as? StageView)
            #expect(TabArea.arrangement(for: two).frames(two.store.outline).size.width <= stage.tabs.frame.width)
            one.finishSidebar()
            check("after dragging")
            two.finishPanel(at: 420)
            #expect(one.sides.panel == 420)
            check("the panel")
            one.toggleSidebar(from: .keyboard)
            #expect(!two.isSidebarOpen)
            check("hidden")
            await center.prepareToQuit()
        }

        @Test func `all windows of a profile show the same tasks, other profiles and private windows none of them`() async throws
        {
            let center = WindowCenter()
            center.motion.override(.reduced)
            await center.start()
            let one = try #require(center.windows.first).shell, two = center.open(nil).shell
            one.ai.set(.all)
            let work = center.addProfile("Work")
            center.show(work.id)
            let other = try #require(center.windows.last).shell, hidden = center.openPrivate(from: one.space).shell
            #expect(other.space.profile.name == "Work" && hidden.space.isPrivate)
            for shell in [one, two, other] {
                shell.store.open(ai.pages.appending(path: "page/1"), from: .keyboard)
            }
            let chats = try #require(one.chats)
            var chat = Chat(question: "Find a train", at: .now)
            chat.apply(.status("Comparing times"), at: .now)
            chats.put(chat)
            #expect(one.sign == .working(1) && two.sign == .working(1))
            #expect(other.sign == .rest && other.chats?.tasks.isEmpty == true && hidden.sign == .rest)
            // It is there in both windows, each beside a page of its own.
            one.openTask(chat.id, from: .keyboard)
            #expect(two.panel == .page && !two.hasPanel)
            two.openTask(chat.id, from: .keyboard)
            #expect(one.chat === two.chat && one.input !== two.input)
            // What happens in a private window is written nowhere, so no list knows of it.
            hidden.ai.set(.all)
            if let secret = hidden.chats {
                secret.put(Chat(question: "Nobody knows", at: .now))
                #expect(secret !== chats)
            }
            #expect(chats.tasks.map(\.title) == ["Find a train"] && other.chats?.tasks.isEmpty == true)
            await center.prepareToQuit()
            center.windows.forEach { $0.window.orderOut(nil) }
            center.windows.forEach { $0.shell.shutDown() }
        }

        @Test func `with the sidebar hidden the panel and its task are the same`() async throws {
            _ = try await open("page/1")
            shell.perform(.toggleSidebar, from: .keyboard)
            defer { shell.perform(.toggleSidebar, from: .keyboard) }
            let (_, page) = try await beginTask()
            #expect(stage.layout.page.minX < 20 && stage.layout.page.maxX < stage.layout.assistantPanel.minX)
            try await until("the picture") { stage.picture?.isLive == true && stage.picture?.tab == page }
            shell.closePanel(from: .keyboard)
            #expect(!shell.hasPanel && stage.layout.page.maxX > stage.bounds.width - 20)
            await finish()
        }

        @Test func `a row under the pointer shows what AI sees, and the page of the person stays`() async throws {
            let mine = try await open("page/1")
            let (chat, page) = try await beginTask()
            shell.openList(from: .keyboard)
            #expect(shell.isListOpen && shell.pictured == nil)
            shell.hoveredTask = chat.id
            try await until("the picture") { stage.picture?.isLive == true && stage.picture?.tab == page }
            shell.hoveredTask = nil
            try await until("it to go") { stage.picture?.isLive == false }
            #expect(store.activeID == mine)
            await finish()
        }
    }
}
