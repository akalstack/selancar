import AppKit
import SelancarEngine

/// Lies over Chromium's page and offers dragged links to the shell first. Everything else that is dragged goes on to the
/// page, and nothing else notices it.
final class LinkGate: NSView {
    weak var page: ChromiumPage?
    /// Chromium's view of the page. It says itself what it takes.
    weak var target: NSView? {
        didSet {
            unregisterDraggedTypes()
            if let target { registerForDraggedTypes(target.registeredDraggedTypes) }
        }
    }
    private var isCaught = false

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func catches(_ sender: any NSDraggingInfo) -> Bool {
        guard let page, let catcher = page.linkCatcher,
            let url = NSURL(from: sender.draggingPasteboard) as URL?, ["http", "https"].contains(url.scheme)
        else { return false }
        return catcher.holdLink(url, over: page, at: sender.draggingLocation)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        isCaught = catches(sender)
        return isCaught ? .link : target?.draggingEntered(sender) ?? []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let wasCaught = isCaught
        isCaught = catches(sender)
        if isCaught {
            if !wasCaught { target?.draggingExited(sender) }
            // Whatever the source allows: a link can be copied, a bookmark may only be linked.
            return sender.draggingSourceOperationMask.contains(.copy) ? .copy : .link
        }
        return (wasCaught ? target?.draggingEntered(sender) : target?.draggingUpdated(sender)) ?? []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        isCaught = false
        page?.linkCatcher?.releaseLink()
        target?.draggingExited(sender)
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        isCaught || target?.prepareForDragOperation(sender) == true
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard isCaught else { return target?.performDragOperation(sender) == true }
        isCaught = false
        return page?.linkCatcher?.dropLink() ?? false
    }

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        page?.linkCatcher?.releaseLink()
        target?.concludeDragOperation(sender)
    }
}
