import AppKit
import SelancarCore
import SelancarEngine

/// Chromium's developer tools beside a page, in every place, with everything that can stand around them.
extension EngineCheck {
    private var width: Double { get async { Double(await say("return String(innerWidth)", page)) ?? 0 } }

    private func side() -> ToolsPlace? {
        guard page.engine.tools?.window === window else { return nil }
        let all = page.engine.view.bounds.size, place = page.engine.contentPlace
        return if place.minX > 0 { .left } else if place.width < all.width { .right } else if place.height < all.height {
            .bottom
        } else {
            nil
        }
    }

    /// The page has the width it says, and a press lands where it is seen.
    private func isRight(_ name: String) async {
        let place = page.engine.contentPlace
        let fits = await eventually { abs(await self.width * self.page.engine.zoom - place.width) < 2 }
        check("\(name): the page really has that width", fits, "\(await width), \(place)")
        _ = await say("addEventListener('mousedown', e => window.pressed = e.clientX + ' ' + e.clientY); return ''", page)
        let view = page.engine.view, down = place.minY + min(120, place.height / 2)
        let point = view.convert(
            CGPoint(x: place.minX + 90, y: view.isFlipped ? down : view.bounds.height - down), to: nil)
        mouse(at: point)
        let wanted = "90 \(Int(down - place.minY))"
        check(
            "\(name): a press lands where it is seen",
            await eventually { await self.say("return pressed ?? ''", self.page) == wanted },
            await say("return window.pressed ?? 'nothing'", page))
    }

    private func move(_ command: BrowserCommand, to place: ToolsPlace?) async -> Bool {
        shell.perform(command, from: .keyboard)
        let moved = await wait(20) { self.side() == place }
        await pause(0.4)
        return moved
    }

    func developerTools() async {
        await show("page/2")
        let frame = window.frame
        defer { window.setFrame(frame, display: true) }
        window.setFrame(CGRect(origin: frame.origin, size: CGSize(width: 1500, height: 900)), display: true)
        shell.perform(.developerTools, from: .keyboard)
        check(
            "the developer tools open beside the page", await wait(20) { self.side() == .right }, "\(String(describing: side()))")
        await pause(1.5)
        await isRight("right")
        _ = await say("window.kept = 'yes'; return ''", page)

        for (command, place) in [(BrowserCommand.toolsBottom, ToolsPlace.bottom), (.toolsLeft, .left), (.toolsRight, .right)] {
            check("they go to the \(place)", await move(command, to: place))
            await isRight(place.rawValue)
        }
        let tools = page.engine.tools
        let own = Set(NSApp.windows.map(ObjectIdentifier.init))
        check("they go into a window", await move(.toolsWindow, to: nil))
        let apart = { NSApp.windows.first { !own.contains(ObjectIdentifier($0)) && $0.isVisible && $0.frame.width > 300 } }
        check("which is one of their own", await wait { apart() != nil })
        check("and the page has all of its place again", page.engine.contentPlace.size == page.engine.view.bounds.size)
        check("they come back", await move(.toolsRight, to: .right))
        check("as the same ones", page.engine.tools === tools)
        check("the page was never loaded again", await say("return window.kept ?? ''", page) == "yes")

        // Shift-Command-D, while the keyboard is in them and while it is not.
        if let tools = page.engine.tools {
            let pinned = store.tabs.tabs.filter(\.isPinned).count
            // Chromium passes on no such keys in a window that is behind, as every one is while the screen is locked.
            let wasActive = window.pretendsToBeActive
            window.pretendsToBeActive = true
            defer { window.pretendsToBeActive = wasActive }
            // The page itself, as after a click. What holds it only hands the keyboard on when Chromium asks.
            window.makeFirstResponder(tools.subviews.first ?? tools)
            await pause(0.3)
            key("d", 2, [.command, .shift])
            check(
                "Shift-Command-D goes to the place before", await wait { self.side() != .right }, "\(String(describing: side()))")
            check("and pins nothing", store.tabs.tabs.filter(\.isPinned).count == pinned)
            _ = await move(.toolsRight, to: .right)
        }

        await besideOtherThings()
        await withTroubles()
        await closing()
    }

    private func besideOtherThings() async {
        let wide = window.frame
        window.setFrame(CGRect(origin: wide.origin, size: CGSize(width: 880, height: 700)), display: true)
        check("in a narrow window they go to the bottom", await wait { self.side() == .bottom }, "\(page.engine.view.bounds)")
        await pause(1.5)
        window.setFrame(wide, display: true)
        check("and back when there is room", await wait { self.side() == .right })
        await pause(1.5)

        let tab = store.activeID, tools = page.engine.tools
        store.open(pages.appending(path: "page/3"), from: .keyboard)
        _ = await wait { !self.page.isLoading }
        check("another tab has none", page.engine.tools == nil)
        if let other = store.activeID, let tab {
            store.select(tab, from: .keyboard)
            await pause(0.5)
            check("and the first one still has the same", page.engine.tools === tools && side() == .right)
            store.close(other, from: .keyboard)
        }
        // AI goes on in a page with tools, and its points are those of the page.
        check(
            "a script still runs in the page while they are open", await say("return document.title", page) == page.title,
            page.title)
    }

    private func withTroubles() async {
        // Not awaited: a page that stands still never answers.
        Task { _ = await say("setTimeout(() => { debugger }, 0); return ''", page) }
        await pause(1.5)
        let before = store.tabs.tabs.count
        store.open(pages.appending(path: "page/1"), from: .keyboard)
        check(
            "a paused page leaves the window usable", await wait { !self.page.isLoading && store.tabs.tabs.count == before + 1 })
        if let id = store.activeID { store.close(id, from: .keyboard) }
        shell.perform(.developerTools, from: .keyboard)
        check("closing them lets the page go on", await eventually { await self.width > 0 })
        check(
            "and gives it back its place", await wait { self.page.engine.contentPlace.size == self.page.engine.view.bounds.size },
            "\(page.engine.contentPlace) of \(page.engine.view.bounds.size)")

        _ = await move(.toolsRight, to: .right)
        page.engine.end()
        check("a page that ended leaves the window as it is", await wait { self.page.failure != nil })
        page.engine.reload()
        check("and loads again beside its tools", await wait { self.page.failure == nil && !self.page.isLoading })
    }

    private func closing() async {
        let id = store.open(pages.appending(path: "page/4"), from: .keyboard)
        _ = await wait { !self.page.isLoading }
        shell.perform(.openConsole, from: .keyboard)
        check("the console opens them too", await wait(20) { self.page.engine.tools != nil })
        weak let tools = page.engine.tools
        store.close(id, from: .keyboard)
        check("a closed tab leaves no tools behind", await wait(15) { tools?.window == nil })
    }
}
