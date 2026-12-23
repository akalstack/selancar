import Foundation
import SelancarEngine

/// What AI needs from an engine: scripts in a world of their own, and a say in where a page goes.
extension EngineCheck {
    func actions() async {
        await show("page/1")
        await show("mail")
        guard let page = page.engine as? any PageActions & PageEngine else {
            return check("AI can use pages", false, "This engine has no page actions.")
        }
        func say(_ script: String, _ values: [String: any Sendable] = [:]) async -> String {
            do { return try await page.run(script, values) ?? "nothing" } catch { return "\(error)" }
        }

        let text = "“Ombak” \n 波 </script>"
        let given = await say("return text + number + isOn", ["text": text, "number": 2, "isOn": true])
        check("a script gets its values", given == text + "2true", given)
        let waited = await say("await new Promise(done => setTimeout(done, 100)); return 'later'")
        check("a script can wait", waited == "later", waited)
        _ = await say("globalThis.mine = 'kept'")
        let kept = await say("return globalThis.mine")
        let seen = await say(
            """
            const s = document.createElement('script'); s.textContent = 'document.body.dataset.seen = typeof mine';
            document.body.append(s); return document.body.dataset.seen
            """)
        check("it lives in a world of its own", kept == "kept" && seen == "undefined", "\(kept), \(seen)")
        do {
            _ = try await page.run("throw new Error('gone')", [:])
            check("an error of a script comes back", false)
        } catch {
            check("an error of a script comes back", (error as? PageScriptError)?.message.contains("gone") == true, "\(error)")
        }
        check("the document in the page is known", page.documentURL?.path() == "/mail", "\(page.documentURL?.path() ?? "none")")
        check("and the one before it", page.previousURL?.path() == "/page/1", "\(page.previousURL?.path() ?? "none")")
        let cookies = await page.cookies(for: page.documentURL!)
        check(
            "cookies are listed without their values", cookies.contains(PageCookie(name: "session", isHTTPOnly: true)),
            "\(cookies.map(\.name))")

        let guardian = CheckGuardian()
        page.guardian = guardian
        // The page only borrows it.
        defer { withExtendedLifetime(guardian) { page.guardian = nil } }
        let press = """
            const a = document.createElement('a'); Object.assign(a, {href: to, target, download});
            if (!download) a.removeAttribute('download');
            document.body.append(a); a.click(); return ''
            """
        func link(_ to: String, target: String = "", download: String = "") async {
            _ = await say(press, ["to": to, "target": target, "download": download])
        }
        await link("/page/4")
        await pause(0.5)
        check("a page asks before it leaves", guardian.takeAsked() == ["open /page/4"])
        check("and stays when it may not", page.documentURL?.path() == "/mail" && !page.state.isLoading)

        guardian.allowed = ["/moved"]
        await link("/moved")
        await pause(0.7)
        let asked = guardian.takeAsked()
        check("every redirect is asked for", asked == ["open /moved", "open /page/2"], "\(asked)")
        check("and can be refused", page.documentURL?.path() == "/mail", "\(page.documentURL?.path() ?? "none")")

        guardian.allowed = ["/page/4"]
        guardian.delay = 0.5
        await link("/page/4")
        let hasGone = await wait(4) { page.documentURL?.path() == "/page/4" && !page.state.isLoading }
        check("it goes on when it may, however long that takes", hasGone)
        guardian.delay = 0
        _ = guardian.takeAsked()

        guardian.allowed = []
        let before = store.tabs.tabs.count
        await link("/page/5", target: "_blank")
        await pause(0.7)
        let window = guardian.takeAsked()
        check("a new window is asked for", window == ["open /page/5"], "\(window)")
        // Whether an empty tab stays behind is up to the engine.
        while store.tabs.tabs.count > before, let last = store.tabs.activeID { store.close(last, from: .keyboard) }

        await link("/file/tides.txt", download: "tides.txt")
        await pause(0.7)
        let download = guardian.takeAsked()
        check("a download is asked for", download == ["download tides.txt"], "\(download)")
        guardian.allowed = ["/file/tides.txt"]
        guardian.allowsDownload = false
        await link("/file/tides.txt")
        await pause(0.7)
        let file = guardian.takeAsked()
        check("also when a link turns out to be one", file == ["open /file/tides.txt", "download tides.txt"], "\(file)")

        guardian.allowed = ["/drafts", "/ask"]
        await show("drafts")
        _ = guardian.takeAsked()
        let clean = "document.querySelector('button').click(); return document.title"
        guardian.answer = false
        let refused = await say(clean)
        guardian.answer = true
        let agreed = await say(clean)
        check("questions of the page are answered", refused == "3 drafts" && agreed == "0 drafts", "\(refused), \(agreed)")
        await show("ask")
        _ = guardian.takeAsked()
        _ = await say("[...document.querySelectorAll('button')].find(b => b.textContent == 'Message').click(); return ''")
        let said = guardian.takeAsked()
        check("a message of the page needs no OK", said == ["says A message"], "\(said)")

        // WebKit first asks macOS for the location, and slows scripts down in a page that is not in view.
        guard page is any PageControl else { return }
        // Refused before a card is shown. A yes would make macOS ask for the location too.
        var wanted: [String] = []
        let askPermission = store.askPermission
        store.askPermission = { _, kinds, site in
            wanted += kinds.map(\.rawValue) + [site]
            return false
        }
        _ = await say("[...document.querySelectorAll('button')].find(b => b.textContent == 'Location').click(); return ''")
        let isRefused = await wait(4) { page.state.title.contains("denied") || page.state.title.contains("not allowed") }
        check(
            "a site asks our own cards for the location", wanted.first == "location" && isRefused,
            "\(wanted), \(page.state.title)")
        store.askPermission = askPermission

        // As in a tab that AI works in while the person is in another one.
        let hidden = store.tabs.activeID
        let waits = """
            let n = 0; const end = performance.now() + 3000;
            while (performance.now() < end) { await new Promise(done => setTimeout(done, 20)); n++ }
            return String(n)
            """
        // Not only compared: in a covered window the page in view is slowed as well, unless AI works in it.
        let inView = await say(waits)
        store.open(pages.appending(path: "page/6"), from: .keyboard)
        await pause(1.5)
        let count = await say(waits)
        check(
            "scripts wait normally in a tab that is not in view", (Int(count) ?? 0) >= max(100, (Int(inView) ?? 0) * 8 / 10),
            "\(count) short waits in three seconds, \(inView) in view")
        if let hidden { store.select(hidden, from: .keyboard) }
    }
}

private final class CheckGuardian: PageGuardian {
    /// Paths that may be opened.
    var allowed: [String] = []
    var allowsDownload = false
    var answer: Bool?
    var delay = 0.0
    private var asked: [String] = []

    func takeAsked() -> [String] {
        defer { asked = [] }
        return asked
    }

    func page(_ page: any PageEngine, mayOpen url: URL) async -> Bool {
        if url.scheme == "about" { return true }
        asked.append("open \(url.path())")
        if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
        return allowed.contains(url.path())
    }
    func page(_ page: any PageEngine, mayDownload url: URL, name: String) async -> Bool {
        asked.append("download \(name)")
        return allowsDownload
    }
    func page(_ page: any PageEngine, asks question: String) async -> Bool? { answer }
    func page(_ page: any PageEngine, says message: String) -> Bool {
        asked.append("says \(message)")
        return true
    }
}
