import AppKit
import LocalAuthentication
import SelancarCore
import SelancarEngine
import Testing
import UniformTypeIdentifiers

@testable import Selancar

/// Has made-up passwords, and nothing else.
private final class TwoLogins: PasswordEngine {
    var passwordsChanged: () -> Void = {}
    func setPasswordPlace(_ place: PasswordPlace) {}
    func savedLogins() async throws(PageControlError) -> SavedLogins {
        var all = SavedLogins()
        all.saved = [
            SavedLogin(id: "1", site: "https://tides.example", username: "ann"),
            SavedLogin(id: "2", site: "https://gone.example", username: "ben"),
        ]
        return all
    }
    func password(of id: SavedLogin.ID) async throws(PageControlError) -> Secret {
        guard id == "1" else { throw PageControlError(reason: "It is gone.") }
        return Secret("made-up")
    }
    func saveLogin(_ login: NewLogin, replacing id: SavedLogin.ID?) async throws(PageControlError) {}
    func deleteLogin(_ id: SavedLogin.ID) {}
    func forgetNever(_ site: String) {}
    func importLogins(_ logins: [NewLogin], replaces: Bool) async throws(PageControlError) -> ImportedLogins { ImportedLogins() }
    func importCookies(
        _ list: Data, values: ((UnsafeRawBufferPointer) -> Void) -> Void
    ) async throws(PageControlError) -> ImportedCookies { ImportedCookies(added: 0) }
}

extension AppTests {
    /// The passkeys Selancar keeps, without Chromium. The rest is in the engine check, part `passkeys`.
    @Suite struct PasskeyVaultTests {
        private let storage = PasskeysInMemory()
        private let vault: PasskeyVault
        private let site = "tides.example"

        init() {
            Preferences.useScratch()
            _ = NSApplication.shared
            vault = PasskeyVault(storage: storage)
            vault.identify = { _, _, _ in true }
        }

        private func question(_ kind: PasskeyQuestion.Kind, site: String? = nil) -> PasskeyQuestion {
            var question = PasskeyQuestion(kind: kind, site: site ?? self.site, caller: "https://tides.example")
            (question.user, question.name, question.hash) = (Data("ann".utf8), "ann", Data(repeating: 3, count: 32))
            return question
        }

        private func made(isPrivate: Bool = false) async -> PasskeyAnswer {
            await vault.answer(question(.make), id: 1, isPrivate: isPrivate)
        }

        @Test func `a passkey that was made is found again by its site, and signs in there only`() async throws {
            let id = try #require(await made().id)
            // As after a restart: another vault on the same place.
            let later = PasskeyVault(storage: storage)
            later.identify = { _, _, _ in true }
            let found = await later.answer(question(.look), id: 2, isPrivate: false).found
            #expect(found?.map(\.id) == [id] && found?.first?.name == "ann")
            #expect(await later.answer(question(.look, site: "bank.example"), id: 3, isPrivate: false).found == [])

            var use = question(.use)
            use.id = id
            let answer = await later.answer(use, id: 4, isPrivate: false)
            #expect(answer.signature != nil && answer.data?.count == 37 && answer.problem == nil)
            #expect(later.passkeys.first?.used != nil)
            use.site = "bank.example"
            #expect(await later.answer(use, id: 5, isPrivate: false).problem == .failed)
        }

        @Test func `without a yes nothing is made, used, deleted or moved out`() async throws {
            let id = try #require(await made().id)
            vault.identify = { _, _, _ in false }
            #expect(await made().problem == .no)
            var use = question(.use)
            use.id = id
            let answer = await vault.answer(use, id: 2, isPrivate: false)
            #expect(answer == PasskeyAnswer(problem: .no))
            let passkey = try #require(vault.passkeys.first)
            #expect(await vault.delete(passkey) == false && storage.all()?.count == 1)
        }

