/// What one tab shows: the new tab input, a chat that fills it, or a page. Back and forward move between
/// them once the page itself has nothing to go back to.
public struct TabPlace: Equatable, Sendable {
    public enum View: Equatable, Sendable { case start, chat, page }

    public private(set) var view: View
    public private(set) var hasPage: Bool
    /// The chat began in this tab's own input, before any page. Back goes through it.
    public private(set) var isFromChat = false
    /// The tab was opened empty. Back can return to the input.
    private let hasStart: Bool

    /// Cmd+T.
    public static let newTab = TabPlace(view: .start, hasPage: false, hasStart: true)
    /// A link, or an address from outside.
    public static let page = TabPlace(view: .page, hasPage: true, hasStart: false)

    private init(view: View, hasPage: Bool, hasStart: Bool) {
        self.view = view
        self.hasPage = hasPage
        self.hasStart = hasStart
    }

    // MARK: Going somewhere

    /// A question from the tab's own input. Anything that was ahead of it is gone.
    public mutating func startChat() {
        view = .chat
        hasPage = false
        isFromChat = true
    }

    /// The person opened an address. From the input, this begins again without the old chat.
    public mutating func openPage() {
        if view == .start { isFromChat = false }
        hasPage = true
        view = .page
    }

    /// AI has a page ready. It waits beside the chat until it is shown.
    public mutating func addPage() { hasPage = true }

    public mutating func show(_ next: View) {
        switch next {
        case .page where !hasPage: break
        case .start where !hasStart: break
        default: view = next
        }
    }

    /// Chat was turned off, or its tab gave it up: whatever is left without it.
    public mutating func removeChat() {
        isFromChat = false
        if view == .chat { view = hasPage ? .page : .start }
    }

    // MARK: Back and forward

    public var back: View? {
        switch view {
        case .start: nil
        // A page tab whose chat was made full goes back to the page.
        case .chat: isFromChat ? (hasStart ? .start : nil) : (hasPage ? .page : nil)
        case .page: isFromChat ? .chat : (hasStart ? .start : nil)
        }
    }

    public var forward: View? {
        switch view {
        case .start: isFromChat ? .chat : (hasPage ? .page : nil)
        case .chat: isFromChat && hasPage ? .page : nil
        case .page: nil
        }
    }
}
