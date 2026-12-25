import Foundation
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
}
