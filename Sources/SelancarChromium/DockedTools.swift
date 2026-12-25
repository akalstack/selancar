import AppKit
import CSelancarBridge
import SelancarEngine

/// What holds the page of a tab, and its developer tools when they stand beside it.
final class PageGround: NSView {
    var resized: () -> Void = {}

    override func setFrameSize(_ newSize: NSSize) {
        let old = frame.size
        super.setFrameSize(newSize)
        if old.width != newSize.width { resized() }
    }
}

/// Chromium draws the edge between a page and its tools, and takes the pointer there. This only shows the same handle on it
/// as on every other edge of the window.
final class ToolsEdge: NSView {
    static let width: CGFloat = 8
    private let handle = EdgeHandles.make?()
    private var letGo: Any?

    init() {
        super.init(frame: .zero)
        if let handle { addSubview(handle) }
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func mouseEntered(with event: NSEvent) { if letGo == nil { handle?.pointer(isOver: true) } }

    override func mouseExited(with event: NSEvent) {
        guard letGo == nil else { return }
        guard NSEvent.pressedMouseButtons != 0 else {
            handle?.pointer(isOver: false)
            return
        }
        // The hand is quicker than the edge it drags.
        handle?.press()
        letGo = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            self?.end()
            return event
        }
    }

    private func end() {
        letGo.map(NSEvent.removeMonitor)
        letGo = nil
        let isOver = window.map { bounds.contains(convert($0.mouseLocationOutsideOfEventStream, from: nil)) } ?? false
        handle?.release(isOver: isOver)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil, letGo != nil { end() }
    }

    /// Between the page and its tools, or nowhere when the page touches them on no side or on several, as in the toolbar for
    /// other devices.
    func lie(around page: CGRect, in area: CGRect) {
        let gaps = [
            (page.maxX < area.maxX, CGRect(x: page.maxX, y: area.minY, width: 0, height: area.height), true),
            (page.minX > area.minX, CGRect(x: page.minX, y: area.minY, width: 0, height: area.height), true),
            (page.minY > area.minY, CGRect(x: area.minX, y: page.minY, width: area.width, height: 0), false),
            (page.maxY < area.maxY, CGRect(x: area.minX, y: page.maxY, width: area.width, height: 0), false),
        ].filter(\.0)
        isHidden = gaps.count != 1
        guard let gap = gaps.first, !isHidden else { return }
        frame = gap.1.insetBy(dx: gap.2 ? -Self.width / 2 : 0, dy: gap.2 ? 0 : -Self.width / 2)
        autoresizingMask =
            gap.2
            ? [.height, page.minX > area.minX ? .maxXMargin : .minXMargin]
            : [.width, page.minY > area.minY ? .maxYMargin : .minYMargin]
        handle?.center(in: bounds, isVertical: gap.2)
    }
}

extension ChromiumPage {
    var hasDeveloperTools: Bool { true }

    func openTools(_ entry: ToolsEntry) { bridge.page_inspect(id, entry.rawValue) }

    func placeTools(_ place: ToolsPlace) {
        room.choose(place)
        put(place, remembering: place)
    }

    /// The page in `view`, from its upper left.
    var contentPlace: CGRect {
        guard let page, tools != nil, page.superview === view else { return view.bounds }
        return CGRect(
            x: page.frame.minX, y: view.bounds.height - page.frame.maxY, width: page.frame.width, height: page.frame.height)
    }

    private func put(_ place: ToolsPlace, remembering chosen: ToolsPlace) {
        toolsMoved = .now
        bridge.page_tools_place(id, place.rawValue, chosen.rawValue)
    }

    /// In the middle of a drag of the window the page would jump, but Chromium answers only once it is ready anyway.
    func fitTools() {
        guard tools != nil, room.resize(to: view.bounds.width), let place = room.place, let chosen = room.chosen else { return }
        put(place, remembering: chosen)
    }

    /// - Parameter place: Of the page, from the upper left. Empty before the tools have said it.
    func toolsChanged(_ new: NSView?, page place: CGRect, hides: Bool, at side: ToolsPlace?) {
        let hadKeys = tools.map { old in (view.window?.firstResponder as? NSView)?.isDescendant(of: old) == true } ?? false
        if let tools, tools !== new, tools.superview === view { tools.removeFromSuperview() }
        tools = new
        toolsPlace = place
        hidesPage = hides
        guard let new else {
            room.close()
            edge?.removeFromSuperview()
            edge = nil
            layPage()
            if hadKeys { focus() }
            return
        }
        // They say their old place for a moment after they were asked to move.
        if let side, Date.now.timeIntervalSince(toolsMoved) > 1.5 { room.found(side) }
        if new.superview !== view {
            new.frame = view.bounds
            new.autoresizingMask = [.width, .height]
            view.addSubview(new, positioned: .below, relativeTo: nil)
        }
        if edge == nil {
            let edge = ToolsEdge()
            view.addSubview(edge)
            self.edge = edge
        }
        layPage()
        fitTools()
    }

    /// Puts the page where it belongs, also when it comes back from the whole screen.
    func layPage() {
        guard let page, page.superview === view else { return }
        var frame = view.bounds
        if tools != nil, !toolsPlace.isEmpty {
            frame = CGRect(
                x: toolsPlace.minX, y: view.bounds.height - toolsPlace.maxY, width: toolsPlace.width, height: toolsPlace.height
            ).intersection(view.bounds)
            if frame.isNull { frame = .zero }
        }
        // The tools say it again after every change of the size. Until then their side keeps its width.
        page.autoresizingMask = [.width, .height]
        if page.frame != frame { page.frame = frame }
        gate?.autoresizingMask = [.width, .height]
        gate?.frame = frame
        page.isHidden = tools != nil && hidesPage
        edge?.lie(around: frame, in: view.bounds)
        if hidesPage { edge?.isHidden = true }
    }
}
