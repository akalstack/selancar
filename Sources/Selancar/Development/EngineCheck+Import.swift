import AppKit
import SelancarCore
import SelancarEngine

/// Passwords and sign-ins from made-up browsers, into Chromium's own store. See Tools/demo/browsers.py.
extension EngineCheck {
    func importSecrets() async {
        guard let safe = LaunchOptions.value(after: "--trusted").flatMap(URL.init), LaunchOptions.browsersFolder != nil,
            let vault = shell.space.passwords.engine
        else { return skip("importing passwords and sign-ins", "no passwords, no --browsers or no --trusted") }
        let space = shell.space, passwords = space.passwords
        passwords.choose(.selancar)
        // Nobody is here to touch the sensor, and the list is empty as long as it is locked.
        let identify = passwords.identify
        passwords.identify = { true }
        await passwords.unlock()
        await space.engine.clearData(since: nil)
        var asked: [String] = []
        passwords.browserKey = { service in
            await MainActor.run { asked.append(service) }
            return Data("made-up".utf8)
        }
        func names(_ host: String) async -> [String] {
            guard let page = store.active?.page?.engine as? any PageActions else { return ["no page"] }
            return await page.cookies(for: URL(string: "https://\(host)/")!).map(\.name).sorted()
        }
        func bring(_ id: String, _ kinds: Set<ImportKind>, profile name: String? = nil, primary: String = "") async -> String {
            guard let browser = OtherBrowser.all.first(where: { $0.id == id }) else { return "no such browser" }
            let profiles = await Importer.profiles(of: browser)
            guard let profile = profiles.first(where: { name == nil || $0.name == name }) else { return "no profile" }
            let importer = Importer(space: space, store: store)
            await importer.run(browser, profile, kinds, primary: Secret(primary))
            switch importer.state {
            case .done(let text), .problem(let text):
                return importer.outcomes.reduce(text) { words, one in
                    if case .needsPrimary(let isWrong) = one.outcome {
                        words + (isWrong ? " wrong primary" : " needs primary")
                    } else {
                        words
                    }
                }
            case .ready, .working: return "nothing"
            }
        }
        let tab = store.open(safe.appending(path: "signed"), from: .keyboard)
        _ = await wait(15) { self.store.models[tab]?.page?.title.hasPrefix("Please sign in") == true }
        check(
            "nobody is signed in before", store.models[tab]?.page?.title == "Please sign in 1",
            store.models[tab]?.page?.title ?? "")

        // Which browsers bring both, and with how many questions.
        let all = OtherBrowser.all.filter(\.bringsSecrets)
        for browser in all {
            await space.engine.clearData(since: nil)
            for login in (try? await vault.savedLogins())?.saved ?? [] { vault.deleteLogin(login.id) }
            asked = []
            let isZen = browser.id == "app.zen-browser.zen", isOpera = browser.id == "com.operasoftware.Opera"
            let said = await bring(
                browser.id, Set(ImportKind.allCases), profile: browser == .chrome ? "Work" : nil,
                primary: isZen ? "reef-made-up-secret" : "")
            check("one question of macOS: \(browser.name)", asked == [browser.keyService].compactMap(\.self), "\(asked)")
            check(
                "its passwords come: \(browser.name)", await eventually { await self.savedAt("https://tides.example") != nil },
                said)
            let shop = await names("shop.example")
            check(
                isOpera ? "one that is too new leaves the sign-ins, and says so" : "its sign-ins come: \(browser.name)",
                isOpera
                    ? shop.isEmpty && said.contains("is newer than Selancar knows")
                    : shop.contains("session") && said.contains("Signed in to"), "\(shop) \(said)")
        }

        await space.engine.clearData(since: nil)
        _ = await bring("app.zen-browser.zen", [.signIns])
        let said = await bring("app.zen-browser.zen", [.passwords], primary: "wrong")
        check("a wrong primary password is told", said.contains("wrong primary"), said)
        let without = await bring("app.zen-browser.zen", [.bookmarks, .passwords])
        check("without it the rest comes", without.contains("needs primary") && without.contains("bookmark"), without)

        // One profile in detail.
        await space.engine.clearData(since: nil)
        _ = await eventually { await names("shop.example").isEmpty }
        let kept = store.open(URL(string: "http://kept.example:\(pagePort)/cookie")!, from: .keyboard)
        _ = await wait(15) { self.store.models[kept]?.page?.title.hasPrefix("Cookie") == true }
        let text = await bring("com.google.Chrome", [.signIns, .tabs], profile: "Work")
        check("a tied sign-in is named", text.contains("Sign in again: bound.example"), text)
        check("and one that could not be opened", text.contains("Some could not be opened"), text)
        for (host, expected) in [
            ("shop.example", ["session", "theme"]), ("kept.example", ["seen"]), ("old.example", []), ("bound.example", []),
            ("moved.example", []), ("strange.example", []), ("only-now.example", ["sid"]),
        ] {
            let found = await names(host)
            check("cookies of \(host)", found == expected, "\(found)")
        }
        let before = await loads()
        let opened = store.open(safe.appending(path: "signed"), from: .keyboard)
        _ = await wait(15) { self.store.models[opened]?.page?.title.isEmpty == false }
        await pause(1)
        check(
            "a tab opens signed in, without a second load",
            store.models[opened]?.page?.title == "Welcome back \(before + 1)", store.models[opened]?.page?.title ?? "")
        let again = await bring("com.google.Chrome", [.signIns], profile: "Work")
        check("a second import doubles nothing", !again.contains("Signed in to"), again)
        let list = await names("shop.example")
        check("and changes nothing", list == ["session", "theme"], "\(list)")

        // No key: the rest comes, and what is missing is named.
        passwords.browserKey = { _ in nil }
        let refused = await bring("com.brave.Browser", [.history, .passwords, .signIns])
        check("no key, no passwords", refused.contains("did not give Selancar the key of Brave"), refused)
        passwords.browserKey = { _ in Data("wrong".utf8) }
        await space.engine.clearData(since: nil)
        let wrong = await bring("com.brave.Browser", [.passwords, .signIns])
        check("a wrong key opens nothing", wrong.contains("could not be opened"), wrong)
        let none = await names("shop.example")
        check("and brings nothing", none.isEmpty, "\(none)")

        // Many.
        passwords.browserKey = { _ in Data("made-up".utf8) }
        var longest = 0.0, last = ProcessInfo.processInfo.systemUptime, isDone = false
        let clock = Task { @MainActor in
            while !isDone {
                try? await Task.sleep(for: .milliseconds(5))
                let now = ProcessInfo.processInfo.systemUptime
                longest = max(longest, now - last)
                last = now
            }
        }
        let start = last
        let many = await bring("com.google.Chrome", [.signIns], profile: "Home")
        isDone = true
        await clock.value
        note("20,000 cookies come", (last - start) * 1000)
        check("the window does not wait for 20,000 cookies", longest < 0.25, "\(Int(longest * 1000)) ms, \(many)")
        let left = (try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? []
        check("no copy is left", !left.contains { $0.hasPrefix("selancar-import-") })
        await space.engine.clearData(since: nil)
        // What follows begins with nothing saved, and does not know what was brought here.
        for login in (try? await vault.savedLogins())?.saved ?? [] { vault.deleteLogin(login.id) }
        _ = await eventually { (try? await vault.savedLogins())?.saved.isEmpty == true }
        passwords.change { $0.imports = nil }
        passwords.lockAgain()
        passwords.identify = identify
    }

    private var pagePort: Int { LaunchOptions.value(after: "--pages").flatMap(URL.init)?.port ?? 8126 }

    /// How often the page behind the sign-in was asked for.
    private func loads() async -> Int {
        let tab = store.open(URL(string: "http://127.0.0.1:\(pagePort)/signed")!, from: .keyboard)
        _ = await wait(15) { self.store.models[tab]?.page?.title.isEmpty == false }
        let words = store.models[tab]?.page?.title.split(separator: " ") ?? []
        return words.last.flatMap { Int($0) } ?? -1
    }
}
