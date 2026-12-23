import AppKit
import SelancarCore
import SelancarEngine

/// What an extension gets besides its button: keys, a panel, more permissions, a helper program, the menu of a page.
extension EngineCheck {
    private var panelTest: ExtensionButton? { shell.extensions.buttons.first { $0.name == "Panel test" } }
    /// Chromium adds a line about the site.
    private var said: String { panelTest?.tooltip.components(separatedBy: "\n").first ?? "" }

    func panelExtension() async {
        let all = store.space.extensions
        guard let engine = all.engine, let folder = LaunchOptions.value(after: "--panel-extension") else { return }
        let problem = await engine.loadExtension(at: URL(fileURLWithPath: folder))
        check("an extension with a panel loads", problem == nil, problem ?? "")
        guard await wait(8, until: { self.said.hasSuffix(" ready") }), let id = panelTest?.id else {
            return check("it starts", false, said)
        }
        check(
            "the person hears that it is installed", await wait { self.shell.notice?.text == "Panel test is installed." },
            "\(shell.notice?.text ?? "no notice"), \(shell.windows?.windows.count ?? 0) windows, in front: \(shell.windows?.front === shell)"
        )
        await list(all, id)
        await keys(all, id)
        await menuOfPage()

        await show("page/2")
        store.open(URL(string: "chrome-extension://\(id)/options.html")!, from: .keyboard)
        _ = await wait { self.page.title == "ready" }
        await page.engine.didRenderCurrentSize()
        await panel()
        await permissions(all)
        await helpers()
        await takingPasswords()
        await inPrivate(all, id)
        await turningOff(all, id)
    }

    private func list(_ all: Extensions, _ id: String) async {
        await all.refresh()
        let item = all.list.first { $0.id == id }
        check(
            "Settings knows it", item?.version == "1.2" && item?.isOn == true && item?.isPrivateAllowed == false,
            "\(all.list.map(\.name))")
        check("and what it may do", item?.permissions.isEmpty == false, "\(item?.permissions.map(\.text) ?? [])")
        check(
            "and its keys", item?.shortcuts.map(\.keys) == ["⌃⇧7", "", "⌥⇧8"],
            "\(item?.shortcuts.map { "\($0.title) \($0.keys)" } ?? [])")
    }

    private func keys(_ all: Extensions, _ id: String) async {
        await show("page/2")
        shell.stage?.focusPage()
        func press(_ letter: String, _ code: UInt16, _ held: NSEvent.ModifierFlags, says wanted: String) async -> Bool {
            let before = said
            key(letter, code, held)
            return await wait(3) { self.said != before && self.said.hasSuffix(wanted) }
        }
        check("its keys work in a page", await press("*", 28, [.option, .shift], says: "command note /page/2"), said)
        check("the keys of its button work", await press("&", 26, [.control, .shift], says: "button"), said)
        all.set(id, keys: "Ctrl+Command+U", for: "note")
        check("new keys work", await press("u", 32, [.control, .command], says: "command note /page/2"), said)
        check("the old ones do not", !(await press("*", 28, [.option, .shift], says: "command note /page/2")), said)
        // Selancar itself uses these.
        all.set(id, keys: "Command+L", for: "bare")
        check("Selancar’s own keys stay its own", !(await press("l", 37, [.command], says: "command bare /page/2")), said)
        if shell.bar.isOpen { shell.closeBar(from: .keyboard) }
        all.set(id, keys: "", for: "bare")
    }

    private func menuOfPage() async {
        let before = said
        let titles = await titlesOfPageMenu(pressing: "Keep this in Panel test")
        let isChosen = await wait(5) { self.said != before && self.said.hasSuffix("menu keep") }
        check("it is in the menu of a page", isChosen, "\(titles) \(said)")
    }

