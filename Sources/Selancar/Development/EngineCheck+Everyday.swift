import AppKit
import SelancarCore
import SelancarEngine

/// What the engine does for everyday browsing: find, zoom, and coming back to the same place.
extension EngineCheck {
    func everyday() async {
        await finding()
        await zooming()
        await comingBack()
        await keySounds()
        // WebKit's icons are fetched by us, and have tests of their own.
        if store.space.engine.hasMemorySaver { await icons() }
    }

    /// Lines of one pixel stay lines only in an icon with all of its 32 pixels.
    private func icons() async {
        await show("page/1")
        _ = await say(
            """
            const canvas = document.createElement('canvas'), pen = canvas.getContext('2d');
            canvas.width = canvas.height = 32;
            pen.fillStyle = 'white'; pen.fillRect(0, 0, 32, 32);
            pen.fillStyle = 'black';
            for (let x = 0; x < 32; x += 2) pen.fillRect(x, 0, 1, 32);
            for (const old of document.querySelectorAll('link[rel~=icon]')) old.remove();
            const link = document.createElement('link');
            link.rel = 'icon'; link.sizes = '32x32'; link.href = canvas.toDataURL();
            document.head.append(link);
            return ''
            """)
        func lines() -> Bool {
            guard let icon = page.favicon?.cgImage(forProposedRect: nil, context: nil, hints: nil), icon.width >= 32 else {
                return false
            }
            let picture = NSBitmapImageRep(cgImage: icon)
            let light = (8..<12).compactMap { picture.colorAt(x: $0, y: 16)?.usingColorSpace(.sRGB)?.redComponent }
            return light.count == 4 && zip(light, light.dropFirst()).allSatisfy { abs($0 - $1) > 0.7 }
        }
        let isSharp = await wait { lines() }
        check(
            "icons of sites have every pixel of a Retina screen", isSharp,
            "\(page.favicon?.representations.first?.pixelsWide ?? 0) pixels")
    }

    /// Makes the page itself, so that every number is known.
    private func write(_ html: String) async {
        _ = await say("document.body.innerHTML = html; return ''", ["html": html])
    }

    private func say(_ script: String, _ values: [String: any Sendable] = [:], in page: PageModel? = nil) async -> String {
        guard let actions = (page ?? self.page).engine as? any PageActions else { return "no scripts" }
        do { return try await actions.run(script, values) ?? "" } catch { return "\(error)" }
    }

    /// macOS makes its alert sound for a key that nobody took.
    private func keySounds() async {
        KeyAlarm.listen()
        await show("page/1")
        _ = await say(
            "document.addEventListener('keydown', e => document.body.dataset.heard = (document.body.dataset.heard || '') + e.code + ' '); return ''"
        )
        page.engine.focus()
        await pause(0.3)
        KeyAlarm.count = 0
        for (letter, code) in [(" ", 49), ("\r", 36), ("j", 38), ("\u{1B}", 53)] as [(String, UInt16)] {
            key(letter, code)
            await pause(0.15)
        }
        let heard = await until(3) { await self.say("return document.body.dataset.heard || ''").contains("Escape") }
        await pause(0.3)
        let keys = await say("return document.body.dataset.heard || ''")
        check(
            "keys a page leaves alone reach it and make no sound", heard && KeyAlarm.count == 0,
            "\(KeyAlarm.count) sounds, \(keys)")
        // Without this, silence could also mean that nothing is counted.
        key("j", 38, [.command, .control, .option])
        check("a shortcut that does not exist still sounds", await wait(3) { KeyAlarm.count > 0 })
    }

    private func finding() async {
        await show("page/1")
        await write("<p>Harbour one</p><div style='height:3000px'></div><p>harbour two</p><p>HARBOUR three</p>")
        let first = await page.engine.find("harbour", forward: true)
        check("find counts, without looking at capitals", first.isFound && first.count == 3, "\(first)")
        let second = await page.engine.find("harbour", forward: true)
        // Chromium glides there.
        _ = await until(3) { (Double(await self.say("return String(scrollY)")) ?? 0) > 500 }
        let top = Double(await say("return String(scrollY)")) ?? 0
        check("the next place is scrolled to", second.isFound && top > 500, "\(second), at \(Int(top))")
        if store.space.engine.hasMemorySaver {
            let back = await page.engine.find("harbour", forward: false)
            check(
                "find says which place is marked",
                first.current == 1 && second.current == 2 && back.current == 1, "\(first), \(second), \(back)")
        }
        let none = await page.engine.find("lighthouse", forward: true)
        check("find says when there is nothing", !none.isFound && (none.count ?? 0) == 0, "\(none)")
        page.engine.endFind()
        await show("page/2")
        let after = await page.engine.find("no such words here", forward: true)
        check("a search works again on the next page", !after.isFound)
        page.engine.endFind()
    }

