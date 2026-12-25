import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

extension AppTests {
    /// Sleeping, bookmarks, zoom, questions of sites, private windows and what a restart brings back.
    @Suite struct EverydayTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private var store: BrowserStore { shell.store }

        init() {
            Preferences.useScratch()
            _ = NSApplication.shared
            let motion = MotionSettings()
            motion.override(.reduced)
            shell = ShellModel(store: BrowserStore(engine: BlankEngine(), motion: motion), motion: motion)
            window = BrowserWindow(shell: shell)
            window.setContentSize(CGSize(width: 1200, height: 800))
        }

        @discardableResult
        private func open(_ count: Int, _ site: String = "site") -> [TabID] {
            (0..<count).map { store.open(URL(string: "https://\(site)\($0).example/")!, from: .keyboard) }
        }

        private func page(_ id: TabID) -> BlankPage? { store.models[id]?.page?.engine as? BlankPage }

        /// News of pages arrive a moment later.
        private func settle() async { await window.rest(quiet: .milliseconds(60)) }

        // MARK: Sleeping

        @Test func `a tab sleeps, says what it saved, and comes back where it was`() async throws {
            let ids = open(3)
            await settle()
            page(ids[0])?.place = Data("part 7".utf8)
            let result = await store.sleep([ids[0], ids[2]])
            #expect(result.count == 1 && result.memory == 50_000_000, "the one in view stays awake")
            let model = try #require(store.models[ids[0]])
            #expect(model.isAsleep && model.saved == 50_000_000)
            #expect(store.tabs[ids[0]]?.url?.host() == "site0.example", "it keeps its place in the list")
            store.select(ids[0], from: .keyboard)
            #expect(page(ids[0])?.place == Data("part 7".utf8) && model.saved == nil)
        }

        @Test func `pages that are in use do not sleep`() async {
            let ids = open(4)
            await settle()
            page(ids[0])?.activityNow.isPlayingMedia = true
            page(ids[1])?.activityNow.hasUnsentText = true
            store.needsPage = { $0 == ids[2] }
            #expect(await store.sleep(ids).count == 0)
        }

        @Test func `when memory runs short unused tabs sleep at once, and never when it is off`() async {
            let ids = open(4)
            await settle()
            await store.sleepUnused(.off, .critical)
            #expect(store.loaded.count == store.tabs.tabs.filter { store.models[$0.id]?.page != nil }.count)
            await store.sleepUnused(.balanced, now: .now.addingTimeInterval(120))
            #expect(ids.allSatisfy { store.models[$0]?.page != nil }, "all were used two minutes ago")
            await store.sleepUnused(.balanced, .critical, now: .now.addingTimeInterval(120))
            #expect(ids.dropLast().allSatisfy { store.models[$0]?.page == nil })
            #expect(store.models[ids[3]]?.page != nil)
        }

        // MARK: The page in view

        @Test func `bookmarking twice adds and removes, and undo brings it back`() {
            open(1)
            let shelf = shell.space.library.shelf
            shell.perform(.toggleBookmark, from: .keyboard)
            #expect(shelf.bookmarks.pages.map(\.url) == [URL(string: "https://site0.example/")!])
            shell.perform(.toggleBookmark, from: .keyboard)
            #expect(shelf.bookmarks.isEmpty)
            shell.notice?.action?.run()
            #expect(shelf.bookmarks.pages.count == 1)
        }

        @Test func `several tabs are bookmarked in a folder`() {
            let ids = open(3)
            shell.bookmark(ids)
            let items = shell.space.library.bookmarks.items
            #expect(items.count == 1 && items.first?.isFolder == true && items.first?.children.count == 3)
        }

        @Test func `zoom is for every tab of a site, and a new tab there has it too`() async {
            let first = store.open(URL(string: "https://maps.example/a")!, from: .keyboard)
            let other = open(1)[0]
            let second = store.open(URL(string: "https://maps.example/b")!, from: .keyboard)
            await settle()
            shell.perform(.zoomIn, from: .keyboard)
            #expect(page(first)?.zoom == 1.1 && page(second)?.zoom == 1.1 && page(other)?.zoom == 1)
            let third = store.open(URL(string: "https://maps.example/c")!, from: .keyboard)
            await settle()
            #expect(page(third)?.zoom == 1.1)
            shell.perform(.actualSize, from: .keyboard)
            #expect(page(first)?.zoom == 1)
        }

        @Test func `find opens, counts and closes, also when another tab comes into view`() async {
            let ids = open(2)
            shell.perform(.find, from: .keyboard)
            #expect(shell.find.isOpen)
            shell.find.text = "tide"
            shell.findTyped()
            await settle()
            #expect(ShellModel.words(for: shell.find.result) == "1 of 3")
            store.select(ids[0], from: .keyboard)
            #expect(!shell.find.isOpen && shell.find.result == nil)
            #expect(ShellModel.words(for: FindResult(isFound: false)) == "Not found")
        }

