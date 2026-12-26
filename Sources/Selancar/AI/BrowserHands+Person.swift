import CoreGraphics
import Foundation
import SelancarAI
import SelancarCore
import SelancarEngine

/// What the person typed in a tab while AI waited. It stays in memory until the tab closes, only so that it can be
/// hidden, and is never written down.
final class PersonsTurn {
    let chat: String
    /// Nobody but the person looks into the tab now.
    var isOpen = true
    /// Selancar writes a password here. The end of a task does not open the tab before that is over.
    var isOfSignIn = false
    /// From pages before the one that is there.
    fileprivate var before: Set<String> = []
    fileprivate var now: (page: String, words: Set<String>) = ("", [])
    fileprivate var listening: Task<Void, Never>?
    /// Pages that come right after it may be filled in with what was typed before.
    fileprivate var endedAt: Date?

    init(chat: String) { self.chat = chat }

    var words: Set<String> { before.union(now.words) }

    fileprivate func hear(_ told: Told) {
        if told.page != now.page { before.formUnion(now.words) }
        now = (told.page, Set(told.words))
    }

    func stop() { listening?.cancel() }

    func add(_ text: String) {
        for line in [text] + text.components(separatedBy: .newlines) {
            let word = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if word.count > 3 { before.insert(word) }
        }
    }

    func add(_ words: [String]) { before.formUnion(words.filter { $0.count > 3 }) }

    func takeWords(of other: PersonsTurn?) { before.formUnion(other?.words ?? []) }

    fileprivate struct Told: Decodable {
        var page: String
        var words: [String]
    }
}

/// While it is the person's turn, no chat reads the tab, takes a picture of it or does anything there. Later, what they
/// typed is hidden from every look.
extension BrowserHands {
    func mayLook(_ tab: TabID) throws {
        guard turns[tab]?.isOpen == true else { return }
        throw BrowserError.NotPossible(reason: say("The person is doing something in this tab. Wait until they are done."))
    }

    func handOver(_ tab: TabID, _ chat: String) async throws -> Outcome {
        try mayLook(tab)
        if let store = host.shell(of: tab)?.store, store.models[tab]?.page == nil, let url = store.tabs[tab]?.url {
            store.load(url, in: tab)
        }
        _ = try page(tab)
        let turn = turns[tab] ?? PersonsTurn(chat: chat), next = PersonsTurn(chat: chat)
        next.before = turn.words
        turns[tab] = next
        next.listening = Task { [weak self, weak next] in
            while !Task.isCancelled {
                guard let page = self?.openHost?.model(tab)?.page?.engine as? any PageActions, let words = next?.before,
                    let list = try? PageReader.list(Array(words))
                else { return }
                // It ends as soon as something was typed, or when the page went on to another one.
                if let told = PageReader.decode(PersonsTurn.Told.self, try? await page.run(PageScript.turn, ["words": list])) {
                    next?.hear(told)
                } else {
                    try? await Task.sleep(for: .milliseconds(80))
                }
            }
        }
        return Outcome()
    }

