import Foundation

/// Decides what typed text means: an address to open, or words to search for.
public enum AddressInput: Equatable, Sendable {
    case address(URL)
    case search(String, URL)

    public var url: URL {
        switch self {
        case .address(let url), .search(_, let url): url
        }
    }

    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let url = Self.address(from: text) {
            self = .address(url)
        } else {
            self = .search(text, Self.searchURL(for: text))
        }
    }

    public static func searchURL(for text: String) -> URL {
        var components = URLComponents(string: "https://duckduckgo.com/")!
        components.queryItems = [URLQueryItem(name: "q", value: text)]
        // URLComponents leaves "+" alone, but search engines read it as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url!
    }

    private static func address(from text: String) -> URL? {
        guard text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }

        // Only schemes that show a page. "javascript:" and "data:" typed or pasted here become a search.
        let lowercased = text.lowercased()
        if lowercased.hasPrefix("https://") || lowercased.hasPrefix("http://") {
            guard let url = URL(string: text), let host = url.host(), !host.isEmpty else { return nil }
            return url
        }
        if lowercased.hasPrefix("file:///") { return URL(string: text) }
        if lowercased == "about:blank" { return URL(string: "about:blank") }

        let end = text.firstIndex { "/?#".contains($0) } ?? text.endIndex
        let authority = text[..<end]
        guard !authority.isEmpty, !authority.contains("@") else { return nil }

        let parts = authority.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count <= 2 else { return nil }
        if parts.count == 2 {
            guard let port = Int(parts[1]), (1...65535).contains(port) else { return nil }
        }
        let host = parts[0].lowercased()
        if host == "localhost" || host.hasSuffix(".localhost") || isIPv4(host) {
            return URL(string: "http://" + text)
        }
        guard isDomain(host), let ending = host.split(separator: ".").last.map(String.init) else { return nil }
        // Names on the home or office network have no certificate.
        if localEndings.contains(ending) { return URL(string: "http://" + text) }
        // A path, a port or "www." says it is a page. A bare "a.b" has to look like one.
        let isClear = end != text.endIndex || parts.count == 2 || host.hasPrefix("www.")
        guard isClear || (isKnownEnding(ending) && !isFileName(String(authority), ending: ending)) else { return nil }
        return URL(string: "https://" + text)
    }

    private static let localEndings: Set<String> = ["local", "localhost", "test", "internal", "lan", "home"]

    /// Common endings with more than two letters. All two-letter endings are countries. An address with a
    /// rarer ending still opens with "https://", "www." or a path.
    private static let endings: Set<String> = [
        "com", "org", "net", "edu", "gov", "mil", "int", "info", "biz", "name", "pro", "app", "dev", "xyz", "online", "site",
        "shop", "store", "tech", "blog", "cloud", "page", "web", "wiki", "news", "live", "world", "life", "space", "design",
        "studio", "agency", "digital", "media", "email", "game", "games", "art", "music", "video", "film", "jobs", "mobi",
        "travel", "museum", "aero", "asia", "coop", "academy", "school", "health", "care", "bank", "money", "finance", "fund",
        "social", "chat", "community", "network", "systems", "software", "solutions", "services", "support", "tools", "run",
        "build", "codes", "code", "land", "house", "city", "earth", "eco", "green", "energy", "zone", "today", "team",
        "work", "works", "company", "global", "group", "club", "fun", "one", "top", "vip", "link", "click", "events",
        "photos", "photography", "gallery", "fashion", "style", "fit", "yoga", "coffee", "pizza", "beer", "restaurant",
        "surf", "beach", "bike", "cars", "auto", "google", "apple", "microsoft", "amazon", "zip", "mov", "ventures", "vc",
        "capital", "exchange", "market", "marketing", "press", "review", "reviews", "guide", "how", "foo", "new", "day",
    ]

    private static func isKnownEnding(_ ending: String) -> Bool {
        endings.contains(ending) || ending.count == 2 || ending.hasPrefix("xn--") || !ending.allSatisfy(\.isASCII)
    }

    private static let fileOnlyEndings: Set<String> = ["ts", "js", "cs", "hs", "kt", "rb", "gz", "go"]
    /// File types that are also countries or public endings.
    private static let fileOrSiteEndings: Set<String> = [
        "md", "py", "rs", "sh", "pl", "cc", "ps", "ml", "mk", "zip", "mov", "app", "so",
    ]

    /// "report.pdf" and "README.md" are files, "bun.sh" and "docs.rs" are sites.
    private static func isFileName(_ name: String, ending: String) -> Bool {
        if fileOnlyEndings.contains(ending) { return true }
        guard fileOrSiteEndings.contains(ending) else { return false }
        let stem = name.dropLast(ending.count + 1)
        let common: Set<String> = [
            "readme", "main", "index", "setup", "install", "test", "tests", "app", "lib", "mod", "license", "changelog",
            "config", "script", "run", "build", "utils", "server", "todo", "notes", "makefile", "archive", "backup", "agents",
            "claude",
        ]
        return common.contains(stem.lowercased()) || stem.contains("_") || stem.contains(where: \.isUppercase)
    }

    private static func isIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4
            && parts.allSatisfy { part in
                part.allSatisfy(\.isASCII) && UInt8(part) != nil
            }
    }

    private static func isDomain(_ host: String) -> Bool {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, let last = labels.last, last.count >= 2 else { return false }
        guard last.allSatisfy(\.isLetter) || last.hasPrefix("xn--") else { return false }
        return labels.allSatisfy { label in
            !label.isEmpty && !label.hasPrefix("-") && !label.hasSuffix("-")
                && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        }
    }
}

