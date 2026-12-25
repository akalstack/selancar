import AppKit
import SelancarCore
import SelancarEngine

/// Several extensions in one window: one panel for all of them and AI, one button, groups, and who controls a page.
/// They come from `Tools/demo/extensions.py`.
extension EngineCheck {
    private var stage: StageView { window.stage }
    private func button(_ name: String) -> ExtensionButton? { shell.extensions.buttons.first { $0.name == name } }
    private func title(_ name: String) -> String { button(name)?.tooltip.components(separatedBy: "\n").first ?? "" }

    private func load(_ names: [String]) async -> Bool {
        guard let engine = store.space.engine.extensions, let folder = LaunchOptions.value(after: "--window-extensions") else {
            return false
        }
        store.space.extensions.settle()
        for name in names {
            let problem = await engine.loadExtension(at: URL(filePath: folder).appending(path: name))
            check("\(name) loads", problem == nil, problem ?? "")
        }
        return true
    }

    func extensionsInWindow() async {
        window.setContentSize(NSSize(width: 1400, height: 860))
        await show("page/1")
        guard shell.extensions.buttons.isEmpty else { return skip("extensions together", "there are others already") }
        check("without an extension there is no button for them", stage.layout.visibleExtensions == 0)
        guard await load(["notes", "sketch", "single"]) else { return skip("extensions together", "no --window-extensions") }
        guard await wait(until: { ["Notes test", "Sketch test", "Single test"].allSatisfy { self.title($0) == "ready" } }) else {
            return check("they start", false, shell.extensions.buttons.map(\.tooltip).joined(separator: ", "))
        }
        check("all of them are behind one button", stage.layout.visibleExtensions == 1)
        await panels()
        await oneTab()
        await grouping()
        await driving()
        await many()
    }

    /// Never two panels, never a jump, and the page in each stays as it was.
    private func panels() async {
        guard let notes = button("Notes test")?.id, let sketch = button("Sketch test")?.id else { return }
        shell.pressPanel(of: notes)
        guard await wait(until: { self.shell.isExtensionOpen }) else { return check("a panel opens", false) }
        await pause(0.8)
        let place = stage.sidePanel.frame, page = stage.layout.page
        check("it has the place of the AI panel", place == stage.layout.assistantPanel, "\(place)")
        shell.pressPanel(of: sketch)
        _ = await wait { self.shell.extensions.panel?.id == sketch }
        await pause(0.5)
        var steps = 0, moved = 0, doubled = 0, empty: [String] = []
        for round in 0..<20 {
            switch round % 3 {
            case 0 where shell.chats != nil: shell.openPanel(from: .pointer)
            case 1: shell.pressPanel(of: notes)
            default: if shell.extensions.panel?.id != sketch || !shell.isExtensionOpen { shell.pressPanel(of: sketch) }
            }
            for _ in 0..<8 {
                await pause(0.02)
                steps += 1
                if stage.layout.page != page { moved += 1 }
                let chat = stage.chat.map { !$0.isHidden && $0.frame.minX < self.stage.bounds.maxX } ?? false
                // AI is also there with its list of tasks, when one of them waits for an answer.
                let list = shell.isListOpen
                let program = !stage.sidePanel.isHidden && stage.sidePanel.frame.minX < stage.bounds.maxX
                if (chat || list) && program { doubled += 1 }
                if !chat && !list && !program {
                    empty.append("round \(round): \(shell.extensions.panel?.name ?? "nothing"), open \(shell.isExtensionOpen)")
                }
            }
        }
        check("changing twenty times moves nothing", moved == 0, "\(moved) of \(steps)")
        check("there are never two of them", doubled == 0, "\(doubled) of \(steps)")
        check("and never none", empty.isEmpty, "\(empty.count) of \(steps), \(Set(empty).sorted())")
        await pause(0.5)
        check(
            "no page in a panel was loaded again, and its text is there",
            title("Notes test").hasPrefix("loads 1") && title("Sketch test").hasPrefix("loads 1")
                && !title("Notes test").hasSuffix("visible "),
            "\(title("Notes test")) / \(title("Sketch test"))")
        window.setContentSize(NSSize(width: 760, height: 560))
        await pause(0.8)
        check("in a small window it lies over the page", stage.layout.isPanelFloating && stage.layout.page.width > 360)
        window.setContentSize(NSSize(width: 1400, height: 860))
        await pause(0.8)
        if !shell.isExtensionOpen { shell.pressPanel(of: notes) }
        _ = await wait { self.shell.isExtensionOpen }
        shell.closeExtension(from: .pointer)
        check("its cross closes the panel", await wait { !self.stage.layout.hasPanel })
    }

    private func oneTab() async {
        let first = store.activeID
        guard let single = button("Single test")?.id else { return }
        shell.extensions.press(single)
        check("a panel for one tab opens there", await wait { self.shell.extensions.panel?.name == "Single test" })
        store.open(pages.appending(path: "page/2"), from: .keyboard)
        check("another tab does not have it", await wait { !self.shell.isExtensionOpen }, "\(shell.extensions.panel?.name ?? "")")
        if let first { store.select(first, from: .keyboard) }
        check(
            "and it is back with its own",
            await wait { self.shell.extensions.panel?.name == "Single test" && self.shell.isExtensionOpen })
        shell.closeExtension(from: .pointer)
        _ = await wait { !self.shell.isExtensionOpen }
    }

