import Foundation

/// A question of the engine that has steps: signing in with a passkey, or the choice of a device. Only the person answers
/// it. AI has no way to.
public struct PageSheet: Equatable, Decodable, Sendable {
    public enum Kind: String, Decodable, Sendable {
        case passkey, device
        /// Whether a new one is kept here, and which one of ours signs in. The words are ours: `title` is the site and
        /// `detail` the account.
        case newPasskey, ownPasskey
    }
    public enum Field: String, Decodable, Sendable {
        /// The number of a security key.
        case pin
        /// A new one, typed twice.
        case newPin
    }
    public struct Row: Equatable, Decodable, Sendable {
        public enum Kind: String, Decodable, Sendable { case phone, key, mac, passkey, password, device }
        public var title: String
        public var detail: String
        public var kind: Kind
        public var isConnected: Bool?
        public init(title: String, detail: String = "", kind: Kind) {
            (self.title, self.detail, self.kind) = (title, detail, kind)
        }
    }

    public var kind: Kind
    public var title: String
    public var detail: String?
    public var problem: String?
    public var isBusy: Bool?
    /// macOS asks in a window of its own.
    public var isElsewhere: Bool?
    /// The passkey is only on this Mac.
    public var staysHere: Bool?
    /// The page, when it is not from the site of the passkey.
    public var caller: String?
    /// The names of the buttons that are there.
    public var accept: String?
    public var canAccept: Bool?
    public var cancel: String?
    public var other: String?
    public var field: Field?
    /// For the camera of a phone.
    public var code: String?
    public var rows: [Row]

    public init(kind: Kind, title: String, rows: [Row] = []) { (self.kind, self.title, self.rows) = (kind, title, rows) }

    public enum Answer: Equatable {
        case row(Int), accept(Secret), other, cancel
    }
}

/// A page whose engine asks such questions.
public protocol SheetPage: PageEngine {
    func reply(_ answer: PageSheet.Answer, to sheet: UInt64)
}
