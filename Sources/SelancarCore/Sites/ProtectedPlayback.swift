import Foundation

/// Sites whose video or music only plays with the web engine of the system. One file in Selancar's repository,
/// lists/protected-playback.json: a copy is part of the app, and a newer one can be fetched.
///
/// It only chooses the engine. Nothing in it is run, and nobody signs in with it.
public struct PlaybackList: Equatable, Sendable {
    /// Of the file. Another one belongs to another version of Selancar.
    public static let format = 1
    public static let maximumSize = 64 * 1_024
    /// Grows with every change.
    public private(set) var number = 0
    /// Exact addresses of players that were seen playing on this system.
    public private(set) var hosts: Set<String> = []

    public init() {}

    public enum Problem: Error, Equatable { case tooBig, unreadable, format, number, site(String) }

    private struct File: Decodable {
        struct Site: Decodable {
            var host: String, systems: [String], played: String
        }
        var format: Int, number: Int, sites: [Site]
    }

    /// All of it, or nothing: a file with one wrong line was not made with care.
    public init(_ data: Data, system: String = "mac") throws(Problem) {
        guard data.count <= Self.maximumSize else { throw .tooBig }
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { throw .unreadable }
        guard file.format == Self.format else { throw .format }
        guard file.number > 0 else { throw .number }
        var seen: Set<String> = []
        for site in file.sites {
            let isDay = site.played.wholeMatch(of: /20\d\d-[01]\d-[0-3]\d/) != nil
            guard Self.isExact(site.host), seen.insert(site.host).inserted, isDay, !site.systems.isEmpty,
                site.systems.allSatisfy(["mac", "windows"].contains)
            else { throw .site(site.host) }
        }
        number = file.number
        hosts = Set(file.sites.filter { $0.systems.contains(system) }.map(\.host))
    }

    /// The whole name of one computer: "open.spotify.com". No pattern, address, port or number.
    static func isExact(_ host: String) -> Bool {
        guard host.count <= 253, host == host.lowercased(), let url = URL(string: "https://\(host)/"), url.host() == host else {
            return false
        }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count >= 2 && parts.last?.contains(where: \.isLetter) == true
            && parts.allSatisfy { part in
                !part.isEmpty && !part.hasPrefix("-") && !part.hasSuffix("-")
                    && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            }
    }
}

/// What a person chose for sites with protected playback, and what they have already seen of it. Kept with the profile.
public struct PlaybackChoices: Codable, Equatable, Sendable {
    /// By host. True opens it with protected playback, false normally. This wins over every list.
    public private(set) var own: [String: Bool] = [:]
    /// Hosts of the list that were opened like that. They stay so when they leave the list, because the person has signed
    /// in there.
    public private(set) var used: Set<String> = []

    public init() {}

    /// What was typed: an address, or only its host. Nil for anything that is not one site.
    public static func host(from text: String) -> String? {
        var text = text.trimmingCharacters(in: .whitespaces).lowercased()
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), url.scheme == "https" || url.scheme == "http", let host = url.host(),
            PlaybackList.isExact(host)
        else { return nil }
        return host
    }

    public mutating func choose(_ isProtected: Bool, _ host: String) { own[host] = isProtected }
    /// The list decides again, or nothing.
    public mutating func forget(_ host: String) {
        own[host] = nil
        used.remove(host)
    }
    public mutating func use(_ host: String) { used.insert(host) }
}

/// Which engine opens an address.
public enum PlaybackPlan: Equatable, Sendable {
    case normal, protected
    /// The list has it, and nobody was there yet. Whoever has sign-ins in the normal engine keeps them and is asked.
    case protectedUnlessSignedIn

    public init(_ url: URL, list: PlaybackList, choices: PlaybackChoices) {
        // Protected playback itself needs a secure connection.
        guard url.scheme?.lowercased() == "https", url.port == nil || url.port == 443, let host = url.host()?.lowercased()
        else {
            self = .normal
            return
        }
        if let own = choices.own[host] {
            self = own ? .protected : .normal
        } else if choices.used.contains(host) {
            self = .protected
        } else {
            self = list.hosts.contains(host) ? .protectedUnlessSignedIn : .normal
        }
    }

    /// Whether a link the person clicked in a page with protected playback leaves it. The way to sign in often leads over
    /// other sites and back, so only a link on the player itself does.
    /// - Parameter player: The host the tab was opened for.
    public static func leaves(_ link: URL, from page: URL?, player: String) -> Bool {
        guard let page, page.host()?.lowercased() == player else { return false }
        return !link.isSameSite(as: page)
    }
}
