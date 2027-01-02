import AppKit
import NuaCore
import NuaEngine
import NuaWebKit
import Testing
import WebKit

@testable import Nua

/// Work and personal in one window: each comes back as it was left, and nothing crosses over.
extension AppTests {
    @Suite struct ProfileSwitchTests {
        private let center = WindowCenter()
        private let ai = PretendAI.shared

        /// Two profiles, with "Personal" in view and one page open.
        private func start() async throws -> (window: BrowserWindow, personal: Profile, work: Profile) {
            Preferences.useScratch()
            center.motion.override(.reduced)
            await center.start()
            let window = try #require(center.windows.first).window
            let work = center.addProfile("Work")
            try await open("page/1", in: window)
            return (window, center.profiles.first, work)
        }

        private func open(_ path: String, in window: BrowserWindow) async throws {
            let shell = window.shell, tab = shell.store.open(ai.pages.appending(path: path), from: .keyboard)
            // The list learns the title a moment after the page has it.
            try await until("the page \(path)") {
                shell.store.models[tab]?.page?.engine.state.isLoading == false && shell.store.tabs[tab]?.title.isEmpty == false
            }
        }

        private func end() async {
            await center.prepareToQuit()
            for window in Set(center.windows.map(\.window)) { window.orderOut(nil) }
            center.windows.forEach { $0.shell.shutDown() }
        }

        private func name(_ window: BrowserWindow) -> String { window.shell.space.profile.name }

        // MARK: In the same window

        @Test func `a profile comes back in the same window as it was left, with typed text and the keyboard`() async throws {
            let (window, personal, work) = try await start()
            let first = window.shell, tabs = first.store.tabs, page = first.store.activePage?.engine.view
            first.showPagePanel(from: .keyboard)
            first.input?.text = "half a sentence"
            #expect(window.firstResponder === window.stage.input.text)

            center.show(work.id, in: window, from: .keyboard)
            #expect(name(window) == "Work" && window.shell !== first && center.front === window.shell)
            #expect(Set(center.windows.map(\.window)).count == 1, "no other window")
            #expect(window.shell.store.tabs.tabs.allSatisfy { tab in tabs[tab.id] == nil })
            #expect(first.stage?.isWindowVisible == false && page?.isHiddenOrHasHiddenAncestor == true)
            try await open("page/2", in: window)
            let second = window.shell

            center.show(personal.id, in: window, from: .keyboard)
            #expect(window.shell === first && first.store.tabs == tabs)
            #expect(
                first.store.activePage?.engine.view === page && page?.isHiddenOrHasHiddenAncestor == false,
                "it did not load again")
            #expect(first.input?.text == "half a sentence" && first.isAssistantOpen)
            #expect(window.firstResponder === window.stage.input.text, "the keyboard is where it was")
            center.show(work.id, in: window, from: .keyboard)
            #expect(window.shell === second && second.store.activePage?.url?.path() == "/page/2")
            await end()
        }

        @Test func `a shortcut shows the other profile within a tenth of a second`() async throws {
            let (window, _, work) = try await start()
            let menu = MainMenu(shell: window.shell)
            #expect(window.shell.isAvailable(.profile2) && !window.shell.isAvailable(.profile3))
            #expect(menu.handleShortcut(AIOffTests.press("2", .control)))
            #expect(window.shell.space.profile.id == work.id)
            // The best of several rounds: whatever else the Mac does only ever makes one of them slower. It waits a
            // little before the next one. A switch that is really slow is that in all of them.
            let limit = Duration.milliseconds(isSharedMac ? 250 : 100)
            var slowest = Duration.seconds(60)
            for attempt in 1...10 where slowest >= limit {
                if attempt > 1 { try await Task.sleep(for: .milliseconds(200)) }
                var round = Duration.zero
                for number in [1, 2, 1, 2] {
                    let time = ContinuousClock().measure {
                        window.shell.perform(BrowserCommand.profiles[number - 1], from: .keyboard)
                        window.displayIfNeeded()
                    }
                    #expect(window.shell.space.profile.id == center.profiles.all[number - 1].id)
                    round = max(round, time)
                }
                slowest = min(slowest, round)
            }
            #expect(slowest < limit, "\(slowest)")
            print("Switching profiles took \(slowest) at most")
            await end()
        }

