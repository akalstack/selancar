import CoreGraphics
import Foundation

/// What AI needs from an engine. Kept apart from `PageEngine`, so an engine without it still works: AI can then
/// open pages, but not read or use them.
///
/// It is small on purpose. How a page is read, what a button is called and how it is pressed is decided in
/// `PageScript`, which is the same for every engine. Nothing here may take the keyboard, the pointer or the focus.
public protocol PageActions: AnyObject {
    /// Runs Selancar's own script in the page and returns what it says. The script is the body of a function, may wait,
    /// and lives in a world of its own: the page's scripts can neither see nor change it.
    /// - Parameter values: Named values the script can use.
    /// - Throws: `PageScriptError` for what the script itself threw. Anything else means that the page is gone or
    ///   went on to another one.
    func run(_ script: String, _ values: [String: any Sendable]) async throws -> String?
    /// The address of the document that is in the page now. A page that is still on its way does not count.
    var documentURL: URL? { get }
    /// The page that Back leads to.
    var previousURL: URL? { get }
    /// The cookies a site keeps in this browser. Never their values.
    func cookies(for url: URL) async -> [PageCookie]
    /// While this is there, the page asks before it does something that leaves it.
    var guardian: (any PageGuardian)? { get set }
}

public struct PageScriptError: Error, Equatable {
    public var message: String
    public init(message: String) { self.message = message }
}

public struct PageCookie: Equatable, Sendable {
    public var name: String
    /// Scripts of the page cannot read it, as with most sign-ins.
    public var isHTTPOnly: Bool

    public init(name: String, isHTTPOnly: Bool) {
        self.name = name
        self.isHTTPOnly = isHTTPOnly
    }
}

/// Decides for a page that AI works in. The page waits for the answer, which may take as long as a person needs.
public protocol PageGuardian: AnyObject {
    func page(_ page: any PageEngine, mayOpen url: URL) async -> Bool
    func page(_ page: any PageEngine, mayDownload url: URL, name: String) async -> Bool
    /// A question of the page itself, such as "Delete 3 messages?". Nil leaves it to the engine, which asks the person.
    func page(_ page: any PageEngine, asks question: String) async -> Bool?
    /// The page only says something.
    /// - Returns: True when nobody has to press OK.
    func page(_ page: any PageEngine, says message: String) -> Bool
}
