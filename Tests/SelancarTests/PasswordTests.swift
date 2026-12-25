import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// Keeps made-up passwords in memory.
private final class PretendPasswords: PasswordEngine {
    var passwordsChanged: () -> Void = {}
    var place: PasswordPlace?
    var saved: [String: NewLogin] = [:]
    var reads = 0
    /// Long ago for all others.
    var changedAt: [String: Date] = [:]

    func setPasswordPlace(_ place: PasswordPlace) { self.place = place }
    func savedLogins() async throws(PageControlError) -> SavedLogins {
        var found = SavedLogins()
        found.saved = saved.map { SavedLogin(id: $0.key, site: $0.value.url, username: $0.value.username) }
        found.takenBy = "Vault"
        return found
    }
    func password(of id: SavedLogin.ID) async throws(PageControlError) -> Secret {
        reads += 1
        guard let login = saved[id] else { throw PageControlError(reason: "It is gone.") }
        return login.password
    }
    func saveLogin(_ login: NewLogin, replacing id: SavedLogin.ID?) async throws(PageControlError) {
        saved[id ?? login.url + login.username] = login
    }
    func deleteLogin(_ id: SavedLogin.ID) { saved[id] = nil }
    func forgetNever(_ site: String) {}
    var cookies: [Data] = []
    func importCookies(
        _ list: Data, values: ((UnsafeRawBufferPointer) -> Void) -> Void
    ) async throws(PageControlError) -> ImportedCookies {
        values { cookies.append(Data($0)) }
        return ImportedCookies(added: 1, sites: ["tides.example"])
    }
    func importLogins(_ logins: [NewLogin], replaces: Bool) async throws(PageControlError) -> ImportedLogins {
        var result = ImportedLogins()
        for (index, login) in logins.enumerated() {
            let id = login.url + login.username
            if let old = saved[id], old.password != login.password {
                result.changed.append(index)
                result.changedAt = (result.changedAt ?? []) + [changedAt[id]?.timeIntervalSince1970 ?? 1]
                if replaces { saved[id] = login }
            } else if saved[id] != nil {
                result.same += 1
            } else if !login.addsWhenMissing {
                result.missing = (result.missing ?? []) + [index]
            } else {
                saved[id] = login
                result.added += 1
            }
        }
        return result
    }
}

/// A browser with a place for passwords, and nothing else.
private final class PasswordBrowser: BrowserEngine {
    let passwords: (any PasswordEngine)?
    init(_ passwords: PretendPasswords) { self.passwords = passwords }
    func makePage() -> any PageEngine { BlankPage() }
    func clearData(since time: Date?) async {}
    func clearData(ofSite site: String) async {}
}

extension AppTests {
    /// Everything about passwords that needs no web page. The rest is in the engine check, part `passwords`.
    @Suite struct PasswordTests {
        private let engine = PretendPasswords()
        private let passwords: Passwords
        private let site = "https://tides.example"

        init() {
            Preferences.useScratch()
            _ = NSApplication.shared
            passwords = Passwords(engine: engine, file: nil)
            passwords.identify = { false }
            engine.saved["one"] = NewLogin(url: site, username: "ann", password: Secret("made-up"))
        }

        private func file(_ text: String) throws -> URL {
            let url = FileManager.default.temporaryDirectory.appending(path: "selancar-\(UUID().uuidString).csv")
            try Data(text.utf8).write(to: url)
            return url
        }

        @Test func `without Touch ID there is no list, no password and no change`() async throws {
            await passwords.unlock()
            await passwords.refresh()
            let login = SavedLogin(id: "one", site: site, username: "ann")
            #expect(!passwords.isUnlocked && passwords.logins == SavedLogins())
            #expect(await passwords.password(of: login) == nil && engine.reads == 0)
            #expect(await passwords.save(NewLogin(url: site, username: "ann", password: Secret("x")), replacing: login) != nil)
            passwords.delete(login)
            #expect(engine.saved["one"]?.password == Secret("made-up"))
            #expect(passwords.takenBy == "Vault", "who keeps them is no secret")
        }

        @Test func `a password extension is offered as the place once, and not when nothing is left to turn off`() async {
            let bitwarden = "nngceckbapebfimnlniiiahkandclblb"
            #expect(PasswordExtensions.contains(bitwarden) && !PasswordExtensions.contains(String(bitwarden.reversed())))
            #expect(passwords.offersToLeave(to: bitwarden) && !passwords.offersToLeave(to: bitwarden))
            passwords.choose(.off)
            #expect(!passwords.offersToLeave(to: "another"))
            passwords.choose(.selancar)
            await passwords.refresh()
            #expect(!passwords.offersToLeave(to: "another"), "one has taken them already")
        }

