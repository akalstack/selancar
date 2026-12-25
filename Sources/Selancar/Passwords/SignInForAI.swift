import Foundation
import LocalAuthentication
import SelancarAI
import SelancarCore
import SelancarEngine

/// What the person allowed: where Selancar may fill in a saved login for its own AI. One for each profile.
///
/// "Always Here" is as strong as Touch ID, so it lies in a part of the Keychain that no other program can read or write. A build
/// that macOS does not let in there has no "Always Here".
@Observable
final class SignInForAI {
    enum Scope: CaseIterable { case once, task, always }

    private(set) var always: [SignInPermission] = []
    /// Until the task ends. Nothing of it is written down.
    @ObservationIgnored private var tasks: [String: [SignInPermission]] = [:]
    /// Wrong tries, for each task and site.
    @ObservationIgnored private var misses: [String: [String: Int]] = [:]
    /// How often a password went out in each task.
    @ObservationIgnored private var sent: [String: [String: Int]] = [:]
    @ObservationIgnored private var isRead = false
    /// Nil when there is no place that only Selancar can write into.
    @ObservationIgnored private let keys: (any KeyStorage)?
    @ObservationIgnored private let prepare: () -> Void
    @ObservationIgnored private let id: String

    /// Asks who is there. Replaced only by tests and the engine check, which have no person.
    @ObservationIgnored var identify: (_ site: String) async -> Bool = SignInForAI.askForTouchID

    init(id: String = "only", keys: (any KeyStorage)? = KeysInMemory(), prepare: @escaping () -> Void = {}) {
        (self.id, self.keys, self.prepare) = (id, keys, prepare)
    }

    /// Whether anything can be kept for longer than a task.
    var canKeep: Bool { keys != nil }

    /// Tests and scripts never touch the Keychain.
    static func of(_ profile: Profile, folder: URL?) -> SignInForAI {
        let id = "sign-in.\(profile.id.value)"
        guard folder != nil, !AppFolders.isApart else { return SignInForAI(id: id) }
        return SignInForAI(id: id, keys: guarded) { _ = wasMoved }
    }

    private static let service = "com.akalstack.selancar.sign-in", label = "Selancar sign-in for AI"
    private static let guarded = KeychainKeys.group("sign-in").map { KeychainKeys(service: service, label: label, group: $0) }
    /// Once for each start at most, and only when somebody needs it.
    private static let wasMoved: Bool = {
        guard let guarded else { return false }
        let old = KeychainKeys(service: service, label: label)
        return move(from: old, { old.ids }, to: guarded)
    }()

    /// Brings what older versions kept in the open part of the Keychain into the guarded one. It happens once for good: whatever
    /// another program puts into the open part later is never read.
    /// - Returns: Whether it is done, now or before.
    nonisolated static func move(from old: any KeyStorage, _ ids: () -> [String]?, to new: any KeyStorage) -> Bool {
        let done = "moved"
        if new.read(id: done) != nil { return true }
        guard let ids = ids() else { return false }
        for id in ids where id != done {
            // What macOS does not give is not ours, or the person said no. It stays there and counts for nothing.
            guard let text = old.read(id: id) else { continue }
            if new.read(id: id) == nil { _ = new.write(id: id, key: text) }
            guard new.read(id: id) != nil else { return false }
            old.remove(id: id)
        }
        return new.write(id: done, key: "yes") && new.read(id: done) != nil
    }

    /// Only when somebody needs it, and not at every start.
    func read() {
        guard !isRead else { return }
        isRead = true
        prepare()
        guard let text = keys?.read(id: id) else { return }
        // A site that came onto the list later asks again.
        always = ((try? JSONDecoder().decode([SignInPermission].self, from: Data(text.utf8))) ?? []).filter { !$0.isDelicate }
    }

    /// The permission that counts for this page, when there is one.
    func permission(for page: URL, chat: String, isAlone: Bool) -> SignInPermission? {
        read()
        guard !DelicateSites.has(page) else { return nil }
        let mine = isAlone ? [] : tasks[chat] ?? []
        return (mine + always.filter { $0.wasRefused != true }).first { $0.covers(page) }
    }

    /// What the person can choose from for this site.
    func scopes(for page: URL?) -> [Scope] {
        DelicateSites.has(page) ? [.once] : canKeep ? [.once, .task, .always] : [.once, .task]
    }

    func allow(_ permission: SignInPermission, _ scope: Scope, chat: String) {
        read()
        // Also when a card from before still had the other buttons.
        guard scopes(for: URL(string: permission.site)).contains(scope) else { return }
        // It worked, so what was allowed before counts again.
        if let index = always.firstIndex(where: { $0.id == permission.id && $0.wasRefused == true }) {
            always[index].wasRefused = nil
            write()
        }
        switch scope {
        case .once: break
        case .task: tasks[chat, default: []].append(permission)
        case .always:
            always.removeAll { $0.site == permission.site }
            always.append(permission)
            write()
        }
    }

    func remove(_ permission: SignInPermission) {
        read()
        always.removeAll { $0 == permission }
        write()
        for chat in tasks.keys { tasks[chat]?.removeAll { $0.site == permission.site } }
    }

    private func write() {
        guard let keys else { return }
        guard !always.isEmpty else { return keys.remove(id: id) }
        if let data = try? JSONEncoder().encode(always) { _ = keys.write(id: id, key: String(decoding: data, as: UTF8.self)) }
    }

    // MARK: Tries

    /// The most in one task, also when all of them seemed to work. A site can say no without a form.
    private static let most = 4

    func mayTry(_ site: String, chat: String) -> Bool {
        misses[chat]?[site] ?? 0 < SignInRules.mostTries && sent[chat]?[site] ?? 0 < Self.most
    }

    /// After a wrong try the person is asked again, whatever they allowed before.
    func isDoubtful(_ site: String, chat: String) -> Bool { misses[chat]?[site] ?? 0 > 0 }

    /// Before the password goes out.
    func tries(_ site: String, chat: String) {
        misses[chat, default: [:]][site, default: 0] += 1
        sent[chat, default: [:]][site, default: 0] += 1
    }

    /// It was not sent after all.
    func takesBack(_ site: String, chat: String) {
        misses[chat, default: [:]][site, default: 1] -= 1
        sent[chat, default: [:]][site, default: 1] -= 1
    }

    func worked(_ site: String, chat: String) { misses[chat]?[site] = nil }

    /// The site did not take it, so it does nothing by itself until the person confirmed it again.
    func refused(_ permission: SignInPermission) {
        read()
        guard let index = always.firstIndex(where: { $0.site == permission.site }) else { return }
        always[index].wasRefused = true
        write()
    }

    func taskEnded(_ chat: String) {
        tasks[chat] = nil
        misses[chat] = nil
        sent[chat] = nil
    }

    private static func askForTouchID(_ site: String) async -> Bool {
        let context = LAContext()
        // A press for something else a moment ago is no yes for this.
        context.touchIDAuthenticationAllowableReuseDuration = 0
        // Touch ID, an Apple Watch, or the password of the Mac.
        return
            (try? await context.evaluatePolicy(
                .deviceOwnerAuthentication, localizedReason: say("sign in on \(site) for AI"))) ?? false
    }
}
