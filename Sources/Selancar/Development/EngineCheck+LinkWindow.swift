import AppKit
import SelancarCore
import SelancarEngine

/// A link from another app, handed to the app directly. The default browser of this Mac stays what it is.
extension EngineCheck {
    /// The same event macOS sends for a click in another app, sent by this app to itself.
    private func handOver(_ url: URL) {
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kInternetEventClass), eventID: AEEventID(kAEGetURL), targetDescriptor: .currentProcess(),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(string: url.absoluteString), forKeyword: keyDirectObject)
        do { _ = try event.sendEvent(options: .noReply, timeout: 5) } catch { note("the link was not handed over: \(error)", 0) }
    }

    private func small(_ center: WindowCenter, _ path: String) async -> WindowCenter.Open? {
        let before = Set(center.windows.map(\.window.windowNumber))
        handOver(pages.appending(path: path))
        guard await wait(until: { center.windows.contains { !before.contains($0.window.windowNumber) } }),
            let open = center.windows.first(where: { !before.contains($0.window.windowNumber) })
        else { return nil }
        _ = await wait { open.shell.store.activePage.map { !$0.isLoading && $0.title != "" } == true }
        await open.shell.store.activePage?.engine.didRenderCurrentSize()
        return open
    }

    func links() async {
        guard let center = shell.windows else { return }
        let main = shell, count = store.tabs.tabs.count, windows = center.windows.count
        let start = CACurrentMediaTime()
        guard let open = await small(center, "typing") else {
            return check("a link from another app opens a small window", false)
        }
        measure("a small window with its page", since: start)
        let layout = open.stage.layout
        check(
            "a link from another app opens a small window",
            open.shell.isLinkWindow && center.windows.count == windows + 1 && store.tabs.tabs.count == count)
        check(
            "it is smaller, and has the page and its address",
            layout.view == .page && open.window.frame.width < 1000 && layout.page.width > 400
                && layout.addressBar.maxX < layout.tail.minX,
            "\(layout.page) \(layout.addressBar) \(layout.tail)")
        check("without tabs or a panel", !layout.isSidebarShown && !layout.hasPanel && open.shell.chats == nil)

        guard let page = open.shell.store.activePage else { return check("it has a page", false) }
        _ = await wait { open.window.isKeyWindow }
        open.stage.focusPage()
        await pause(0.4)
        key("k", 40, in: open.window)
        check(
            "it can be typed in", await wait(2) { page.title.hasPrefix("k") },
            "\(page.title), keyboard: \(open.window.firstResponder.map { "\(type(of: $0))" } ?? "nobody"), key \(open.window.isKeyWindow), page \(await say("return document.hasFocus() + ' ' + document.activeElement.tagName + ' ' + document.visibilityState", page))"
        )
        let born = await say("return String(performance.timeOrigin)", page)

        // A link in it that wants a tab of its own goes to the other window.
        if let actions = page.engine as? any PageActions {
            _ = try? await actions.run(
                "const a = document.createElement('a'); a.href = '/page/2'; a.target = '_blank'; a.id = 'out'; a.textContent = 'Out'; a.style = 'position:fixed;left:200px;top:200px;font-size:30px'; document.body.append(a); return ''",
                [:])
        }
        let view = page.engine.view
        let place = CGPoint(x: 215, y: view.isFlipped ? 220 : view.bounds.height - 220)
        mouse(at: view.convert(place, to: nil), in: open.window)
        check(
            "a page it opens comes to the tabs of the other window",
            await wait { main.store.tabs.tabs.count == count + 1 } && open.shell.store.tabs.tabs.count == 1)
        if let new = main.store.tabs.tabs.last?.id, main.store.tabs.tabs.count > count { main.store.close(new, from: .keyboard) }

        open.window.makeKeyAndOrderFront(nil)
        _ = await wait { open.window.isKeyWindow }
        key("\r", 36, .command, in: open.window)
        check(
            "Command and Return move the page into the window used last",
            await wait(3) { main.store.activePage === page || main.store.activePage?.engine === page.engine })
        check("the small window is gone", await wait(3) { center.windows.count == windows })
        guard let kept = main.store.activePage else { return }
        let now = await say("return String(performance.timeOrigin)", kept)
        check("the page was not loaded again", now == born && kept.title.hasPrefix("k"), "\(born) and \(now), \(kept.title)")
        check("the new tab is lit", main.store.litID == main.store.activeID || main.store.litID == nil)
        await pause(0.8)
        check("its page has the place of a page", kept.engine.view.frame.size == window.stage.layout.pageRest)
        main.store.close(main.store.activeID!, from: .keyboard)

        // Private to this window: nothing of it comes back.
        if let other = await small(center, "page/3") {
            check("the next one has its own window", other.shell.isLinkWindow)
            let saved = center.savedNow.windows.flatMap { $0.tabs.all.compactMap(\.url?.path) }
            check("a restart does not bring it back", !saved.contains("/page/3"), "\(saved)")
            other.window.close()
            check("it closes alone", await wait(3) { center.windows.count == windows })
        }
        main.look.setOpensLinksSmall(false)
        handOver(pages.appending(path: "page/4"))
        check(
            "with the setting off it is a tab",
            await wait { main.store.activePage?.url?.path() == "/page/4" } && center.windows.count == windows)
        main.look.setOpensLinksSmall(true)
        window.makeKeyAndOrderFront(nil)
    }
}