        @Test func `after Touch ID they are shown until they are locked`() async throws {
            passwords.identify = { true }
            await passwords.unlock()
            let login = try #require(passwords.logins.saved.first)
            #expect(await passwords.password(of: login) == Secret("made-up"))
            passwords.lockAgain()
            #expect(passwords.logins.saved.isEmpty)
            #expect(await passwords.password(of: login) == nil)
        }

        @Test func `turning them off deletes nothing, and private windows follow`() async throws {
            let hidden = PretendPasswords()
            passwords.add(hidden)
            passwords.choose(.off)
            #expect(engine.place == .off && hidden.place == .off && engine.saved.count == 1)
            passwords.choose(.selancar)
            #expect(engine.place == .selancar && hidden.place == .selancar)
        }

        @Test func `an imported password that differs waits for an answer`() async throws {
            engine.saved = [site + "ann": NewLogin(url: site, username: "ann", password: Secret("mine"))]
            let file = try file("url,username,password\n\(site),ann,theirs\n\(site),ben,new\n")
            defer { try? FileManager.default.removeItem(at: file) }
            await passwords.importFile(file)
            let conflict = try #require(passwords.conflicts.first)
            #expect(conflict.username == "ann" && passwords.conflicts.count == 1)
            #expect(engine.saved[site + "ann"]?.password == Secret("mine") && engine.saved.count == 2)
            #expect(passwords.leftover == file, "the file is offered for the Trash")
            await passwords.settle(conflict, takesNew: false)
            #expect(engine.saved[site + "ann"]?.password == Secret("mine") && passwords.conflicts.isEmpty)
        }

        /// From Chrome, with the time each was changed there.
        private func bring(_ logins: [(name: String, password: String, changed: Int64)]) async {
            await passwords.take(
                logins.map { FoundLogin(url: site, username: $0.name, password: $0.password, changed: $0.changed) }, failed: 0,
                from: "Default")
        }
        private func saved(_ name: String) -> String? { engine.saved[site + name]?.password.value }

        @Test func `Import Again brings only what is new or changed there`() async {
            engine.saved = [:]
            await bring([("ann", "a1", 1), ("ben", "b1", 1), ("cleo", "c1", 1)])
            #expect(passwords.importing == .done("3 passwords added") && passwords.choices.imports?["Default"]?.last != nil)
            engine.saved[site + "cleo"] = nil
            await bring([("ann", "a2", 2), ("ben", "b1", 1), ("cleo", "c1", 1), ("dora", "d1", 2)])
            #expect(saved("ann") == "a2" && saved("dora") == "d1" && saved("cleo") == nil, "deleted ones stay deleted")
            #expect(
                passwords.conflicts.isEmpty
                    && passwords.importing
                        == .done("1 password added, 1 updated, 1 already here, 1 left as you changed it here")
            )
        }

        @Test func `Import Again keeps a change made here, and asks when both sides changed`() async throws {
            engine.saved = [:]
            await bring([("ann", "a1", 1), ("ben", "b1", 1)])
            for name in ["ann", "ben"] {
                engine.saved[site + name]?.password = Secret("mine")
                engine.changedAt[site + name] = .now.addingTimeInterval(60)
            }
            await bring([("ann", "a1", 1), ("ben", "b2", 2)])
            #expect(saved("ann") == "mine" && saved("ben") == "mine" && passwords.conflicts.map(\.username) == ["ben"])

            // Leaving without an answer settles nothing.
            passwords.lockAgain()
            await bring([("ann", "a1", 1), ("ben", "b2", 2)])
            let conflict = try #require(passwords.conflicts.first)
            await passwords.settle(conflict, takesNew: false)
            await bring([("ann", "a1", 1), ("ben", "b2", 2)])
            #expect(passwords.conflicts.isEmpty && saved("ben") == "mine", "answered once")
            await bring([("ben", "b3", 3)])
            #expect(passwords.conflicts.map(\.username) == ["ben"] && saved("ben") == "mine")
        }

        @Test func `another profile of Chrome and a file know nothing of the last time`() async throws {
            engine.saved = [:]
            await bring([("ann", "a1", 1)])
            let other = FoundLogin(url: site, username: "ann", password: "a2", changed: 2)
            await passwords.take([other], failed: 0, from: "Profile 1")
            #expect(passwords.conflicts.count == 1 && saved("ann") == "a1")
            let before = passwords.choices.imports
            await passwords.take([other], failed: 0, from: nil)
            #expect(passwords.conflicts.count == 1 && passwords.choices.imports == before)
        }

