import AppKit
import Foundation
import SelancarCore
import SelancarEngine
import UniformTypeIdentifiers

/// Moving passwords to another app, as one sheet from the choice to the finished file. Only the person can open it,
/// and macOS asks who is there each time.
@Observable
final class PasswordMoving: Identifiable {
    enum Goal: CaseIterable { case bitwarden, table }
    struct Done: Equatable {
        var file: URL
        var logins = 0
        /// Sites whose password could not be read.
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

    @ObservationIgnored let passwords: Passwords
    /// Where the file goes. Replaced only by tests, which have no panel.
    @ObservationIgnored var chooseFile: @MainActor (_ name: String, _ kind: UTType) -> URL? = {
        PasswordMoving.askForFile($0, $1)
    }
    @ObservationIgnored var writer = PasswordMoving.files

    /// Each file needs its own yes. Replaced only by tests, which have no person.
    @ObservationIgnored var identify: (_ reason: String) async -> Bool = Passwords.askForTouchID

    /// Notes an unfinished file, for the next start.
    static var files: PrivateFile { PrivateFile(notes: AppFolders.root.appending(path: "unfinished-files.json")) }

    init(_ passwords: Passwords) {
        self.passwords = passwords
        logins = Set(passwords.logins.saved.map(\.id))
    }

    var hasGoodPassword: Bool { password.count >= BitwardenFile.shortestPassword && password == again }
    var canMove: Bool {
        guard state == .choosing else { return false }
        return !logins.isEmpty && (goal == .table || hasGoodPassword)
    }

    func move() async {
        guard canMove else { return }
        (state, problem) = (.working, nil)
        let goal = goal, lock = Secret(password)
        // The list may close while macOS asks.
        let chosen = passwords.logins.saved.filter { logins.contains($0.id) }
        let count = say(chosen.count, "1 password", "\(chosen.count) passwords")
        guard await identify(say("move \(count) to another app")) else { return state = .choosing }
        let day = Date.now.formatted(.iso8601.year().month().day())
        guard
            let file = chooseFile(
                "Selancar \(day).\(goal == .table ? "csv" : "json")", goal == .table ? .commaSeparatedText : .json)
        else { return state = .choosing }

        var done = Done(file: file), found: [FoundLogin] = []
        for login in chosen {
            if let secret = try? await passwords.engine?.password(of: login.id) {
                found.append(FoundLogin(url: login.site, username: login.username, password: secret.value))
            } else {
                done.missing.append(URL(string: login.site)?.siteName ?? login.site)
            }
        }
        done.logins = found.count
        guard done.logins > 0 else {
            return fail(say("None of it could be read. Nothing was written."))
        }
        do {
            try await Self.write(found, goal: goal, lock: lock, to: file, writer)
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
        _ logins: [FoundLogin], goal: Goal, lock: Secret, to file: URL, _ writer: PrivateFile
    ) async throws {
        var data =
            switch goal {
            case .bitwarden: try BitwardenFile.write(logins, password: lock.value)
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
