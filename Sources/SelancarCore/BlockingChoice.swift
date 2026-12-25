import Foundation

/// Whether ads and trackers are blocked, and the sites where the person turned that off.
public struct BlockingChoice: Codable, Equatable, Sendable {
    public var isOn = true
    /// Names such as "news.example". Everything below one belongs to it, so "shop.news.example" does too.
    public private(set) var off: Set<String> = []
    /// Sites that may open pages the person did not click, named the same way.
    public private(set) var opens: Set<String> = []

    public init(isOn: Bool = true) { self.isOn = isOn }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = try values.decodeIfPresent(Bool.self, forKey: .isOn) ?? true
        // The engine gets them with commas between them. A changed file must not turn off more than it says.
        off = try values.decodeIfPresent(Set<String>.self, forKey: .off)?.filter(Self.isName) ?? []
        opens = try values.decodeIfPresent(Set<String>.self, forKey: .opens)?.filter(Self.isName) ?? []
    }

    private static func isName(_ text: String) -> Bool {
        !text.isEmpty && !text.hasPrefix(".") && !text.hasSuffix(".")
            && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || ".-_[]:".contains($0)) }
    }

    /// "www." is the same site to everybody. Other parts can belong to somebody else, as on github.io, so they stay.
    public static func name(of url: URL) -> String? {
        guard ["http", "https"].contains(url.scheme?.lowercased()), var host = url.host()?.lowercased() else { return nil }
        if host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("www."), host.dropFirst(4).contains(".") { host.removeFirst(4) }
        return isName(host) ? host : nil
    }

    private func covers(_ site: String, _ host: String) -> Bool { host == site || host.hasSuffix(".\(site)") }

    /// Nil for a page where nothing is ever blocked, such as a file.
    public func blocks(on url: URL) -> Bool? {
        guard isOn, let host = Self.name(of: url) else { return nil }
        return !off.contains { covers($0, host) }
    }

    /// Whether this site may open pages on top of a click. Nil where nothing is held back anyway.
    public func opens(on url: URL) -> Bool? {
        guard blocks(on: url) == true, let host = Self.name(of: url) else { return nil }
        return opens.contains { covers($0, host) }
    }

    public mutating func setOpens(_ mayOpen: Bool, on url: URL) {
        guard let host = Self.name(of: url) else { return }
        if !mayOpen {
            opens = opens.filter { !covers($0, host) }
        } else if opens(on: url) != true {
            opens = opens.filter { !covers(host, $0) }
            opens.insert(host)
        }
    }

    public mutating func set(_ isOn: Bool, on url: URL) {
        guard let host = Self.name(of: url) else { return }
        if isOn {
            // Also the site above it. Otherwise the switch would do nothing.
            off = off.filter { !covers($0, host) }
        } else if blocks(on: url) != false {
            off = off.filter { !covers(host, $0) }
            off.insert(host)
        }
    }
}
