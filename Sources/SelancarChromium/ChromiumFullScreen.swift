import AppKit

/// What a page shows over the whole screen, such as a video. Chromium only says that it wants to. The page moves into a
/// window of its own and back, so the shell and its layout stay as they are.
final class ChromiumFullScreen: NSObject, NSWindowDelegate {
    private final class Window: NSWindow {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { true }
    }

    /// For checks: as large as the screen, but behind all windows and in no space of its own.
    static var staysBehind = false

    private let page: ChromiumPage
    private let window: Window
    /// The person left it with the window, and not in the page.
    private let didLeave: () -> Void
    private var isEnding = false
    /// Nobody else holds it while the window goes away.
    private var me: ChromiumFullScreen?

    init?(_ page: ChromiumPage, over parent: NSWindow?, didLeave: @escaping () -> Void) {
        guard let content = page.page, let screen = parent?.screen ?? .main else { return nil }
        self.page = page
        self.didLeave = didLeave
        window = Window(
            contentRect: screen.frame, styleMask: [.titled, .resizable, .closable, .fullSizeContentView], backing: .buffered,
            defer: false)
        super.init()
        me = self
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = .black
        window.collectionBehavior = [.fullScreenPrimary]
        window.delegate = self
        for button in [.closeButton, .miniaturizeButton, .zoomButton] as [NSWindow.ButtonType] {
            window.standardWindowButton(button)?.isHidden = true
        }
        move(content, into: window.contentView!)
        if Self.staysBehind {
            window.ignoresMouseEvents = true
            window.orderBack(nil)
        } else {
            window.setFrame(parent?.frame ?? screen.frame, display: false)
            window.makeKeyAndOrderFront(nil)
            window.toggleFullScreen(nil)
        }
        window.makeFirstResponder(content)
    }

    private func move(_ content: NSView, into place: NSView) {
        content.frame = place.bounds
        content.autoresizingMask = [.width, .height]
        place.addSubview(content, positioned: .below, relativeTo: nil)
    }

    /// The page is done with it.
    func end() {
        guard !isEnding else { return }
        isEnding = true
        if window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) } else { giveBack() }
    }

    func windowWillExitFullScreen(_ notification: Notification) {
        if !isEnding { didLeave() }
        isEnding = true
    }
    func windowDidExitFullScreen(_ notification: Notification) { giveBack() }
    /// Nobody may be left with a black screen.
    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        didLeave()
        giveBack()
    }

    private func giveBack() {
        // The tab may have closed in the meantime.
        if page.id != 0, let content = window.contentView?.subviews.first {
            move(content, into: page.view)
            // Its developer tools have stayed below it.
            if let tools = page.tools { page.view.addSubview(tools, positioned: .below, relativeTo: nil) }
            page.layPage()
            page.focus()
        }
        window.delegate = nil
        window.close()
        me = nil
    }
}
