import Foundation
import LocalAuthentication
import SelancarCore
import SelancarEngine

/// The passkeys that Selancar keeps for one profile. Private windows use them, and make none.
///
/// Nothing here is ever given to AI, macros, routines, skills, extensions or other apps, and nothing of it is logged. The person
/// says yes to each thing alone, with Touch ID or the password of the Mac.
@Observable
final class PasskeyVault: PasskeyKeeper {
    /// The newest first. Only read when somebody needs them.
    private(set) var passkeys: [Passkey] = []

    /// Asks who is there, in a new way each time. Nil for no. `opens` when a key is needed, which macOS then gives out for this yes.
    /// Replaced only by tests and the engine check, which have no person.
    @ObservationIgnored var identify: (_ person: LAContext, _ reason: String, _ opens: Bool) async -> Bool = PasskeyVault
        .askForTouchID

    @ObservationIgnored private let storage: (any PasskeyStorage)?
    /// Whether the place may be opened.
    @ObservationIgnored private let isFine: @concurrent @Sendable () async -> Bool
    @ObservationIgnored private var reading: Task<Bool, Never>?
    /// The profile goes.
    @ObservationIgnored private var isClosing = false

    /// The one question that macOS shows. There is only one in the whole app, so nobody answers another one by mistake.
    private static var open: Open?
    private struct Open { let id: UInt64?, person: LAContext }
    /// Questions whose page went before they were asked.
    private static var gone: [UInt64] = []

    init(storage: (any PasskeyStorage)? = PasskeysInMemory(), isFine: @escaping @concurrent @Sendable () async -> Bool = { true })
    {
        (self.storage, self.isFine) = (storage, isFine)
    }

    /// Tests and scripts never touch the Keychain.
    static func of(_ profile: Profile, folder: URL?) -> PasskeyVault {
        guard folder != nil, !AppFolders.isApart else { return PasskeyVault() }
        return PasskeyVault(storage: place(of: profile.id)) { OwnSignature.isWhole }
    }

    private static func place(of profile: Profile.ID) -> (any PasskeyStorage)? {
        KeychainKeys.promisedGroup("passkeys").map { KeychainPasskeys(group: $0, profile: profile) }
    }

    // MARK: What there is

    var hasPlace: Bool { storage != nil }

    /// - Returns: False when the place cannot be opened.
    @discardableResult
    func read() async -> Bool {
        if let reading, await reading.value { return true }
        let task = Task { [storage, isFine] in
            guard let storage, await isFine(), let found = await Self.away({ storage.all() }) else { return false }
            passkeys = found.sorted(by: Passkey.areInOrder)
            return true
        }
        reading = task
        return await task.value
    }

    @concurrent private static func away<Value: Sendable>(_ body: @Sendable () -> Value) async -> Value { body() }

    // MARK: For a page

    func answer(_ question: PasskeyQuestion, id: UInt64, isPrivate: Bool) async -> PasskeyAnswer {
        guard storage != nil, await read(), !Self.wentAlready(id) else { return PasskeyAnswer(problem: .failed) }
        switch question.kind {
        case .look: return PasskeyAnswer(found: look(question))
        case .make: return isPrivate ? PasskeyAnswer(problem: .no) : await make(question, id: id)
        case .use: return await use(question, id: id, isPrivate: isPrivate)
        }
    }

    func ended(_ id: UInt64) {
        if let open = Self.open, open.id == id { return open.person.invalidate() }
        Self.gone = Self.gone.suffix(50) + [id]
    }

    private static func wentAlready(_ id: UInt64) -> Bool {
        guard let index = gone.firstIndex(of: id) else { return false }
        gone.remove(at: index)
        return true
    }

    private func look(_ question: PasskeyQuestion) -> [PasskeyAnswer.Found] {
        passkeys.filter { passkey in
            passkey.site == question.site && (question.hasList != true || question.ids?.contains(passkey.id) == true)
        }
        .map {
            PasskeyAnswer.Found(id: $0.id, user: $0.user, name: $0.label, display: $0.display, detail: Self.day(of: $0))
        }
    }

    static func day(of passkey: Passkey) -> String {
        say("Made \(passkey.made.formatted(date: .abbreviated, time: .omitted))")
    }

