import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine

/// One click does one thing, on made-up pages: see Tools/demo/clicks.py.
extension EngineCheck {
    /// What a click led to.
    private struct Outcome {
        /// The paths of the tabs that came, and of the page itself.
        var tabs: [String], page: String
        var held: [String]
        var words: String { "page \(page), new tabs \(tabs), held \(held)" }
    }

    func clicks() async {
        guard let engine = store.space.engine.blocking else { return lacks("one click") }
        let folder = FileManager.default.temporaryDirectory.appending(path: "selancar-clicks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data("[Adblock Plus 2.0]\n! Version: 2\n||ads.example^\n".utf8).write(to: folder.appending(path: "easylist.txt"))
        let kept = folder.appending(path: "kept").path(percentEncoded: false)
        guard let rules = blockingRules(brought: folder.path(percentEncoded: false), folder: kept) else {
            return check("the list for clicks is read", false)
        }
        BlockLists.shared.stop()
        engine.useBlockingRules(path: rules.path, version: rules.version)
        guard await ready(engine, rules.version) else { return check("the engine takes the list for clicks", false) }

        for name in [
            "layer", "layer-link", "layer-gone", "layer-empty", "layer-hop", "layer-blob", "late", "late-blank", "frame",
        ] {
            let result = await press(name)
            check("no tab from \(name)", result.tabs.isEmpty && result.page == name && result.held.count == 1, result.words)
        }
        for name in ["cross", "cross-script", "cross-hop"] {
            let result = await press(name)
            check(
                "the page stays with \(name)", result.tabs.isEmpty && result.page == name && result.held == ["other.example"],
                result.words)
        }
        for name in ["two", "swap"] {
            let result = await press(name)
            check(
                "only the link of \(name)", result.tabs == ["story"] && result.page == name && result.held.count == 1,
                result.words)
        }
        for name in ["link", "form", "redirect", "door", "menu", "swap-first"] {
            let result = await press(name)
            check("\(name) works", result.tabs.isEmpty && result.page == "other" && result.held.isEmpty, result.words)
        }
        for name in ["link-tab", "card", "form-tab", "sign-in", "sign-in-late", "map", "share", "shared-later"] {
            let result = await press(name)
            // A card is an ordinary link.
            let fits =
                name == "card" ? result.tabs.isEmpty && result.page == "other" : result.tabs == ["other"] && result.page == name
            check("\(name) works", fits && result.held.isEmpty, result.words)
        }
        let apart = await press("link", .command)
        check("Command-click works", apart.tabs == ["other"] && apart.page == "link" && apart.held.isEmpty, apart.words)
        let count = store.space.downloads.list.all.count
        _ = await press("file")
        check("a download works", await wait { self.store.space.downloads.list.all.count > count })
        // A sharp screen has more pixels than points, and so has a page that is zoomed.
        for zoom in [0.5, 2.0] {
            _ = await visit("news.example", "clicks/layer")
            page.engine.zoom = zoom
            let result = await press("layer")
            check("no tab from layer at \(Int(zoom * 100)) %", result.tabs.isEmpty && result.held.count == 1, result.words)
        }
        page.engine.zoom = 1
        await bankAndBack()
        await answers()
    }

    /// The cross of a bank leads back to the shop, and Back leads out of a trap in one step.
    private func bankAndBack() async {
        _ = await visit("shop.example", "clicks/shop")
        await pressIt()
        _ = await wait { self.page.title == "bank" }
        await pause(0.3)
        await pressIt()
        check("a cross that leads back works", await wait { self.page.title == "story" }, page.title)

        _ = await visit("news.example", "clicks/trap")
        await pressIt()
        _ = await wait { self.page.title == "Trapped" }
        await pause(0.5)
        page.engine.goBack()
        check("Back leads out of a trap in one step", await wait { self.page.title == "trap" }, page.title)
    }

    /// Open, the choice for the site, and the switch for ads.
    private func answers() async {
        let result = await press("layer")
        check("a line says so", shell.notice?.kind == ShellModel.heldKind, shell.notice?.text ?? "none")
        check(
            "the site's menu has it",
            {
                shell.toggleSitePanel(from: .keyboard); return shell.sitePanel.held.count == 1
            }(), result.words)
        shell.closeSitePanel()
        let before = store.tabs.tabs.count
        shell.notice?.action?.run()
        check(
            "Open opens it", await wait { self.store.tabs.tabs.count == before + 1 && self.page.title == "other" }, page.title)
        if let id = store.activeID { store.close(id, from: .keyboard) }
        check("and closing it leads back", await wait { self.page.title == "layer" }, page.title)

        guard let news = page.url else { return }
        store.space.blocking.setOpens(true, on: news)
        let allowed = await press("layer")
        check("an allowed site opens it", allowed.tabs == ["other"] && allowed.held.isEmpty, allowed.words)
        let elsewhere = await press("layer", host: "waves.example")
        check("no other site does", elsewhere.tabs.isEmpty && elsewhere.held.count == 1, elsewhere.words)
        store.space.blocking.setOpens(false, on: news)
        store.space.blocking.set(false, on: news)
        let off = await press("layer")
        check("without blocking on a site nothing is held", off.tabs == ["other"] && off.held.isEmpty, off.words)
        store.space.blocking.set(true, on: news)
        page.engine.load(pages.appending(path: "page/2"))
        check("what was held is gone with the page", await wait { self.page.title == "Reef map" && self.page.held.isEmpty })
    }

    private func press(_ name: String, _ keys: NSEvent.ModifierFlags = [], host: String = "news.example") async -> Outcome {
        let page = await visit(host, "clicks/\(name)")
        guard let tab = store.activeID else { return Outcome(tabs: [], page: "none", held: []) }
        // The next one must not count as the end of this one.
        shell.closeNotice()
        let before = Set(store.tabs.tabs.map(\.id))
        await pressIt(keys)
        func new() -> [TabID] { store.tabs.tabs.map(\.id).filter { !before.contains($0) } }
        // One of a certain size, as for signing in, is a small window of Chromium's.
        let known = Set(NSApp.windows.map(ObjectIdentifier.init))
        func small() -> [NSWindow] {
            NSApp.windows.filter { $0.isVisible && $0.parent == nil && !known.contains(ObjectIdentifier($0)) && $0.title != "" }
        }
        _ = await wait(3) { !new().isEmpty || !small().isEmpty || !page.held.isEmpty || page.title != name }
        // Whatever comes on top has time to come.
        await pause(0.8)
        _ = await wait(5) { new().allSatisfy { self.store.models[$0]?.page?.isLoading == false } }
        let tabs = new().map { store.models[$0]?.page?.title ?? "" } + small().map { String($0.title.prefix { $0 != " " }) }
        let outcome = Outcome(tabs: tabs, page: page.title, held: page.held.map { $0.url?.host() ?? "empty" })
        for id in new() { store.close(id, from: .keyboard) }
        small().forEach { $0.performClose(nil) }
        if store.activeID != tab { store.select(tab, from: .keyboard) }
        return outcome
    }

    /// The thing with the id "it", in the middle.
    private func pressIt(_ keys: NSEvent.ModifierFlags = []) async {
        let said = await say(
            "const box = document.getElementById('it').getBoundingClientRect(); return (box.x + Math.min(box.width, innerWidth) / 2) + ' ' + (box.y + Math.min(box.height, innerHeight) / 2)",
            page)
        let place = said.split(separator: " ").compactMap { Double($0) }
        guard place.count == 2 else { return }
        let view = page.engine.view, zoom = page.engine.zoom
        let (x, y) = (place[0] * zoom, place[1] * zoom)
        mouse(at: view.convert(CGPoint(x: x, y: view.isFlipped ? y : view.bounds.height - y), to: nil), keys)
    }
}