        @Test func `each thing asks again, and says what it is for`() async throws {
            var asked: [String] = []
            var persons: [LAContext] = []
            vault.identify = { person, reason, _ in
                asked.append(reason)
                persons.append(person)
                return true
            }
            var use = question(.use)
            use.id = await made().id
            _ = await vault.answer(use, id: 2, isPrivate: false)
            _ = await vault.answer(use, id: 3, isPrivate: false)
            #expect(asked == ["make a passkey for tides.example", "sign in to tides.example", "sign in to tides.example"])
            #expect(Set(persons.map(ObjectIdentifier.init)).count == 3)
        }

        @Test func `only one question is open at a time, and it ends with its page`() async throws {
            let gate = Gate()
            vault.identify = { person, _, _ in
                await gate.wait()
                // What macOS does with a question that was taken back.
                return !gate.isTakenBack
            }
            let first = Task { await made() }
            for _ in 0..<2000 where !gate.isWaiting { try await Task.sleep(for: .milliseconds(5)) }
            try #require(gate.isWaiting, "the first question is open")
            let other = PasskeyVault(storage: PasskeysInMemory())
            other.identify = { _, _, _ in true }
            #expect(await other.answer(question(.make), id: 9, isPrivate: false).problem == .no)
            vault.ended(1)
            gate.isTakenBack = true
            gate.open()
            #expect(await first.value.problem == .no && storage.all() == [])
        }

        @Test func `a question whose page went before is never shown`() async {
            var asked = 0
            vault.identify = { _, _, _ in
                asked += 1
                return true
            }
            vault.ended(77)
            #expect(await vault.answer(question(.make), id: 77, isPrivate: false).problem == .failed && asked == 0)
        }

        @Test func `private windows make none, and leave no note that one was used`() async {
            #expect(await made(isPrivate: true).problem == .no && storage.all() == [])
            var use = question(.use)
            use.id = await made().id
            #expect(await vault.answer(use, id: 2, isPrivate: true).signature != nil)
            #expect(vault.passkeys.first?.used == nil && storage.all()?.first?.used == nil)
        }

        @Test func `whoever has one gets no second, when the site says so`() async {
            var again = question(.make)
            again.excluded = [await made().id ?? Data()]
            #expect(await vault.answer(again, id: 2, isPrivate: false).problem == .excluded && storage.all()?.count == 1)
            again.excluded = []
            #expect(await vault.answer(again, id: 3, isPrivate: false).problem == nil && storage.all()?.count == 2)
        }

        @Test func `a place that is full or not ours makes nothing and says so`() async {
            storage.isFull = true
            #expect(await made().problem == .failed && vault.passkeys.isEmpty)
            let strange = PasskeyVault(storage: PasskeysInMemory()) { false }
            strange.identify = { _, _, _ in true }
            #expect(await strange.answer(question(.make), id: 2, isPrivate: false).problem == .failed)
            #expect(!PasskeyVault(storage: nil).hasPlace)
        }

        @Test func `a name and a deletion last, and a profile takes all with it`() async throws {
            _ = await made()
            _ = await made()
            let first = try #require(vault.passkeys.first)
            #expect(await vault.rename(first, to: "  Work ") && storage.all()?.contains { $0.title == "Work" } == true)
            #expect(await vault.delete(first) && storage.all()?.count == 1)
            // A Keychain that says no: they are still shown, so nobody believes they are gone.
            storage.isFull = true
            #expect(await vault.deleteAll() == false && vault.passkeys.count == 1)
            storage.isFull = false
            #expect(await vault.deleteAll() && storage.all() == [] && vault.passkeys.isEmpty)
            #expect(await made().problem == .no && storage.all() == [])
        }

        @Test func `what goes to the engine has no private key in it`() async throws {
            let answer = await made()
            let key = try #require(storage.key(of: answer.id ?? Data(), PersonsYes(context: LAContext()))).pkcs8()
            let said = String(decoding: try JSONEncoder().encode(answer), as: UTF8.self)
            #expect(!said.contains(key.base64EncodedString()) && !said.contains(key.suffix(32).base64EncodedString()))
        }

        // MARK: Moving out