    /// Closes the menu in any case: an open one keeps the app from ending.
    func titlesOfPageMenu(pressing line: String? = nil) async -> [String] {
        let opened = OpenedMenus()
        // macOS shows a menu inside another one of its own, and only that one says that it opens. So new lines count too.
        let watches = [NSMenu.didBeginTrackingNotification, NSMenu.didAddItemNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { note in
                nonisolated(unsafe) let menu = note.object as? NSMenu
                MainActor.assumeIsolated {
                    if let menu, !opened.all.contains(where: { $0 === menu }) { opened.all.append(menu) }
                }
            }
        }
        defer { for watch in watches { NotificationCenter.default.removeObserver(watch) } }
        let view = page.engine.view
        rightClick(at: view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil))
        // Its lines come after it opens.
        _ = await wait(5) { opened.all.contains { $0.items.count > 3 } }
        await pause(0.3)
        let items = opened.all.flatMap(\.items).filter { !$0.isSeparatorItem && !$0.isHidden }.map(\.title)
        for menu in opened.all { menu.cancelTracking() }
        await pause(0.3)
        for menu in opened.all {
            if let place = menu.items.firstIndex(where: { $0.title == line }) { menu.performActionForItem(at: place) }
        }
        return items
    }

    /// Clicks a button of the test page, as a person does. They lie below each other.
    private func press(_ button: String, on page: PageModel) async {
        let order = ["panel", "more", "take", "give", "native", "other"]
        let view = page.engine.view, down = 16 + 18 + CGFloat(order.firstIndex(of: button) ?? 0) * 42
        let place = CGPoint(x: 60, y: view.isFlipped ? down : view.bounds.height - down)
        mouse(at: view.convert(place, to: nil))
        await pause(0.2)
    }

    private func panel() async {
        let options = page, before = window.stage.layout.page.width
        // The first click on a new kind of page can come too early.
        for _ in 0..<4 where options.title == "ready" { await press("panel", on: options) }
        check("a panel opens beside the page", await wait { self.shell.extensions.panel?.name == "Panel test" }, options.title)
        await pause(0.8)
        let stage = window.stage
        check(
            "the page makes room for it",
            stage.layout.page.width < before && !stage.sidePanel.isHidden && stage.layout.page.maxX < stage.sidePanel.frame.minX,
            "\(Int(before)) to \(Int(stage.layout.page.width))")
        await checkWindowPicture("panel")
        store.open(pages.appending(path: "page/3"), from: .keyboard)
        _ = await wait { !self.page.isLoading }
        check("it stays with another tab", shell.extensions.panel != nil)
        // The person closes it.
        shell.extensions.closePanel()
        check("it closes", await wait { self.shell.extensions.panel == nil })
        await pause(0.8)
        check("and the page takes the room", window.stage.layout.page.width == before && stage.sidePanel.isHidden)
        if let tab = store.tabs.tabs.first(where: { store.models[$0.id]?.page === options }) {
            store.select(tab.id, from: .keyboard)
        }
        await pause(0.5)
    }

    private func permissions(_ all: Extensions) async {
        let options = page
        await press("more", on: options)
        guard await wait(8, until: { self.shell.extensionQuestion != nil }), let question = shell.extensionQuestion else {
            return check("it asks before it may do more", false, options.title)
        }
        check(
            "it asks before it may do more", question.kind == .allowMore && !question.permissions.isEmpty,
            "\(question.name): \(question.permissions.map(\.text))")
        await pause(0.8)
        await checkWindowPicture("allow")
        shell.answer(question, false)
        check("no is no", await wait { options.title == "more false" }, options.title)
        await press("more", on: options)
        _ = await wait { self.shell.extensionQuestion != nil }
        shell.extensionQuestion.map { shell.answer($0, true) }
        check("yes is yes", await wait { options.title == "more true" }, options.title)
        check("the question is gone", shell.extensionQuestion == nil && all.questions.isEmpty)
    }

    private func helpers() async {
        let options = page
        await press("native", on: options)
        check(
            "it talks to a helper program that is there for Chrome",
            await wait { options.title.hasPrefix("native {") && options.title.contains("Selancar") }, options.title)
        await press("other", on: options)
        check(
            "but not to the one of another extension", await wait { options.title.contains("failed") }, options.title)
    }

    private func takingPasswords() async {
        let options = page, passwords = store.space.passwords
        await press("take", on: options)
        check(
            "it can turn off saving passwords", await wait { options.title == "take controlled_by_this_extension" },
            options.title)
        await passwords.refresh()
        check("Settings says who did", passwords.takenBy == "Panel test", passwords.takenBy ?? "nobody")
        await press("give", on: options)
        _ = await wait { options.title == "give true" }
        await passwords.refresh()
        check("and gives it back", options.title == "give true" && passwords.takenBy == nil, options.title)
    }

    private func inPrivate(_ all: Extensions, _ id: String) async {
        guard let center = shell.windows else { return }
        let opened = center.openPrivate(from: shell.space), other = opened.shell
        other.store.open(pages.appending(path: "page/2"), from: .keyboard)
        _ = await wait { other.store.activePage?.isLoading == false }
        await pause(1)
        check(
            "a private window has none of them", !other.extensions.buttons.contains { $0.id == id },
            "\(other.extensions.buttons.map(\.name))")
        all.set(id, isPrivateAllowed: true)
        check(
            "unless the person allows it", await wait { other.extensions.buttons.contains { $0.id == id } },
            "\(other.extensions.buttons.map(\.name))")
        all.set(id, isPrivateAllowed: false)
        opened.window.close()
        window.makeKeyAndOrderFront(nil)
        // Chromium starts it again for that.
        _ = await wait { self.said.hasSuffix("ready") }
    }

    private func turningOff(_ all: Extensions, _ id: String) async {
        all.set(id, isOn: false)
        check("one that is off has no button", await wait { self.panelTest == nil })
        await all.refresh()
        check("and stays in the list", all.list.first { $0.id == id }?.isOn == false)
        all.set(id, isOn: true)
        check("it comes back", await wait { self.panelTest != nil })
        all.remove(id)
        check("removed, it is gone", await wait { self.panelTest == nil })
        await all.refresh()
        check("also from the list", !all.list.contains { $0.id == id })
    }
}

@MainActor private final class OpenedMenus {
    var all: [NSMenu] = []
}
