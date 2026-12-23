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
    func importLogins(_ logins: [NewLogin], replaces: Bool) async throws(PageControlError) -> ImportedLogins {
        var result = ImportedLogins()
        for (index, login) in logins.enumerated() {
            let id = login.url + login.username
            if let old = saved[id], old.password != login.password {
                result.changed.append(index)
                if replaces { saved[id] = login }
            } else if saved[id] != nil {
                result.same += 1
            } else {
                saved[id] = login
                result.added += 1
            }
        }
        return result
    }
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

        @Test func `when macOS refuses the key of Chrome nothing is brought`() async throws {
            passwords.chromeKey = { nil }
            let profile = try JSONDecoder().decode(
                OtherBrowser.Profile.self, from: Data(#"{"id": "Default", "name": "Ann"}"#.utf8))
            await passwords.importChrome(profile)
            #expect(passwords.importing == .problem("macOS did not give Selancar the key of Chrome. Nothing was read."))
            #expect(engine.saved.count == 1 && passwords.choices.chromeProfile == nil)
        }

        @Test func `a secret cannot be printed`() {
            let sent = SentPassword(site: site, username: "ann", password: Secret("made-up"))
            let login = NewLogin(url: site, username: "ann", password: Secret("made-up"))
            var dumped = ""
            dump(sent, to: &dumped)
            dump(login, to: &dumped)
            #expect(!"\(sent) \(login) \(String(reflecting: login)) \(dumped)".contains("made-up"))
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