        private func moving(_ file: URL) async -> PasswordMoving {
            _ = await made()
            let passwords = Passwords(engine: TwoLogins(), file: nil, passkeys: vault)
            passwords.identify = { true }
            await passwords.unlock()
            let moving = PasswordMoving(passwords)
            moving.chooseFile = { _, _ in file }
            moving.writer = PrivateFile(
                notes: file.deletingLastPathComponent().appending(path: "notes-\(UUID().uuidString).json"))
            return moving
        }

        private var file: URL { FileManager.default.temporaryDirectory.appending(path: "selancar-\(UUID().uuidString).json") }

        @Test func `a file for Bitwarden needs a password typed twice, and names what could not be read`() async throws {
            let file = file
            defer { try? FileManager.default.removeItem(at: file) }
            let moving = await moving(file)
            moving.password = "twelve letters"
            #expect(!moving.canMove)
            moving.again = "twelve letters"
            var asked = ""
            vault.identify = { _, reason, _ in
                asked = reason
                // What is ticked while macOS asks was not part of the question.
                moving.passkeys = []
                return true
            }
            await moving.move()
            #expect(asked == "move 2 passwords and 1 passkey to another app")
            guard case .done(let done) = moving.state else { return #expect(Bool(false), "\(moving.problem ?? "no file")") }
            #expect(done.logins == 1 && done.passkeys == 1 && done.missing == ["gone.example"])
            #expect(moving.password.isEmpty && !String(decoding: try Data(contentsOf: file), as: UTF8.self).contains("tides"))
        }

        @Test func `a table names the passkeys that stay, and can be deleted`() async throws {
            let file = file
            let moving = await moving(file)
            moving.goal = .table
            #expect(moving.staying.map(\.site) == [site])
            await moving.move()
            #expect(String(decoding: try Data(contentsOf: file), as: UTF8.self).contains("made-up"))
            moving.deleteFile()
            #expect(!FileManager.default.fileExists(atPath: file.path))
        }

        @Test func `without a yes there is no file and no question where it should go`() async {
            let file = file, moving = await moving(file)
            var chosen = 0
            moving.chooseFile = { _, _ in
                chosen += 1
                return file
            }
            moving.goal = .table
            vault.identify = { _, _, _ in false }
            await moving.move()
            #expect(chosen == 0 && moving.state == .choosing && !FileManager.default.fileExists(atPath: file.path))
        }

        // MARK: What is shown

        @Test func `passwords and passkeys stand together by site`() {
            let passkey = Passkey(id: Data([1]), site: "b.example", user: Data(), name: "ann", made: .now)
            let list = SavedEntry.list(
                [
                    SavedLogin(id: "1", site: "https://c.example", username: "ann"),
                    SavedLogin(id: "2", site: "https://b.example", username: "ann"),
                    SavedLogin(id: "3", site: "https://a.example", username: "ann"),
                ], [passkey])
            #expect(list.map(\.site) == ["a.example", "b.example", "b.example", "c.example"])
            #expect(list[2] == .passkey(passkey))
        }

        @Test func `our own question names the site, and another page that asks`() {
            var sheet = PageSheet(kind: .newPasskey, title: "example.com")
            (sheet.detail, sheet.caller) = ("ann", "sub.example.com")
            let shown = sheet.inOurWords, words = SheetCard.detail(shown)
            #expect(shown.title.contains("example.com") && shown.canAccept == true && shown.accept != nil)
            #expect(words.contains("ann") && words.contains("sub.example.com") && words.contains("another way to sign in"))
            let several = PageSheet(
                kind: .ownPasskey, title: "example.com",
                rows: [.init(title: "ann", kind: .passkey), .init(title: "ben", kind: .passkey)])
            #expect(several.inOurWords.accept == nil, "one of them has to be chosen")
        }
    }
}

private final class Gate {
    private var waiting: CheckedContinuation<Void, Never>?
    var isTakenBack = false
    var isWaiting: Bool { waiting != nil }
    func wait() async { await withCheckedContinuation { waiting = $0 } }
    func open() { waiting?.resume() }
}
