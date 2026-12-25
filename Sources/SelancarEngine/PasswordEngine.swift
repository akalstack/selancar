import Foundation

/// Who saves and fills in the passwords of a profile.
public enum PasswordPlace: String, Codable, CaseIterable, Sendable {
    /// The store of the engine.
    case selancar
    case apple
    case off
}

/// What a page tells about signing in. Nothing of it comes for a page that AI works in.
public enum PasswordEvent {
    /// Names that fit the field the person is in. Nil when the list closes.
    case suggestions(PasswordSuggestions?)
    /// Chosen with the arrow keys, which belong to the page.
    case selected(Int?)
    case asks(PasswordQuestion)
    /// The page is gone, or the person went on.
    case questionEnded(PasswordQuestion.ID)
    /// Only with passwords from elsewhere: the person is in a field for signing in.
    case field(PasswordField)
    /// Only with passwords from elsewhere: they left it, or it moved. Also comes without need.
    case fieldLeft
    /// Only with passwords from elsewhere: a password nobody knows yet was used.
    case sent(SentPassword)
    /// An address or a card that is not saved yet.
    case asksForm(FormQuestion)
    case formQuestionEnded(FormQuestion.ID)
    /// A question with steps. Again with the same number when it goes on.
    case sheet(UInt64, PageSheet)
    case sheetClosed(UInt64)
}

public struct PasswordSuggestions: Equatable {
    public struct Row: Equatable {
        /// Empty when none was saved with the password.
        public var name: String
        public var kind: Kind
        /// A second, quieter text.
        public var detail: String
        public init(name: String, kind: Kind = .password, detail: String = "") {
            (self.name, self.kind, self.detail) = (name, kind, detail)
        }
        public enum Kind {
            case password, passkey
            /// An address, a phone or an email of the person.
            case address
            case card
            /// The site offers it.
            case choice
            /// A one-time code.
            case code
            /// The place of the passwords has to be connected first.
            case connect
        }
    }
    public var rows: [Row]
    /// In the page's view, from its top left corner.
    public var field: CGRect
    public var selected: Int?
    /// Not the list of the engine, which only made room for it.
    public var isFromApple = false
    public init(rows: [Row], field: CGRect) { (self.rows, self.field) = (rows, field) }
}

/// The person signed in with something new. Never the password itself.
public struct PasswordQuestion: Identifiable, Equatable {
    public let id: UInt64
    public let isUpdate: Bool
    /// Such as "https://example.com".
    public let site: String
    public let username: String
    public init(id: UInt64, isUpdate: Bool, site: String, username: String) {
        (self.id, self.isUpdate, self.site, self.username) = (id, isUpdate, site, username)
    }
    public enum Answer { case save, never, later }
}

public struct PasswordField: Equatable {
    /// To fill it in. Valid until the next field of the page.
    public let request: UInt64
    public let site: String
    public let place: CGRect
    /// It wants a one-time code instead of a password.
    public let isCode: Bool
    public init(request: UInt64, site: String, place: CGRect, isCode: Bool = false) {
        (self.request, self.site, self.place, self.isCode) = (request, site, place, isCode)
    }
}

/// A secret that a careless `print` or an error text cannot give away.
nonisolated public struct Secret: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let value: String
    public init(_ value: String) { self.value = value }
    public var description: String { "•••" }
    public var debugDescription: String { "•••" }
    public var customMirror: Mirror { Mirror(self, children: []) }
}

public struct SentPassword {
    public let site: String
    public let username: String
    public let password: Secret
    public init(site: String, username: String, password: Secret) {
        (self.site, self.username, self.password) = (site, username, password)
    }
}

/// A page whose engine knows passwords.
public protocol PasswordPage: PageEngine {
    func selectSuggestion(_ index: Int?)
    func acceptSuggestion(_ index: Int)
    func closeSuggestions()
    func reply(_ answer: PasswordQuestion.Answer, to question: PasswordQuestion.ID, username: String)
    func fill(_ request: UInt64, username: String, password: Secret)
}

/// One saved password, without the password.
public struct SavedLogin: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let site: String
    public let username: String
    public init(id: String, site: String, username: String) { (self.id, self.site, self.username) = (id, site, username) }
}

public struct SavedLogins: Equatable, Codable, Sendable {
    public var saved: [SavedLogin] = []
    /// Sites where the person never wants to save.
    public var never: [String] = []
    /// The extension that turned saving off.
    public var takenBy: String?
    public init() {}
}

public struct NewLogin: Equatable, Sendable {
    public var url: String
    public var username: String
    public var password: Secret
    public var note: String
    /// False for one that was here before: when it is missing, the person deleted it.
    public var addsWhenMissing: Bool
    public init(url: String, username: String, password: Secret, note: String = "", addsWhenMissing: Bool = true) {
        (self.url, self.username, self.password, self.note) = (url, username, password, note)
        self.addsWhenMissing = addsWhenMissing
    }
}

public struct ImportedLogins: Equatable, Codable, Sendable {
    public var added = 0
    public var same = 0
    /// Without a password, or not of a website.
    public var unusable = 0
    /// Saved here with another password: where they are in the list that was given. They stay as they are until the person
    /// says otherwise.
    public var changed: [Int] = []
    /// When each of `changed` was changed here, in seconds since 1970. Zero when it is not known.
    public var changedAt: [Double]?
    /// Missing here, and not to be added: where they are in the list that was given.
    public var missing: [Int]?
    public init() {}
}

/// The passwords of one profile. Asking the person who they are is for the interface.
public protocol PasswordEngine: AnyObject {
    var passwordsChanged: () -> Void { get set }
    func setPasswordPlace(_ place: PasswordPlace)
    func savedLogins() async throws(PageControlError) -> SavedLogins
    func password(of id: SavedLogin.ID) async throws(PageControlError) -> Secret
    /// - Parameter id: Nil for a new one.
    func saveLogin(_ login: NewLogin, replacing id: SavedLogin.ID?) async throws(PageControlError)
    func deleteLogin(_ id: SavedLogin.ID)
    /// Selancar may ask there again.
    func forgetNever(_ site: String)
    /// Adds what is new.
    /// - Parameter replaces: Also changes the ones that are saved here with another password.
    func importLogins(_ logins: [NewLogin], replaces: Bool) async throws(PageControlError) -> ImportedLogins
    /// Puts cookies of another browser where the engine keeps its own. A site that has any here already is left alone.
    /// - Parameters:
    ///   - list: A list in JSON, with all that belongs to them but what is in them.
    ///   - values: Lends what is in them, one behind the other, for as long as it runs.
    func importCookies(
        _ list: Data, values: ((UnsafeRawBufferPointer) -> Void) -> Void
    ) async throws(PageControlError) -> ImportedCookies
}

/// How it went. Only names of sites.
public struct ImportedCookies: Decodable, Equatable, Sendable {
    public var added: Int
    public var failed: Int
    /// With a sign-in, as far as it can be known.
    public var sites: [String]
    /// They had cookies here, and keep them.
    public var kept: [String]
    /// Sites that found no room, used longer ago than the others.
    public var left: Int
    public init(added: Int, failed: Int = 0, sites: [String] = [], kept: [String] = [], left: Int = 0) {
        (self.added, self.failed, self.sites, self.kept, self.left) = (added, failed, sites, kept, left)
    }
}
