import AppKit
import SelancarCore
import SelancarEngine

/// A look at a link: how it opens, that its page is the same one as a tab, and that nothing typed gets lost.
extension EngineCheck {
    private var view: LinkPeekView? { window.stage.linkPeek }

    private func place(of id: String) async -> CGPoint? {
        let text = await say(
            "const r = document.getElementById('\(id)').getBoundingClientRect(); return [r.left + 20, r.top + r.height / 2].join()",
            page)
        let place = text.split(separator: ",").compactMap { Double($0) }
        guard place.count == 2 else { return nil }
        let view = page.engine.view
        return view.convert(CGPoint(x: place[0], y: view.isFlipped ? place[1] : view.bounds.height - place[1]), to: nil)
    }

    private func tap(_ id: String, _ modifiers: NSEvent.ModifierFlags = []) async {
        if let place = await place(of: id) { mouse(at: place, modifiers) }
        await pause(0.1)
    }

    /// - Returns: The page, once it is there and has drawn.
    private func look(at id: String) async -> PageModel? {
        await tap(id, .shift)
        guard await wait(until: { self.shell.peekPage.map { !$0.isLoading && $0.title != "" } == true }) else { return nil }
        await shell.peekPage?.engine.didRenderCurrentSize()
        return shell.peekPage
    }

    /// Tells the same page from one that was loaded again.
    private func birth(_ page: PageModel) async -> String { await say("return String(performance.timeOrigin)", page) }

    private func longest(_ meter: MainThreadMeter) -> Double {
        meter.stop()
        return (meter.blocks.map(\.seconds).max() ?? 0) * 1000
    }

    func peeks() async {
        // A page AI worked in stays guarded for ten seconds, and opens its links in tabs and windows until then.
        _ = await wait(15) { (self.page.engine as? any PageActions)?.guardian == nil }
        await show("peeks")
        let below = page.engine, first = store.activeID!, count = store.tabs.tabs.count, windows = NSApp.windows.count

        await say("scrollTo(0, 60); return ''", page)
        let opening = MainThreadMeter()
        opening.start()
        guard let looked = await look(at: "plain") else { return check("a link with Shift opens over the page", false) }
        note("longest hold of the interface while a look opens", longest(opening))
        check(
            "a link with Shift opens over the page, and no tab or window comes",
            store.tabs.tabs.count == count && NSApp.windows.count == windows && page.engine === below)
        check("its site is in view", looked.url?.path() == "/typing", looked.url?.absoluteString ?? "none")
        let area = view?.frame ?? .zero, panel = view?.panelOnStage ?? .zero
        check(
            "the page below stays visible around it",
            panel.minX - area.minX > 10 && area.maxX - panel.maxX > 10 && panel.minY - area.minY > 10,
            "\(panel) in \(area)")
        check("the page below did not move", await say("return String(scrollY)", page) == "60")
        check("a look is a visit", store.space.library.recent.contains { $0.url.path() == "/typing" })
        let referrer = await say("return document.referrer", looked)
        check("the site knows where the link was, as with any link", referrer.hasSuffix("/peeks"), referrer)

        await pause(0.5)
        key("w", 13)
        _ = await wait(2) { looked.title.hasPrefix("w") }
        check("keys go to the page in front", looked.title.hasPrefix("w"), looked.title)
        key("\u{1B}", 53)
        check("typed text is not lost without asking", await wait(2) { self.shell.peekAsks } && shell.peek != nil)
        key("\u{1B}", 53)
        check("and Escape stays there", !shell.peekAsks && shell.peek != nil)

        let born = await birth(looked), engine = looked.engine
        let keeping = MainThreadMeter()
        keeping.start()
        key("\r", 36, .command)
        check(
            "Command and Return keep it as a tab", await wait(2) { self.store.tabs.tabs.count == count + 1 } && shell.peek == nil)
        note("longest hold of the interface while it becomes a tab", longest(keeping))
        check(
            "the tab is in view, beside the one it came from", store.activePage?.engine === engine && view == nil,
            "\(store.tabs.tabs.map(\.displayTitle))")
        let now = await birth(looked)
        check("the page was not loaded again", now == born && looked.title.hasPrefix("w"), "\(born) and \(now)")
        await pause(0.6)
        check(
            "and fills the place of a page", engine.view.frame.size == window.stage.layout.pageRest, "\(engine.view.frame.size)")
        store.close(store.activeID!, from: .keyboard)
        check("closing it leads back", await wait(2) { self.store.activeID == first })

        _ = await look(at: "other")
        let taken = view
        key("\u{1B}", 53)
        check("Escape closes a look at once", await wait(1) { self.shell.peek == nil && taken?.superview == nil })
        await tap("other", .shift)
        _ = await wait(3) { self.shell.peek != nil }
        // Before the panel has arrived, back again.
        shell.closePeek(from: .pointer)
        check("it can be closed on its way", await wait(2) { self.shell.peek == nil && self.view == nil })
        await pause(0.4)
        check("and nothing of it is left", !window.stage.subviews.contains { $0 is LinkPeekView })

        _ = await look(at: "other")
        let beside = window.stage.convert(CGPoint(x: area.minX + 5, y: area.midY), to: nil)
        mouse(at: beside)
        check("a click beside it closes it", await wait(2) { self.shell.peek == nil })
        await pause(0.4)

        await tap("own", .shift)
        await pause(0.5)
        check("a page that uses Shift itself keeps it", shell.peek == nil && page.title == "Mine", page.title)

        await twoTabs(first)
        await another()
        await app(first)
        if let place = await place(of: "other") {
            let found = await PressWatch.link(at: place, on: page.engine)
            check("a firm press finds the link", found?.path() == "/waves", found?.absoluteString ?? "none")
        }
        if let place = await place(of: "opens") {
            check("and nothing on a button", await PressWatch.link(at: place, on: page.engine) == nil)
        }
        skip("a firm press on a real trackpad", "it needs a hand")
        if let looked = await look(at: "plain") {
            await pause(0.4)
            key("w", 13)
            _ = await wait(2) { looked.title.hasPrefix("w") }
            let id = shell.peek?.id
            store.close(first, from: .keyboard)
            check(
                "typed text is there as a tab when the tab below closes",
                await wait(3) { id.map { self.store.tabs[$0] != nil } == true } && looked.title.hasPrefix("w"))
        }
    }

