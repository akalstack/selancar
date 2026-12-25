import AppKit
import SelancarCore
import SelancarEngine

/// Our own passwords, on made-up pages with made-up names. `scripts/check-engine.sh` looks for them in the log afterwards.
extension EngineCheck {
    private static let first = "tide1-made-up-secret", second = "tide2-made-up-secret"

    private func site(_ host: String, _ path: String = "login") -> URL {
        var parts = URLComponents(url: pages.appending(path: path), resolvingAgainstBaseURL: false)!
        parts.host = host
        return parts.url!
    }

    func visit(_ host: String, _ path: String = "login", in open: ShellModel? = nil) async -> PageModel {
        let store = (open ?? shell).store
        let url = site(host, path)
        store.open(url, from: .keyboard)
        _ = await wait { store.activePage?.url == url && store.activePage?.isLoading == false }
        let page = store.activePage!
        await page.engine.didRenderCurrentSize()
        (open ?? shell).stage?.focusPage()
        await pause(0.3)
        return page
    }

    /// Clicks into a field, as a person does.
    func enter(_ field: String, of page: PageModel, in other: BrowserWindow? = nil) async {
        let window = other ?? window
        let text = await say(
            "const r = document.getElementById('\(field)').getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2].join()",
            page)
        let place = text.split(separator: ",").compactMap { Double($0) }
        guard place.count == 2 else { return }
        let view = page.engine.view
        let inView = CGPoint(x: place[0], y: view.isFlipped ? place[1] : view.bounds.height - place[1])
        // The first site that opens is not ready for clicks right after it was drawn.
        for _ in 0..<5 {
            mouse(at: view.convert(inView, to: nil), in: window)
            await pause(0.35)
            if await say("return document.activeElement.id", page) == field { return }
        }
    }

    func say(_ script: String, _ page: PageModel) async -> String {
        (try? await (page.engine as? any PageActions)?.run(script, [:])) ?? ""
    }
    func value(_ field: String, _ page: PageModel) async -> String {
        await say("return document.getElementById('\(field)').value", page)
    }

    func write(_ text: String, in window: NSWindow? = nil) async {
        // A text field goes through the input method, which looks at the key too.
        let codes: [Character: UInt16] = [
            "a": 0, "n": 45, "b": 11, "e": 14, "p": 35, "r": 15, "i": 34, "v": 9, "t": 17, "o": 31, "f": 3,
        ]
        for letter in text {
            key(String(letter), codes[letter] ?? 0, in: window)
            await pause(0.01)
        }
    }

    func signIn(_ page: PageModel, _ name: String, _ password: String, in window: BrowserWindow? = nil) async {
        await enter("user", of: page, in: window)
        _ = await say("document.getElementById('user').value = ''; document.getElementById('pass').value = ''; return ''", page)
        await write(name, in: window)
        _ = await eventually { await self.value("user", page) == name }
        // The list may lie over the next field, so a person goes on with Tab.
        key("\t", 48, in: window)
        _ = await eventually { await self.say("return document.activeElement.id", page) == "pass" }
        await write(password, in: window)
        key("\r", 36, in: window)
        _ = await wait { page.title == "Signed in" }
    }

    private func answer(_ page: PageModel, _ answer: PasswordQuestion.Answer) {
        if let question = page.passwordQuestion { shell.answer(question, of: page, answer, username: question.username) }
    }

