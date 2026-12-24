import AppKit

extension NSView {
    /// The pointer is on this view, and not on something that lies over it. macOS tells everything below the pointer that it
    /// came, also what is covered, and then two things would light up at once.
    /// - Parameter point: In the window.
    func isOnTop(at point: CGPoint) -> Bool {
        guard let content = window?.contentView, let above = content.superview,
            let hit = content.hitTest(above.convert(point, from: nil))
        else { return false }
        return hit.isDescendant(of: self) || isDescendant(of: hit)
    }
}

/// Says when the pointer comes to a view and when it leaves, for views that light up without SwiftUI.
final class PointerWatch: NSResponder {
    /// How long the pointer stays before something new appears for it, in seconds. Passing brings nothing.
    static let rest = 0.3

    private weak var view: NSView?
    private let changed: (_ isOver: Bool) -> Void
    private var isOver = false { didSet { if isOver != oldValue { changed(isOver) } } }

    init(_ view: NSView, changed: @escaping (_ isOver: Bool) -> Void) {
        self.view = view
        self.changed = changed
        super.init()
        view.addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) { isOver = view?.isOnTop(at: event.locationInWindow) ?? false }
    override func mouseExited(with event: NSEvent) { isOver = false }
}
