import Foundation

/// A link to a call that stands in an event. Whoever sends an invitation writes it, so it is treated like a link on a
/// hostile page: only an address that is exactly one of a service we know counts, and the service is named by us.
public struct CallLink: Equatable, Sendable {
    public let service: String
    public let url: URL

    private struct Service {
        var name: String
        /// The whole host, or an ending that begins with a dot.
        var hosts: [String]
        /// The path begins with one of them, and goes on after it.
        var paths: [String]
        /// A service whose rooms stand right after its name.
        var room: Room?

        /// Never any path: some of them send on to another site.
        enum Room {
            /// "/abc-defg-hij"
            case code
            /// "/tide-watch"
            case word

            func fits(_ path: String) -> Bool {
                switch self {
                case .code: path.wholeMatch(of: /\/[a-z]{3}-[a-z]{4}-[a-z]{3}/) != nil
                case .word: path.wholeMatch(of: /\/[A-Za-z0-9_-]{3,}/) != nil
                }
            }
        }
    }

    private static let services = [
        Service(name: "Google Meet", hosts: ["meet.google.com"], paths: ["/lookup/"], room: .code),
        Service(name: "Zoom", hosts: ["zoom.us", ".zoom.us"], paths: ["/j/", "/my/", "/w/", "/s/", "/wc/"]),
        Service(
            name: "Microsoft Teams", hosts: ["teams.microsoft.com", "teams.cloud.microsoft"],
            paths: ["/l/meetup-join/", "/meet/"]),
        Service(name: "Microsoft Teams", hosts: ["teams.live.com"], paths: ["/meet/"]),
        Service(name: "Webex", hosts: [".webex.com"], paths: ["/meet/", "/join/", "/webappng/", "/wbxmjs/"]),
        Service(name: "FaceTime", hosts: ["facetime.apple.com"], paths: ["/join"]),
        Service(name: "Whereby", hosts: ["whereby.com"], paths: [], room: .word),
        Service(name: "Jitsi Meet", hosts: ["meet.jit.si"], paths: [], room: .word),
        Service(name: "Slack", hosts: ["app.slack.com"], paths: ["/huddle/"]),
    ]

    /// Nil for everything else, also for an address that only looks like one of them.
    public init?(_ url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false), parts.scheme?.lowercased() == "https",
            parts.user == nil, parts.password == nil, parts.port == nil, let host = parts.host?.lowercased(),
            host.utf8.allSatisfy({ $0 < 128 }), !host.hasPrefix("xn--"), !host.contains(".xn--"), !host.hasSuffix(".")
        else { return nil }
        let path = parts.path
        guard !path.contains("//"), !path.contains("/.."), !path.contains("\\") else { return nil }
        let service = Self.services.first { service in
            service.hosts.contains { $0.hasPrefix(".") ? host.hasSuffix($0) && host.count > $0.count : host == $0 }
                && (service.room?.fits(path) == true
                    || service.paths.contains { path.hasPrefix($0) && (path.count > $0.count || $0 == "/join") })
        }
        guard let service, path.count > 1 else { return nil }
        (self.service, self.url) = (service.name, url)
    }

    /// The first one, in the order in which calendars write it down: the link of the event, its place, its notes.
    public static func first(in url: URL?, _ place: String?, _ notes: String?) -> CallLink? {
        if let url, let link = CallLink(url) { return link }
        for text in [place, notes] {
            guard let text else { continue }
            // Notes can be a whole newsletter.
            for match in text.prefix(20_000).matches(of: #/https://[^\s<>"'()\[\]]+/#).prefix(50) {
                var address = Substring(match.output)
                while let last = address.last, ".,;:!?".contains(last) { address.removeLast() }
                if let url = URL(string: String(address)), let link = CallLink(url) { return link }
            }
        }
        return nil
    }
}
