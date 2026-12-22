import Foundation
import SelancarCore

/// Something that answers questions. Stage 2 puts Claude, Codex, OpenCode, local models and APIs behind this.
///
/// One is made for the first question and not before.
public protocol Assistant: AnyObject {
    /// Reports what it does and what it writes, and returns when the answer is complete.
    /// Cancelling the task stops it.
    func answer(_ question: String, tools: any AssistantTools, report: (AssistantEvent) -> Void) async throws
}

/// What an assistant may do in the browser. The app checks the person's choices behind every call,
/// so an assistant cannot get around a switch that is off.
public protocol AssistantTools: AnyObject {
    /// False when AI browsing is off. The assistant can still answer.
    var canBrowse: Bool { get }
    /// The tabs the person added to the question. Nothing about other tabs is known here.
    var sharedTabs: [SharedTab] { get }

    /// Shows a page beside the chat and returns once it has loaded.
    func show(_ url: URL) async throws
    /// Waits for the person. Asking before an important action goes through here too.
    func ask(_ request: ChatRequest) async throws -> String

    /// Opens a page in a tab of its own, behind the one in view. It shares the chat.
    func openInBackground(_ url: URL) async throws
    /// Moves its pointer to a heading of the page it showed last.
    func point(atHeading text: String) async throws
    /// Moves its pointer to a link of that page, marks the link and clicks it.
    func click(link text: String) async throws
}

public struct SharedTab: Equatable, Sendable {
    public var title: String
    public var site: String

    public init(title: String, site: String) {
        self.title = title
        self.site = site
    }
}

public enum AssistantToolError: Error, Equatable {
    case browsingIsOff
    case tabIsClosed
    case couldNotLoad
    case notFound(String)
    /// The site wants the person to sign in first.
    case needsSignIn(String)
}