        @Test func `with one profile there is nothing to switch`() async throws {
            Preferences.useScratch()
            await center.start()
            let window = try #require(center.windows.first).window
            #expect(!window.shell.hasProfileRow && window.shell.letters == 0 && !window.shell.isAvailable(.profile1))
            #expect(center.neighbor(of: window, 1) == nil && window.shell.store.placesForLink().isEmpty)
            await end()
        }

        // MARK: Several windows

        @Test func `a profile in view in another window comes forward there, and can stand beside this one`() async throws {
            let (window, personal, work) = try await start()
            center.show(work.id, in: window, from: .keyboard)
            let shell = window.shell
            center.show(personal.id, in: window, from: .keyboard)
            center.openApart(work.id)
            let other = try #require(center.windows.first { $0.shell === shell })
            #expect(other.window !== window && other.isInView && name(window) == "Personal", "with the tabs it had")
            center.show(work.id, in: window, from: .keyboard)
            #expect(name(window) == "Personal" && center.windows.count == 2, "it is not there twice")
            await end()
        }

        @Test func `a private window stays private`() async throws {
            let (window, _, work) = try await start()
            let hidden = center.openPrivate(from: window.shell.space)
            center.show(work.id, in: hidden.window, from: .keyboard)
            #expect(hidden.window.shell.space.isPrivate && hidden.isInView)
            #expect(center.neighbor(of: hidden.window, 1) == nil && hidden.shell.store.placesForLink().isEmpty)
            #expect(!center.takesHome(ai.pages, from: hidden.shell, opensHere: {}))
            await end()
        }

        @Test func `closing a window keeps the tabs of the profile that was not in view`() async throws {
            let (window, personal, work) = try await start()
            center.show(work.id, in: window, from: .keyboard)
            try await open("page/3", in: window)
            let shell = window.shell
            center.show(personal.id, in: window, from: .keyboard)
            let next = center.open(personal)
            window.close()
            try await until("the window is gone") { !center.windows.contains { $0.window === window } }
            center.show(work.id, in: next.window, from: .keyboard)
            #expect(next.window.shell === shell && shell.store.activePage?.url?.path() == "/page/3")
            await end()
        }

        @Test func `the next start brings back both profiles in one window`() async throws {
            let (window, _, work) = try await start()
            try await open("page/4", in: window)
            center.show(work.id, in: window, from: .keyboard)
            try await open("page/5", in: window)
            await end()
            let next = WindowCenter()
            next.motion.override(.reduced)
            await next.start()
            #expect(Set(next.windows.map(\.window)).count == 1 && next.windows.count == 2)
            let back = try #require(next.windows.first).window
            #expect(name(back) == "Work" && back.shell.store.tabs.active?.url?.path() == "/page/5")
            next.show(next.profiles.first.id, in: back, from: .keyboard)
            #expect(back.shell.store.tabs.active?.url?.path() == "/page/4")
            await next.prepareToQuit()
            back.orderOut(nil)
            next.windows.forEach { $0.shell.shutDown() }
        }

        // MARK: Work goes on

        @Test func `a task in the other profile goes on, and the letter says when it needs an answer`() async throws {
            let (window, personal, work) = try await start()
            window.shell.ai.set(.all)
            let chats = try #require(window.shell.chats)
            var chat = Chat(question: "Find a train", at: .now)
            chats.put(chat)
            center.show(work.id, in: window, from: .keyboard)
            #expect(chats.models[chat.id]?.isRunning == true && !center.needsAnswer(personal.id))
            #expect(window.shell.chats?.tasks.isEmpty == true, "the other profile knows nothing of it")
            chat.request(ChatRequest(.question, "Which one?", options: ["7:00"]), at: .now)
            chats.put(chat)
            #expect(center.needsAnswer(personal.id) && !center.needsAnswer(work.id))
            center.show(personal.id, in: window, from: .keyboard)
            #expect(window.shell.sign == .needsAnswer(1))
            await end()
        }

        // MARK: Swiping

