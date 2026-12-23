import Foundation

/// The address as it stands in the open bar. It begins with the name of the site, as in the closed bar, so nothing
/// jumps when the bar opens. What comes before it is kept, and is part of what is copied and opened.
public struct ShownAddress: Equatable, Sendable {
    /// Such as "https://www.", or nothing.
    public let hidden: String
    public let text: String
    private let site: String

    public init(_ url: URL?) {
        let whole = url?.absoluteString ?? ""
        guard let url, let scheme = url.scheme, ["http", "https"].contains(scheme), let host = url.host(), !host.isEmpty,
            whole.hasPrefix(scheme + "://" + host)
        else {
            (hidden, text, site) = ("", whole, "")
            return
        }
        hidden = scheme + "://" + (host.hasPrefix("www.") ? "www." : "")
        text = String(whole.dropFirst(hidden.count))
        site = String(text.prefix { !"/?#".contains($0) })
    }

    /// Whether this still begins with the same site, so that what is hidden still belongs to it.
    public func isKept(in typed: some StringProtocol) -> Bool {
        guard !site.isEmpty, typed.hasPrefix(site) else { return false }
        guard let next = typed.dropFirst(site.count).first else { return true }
        return "/?#".contains(next)
    }

    public func whole(of typed: String) -> String { isKept(in: typed) ? hidden + typed : typed }
}
