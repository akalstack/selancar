import Foundation

/// Where Selancar may sign in for AI, and what has to be hidden afterwards. Only rules, without a page and without a password
/// that is kept.
public enum SignInRules {
    /// Shorter ones are in too many other words to be hidden well.
    public static let shortest = 6
    /// Wrong passwords lock an account.
    public static let mostTries = 2

    /// "https://example.com", with a port that is not the usual one. Nil for whatever is no secure page of a site, such as
    /// plain http, a file, an app, or a name and password in the address.
    public static func origin(of url: URL?) -> String? {
        guard let url, url.scheme?.lowercased() == "https", url.user() == nil, url.password() == nil,
            let host = url.host()?.lowercased(), !host.isEmpty
        else { return nil }
        let port = url.port.flatMap { $0 == 443 ? nil : ":\($0)" } ?? ""
        return "https://\(host)\(port)"
    }

    /// Whether a login was saved for exactly this page. A part of the site, a sister or a window of the server that asks for
    /// a password is another place.
    public static func fits(_ savedFor: String, _ page: URL?) -> Bool {
        guard let saved = URL(string: savedFor), ["", "/"].contains(saved.path()), let mine = origin(of: page) else {
            return false
        }
        return origin(of: saved) == mine
    }

    /// Where a form may send a password from this page.
    public static func maySend(to target: String, from page: URL) -> Bool {
        guard let url = URL(string: target), origin(of: url) != nil else { return false }
        return url.isSameSite(as: page)
    }

    // MARK: Lookalikes

    /// The saved site that this address could be taken for, such as "paypal.com" for "paypa1.com" or
    /// "paypal.com.login.example". Nil when there is none, and for parts of a saved site.
    public static func lookalike(of page: URL, among saved: [String]) -> String? {
        guard let host = page.host()?.lowercased() else { return nil }
        let mine = plain(host)
        for text in saved {
            guard let site = URL(string: text), let name = site.host()?.lowercased(), name.contains("."), name != host,
                !site.isSameSite(as: page)
            else { continue }
            let short = name.hasPrefix("www.") ? String(name.dropFirst(4)) : name, theirs = plain(short)
            let label = theirs.split(separator: ".").first.map(String.init) ?? theirs
            let isInside =
                mine.contains(theirs)
                || label.count > 4 && mine.split(whereSeparator: { ".-".contains($0) }).contains(Substring(label))
            let bare = mine.hasPrefix("www.") ? String(mine.dropFirst(4)) : mine
            if isInside || theirs.count > 5 && distance(bare, theirs) <= (theirs.count > 10 ? 2 : 1) { return short }
        }
        return nil
    }

    /// Letters that look the same become one.
    private static func plain(_ host: String) -> String {
        let shown = URL(string: "https://\(host)")?.host(percentEncoded: false) ?? host
        var text = shown.applyingTransform(.toLatin, reverse: false) ?? shown
        text = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
        for (look, letter) in [("rn", "m"), ("vv", "w"), ("0", "o"), ("1", "l"), ("i", "l"), ("5", "s"), ("3", "e")] {
            text = text.replacing(look, with: letter)
        }
        return text
    }

    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard abs(a.count - b.count) < 3, !a.isEmpty, !b.isEmpty else { return 9 }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var corner = row[0]
            row[0] = i
            for j in 1...b.count {
                let above = row[j]
                row[j] = a[i - 1] == b[j - 1] ? corner : min(corner, above, row[j - 1]) + 1
                corner = above
            }
        }
        return row[b.count]
    }

    // MARK: Hiding

    /// Every way in which a page or an address is likely to say a password again. The longest first.
    public static func forms(of password: String, username: String) -> [String] {
        let bytes = Data(password.utf8), pair = Data("\(username):\(password)".utf8)
        var all: Set<String> = [password, password.lowercased(), password.uppercased(), String(password.reversed())]
        for data in [bytes, pair, Data(String(password.reversed()).utf8)] {
            let text = data.base64EncodedString(), bare = text.replacing("=", with: "")
            all.formUnion([text, bare, bare.replacing("+", with: "-").replacing("/", with: "_")])
        }
        // Also when it stands in the middle of something longer: without the letters that share their bits with others.
        for shift in 0...2 {
            let text = (Data(count: shift) + bytes).base64EncodedString().replacing("=", with: "")
            let inner = text.dropFirst([0, 2, 3][shift]).dropLast((shift + bytes.count) % 3 == 0 ? 0 : 1)
            if inner.count >= shortest { all.insert(String(inner)) }
        }
        let hex = bytes.map { String(format: "%02x", $0) }
        all.formUnion([hex.joined(), hex.joined().uppercased(), hex.joined(separator: " ")])
        var plain = CharacterSet.alphanumerics
        plain.insert(charactersIn: "-._~")
        if let text = password.addingPercentEncoding(withAllowedCharacters: plain) {
            all.formUnion([text, text.replacing("%20", with: "+")])
        }
        all.insert(
            password.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
                .replacing("\"", with: "&quot;").replacing("'", with: "&#39;"))
        all.insert(password.replacing("\\", with: "\\\\").replacing("\"", with: "\\\""))
        for between in [" ", "-", ".", ",", ", ", "_", "|"] { all.insert(password.map(String.init).joined(separator: between)) }
        return all.filter { $0.count >= shortest }.sorted { ($0.count, $0) > ($1.count, $1) }
    }

    public static func hide(_ secrets: [String], in text: String) -> String {
        secrets.reduce(text) { $0.contains($1) ? $0.replacing($1, with: "(hidden)") : $0 }
    }
}

/// The person lets Selancar sign in for AI on one site, with one login.
public struct SignInPermission: Codable, Equatable, Hashable, Identifiable, Sendable {
    /// As in "https://example.com".
    public var site: String
    public var username: String
    public var since: Date
    /// The site did not take the login the last time.
    public var wasRefused: Bool?
    public var id: String { "\(site) \(username)" }

    public init(site: String, username: String, since: Date) { (self.site, self.username, self.since) = (site, username, since) }

    public func covers(_ page: URL?) -> Bool { SignInRules.fits(site, page) }
    public var isDelicate: Bool { DelicateSites.has(URL(string: site)) }
}

/// One time that Selancar signed in for AI. It has no name and no password.
public struct SignInUse: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var site: String
    public var at: Date
    /// The chat or the routine.
    public var chat: String
    public var worked: Bool

    public init(site: String, at: Date, chat: String, worked: Bool) {
        (self.site, self.at, self.chat, self.worked) = (site, at, chat, worked)
    }
}