        @Test func `a swipe follows the hand, turns back at any point, and switches when it lets go`() async throws {
            let (window, personal, work) = try await start()
            center.motion.override(.full)
            let swipe = window.swipe, stage = window.stage, width = stage.tabs.frame.width
            swipe.begin(on: stage)
            swipe.move(by: -width * 0.8, at: 1)
            #expect(abs(stage.tabs.slidOnScreen + width * 0.8) < 1)
            swipe.move(by: width * 0.7, at: 2)
            swipe.end()
            #expect(name(window) == "Personal", "the hand went back")
            try await until("the tabs are back") { stage.tabs.slidOnScreen == 0 }
            swipe.begin(on: stage)
            swipe.move(by: width * 0.9, at: 3)
            #expect(stage.tabs.slidOnScreen < width * 0.3, "before the first one there is nothing")
            swipe.end()
            #expect(name(window) == "Personal")
            swipe.begin(on: stage)
            swipe.move(by: -width * 0.6, at: 4)
            swipe.end(isCancelled: true)
            #expect(name(window) == "Personal", "it was taken away from the hand")
            swipe.begin(on: stage)
            swipe.move(by: -width * 0.6, at: 5)
            swipe.end()
            #expect(window.shell.space.profile.id == work.id)
            // Halfway into place the next one begins.
            swipe.begin(on: window.stage)
            swipe.move(by: width * 0.9, at: 6)
            swipe.end()
            #expect(window.shell.space.profile.id == personal.id)
            try await until("everything is at rest") {
                window.stage.tabs.slidOnScreen == 0 && !window.stage.subviews.contains { $0 is TabsStrip }
            }
            await end()
        }

