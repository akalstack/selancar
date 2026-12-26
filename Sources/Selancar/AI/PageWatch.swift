import Foundation
import SelancarCore
import SelancarEngine

/// Stands between a page and everything outside of it, while AI works there. A button could carry private text to
/// another site by itself, so the page asks here first.
final class PageWatch: PageGuardian, PageAsking {
    let chat: String
    let tab: TabID
    /// A page may still load when its window and all of AI are gone.
    private weak var hands: BrowserHands?
    /// Addresses the permission gate has agreed to for the step under way.
    var allowed: [URL] = []
    /// The person sent the page somewhere since AI's last step. Where it goes until the next one is not AI's doing.
    private var isLed = false
    /// The page waits for the person right now.
    private(set) var isAsking = false
    /// The page stands still until its own question is answered. No script runs in it, so nothing may wait for one.
    private(set) var isStanding = false
    /// Called once when the page begins to ask.
    var didAsk: (() -> Void)?
    /// What the page said by itself, for the AI's next look.
    private(set) var messages: [String] = []

    init(chat: String, tab: TabID, hands: BrowserHands) {
        self.chat = chat
        self.tab = tab
        self.hands = hands
    }

    func takeMessages() -> String? {
        defer { messages = [] }
        return messages.isEmpty ? nil : messages.joined(separator: " ")
    }

    func personLeads() { isLed = true }
    func beginStep() { isLed = false }

    func page(_ page: any PageEngine, mayOpen url: URL) async -> Bool {
        if isLed { return true }
        guard let hands, hands.holds(tab, for: chat) else { return true }
        if url.scheme == "about" { return true }
        let now = (page as? any PageActions)?.documentURL
        if let now, now.scheme == url.scheme, now.host() == url.host(), now.port == url.port { return true }
        if allowed.contains(where: { Self.leads($0, to: url) }) { return true }
        return await ask { (try? await hands.whileOpen { await $0.may(.goesTo(url), in: tab, for: chat) }) ?? false }
    }

    func page(_ page: any PageEngine, mayDownload url: URL, name: String) async -> Bool {
        guard let hands, hands.holds(tab, for: chat) else { return true }
        return await ask {
            (try? await hands.whileOpen { await $0.may(.downloads(url, name: name), in: tab, for: chat) }) ?? false
        }
    }

    func page(_ page: any PageEngine, asks question: String) async -> Bool? {
        guard let hands, hands.holds(tab, for: chat) else { return nil }
        messages.append(say("The page asked “\(question.prefix(200))”."))
        isStanding = true
        defer { isStanding = false }
        return await ask { (try? await hands.whileOpen { await $0.may(.asks(question), in: tab, for: chat) }) ?? false }
    }

    func page(_ page: any PageEngine, says message: String) -> Bool {
        guard let hands, hands.holds(tab, for: chat) else { return false }
        if messages.count < 5 { messages.append(say("The page says “\(message.prefix(200))”.")) }
        return true
    }

    private func ask(_ question: () async -> Bool) async -> Bool {
        isAsking = true
        didAsk?()
        defer { isAsking = false }
        return await question()
    }

    /// A form adds what was typed to its address. Everything before that has to be the same.
    private static func leads(_ allowed: URL, to url: URL) -> Bool {
        allowed.scheme == url.scheme && allowed.host() == url.host() && allowed.port == url.port && allowed.path == url.path
    }
}
