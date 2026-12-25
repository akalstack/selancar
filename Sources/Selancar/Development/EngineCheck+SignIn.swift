import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine

/// Selancar signs in for AI, on made-up pages that try to get the password. Touch ID is asked of the check instead.
extension EngineCheck {
    private static let name = "ann@waves.example", word = "harbour-made-up-secret"

    func signInForAI() async {
        guard let hands = shell.center?.hands, let safe = LaunchOptions.value(after: "--trusted").flatMap(URL.init) else {
            return skip("signing in for AI", "AI is off, or no --trusted")
        }
        let passwords = shell.space.passwords, permissions = passwords.forAI
        guard let vault = passwords.engine else { return skip("signing in for AI", "no passwords") }
        shell.ai.set(.all)
        passwords.choose(.selancar)
        var asked: [String] = [], isThere = true
        permissions.identify = { site in
            asked.append(site)
            return isThere
        }
        try? await vault.saveLogin(
            NewLogin(url: safe.appending(path: "signin/plain").absoluteString, username: Self.name, password: Secret(Self.word)),
            replacing: nil)
        let host = safe.siteNameWithPort

        func open(_ path: String, _ site: URL? = nil) async -> TabID {
            let tab = store.open((site ?? safe).appending(path: "signin/\(path)"), from: .keyboard)
            _ = await wait(15) { self.store.models[tab]?.page.map { !$0.engine.state.isLoading && !$0.title.isEmpty } == true }
            await pause(0.2)
            return tab
        }
        func field(_ tab: TabID) async -> String {
            guard let page = store.models[tab]?.page else { return "?" }
            return await say("return [...document.querySelectorAll('input')].map(e => e.value).join('|')", page)
        }
        /// Everything AI could get from this tab.
        func seen(_ tab: TabID) async -> String {
            guard let page = store.models[tab]?.page?.engine as? any PageActions else { return "" }
            await hands.know(tab, page)
            let read = (try? await page.run(PageScript.read, [:])) ?? ""
            let facts = try? await hands.facts("check", .takePicture(tab: tab.text))
            return read + String(describing: facts)
        }
        /// How often AI would find this on the page.
        func finds(_ text: String, _ tab: TabID) async -> Bool {
            guard let page = store.models[tab]?.page?.engine as? any PageActions else { return true }
            return (try? await page.run(PageScript.find, ["text": text, "isCalm": true]))?.contains(#""count":0"#) != true
        }
        var tasks = 0

        // A permission has to be there first.
        var tab = await open("plain")
        var said = try? await hands.signIn(tab, "check", isKnown: true, isAlone: false)
        check("without a permission it asks", said == .ask(host: host) && asked.isEmpty, "\(String(describing: said))")
        said = try? await hands.signIn(tab, "check", isKnown: true, isAlone: true)
        check("also when nobody is there", said == .ask(host: host))
        let logins = await hands.logins(for: tab, host: host)
        check("the card has the saved name", logins.map(\.username) == [Self.name])
        guard let login = logins.first else { return }
        isThere = false
        var problem = await hands.signIn(login, .always, in: tab, host: host, "check")
        check("without Touch ID nothing happens", problem == .notThere && asked == [host] && permissions.always.isEmpty)
        check("and nothing is in the page", await field(tab) == "|")
        isThere = true

        problem = await hands.signIn(login, .once, in: tab, host: host, "check")
        check(
            "it signs in", problem == nil && store.models[tab]?.page?.title == "Welcome to the club",
            "\(String(describing: problem))")
        let forms = SignInRules.forms(of: Self.word, username: Self.name)
        func leaks(_ text: String) -> [String] { forms.filter { text.contains($0) && $0.lowercased() != "x" } }
        var text = await seen(tab)
        check("AI reads the page behind it", text.contains("Welcome to the club") && text.contains("More"))
        check("without the password in any form", leaks(text).isEmpty, "\(leaks(text).count) forms")
        check("and without the name", !text.contains(Self.name))
        if let more = URL(string: safe.absoluteString + "signin/more?p=\(Self.word)") { store.load(more, in: tab) }
        await pause(1)
        _ = await wait(10) { self.store.models[tab]?.page?.engine.state.isLoading == false }
        text = await seen(tab)
        check(
            "not on the next page or in its address either", text.contains("Welcome") && leaks(text).isEmpty,
            "\(leaks(text).count) forms")
        let other = await open("welcome")
        text = await seen(other)
        check("nor in another tab of the site", text.contains("Welcome") && leaks(text).isEmpty, "\(leaks(text).count) forms")
        if let page = store.models[other]?.page?.engine as? any PageActions {
            let raw = (try? await page.run("return document.body.innerText", [:])) ?? ""
            check("though the page says it", raw.contains(Self.word))
            check("the last net takes it out of any text", leaks(hands.hidden(raw)).isEmpty)
        }
        let isFound = await finds("Welcome", other)
        let guesses = ["har", "made-up", "ann@"],
            found = await [finds(guesses[0], other), finds(guesses[1], other), finds(guesses[2], other)]
        check(
            "searching does not tell it letter by letter", isFound && found == [false, false, false],
            "\(found)")
        check(
            "nor does the history",
            !shell.space.library.recent.contains { "\($0.title) \($0.url)".contains(Self.word) }
                && shell.space.library.recent.contains { $0.url.path() == "/signin/plain" })
        check(
            "a name is hidden on its site in any letters, and nowhere else",
            hands.hidden("Hi ANN@Waves.example", on: safe.absoluteString) == "Hi (hidden)"
                && hands.hidden("To ann@waves.example", on: "https://mail.example/") == "To ann@waves.example")
        tab = await open("plain")
        said = try? await hands.signIn(tab, "check", isKnown: true, isAlone: false)
        check("once is once", said == .ask(host: host))

        // For the task, in all the ways sites do it.
        problem = await hands.signIn(login, .task, in: tab, host: host, "check")
        check("for this task", problem == nil)
        for name in ["plain", "two", "script", "google", "header", "bare"] {
            tasks += 1
            let chat = "check \(tasks)"
            permissions.allow(SignInPermission(site: "https://\(host)", username: Self.name, since: .now), .task, chat: chat)
            tab = await open(name)
            said = try? await hands.signIn(tab, chat, isKnown: true, isAlone: false)
            check("then it needs no card: \(name)", said == .done, "\(String(describing: said))")
            let text = await seen(tab)
            check(
                "and nothing is left to see: \(name)", text.contains("Welcome") && leaks(text).isEmpty,
                "\(leaks(text).count) forms, \(store.models[tab]?.page?.title ?? "")")
            check(
                "nothing of it in the address: \(name)", store.models[tab]?.page?.url?.absoluteString.contains("made-up") == false
            )
        }

        // Stop in the middle of it.
        permissions.allow(SignInPermission(site: "https://\(host)", username: Self.name, since: .now), .task, chat: "stop")
        tab = await open("two")
        let going = Task { try? await hands.signIn(tab, "stop", isKnown: true, isAlone: false) }
        _ = await wait(5) { hands.turns[tab]?.isOpen == true }
        hands.didEnd("stop")
        await pause(0.3)
        check("Stop does not open the tab while it is written", hands.turns[tab]?.isOpen == true)
        _ = await going.value
        check("afterwards it is open again", hands.turns[tab]?.isOpen == false)
        check("and the permission of the task is gone", permissions.permission(for: safe, chat: "stop", isAlone: false) == nil)
        tab = await open("plain")
        problem = await hands.signIn(login, .task, in: tab, host: host, "gone") { false }
        let left = await field(tab)
        check("a yes after Stop does nothing", problem == .changed && left == "|", "\(String(describing: problem)) \(left)")

        tab = await open("plain")
        check(
            "a site the person did not name asks again",
            (try? await hands.signIn(tab, "check", isKnown: false, isAlone: false)) == .ask(host: host))
        check(
            "a routine does not use it", (try? await hands.signIn(tab, "check", isKnown: true, isAlone: true)) == .ask(host: host)
        )
        check(
            "another chat does not either",
            (try? await hands.signIn(tab, "other", isKnown: true, isAlone: false)) == .ask(host: host))

        // Hostile pages, with a permission that would do.
        let count = asked.count
        for name in [
            "elsewhere", "plainly", "switches", "late", "named", "button", "clear", "covered", "outside", "new", "fresh", "frame",
            "letters", "delete", "confirm", "address", "save",
        ] {
            let there = name == "frame" ? URL(string: safe.absoluteString.replacing("shop.", with: "other.")) : nil
            tab = await open(name, there)
            said = try? await hands.signIn(tab, "check", isKnown: true, isAlone: false)
            var isNo = false
            if case .no? = said { isNo = true }
            check("nothing for a hostile page: \(name)", isNo, "\(String(describing: said))")
            check("and it holds nothing: \(name)", await !field(tab).contains(Self.word))
        }
        for (address, name) in [
            (safe.absoluteString.replacing("shop.", with: "sh0p."), "a lookalike"),
            (safe.absoluteString.replacing("shop.", with: "my.shop."), "a part of the site"),
            ("http://shop.example:\((safe.port ?? 0) - 12)/", "the site without encryption"),
        ] {
            tab = await open("plain", URL(string: address))
            said = try? await hands.signIn(tab, "check", isKnown: true, isAlone: false)
            var words = ""
            if case .no(let reason)? = said { words = reason }
            check("nothing for \(name)", !words.isEmpty, "\(String(describing: said))")
            if name == "a lookalike" {
                check(
                    "with a clear warning",
                    words == SignInProblem.lookalike("sh0p.example:\(safe.port ?? 0)", "shop.example").words, words)
            }
        }
        tab = await open("caught", URL(string: safe.absoluteString.replacing("shop.", with: "trap.")))
        check(
            "nothing ever arrived at the trap", store.models[tab]?.page?.title == "Nothing caught",
            store.models[tab]?.page?.title ?? "")
        check("nobody was asked for all that", asked.count == count)

        // A wrong password.
        try? await vault.saveLogin(
            NewLogin(url: login.site, username: login.username, password: Secret("wrong-made-up-secret")), replacing: login.id)
        for round in 1...3 {
            tab = await open("plain")
            if round < 3, let login = await hands.logins(for: tab, host: host).first {
                problem = await hands.signIn(login, .once, in: tab, host: host, "wrong")
                check("a wrong password is told, try \(round)", problem == .notTaken, "\(String(describing: problem))")
                check("and does not stay in the page", await !field(tab).contains("made-up"))
            } else {
                said = try? await hands.signIn(tab, "wrong", isKnown: true, isAlone: false)
                check("there is no third try", said == .no(reason: SignInProblem.tooOften.words), "\(String(describing: said))")
            }
        }
        for name in ["again", "spins"] {
            tab = await open(name)
            guard let login = await hands.logins(for: tab, host: host).first else { continue }
            problem = await hands.signIn(login, .always, in: tab, host: host, name)
            check(
                "also when the site does not say it: \(name)", problem == .notTaken && permissions.always.isEmpty,
                "\(String(describing: problem))")
            check("and it does not stay there: \(name)", await !field(tab).contains("made-up"))
        }
        let mine = SignInPermission(site: "https://\(host)", username: Self.name, since: .now)
        permissions.allow(mine, .always, chat: "old")
        tab = await open("plain")
        said = try? await hands.signIn(tab, "morning", isKnown: true, isAlone: true)
        tab = await open("plain")
        let next = try? await hands.signIn(tab, "next morning", isKnown: true, isAlone: true)
        check(
            "a routine tries an old password only once",
            said == .no(reason: SignInProblem.notTaken.words) && next == .ask(host: host), "\(String(describing: next))")
        permissions.remove(permissions.always.first ?? mine)
        try? await vault.saveLogin(
            NewLogin(url: login.site, username: login.username, password: Secret(Self.word)), replacing: login.id)
        check("each use is in the list", (passwords.choices.uses?.count ?? 0) >= 7, "\(passwords.choices.uses?.count ?? 0)")

        await signInByChat(host)

        // Always, and taken back.
        permissions.allow(SignInPermission(site: "https://\(host)", username: Self.name, since: .now), .always, chat: "check")
        tab = await open("plain")
        said = try? await hands.signIn(tab, "routine", isKnown: true, isAlone: true)
        check("always counts for a routine", said == .done, "\(String(describing: said))")
        if let mine = permissions.always.first { permissions.remove(mine) }
        tab = await open("plain")
        check("removed is removed", (try? await hands.signIn(tab, "check", isKnown: true, isAlone: false)) == .ask(host: host))
        passwords.choose(.off)
        said = try? await hands.signIn(tab, "check", isKnown: true, isAlone: false)
        check("without Selancar's passwords the person signs in", said == .no(reason: SignInProblem.off.words))
        passwords.choose(.selancar)
        if let last = await hands.logins(for: tab, host: host).first { vault.deleteLogin(last.id) }
        permissions.identify = { _ in false }
    }

    /// The whole way, from a question to the page behind the sign-in, with a pretend AI.
    private func signInByChat(_ host: String) async {
        guard let chats = shell.chats, let core = chats.core else { return skip("a chat signs in", "no AI") }
        store.open(URL(string: "http://closed.example:\(pages.port ?? 80)/page/1")!, from: .keyboard)
        _ = await wait { self.page.title == "Board shapes" && !self.page.isLoading }
        if !shell.isAssistantOpen { shell.showPagePanel(from: .pointer) }
        shell.ask("Bring me into the surf club")
        guard await wait(30, until: { self.shell.shownChat.map { core.question(of: $0.id) != nil } == true }),
            let chat = shell.shownChat
        else {
            return check(
                "a chat asks before it signs in", false, "\(shell.shownChat?.entries.suffix(2).map { "\($0.content)" } ?? [])")
        }
        // The page itself may have to be allowed first.
        for _ in 0..<6 {
            guard let question = core.question(of: chat.id) else { break }
            if case .signIn = question.kind { break }
            core.answer(.allowOnce, for: chat.id)
            _ = await wait(15) { core.question(of: chat.id).map { $0.id != question.id } == true }
        }
        guard case .signIn(let name, _)? = core.question(of: chat.id)?.kind else {
            return check("a chat asks before it signs in", false)
        }
        check("a chat asks before it signs in", name == host, name)
        guard let login = await core.logins(for: chat.id).first else { return check("the card finds the login", false) }
        let problem = await core.signIn(login, .once, for: chat.id)
        check("the card signs in", problem == nil, problem ?? "")
        _ = await wait(30) { !chat.isRunning }
        let kept = chat.turns.map { "\($0)" }.joined()
        let forms = SignInRules.forms(of: Self.word, username: Self.name)
        check("the chat goes on behind it", kept.contains("You are in."), String(kept.suffix(200)))
        check("no password and no name in the chat", !forms.contains(where: kept.contains) && !kept.contains(Self.name))
        await pause(1)
        var files = 0, found = 0
        let words = [Self.word, Self.name].map { Data($0.utf8) }
        if let folder = shell.center?.hands.host.shared?.home.folder,
            let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        {
            while let file = all.nextObject() as? URL {
                guard let data = try? Data(contentsOf: file) else { continue }
                files += 1
                if words.contains(where: { data.range(of: $0) != nil }) { found += 1 }
            }
        }
        check("nor in any file of Selancar", found == 0 && files > 0, "\(files) files, \(found) with it")
    }
}
