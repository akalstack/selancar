import Foundation

/// An address cut into the parts that can stand for something: the pieces of its path, then the values after "?".
public struct AddressParts: Hashable, Sendable {
    /// With the port, such as "https://example.com:8443".
    let base: String
    /// As they stand in the address. A date over three pieces, "2026/12/24", is one part.
    let path: [String]
    let endsWithSlash: Bool
    let query: [Item]

    struct Item: Hashable, Sendable {
        let key: String
        let value: String?
    }

    /// Nil for everything that is no plain https address.
    public init?(_ url: URL) {
        guard url.scheme?.lowercased() == "https", let host = url.host()?.lowercased(), !host.isEmpty, url.user() == nil,
            url.password() == nil, let parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
            // Where an app keeps its place behind "#", the rest says nothing.
            parts.percentEncodedFragment.map({ !$0.hasPrefix("/") && !$0.hasPrefix("!") }) ?? true
        else { return nil }
        base = "https://" + host + (url.port.map { ":\($0)" } ?? "")
        let all = parts.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false).dropFirst().map(String.init)
        endsWithSlash = all.last == ""
        var pieces = endsWithSlash ? Array(all.dropLast()) : all
        guard !pieces.contains("") else { return nil }
        if pieces.count > 2 {
            for i in 0...(pieces.count - 3) where QuickLink.dateFormat(of: pieces[i...i + 2].joined(separator: "/")) != nil {
                pieces.replaceSubrange(i...i + 2, with: [pieces[i...i + 2].joined(separator: "/")])
                break
            }
        }
        path = pieces
        query = (parts.percentEncodedQuery ?? "").split(separator: "&").map { item in
            let pair = item.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            return Item(key: pair[0], value: pair.count > 1 ? pair[1] : nil)
        }
    }

    public var count: Int { path.count + query.count }
    var host: String { String(base.dropFirst("https://".count)) }

    /// "shop" of "www.shop.example".
    var siteLabel: String {
        let labels = host.split(separator: ":")[0].split(separator: ".").map(String.init)
        return labels.first { !["www", "m", "app"].contains($0) } ?? labels.first ?? ""
    }

    /// What stands there, in readable letters.
    public func text(_ index: Int) -> String {
        if path.indices.contains(index) { return path[index].removingPercentEncoding ?? path[index] }
        let value = query[index - path.count].value ?? ""
        return value.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? value
    }

    /// The name before "=". Nil in the path.
    public func key(_ index: Int) -> String? {
        index < path.count ? nil : query[index - path.count].key.removingPercentEncoding ?? query[index - path.count].key
    }

    /// The address with blanks at these parts, in the order of the address.
    /// - Parameter last: Leaves out everything behind this part, and all other values.
    func template(_ blanks: [Int], endingAt last: Int? = nil) -> String {
        let order = blanks.sorted()
        func piece(_ index: Int, _ text: String) -> String { order.firstIndex(of: index).map { "{\($0 + 1)}" } ?? text }
        let kept = last.map { min($0 + 1, path.count) } ?? path.count
        var address = base + "/" + path.prefix(kept).enumerated().map { piece($0, $1) }.joined(separator: "/")
        if endsWithSlash, !path.isEmpty, last == nil || last! >= path.count { address += "/" }
        let items = query.enumerated().filter { last == nil || $0.offset + path.count == last }
            .map { offset, item in item.key + (item.value.map { "=" + piece(offset + path.count, $0) } ?? "") }
        return items.isEmpty ? address : address + "?" + items.joined(separator: "&")
    }

    /// Two addresses can only follow one pattern when they have the same shape.
    var shape: String {
        "\(base) \(path.count) \(endsWithSlash) " + query.map { $0.key + ($0.value == nil ? "" : "=") }.joined(separator: "&")
    }

    public func isLike(_ other: URL) -> Bool { AddressParts(other).map { $0.shape == shape && !$0.looksSecret } ?? false }

    // MARK: What must not be kept

    private static let secretWords: Set<String> = [
        "login", "signin", "signup", "logout", "sso", "oauth", "oauth2", "auth", "authorize", "saml", "password", "passwords",
        "passwort", "reset", "recover", "recovery", "verify", "verification", "confirm", "invite", "invitation", "magic",
        "activate", "unsubscribe", "session", "sessions", "2fa", "otp", "token", "tokens", "secret", "secrets", "register",
    ]
    private static let secretKeys: Set<String> = [
        "token", "key", "code", "secret", "password", "pwd", "pass", "sig", "signature", "session", "sessionid", "sid", "auth",
        "state", "nonce", "ticket", "otp", "hash", "jwt", "apikey", "credential",
    ]

    /// Signing in, a new password, an invitation, or a long row of signs that may be a key.
    public var looksSecret: Bool {
        func words(_ text: String) -> [String] {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        if path.contains(where: { !words($0).filter(Self.secretWords.contains).isEmpty && $0.count < 40 }) { return true }
        if query.contains(where: { item in
            let key = words(item.key)
            return !key.filter(Self.secretKeys.contains).isEmpty || Self.secretKeys.contains(key.joined())
        }) {
            return true
        }
        return (0..<count).contains { Self.isRandom(text($0)) && text($0).count >= 20 }
    }

    /// "a8f3k2l9x0" and not "summer-2026".
    static func isRandom(_ text: String) -> Bool {
        text.split { "-_. ".contains($0) }.contains { word in
            guard word.count >= 8 else { return false }
            let digits = word.filter(\.isNumber).count, letters = word.filter(\.isLetter).count
            // Digits between letters again and again, or large letters in the middle of many.
            var changes = 0
            for (a, b) in zip(word, word.dropFirst()) where a.isNumber != b.isNumber { changes += 1 }
            let large = word.dropFirst().filter(\.isUppercase).count, small = word.filter(\.isLowercase).count
            return digits > 0 && letters > 0 && changes > 1 || word.count >= 16 && large > 2 && small > 2
        }
    }
}

extension URL {
    /// The page of what somebody searched for on a site, but not on a search engine.
    public var searchesItsSite: Bool {
        guard searchWords == nil, let parts = AddressParts(self) else { return false }
        return (0..<parts.count).contains { parts.key($0).map { QuickLink.searchKeys.contains($0.lowercased()) } ?? false }
    }
}
