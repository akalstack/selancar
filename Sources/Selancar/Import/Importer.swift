import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// Brings bookmarks, history and open tabs from another browser, or from a file it saved. Nothing leaves this Mac.
@Observable
final class Importer {
    enum State: Equatable {
        case ready, working
        /// In words, such as "12 bookmarks and 3 open tabs".
        case done(String)
        case problem(String)
    }

    let space: Space
    let store: BrowserStore
    private(set) var state = State.ready
    /// Names of what came, for the small picture of setup.
    private(set) var names: [String] = []
    /// The file it came from, when it also holds passwords. The person can throw it away.
    private(set) var leftover: URL?

    init(space: Space, store: BrowserStore) {
        self.space = space
        self.store = store
    }

    func reset() {
        if state != .working { (state, outcomes, names) = (.ready, [], []) }
    }

    /// How it went with one kind of things.
    enum Outcome: Equatable {
        case waiting, working
        case done(String)
        case problem(String)
        /// Firefox and Zen can lock their passwords with one of their own. The person types it, and tries again.
        case needsPrimary(isWrong: Bool)

        var isFine: Bool { if case .done = self { true } else { false } }
        var isOpen: Bool { self == .waiting || self == .working }
    }
    /// One for each kind that was chosen, in the order they come.
    private(set) var outcomes: [(kind: ImportKind, outcome: Outcome)] = []
    /// After each kind, for the picture of setup.
    @ObservationIgnored var didBring: () -> Void = {}

    /// Sign-ins come before the tabs, so these open signed in.
    private static let order: [ImportKind] = [.bookmarks, .history, .signIns, .passwords, .tabs]

    private func set(_ outcome: Outcome, _ kind: ImportKind) {
        if let place = outcomes.firstIndex(where: { $0.kind == kind }) {
            outcomes[place].outcome = outcome
        } else {
            outcomes.append((kind, outcome))
        }
        if !outcome.isOpen { didBring() }
    }

    /// Only ever after a click of the person. Nothing else starts it, no page, AI, macro or routine.
    /// - Parameters:
    ///   - primary: What was typed as the primary password.
    ///   - again: What came before stays in the list.
    func run(
        _ browser: OtherBrowser, _ profile: OtherBrowser.Profile, _ kinds: Set<ImportKind>, primary: Secret = Secret(""),
        again: Bool = false
    ) async {
        guard state != .working else { return }
        state = .working
        if !again { (outcomes, names) = ([], []) }
        let kinds = Self.order.filter {
            kinds.contains($0)
                && (!$0.isSecret
                    || LaunchOptions.bringsSecrets && !space.isPrivate && space.passwords.isPossible && browser.bringsSecrets)
        }
        for kind in kinds { set(.waiting, kind) }

        // One question of macOS for both.
        var key: ChromiumKey?, isRefused = false
        if let service = browser.keyService, kinds.contains(where: \.isSecret) {
            key = await space.passwords.browserKey(service).map(ChromiumKey.init)
            isRefused = key == nil
        }
        for kind in kinds {
            set(.working, kind)
            if await Self.access(to: browser, for: kind) == .refused {
                set(
                    .problem(say("macOS still keeps the folder closed. You can choose a file from \(browser.name) instead.")),
                    kind)
            } else if kind.isSecret, isRefused {
                set(.problem(say("macOS did not give Selancar the key of \(browser.name).")), kind)
            } else if kind == .signIns {
                set(await signIns(of: browser, profile, key), kind)
            } else if kind == .passwords {
                set(await passwords(of: browser, profile, key, primary), kind)
            } else {
                let (data, _) = await Self.read(browser, profile, [kind], after: ImportCursor())
                set(await take(data, kind), kind)
            }
        }
        finish()
    }

    /// What Selancar says at the end, all in one.
    private func finish() {
        let words = outcomes.compactMap { if case .done(let text) = $0.outcome { text } else { nil } }
        let problems = outcomes.compactMap { if case .problem(let text) = $0.outcome { text } else { nil } }
        if words.isEmpty {
            state = .problem(problems.first ?? say("Nothing was found there."))
        } else {
            state = .done((words + problems.map { String($0.dropLast()) }).joined(separator: ". "))
        }
    }

