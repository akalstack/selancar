import Foundation
import SelancarAI
import SelancarCore
import Testing

@testable import Selancar

/// What the person allowed for signing in, and for how long. No Keychain and no Touch ID.
@MainActor struct SignInForAITests {
    private let page = URL(string: "https://club.example/login")!, keys = KeysInMemory()
    private let mine = SignInPermission(site: "https://club.example", username: "ann", since: .now)

    @Test func `once is no permission for later`() {
        let permissions = SignInForAI(keys: keys)
        permissions.allow(mine, .once, chat: "a")
        #expect(permissions.permission(for: page, chat: "a", isAlone: false) == nil && permissions.always.isEmpty)
    }

    @Test func `for a task counts in that task until it ends, and never for a routine`() {
        let permissions = SignInForAI(keys: keys)
        permissions.allow(mine, .task, chat: "a")
        #expect(permissions.permission(for: page, chat: "a", isAlone: false) == mine)
        #expect(permissions.permission(for: page, chat: "b", isAlone: false) == nil)
        #expect(permissions.permission(for: page, chat: "a", isAlone: true) == nil)
        permissions.taskEnded("a")
        #expect(permissions.permission(for: page, chat: "a", isAlone: false) == nil)
        #expect(keys.read(id: "only") == nil)
    }

    @Test func `always is there after a restart, only on this site, and gone when it is removed`() {
        SignInForAI(keys: keys).allow(mine, .always, chat: "a")
        let later = SignInForAI(keys: keys)
        #expect(later.permission(for: page, chat: "b", isAlone: true)?.username == "ann")
        #expect(later.permission(for: URL(string: "https://my.club.example/login")!, chat: "b", isAlone: true) == nil)
        later.remove(later.always[0])
        #expect(SignInForAI(keys: keys).permission(for: page, chat: "b", isAlone: true) == nil && keys.read(id: "only") == nil)
    }

    @Test func `after two wrong tries it is over for this task`() {
        let permissions = SignInForAI(keys: keys)
        #expect(permissions.mayTry(mine.site, chat: "a") && !permissions.isDoubtful(mine.site, chat: "a"))
        permissions.tries(mine.site, chat: "a")
        #expect(permissions.mayTry(mine.site, chat: "a") && permissions.isDoubtful(mine.site, chat: "a"))
        permissions.tries(mine.site, chat: "a")
        #expect(!permissions.mayTry(mine.site, chat: "a") && permissions.mayTry(mine.site, chat: "b"))
    }

    @Test func `a site that says yes again and again is not believed forever`() {
        let permissions = SignInForAI(keys: keys)
        for _ in 0..<4 {
            #expect(permissions.mayTry(mine.site, chat: "a"))
            permissions.tries(mine.site, chat: "a")
            permissions.worked(mine.site, chat: "a")
        }
        #expect(!permissions.mayTry(mine.site, chat: "a"))
    }

    @Test func `always rests after the site refused it, until it worked again`() {
        let permissions = SignInForAI(keys: keys)
        permissions.allow(mine, .always, chat: "a")
        permissions.refused(mine)
        #expect(SignInForAI(keys: keys).permission(for: page, chat: "b", isAlone: true) == nil && permissions.always.count == 1)
        permissions.allow(mine, .once, chat: "b")
        #expect(SignInForAI(keys: keys).permission(for: page, chat: "b", isAlone: true) != nil)
    }

    @Test func `a site that was opened in spite of a warning gets nothing for longer than the engine remembers it`() {
        let passwords = Passwords(engine: nil, file: nil), day = 86_400.0, now = Date(timeIntervalSince1970: 1_800_000_000)
        passwords.opened(inSpiteOfWarning: page, at: now)
        #expect(passwords.wasWarned(page, at: now + 8 * day) && !passwords.wasWarned(page, at: now + 10 * day))
        #expect(!passwords.wasWarned(URL(string: "https://other.example/")!, at: now))
    }

    // MARK: Where most is at stake

    private let bank = URL(string: "https://www.paypal.com/signin")!

    @Test func `a bank gets one sign-in at a time, whatever was pressed`() {
        let permissions = SignInForAI(keys: keys)
        let there = SignInPermission(site: "https://www.paypal.com", username: "ann", since: .now)
        #expect(permissions.scopes(for: bank) == [.once] && permissions.scopes(for: page) == [.once, .task, .always])
        permissions.allow(there, .task, chat: "a")
        permissions.allow(there, .always, chat: "a")
        #expect(permissions.permission(for: bank, chat: "a", isAlone: false) == nil && permissions.always.isEmpty)
    }

    @Test func `a permission from before no longer counts for a bank, and the others stay`() throws {
        let there = SignInPermission(site: "https://www.paypal.com", username: "ann", since: .now)
        let before = String(decoding: try JSONEncoder().encode([there, mine]), as: UTF8.self)
        _ = keys.write(id: "only", key: before)
        let permissions = SignInForAI(keys: keys)
        #expect(permissions.permission(for: bank, chat: "a", isAlone: true) == nil)
        #expect(permissions.always.map(\.site) == [mine.site])
    }

    // MARK: The part of the Keychain that only Selancar can write into

    @Test func `without such a place nothing is kept for longer than a task`() {
        let permissions = SignInForAI(keys: nil)
        #expect(permissions.scopes(for: page) == [.once, .task] && !permissions.canKeep)
        permissions.allow(mine, .always, chat: "a")
        #expect(permissions.permission(for: page, chat: "a", isAlone: true) == nil)
        permissions.allow(mine, .task, chat: "a")
        #expect(permissions.permission(for: page, chat: "a", isAlone: false) == mine)
    }

    @Test func `old permissions move once, and what appears in the old place later is never read`() {
        let old = KeysInMemory(), new = KeysInMemory()
        _ = old.write(id: "sign-in.a", key: "one")
        #expect(SignInForAI.move(from: old, { ["sign-in.a"] }, to: new))
        #expect(new.read(id: "sign-in.a") == "one" && old.read(id: "sign-in.a") == nil)
        _ = old.write(id: "sign-in.a", key: "planted")
        _ = old.write(id: "sign-in.b", key: "planted")
        #expect(SignInForAI.move(from: old, { ["sign-in.a", "sign-in.b"] }, to: new))
        #expect(new.read(id: "sign-in.a") == "one" && new.read(id: "sign-in.b") == nil)
    }

    @Test func `an old permission stays where it is until the new one can be read`() {
        let old = KeysInMemory()
        _ = old.write(id: "sign-in.a", key: "one")
        #expect(!SignInForAI.move(from: old, { ["sign-in.a"] }, to: ClosedKeys()))
        #expect(old.read(id: "sign-in.a") == "one")
    }

    @Test func `a Keychain that does not answer is asked again another time`() {
        let old = KeysInMemory(), new = KeysInMemory()
        #expect(!SignInForAI.move(from: old, { nil }, to: new))
        _ = old.write(id: "sign-in.a", key: "one")
        #expect(SignInForAI.move(from: old, { ["sign-in.a"] }, to: new) && new.read(id: "sign-in.a") == "one")
    }
}

/// Takes nothing.
private nonisolated final class ClosedKeys: KeyStorage {
    func read(id: String) -> String? { nil }
    func write(id: String, key: String) -> Bool { false }
    func remove(id: String) {}
}
