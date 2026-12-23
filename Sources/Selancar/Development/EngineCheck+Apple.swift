import AppKit
import SelancarCore
import SelancarEngine

/// Apple Passwords, with Tools/demo/apple_helper.py in the place of the program of macOS.
extension EngineCheck {
    private struct Pretend: Decodable {
        struct Login: Decodable {
            let name: String
            let password: String
            let sites: [String]
        }
        var code: String?
        var logins: [Login]
    }

    private var pretend: Pretend? {
        LaunchOptions.value(after: "--apple-state").flatMap { try? Data(contentsOf: URL(filePath: $0)) }
            .flatMap { try? JSONDecoder().decode(Pretend.self, from: $0) }
    }

    func apple() async {
        let passwords = shell.space.passwords, apple = passwords.apple
        guard passwords.isPossible, pretend != nil else { return skip("Apple Passwords", "no helper to talk to") }
        await apple.check()
        check("Apple Passwords can be chosen when macOS allows it", passwords.canChoose(.apple), "\(apple.state)")
        passwords.choose(.apple)
        defer { passwords.choose(.selancar) }

        var page = await visit("tides.localhost")
        await enter("user", of: page)
        check(
            "before it is connected the field offers that", await wait(4) { page.suggestions?.rows.map(\.kind) == [.connect] },
            "\(apple.state), \(page.appleOffer.map { "asked, left: \($0.isLeft)" } ?? "not asked")")
        key("\u{F701}", 125)
        check("the arrow key chooses there too", await wait(2) { page.suggestions?.selected == 0 })
        key("\r", 36)
        check("macOS is asked for a code", await wait(6) { self.shell.applePairing?.isWaiting == false })
        await checkWindowPicture("apple-code")
        let first = pretend?.code ?? ""
        await shell.pairApple(code: first == "000000" ? "000001" : "000000")
        check(
            "a wrong one brings a new one", await wait(6) { self.shell.applePairing?.problem != nil } && pretend?.code != first)
        // As a person types it, into the card.
        _ = await wait(2) { self.shell.applePairing?.isWaiting == false }
        await pause(0.4)
        for digit in pretend?.code ?? "" { key(String(digit), Self.digits[digit] ?? 29) }
        check("the right one connects", await wait(6) { apple.state == .ready && self.shell.applePairing == nil })
        check("and the names come by themselves", await wait(4) { page.suggestions?.rows.map(\.name) == ["ann"] })
        let early = await value("user", page) + value("pass", page)
        check("nothing is filled in yet", early.isEmpty)
        shell.acceptSuggestion(0, of: page)
        check("the chosen one is filled in", await eventually { await self.value("pass", page) == Self.applePassword })
        check("with its name", await value("user", page) == "ann")

        await enter("pass", of: page)
        key("\r", 36)
        _ = await wait { page.title == "Signed in" }
        await pause(0.8)
        check("what came from there is not saved again", pretend?.logins.count == 3 && page.passwordQuestion == nil)

        page = await visit("tides.localhost")
        await signIn(page, "cleo", Self.newPassword)
        check(
            "a new one is handed over",
            await wait(5) { self.pretend?.logins.last.map { $0.name == "cleo" && $0.sites == ["tides.localhost"] } == true })
        check("and Selancar asks nothing itself", page.passwordQuestion == nil && page.title == "Signed in", page.title)

        for (host, path, name) in [
            ("tides-login.localhost", "login", "a lookalike"), ("sign.tides.localhost", "login", "a relative of the site"),
            ("insecure.example", "login", "a site without https"), ("localhost", "login/frame", "a frame of another site"),
        ] {
            let page = await visit(host, path)
            if path == "login" { await enter("user", of: page) }
            await pause(0.8)
            check("\(name) gets nothing from Apple", page.suggestions == nil && page.appleOffer?.rows.isEmpty != false)
        }

        page = await visit("tides.localhost", "code")
        await enter("user", of: page)
        check("a field for a code offers one", await wait(4) { page.suggestions?.rows.map(\.kind) == [.code] })
        shell.acceptSuggestion(0, of: page)
        check("which is filled in", await eventually { await self.value("user", page) == "123456" })

        await enter("user", of: page)
        await pause(0.5)
        page.engine.reload()
        check("the list closes with the page", await wait(4) { page.suggestions == nil })
        await appleInPrivate()
    }

    private func appleInPrivate() async {
        let count = pretend?.logins.count
        guard let center = shell.windows else { return }
        let hidden = center.openPrivate(from: shell.space)
        let page = await visit("tides.localhost", in: hidden.shell)
        _ = await wait { hidden.window.isKeyWindow }
        await enter("user", of: page, in: hidden.window)
        check("a private window is offered them", await wait(4) { page.suggestions?.isFromApple == true })
        await signIn(page, "secretly", Self.newPassword, in: hidden.window)
        await pause(0.8)
        check("and saves nothing", pretend?.logins.count == count && page.title == "Signed in", page.title)
        hidden.window.close()
        window.makeKeyAndOrderFront(nil)
    }

    private static let applePassword = "apple-made-up-secret", newPassword = "tide3-made-up-secret"
    private static let digits: [Character: UInt16] = [
        "0": 29, "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25,
    ]
}
