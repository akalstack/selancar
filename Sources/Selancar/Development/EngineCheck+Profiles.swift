import AppKit
import SelancarCore

/// Several windows, profiles and private windows on one engine.
extension EngineCheck {
    private func cookie(in open: WindowCenter.Open) async -> String {
        let store = open.shell.store
        store.open(pages.appending(path: "cookie"), from: .keyboard)
        let title = { store.activePage?.title ?? "" }
        _ = await wait { title().hasPrefix("Cookie") }
        return title()
    }

    func profiles() async {
        guard let center = shell.windows else { return }
        await show("cookie")
        await show("page/1")
        await show("cookie")
        check("the first profile has its cookie", page.title == "Cookie yes", page.title)

        // A tab with typed text goes to a second window and back.
        let id = store.open(pages.appending(path: "typing"), from: .keyboard)
        _ = await wait { self.page.title.hasPrefix("|") && !self.page.isLoading }
        await page.engine.didRenderCurrentSize()
        window.stage.focusPage()
        await pause(0.3)
        key("k", 40)
        _ = await wait { self.page.title.hasPrefix("k|") }
        let moving = page
        center.move([id], from: shell)
        guard let second = center.windows.last, second.shell !== shell else { return check("a tab moves to a new window", false) }
        check(
            "a tab moves to a new window with what was typed",
            await wait { second.shell.store.activePage === moving } && moving.title.hasPrefix("k|"), moving.title)
        _ = await wait { second.window.isKeyWindow }
        second.window.stage.focusPage()
        await pause(0.3)
        key("j", 38, in: second.window)
        check("and can be typed in there", await wait { moving.title.contains("j") }, moving.title)
        let mine = page.title
        check("the first window keeps its page", mine == "Cookie yes", mine)
        check("a second window has the same cookies", await cookie(in: second) == "Cookie yes")
        second.shell.store.select(id, from: .keyboard)
        center.move([id], from: second.shell, to: center.windows.first { $0.shell === shell })
        check("it moves back", await wait { self.store.models[id]?.page === moving } && moving.title.contains("j"), moving.title)
        second.window.close()
        store.close(id, from: .keyboard)
        window.makeKeyAndOrderFront(nil)
        await show("page/2")
        check("the first window goes on after the second closed", page.title == "Reef map", page.title)

        let profile = center.addProfile("Work")
        let other = center.open(profile)
        check("another profile has cookies of its own", await cookie(in: other) == "Cookie no")
        check("and keeps them", await cookie(in: other) == "Cookie yes")

        let hidden = center.openPrivate(from: shell.space)
        check("a private window has none", await cookie(in: hidden) == "Cookie no")
        let beside = center.openPrivate(from: shell.space)
        check("private windows of a profile share theirs", await cookie(in: beside) == "Cookie yes")
        hidden.window.close()
        beside.window.close()
        // Chromium ends the private profile a moment later.
        await pause(1)
        let again = center.openPrivate(from: shell.space)
        check("they are gone with the last private window", await cookie(in: again) == "Cookie no")
        again.window.close()

        await center.remove(profile.id)
        check("a deleted profile takes its window along", !center.windows.contains { $0 === other })
        window.makeKeyAndOrderFront(nil)
        await show("cookie")
        check("the first profile still has its cookie", page.title == "Cookie yes", page.title)
    }
}
