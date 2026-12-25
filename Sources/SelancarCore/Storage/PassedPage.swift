import Foundation

/// When a tab came to a page. One that sends on to another site at once was only passed on the way.
public struct Arrival: Equatable, Sendable {
    public var url: URL
    public var time: Date
    /// Nobody reads a page and goes to another site in less.
    static let shortest: TimeInterval = 3

    public init(url: URL, time: Date = .now) { (self.url, self.time) = (url, time) }

    public func wasPassed(to next: URL?, at now: Date = .now) -> Bool {
        guard let there = next?.host(), let here = url.host(), there != here else { return false }
        return now.timeIntervalSince(time) < Self.shortest
    }
}

extension URL {
    private static let signInHosts: Set = ["accounts", "login", "signin", "auth", "sso", "oauth", "idp"]
    private static let signInPaths: Set = [
        "login", "signin", "logon", "servicelogin", "oauth", "oauth2", "authorize", "sso", "saml", "saml2",
    ]

    /// A page to sign in on the way to somewhere else. Judged by the address alone, for what is offered before typing.
    public var isSignIn: Bool {
        let labels = (host() ?? "").lowercased().split(separator: ".")
        if labels.count > 2, Self.signInHosts.contains(String(labels[0])) { return true }
        return pathComponents.contains { part in
            Self.signInPaths.contains(part.lowercased().filter { $0 != "-" && $0 != "_" })
        }
    }
}
