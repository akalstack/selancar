import AppKit
import SelancarCore
import SelancarEngine
import Testing
import UniformTypeIdentifiers

@testable import Selancar

/// Has made-up passwords and passkeys, one of the passwords cannot be read.
private final class PretendKeeper: PasswordEngine, PasskeyEngine {
    var kept = [
        Passkey(id: "p1", site: "b.example", name: "ann"), Passkey(id: "p2", site: "d.example", name: "", display: "Ann"),
    ]
    /// Passkeys that a site finds only by their number.
    var hidden = 0
    var saysNo = false

    private func ask() throws(PageControlError) {
        if saysNo { throw PageControlError(reason: "The Keychain did not answer.") }
    }
    func savedPasskeys() async throws(PageControlError) -> SavedPasskeys {
        try ask()
        var all = SavedPasskeys()
        (all.hasPlace, all.count, all.passkeys) = (true, kept.count + hidden, kept)
        return all
    }
    func renamePasskey(_ id: Passkey.ID, to name: String) async throws(PageControlError) {
        try ask()
        for index in kept.indices where kept[index].id == id { kept[index].name = name }
    }
    func deletePasskey(_ id: Passkey.ID) async throws(PageControlError) {
        try ask()
        kept.removeAll { $0.id == id }
    }
    func deletePasskeys() async throws(PageControlError) {
        try ask()
        kept = []
    }

    var passwordsChanged: () -> Void = {}
    func setPasswordPlace(_ place: PasswordPlace) {}
    func savedLogins() async throws(PageControlError) -> SavedLogins {
        var all = SavedLogins()
        all.saved = ["a", "b", "gone"].map { SavedLogin(id: $0, site: "https://\($0).example", username: "ann") }
        return all
    }
    func password(of id: SavedLogin.ID) async throws(PageControlError) -> Secret {
        guard id != "gone" else { throw PageControlError(reason: "It is gone.") }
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
    /// The passkeys that Chromium keeps, as the app shows them. The rest is in scripts/check-keychain.sh.
    @Suite struct PasskeyListTests {
        private let engine = PretendKeeper()
        private let passwords: Passwords

        init() {
            Preferences.useScratch()
            _ = NSApplication.shared
            passwords = Passwords(engine: engine, file: nil)
            passwords.identify = { true }
        }

        @Test func `the passkeys of this Mac are in the list only while it is unlocked`() async {
            await passwords.refresh()
            #expect(passwords.passkeys.isEmpty)
            await passwords.unlock()
            #expect(passwords.passkeys.map(\.site) == ["b.example", "d.example"])
            passwords.lockAgain()
            #expect(passwords.passkeys.isEmpty)
        }

        @Test func `passwords and passkeys stand together by site`() async {
            await passwords.unlock()
            let list = SavedEntry.list(passwords.logins.saved, passwords.passkeys)
            #expect(list.map(\.site) == ["a.example", "b.example", "b.example", "d.example", "gone.example"])
            #expect(list[2] == .passkey(engine.kept[0]))
        }

        @Test func `a passkey gets another name, and is gone only when the Keychain says so`() async throws {
            await passwords.unlock()
            let first = try #require(passwords.passkeys.first)
            #expect(await passwords.rename(first, to: "  Work ") && engine.kept[0].name == "Work")
            #expect(passwords.passkeys.first?.label == "Work")
            #expect(await !passwords.rename(first, to: "  "))
            engine.saysNo = true
            #expect(await !passwords.delete(first) && passwords.passkeys.count == 2)
            engine.saysNo = false
            #expect(await passwords.delete(first) && passwords.passkeys.map(\.site) == ["d.example"])
            #expect(engine.kept.count == 1)
        }

        @Test func `a locked list changes nothing`() async {
            #expect(await !passwords.delete(engine.kept[0]) && engine.kept.count == 2)
            #expect(await !passwords.rename(engine.kept[0], to: "Work") && engine.kept[0].name == "ann")
        }

        @Test func `a profile says how many go with it, also those no list shows, and takes all`() async {
            engine.hidden = 1
            #expect(await passwords.countPasskeys() == 3)
            engine.saysNo = true
            #expect(await passwords.countPasskeys() == nil)
            #expect(await !passwords.deletePasskeys() && engine.kept.count == 2)
            engine.saysNo = false
            #expect(await passwords.deletePasskeys() && engine.kept.isEmpty)
        }

        // MARK: Moving passwords

        private func moving(to file: URL) async -> PasswordMoving {
            await passwords.unlock()
            let moving = PasswordMoving(passwords)
            moving.chooseFile = { _, _ in file }
            moving.identify = { _ in true }
            moving.writer = PrivateFile(
                notes: file.deletingLastPathComponent().appending(path: "notes-\(UUID().uuidString).json"))
            return moving
        }

        private var file: URL { FileManager.default.temporaryDirectory.appending(path: "selancar-\(UUID().uuidString).json") }

        @Test func `a file for Bitwarden needs a password typed twice, and names what could not be read`() async throws {
            let file = file
            defer { try? FileManager.default.removeItem(at: file) }
            let moving = await moving(to: file)
            moving.password = "twelve letters"
            #expect(!moving.canMove)
            moving.again = "twelve letters"
            var asked = ""
            moving.identify = { reason in
                asked = reason
                // What is unticked while macOS asks was part of the question.
                moving.logins = []
                return true
            }
            await moving.move()
            #expect(asked == "move 3 passwords to another app")
            guard case .done(let done) = moving.state else { return #expect(Bool(false), "\(moving.problem ?? "no file")") }
            #expect(done.logins == 2 && done.missing == ["gone.example"])
            let written = String(decoding: try Data(contentsOf: file), as: UTF8.self)
            #expect(moving.password.isEmpty && !written.contains("a.example"))
        }

        @Test func `a table can be deleted again`() async throws {
            let file = file, moving = await moving(to: file)
            moving.goal = .table
            await moving.move()
            #expect(String(decoding: try Data(contentsOf: file), as: UTF8.self).contains("made-up"))
            moving.deleteFile()
            #expect(!FileManager.default.fileExists(atPath: file.path))
        }

        @Test func `without a yes there is no file and no question where it should go`() async {
            let file = file, moving = await moving(to: file)
            var chosen = 0
            moving.chooseFile = { _, _ in
                chosen += 1
                return file
            }
            moving.goal = .table
            moving.identify = { _ in false }
            await moving.move()
            #expect(chosen == 0 && moving.state == .choosing && !FileManager.default.fileExists(atPath: file.path))
        }

        // MARK: The card

        @Test func `the card names this Mac and never Chrome`() {
            var sheet = PageSheet(
                kind: .passkey, title: "Choose",
                rows: [
                    .init(title: "Your Chrome profile", kind: .mac),
                    .init(title: "ann", detail: "Your Chrome profile", kind: .passkey),
                    .init(title: "Use a phone or tablet", kind: .phone),
                ])
            sheet.rows[1].isOfThisMac = true
            let rows = sheet.inOurWords.rows
            #expect(rows.map(\.title) == ["This Mac", "ann", "Use a phone or tablet"])
            #expect(rows.map(\.detail) == ["", "This Mac", ""])
        }

        @Test func `a new passkey of this Mac says before it is made that it cannot be moved`() {
            var sheet = PageSheet(kind: .passkey, title: "Create a passkey")
            sheet.staysHere = true
            let words = SheetCard.detail(sheet)
            #expect(words.contains("Kept on this Mac only. It cannot be moved.") && words.contains("another way to sign in"))
        }
    }
}
