import Foundation

/// Where words go that are no address.
public struct SearchEngine: Hashable, Sendable, Identifiable, Codable {
    public let id: String
    public var name: String
    /// With `%s` where the words go.
    public private(set) var address: String
    /// Where it answers with suggestions, for one that was added by hand. Nil without.
    public private(set) var ownSuggestions: String?

    public static let blank = "%s"

    private init(_ id: String, _ name: String, _ address: String) { (self.id, self.name, self.address) = (id, name, address) }

    // No codes of partners, and nothing that says who searches.
    public static let google = Self("google", "Google", "https://www.google.com/search?q=%s")
    public static let duckDuckGo = Self("duckduckgo", "DuckDuckGo", "https://duckduckgo.com/?q=%s")
    public static let bing = Self("bing", "Bing", "https://www.bing.com/search?q=%s")
    public static let brave = Self("brave", "Brave Search", "https://search.brave.com/search?q=%s")
    public static let ecosia = Self("ecosia", "Ecosia", "https://www.ecosia.org/search?q=%s")
    public static let startpage = Self("startpage", "Startpage", "https://www.startpage.com/sp/search?query=%s")
    public static let ready = [google, duckDuckGo, bing, brave, ecosia, startpage]

    /// Whether it proposes searches to a browser like this one. Read in each one's own files and terms on 2026-12-25, see
    /// docs/services.md.
    public enum Offer: Equatable, Sendable {
        case address(String)
        /// It publishes no address for that, or its terms speak against it.
        case notAllowed
        /// One's own, without a second address.
        case missing
    }

    public var offer: Offer {
        switch id {
        // They name these addresses in the file that tells browsers how to search there.
        case "duckduckgo": .address("https://duckduckgo.com/ac/?q=%s&type=list")
        case "brave": .address("https://search.brave.com/api/suggest?q=%s")
        case "ecosia": .address("https://ac.ecosia.org/autocomplete?q=%s&type=list")
        case "google", "bing", "startpage": .notAllowed
        default: ownSuggestions.map { .address($0) } ?? .missing
        }
    }

    public func suggestionsURL(for words: String) -> URL? {
        guard case .address(let address) = offer else { return nil }
        return Self.url(address, words)
    }

    public var isReady: Bool { Self.ready.contains { $0.id == id } }

    /// One plain line, true and without a judgement.
    public var line: String {
        switch id {
        case "google": say("The one most people use")
        case "duckduckgo": say("Keeps no record of who searched")
        case "bing": say("By Microsoft")
        case "brave": say("Its own index, no profile of you")
        case "ecosia": say("Plants trees with what it earns")
        case "startpage": say("Asks others without naming you")
        default: host
        }
    }

    public var host: String { url(for: "").host() ?? "" }

    public func url(for words: String) -> URL {
        // Checked when it was made.
        Self.url(address, words) ?? URL(string: "about:blank")!
    }

    private static func url(_ address: String, _ words: String) -> URL? {
        // Everything else has a meaning in an address, also "+" and "&". Letters of every script become UTF-8.
        let free = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let safe = words.addingPercentEncoding(withAllowedCharacters: free) ?? ""
        return URL(string: address.replacingOccurrences(of: blank, with: safe))
    }

    /// What was searched for on this page of results. Nil for any other page.
    public func words(in page: URL) -> String? {
        guard let mine = URLComponents(string: address.replacingOccurrences(of: Self.blank, with: "nua-words")),
            let name = mine.queryItems?.first(where: { $0.value == "nua-words" })?.name,
            let its = URLComponents(url: page, resolvingAgainstBaseURL: false), its.scheme == "https",
            Self.site(its) == Self.site(mine),
            its.path.trimmingCharacters(in: ["/"]) == mine.path.trimmingCharacters(in: ["/"])
        else { return nil }
        // Sites write a space as "+", which stays as it is when it is read.
        return its.percentEncodedQueryItems?.first { $0.name == name }?.value?
            .replacingOccurrences(of: "+", with: " ").removingPercentEncoding
    }

