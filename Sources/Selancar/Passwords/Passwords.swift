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
        /// What Import Again knows of each of them. Optional, because older files do not have it.
        var imports: [String: ImportMemory]?
        /// Extensions the person was asked about.
        var askedAbout: [String] = []
        /// Each time Selancar signed in for AI, the newest first. Optional, because older files do not have it.
        var uses: [SignInUse]?
        /// Sites the person opened in spite of a warning, and when.
        var warned: [String: Date]?
    }

    /// What the person allowed for AI.
    let forAI: SignInForAI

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
    /// The profile they came from. Nil for a file.
    @ObservationIgnored private var differingFrom: String?
    /// The exported file, readable by everyone who finds it.
    private(set) var leftover: URL?

    @ObservationIgnored let engine: (any PasswordEngine)?
    @ObservationIgnored private var privateEngines: [Weak] = []
    private struct Weak { weak var engine: (any PasswordEngine)? }
    @ObservationIgnored let file: SavedFile<Choices>
    @ObservationIgnored private var isChanged = false

    /// Asks who is there. Replaced only by tests and the engine check, which have no person.
    @ObservationIgnored var identify: () async -> Bool = { await askForTouchID(say("show your passwords")) }
    /// The key of another browser from the Keychain, by its name there. Nil when the person said no.
    @ObservationIgnored var browserKey: @concurrent @Sendable (_ service: String) async -> Data? = Passwords.askKeychain
    @ObservationIgnored private var lock: Task<Void, Never>?

    let apple: ApplePasswords

    init(
        engine: (any PasswordEngine)?, file: URL?, apple: ApplePasswords = .shared, forAI: SignInForAI = SignInForAI()
    ) {
        self.forAI = forAI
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
        return say("Not available yet. Apple decides which browsers may use it, and Selancar is not on its list")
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

    func used(_ use: SignInUse) { change { $0.uses = Array(([use] + ($0.uses ?? [])).prefix(100)) } }

    func forgetUses() { change { $0.uses = nil } }

    /// The engine lets such a site through for a week. Selancar signs in nowhere there for a little longer.
    func opened(inSpiteOfWarning url: URL?, at date: Date = .now) {
        guard let host = url?.host()?.lowercased() else { return }
        change {
            $0.warned = ($0.warned ?? [:]).filter { date.timeIntervalSince($0.value) < 9 * 86_400 }.merging([host: date]) { $1 }
        }
    }

    func wasWarned(_ url: URL, at date: Date = .now) -> Bool {
        guard let host = url.host()?.lowercased(), let last = choices.warned?[host] else { return false }
        return date.timeIntervalSince(last) < 9 * 86_400
    }

    private func tellEngines() {
        engine?.setPasswordPlace(place)
        for item in privateEngines { item.engine?.setPasswordPlace(place) }
    }

    /// What the choice means now. An extension that stopped the saving is always named.
    var note: String {
        var parts: [String] = []
        if place == .apple, apple.state == .notAvailable {
            parts.append(
                say(
                    "Selancar neither saves nor fills in until Apple allows it. It then works by itself. Until then you can use Selancar’s own passwords, or Apple’s iCloud Passwords extension from the Chrome Web Store."
                ))
        } else if place == .off {
            parts.append(
                say(
                    "Selancar neither offers nor saves passwords. The ones it saved before stay, can be looked up here, and work again when you turn it back on."
                ))
        } else if takenBy == nil {
            parts.append(
                say(
                    "Only this place asks to save and fills in. Passwords that were saved before stay, and can be looked up here."
                ))
        }
        if let takenBy {
            parts.append(say("\(takenBy.isEmpty ? say("An extension") : takenBy) keeps your passwords and has turned this off."))
        }
        return parts.joined(separator: " ")
    }

    // MARK: Looking them up

    /// Who turned them off, such as an extension. Known without unlocking.
    private(set) var takenBy: String?

    func refresh() async {
        guard let engine, let found = try? await engine.savedLogins() else { return }
        takenBy = found.takenBy
        logins = isUnlocked ? found : SavedLogins()
        await readPasskeys()
    }

    // MARK: Passkeys

    /// What the engine keeps on this Mac. Read only while the list is open.
    private(set) var passkeys: [Passkey] = []
    private var keeper: (any PasskeyEngine)? { engine as? any PasskeyEngine }

    private func readPasskeys() async {
        guard isUnlocked, let found = try? await keeper?.savedPasskeys() else { return }
        // It may have been locked meanwhile.
        if isUnlocked { passkeys = found.passkeys }
    }

    /// - Returns: How many go with the profile. Nil when the Keychain did not say.
    func countPasskeys() async -> Int? {
        guard let keeper else { return 0 }
        return try? await keeper.savedPasskeys().count
    }

    func rename(_ passkey: Passkey, to name: String) async -> Bool {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard isUnlocked, !name.isEmpty, let keeper else { return false }
        stayUnlocked()
        guard (try? await keeper.renamePasskey(passkey.id, to: name)) != nil else { return false }
        if let index = passkeys.firstIndex(where: { $0.id == passkey.id }) { passkeys[index].name = name }
        return true
    }

    func delete(_ passkey: Passkey) async -> Bool {
        guard isUnlocked, let keeper else { return false }
        stayUnlocked()
        guard (try? await keeper.deletePasskey(passkey.id)) != nil else { return false }
        passkeys.removeAll { $0.id == passkey.id }
        return true
    }

    /// With the whole profile.
    func deletePasskeys() async -> Bool {
        guard let keeper else { return true }
        guard (try? await keeper.deletePasskeys()) != nil else { return false }
        passkeys = []
        return true
    }

    // MARK: Unlocking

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
        passkeys = []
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
    /// - Returns: Whether it is there now.
    func copy(_ login: SavedLogin) async -> Bool {
        guard let password = await password(of: login), Clipboard.take(password.value) else { return false }
        let board = Clipboard.board
        board.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        let count = board.changeCount
        Task {
            try? await Task.sleep(for: .seconds(60))
            if board.changeCount == count { board.clearContents() }
        }
        return true
    }

    /// - Returns: What went wrong.
    func save(_ login: NewLogin, replacing old: SavedLogin?) async -> String? {
        guard isUnlocked, let engine else { return say("Unlock the passwords first.") }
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
            return importing = .problem(say("There are no passwords in this file."))
        }
        await take(found, failed: 0, from: nil)
        if case .done = importing { leftover = url }
    }

    static func short(_ names: [String]) -> [String] {
        names.count <= 6 ? names : Array(names.prefix(5)) + [say("\(names.count - 5) more")]
    }

    /// - Parameter profile: Of the other browser, to know the next time what changed on which side. Nil for a file, which says nothing
    ///   about that, so whatever differs is asked.
    func take(_ found: [FoundLogin], failed: Int, from profile: String?) async {
        guard let engine else { return importing = .idle }
        guard !found.isEmpty else {
            return importing = .problem(
                failed == 0 ? say("There are no passwords there.") : say("These passwords could not be opened."))
        }
        do {
            var memory = profile.flatMap { choices.imports?[$0] } ?? ImportMemory()
            let new = found.map { login in
                var new = NewLogin(login)
                new.addsWhenMissing = memory.bringsBack(login)
                return new
            }
            let result = try await engine.importLogins(new, replaces: false)
            var asked: [FoundLogin] = [], theirs: [FoundLogin] = [], kept = 0
            for (place, index) in result.changed.enumerated() where found.indices.contains(index) {
                let seconds = result.changedAt.flatMap { $0.indices.contains(place) ? $0[place] : nil } ?? 0
                let changedHere = seconds > 0 ? Date(timeIntervalSince1970: seconds) : nil
                switch memory.choice(for: found[index], changedHere: changedHere) {
                case .takeTheirs: theirs.append(found[index])
                case .keepMine: kept += 1
                case .ask: asked.append(found[index])
                }
            }
            if !theirs.isEmpty { _ = try await engine.importLogins(theirs.map(NewLogin.init), replaces: true) }
            if let profile {
                let open = Set(result.changed + (result.missing ?? []))
                memory.match(found.indices.filter { !open.contains($0) }.map { found[$0] } + theirs, at: .now)
                for login in asked { memory.forget(login) }
                memory.finish(at: .now)
                remember(memory, of: profile)
            }
            differing = asked
            differingFrom = profile
            conflicts = differing.enumerated().map {
                Conflict(id: $0.offset, site: URL(string: $0.element.url)?.siteName ?? "", username: $0.element.username)
            }
            importing = .done(
                Self.summary(
                    result, failed: failed, asked: asked.count, updated: theirs.count,
                    kept: kept + (result.missing?.count ?? 0)))
            await refresh()
        } catch { importing = .problem(error.reason) }
    }

    /// The ones that differ: keep what is here, or take what came.
    func settle(_ conflict: Conflict, takesNew: Bool) async {
        guard let index = conflicts.firstIndex(of: conflict) else { return }
        conflicts.remove(at: index)
        let login = differing[conflict.id]
        if conflicts.isEmpty { differing = [] }
        await settle([login], takesNew: takesNew)
    }

    func settleAll(takesNew: Bool) async {
        let rest = conflicts.map { differing[$0.id] }
        conflicts = []
        differing = []
        await settle(rest, takesNew: takesNew)
    }

    private func settle(_ logins: [FoundLogin], takesNew: Bool) async {
        let profile = differingFrom
        if takesNew {
            // Not remembered when it fails, so the next time asks again.
            guard let engine, (try? await engine.importLogins(logins.map(NewLogin.init), replaces: true)) != nil else { return }
        }
        guard let profile, var memory = choices.imports?[profile] else { return }
        if takesNew { memory.match(logins, at: .now) } else { for login in logins { memory.keepApart(login) } }
        remember(memory, of: profile)
    }

    private func remember(_ memory: ImportMemory, of profile: String) {
        change { $0.imports = ($0.imports ?? [:]).merging([profile: memory]) { $1 } }
    }

    static func summary(_ result: ImportedLogins, failed: Int, asked: Int, updated: Int = 0, kept: Int = 0) -> String {
        let (added, same, unusable) = (result.added, result.same, result.unusable + failed)
        let parts = [
            added == 0 ? nil : say(added, "1 password added", "\(added) passwords added"),
            updated == 0 ? nil : say(updated, "1 updated", "\(updated) updated"),
            same == 0 ? nil : say(same, "1 already here", "\(same) already here"),
            kept == 0 ? nil : say(kept, "1 left as you changed it here", "\(kept) left as you changed them here"),
            asked == 0 ? nil : say(asked, "1 is different here", "\(asked) are different here"),
            unusable == 0 ? nil : say(unusable, "1 could not be used", "\(unusable) could not be used"),
        ].compactMap { $0 }
        return parts.isEmpty ? say("Nothing new") : parts.joined(separator: ", ")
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

    // MARK: Asking macOS

    static func askForTouchID(_ reason: String) async -> Bool {
        let context = LAContext()
        // Touch ID, an Apple Watch, or the password of the Mac.
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason))
            ?? false
    }

    @concurrent private static func askKeychain(_ service: String) async -> Data? {
        // With made-up browsers there is nothing to ask for.
        if await LaunchOptions.browsersFolder != nil { return Data("made-up".utf8) }
        // Without the person's own data, none of their keys is needed either.
        guard await LaunchOptions.bringsSecrets, await !AppFolders.isApart else { return nil }
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecReturnData: true,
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