    private struct GroupReport: Decodable {
        struct Tab: Decodable, Equatable { let path: String, group: String }
        let step: Int
        let error: String?
        let tabs: [Tab]
    }

    /// The groups of an extension are the ones of the person.
    private func grouping() async {
        guard await load(["groups"]), await wait(until: { self.title("Groups test") == "ready" }) else { return }
        while store.tabs.tabs.count(where: { store.models[$0.id]?.page != nil }) < 4 {
            store.open(pages.appending(path: "page/3"), activate: false, from: .keyboard)
        }
        _ = await wait { self.store.models.values.compactMap(\.page).allSatisfy { !$0.isLoading } }
        for step in 0..<5 {
            func report() -> GroupReport? { try? JSONDecoder().decode(GroupReport.self, from: Data(title("Groups test").utf8)) }
            button("Groups test").map { shell.extensions.press($0.id) }
            _ = await wait { report()?.step == step }
            let shown = store.tabs.tabs.filter { store.models[$0.id]?.page != nil }.map { tab in
                let group = tab.groupID.flatMap { id in self.store.tabs.groups.first { $0.id == id } }
                return GroupReport.Tab(
                    path: tab.url?.path() ?? "",
                    group: group.map { "\($0.name) \(Self.color($0.color))\($0.isFolded ? " folded" : "")" } ?? "")
            }
            check(
                "extension and shell have the same groups, step \(step + 1)", report()?.error == nil && report()?.tabs == shown,
                report()?.error ?? "\(report()?.tabs.map(\.group) ?? []), here \(shown.map(\.group))")
        }
        for group in store.tabs.groups { store.arrange { $0.ungroup(group.id) } }
    }

    private static func color(_ color: TabGroup.Color) -> String {
        switch color {
        case .teal: "cyan"
        default: color.rawValue
        }
    }

    private func driving() async {
        guard await load(["driver"]), await wait(until: { self.title("Driver test") == "ready" }),
            let driver = button("Driver test")?.id
        else { return }
        let tab = store.activeID, guardian = CheckGuardian()
        // Where AI works it may not begin.
        (page.engine as? any PageActions)?.guardian = guardian
        shell.extensions.press(driver)
        _ = await wait { self.title("Driver test").hasPrefix("{") }
        check(
            "where AI works it cannot begin", title("Driver test").contains("\"attach\":\"no") && page.driver == nil,
            title("Driver test"))
        withExtendedLifetime(guardian) { (page.engine as? any PageActions)?.guardian = nil }

        shell.extensions.press(driver)
        check(
            "the person sees who controls the tab", await wait { self.page.driver?.name == "Driver test" },
            "\(page.url?.path() ?? ""): \(String(describing: page.driver)); \(title("Driver test").suffix(300))")
        let places = DrivenLines.places(in: stage.layout, shell: shell)
        check("with a line above the page", places.count == 1 && stage.layout.page.contains(places.first?.frame ?? .null))
        _ = await wait { self.title("Driver test").contains("\"file\"") || self.title("Driver test").contains("ended") }
        let said = title("Driver test")
        check(
            "nothing of the browser is within its reach",
            said.contains("\"attach\":\"yes\"") && said.contains("\"targets\":[\"")
                && !["chrome://", "selancar://", "file:"].contains { said.contains("\"\($0)") }
                && !said.replacing("chrome-extension://\(driver)/", with: "").contains("chrome-extension://"),
            String(said.prefix(900)))
        let start = CACurrentMediaTime()
        if let tab { shell.stopDriving(tab) }
        check("Stop ends it", await wait(2) { self.page.driver == nil })
        check(
            "within a second", CACurrentMediaTime() - start < 1, String(format: "%.0f ms", (CACurrentMediaTime() - start) * 1000))
        shell.extensions.press(driver)
        check("it cannot begin again by itself", await wait { self.page.driver?.state == .wanted })
        if let tab { shell.allowDriving(tab) }
        check("the person allows it again", await wait { self.page.driver == nil })

        // It can lead a tab to a page of the browser, as any extension can, and there it is out.
        await show("page/2")
        page.engine.load(URL(string: "\(pages.appending(path: "page/1"))#settings")!)
        _ = await wait { !self.page.isLoading && self.page.url?.fragment() == "settings" }
        shell.extensions.press(driver)
        _ = await wait { self.title("Driver test").contains("\"after\"") }
        let after = title("Driver test")
        check(
            "on a page of the browser its control ends", after.contains("\"after\":\"no") && page.driver == nil,
            String(after.suffix(300)))
    }

    /// Thirty of them do not push the address away.
    private func many() async {
        let before = stage.layout.addressBar
        guard await load((0..<30).map { String(format: "many/%02d", $0) }) else { return }
        _ = await wait { self.shell.extensions.buttons.count >= 35 }
        await pause(0.3)
        check(
            "thirty more leave the address as it was", stage.layout.addressBar == before,
            "\(before) and \(stage.layout.addressBar)")
        for button in shell.extensions.buttons.prefix(5) { store.space.extensions.set(button.id, isKept: true) }
        await pause(0.8)
        check("three can stand outside", stage.layout.visibleExtensions == 4 && store.space.extensions.kept.ids.count == 3)
        let found = await shell.items(for: "Small 07", mode: .address)
        check(
            "the command bar finds each by name",
            found.contains { if case .pressExtension = $0.action { $0.title == "Small 07" } else { false } })
        shell.extensions.isListOpen = true
        await pause(0.8)
        await checkWindowPicture("extensions")
        shell.extensions.isListOpen = false
    }
}