    func passwords() async {
        let passwords = shell.space.passwords
        guard passwords.isPossible else { return skip("passwords", "this engine keeps none") }
        // Nobody is here to touch the sensor. The profile is thrown away after the check.
        var mayLook = false
        passwords.identify = { mayLook }

        var page = await visit("tides.localhost")
        await signIn(page, "ann", Self.first)
        check("signing in asks to save", await wait(4) { page.passwordQuestion != nil }, page.title)
        check(
            "for the site and the name", page.passwordQuestion?.username == "ann" && !(page.passwordQuestion?.isUpdate ?? true),
            "\(page.passwordQuestion?.username ?? "none") at \(page.passwordQuestion?.site ?? "none")")
        await checkWindowPicture("save")
        answer(page, .save)

        await passwords.unlock()
        check("without Touch ID nothing is shown", !passwords.isUnlocked && passwords.logins.saved.isEmpty)
        mayLook = true
        await passwords.unlock()
        // Chromium writes it on a thread of its own.
        check(
            "the password is saved", await eventually { await self.savedNames() == ["ann"] },
            await savedNames().joined(separator: ","))
        check("and can be looked up", await savedPassword("ann") == Self.first)

        page = await visit("tides.localhost")
        await pause(0.6)
        let early = await value("user", page) + value("pass", page)
        check("nothing is filled in before the person asks", early.isEmpty)
        await enter("user", of: page)
        check("the name is offered under the field", await wait(3) { page.suggestions?.rows.map(\.name) == ["ann"] })
        if let field = page.suggestions?.field { check("at the right place", field.minY > 40 && field.width > 80, "\(field)") }
        await checkWindowPicture("suggestions")
        key("\u{F701}", 125)
        check("the arrow key chooses", await wait(2) { page.suggestions?.selected == 0 })
        let peek = await value("pass", page)
        check("the page does not see what is only offered", peek.isEmpty)
        key("\r", 36)
        check("Return fills it in", await eventually { await self.value("pass", page) == Self.first })
        check("with the name", await value("user", page) == "ann")
        check("and the list closes", await wait(2) { page.suggestions == nil })
        await whatAIReads(page)

        await signIn(page, "ann", Self.second)
        check(
            "another password asks to update", await wait(4) { page.passwordQuestion?.isUpdate == true },
            "\(page.title), \(page.passwordQuestion.map { "\($0.username) \($0.isUpdate)" } ?? "no question")")
        answer(page, .save)
        check("which changes it", await eventually { await self.savedPassword("ann") == Self.second })

        await onlyThere()
        await notForAI()
        await never()
        await placesAndPrivate()
        await bringing()
        passwords.lockAgain()
        check("locked again, nothing is shown", passwords.logins.saved.isEmpty)
    }

    // MARK: Parts

    /// A page that shows the password and writes it out, as some do.
    private func whatAIReads(_ page: PageModel) async {
        guard let engine = page.engine as? any PageActions else { return }
        let show = """
            const pass = document.getElementById('pass'), line = document.createElement('p');
            pass.type = 'text'; line.id = 'line'; line.textContent = 'Welcome ann, your password is ' + pass.value;
            document.body.append(line); return pass.value;
            """
        let isThere = await say(show, page) == Self.first
        let read = (try? await engine.run(PageScript.read, [:])) ?? ""
        let near = (try? await engine.run(PageScript.find, ["text": "your password", "isCalm": true])) ?? ""
        check("AI reads the page without what was filled in", isThere && read.contains("Welcome") && !read.contains(Self.first))
        check("also when it searches there", near.contains("Welcome") && !near.contains(Self.first))
        _ = try? await engine.run(PageScript.cover, ["words": "[]"])
        let color = await say("return getComputedStyle(document.getElementById('pass')).webkitTextFillColor", page)
        _ = try? await engine.run(PageScript.uncover, [:])
        check("and its pictures cover the field", color == "rgba(0, 0, 0, 0)", color)
        _ = await say(
            "document.getElementById('line').remove(); document.getElementById('pass').type = 'password'; return ''", page)
    }

    /// Lookalikes, plain http, frames of others and fields nobody sees.
    private func onlyThere() async {
        for (host, name) in [
            ("tides-login.localhost", "a lookalike"), ("sign.tides.localhost", "a part of the site"),
            ("localhost", "another site"),
            ("insecure.example", "a site without https"),
        ] {
            let page = await visit(host)
            await enter("user", of: page)
            await pause(0.5)
            await enter("pass", of: page)
            await pause(0.5)
            check("\(name) is offered nothing", page.suggestions == nil && page.url?.host() == host)
        }
        let insecure = await visit("insecure.example")
        await signIn(insecure, "ann", Self.first)
        await pause(0.8)
        check(
            "a site without https never asks to save", insecure.passwordQuestion == nil && insecure.title == "Signed in",
            "\(insecure.title), \(insecure.url?.path() ?? ""), asked: \(insecure.passwordQuestion != nil)")

        let frame = await visit("127.0.0.1", "login/frame")
        let view = frame.engine.view
        // Where the name is in the frame, whatever the font. Several places, so one is in it.
        for y in stride(from: 150.0, through: 300, by: 25) {
            let point = CGPoint(x: 60, y: view.isFlipped ? y : view.bounds.height - y)
            mouse(at: view.convert(point, to: nil))
            await pause(0.15)
        }
        check("a frame inside another site is offered nothing", frame.suggestions == nil)

        for path in ["unseen", "outside", "tiny"] {
            let page = await visit("tides.localhost", "login/\(path)")
            await enter("user", of: page)
            _ = await wait(2) { page.suggestions != nil }
            key("\u{F701}", 125)
            await pause(0.2)
            key("\r", 36)
            await pause(0.6)
            let given = await value("pass", page)
            check("a password field that is \(path) gets nothing", given.isEmpty && page.title != "Signed in")
        }
        let nothing = await visit("tides.localhost", "login/nothing")
        await enter("user", of: nothing)
        await pause(0.5)
        check("a form nobody sees is offered nothing", nothing.suggestions == nil)
    }