    /// AI may look again, but only once the page knows what to hide. When it does not get that far, the tab stays closed.
    @discardableResult
    func takeBack(_ tab: TabID) async throws -> Outcome {
        guard let turn = turns[tab] else { return Outcome(tab: try await tabFacts(tab)) }
        defer { signIns.personUsed(host.model(tab)?.page?.url) }
        guard host.tab(tab) != nil else {
            turns[tab] = nil
            throw BrowserError.TabIsClosed
        }
        var isHidden = false
        for _ in 0..<150 {
            guard let model = host.model(tab)?.page, model.engine.state.failure == nil else { break }
            if !model.engine.state.isLoading, let page = model.engine as? any PageActions,
                await hide(turn, in: page, as: PageScript.takeBack)
            {
                isHidden = true
                break
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        turn.listening?.cancel()
        guard isHidden || host.model(tab)?.page?.engine.state.failure != nil else {
            throw BrowserError.NotPossible(reason: say("This page does not say when it is ready."))
        }
        turn.endedAt = .now
        turn.isOpen = false
        return Outcome(tab: try await tabFacts(tab))
    }

    /// A task ended in the middle of it, so nobody else takes the tab back.
    func endTurns(of chat: String) {
        for (tab, turn) in turns where turn.isOpen && turn.chat == chat && !turn.isOfSignIn {
            Task { try? await whileOpen { _ = try await $0.takeBack(tab) } }
        }
    }

    private func hide(_ turn: PersonsTurn, in page: any PageActions, as script: String) async -> Bool {
        guard let list = try? PageReader.list(Array(turn.before)), let said = try? await page.run(script, ["words": list])
        else { return false }
        if let told = PageReader.decode(PersonsTurn.Told.self, said) { turn.hear(told) }
        return true
    }

    /// Every page after it hears what to hide before anybody looks.
    func know(_ tab: TabID, _ page: any PageActions) async {
        knowSignIns(tab, page)
        guard let turn = turns[tab], !turn.isOpen else { return }
        turn.before.formUnion(turn.now.words)
        let isSoon = turn.endedAt.map { Date.now.timeIntervalSince($0) < 30 } ?? false
        guard isSoon || !turn.words.isEmpty else { return }
        _ = await hide(turn, in: page, as: isSoon ? PageScript.takeBack : PageScript.know)
    }

    /// The person filled in one field themselves. It goes from the card to the page, and nowhere else.
    func fillPrivately(_ text: String, element: UInt64, in tab: TabID, site: String) async throws {
        guard turns[tab]?.isOpen != true else { throw BrowserError.PageChanged }
        let page = try page(tab)
        await know(tab, page)
        guard let json = try? await page.run(PageScript.facts, ["ids": PageReader.list([element])]) else {
            throw BrowserError.PageChanged
        }
        let said = try await PageReader.page(json)
        // The site on the card is the one that gets it.
        guard let field = said.elements.first,
            let address = URL(string: field.frameUrl ?? said.url), Self.isOn(address, site: site)
        else { throw BrowserError.PageChanged }
        let turn = turns[tab] ?? PersonsTurn(chat: "")
        turn.isOpen = false
        turn.add(text)
        turns[tab] = turn
        let expected = Facts(
            tab: TabFacts(id: tab.text, url: said.url, title: said.title, signedIn: true, private: false),
            elements: said.elements, targetSignedIn: true)
        let answer = try? await page.run(
            PageScript.fillPrivately,
            ["ids": PageReader.list([element]), "expected": try await PageReader.expected(expected), "text": text])
        guard let answer, answer != "changed" else { throw BrowserError.PageChanged }
        guard !["no option", "disabled"].contains(answer) else {
            throw BrowserError.NotPossible(reason: say("This field cannot be filled in right now."))
        }
    }

    /// A picture without passwords and without what the person typed.
    func covered(_ tab: TabID, _ page: any PageActions & PageEngine) async throws -> CGImage? {
        try mayLook(tab)
        await know(tab, page)
        // In the same breath, because another page may be there since a moment ago.
        let words = turns[tab]?.words.union(SignInMemory.shared.words(on: page.documentURL)) ?? []
        guard (try? await page.run(PageScript.cover, ["words": PageReader.list(Array(words))])) != nil else {
            throw BrowserError.PageChanged
        }
        await page.didRenderCurrentSize()
        let image = await page.snapshot()
        _ = try? await page.run(PageScript.uncover, [:])
        return image
    }

    // MARK: Addresses and titles

    /// - Parameter site: As the core names it: without its scheme when that is https.
    static func isOn(_ url: URL, site: String) -> Bool {
        guard let named = URL(string: site.contains("://") ? site : "https://" + site), let name = named.host()?.lowercased(),
            let host = url.host()?.lowercased()
        else { return false }
        return url.scheme == named.scheme && url.port == named.port && (host == name || host.hasSuffix("." + name))
    }

    static func site(of url: URL?) -> String {
        guard let url, let host = url.host() else { return "" }
        return "\(url.scheme ?? "https")://\(host)\(url.port.map { ":\($0)" } ?? "")/"
    }

    /// A page may put what was typed into its address.
    func shown(_ url: URL?, in tab: TabID) -> String {
        guard let url else { return "" }
        guard let words = turns[tab]?.words, !words.isEmpty else { return url.absoluteString }
        func says(_ text: String) -> Bool {
            let plain = text.replacing("+", with: " ").removingPercentEncoding ?? text
            return words.contains { plain.contains($0) || text.contains($0) }
        }
        guard says(url.absoluteString) else { return url.absoluteString }
        return Self.site(of: url)
    }

    func shown(_ title: String, in tab: TabID) -> String {
        (turns[tab]?.words ?? []).sorted { $0.count > $1.count }.reduce(title) {
            $0.replacing($1, with: "(typed by the person)")
        }
    }
}