    /// It waits with the page it belongs to.
    private func twoTabs(_ first: TabID) async {
        guard let looked = await look(at: "plain") else { return check("a look opens again", false) }
        let id = store.open(pages.appending(path: "page/1"), from: .keyboard)
        check("another tab shows nothing of it", shell.peek == nil && view == nil)
        store.close(id, from: .keyboard)
        check("it is there again with its tab", await wait(2) { self.shell.peekPage === looked && self.view != nil })
        key("w", 13)
        _ = await wait(2) { looked.title.hasPrefix("w") }
    }

    /// The one before has text in it. It must not be gone.
    private func another() async {
        let count = store.tabs.tabs.count, old = shell.peek?.id
        await tap("blank", .shift)
        // Only a script can reach the link below the panel.
        if shell.peek?.id == old, let link = URL(string: "/page/2", relativeTo: pages)?.absoluteURL {
            _ = store.peekAt(link, from: page.engine)
        }
        check("there is one look at a time", await wait(3) { self.shell.peek != nil && self.shell.peek?.id != old })
        check(
            "typed text in the one before becomes a tab behind",
            await wait(3) { self.store.tabs.tabs.count == count + 1 } && old.map { store.tabs[$0] != nil } == true)
        if let old { store.close(old, from: .keyboard) }
        shell.closePeek(from: .keyboard, always: true)
        await pause(0.2)
    }

    private func app(_ id: TabID) async {
        shell.toggleApp(id, from: .keyboard)
        let count = store.tabs.tabs.count
        await tap("far")
        check(
            "in an App a click on a link to another site opens it over the App",
            await wait { self.shell.peekPage?.url?.host() == "tides.localhost" } && store.tabs.tabs.count == count)
        shell.closePeek(from: .keyboard, always: true)
        await pause(0.2)
        shell.toggleApp(id, from: .keyboard)
    }
}