    private func take(_ data: ImportedData, _ kind: ImportKind) async -> Outcome {
        if let problem = data.problems.first { return .problem(problem) }
        let result = await space.take(data)
        switch kind {
        case .bookmarks:
            guard !data.bookmarks.isEmpty else { return .done(say("No bookmarks there")) }
            add(data.bookmarks.flatMap(\.pages).map(\.displayTitle))
            guard result.bookmarks > 0 else { return .done(say("You already had the bookmarks")) }
            return .done(ImportedData.summary(bookmarks: result.bookmarks, history: 0, tabs: 0))
        case .history:
            guard !data.history.isEmpty else { return .done(say("No history there")) }
            guard result.history > 0 else { return .done(say("You already had the history")) }
            return .done(ImportedData.summary(bookmarks: 0, history: result.history, tabs: 0))
        default:
            guard !data.tabs.isEmpty else { return .done(say("No open tabs there")) }
            let apps = data.tabs.filter(\.isApp).map(\.title), count = store.add(data)
            add((apps.isEmpty ? data.tabs.map(\.title) : apps), first: true)
            guard count > 0 else { return .done(say("You already had the tabs")) }
            // Arc and Zen have other words for the same things.
            let words =
                apps.isEmpty
                ? nil
                : data.groups.isEmpty ? say("Favorites are Apps here") : say("Favorites are Apps here, and spaces are groups")
            let text = ImportedData.summary(bookmarks: 0, history: 0, tabs: count)
            return .done([text, words].compactMap(\.self).joined(separator: ". "))
        }
    }

    private func add(_ titles: [String], first: Bool = false) {
        let titles = titles.filter { !$0.isEmpty }
        names = Array((first ? titles + names : names + titles).prefix(4))
    }

    private func passwords(
        of browser: OtherBrowser, _ profile: OtherBrowser.Profile, _ key: ChromiumKey?, _ primary: Secret
    ) async -> Outcome {
        do {
            let found = try await Self.passwords(of: browser, profile, key, primary)
            guard !found.logins.isEmpty || found.failed > 0 else { return .done(say("No passwords there")) }
            return await take(
                found.logins, failed: found.failed,
                from: browser == .chrome ? profile.id : "\(browser.id)/\(profile.id)")
        } catch FirefoxPasswords.Problem.needsPrimaryPassword {
            return .needsPrimary(isWrong: !primary.value.isEmpty)
        } catch {
            return .problem(say("The passwords could not be read."))
        }
    }

    private func take(_ logins: [FoundLogin], failed: Int, from memory: String?) async -> Outcome {
        await space.passwords.take(logins, failed: failed, from: memory)
        switch space.passwords.importing {
        case .done(let text):
            return .done(
                space.passwords.conflicts.isEmpty ? text : "\(text). \(say("Settings > Passwords asks which ones to keep"))")
        case .problem(let text): return .problem(text)
        case .idle, .working: return .problem(say("The passwords could not be read."))
        }
    }

    private func signIns(of browser: OtherBrowser, _ profile: OtherBrowser.Profile, _ key: ChromiumKey?) async -> Outcome {
        guard let engine = space.engine.passwords else { return .problem(say("The sign-ins could not be read.")) }
        do {
            let (found, list) = try await Self.signIns(of: browser, profile, key)
            guard !found.cookies.isEmpty || !found.bound.isEmpty else {
                return found.failed > 0 ? .problem(say("The sign-ins could not be opened.")) : .done(say("No sign-ins there"))
            }
            let brought = try await engine.importCookies(list) { $0(found.values.bytes) }
            let count = brought.sites.count
            var words = [
                count > 0
                    ? say(count, "Signed in to 1 site", "Signed in to \(count) sites")
                    : brought.kept.isEmpty ? say("No sign-ins there") : say("Sites with a sign-in here keep it")
            ]
            let again = found.needsAgain.filter { !brought.kept.contains($0) }
            if !again.isEmpty { words.append(say("Sign in again: \(again.prefix(6).joined(separator: ", "))")) }
            if brought.left > 0 { words.append(say("Only the sites used last found room")) }
            if found.failed + brought.failed > 0 { words.append(say("Some could not be opened")) }
            return .done(words.joined(separator: ". "))
        } catch FoundSignIns.Problem.tooNew {
            return .problem(say("\(browser.name) is newer than Selancar knows, so its sign-ins stay there."))
        } catch {
            // Never the error itself. It could have more in it than a person should find in a window.
            return .problem(say("The sign-ins could not be read."))
        }
    }

    // MARK: A file

    func run(_ file: URL, bringsPasswords: Bool = false) async {
        guard state != .working else { return }
        state = .working
        (outcomes, names) = ([], [])
        let logins = bringsPasswords ? await Self.passwords(in: file) : []
        switch await Self.read(file) {
        case .success(let data):
            if !data.bookmarks.isEmpty {
                var part = ImportedData()
                part.bookmarks = data.bookmarks
                set(await take(part, .bookmarks), .bookmarks)
            }
            if !data.history.isEmpty {
                var part = ImportedData()
                part.history = data.history
                set(await take(part, .history), .history)
            }
        case .failure(.passwords) where logins.isEmpty:
            return state = .problem(say("This file holds passwords. Settings > Passwords can import it."))
        case .failure(.notKnown) where logins.isEmpty:
            return state = .problem(say("There are no bookmarks or history in this file."))
        case .failure: break
        }
        if !logins.isEmpty { set(await take(logins, failed: 0, from: nil), .passwords) }
        finish()
        if await Self.holdsPasswords(file) { leftover = file }
    }

