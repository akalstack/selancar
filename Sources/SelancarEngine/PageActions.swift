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

/// A page that takes presses and keys as from a person's hand, so also pages that ignore what a script does. The real
/// pointer, the keyboard and the window in front stay where they are.
public protocol PageInput: PageActions {
    /// Every frame of the page, also those of other sites.
    func frames() async -> [PageFrame]
    /// The same as `run(_:_:)`, in one of them.
    func run(_ script: String, _ values: [String: any Sendable], in frame: Int) async throws -> String?
    /// - Parameter point: In the page's own measure, from its upper left corner in the window.
    func press(at point: CGPoint) async throws
    func press(key: PageKey) async throws
    func enter(_ text: String) async throws
    /// Opens the list at this place and takes the entry with these words, the `number`th of several, from 0.
    func choose(_ words: String, number: Int, at point: CGPoint) async throws
    func turnWheel(by distance: Double) async throws
}

public enum PageKey: String, Sendable { case enter = "Enter", delete = "Backspace", escape = "Escape" }

public struct PageFrame: Decodable, Equatable, Sendable {
    public var id: Int
    /// 0 is the page itself.
    public var parent: Int
    public var url: String
    public init(id: Int, parent: Int, url: String) {
        self.id = id
        self.parent = parent
        self.url = url
    }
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
    /// The person sends the page somewhere, with an address, a bookmark or Back. Nobody has to ask about that.
    func personLeads()
    func page(_ page: any PageEngine, mayOpen url: URL) async -> Bool
    func page(_ page: any PageEngine, mayDownload url: URL, name: String) async -> Bool
    /// A question of the page itself, such as "Delete 3 messages?". Nil leaves it to the engine, which asks the person.
    func page(_ page: any PageEngine, asks question: String) async -> Bool?
    /// The page only says something.
    /// - Returns: True when nobody has to press OK.
    func page(_ page: any PageEngine, says message: String) -> Bool
}

extension PageGuardian {
    public func personLeads() {}
}

extension PageEngine {
    /// Before the person sends it somewhere.
    public func personLeads() { (self as? any PageActions)?.guardian?.personLeads() }
}