        /// A mouse without a touch surface: notches and no phases.
        private func turn(_ window: BrowserWindow, by lines: Int32, shift: Bool, isSideways: Bool, at time: UInt64) throws -> Bool
        {
            let place = window.stage.convert(window.stage.tabs.frame.center, to: nil)
            let event = try #require(
                CGEvent(
                    scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: isSideways ? 0 : lines,
                    wheel2: isSideways ? lines : 0, wheel3: 0))
            event.flags = shift ? .maskShift : []
            event.timestamp = time * NSEC_PER_MSEC
            // Without a window its place is the one on the screen, from the top.
            let screen = window.convertPoint(toScreen: place)
            event.location = CGPoint(x: screen.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - screen.y)
            let turned = try #require(NSEvent(cgEvent: event))
            return window.swipe.takes(turned, in: window, at: place)
        }

        @Test(arguments: [true, false]) func `Shift and one turn of the wheel lead to the next profile`(isSideways: Bool)
            async throws
        {
            let (window, personal, work) = try await start()
            #expect(try !turn(window, by: -1, shift: false, isSideways: isSideways, at: 1000), "without Shift the list scrolls")
            #expect(window.shell.space.profile.id == personal.id)
            for time: UInt64 in [2000, 2040, 2090] {
                #expect(try turn(window, by: -1, shift: true, isSideways: isSideways, at: time))
            }
            #expect(window.shell.space.profile.id == work.id, "three notches are one turn")
            #expect(try turn(window, by: -1, shift: true, isSideways: isSideways, at: 3000))
            #expect(window.shell.space.profile.id == work.id, "it is the last one")
            #expect(try turn(window, by: 1, shift: true, isSideways: isSideways, at: 4000))
            #expect(window.shell.space.profile.id == personal.id)
            await end()
        }

        // MARK: The glow in the profile's color

        @Test func `the glow stands at the top of the sidebar, only with several profiles and while it is wanted`() async throws {
            Preferences.useScratch()
            await center.start()
            let shown = { (stage: StageView) in stage.profileGlow.colors.filter { $0.share > 0 }.map(\.color) }
            let window = try #require(center.windows.first).window
            #expect(shown(window.stage).isEmpty, "with one profile")
            center.addProfile("Work")
            let own = window.shell.space.profile.color
            #expect(shown(window.stage) == [own] && window.stage.profileGlow.frame == window.stage.sidebar.frame)
            #expect(ProfileGlow.reach(in: 750) == 250 && ProfileGlow.reach(in: 2000) == 320, "about a third")
            #expect(window.stage.barGlow.isHidden && window.shell.profileColor == own)
            let hidden = center.openPrivate(from: window.shell.space)
            #expect(shown(hidden.stage).isEmpty && hidden.shell.profileColor == nil)
            center.look.setGlowsInProfileColor(false)
            #expect(shown(window.stage).isEmpty && window.shell.profileColor == nil)
            center.look.setGlowsInProfileColor(true)
            DisplayNeeds.shared.ask(for: [.contrast])
            defer { DisplayNeeds.shared.ask(for: []) }
            #expect(shown(window.stage).isEmpty && window.shell.profileColor == own, "the open tab still says it")
            await end()
        }

        @Test func `with tabs on top the glow lies behind the letter`() async throws {
            let (window, _, _) = try await start()
            center.look.set(TabLayout.horizontal)
            await window.rest()
            let glow = window.stage.barGlow
            #expect(!glow.isHidden && glow.colors.map(\.color) == [window.shell.space.profile.color])
            #expect(glow.frame.maxX > window.stage.layout.tabBadge.maxX && glow.frame.height == ShellLayout.tabRow)
            await end()
        }

        @Test func `the glow changes over with the fingers, and stands still afterwards`() async throws {
            let (window, personal, work) = try await start()
            center.motion.override(.full)
            let swipe = window.swipe, stage = window.stage, width = stage.tabs.frame.width
            func parts(_ stage: StageView) -> [TabGroup.Color: Float] {
                Dictionary(stage.profileGlow.colors.map { ($0.color, $0.share) }, uniquingKeysWith: +)
            }
            swipe.begin(on: stage)
            swipe.move(by: -width * 0.25, at: 1)
            #expect(abs((parts(stage)[work.color] ?? 0) - 0.25) < 0.01 && abs((parts(stage)[personal.color] ?? 0) - 0.75) < 0.01)
            swipe.move(by: width * 0.25, at: 2)
            swipe.end()
            #expect(parts(stage)[personal.color] == 1)
            swipe.begin(on: stage)
            swipe.move(by: -width * 0.6, at: 5)
            swipe.end()
            #expect(window.shell.space.profile.id == work.id && parts(window.stage)[work.color] == 1)
            try await until("it stands still") {
                window.stage.profileGlow.layer?.sublayers?.allSatisfy { $0.animationKeys()?.isEmpty ?? true } == true
            }
            await end()
        }

        // MARK: Addresses in another profile

        @Test func `an address opens in the other profile, and nothing else goes along`() async throws {
            let (window, personal, work) = try await start()
            let first = window.shell, tabs = first.store.tabs
            let place = try #require(first.store.placesForLink().first)
            #expect(place.title == "Open Link in Work")
            place.open(ai.pages.appending(path: "page/6"))
            #expect(window.shell.space.profile.id == work.id && window.shell.store.tabs.active?.url?.path() == "/page/6")
            #expect(window.shell.space.engine !== first.space.engine, "with sign-ins of its own")
            #expect(first.store.tabs == tabs)
            center.show(personal.id, in: window, from: .keyboard)
            #expect(first.store.activePage?.url?.path() == "/page/1")
            await end()
        }

        @Test func `a site can always open in one profile, and Open Here undoes it`() async throws {
            let (window, _, work) = try await start()
            let first = window.shell, url = ai.pages.appending(path: "page/7"), site = try #require(ProfileList.site(of: url))
            center.setHome(of: site, work.id)
            first.store.openNewTab(from: .keyboard)
            first.run(.openPage(url), from: .keyboard)
            #expect(window.shell.space.profile.id == work.id && window.shell.store.tabs.active?.url == url)
            let notice = try #require(window.shell.notice)
            #expect(notice.text == "Opened in Work" && notice.action?.title == "Open Here")
            notice.action?.run()
            #expect(window.shell === first)
            try await until("the page is here") { first.store.tabs.active?.url == url }
            await end()
        }

        @Test func `no page and no AI opens something in another profile by itself`() async throws {
            let (window, _, work) = try await start()
            let shell = window.shell, store = shell.store, tab = try #require(store.activeID)
            let site = try #require(ProfileList.site(of: ai.pages))
            store.load(URL(string: "about:blank")!, in: tab)
            center.setHome(of: site, work.id)
            let page = try #require(store.models[tab]?.page?.engine)
            let view = try #require(page.view as? WKWebView)
            // A script clicks a link and sends a form, and the page forwards by itself.
            let address = ai.pages.appending(path: "page/8").absoluteString
            _ = try? await view.evaluateJavaScript(
                "const a = document.createElement('a'); a.href = '\(address)'; document.body.append(a); a.click()")
            try await until("the page") { store.models[tab]?.page?.url?.path() == "/page/8" }
            #expect(window.shell === shell)
            // What AI opens goes through the store, which knows no other profile.
            store.open(ai.pages.appending(path: "page/9"), activate: false, task: "task", from: .pointer)
            #expect(window.shell === shell && center.windows.count == 1)
            await end()
        }
    }
}