    /// To the Trash, so a mistake can be taken back.
    func throwAway() {
        guard let file = leftover else { return }
        NSWorkspace.shared.recycle([file]) { _, error in
            Task { @MainActor in if error == nil { self.leftover = nil } }
        }
    }

    // MARK: Reading, away from the window

    @concurrent static func profiles(of browser: OtherBrowser) async -> [OtherBrowser.Profile] {
        await browser.profiles(in: AppFolders.otherBrowsers)
    }

    @concurrent static func access(to browser: OtherBrowser, for kind: ImportKind? = nil) async -> OtherBrowser.Access {
        await browser.access(in: AppFolders.otherBrowsers, for: kind)
    }

    @concurrent static func read(
        _ browser: OtherBrowser, _ profile: OtherBrowser.Profile, _ kinds: Set<ImportKind>, after cursor: ImportCursor
    ) async -> (ImportedData, ImportCursor) {
        var cursor = cursor
        let data = await browser.read(profile, kinds, after: &cursor, in: AppFolders.otherBrowsers)
        return (data, cursor)
    }

    @concurrent private static func passwords(
        of browser: OtherBrowser, _ profile: OtherBrowser.Profile, _ key: ChromiumKey?, _ primary: Secret
    ) async throws -> (logins: [FoundLogin], failed: Int) {
        try await browser.passwords(of: profile, key: key, primary: primary.value, in: AppFolders.otherBrowsers)
    }

    @concurrent private static func signIns(
        of browser: OtherBrowser, _ profile: OtherBrowser.Profile, _ key: ChromiumKey?
    ) async throws -> (FoundSignIns, Data) {
        let found = try await browser.signIns(of: profile, key: key, in: AppFolders.otherBrowsers)
        return (found, found.list)
    }

    @concurrent private static func passwords(in file: URL) async -> [FoundLogin] { ExportedFiles.passwords(in: file) }

    @concurrent private static func holdsPasswords(_ file: URL) async -> Bool { ExportedFiles.holdsPasswords(file) }

    @concurrent private static func read(_ file: URL) async -> Result<ImportedData, ExportedFiles.Problem> {
        do { return .success(try ExportedFiles.read(file)) } catch {
            return .failure(error as? ExportedFiles.Problem ?? .notKnown)
        }
    }
}

extension Space {
    /// Only what is new counts.
    func take(_ data: ImportedData) async -> (bookmarks: Int, history: Int) {
        let before = library.bookmarks.pages.count
        if !data.bookmarks.isEmpty { library.shelf.change { _ = $0.merge(data.bookmarks) } }
        let history = data.history.isEmpty ? 0 : await library.add(data.history)
        await icons.add(data.icons)
        return (library.bookmarks.pages.count - before, history)
    }
}

/// A browser to import from. macOS says which ones are installed.
struct InstalledBrowser: Identifiable, Equatable {
    let source: OtherBrowser
    let name: String
    let icon: NSImage
    var id: String { source.id }

    /// How to get a file out of it, for when its data cannot be read.
    var steps: [String] {
        switch id {
        case "com.apple.Safari":
            [
                say("In Safari, choose File > Export Browsing Data to File."), say("Choose what to bring, and save the file."),
                say("Drop the file here, or choose it."),
            ]
        case "org.mozilla.firefox", "app.zen-browser.zen":
            [
                say("In \(name), open Manage Bookmarks, then Import and Backup."),
                say("Choose Export Bookmarks to HTML, and save the file."), say("Drop the file here, or choose it."),
            ]
        default:
            [
                say("In \(name), open the page with your bookmarks."), say("Export them as an HTML file, and save it."),
                say("Drop the file here, or choose it."),
            ]
        }
    }

    /// The default browser comes first.
    static func all() -> [InstalledBrowser] {
        let workspace = NSWorkspace.shared
        if LaunchOptions.browsersFolder != nil {
            return OtherBrowser.all.filter { !$0.profiles(in: AppFolders.otherBrowsers).isEmpty }.map { browser in
                let app = workspace.urlForApplication(withBundleIdentifier: browser.id)
                let icon = app.map { workspace.icon(forFile: $0.path) } ?? NSImage(named: NSImage.networkName) ?? NSImage()
                return InstalledBrowser(source: browser, name: browser.name, icon: icon)
            }
        }
        let usual = workspace.urlForApplication(toOpen: URL(string: "https://example.com")!)
        let found = OtherBrowser.all.compactMap { browser in
            workspace.urlForApplication(withBundleIdentifier: browser.id).map { (browser, $0) }
        }
        return (found.filter { $0.1 == usual } + found.filter { $0.1 != usual }).map { browser, url in
            let name = FileManager.default.displayName(atPath: url.path)
            return InstalledBrowser(
                source: browser, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name,
                icon: workspace.icon(forFile: url.path))
        }
    }
}
