import Foundation

/// A page that can offer actions to AI itself (WebMCP). The standard still changes its names. Only the engine knows
/// them, everybody else sees this.
public protocol OfferingPage: PageEngine {
    /// What the page itself offers at this moment. Nothing from its frames.
    func offers() async -> [PageOffer]
    /// Uses one of them and waits for its answer, as long as it takes. One at a time.
    /// - Parameter input: JSON.
    func use(offer: String, input: String) async throws -> PageOfferAnswer
    /// Ends the wait. `use` then throws.
    /// - Parameter tellsPage: The page hears of it, and clears a form that the action has filled in.
    func stopOffer(tellsPage: Bool)
}

/// The words are the page's own.
public struct PageOffer: Equatable, Sendable {
    /// Another one after every change, and after the page was loaded again.
    public var id: String
    public var name: String
    public var description: String
    /// The JSON schema of what it takes. Empty when it takes nothing.
    public var schema: String
    public var saysReading = false
    public var isConsequential = false
    public var isDebugging = false
    /// Fills in a form of the page.
    public var isForm = false
    /// Sends that form as well.
    public var sends = false

    public init(id: String, name: String, description: String, schema: String) {
        self.id = id
        self.name = name
        self.description = description
        self.schema = schema
    }
}

public struct PageOfferAnswer: Equatable, Sendable {
    public var isDone: Bool
    /// What the page says, as text or JSON, or what went wrong.
    public var text: String
    public init(isDone: Bool, text: String) {
        self.isDone = isDone
        self.text = text
    }
}
