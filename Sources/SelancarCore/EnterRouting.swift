import Foundation

/// Where Enter goes.
public enum Destination: Hashable, Sendable {
    case open(URL)
    case link(QuickLinkMatch)
    case search(String, URL)
    case ask(String)

    public enum Kind: String, Sendable { case open, search, ask }

    public var kind: Kind {
        switch self {
        case .open, .link: .open
        case .search: .search
        case .ask: .ask
        }
    }

    /// What Return does. A Quick Link says where it leads.
    public var title: String {
        guard case .link(let match) = self else { return kind.title }
        return say("Open \(match.title.count > 40 ? match.title.prefix(39) + "…" : match.title)")
    }
}

extension Destination.Kind {
    public var title: String {
        switch self {
        case .open: say("Open")
        case .search: say("Search")
        case .ask: say("Ask AI")
        }
    }
}

/// Chooses between opening a page, searching and asking AI while the person types.
///
/// Simple rules on the Mac, in English and Indonesian. Nothing is sent anywhere. When a rule is not
/// sure the answer is search: it is fast and uses no AI plan.
public enum EnterRouting {
    /// The first one is where Enter goes, the rest are what Tab offers, in order.
    /// - Parameters:
    ///   - frequentSites: Hosts the person visits often, such as "github.com".
    ///   - link: The Quick Link that fits for sure.
    public static func destinations(
        for text: String, frequentSites: [String] = [], allowsAI: Bool, engine: SearchEngine = .duckDuckGo,
        link: QuickLinkMatch? = nil
    ) -> [Destination] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let input = AddressInput(text) else { return [] }
        let search = Destination.search(text, engine.url(for: text))
        let ask: [Destination] = allowsAI ? [.ask(text)] : []