    private static func site(_ address: URLComponents) -> String {
        let host = address.host?.lowercased() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    // MARK: Added by hand

    public enum Problem: Error, Equatable {
        case name, address, blank, insecure

        public var words: String {
            switch self {
            case .name: say("Give it a name.")
            case .address: say("This is no address of a search page.")
            case .blank: say("Write %s where the words go, such as https://example.com/search?q=%s.")
            case .insecure: say("The address has to begin with https://, so nobody on the way can read what you search for.")
            }
        }
    }

    public init(id: String = "own-" + UUID().uuidString, name: String, address: String, suggestions: String = "")
        throws(Problem)
    {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 60 else { throw .name }
        self.init(id, name, try Self.checked(address))
        let second = suggestions.trimmingCharacters(in: .whitespacesAndNewlines)
        if !second.isEmpty { ownSuggestions = try Self.checked(second) }
    }

    private static func checked(_ address: String) throws(Problem) -> String {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowercased = address.lowercased()
        guard !lowercased.hasPrefix("http://") else { throw .insecure }
        guard lowercased.hasPrefix("https://"), address.count <= 2000,
            address.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
        else { throw .address }
        // Not in the name of the site: the words would choose where they go.
        let rest = address.dropFirst("https://".count), site = rest.prefix { !"/?#".contains($0) }
        guard !site.contains("%"), !site.contains("@"), !site.contains("\\") else { throw .address }
        guard rest.dropFirst(site.count).contains(blank) else { throw .blank }
        guard let url = URL(string: address.replacingOccurrences(of: blank, with: "x")), url.host()?.isEmpty == false else {
            throw .address
        }
        return address
    }

    private enum CodingKeys: CodingKey { case id, name, address, ownSuggestions }

    /// A file can be changed by anybody, so it is checked again.
    public init(from decoder: any Decoder) throws {
        let file = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: file.decode(String.self, forKey: .id), name: file.decode(String.self, forKey: .name),
            address: file.decode(String.self, forKey: .address))
        // A bad one takes only the suggestions with it.
        ownSuggestions = (try? file.decode(String.self, forKey: .ownSuggestions)).flatMap { try? Self.checked($0) }
    }
}

/// The search engine of a profile, and those its person added.
public struct SearchChoice: Equatable, Sendable, Codable {
    /// Nil until the person has chosen.
    private var chosen: String?
    public private(set) var own: [SearchEngine] = []
    /// Whether the engine gets the words while they are typed. Nil for who chose one before that existed: they hear of it
    /// first.
    public private(set) var suggests: Bool?
    /// What Return does with words.
    public var returns = ReturnRule.automatic

    public mutating func suggest(_ isOn: Bool) { suggests = isOn }

    /// The engine to ask, once the person knows about it.
    public var suggesting: SearchEngine? {
        guard suggests != false, let engine, case .address = engine.offer else { return nil }
        return engine
    }

    public init(_ engine: SearchEngine? = nil) { chosen = engine?.id }

    public var all: [SearchEngine] { SearchEngine.ready + own }
    public var engine: SearchEngine? { all.first { $0.id == chosen } }

    @discardableResult
    public mutating func choose(_ id: SearchEngine.ID) -> Bool {
        guard all.contains(where: { $0.id == id }) else { return false }
        chosen = id
        return true
    }

    /// Adds one or changes the one with the same id.
    public mutating func keep(_ engine: SearchEngine) {
        guard !engine.isReady else { return }
        if let index = own.firstIndex(where: { $0.id == engine.id }) { own[index] = engine } else { own.append(engine) }
    }

    /// The one in use stays until another is chosen.
    public mutating func remove(_ id: SearchEngine.ID) { if id != chosen { own.removeAll { $0.id == id } } }

    /// Undo of that.
    public mutating func putBack(from old: Self) { own.putBack(from: old.own, \.id) }

    private enum CodingKeys: CodingKey { case chosen, own, suggests, returns }

    public init(from decoder: any Decoder) throws {
        let file = try decoder.container(keyedBy: CodingKeys.self)
        // One that is broken takes none of the others with it.
        own = ((try? file.decode([Checked].self, forKey: .own)) ?? []).compactMap(\.engine).filter { !$0.isReady }
        chosen = try? file.decode(String.self, forKey: .chosen)
        // What cannot be read is no yes.
        suggests = file.contains(.suggests) ? (try? file.decode(Bool.self, forKey: .suggests)) ?? false : nil
        returns = (try? file.decode(ReturnRule.self, forKey: .returns)) ?? .automatic
    }

    private struct Checked: Decodable {
        let engine: SearchEngine?
        init(from decoder: any Decoder) throws { engine = try? SearchEngine(from: decoder) }
    }
}
