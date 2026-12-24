/// What a PDF says, page by page.
public nonisolated struct PaperText: Decodable, Equatable, Sendable {
    /// False while it loads, and while it waits for its password.
    public var isReady: Bool
    /// The page in view, from 1.
    public var now: Int
    /// What the person marked.
    public var marked: String
    /// One text for each page. They are all empty when nobody asked for them, and in a scan.
    public var pages: [String]

    public init(isReady: Bool = true, now: Int = 1, marked: String = "", pages: [String] = []) {
        (self.isReady, self.now, self.marked, self.pages) = (isReady, now, marked, pages)
    }
}

/// A page that can show a PDF with a viewer of its own. Its text is not in the document that scripts see.
public protocol PaperPage: PageEngine {
    /// Nil for a page that is no PDF.
    func paper(withText: Bool) async -> PaperText?
    /// Goes to a page of the PDF, from 1.
    func showPaper(page: Int)
}
