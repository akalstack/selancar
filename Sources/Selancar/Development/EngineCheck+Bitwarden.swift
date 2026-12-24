import AppKit
import SelancarCore
import SelancarEngine

/// The real Bitwarden extension with a made-up vault: Tools/demo/vault.py plays its server. Left out when the extension is
/// not on this Mac, see scripts/check-engine.sh.
extension EngineCheck {
    private static let id = "nngceckbapebfimnlniiiahkandclblb"
    private static let secret = "vault-made-up-secret"

    /// Works on the extension's own page as a person would.
    private static let hand = """
        const wait = ms => new Promise(r => setTimeout(r, ms));
        const until = async f => { for (let i = 0; i < 100; i++) { const v = f(); if (v) return v; await wait(100); } throw new Error('missing ' + f); };
        const button = text => until(() => [...document.querySelectorAll('button, a, [role=menuitem], [role=menuitemradio]')]
          .find(e => e.textContent.includes(text) && e.getClientRects().length));
        const type = async (place, text) => {
          const field = await until(() => document.querySelector(place));
          field.focus(); field.value = text;
          field.dispatchEvent(new Event('input', { bubbles: true })); field.dispatchEvent(new Event('blur', { bubbles: true }));
          await wait(200);
        };

        """

    func bitwarden() async {
        guard let engine = shell.extensions.engine, let folder = LaunchOptions.value(after: "--bitwarden"),
            let server = LaunchOptions.value(after: "--vault")
        else { return skip("Bitwarden", "it is not on this Mac") }
        let passwords = shell.space.passwords
        passwords.choose(.selancar)
        let problem = await engine.loadExtension(at: URL(filePath: folder))
        check("Bitwarden loads", problem == nil, problem ?? "")
        check(
            "Selancar offers once to leave the passwords to it",
            await wait { self.shell.notice?.action?.title == "Turn Off" }, shell.notice?.text ?? "no notice")
        shell.notice?.action?.run()
        check("and does", passwords.place == .off)
        guard await signIn(server) else { return }

        var page = await visit("tides.localhost")
        await pause(1.5)
        key("L", 37, [.command, .shift])
        check(
            "its keys fill in the password", await eventually { await self.value("pass", page) == Self.secret },
            await value("user", page))
        check("and the name", await value("user", page) == "vault-ann")

        page = await visit("tides.localhost")
        await pause(1.5)
        await enter("user", of: page)
        await write("nina")
        key("\t", 48)
        await write("tide4-made-up-secret")
        key("\r", 36)
        _ = await wait { page.title == "Signed in" }
        // Its frame is closed off from the page, so the place is where the page finds Bitwarden instead of itself.
        let bar = """
            const isBar = x => document.elementFromPoint(x, 60)?.localName.startsWith('bit-');
            return String(await until(() => { for (let x = 1; x < innerWidth; x += 2) if (isBar(x)) return x; }));
            """
        let left = Double(await say(Self.hand + bar, page)) ?? 0
        check("signing in with something new brings its question", left > 0)
        check("and none of Selancar", page.passwordQuestion == nil && page.suggestions == nil)
        await pause(1)
        let view = page.engine.view
        let place = CGPoint(x: left + 54, y: view.isFlipped ? 158 : view.bounds.height - 158)
        mouse(at: view.convert(place, to: nil))
        check("which saves", await eventually { await self.vaultCount() == 2 }, "\(await vaultCount())")

        await show("page/2")
        let titles = await titlesOfPageMenu()
        check("it is in the menu of a page", titles.contains("Bitwarden"), titles.joined(separator: ", "))
        await passkey()
        shell.extensions.engine?.removeExtension(Self.id)
        passwords.choose(.selancar)
    }

    private func signIn(_ server: String) async -> Bool {
        func open(_ place: String) async -> PageModel {
            store.open(
                URL(string: "chrome-extension://\(Self.id)/popup/index.html?uilocation=popout#/\(place)")!, from: .keyboard)
            await pause(1.5)
            return page
        }
        var tab = await open("login")
        // It starts with a few pages about itself.
        for _ in 1...3 {
            _ = await say(Self.hand + "(await button('Log in')).click(); await wait(1500); return ''", tab)
            // It remembers a little later that they were seen, on a busy Mac much later.
            await pause(3)
            tab = await open("login")
            if await say("return location.hash", tab).contains("login") { break }
        }
        let steps = """
            try {
            (await button('bitwarden.com')).click();
            (await button('elf-hosted')).click();
            await type('#self_hosted_env_settings_form_input_base_url', '\(server)');
            (await button('Save')).click();
            await wait(800);
            await type('input[formcontrolname=email]', 'made-up@vault.example');
            (await button('Continue')).click();
            await type('input[formcontrolname=masterPassword]', 'made-up vault password');
            await wait(500);
            [...document.querySelectorAll('button')].filter(e => e.innerText.trim() === 'Log in').pop().click();
            await until(() => document.body.innerText.includes('vault-ann'));
            return 'open';
            } catch (error) { return error.message + ' | ' + location.hash + ' ' + document.body.innerText.slice(0, 300); }
            """
        let result = await say(Self.hand + steps, tab)
        let isOpen = result == "open"
        check(
            "the made-up vault opens", isOpen,
            isOpen ? "" : result)
        return isOpen
    }

    /// A passkey for a made-up site, made in the made-up vault and used from there.
    private func passkey() async {
        let page = await visit("localhost")
        await pause(1.5)
        await enter("user", of: page)
        let made = """
            create({ publicKey: { challenge: new Uint8Array(32), rp: { name: 'Tides', id: 'localhost' },
              user: { id: new Uint8Array(8), name: 'ann', displayName: 'Ann' }, pubKeyCredParams: [{ type: 'public-key', alg: -7 }],
              authenticatorSelection: { residentKey: 'required', userVerification: 'discouraged' } } })
            """
        let used = "get({ publicKey: { challenge: new Uint8Array(32), rpId: 'localhost', userVerification: 'discouraged' } })"
        let isMade = await askForPasskey(made, page)
        check("a new passkey is made in its window", isMade, page.title)
        if isMade { check("and signs in", await askForPasskey(used, page), page.title) }
        window.makeKeyAndOrderFront(nil)
    }

    private func askForPasskey(_ call: String, _ page: PageModel) async -> Bool {
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        let ask = """
            const script = document.createElement('script');
            document.title = 'Asking';
            script.textContent = `navigator.credentials.\(call)
              .then(() => document.title = 'Passkey', e => document.title = 'No passkey: ' + e.name)`;
            document.body.append(script);
            return '';
            """
        _ = await say(ask, page)
        var popup: NSWindow?
        _ = await wait {
            popup = NSApp.windows.first { !before.contains(ObjectIdentifier($0)) && $0.isVisible && $0.frame.width > 300 }
            return popup != nil
        }
        guard let popup else { return false }
        await pause(3)
        // The one login of this site, in the middle. Making one and using one are laid out differently.
        for down in [210.0, 210, 170, 250, 290, 130] where page.title == "Asking" {
            mouse(at: CGPoint(x: popup.frame.width / 2, y: popup.contentLayoutRect.maxY - down), in: popup)
            await pause(1.5)
        }
        let isDone = await wait { page.title == "Passkey" }
        if popup.isVisible { popup.close() }
        return isDone
    }

    private func vaultCount() async -> Int {
        guard let file = LaunchOptions.value(after: "--vault-log"), let text = try? String(contentsOfFile: file, encoding: .utf8)
        else { return 0 }
        return 1 + text.split(separator: "\n").count { $0.hasPrefix("POST /api/ciphers") && $0.hasSuffix(" 200") }
    }
}
