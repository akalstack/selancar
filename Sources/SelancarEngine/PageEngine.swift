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
    /// Where the icon came from. Some sites show news only by changing it.
    public var faviconURL: URL?
    public var failure: Failure?

    public init() {}
}

/// Why a page should be left alone, asked before a tab is put away.
public struct PageActivity: Equatable, Sendable {
    public var isPlayingMedia = false
    /// Uses the camera or the microphone.
    public var isCapturing = false
    public var hasUnsentText = false
    public var isBusy: Bool { isPlayingMedia || isCapturing || hasUnsentText }

    public init() {}
}

/// Where a link opens.
public enum LinkPlacement: Sendable {
    case foreground, background
    /// In split view with the page the link is on.
    case beside
}

/// One web page. Stage 0A uses WebKit behind this, Stage 0B replaces it with Chromium.
/// Nothing here may mention a type from a specific engine.
public protocol PageEngine: AnyObject {
    /// The view that shows the page. The shell decides its size and clips it.
    var view: NSView { get }
    var state: PageState { get }
    var delegate: (any PageEngineDelegate)? { get set }
    /// Asked first about every link that is dragged over the page.
    var linkCatcher: (any PageLinkCatcher)? { get set }

    func load(_ url: URL)
    func goBack()
    func goForward()
    func reload()
    func stopLoading()

    /// The page as it looks now, or nil when it cannot be captured.
    func snapshot() async -> CGImage?
    /// Returns once the page has drawn itself at the size its view has now.
    func didRenderCurrentSize() async
    func activity() async -> PageActivity
    /// Ends the page for good. The engine may free everything it holds.
    func close()
}

public protocol PageEngineDelegate: AnyObject {
    func pageDidChange(_ page: any PageEngine)
    /// A link or script asked for a new window. The page already exists, because scripts may need
    /// the connection to the page that opened it.
    func page(_ page: any PageEngine, didOpen newPage: any PageEngine, placement: LinkPlacement)
    /// A script closed its own window.
    func pageDidClose(_ page: any PageEngine)
    /// What Selancar adds to the menu of a right click on selected text.
    func menuForSelection(in page: any PageEngine) -> [NSMenuItem]
}

/// Takes a link that is held at the side of a page, before the page itself gets it.
public protocol PageLinkCatcher: AnyObject {
    /// - Parameter point: In the coordinates of the window.
    /// - Returns: False when the page should have it.
    func holdLink(_ url: URL, over page: any PageEngine, at point: NSPoint) -> Bool
    /// The link left the page, or was let go somewhere else.
    func releaseLink()
    /// - Returns: False when nothing was waiting for it.
    func dropLink() -> Bool
}

/// Makes pages.
public protocol BrowserEngine {
    func makePage() -> any PageEngine
}
