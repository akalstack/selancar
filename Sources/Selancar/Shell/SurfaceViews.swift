import AppKit
import SwiftUI

/// SwiftUI inside one of the large surfaces. The surface decides its size, never the content.
final class HostView<Content: View>: NSHostingView<Content> {
    /// Where the content really is. Nil means everywhere, so clicks beside it reach what is below.
    var clickArea: (() -> CGRect)?

    required init(rootView: Content) {
        super.init(rootView: rootView)
        sizingOptions = []
        safeAreaRegions = []
        wantsLayer = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        (window as? BrowserWindow)?.pretendsToBeActive ?? false || super.acceptsFirstMouse(for: event)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let clickArea, let superview, !clickArea().contains(convert(point, from: superview)) { return nil }
        return super.hitTest(point)
    }
}

/// A flat colored surface whose layer can move, grow and round its corners. It follows light and dark.
class SurfaceView: NSView {
    var fill: Color? { didSet { needsDisplay = true } }
    var border: Color? { didSet { needsDisplay = true } }

    init(fill: Color? = nil, border: Color? = nil, radius: CGFloat = 0, clips: Bool = false) {
        self.fill = fill
        self.border = border
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = radius
        layer?.masksToBounds = clips
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = fill.map { NSColor($0).cgColor }
        let strong = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        layer?.borderColor = border.map { NSColor(strong ? Theme.ink.opacity(0.5) : $0).cgColor }
        layer?.borderWidth = border == nil ? 0 : 1
    }

    /// The model is already where the movement ends. While it is on its way, a click counts only where the
    /// surface can be seen.
    override func hitTest(_ point: NSPoint) -> NSView? {
        if isMovingOnScreen, !frameOnScreen.contains(point) { return nil }
        let hit = super.hitTest(point)
        return hit === self && fill == nil ? nil : hit
    }
}