        if case .address(let url) = input { return [.open(url), search] + ask }
        if let link { return [.link(link), search] + ask }
        if let url = addressAfterVerb(text) ?? frequentSite(text, in: frequentSites) { return [.open(url), search] + ask }
        return allowsAI && isForAI(text) ? ask + [search] : [search] + ask
    }

    // MARK: Pages

    private static let openVerbs: [[String]] = [
        ["open"], ["go", "to"], ["visit"], ["buka"], ["kunjungi"], ["pergi", "ke"],
    ]

    /// "open github.com" and "buka tokopedia.com" name a page, not a search.
    private static func addressAfterVerb(_ text: String) -> URL? {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let last = words.last, openVerbs.contains(words.dropLast().map { $0.lowercased() }),
            case .address(let url) = AddressInput(last)
        else { return nil }
        return url
    }

    /// "github" opens github.com for someone who goes there often.
    private static func frequentSite(_ text: String, in sites: [String]) -> URL? {
        let text = text.lowercased()
        let match = sites.first { site in
            let host = site.hasPrefix("www.") ? String(site.dropFirst(4)) : site
            return host.split(separator: ".").first.map(String.init) == text
        }
        return match.flatMap { URL(string: "https://" + $0) }
    }

    // MARK: Questions and tasks

    /// Verbs that only make sense as a request.
    private static let requests: Set<String> = [
        "compare", "summarize", "summarise", "explain", "translate", "rewrite", "draft", "analyze", "analyse", "recommend",
        "suggest", "brainstorm", "proofread", "please",
        "bandingkan", "ringkas", "rangkum", "jelaskan", "terjemahkan", "tuliskan", "buatkan", "bikinkan", "carikan",
        "analisis", "analisa", "rekomendasikan", "sarankan", "rencanakan", "bantu", "tolong", "tunjukkan",
    ]
    /// Verbs that are also ordinary search words, as in "make money online" or "cari kos jakarta".
    private static let everydayVerbs: Set<String> = [
        "make", "create", "write", "plan", "find", "list", "fix", "book", "order", "give", "show", "tell", "help", "pick",
        "choose", "turn", "convert", "fill", "check", "reserve",
        "cek", "periksa", "buat", "bikin", "tulis", "cari", "isi", "pesan", "pilih", "susun", "ubah", "atur", "kasih",
    ]
    /// Words that turn an everyday verb into a request: "write an email to my boss".
    private static let requestMarkers: Set<String> = [
        "me", "my", "us", "our", "a", "an", "the", "this", "these", "that",
        "saya", "aku", "gue", "kami", "kita", "ini", "itu", "untuk", "buat", "yang", "agar", "supaya", "sebuah",
    ]
    /// Questions that need thinking.
    private static let reasoning: Set<String> = [
        "how", "why", "should", "which", "can", "could", "would", "will", "is", "are", "do", "does", "did",
        "bagaimana", "gimana", "kenapa", "mengapa", "apakah", "haruskah", "bisakah", "bolehkah", "manakah", "mending",
    ]
    /// Questions a search page usually answers at once: "who is jokowi", "jam berapa sekarang".
    private static let lookups: Set<String> = [
        "what", "who", "when", "where", "whose", "what's", "who's", "whats",
        "apa", "siapa", "kapan", "dimana", "di", "berapa", "jam", "mana",
    ]
    private static let comparisons: Set<String> = ["difference", "bedanya", "perbedaan", "beda"]
    private static let people: Set<String> = [
        "i", "i'm", "i've", "my", "me", "we", "our", "saya", "aku", "gue", "gw", "kami", "kita",
    ]

    /// The first words of something that will go to AI once there are a few more of them.
    static func mayBecomeQuestion(_ text: String) -> Bool {
        let words = text.lowercased().replacingOccurrences(of: "’", with: "'")
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
        guard let first = words.first else { return false }
        if requests.contains(first) || reasoning.contains(first) { return true }
        let rest = Set(words.dropFirst())
        // Somebody tells about themselves.
        return !rest.union([first]).isDisjoint(with: people)
            || everydayVerbs.contains(first) && !rest.isDisjoint(with: requestMarkers)
    }

    private static let longText = 2000

    static func isForAI(_ text: String) -> Bool {
        // This runs with every letter. The first lines of a long text say enough.
        let isLong = text.utf8.count > longText
        if isLong, isForAI(String(text.prefix(longText / 4))) { return true }
        let lowered = text.lowercased().replacingOccurrences(of: "’", with: "'")
        guard !usesSearchSyntax(lowered) else { return false }
        let endsAsQuestion = lowered.hasSuffix("?")
        let words = lowered.split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
        guard let first = words.first else { return false }
        let count = words.count
        let all = Set(words)

        // "summarize this", "ringkas halaman ini": about something in front of the person.
        let pointsHere = !all.isDisjoint(with: ["this", "these", "ini"])
        if requests.contains(first) { return count >= 3 || (count == 2 && pointsHere) }
        if everydayVerbs.contains(first), count >= 4, !requestMarkers.isDisjoint(with: words.dropFirst()) { return true }

        // Two words with a question mark, such as "weather?", say too little.
        if endsAsQuestion { return count >= 3 }
        if !comparisons.isDisjoint(with: all), lookups.contains(first) { return count >= 4 }
        if reasoning.contains(first) { return count >= 4 }
        // "di" starts a question only in "di mana".
        if lookups.contains(first), first != "di" || words.dropFirst().first == "mana" { return count >= 6 }

        // Someone telling a story, not a pasted title or error message.
        if count >= 10, !people.isDisjoint(with: all) { return true }
        return count >= 40
    }

    /// Quotes, "site:" and sums belong to a search engine.
    private static func usesSearchSyntax(_ text: String) -> Bool {
        if text.hasPrefix("\"") { return true }
        if text.split(whereSeparator: \.isWhitespace).contains(where: { word in
            ["site:", "filetype:", "intitle:", "inurl:"].contains { word.hasPrefix($0) }
        }) {
            return true
        }
        return !text.contains(where: \.isLetter)
    }
}
