import AppKit
import LocalAuthentication
import SelancarCore
import SelancarEngine

/// The passwords of one profile: who keeps them, what is saved, and bringing them from elsewhere. Private windows use the
/// ones of their profile and never save any.
///
/// Nothing here is ever given to AI. `SettingsCatalog` only says where the page is.
@Observable
final class Passwords {
    /// Kept with the profile. Never a password, and not where one belongs either.
    nonisolated struct Choices: Codable, Equatable, Sendable {
        var place = PasswordPlace.selancar
        /// The profile of Chrome they came from, for Import Again.
        var chromeProfile: String?
        var lastImport: Date?
        /// Extensions the person was asked about.
        var askedAbout: [String] = []
    }

    private(set) var choices = Choices()
    private(set) var logins = SavedLogins()
    /// The list is only shown after Touch ID or the password of the Mac.
    private(set) var isUnlocked = false
    private(set) var importing = Importing.idle

    enum Importing: Equatable {
        case idle, working
        case done(String)
        case problem(String)
    }

    /// Saved here with another password than where they came from.
    struct Conflict: Identifiable, Equatable {
        let id: Int
        let site: String
        let username: String
    }
    private(set) var conflicts: [Conflict] = []
    @ObservationIgnored private var differing: [FoundLogin] = []
    /// The exported file, readable by everyone who finds it.
    private(set) var leftover: URL?

    @ObservationIgnored let engine: (any PasswordEngine)?
    @ObservationIgnored private var privateEngines: [Weak] = []
    private struct Weak { weak var engine: (any PasswordEngine)? }
    @ObservationIgnored let file: SavedFile<Choices>
    @ObservationIgnored private var isChanged = false

    /// Asks who is there. Replaced only by tests and the engine check, which have no person.
    @ObservationIgnored var identify: () async -> Bool = Passwords.askForTouchID
    /// The key of Chrome from the Keychain. Nil when the person said no.
    @ObservationIgnored var chromeKey: @concurrent @Sendable () async -> Data? = Passwords.askKeychain
    @ObservationIgnored private var lock: Task<Void, Never>?

    let apple: ApplePasswords

    init(engine: (any PasswordEngine)?, file: URL?, apple: ApplePasswords = .shared) {
        self.engine = engine
        self.apple = apple
        self.file = SavedFile(file)
        engine?.passwordsChanged = { [weak self] in Task { await self?.refresh() } }
        Task {
            if let saved = await self.file.load(), !isChanged { choices = saved }
            tellEngines()
        }
    }

    var isPossible: Bool { engine != nil }
    var place: PasswordPlace { isPossible ? choices.place : .off }

    func detail(of place: PasswordPlace) -> String {
        guard place == .apple, apple.state == .notAvailable else { return place.detail }
        return "Not available yet. Apple decides which browsers may use it, and Selancar is not on its list"
    }

    /// The one that is chosen can always be left, and Apple's comes back by itself once it works.
    func canChoose(_ place: PasswordPlace) -> Bool {
        place != .apple || self.place == .apple || apple.state == .locked || apple.state == .ready
    }

    func add(_ privateEngine: (any PasswordEngine)?) {
        privateEngines.removeAll { $0.engine == nil }
        privateEngines.append(Weak(engine: privateEngine))
        privateEngine?.setPasswordPlace(place)
    }

    /// Nothing is deleted by this. What was saved can still be looked up, and works again when it is turned back on.
    func choose(_ place: PasswordPlace) {
        guard place != choices.place else { return }
        change { $0.place = place }
        if place != .apple { apple.cancelPairing() }
        tellEngines()
        Task { await refresh() }
    }

    /// Whether to ask if this extension should keep them instead. Only once, and not when it is settled already.
    func offersToLeave(to id: String) -> Bool {
        guard isPossible, place != .off, takenBy == nil, !choices.askedAbout.contains(id) else { return false }
        change { $0.askedAbout.append(id) }
        return true
    }

    func change(_ body: (inout Choices) -> Void) {
        isChanged = true
        body(&choices)
        file.save(choices)
    }

    private func tellEngines() {
        engine?.setPasswordPlace(place)
        for item in privateEngines { item.engine?.setPasswordPlace(place) }
    }

    // MARK: Looking them up

    /// Who turned them off, such as an extension. Known without unlocking.
    private(set) var takenBy: String?

    func refresh() async {
        guard let engine, let found = try? await engine.savedLogins() else { return }
        takenBy = found.takenBy
        logins = isUnlocked ? found : SavedLogins()
    }

    func unlock() async {
        guard !isUnlocked, await identify() else { return }
        isUnlocked = true
        stayUnlocked()
        await refresh()
    }

    func lockAgain() {
        lock?.cancel()
        isUnlocked = false
        logins = SavedLogins()
        conflicts = []
        differing = []
    }

    /// Someone who walks away leaves nothing open.
    private func stayUnlocked() {
        lock?.cancel()
        lock = Task {
            try? await Task.sleep(for: .seconds(300))
            if !Task.isCancelled { lockAgain() }
        }
    }

    func password(of login: SavedLogin) async -> Secret? {
        guard isUnlocked, let engine else { return nil }
        stayUnlocked()
        return try? await engine.password(of: login.id)
    }

