import AppKit
import Foundation
import SelancarCore
import SelancarEngine
import UniformTypeIdentifiers

/// Moving passwords and passkeys to another app, as one sheet from the choice to the finished file. Only the person can open it,
/// and macOS asks who is there each time.
@Observable
final class PasswordMoving: Identifiable {
    enum Goal: CaseIterable { case bitwarden, table }
    struct Done: Equatable {
        var file: URL
        var logins = 0
        var passkeys = 0
        /// Sites whose password or passkey could not be read.
        var missing: [String] = []
        var isDeleted = false
    }
    enum State: Equatable {
        case choosing, working
        case done(Done)
    }

    private(set) var state = State.choosing
    private(set) var problem: String?
    var goal = Goal.bitwarden
    /// What locks the file. Typed twice, because nobody can open the file without it.
    var password = ""
    var again = ""
    var logins: Set<SavedLogin.ID>
    var passkeys: Set<Data>

    @ObservationIgnored let passwords: Passwords
    /// Where the file goes. Replaced only by tests, which have no panel.
    @ObservationIgnored var chooseFile: (_ name: String, _ kind: UTType) -> URL? = PasswordMoving.askForFile
    @ObservationIgnored var writer = PasswordMoving.files

    /// Notes an unfinished file, for the next start.
    static var files: PrivateFile { PrivateFile(notes: AppFolders.root.appending(path: "unfinished-files.json")) }

    init(_ passwords: Passwords) {
        self.passwords = passwords
        logins = Set(passwords.logins.saved.map(\.id))
        passkeys = Set(passwords.passkeys.passkeys.map(\.id))
    }

    /// Passkeys that a table has no place for.
    var staying: [Passkey] { goal == .table ? passwords.passkeys.passkeys.filter { passkeys.contains($0.id) } : [] }

    var hasGoodPassword: Bool { password.count >= BitwardenFile.shortestPassword && password == again }
    var canMove: Bool {
        guard state == .choosing else { return false }
        return goal == .table ? !logins.isEmpty : hasGoodPassword && !(logins.isEmpty && passkeys.isEmpty)
    }

    func move() async {
        guard canMove else { return }
        (state, problem) = (.working, nil)
        let goal = goal, lock = Secret(password), hasKeys = goal == .bitwarden && !passkeys.isEmpty
        // The list may close while macOS asks.
        let chosen = passwords.logins.saved.filter { logins.contains($0.id) }
        let chosenKeys = hasKeys ? passwords.passkeys.passkeys.filter { passkeys.contains($0.id) } : []
        let parts = [
            chosen.isEmpty ? nil : say(chosen.count, "1 password", "\(chosen.count) passwords"),
            chosenKeys.isEmpty ? nil : say(chosenKeys.count, "1 passkey", "\(chosenKeys.count) passkeys"),
        ].compactMap { $0 }
        guard let person = await passwords.passkeys.ask(say("move \(say(all: parts)) to another app"), opens: hasKeys) else {
            return state = .choosing
        }
        // One yes opens what was chosen now, and nothing later.
        defer { person.invalidate() }
        let day = Date.now.formatted(.iso8601.year().month().day())
        guard
            let file = chooseFile(
                "Selancar \(day).\(goal == .table ? "csv" : "json")", goal == .table ? .commaSeparatedText : .json)
        else { return state = .choosing }

        var done = Done(file: file), found: [FoundLogin] = [], keys: [MovedPasskey] = []
        for login in chosen {
            if let secret = try? await passwords.engine?.password(of: login.id) {
                found.append(FoundLogin(url: login.site, username: login.username, password: secret.value))
            } else {
                done.missing.append(URL(string: login.site)?.siteName ?? login.site)
            }
        }
        if hasKeys {
            keys = await passwords.passkeys.keys(of: Set(chosenKeys.map(\.id)), person)
            let read = Set(keys.map(\.key.id))
            done.missing += chosenKeys.filter { !read.contains($0.id) }.map(\.site)
        }
        (done.logins, done.passkeys) = (found.count, keys.count)
        guard done.logins + done.passkeys > 0 else {
            return fail(say("None of it could be read. Nothing was written."))
        }
        do {
            try await Self.write(found, keys, goal: goal, lock: lock, to: file, writer)
            (password, again) = ("", "")
            state = .done(done)
        } catch PrivateFile.Problem.isFull {
            fail(say("There is not enough room for the file. Nothing was left behind."))
        } catch {
            fail(say("The file could not be written there. Nothing was left behind."))
        }
    }

    private func fail(_ text: String) { (state, problem) = (.choosing, text) }

    @concurrent private static func write(
        _ logins: [FoundLogin], _ passkeys: [MovedPasskey], goal: Goal, lock: Secret, to file: URL, _ writer: PrivateFile
    ) async throws {
        var data =
            switch goal {
            case .bitwarden: try BitwardenFile.write(logins, passkeys, password: lock.value)
            case .table: PasswordFile.write(logins)
            }
        defer { data.resetBytes(in: data.startIndex..<data.endIndex) }
        try writer.write(data, to: file)
    }

    /// For good, and not to the Trash, where everybody could still read it.
    func deleteFile() {
        guard case .done(var done) = state else { return }
        do {
            try FileManager.default.removeItem(at: done.file)
            done.isDeleted = true
            (state, problem) = (.done(done), nil)
        } catch {
            problem = say("The file could not be deleted. Delete it in the Finder.")
        }
    }

    private static func askForFile(_ name: String, _ kind: UTType) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [kind]
        panel.nameFieldStringValue = name
        panel.prompt = say("Save")
        return panel.runModal() == .OK ? panel.url : nil
    }
}
