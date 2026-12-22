import CoreGraphics

/// Finds and clicks things in a page. Kept apart from `PageEngine`, so an engine without it still works:
/// AI can then open pages, but not point or click in them.
///
/// Only the pretend AI of Stage 0C uses this. Stage 2 replaces it with real page control.
public protocol PageActions: AnyObject {
    /// Scrolls the first visible heading or link with this text into view.
    /// - Returns: Where it is now, from the top left corner of the page's view, or nil when there is none.
    func reveal(_ text: String, isLink: Bool) async -> CGRect?
    func clickLink(_ text: String) async -> Bool
}