    private func make(_ question: PasskeyQuestion, id: UInt64) async -> PasskeyAnswer {
        guard let storage, let user = question.user, (1...64).contains(user.count), Passkey.canBeSite(question.site) else {
            return PasskeyAnswer(problem: .failed)
        }
        // The person has clicked already, so a page cannot find out in silence who has an account.
        if passkeys.contains(where: { $0.site == question.site && question.excluded?.contains($0.id) == true }) {
            return PasskeyAnswer(problem: .excluded)
        }
        guard let person = await ask(say("make a passkey for \(question.site)"), id: id) else {
            return PasskeyAnswer(problem: .no)
        }
        person.invalidate()
        guard !isClosing else { return PasskeyAnswer(problem: .no) }
        let key = PasskeyKey(site: question.site, user: user)
        let passkey = Passkey(
            id: key.id, site: key.site, user: user, name: String((question.name ?? "").prefix(200)),
            display: String((question.display ?? "").prefix(200)), made: .now)
        guard let publicKey = try? key.publicKey(), await Self.away({ storage.add(passkey, key) }) else {
            return PasskeyAnswer(problem: .failed)
        }
        put(passkey)
        var answer = PasskeyAnswer()
        (answer.id, answer.key) = (key.id, publicKey)
        return answer
    }

    private func use(_ question: PasskeyQuestion, id: UInt64, isPrivate: Bool) async -> PasskeyAnswer {
        guard let storage, let hash = question.hash,
            passkeys.contains(where: { $0.id == question.id && $0.site == question.site })
        else { return PasskeyAnswer(problem: .failed) }
        guard let person = await ask(say("sign in to \(question.site)"), id: id, opens: true) else {
            return PasskeyAnswer(problem: .no)
        }
        defer { person.invalidate() }
        // As it is now: it could have been deleted while macOS asked.
        guard var passkey = passkeys.first(where: { $0.id == question.id && $0.site == question.site }),
            let key = await Self.away({ [id = passkey.id, yes = PersonsYes(context: person)] in storage.key(of: id, yes) }),
            key.belongs(to: passkey)
        else { return PasskeyAnswer(problem: .failed) }
        guard let signed = try? key.sign(hash: hash) else { return PasskeyAnswer(problem: .failed) }
        if !isPrivate {
            passkey.used = .now
            if await Self.away({ [passkey] in storage.update(passkey) }) { put(passkey) }
        }
        var answer = PasskeyAnswer()
        (answer.data, answer.signature, answer.id) = (signed.data, signed.signature, passkey.id)
        (answer.user, answer.name, answer.display) = (passkey.user, passkey.name, passkey.display)
        return answer
    }

    private func put(_ passkey: Passkey) {
        passkeys = (passkeys.filter { $0.id != passkey.id } + [passkey]).sorted(by: Passkey.areInOrder)
    }

    // MARK: Asking

    /// - Returns: The yes, which opens keys only for this one thing. Nil for no, and while another question is open.
    func ask(_ reason: String, id: UInt64? = nil, opens: Bool = false) async -> LAContext? {
        guard Self.open == nil else { return nil }
        let person = LAContext()
        Self.open = Open(id: id, person: person)
        defer { Self.open = nil }
        guard await identify(person, reason, opens) else { return nil }
        // The page can have gone in the last moment.
        if let id, Self.wentAlready(id) { return nil }
        return person
    }

    private static func askForTouchID(_ person: LAContext, _ reason: String, _ opens: Bool) async -> Bool {
        if opens {
            guard let rule = KeychainPasskeys.rule else { return false }
            return (try? await person.evaluateAccessControl(rule, operation: .useItem, localizedReason: reason)) ?? false
        }
        return (try? await person.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    // MARK: In Settings

    /// - Returns: Whether it worked.
    func rename(_ passkey: Passkey, to title: String) async -> Bool {
        guard let storage, var new = passkeys.first(where: { $0.id == passkey.id }) else { return false }
        let title = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        new.title = title.isEmpty ? nil : title
        guard await Self.away({ [new] in storage.update(new) }) else { return false }
        put(new)
        return true
    }

    /// Asks who is there: without the passkey, nobody may come into the account again.
    func delete(_ passkey: Passkey) async -> Bool {
        guard let storage, let person = await ask(say("delete the passkey for \(passkey.site)")) else { return false }
        person.invalidate()
        guard await Self.away({ storage.remove(passkey.id) }) else { return false }
        passkeys.removeAll { $0.id == passkey.id }
        return true
    }

    /// With the profile. None can be made meanwhile.
    /// - Returns: Whether all are gone.
    func deleteAll() async -> Bool {
        isClosing = true
        if let storage, await !Self.away({ storage.removeAll() }) {
            isClosing = false
            reading = nil
            await read()
            return false
        }
        passkeys = []
        return true
    }

    // MARK: Moving

    /// - Parameter person: Has just said yes to moving them out.
    /// - Returns: The ones that could be opened.
    func keys(of ids: Set<Data>, _ person: LAContext) async -> [MovedPasskey] {
        guard let storage else { return [] }
        let chosen = passkeys.filter { ids.contains($0.id) }
        let yes = PersonsYes(context: person)
        return await Self.away {
            chosen.compactMap { passkey in
                guard let key = storage.key(of: passkey.id, yes), key.belongs(to: passkey) else { return nil }
                return MovedPasskey(key: key, name: passkey.name, display: passkey.display, made: passkey.made)
            }
        }
    }
}
