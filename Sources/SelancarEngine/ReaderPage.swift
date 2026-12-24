import Foundation

/// A page that can show words of Selancar's own in the place of an address. For the reader view.
public protocol ReaderPage: PageEngine {
    /// - Parameter url: The page it was made from. Pictures and links count from there, and the page says that it is this one.
    func show(html: String, as url: URL)
}