    private func notForAI() async {
        let page = await visit("tides.localhost")
        guard let control = page.engine as? any PageControl else { return }
        await enter("user", of: page)
        _ = await wait(3) { page.suggestions != nil }
        control.isControlled = true
        await pause(0.2)
        (page.engine as? any PasswordPage)?.acceptSuggestion(0)
        await pause(0.4)
        check("a list that was open is of no use to AI", await value("pass", page).isEmpty)
        page.suggestions = nil
        await enter("pass", of: page)
        await enter("user", of: page)
        check("a page AI works in is offered nothing", page.suggestions == nil)
        await signIn(page, "ben", Self.first)
        await pause(0.8)
        check("and what it signs in with is not saved", page.passwordQuestion == nil)
        control.isControlled = false
    }

    private func never() async {
        var page = await visit("never.localhost")
        await signIn(page, "ann", Self.first)
        _ = await wait(4) { page.passwordQuestion != nil }
        answer(page, .never)
        await pause(0.5)
        page = await visit("never.localhost")
        await signIn(page, "ann", Self.first)
        await pause(1)
        check("never here is remembered", page.passwordQuestion == nil)
        await shell.space.passwords.refresh()
        let never = shell.space.passwords.logins.never
        check("and listed", never.count == 1 && never[0].contains("never.localhost"), never.joined())
        never.first.map(shell.space.passwords.askAgain)
        page = await visit("never.localhost")
        await signIn(page, "ann", Self.first)
        check("until the person changes it", await wait(4) { page.passwordQuestion != nil })
        answer(page, .later)
    }

    private func placesAndPrivate() async {
        let passwords = shell.space.passwords
        if let center = shell.windows {
            let hidden = center.openPrivate(from: shell.space)
            let page = await visit("tides.localhost", in: hidden.shell)
            _ = await wait { hidden.window.isKeyWindow }
            await enter("user", of: page, in: hidden.window)
            check(
                "a private window can fill in", await wait(3) { page.suggestions?.rows.first?.name == "ann" },
                "\(page.suggestions?.rows.map(\.name) ?? ["nothing"]), \(await say("return document.activeElement.id + document.hasFocus()", page))"
            )
            await signIn(page, "private", Self.first, in: hidden.window)
            await pause(0.8)
            check("and never saves", page.passwordQuestion == nil && page.title == "Signed in")
            hidden.window.close()
            window.makeKeyAndOrderFront(nil)
        }
        passwords.choose(.off)
        let page = await visit("tides.localhost")
        await enter("user", of: page)
        await pause(0.8)
        check("turned off, nothing is offered", page.suggestions == nil)
        await signIn(page, "off", Self.first)
        await pause(0.8)
        check("or saved", page.passwordQuestion == nil && page.title == "Signed in")
        check("but it can still be looked up", await savedPassword("ann") == Self.second)
        passwords.choose(.selancar)
        let again = await visit("tides.localhost")
        await enter("user", of: again)
        check("turned on again, it works as before", await wait(3) { again.suggestions != nil })
    }