extension URL {
    /// The short form shown when the address bar is closed: the site, without "www.".
    public var siteName: String {
        if isFileURL { return lastPathComponent }
        // Letters of other alphabets as "xn--…", which cannot pass for another name.
        guard let host = host(percentEncoded: false), !host.isEmpty else { return absoluteString }
        let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return port.map { "\(site):\($0)" } ?? site
    }

    /// mail.example.com and example.com belong together. A short name before a country, as in example.co.uk, is part of
    /// the ending. An estimate, until the engine brings the full list of endings.
    public func isSameSite(as other: URL) -> Bool {
        guard let mine = mainDomain, let theirs = other.mainDomain else { return self == other }
        return mine == theirs
    }

    private var mainDomain: String? {
        guard let host = host()?.lowercased(), !host.isEmpty else { return nil }
        let parts = host.split(separator: ".")
        if parts.last?.allSatisfy(\.isNumber) == true || host.contains(":") { return host }
        let hasLongEnding = parts.count > 2 && parts[parts.count - 1].count == 2 && parts[parts.count - 2].count <= 3
        return parts.suffix(hasLongEnding ? 3 : 2).joined(separator: ".")
    }
}

extension URL {
    /// Others on the way can read and change this page. Pages from this Mac are left out.
    public var isInsecure: Bool {
        guard scheme?.lowercased() == "http", let host = host()?.lowercased() else { return false }
        return !(host == "localhost" || host.hasSuffix(".localhost") || host.hasPrefix("127.") || host == "::1")
    }
}

extension String {
    /// The letter that stands for a site without its icon: "W" for en.wikipedia.org. Other names give their first letter.
    public var siteLetter: String {
        var parts = split(separator: " ").count == 1 ? split(separator: ".") : []
        let short: Set<Substring> = ["co", "com", "ac", "gov", "go", "or", "org", "net", "edu", "sch", "web", "my"]
        if parts.count > 2, parts.last?.count == 2, short.contains(parts[parts.count - 2]) { parts.removeLast() }
        let isName = parts.count > 1 && parts.last?.allSatisfy(\.isLetter) == true
        return (isName ? String(parts[parts.count - 2]) : self).prefix(1).uppercased()
    }
}
