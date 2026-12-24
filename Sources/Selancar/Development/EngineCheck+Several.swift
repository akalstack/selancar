import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine

/// One task on four real pages: their icons, the live picture, all of them beside each other, and what that costs.
extension EngineCheck {
    private var stage: StageView? { shell.stage as? StageView }

    func several() async {
        guard let chats = shell.chats, let core = chats.core, let hands = shell.center?.hands,
            LaunchOptions.value(after: "--ai-api") != nil
        else { return skip("several pages in one task", "no --ai-api") }
        shell.ai.set(.all)
        window.setContentSize(NSSize(width: 1500, height: 900))
        let mine = store.open(pages.appending(path: "page/1"), from: .keyboard)
        _ = await wait { self.page.title == "Board shapes" && !self.page.isLoading }
        shell.ask("Open all four pages")
        guard await wait(until: { self.shell.chatID.flatMap(core.core) != nil }), let id = shell.chatID, let chat = core.core(id)
        else {
            return check("the task begins", false)
        }
        // It answers now and then goes on forever, so the pages can be used by hand below.
        guard await wait(30, until: { chats.taskPages[id]?.count == 4 }), let stage else {
            return check("AI has four pages", false, "\(chats.taskPages[id]?.count ?? 0)")
        }
        if !shell.isAssistantOpen { shell.showPagePanel(from: .pointer) }
        await pause(1)
        let tabs = chats.taskPages[id]!.map(\.id)
        check("the page in view is still the person's", store.activeID == mine && page.title == "Board shapes")
        if let icons = stage.pageIcons, let picture = stage.picture {
            check(
                "the icons are below the live picture",
                !icons.isHidden && picture.isLive && picture.frame.maxY <= icons.frame.minY
                    && icons.frame.maxY <= stage.layout.input(height: shell.inputHeight).minY,
                "\(picture.frame), \(icons.frame)")
        } else {
            check(
                "the icons are below the live picture", false,
                "open \(shell.isAssistantOpen), list \(shell.isListOpen), \(shell.chatWithPages != nil), icons \(stage.pageIcons != nil), picture \(stage.picture != nil)"
            )
        }

        shell.closePanel(from: .pointer)
        await pause(0.8)
        check("without the panel nothing of them is left", stage.pageIcons?.isHidden != false && stage.picture?.isLive != true)
        shell.showPagePanel(from: .pointer)
        await pause(0.8)
        shell.showFullChat(from: .pointer)
        await pause(0.8)
        if shell.view == .chat, let icons = stage.pageIcons, let picture = stage.picture {
            check(
                "in a full chat they are below the picture at the top right",
                !icons.isHidden && icons.frame.minY >= picture.frame.maxY && icons.frame.width == picture.frame.width,
                "\(picture.frame), \(icons.frame)")
        } else {
            check("a full chat opens", false)
        }
        shell.showPageOfFullChat(from: .pointer)
        await pause(0.8)
        if !shell.isAssistantOpen { shell.showPagePanel(from: .pointer) }
        store.select(mine, from: .pointer)
        await pause(0.8)

        // AI jumps between the pages all the time. The picture does not.
        var changes: [Double] = [], last = chats.places[id]
        let begin = CACurrentMediaTime()
        while CACurrentMediaTime() - begin < 10 {
            let tab = tabs[Int((CACurrentMediaTime() - begin) / 0.4) % 4]
            hands.change(chat) { $0.pages.begin(tab, .acting, at: .now) }
            chats.showPlace(of: chat)
            await pause(0.2)
            if chats.places[id] != last { (last, _) = (chats.places[id], changes.append(CACurrentMediaTime())) }
            hands.change(chat) { $0.pages.end(tab, at: .now) }
            chats.showPlace(of: chat)
            if chats.places[id] != last { (last, _) = (chats.places[id], changes.append(CACurrentMediaTime())) }
        }
        let gaps = zip(changes.dropFirst(), changes).map(-)
        check(
            "the picture rests three seconds on a page", !changes.isEmpty && (gaps.min() ?? 9) > 2.7,
            gaps.map { String(format: "%.1f", $0) }.joined(separator: ", "))

        // What all pages beside each other cost, while something moves on each of them.
        for tab in tabs {
            guard let page = store.models[tab]?.page else { continue }
            _ = await say(
                "const d = document.createElement('div'); d.style.cssText = 'position:fixed;top:0;left:0;width:200px;height:80px;background:teal'; document.body.append(d); let x = 0; const go = () => { d.style.transform = `translateX(${x = (x + 4) % 600}px)`; requestAnimationFrame(go) }; go(); return ''",
                page)
        }
        note("longest hold, all pages closed", await longestHold())
        shell.showAllPages(of: id, from: .pointer)
        await pause(0.6)
        let view = stage.allPages
        let live = view?.pictures.filter(\.isLive).count ?? 0
        check("Show all has four live pages", live == 4, "\(live)")
        check(
            "they are in the place of the page, and none covers another",
            view.map { grid in
                let all = grid.pictures.map(\.frame)
                return grid.frame == stage.layout.page && all.allSatisfy { grid.bounds.contains($0) && $0.width > 200 }
                    && all.indices.allSatisfy { a in all.indices.allSatisfy { a >= $0 || !all[a].intersects(all[$0]) } }
            } == true, "\(view?.pictures.map(\.frame) ?? [])")
        check(
            "each is laid out at its full size",
            tabs.allSatisfy { store.models[$0]?.page?.engine.view.frame.size == stage.layout.pageRest })
        check("the small picture is not there too", stage.picture?.isLive != true)
        note("longest hold, all pages open", await longestHold())
        key("\u{1B}", 53)
        await pause(0.5)
        check(
            "Escape closes them, and nothing is left",
            stage.allPages == nil && shell.pagesTogether.isEmpty && view?.superview == nil && stage.picture?.isLive == true)
        check(
            "the page is where it was",
            store.activeID == mine && page.engine.view.window != nil && !page.engine.view.isHiddenOrHasHiddenAncestor)
        note("longest hold, closed again", await longestHold())

        shell.showAllPages(of: id, from: .pointer)
        await pause(0.5)
        if let picture = stage.allPages?.pictures.last, let tab = picture.tab {
            _ = picture.accessibilityPerformPress()
            await pause(0.8)
            check(
                "a click makes one the page in view",
                store.activeID == tab && stage.allPages == nil && page.engine.view.frame.size == stage.layout.pageRest
                    && !page.engine.view.isHiddenOrHasHiddenAncestor && shell.isAssistantOpen,
                "\(store.activeID == tab), \(page.engine.view.frame)")
            // With a page of the task in view, that one is among them as well.
            shell.showAllPages(of: id, from: .pointer)
            await pause(0.6)
            let live = stage.allPages?.pictures.filter(\.isLive).count ?? 0
            check("the page in view is among them", live == 4, "\(live)")
            shell.closeAllPages()
            await pause(0.5)
            check(
                "and is back in its place",
                page.engine.view.window != nil && !page.engine.view.isHiddenOrHasHiddenAncestor
                    && page.engine.view.frame.size == stage.layout.pageRest)

            hands.change(chat) { $0.pages.begin(tabs[0], .acting, at: .now) }
            chats.personUsed(tab)
            check(
                "taking over one page pauses only that one",
                chats.taskPages[id]?.first { $0.id == tab }?.doing == .paused && !core.isPaused(chat)
                    && chats.taskPages[id]?.first { $0.id == tabs[0] }?.doing == .acting)
            chats.giveBack(tab, of: id)
            check("and it can be given back", chats.taskPages[id]?.first { $0.id == tab }?.doing != .paused)
        }

        // Four slow pages, one after the other and together.
        func slow(_ number: Int) async {
            _ = try? await hands.openPage(
                pages.appending(path: "slow").appending(queryItems: [URLQueryItem(name: "n", value: "\(number)")]), for: chat)
        }
        var start = CACurrentMediaTime()
        for number in 0..<4 { await slow(number) }
        let alone = CACurrentMediaTime() - start
        start = CACurrentMediaTime()
        await withTaskGroup(of: Void.self) { group in for number in 4..<8 { group.addTask { await slow(number) } } }
        let together = CACurrentMediaTime() - start
        check(
            "four slow pages together are much faster", together < alone * 0.6,
            String(format: "%.1f s, not %.1f s", together, alone))

        shell.showAllPages(of: id, from: .pointer)
        await pause(0.3)
        start = CACurrentMediaTime()
        chats.stop(id)
        let isOver = await wait(3) { chats.taskPages[id] == nil && stage.allPages == nil && stage.pageIcons?.isHidden != false }
        check(
            "Stop ends all of it within a second", isOver && CACurrentMediaTime() - start < 1,
            String(format: "%.2f s", CACurrentMediaTime() - start))
        window.setContentSize(NSSize(width: 1280, height: 800))
    }

    /// While the transcript scrolls and letters are typed: how long the main thread could not draw, in milliseconds.
    private func longestHold() async -> Double {
        shell.stage?.focusInput(selectingAll: true)
        await pause(0.5)
        let meter = MainThreadMeter()
        meter.start()
        for letter in "looking at four pages of one task at the same time" {
            key(String(letter), 0)
            await pause(0.03)
        }
        meter.stop()
        return (meter.blocks.map(\.seconds).max() ?? 0) * 1000
    }
}