    private func bringing() async {
        let passwords = shell.space.passwords
        let file = FileManager.default.temporaryDirectory.appending(path: "selancar-\(UUID().uuidString).csv")
        let own = site("tides.localhost").absoluteString
        let text = """
            name,url,username,password,note
            Tides,\(own),ann,\(Self.first),
            New,https://new.example/login,cleo,\(Self.first),hello
            """
        try? Data(text.utf8).write(to: file)
        await passwords.importFile(file)
        check("a file brings what is new", await eventually { await self.savedPassword("cleo") == Self.first })
        check("and asks about what differs", passwords.conflicts.map(\.username) == ["ann"], "\(passwords.importing)")
        check("which stays until then", await savedPassword("ann") == Self.second)
        check("the file can be thrown away", passwords.leftover == file)
        if let conflict = passwords.conflicts.first { await passwords.settle(conflict, takesNew: true) }
        check("the imported one is taken on request", await eventually { await self.savedPassword("ann") == Self.first })
        await passwords.importFile(file)
        check("importing again adds nothing", passwords.importing == .done("2 already here"), "\(passwords.importing)")
        try? FileManager.default.removeItem(at: file)
        passwords.keepFile()
        if let login = passwords.logins.saved.first(where: { $0.username == "cleo" }) {
            passwords.delete(login)
            check("a deleted one is gone", await eventually { await self.savedPassword("cleo") == nil })
        }
        if LaunchOptions.browsersFolder != nil,
            let chrome = await Importer.profiles(of: .chrome).first(where: { $0.name == "Work" })
        {
            let importer = Importer(space: shell.space, store: store)
            await importer.run(.chrome, chrome, [.passwords])
            check(
                "a made-up Chrome brings the ones of the Mac and of the account",
                passwords.importing == .done("3 passwords added"),
                "\(passwords.importing)")
            check("readable", await eventually { await self.savedAt("https://reef.example") == "made-up-reef" })
            await importer.run(.chrome, chrome, [.passwords])
            check("once more brings nothing", passwords.importing == .done("3 already here"), "\(passwords.importing)")
        }
        // The dates of the real store decide who changed a password.
        func chrome(_ password: String, _ changed: Int64) -> FoundLogin {
            FoundLogin(url: "https://again.example/", username: "finn", password: password, changed: changed)
        }
        await passwords.take([chrome(Self.first, 1)], failed: 0, from: "Made up")
        _ = await eventually { await self.savedPassword("finn") == Self.first }
        await passwords.take([chrome(Self.second, 2)], failed: 0, from: "Made up")
        let isUpdated = await eventually { await self.savedPassword("finn") == Self.second }
        check(
            "what changed only in Chrome is updated", isUpdated && passwords.importing == .done("1 updated"),
            "\(passwords.importing)")
        await passwords.refresh()
        if let login = passwords.logins.saved.first(where: { $0.username == "finn" }) {
            _ = await passwords.save(
                NewLogin(url: "https://again.example/", username: "finn", password: Secret("changed-here")), replacing: login)
            _ = await eventually { await self.savedPassword("finn") == "changed-here" }
            await passwords.take([chrome(Self.second, 2)], failed: 0, from: "Made up")
            check("what changed only here stays", passwords.conflicts.isEmpty, "\(passwords.importing)")
            await passwords.take([chrome(Self.first, 3)], failed: 0, from: "Made up")
            check("both changed, so the person is asked", passwords.conflicts.count == 1, "\(passwords.importing)")
            check("and nothing is replaced", await savedPassword("finn") == "changed-here")
            await passwords.settleAll(takesNew: false)
            passwords.delete(login)
            _ = await eventually { await self.savedPassword("finn") == nil }
            await passwords.take([chrome(Self.first, 3)], failed: 0, from: "Made up")
            check("a deleted one stays deleted", await savedPassword("finn") == nil, "\(passwords.importing)")
        }
        let problem = await passwords.save(
            NewLogin(url: "https://added.example", username: "dora", password: Secret(Self.first)), replacing: nil)
        let added = await eventually { await self.savedPassword("dora") == Self.first }
        check("one can be added by hand", problem == nil && added, problem ?? "")
    }

    // MARK: Helpers

    private func savedNames() async -> [String] {
        await shell.space.passwords.refresh()
        return shell.space.passwords.logins.saved.map(\.username).sorted()
    }

    private func savedPassword(_ name: String) async -> String? { await saved { $0.username == name } }
    func savedAt(_ site: String) async -> String? { await saved { $0.site == site } }

    private func saved(_ isIt: (SavedLogin) -> Bool) async -> String? {
        let passwords = shell.space.passwords
        await passwords.refresh()
        guard let login = passwords.logins.saved.first(where: isIt) else { return nil }
        return await passwords.password(of: login)?.value
    }

    func eventually(_ isDone: () async -> Bool) async -> Bool {
        for _ in 0..<40 {
            if await isDone() { return true }
            await pause(0.1)
        }
        return false
    }
}