        @Test func `choices from before Import Again are still read`() throws {
            let old = Data(#"{"place": "off", "chromeProfile": "Default", "lastImport": 1, "askedAbout": ["x"]}"#.utf8)
            let choices = try JSONDecoder().decode(Passwords.Choices.self, from: old)
            #expect(choices.place == .off && choices.askedAbout == ["x"] && choices.imports == nil)
        }

        @Test func `Settings names the extension that turned them off`() async {
            #expect(passwords.note.hasPrefix("Only this place"))
            await passwords.refresh()
            #expect(passwords.note == "Vault keeps your passwords and has turned this off.")
        }

        @Test func `when macOS refuses the key of another browser nothing locked is brought, and it is said`() async throws {
            passwords.browserKey = { _ in nil }
            let browser = PasswordBrowser(engine), motion = MotionSettings()
            let shell = ShellModel(store: BrowserStore(engine: browser, motion: motion), motion: motion)
            shell.space.passwords.browserKey = { _ in nil }
            let importer = Importer(space: shell.space, store: shell.store)
            let profile = try JSONDecoder().decode(
                OtherBrowser.Profile.self, from: Data(#"{"id": "Not there", "name": "Ann"}"#.utf8))
            let before = engine.saved.count
            await importer.run(.chrome, profile, [.passwords, .signIns])
            #expect(
                importer.state
                    == .problem("macOS did not give Selancar the key of Chrome, so passwords and sign-ins stay there."))
            #expect(engine.saved.count == before && engine.cookies.isEmpty)
        }

        @Test func `with another place for passwords only they are left out`() {
            let motion = MotionSettings()
            let shell = ShellModel(store: BrowserStore(engine: PasswordBrowser(engine), motion: motion), motion: motion)
            let model = SetupModel(shell: shell, only: .bring)
            #expect(model.canBring(.passwords) && model.canBring(.signIns))
            model.passwords.choose(.off)
            #expect(!model.canBring(.passwords) && !model.isBringing(.passwords) && model.canBring(.signIns))
        }

        @Test func `a secret cannot be printed`() {
            let sent = SentPassword(site: site, username: "ann", password: Secret("made-up"))
            let login = NewLogin(url: site, username: "ann", password: Secret("made-up"))
            var dumped = ""
            dump(sent, to: &dumped)
            dump(login, to: &dumped)
            #expect(!"\(sent) \(login) \(String(reflecting: login)) \(dumped)".contains("made-up"))
        }

        // MARK: Apple Passwords, always with a pretend helper

        private struct Apple {
            let file = FileManager.default.temporaryDirectory.appending(path: "selancar-\(UUID().uuidString).json")
            let all: ApplePasswords
            var code: String { get throws { try #require(try state()["code"] as? String) } }

            init() throws {
                let logins = [["name": "ann", "password": "made-up", "sites": ["tides.example"]] as [String: Any]]
                try JSONSerialization.data(withJSONObject: ["logins": logins]).write(to: file)
                let program = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                    .deletingLastPathComponent().appending(path: "Tools/demo/apple_helper.py")
                all = ApplePasswords(
                    helper: AppleHelper(program: URL(filePath: "/usr/bin/python3"), arguments: ["-B", program.path, file.path]))
            }
            func state() throws -> [String: Any] {
                try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            }
        }

        @Test func `Apple Passwords waits for Apple, and comes by itself once it works`() async throws {
            let refused = Passwords(
                engine: engine, file: nil, apple: ApplePasswords(helper: AppleHelper(program: URL(filePath: "/usr/bin/false"))))
            await refused.apple.check()
            #expect(refused.apple.state == .notAvailable && !refused.canChoose(.apple))
            #expect(refused.detail(of: .apple).hasPrefix("Not available yet"))
            let allowed = Passwords(engine: engine, file: nil, apple: try Apple().all)
            #expect(!allowed.canChoose(.apple), "not before macOS was asked")
            await allowed.apple.check()
            #expect(allowed.canChoose(.apple) && allowed.detail(of: .apple) == PasswordPlace.apple.detail)
        }

        @Test func `digits that are wrong bring new ones, and the right ones connect`() async throws {
            let apple = try Apple()
            await apple.all.check()
            await apple.all.connect(in: nil)
            let first = try apple.code
            #expect(await !apple.all.pair(code: first == "000000" ? "000001" : "000000"))
            #expect(apple.all.pairing?.problem != nil && apple.all.pairing?.isWaiting == false)
            let second = try apple.code
            #expect(await apple.all.pair(code: second))
            #expect(apple.all.state == .ready && apple.all.pairing == nil)
        }

        @Test func `what Apple Passwords filled in is not handed back to it, and what is new is`() async throws {
            let apple = try Apple()
            func sent(_ name: String, _ password: String) -> SentPassword {
                SentPassword(site: "https://tides.example", username: name, password: Secret(password))
            }
            func count() throws -> Int { try #require(try apple.state()["logins"] as? [Any]).count }
            await apple.all.check()
            #expect(await !apple.all.save(sent("ben", "new"), for: "tides.example"), "not connected yet")
            await apple.all.connect(in: nil)
            _ = await apple.all.pair(code: try apple.code)
            let login = try #require(await apple.all.logins(for: "tides.example").first)
            #expect(await apple.all.password(of: login, for: "tides.example") == Secret("made-up"))
            #expect(await apple.all.save(sent("ann", "made-up"), for: "tides.example"))
            #expect(try count() == 1)
            #expect(await apple.all.save(sent("ann", "changed"), for: "tides.example"))
            #expect(try count() == 2)
        }

        @Test(
            arguments: [
                ("https://tides.example", "tides.example"), ("https://TIDES.example:443", "tides.example"),
                ("http://tides.example", nil), ("https://tides.example:8443", nil),
                ("http://tides.localhost:8126", "tides.localhost"),
                ("http://localhost.evil.example", nil), ("chrome-extension://abc", nil), ("null", nil),
            ] as [(String, String?)])
        func `Apple Passwords is only asked for sites with https`(site: String, host: String?) {
            #expect(ShellModel.appleHost(site) == host)
        }

        // MARK: Setup

        @Test func `setup asks for one place, and imports nothing by itself`() {
            let motion = MotionSettings()
            func setup(_ engine: any BrowserEngine) -> SetupModel {
                SetupModel(shell: ShellModel(store: BrowserStore(engine: engine, motion: motion), motion: motion))
            }
            let without = setup(BlankEngine())
            #expect(!without.steps.contains(.passwords), "WebKit keeps none")
            let with = setup(PasswordBrowser(engine))
            with.next()
            with.skip()
            #expect(with.step == .passwords && with.passwords.place == .selancar)
            with.choose(PasswordPlace.apple)
            #expect(with.passwords.place == .selancar, "not available yet")
            with.choose(PasswordPlace.off)
            with.next()
            #expect(with.step == .ai && with.passwords.place == .off && with.passwords.importing == .idle)
            with.back()
            #expect(with.step == .passwords)
        }

        @Test(arguments: [
            ("https://tides.example/login", true), ("about:blank", true), ("file:///tmp/a.html", true),
            ("chrome-extension://x/popup.html", false), ("CHROME-EXTENSION://x/", false), ("webkit-extension://x/", false),
            ("blob:chrome-extension://x/1", false), ("view-source:chrome-extension://x/", false),
            ("chrome://password-manager/passwords", false), ("devtools://devtools/a.html", false),
            ("selancar:settings/passwords", false),
        ]) func `pages of extensions and of the browser are not for AI`(address: String, isForAI: Bool) {
            #expect(BrowserHands.isForAI(URL(string: address)) == isForAI)
        }

        @Test func `AI only learns where passwords are`() throws {
            let motion = MotionSettings()
            let shell = ShellModel(store: BrowserStore(engine: BlankEngine(), motion: motion), motion: motion)
            let item = try #require(SettingsCatalog(shell: shell)["passwords"])
            #expect(item.isProtected && item.values.isEmpty && item.get() == "only the person")
        }

        @Test(arguments: [
            (CGRect(x: 40, y: 100, width: 300, height: 30), CGRect(x: 40, y: 134, width: 300, height: 76)),
            (CGRect(x: 40, y: 560, width: 300, height: 30), CGRect(x: 40, y: 480, width: 300, height: 76)),
            (CGRect(x: 700, y: 100, width: 90, height: 30), CGRect(x: 572, y: 134, width: 220, height: 76)),
        ]) func `the list lies under its field, above it at the bottom, and never outside`(field: CGRect, expected: CGRect) {
            let rows = [PasswordSuggestions.Row(name: "ann"), PasswordSuggestions.Row(name: "ben")]
            let size = CGSize(width: 800, height: 600)
            #expect(SuggestionList.frame(PasswordSuggestions(rows: rows, field: field), in: size) == expected)
        }
    }
}