        // MARK: Questions of sites

        @Test func `an answer is remembered for the site, and asked only once`() async throws {
            let id = open(1)[0]
            let page = try #require(self.page(id)), site = URL(string: "https://meet.example/")!
            let answer = Task { await store.page(page, asksFor: [.camera, .microphone], site: site) }
            await settle()
            let question = try #require(shell.question)
            #expect(question.kinds == [.camera, .microphone])
            shell.answer(question, true)
            #expect(await answer.value == true)
            #expect(shell.question == nil)
            #expect(await store.page(page, asksFor: [.camera], site: site) == true, "no second question")
            #expect(shell.space.sites.rules.answer("https://meet.example", [.location]) == nil)
        }

        @Test func `closing the tab is no answer, and nothing is remembered`() async throws {
            let ids = open(2)
            let page = try #require(self.page(ids[1])), site = URL(string: "https://meet.example/")!
            let answer = Task { await store.page(page, asksFor: [.camera], site: site) }
            await settle()
            store.close(ids[1], from: .keyboard)
            #expect(await answer.value == nil)
            #expect(shell.space.sites.rules.permissions.isEmpty)
        }

        @Test func `a question goes with the page that asked, and nothing is remembered`() async throws {
            let id = open(1)[0]
            let page = try #require(self.page(id)), site = URL(string: "https://meet.example/")!
            let answer = Task { await store.page(page, asksFor: [.notifications], site: site) }
            await settle()
            #expect(shell.question != nil)
            answer.cancel()
            try await until("the card to go") { shell.question == nil }
            #expect(await answer.value == nil)
            #expect(shell.space.sites.rules.permissions.isEmpty)
        }

        @Test func `a page that was only passed has no visit, and one that was visited before keeps its own`() {
            let library = Library(folder: nil, bookmarks: nil), page = URL(string: "https://go.example/")!
            library.visit(page, title: "Go", isNew: true)
            library.passed(page)
            #expect(library.recent.map(\.visits) == [0])
            library.visit(page, title: "Go", isNew: true)
            library.visit(page, title: "Go", isNew: true)
            library.passed(page)
            #expect(library.recent.map(\.visits) == [1])
        }

        // MARK: Private windows

        @Test func `a private window writes nothing, has no AI, and shares only the bookmarks`() async {
            let space = Space.makePrivate(from: shell.space)
            #expect(space.library.shelf === shell.space.library.shelf)
            space.library.visit(URL(string: "https://secret.example/")!, title: "Secret", isNew: true)
            #expect(await space.library.history.count == 0)
            #expect(!shell.space.library.recent.contains { $0.url.host() == "secret.example" })
            let ai = AISettings(forPrivateWindow: .none)
            ai.set(.all)
            #expect(ai.isOn(.chat))
        }

        @Test func `all windows of a profile share its AI, and a private one has none of it`() async throws {
            let center = WindowCenter()
            center.motion.override(.reduced)
            await center.start()
            let first = try #require(center.windows.first)
            let second = center.open(nil), hidden = center.openPrivate(from: first.shell.space)
            #expect(first.shell.chats != nil && first.shell.chats === second.shell.chats)
            #expect(hidden.shell.chats == nil && hidden.shell.profile !== first.shell.profile)
            second.window.close()
            try await until("the window to go") { center.windows.count == 2 }
            #expect(first.shell.chats != nil)
            await center.prepareToQuit()
            for open in center.windows {
                open.window.orderOut(nil)
                open.shell.shutDown()
            }
        }

        // MARK: Apps

        @Test func `an App keeps to its site, and a sign-in that led elsewhere goes on`() async throws {
            let id = open(1, "mail")[0]
            await settle()
            let blank = try #require(page(id)), away = URL(string: "https://elsewhere.org/")!
            #expect(!store.page(blank, opensApart: away), "an ordinary tab goes there itself")
            store.arrange { $0.setHome(URL(string: "https://mail0.example/"), id) }
            #expect(store.page(blank, opensApart: away))
            #expect(!store.page(blank, opensApart: URL(string: "https://mail0.example/inbox")!))
            blank.load(URL(string: "https://login.org/")!)
            #expect(!store.page(blank, opensApart: away))
        }

        // MARK: Windows and restarts

