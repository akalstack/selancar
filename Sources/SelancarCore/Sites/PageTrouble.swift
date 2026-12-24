/// Why a page could not be shown, as far as it matters to a person.
public enum PageTrouble: CaseIterable, Sendable {
    /// This Mac has no connection.
    case offline
    /// No site has this name.
    case notFound
    /// The site is known, and does not answer.
    case silent
    /// It could not be made sure that this is the real site.
    case notPrivate
    case crashed
    case other

    /// - Parameter reason: What the engine said: a name such as "ERR_TIMED_OUT", or a sentence of macOS.
    /// - Parameter sentence: What macOS says for one of its numbers, in the language of the person.
    public init(reason: String, sentence: (Int) -> String?) {
        if let name = Self.name(in: reason) {
            self = Self.named(name)
        } else {
            self = Self.numbers.first { $0.1.contains { sentence($0) == reason } }?.0 ?? .other
        }
    }

    /// The name Chromium has for it. It helps whoever looks for more.
    public static func name(in reason: String) -> String? {
        guard let start = reason.range(of: "ERR_")?.lowerBound else { return nil }
        return String(reason[start...].prefix { $0.isASCII && ($0.isUppercase || $0.isNumber || $0 == "_") })
    }

    private static func named(_ name: String) -> PageTrouble {
        switch name.dropFirst(4) {
        case "INTERNET_DISCONNECTED": .offline
        case "NAME_NOT_RESOLVED", "NAME_RESOLUTION_FAILED": .notFound
        case "TIMED_OUT", "ADDRESS_UNREACHABLE", "EMPTY_RESPONSE", "NETWORK_CHANGED", "SOCKET_NOT_CONNECTED": .silent
        case let rest where rest.hasPrefix("CONNECTION_"): .silent
        case let rest where rest.hasPrefix("CERT_") || rest.hasPrefix("SSL_") || rest.hasPrefix("BAD_SSL_"): .notPrivate
        default: .other
        }
    }

    /// The numbers of macOS, from NSURLError.
    private static let numbers: [(PageTrouble, [Int])] = [
        (.offline, [-1009]), (.notFound, [-1003, -1006]), (.silent, [-1001, -1004, -1005]),
        (.notPrivate, [-1200, -1201, -1202, -1203, -1204, -1205, -1206]),
    ]
}