    /// Clipboard managers leave it out, and it is gone after a while.
    func copy(_ login: SavedLogin) async {
        guard let password = await password(of: login) else { return }
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(password.value, forType: .string)
        board.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        let count = board.changeCount
        Task {
            try? await Task.sleep(for: .seconds(60))
            if board.changeCount == count { board.clearContents() }
        }
    }

    /// - Returns: What went wrong.
    func save(_ login: NewLogin, replacing old: SavedLogin?) async -> String? {
        guard isUnlocked, let engine else { return "Unlock the passwords first." }
        stayUnlocked()
        do {
            try await engine.saveLogin(login, replacing: old?.id)
            await refresh()
            return nil
        } catch { return error.reason }
    }

    func delete(_ login: SavedLogin) {
        guard isUnlocked else { return }
        logins.saved.removeAll { $0.id == login.id }
        engine?.deleteLogin(login.id)
    }

    func askAgain(at site: String) {
        guard isUnlocked else { return }
        logins.never.removeAll { $0 == site }
        engine?.forgetNever(site)
    }

    // MARK: Bringing them

    func importFile(_ url: URL) async {
        guard importing != .working else { return }
        importing = .working
        leftover = nil
        guard let found = try? await Self.read(url) else {
            return importing = .problem("There are no passwords in this file.")
        }
        await take(found, failed: 0)
        if case .done = importing { leftover = url }
    }

    /// Asks macOS for the key of Chrome, and macOS asks the person. Only ever after a click.
    func importChrome(_ profile: OtherBrowser.Profile) async {
        guard importing != .working else { return }
        importing = .working
        guard let key = await chromeKey() else {
            return importing = .problem("macOS did not give Selancar the key of Chrome. Nothing was read.")
        }
        let folder = OtherBrowser.chrome.folder(of: profile, in: AppFolders.otherBrowsers)
        guard let (found, failed) = try? await Self.read(folder, key) else {
            return importing = .problem("Chrome's passwords could not be read.")
        }
        await take(found, failed: failed)
        if case .done = importing { change { $0.chromeProfile = profile.id } }
    }

    private func take(_ found: [FoundLogin], failed: Int) async {
        guard let engine else { return importing = .idle }
        guard !found.isEmpty else {
            return importing = .problem(
                failed == 0 ? "There are no passwords there." : "Chrome's passwords could not be opened.")
        }
        do {
            let result = try await engine.importLogins(found.map(NewLogin.init), replaces: false)
            differing = result.changed.compactMap { found.indices.contains($0) ? found[$0] : nil }
            conflicts = differing.enumerated().map {
                Conflict(id: $0.offset, site: URL(string: $0.element.url)?.siteName ?? "", username: $0.element.username)
            }
            change { $0.lastImport = .now }
            importing = .done(Self.summary(result, failed: failed))
            await refresh()
        } catch { importing = .problem(error.reason) }
    }

    /// The ones that differ: keep what is here, or take what came.
    func settle(_ conflict: Conflict, takesNew: Bool) async {
        guard let index = conflicts.firstIndex(of: conflict) else { return }
        conflicts.remove(at: index)
        if takesNew { _ = try? await engine?.importLogins([NewLogin(differing[conflict.id])], replaces: true) }
        if conflicts.isEmpty { differing = [] }
    }

    func settleAll(takesNew: Bool) async {
        let rest = conflicts.map { NewLogin(differing[$0.id]) }
        conflicts = []
        differing = []
        if takesNew { _ = try? await engine?.importLogins(rest, replaces: true) }
    }

    static func summary(_ result: ImportedLogins, failed: Int) -> String {
        func count(_ number: Int, _ one: String, _ more: String) -> String? {
            number == 0 ? nil : "\(number) \(number == 1 ? one : more)"
        }
        let parts = [
            count(result.added, "password added", "passwords added"), count(result.same, "already here", "already here"),
            count(result.changed.count, "is different here", "are different here"),
            count(result.unusable + failed, "could not be used", "could not be used"),
        ].compactMap { $0 }
        return parts.isEmpty ? "Nothing new" : parts.joined(separator: ", ")
    }

    /// To the Trash, so a mistake can be taken back.
    func throwAway() {
        guard let file = leftover else { return }
        NSWorkspace.shared.recycle([file]) { _, error in
            Task { @MainActor in if error == nil { self.leftover = nil } }
        }
    }
    func keepFile() { leftover = nil }

    @concurrent private static func read(_ file: URL) async throws -> [FoundLogin] { try PasswordFile.read(file) }

    @concurrent private static func read(_ folder: URL, _ key: Data) async throws -> ([FoundLogin], Int) {
        try ChromePasswords(secret: key).read(folder)
    }

    // MARK: Asking macOS

    private static func askForTouchID() async -> Bool {
        let context = LAContext()
        // Touch ID, an Apple Watch, or the password of the Mac.
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "show your passwords")) ?? false
    }

    @concurrent private static func askKeychain() async -> Data? {
        // With made-up browsers there is nothing to ask for.
        if await LaunchOptions.browsersFolder != nil { return Data("made-up".utf8) }
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: ChromePasswords.service,
            kSecAttrAccount: ChromePasswords.account, kSecReturnData: true,
        ]
        var found: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess ? found as? Data : nil
    }
}

extension NewLogin {
    init(_ found: FoundLogin) {
        self.init(url: found.url, username: found.username, password: Secret(found.password), note: found.note)
    }
}
