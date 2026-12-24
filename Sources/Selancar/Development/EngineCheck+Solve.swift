import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine

/// The small window over the person's page, with a made-up test for people that only takes a real click.
extension EngineCheck {
    private var panel: CheckPanel? { (shell.stage as? StageView)?.checkPanel }

    func solve() async {
        guard let chats = shell.chats, LaunchOptions.value(after: "--ai-api") != nil else {
            return skip("the small window for tests for people", "no --ai-api")
        }
        shell.ai.set(.all)
        let checks = chats.checks
        // Three tasks, each from a tab of its own.
        for number in 1...3 {
            _ = store.openNewTab(from: .keyboard)
            shell.ask("Look at the closed shop")
            check("task \(number) waits for the person", await wait(15) { checks.items.count == number }, "\(checks.items.count)")
        }
        guard checks.items.count == 3 else { return }
        let mine = store.open(pages.appending(path: "page/1"), from: .keyboard)
        _ = await wait { self.page.title == "Board shapes" && !self.page.isLoading }
        check("nothing opens by itself", panel == nil && checks.open == nil)
        let before = page.engine.view.frame, own = page.engine.view

        checks.solve(checks.items[0].chat, in: shell)
        guard await wait(until: { self.panel != nil }), let first = panel else { return check("Solve opens it", false) }
        await pause(0.8)
        check("Solve opens it over the page", window.contentView?.bounds.contains(first.frame) == true, "\(first.frame)")
        check("the page below stays as it was", store.activeID == mine && page.engine.view === own && own.frame == before)
        check("it says how many wait", checks.count == "1 of 3", checks.count ?? "")
        check("the keyboard is in it", first.hasKeyboard)

        // Space presses the button that the page has put the keyboard on.
        let item = checks.items[0]
        guard let model = store.models[item.tab]?.page else { return check("it has the real page", false) }
        await press(model)
        check(
            "a click solves it, and the next one takes its place",
            await wait(8) { checks.items.count == 2 && checks.count == "2 of 3" }, "\(checks.items.count), \(checks.count ?? "")")
        check("the first task has gone on", await wait(10) { chats.models[item.chat]?.isRunning != true })

        window.setContentSize(NSSize(width: 620, height: 520))
        await pause(0.8)
        check(
            "it fits into a small window", panel.map { window.contentView!.bounds.contains($0.frame) } == true,
            "\(panel?.frame ?? .zero) in \(window.contentView!.bounds)")
        if let next = checks.items.first, let page = store.models[next.tab]?.page {
            _ = await say("document.getElementById('human').focus(); return ''", page)
            page.engine.focus()
            key(" ", 49)
            check("the keyboard alone solves one", await wait(8) { checks.items.count == 1 }, "\(checks.items.count)")
        }
        await pause(0.5)
        key("\u{1B}", 53)
        check("Escape puts it away, and the task still waits", await wait { self.panel == nil && checks.items.count == 1 })
        if let last = checks.items.first {
            checks.solve(last.chat, in: shell)
            _ = await wait { self.panel != nil }
            checks.skip()
            check("leaving the site ends the wait", await wait(8) { checks.items.isEmpty && self.panel == nil })
        }
        check(
            "the person's page is where it was",
            store.activeID == mine && page.engine.view === own && page.title == "Board shapes",
            "\(store.activeID == mine), \(page.engine.view === own), \(page.title)")
        window.setContentSize(NSSize(width: 1280, height: 800))
    }

    /// Where the button is on screen now, inside the small window.
    private func press(_ model: PageModel) async {
        let text = await say(
            "const r = document.getElementById('human').getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2].join()",
            model)
        let place = text.split(separator: ",").compactMap { Double($0) }
        guard place.count == 2 else { return check("the button is on the page", false, text) }
        let view = model.engine.view
        mouse(at: view.convert(CGPoint(x: place[0], y: view.isFlipped ? place[1] : view.bounds.height - place[1]), to: nil))
    }
}
