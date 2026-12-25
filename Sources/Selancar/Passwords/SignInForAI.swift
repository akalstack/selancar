import Foundation
import LocalAuthentication
import SelancarAI
import SelancarCore
import SelancarEngine

/// What the person allowed: where Selancar may fill in a saved login for its own AI. One for each profile.
///
/// "Always Here" is as strong as Touch ID, so it lies in the Keychain, where no other program can read it. One that can write into the Keychain of this person could
/// put one there, see docs/stage-4j-findings.md.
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
    @ObservationIgnored private let keys: any KeyStorage
    @ObservationIgnored private let id: String

    /// Asks who is there. Replaced only by tests and the engine check, which have no person.
    @ObservationIgnored var identify: (_ site: String) async -> Bool = SignInForAI.askForTouchID

    init(id: String = "only", keys: any KeyStorage = KeysInMemory()) { (self.id, self.keys) = (id, keys) }

    /// Tests and scripts never touch the Keychain.
    static func of(_ profile: Profile, folder: URL?) -> SignInForAI {
        let isReal = folder != nil && !AppFolders.isApart
        return SignInForAI(
            id: "sign-in.\(profile.id.value)",
            keys: isReal
                ? KeychainKeys(service: "com.akalstack.selancar.sign-in", label: "Selancar sign-in for AI") : KeysInMemory())
    }

    /// Only when somebody needs it, and not at every start.
    func read() {
        guard !isRead else { return }
        isRead = true
        guard let text = keys.read(id: id) else { return }
        always = (try? JSONDecoder().decode([SignInPermission].self, from: Data(text.utf8))) ?? []
    }

    /// The permission that counts for this page, when there is one.
    func permission(for page: URL, chat: String, isAlone: Bool) -> SignInPermission? {
        read()
        let mine = isAlone ? [] : tasks[chat] ?? []
        return (mine + always.filter { $0.wasRefused != true }).first { $0.covers(page) }
    }

    func allow(_ permission: SignInPermission, _ scope: Scope, chat: String) {
        read()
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
