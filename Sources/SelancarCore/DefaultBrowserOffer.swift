import Foundation

/// What the new tab says about the default browser, for all profiles of this Mac together.
public struct DefaultBrowserOffer: Codable, Equatable, Sendable {
    /// The browser that was the default before.
    public struct Earlier: Codable, Equatable, Sendable {
        public var name: String
        public var id: String
        public init(name: String, id: String) { (self.name, self.id) = (name, id) }
    }

    public enum Line: Equatable, Sendable {
        /// Selancar is not the default. It says so quietly, until somebody closes the line.
        case offer
        /// The week is over.
        case keep(Earlier)
    }

    public static let week: TimeInterval = 7 * 24 * 60 * 60

    /// Closed, or answered. It never comes back by itself.
    public private(set) var isClosed = false
    public private(set) var earlier: Earlier?
    /// When the week began.
    public private(set) var since: Date?

    public init() {}

    public var isTrying: Bool { since != nil && earlier != nil }
    public var ends: Date? { since?.addingTimeInterval(Self.week) }

    /// - Parameters:
    ///   - isMine: Selancar is the default now.
    ///   - isThere: The earlier browser is still on this Mac.
    public func line(isMine: Bool, isThere: Bool, at now: Date) -> Line? {
        if let earlier, let ends {
            // Changed somewhere else, or nothing to go back to: then there is nothing to ask.
            return isMine && isThere && now >= ends ? .keep(earlier) : nil
        }
        return isMine || isClosed ? nil : .offer
    }

    /// Only after macOS made Selancar the default. Whoever says no there has not begun anything.
    public mutating func begin(after earlier: Earlier, at now: Date) { (self.earlier, since) = (earlier, now) }

    /// Kept, gone back, or closed.
    public mutating func close() { (isClosed, earlier, since) = (true, nil, nil) }

    /// The default was changed elsewhere during the week. That is an answer too.
    public mutating func notice(isMine: Bool) { if isTrying, !isMine { close() } }
}