        @Test func `tabs move to a new window and back, with the same page`() async throws {
            let center = WindowCenter()
            center.motion.override(.reduced)
            await center.start()
            let one = try #require(center.windows.first)
            let id = one.shell.store.open(URL(string: "http://127.0.0.1:9/")!, from: .keyboard)
            let page = try #require(one.shell.store.models[id]?.page)
            one.shell.perform(.moveToNewWindow, from: .keyboard)
            let two = try #require(center.windows.last)
            #expect(center.windows.count == 2 && one.shell.store.tabs[id] == nil)
            #expect(two.shell.store.models[id]?.page === page && two.shell.store.tabs.activeID == id)
            #expect(page.engine.view.window === two.window && page.engine.delegate === two.shell.store)
            #expect(!two.shell.isAvailable(.moveToNewWindow), "it is alone there already")
            center.move([id], from: two.shell, to: one)
            #expect(one.shell.store.models[id]?.page === page && page.engine.view.window === one.window)
            await settle()
            #expect(center.windows.count == 1, "an empty window closes")
            let hidden = center.openPrivate(from: one.shell.space)
            #expect(!center.canMove([id], from: one.shell, to: hidden) && center.windows(beside: one.shell).isEmpty)
            // Or its session is written while the next test reads one.
            await center.prepareToQuit()
            center.windows.forEach { $0.window.orderOut(nil) }
            center.windows.forEach { $0.shell.shutDown() }
        }

        @Test func `after the change of the engine it says once that sites ask to sign in again`() async throws {
            Preferences.store.removeObject(forKey: "toldAboutSignIns")
            var said: [Bool] = []
            // As before the change, then twice with our own engine.
            for engine in [nil, BlankEngine(), BlankEngine()] as [(any BrowserEngine)?] {
                let center = WindowCenter()
                center.motion.override(.reduced)
                center.engine = engine
                await center.start()
                said.append(center.front?.notice?.text.contains("sign in to sites again") == true)
                center.front?.store.addSleeping(URL(string: "https://desk.example/")!, title: "Desk")
                #expect(center.front?.store.tabs.tabs.contains { $0.title == "Desk" } == true)
                await center.prepareToQuit()
                center.windows.forEach { $0.window.orderOut(nil) }
                center.windows.forEach { $0.shell.shutDown() }
            }
            #expect(said == [false, true, false])
        }

        @Test func `a restart brings back windows, tabs, pins, groups, drafts and split view`() async throws {
            let first = WindowCenter()
            first.motion.override(.reduced)
            await first.start()
            let one = try #require(first.windows.first?.shell)
            for n in 0..<4 { one.store.addSleeping(URL(string: "https://tab\(n).example/")!, title: "Tab \(n)", asApp: false) }
            let ids = one.store.tabs.tabs.filter { $0.url != nil }.map(\.id)
            one.store.arrange { $0.group([ids[1], ids[2]], name: "Work") }
            one.tab?.input.text = "half a thought"
            let work = first.addProfile("Work")
            first.show(work.id)
            first.front?.store.addSleeping(URL(string: "https://desk.example/")!, title: "Desk")
            first.openPrivate(from: one.space)
            #expect(first.windows.count == 3)
            await first.prepareToQuit()
            first.windows.forEach { $0.shell.shutDown() }

            let second = WindowCenter()
            second.motion.override(.reduced)
            await second.start()
            #expect(second.profiles.all.map(\.name) == ["Personal", "Work"])
            #expect(second.windows.count == 2, "a private window does not come back")
            let back = try #require(second.windows.first { $0.shell.space.profile.name == "Personal" }?.shell)
            #expect(back.store.tabs.groups.map(\.name) == ["Work"])
            #expect(ids.allSatisfy { back.store.tabs[$0] != nil })
            #expect(back.tab?.input.text == "half a thought")
            #expect(back.notice == nil, "it ended well")
            await second.remove(work.id)
            #expect(second.windows.count == 1 && !second.hasSeveralProfiles)
            #expect(!FileManager.default.fileExists(atPath: AppFolders.profile(work.id).path))
            second.windows.forEach { $0.window.orderOut(nil) }
            second.windows.forEach { $0.shell.shutDown() }
        }

        @Test func `links and files of other apps are read, and no other kind of address`() {
            func event(_ kind: Int, _ id: Int, _ items: [NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
                let event = NSAppleEventDescriptor(
                    eventClass: AEEventClass(kind), eventID: AEEventID(id), targetDescriptor: nil, returnID: 0, transactionID: 0)
                let list = NSAppleEventDescriptor.list()
                for (index, item) in items.enumerated() { list.insert(item, at: index + 1) }
                event.setParam(items.count == 1 ? items[0] : list, forKeyword: keyDirectObject)
                return event
            }
            func links(_ texts: String...) -> [String] {
                LinksFromOutside.urls(
                    in: event(Int(kInternetEventClass), Int(kAEGetURL), texts.map { NSAppleEventDescriptor(string: $0) })
                ).map(\.absoluteString)
            }
            #expect(links("https://tides.example/a?b=c") == ["https://tides.example/a?b=c"])
            #expect(links("HTTP://tides.example/", "https://reef.example/").count == 2)
            #expect(links("javascript:alert(1)", "chrome://settings", "chrome-extension://x/", "file:///etc/hosts").isEmpty)
            let file = URL(filePath: "/tmp/a skill.selancaraction")
            let files = event(Int(kCoreEventClass), Int(kAEOpenDocuments), [NSAppleEventDescriptor(fileURL: file)])
            #expect(LinksFromOutside.urls(in: files).map(\.path) == [file.path])
        }
    }
}
