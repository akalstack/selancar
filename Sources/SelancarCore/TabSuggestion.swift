import Foundation

/// The page a tab was opened from, as it was then.
public struct TabOrigin: Hashable, Sendable, Codable {
    public enum Kind: String, Sendable, Codable { case search, page }
    public var tab: TabID
    public var kind: Kind
    /// The words that were searched for, or the title of the page.
    public var name: String

    public init(tab: TabID, url: URL?, title: String) {
        self.tab = tab
        if let words = url?.searchWords {
            kind = .search
            name = words
        } else {
            kind = .page
            name = title.isEmpty ? url?.siteName ?? "" : title
        }
    }
}

extension URL {
    /// What was searched for, on the pages of common search engines.
    public var searchWords: String? {
        guard let host = host()?.lowercased(), let items = URLComponents(url: self, resolvingAgainstBaseURL: false)?.queryItems
        else { return nil }
        let names = host.split(separator: ".")
        guard
            let engine = ["google", "duckduckgo", "bing", "yahoo", "ecosia", "startpage", "kagi", "brave"].first(where: {
                names.contains(Substring($0))
            })
        else { return nil }
        let key = engine == "yahoo" ? "p" : engine == "startpage" ? "query" : "q"
        let words = items.first { $0.name == key }?.value?.replacingOccurrences(of: "+", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return words?.isEmpty == false ? words : nil
    }
}

/// Offers to group tabs that came from the same search or page. Simple rules on this Mac, without AI.
public struct TabSuggester: Equatable, Sendable, Codable {
    public struct Suggestion: Equatable, Sendable, Identifiable {
        public var origin: TabOrigin
        public var tabs: [TabID]
        public var name: String
        public var id: TabOrigin { origin }
    }

    public static let least = 3
    /// After this many refusals of one kind, that kind is not offered again.
    public static let patience = 3

    private var refusals: [TabOrigin.Kind: Int] = [:]
    /// Not kept after a restart: the tabs they are about are other ones then.
    private var answered: Set<TabOrigin> = []

    private enum CodingKeys: CodingKey { case refusals }

    public init() {}

    /// One at a time: the one with the most tabs.
    public func suggestion(for list: TabList) -> Suggestion? {
        let loose = list.tabs.filter { !$0.isPinned && $0.groupID == nil && !$0.isEarlier }
        let families = Dictionary(grouping: loose.filter { $0.origin != nil }) { $0.origin! }
        let best = families.filter { origin, tabs in
            tabs.count >= Self.least && !answered.contains(origin) && refusals[origin.kind, default: 0] < Self.patience
        }
        .max { ($0.value.count, $1.key.name) < ($1.value.count, $0.key.name) }
        guard let (origin, tabs) = best else { return nil }
        // The page they came from belongs to them, when it is still that page.
        let source = loose.first { $0.id == origin.tab && TabOrigin(tab: $0.id, url: $0.url, title: $0.title) == origin }
        let ids = Set(tabs.map(\.id) + (source.map { [$0.id] } ?? []))
        return Suggestion(origin: origin, tabs: loose.map(\.id).filter(ids.contains), name: Self.short(origin.name))
    }

    public mutating func accept(_ suggestion: Suggestion) {
        answered.insert(suggestion.origin)
        refusals[suggestion.origin.kind] = 0
    }

    public mutating func refuse(_ suggestion: Suggestion) {
        answered.insert(suggestion.origin)
        refusals[suggestion.origin.kind, default: 0] += 1
    }

    /// A title such as "Reef map: every break in Bali - Surfer" becomes a short name.
    static func short(_ name: String) -> String {
        let first = name.components(separatedBy: CharacterSet(charactersIn: "|:–—")).first ?? name
        let title = (first.components(separatedBy: " - ").first ?? first).trimmingCharacters(in: .whitespaces)
        guard title.count > 28 else { return title.prefix(1).uppercased() + title.dropFirst() }
        var words = ""
        for word in title.split(separator: " ") {
            if words.count + word.count > 27 { break }
            words += (words.isEmpty ? "" : " ") + word
        }
        let result = words.isEmpty ? String(title.prefix(26)) : words
        return result.prefix(1).uppercased() + result.dropFirst()
    }
}

/// What a site has waiting, as far as it says so.
public enum Unread: Equatable, Sendable {
    case count(Int)
    /// Something is new, but the site does not say how much.
    case some

    /// Sites write it in the title: "(3) Inbox", "Inbox (12) - Mail", "[2] Chat", "• general". Some only change
    /// the name of their icon.
    public init?(title: String, icon: URL? = nil) {
        if let count = Self.count(in: title) {
            self = .count(count)
        } else if let first = title.trimmingCharacters(in: .whitespaces).first, "•●*🔴".contains(first), title.count > 1 {
            self = .some
        } else if let name = icon?.lastPathComponent.lowercased(), Self.saysNew(name) {
            self = .some
        } else {
            return nil
        }
    }

    public var label: String {
        switch self {
        case .count(let count): count > 99 ? "99+" : "\(count)"
        case .some: ""
        }
    }

    public var spoken: String {
        switch self {
        case .count(let count): say("\(count) unread")
        case .some: say("Something new")
        }
    }

    /// In brackets, in front or right after the first words. "(2024)" at the end of an article is not a count.
    private static func count(in title: String) -> Int? {
        for match in title.matches(of: /[\(\[](\d{1,3}(?:[.,]\d{3})*|\d{1,4})\+?[\)\]]/) {
            let digits = match.1.filter(\.isNumber)
            guard let number = Int(digits), number > 0 else { continue }
            let isFirst = match.range.lowerBound == title.firstIndex { !$0.isWhitespace }
            if isFirst { return number }
            let before = title[..<match.range.lowerBound].split(separator: " ")
            let rest = title[match.range.upperBound...].trimmingCharacters(in: .whitespaces)
            // "Inbox (12) - me@example.com - Mail"
            let isMailbox = before.count <= 2 && (rest.isEmpty ? number < 1000 : "-|–—·".contains(rest.first!))
            if isMailbox, !(1900...2100).contains(number) || digits.count != 4 { return number }
        }
        return nil
    }

    private static func saysNew(_ name: String) -> Bool {
        guard !name.contains("no-notif"), !name.contains("nonotif") else { return false }
        return ["unread", "notif", "badge", "alert"].contains { name.contains($0) }
    }
}