    private func zooming() async {
        await show("page/1")
        let engine = store.space.engine
        let usual = Double(await say("return String(innerWidth)")) ?? 0
        shell.zoom(1)
        shell.zoom(1)
        let isLarger = await until(4) { (Double(await self.say("return String(innerWidth)")) ?? usual) < usual * 0.85 }
        check("zoom makes a page larger", isLarger && abs(page.engine.zoom - 1.25) < 0.01, "\(page.engine.zoom)")
        await show("page/3")
        check("the next page of the site has the same size", abs(page.engine.zoom - 1.25) < 0.01, "\(page.engine.zoom)")
        let first = page.engine
        var other = URLComponents(url: pages.appending(path: "page/4"), resolvingAgainstBaseURL: false)!
        other.host = "localhost"
        let id = store.open(other.url!, from: .keyboard)
        _ = await wait { self.page.title != "" && !self.page.isLoading }
        await pause(0.3)
        check(
            "another site keeps its own size", abs(page.engine.zoom - 1) < 0.01 && abs(first.zoom - 1.25) < 0.01,
            "\(page.engine.zoom) and \(first.zoom)")
        store.close(id, from: .keyboard)
        _ = await wait { self.page.engine === first }
        shell.zoom(0)
        check("the usual size comes back", await wait { abs(self.page.engine.zoom - 1) < 0.01 })
        if engine.keepsZoom {
            engine.setZoom(1.5, ofHost: "127.0.0.1")
            check("a size chosen before is taken over", await wait { abs(self.page.engine.zoom - 1.5) < 0.01 })
            engine.setZoom(1, ofHost: "127.0.0.1")
            check("and nothing of it is kept twice", shell.space.sites.rules.zooms.isEmpty)
        }
    }

    private func comingBack() async {
        await show("page/1")
        let before = page.title
        await show("links")
        await write("<div style='height:4000px'>Tall</div>")
        _ = await say("scrollTo(0, 1500); return ''")
        await pause(0.6)
        guard let state = page.engine.savedState() else { return check("a page can be kept for later", false) }
        let address = page.url!
        // As after a restart: another page with nothing but the saved state.
        let again = store.space.engine.makePage()
        again.view.frame = CGRect(x: 0, y: 0, width: 900, height: 600)
        defer { again.close() }
        again.restore(state, url: address)
        let isBack = await wait { again.state.title == "Links" && !again.state.isLoading }
        check(
            "a kept page comes back with its history", isBack && again.state.canGoBack,
            "\(again.state.title), \(state.count) bytes")
        again.goBack()
        check(
            "and goes back to the page before", await wait { again.state.title == before && again.state.canGoForward },
            again.state.title)

        let broken = store.space.engine.makePage()
        defer { broken.close() }
        broken.restore(Data("from another engine".utf8), url: address)
        check("a state nobody can read loads the address", await wait { broken.state.title == "Links" }, broken.state.title)
    }

    private func until(_ seconds: Double, _ isTrue: () async -> Bool) async -> Bool {
        for _ in 0..<Int(seconds * 20) {
            if await isTrue() { return true }
            await pause(0.05)
        }
        return false
    }
}

/// Counts the alert sound for keys, and makes none.
private enum KeyAlarm {
    static var count = 0
    private static var isListening = false

    static func listen() {
        let selector = #selector(NSResponder.noResponder(for:))
        guard !isListening, let method = class_getInstanceMethod(NSWindow.self, selector) else { return }
        isListening = true
        let counts: @convention(block) (NSObject, Selector) -> Void = { _, wanted in
            if wanted == #selector(NSResponder.keyDown(with:)) { MainActor.assumeIsolated { count += 1 } }
        }
        class_replaceMethod(NSWindow.self, selector, imp_implementationWithBlock(counts), method_getTypeEncoding(method))
    }
}
