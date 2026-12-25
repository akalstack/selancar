import Foundation

/// What the engine wants from the passkeys of a profile. It has checked that `caller` may ask for `site`.
public struct PasskeyQuestion: Decodable, Equatable, Sendable {
    public enum Kind: String, Decodable, Sendable {
        /// Which there are. The person sees nothing of it.
        case look
        /// A new one. The person clicked.
        case make
        /// Sign in with one. The person clicked.
        case use
    }
    public var kind: Kind
    /// The site of the passkey, such as "example.com".
    public var site: String
    /// The address of the page, which can be from a part of that site.
    public var caller: String
    /// Whether the site names the ones it takes.
    public var hasList: Bool?
    public var ids: [Data]?
    /// What the site calls the person.
    public var user: Data?
    public var name: String?
    public var display: String?
    /// Whoever has one of these gets no second one.
    public var excluded: [Data]?
    public var id: Data?
    /// The fingerprint of what the page asked.
    public var hash: Data?

    public init(kind: Kind, site: String, caller: String) { (self.kind, self.site, self.caller) = (kind, site, caller) }
}

/// Nothing in it is a private key.
public struct PasskeyAnswer: Encodable, Equatable, Sendable {
    public struct Found: Encodable, Equatable, Sendable {
        public var id: Data
        public var user: Data
        public var name: String
        public var display: String
        /// When it was made, in words.
        public var detail: String
        public init(id: Data, user: Data, name: String, display: String, detail: String) {
            (self.id, self.user, self.name, self.display, self.detail) = (id, user, name, display, detail)
        }
    }
    public enum Problem: String, Encodable, Sendable {
        /// The person said no, or cannot be asked now.
        case no
        case excluded, failed
    }
    public var problem: Problem?
    public var found: [Found]?
    public var id: Data?
    /// The public half of a new one, as X.509.
    public var key: Data?
    public var data: Data?
    public var signature: Data?
    public var user: Data?
    public var name: String?
    public var display: String?

    public init(problem: Problem? = nil, found: [Found]? = nil) { (self.problem, self.found) = (problem, found) }
}

/// Keeps the passkeys of a profile. It alone sees the private keys, and asks the person who they are.
public protocol PasskeyKeeper: AnyObject {
    /// Whether macOS gives this app a place for them.
    var hasPlace: Bool { get }
    /// - Parameter isPrivate: From a private window, which leaves no trace.
    func answer(_ question: PasskeyQuestion, id: UInt64, isPrivate: Bool) async -> PasskeyAnswer
    /// Nobody waits any more.
    func ended(_ id: UInt64)
}

/// An engine whose sites can use them.
public protocol PasskeyEngine: AnyObject {
    var passkeys: (any PasskeyKeeper)? { get set }
}
