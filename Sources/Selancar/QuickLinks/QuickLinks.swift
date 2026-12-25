import Foundation
import SelancarAI
import SelancarCore
import SelancarEngine

/// The Quick Links of a profile. Kept only on this Mac.
@Observable
final class QuickLinks {
    private(set) var book: QuickLinkBook
    /// What a new or changed one is made from, while its window is open.
    var draft: Draft?
    @ObservationIgnored private let file: SavedFile<QuickLinkBook>
    /// A private window uses them and leaves no trace in them.
    @ObservationIgnored private let learns: Bool
    /// Addresses somebody typed that have not arrived yet.
    @ObservationIgnored private var typed: [TabID: URL] = [:]
    /// Quick Links whose page is on its way.
    @ObservationIgnored private var opened: [TabID: (link: QuickLink.ID, host: String?)] = [:]

    struct Draft: Identifiable {
        let id = UUID()
        var link: QuickLink?
        var address = ""
    }

    init(file url: URL? = nil, copying other: QuickLinks? = nil) {
        file = SavedFile(url)
        learns = other == nil
        // Read at once: it is small, and the first thing typed can be a code.
        book =
            other?.book ?? url.flatMap { try? Data(contentsOf: $0) }.flatMap {
                try? JSONDecoder().decode(QuickLinkBook.self, from: $0)
            }
            ?? QuickLinkBook()
    }

    func change(_ body: (inout QuickLinkBook) -> Void) {
        var new = book
        body(&new)
        guard new != book else { return }
        book = new
        file.save(new)
    }

    func flush() async { await file.flush() }

    // MARK: Learning

    /// The person typed or changed this address themselves.
    func wasTyped(_ url: URL, in tab: TabID) {
        guard learns else { return }
        typed[tab] = url
        change { $0.changedByHand(url) }
    }

    func isOpening(_ match: QuickLinkMatch, in tab: TabID) {
        guard learns else { return }
        typed[tab] = nil
        opened[tab] = (match.link, match.url.host()?.lowercased())
        change { $0.use(match.link) }
    }

    /// A page has its title. Not for tabs that AI works in.
    /// - Parameter engine: The search engine, whose own searches are not a pattern.
    func arrived(_ url: URL, title: String, in tab: TabID, isNew: Bool, besides engine: SearchEngine) {
        guard learns, !title.isEmpty else { return }
        let asked = typed.removeValue(forKey: tab)
        change { book in
            book.learn(url, title: title)
            // The site wants a sign-in first. The person knows what they typed.
            if let asked, asked != url, AddressParts(url)?.looksSecret == true { book.learn(asked, title: asked.absoluteString) }
            if isNew, asked == nil, url.host() != engine.host, url.searchesItsSite { book.changedByHand(url) }
        }
    }

    /// - Returns: The link whose page this tab waited for.
    func finished(_ url: URL?, in tab: TabID) -> QuickLink.ID? {
        guard let waiting = opened[tab], url?.host()?.lowercased() == waiting.host else { return nil }
        opened[tab] = nil
        return waiting.link
    }

    /// - Returns: The link, when its page was missing for the second time.
    func answered(_ id: QuickLink.ID, isMissing: Bool) -> QuickLink? {
        var isBroken = false
        change { isBroken = $0.arrived(id, isMissing: isMissing) }
        return isBroken ? book[id] : nil
    }

    var isWaiting: Bool { !opened.isEmpty }
    func closed(_ tab: TabID) { (typed[tab], opened[tab]) = (nil, nil) }

    func forget(_ deleted: DeletedVisits) {
        change { book in
            switch deleted {
            case .since(let start): book.forget(since: start)
            case .pages(let urls): book.forget(pages: urls)
            }
        }
    }

    // MARK: AI

    /// What an AI proposed, or an AI and the person together. Checked by the same rules as every other.
    static func made(of wish: QuickLinkWish) throws -> QuickLink {
        let urls = wish.examples.compactMap(URL.init(string:))
        guard urls.count == wish.examples.count else { throw QuickLink.Problem.address }
        return try QuickLink(from: urls, name: wish.name, word: wish.word, origin: .ai)
    }

    /// The answer has only to say which parts change. Everything else follows from the addresses themselves.
    static func question(for urls: [URL]) -> String {
        """
        These are web addresses of one site:
        \(urls.map(\.absoluteString).joined(separator: "\n"))

        A person wants to open other pages like these by typing a short word and what changes. Which one or two parts of the first \
        address change from page to page? Answer with JSON only, like \
        {"parts": ["5734"], "name": "Orders", "word": "order"}. "parts" has the text exactly as it stands in the first address, \
        "name" says in one or two words what opens, and "word" is one short word of letters.
        """
    }

    struct Found: Decodable {
        var parts: [String]
        var name: String
        var word: String
    }

    /// Nil when the answer does not lead to exactly these addresses.
    static func read(_ answer: String, for urls: [URL]) -> (blanks: [Int], name: String, word: String)? {
        guard let first = answer.firstIndex(of: "{"), let last = answer.lastIndex(of: "}"), first < last,
            let found = try? JSONDecoder().decode(Found.self, from: Data(answer[first...last].utf8)), let url = urls.first,
            let parts = AddressParts(url)
        else { return nil }
        var blanks: [Int] = []
        for text in found.parts {
            guard let index = (0..<parts.count).last(where: { parts.text($0) == text && !blanks.contains($0) }) else {
                return nil
            }
            blanks.append(index)
        }
        guard let link = try? QuickLink(from: url, blanks: blanks, name: found.name, word: found.word),
            urls.allSatisfy({ link.values(in: $0) != nil })
        else { return nil }
        return (blanks.sorted(), link.name, link.word ?? "")
    }
}

extension ShellModel {
    /// The address the person is on, for a new Quick Link.
    var canMakeQuickLink: Bool {
        guard !space.isPrivate, view == .page, let url = store.activePage?.url, let parts = AddressParts(url) else {
            return false
        }
        return parts.count > 0
    }

    func makeQuickLink() {
        guard canMakeQuickLink, let url = store.activePage?.url else { return }
        openSettings(.quickLinks)
        space.quickLinks.draft = .init(address: url.absoluteString)
    }

    /// Says it once, after its page was missing twice in a row.
    func checkQuickLink(_ id: QuickLink.ID, _ page: any PageEngine) {
        Task { [weak self] in
            let script = "return String(performance.getEntriesByType('navigation')[0]?.responseStatus ?? 0)"
            let status = try? await (page as? any PageActions)?.run(script, [:])
            guard let self, let status, let link = space.quickLinks.answered(id, isMissing: status == "404" || status == "410")
            else { return }
            notify(
                Notice(
                    text: say("The Quick Link \(link.name) may have changed"),
                    action: (
                        say("Edit"),
                        { [weak self] in
                            self?.openSettings(.quickLinks)
                            self?.space.quickLinks.draft = .init(link: link)
                        }
                    )))
        }
    }

    func answerQuickLink(_ link: QuickLink, adds: Bool) {
        let links = space.quickLinks
        links.change { adds ? $0.add(link) : $0.refuse(link) }
        guard adds else { return }
        notify(
            Notice(text: say("Type “\(link.usage)” to open it"), action: (say("Undo"), { links.change { $0.remove(link.id) } })))
    }
}
