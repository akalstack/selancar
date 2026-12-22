import AppKit

/// Everything the shell knows about a page. The engine sends a new value on every change.
public struct PageState {
    public enum Failure: Equatable {
        case couldNotLoad(URL?, reason: String)
        case crashed
    }

    public var url: URL?
    public var title = ""
    public var isLoading = false
    /// 0 to 1.
    public var progress = 0.0
    public var canGoBack = false
    public var canGoForward = false
    public var favicon: NSImage?
    public var failure: Failure?

    public init() {}
}

/// One web page. Stage 0A uses WebKit behind this, Stage 0B replaces it with Chromium.
/// Nothing here may mention a type from a specific engine.
public protocol PageEngine: AnyObject {
    /// The view that shows the page. The shell decides its size and clips it.
    var view: NSView { get }
    var state: PageState { get }
    var delegate: (any PageEngineDelegate)? { get set }

    func load(_ url: URL)
    func goBack()
    func goForward()
    func reload()
    func stopLoading()

    /// The page as it looks now, or nil when it cannot be captured.
    func snapshot() async -> CGImage?
    /// Returns once the page has drawn itself at the size its view has now.
    func didRenderCurrentSize() async
    /// Ends the page for good. The engine may free everything it holds.
    func close()
}

public protocol PageEngineDelegate: AnyObject {
    func pageDidChange(_ page: any PageEngine)
    /// A link or script asked for a new window. The page already exists, because scripts may need
    /// the connection to the page that opened it.
    func page(_ page: any PageEngine, didOpen newPage: any PageEngine, inBackground: Bool)
    /// A script closed its own window.
    func pageDidClose(_ page: any PageEngine)
}

/// Makes pages.
public protocol BrowserEngine {
    func makePage() -> any PageEngine
}
