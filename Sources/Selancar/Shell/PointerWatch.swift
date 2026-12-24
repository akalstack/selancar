import AppKit

extension NSView {
    /// The pointer is on this view, and not on something that lies over it. macOS tells everything below the pointer that it
    /// came, also what is covered, and then two things would light up at once.
    /// - Parameter point: In the window.
    func isOnTop(at point: CGPoint) -> Bool {
        guard let content = window?.contentView, let above = content.superview,
            let hit = content.hitTest(above.convert(point, from: nil))
        else { return false }
        return isOnTop(hit)
    }

    /// - Parameter hit: What takes a click there. A name or a line inside a button never does, and is on top with it. A
    ///   surface does, unless there is nothing of it.
    func isOnTop(_ hit: NSView) -> Bool {
        hit.isDescendant(of: self) || !(self is any CatchesUp) && isDescendant(of: hit)
    }
}

/// Says when the pointer comes to a view and when it leaves, for views that light up without SwiftUI.
final class PointerWatch: NSResponder, FeelsPointer {
    /// How long the pointer stays before something new appears for it, in seconds. Passing brings nothing.
    static let rest = 0.3

    private weak var view: NSView?
    private let changed: (_ isOver: Bool) -> Void
    private let rests: Bool
    private var waiting: Task<Void, Never>?
    private var isOver = false { didSet { if isOver != oldValue { tell() } } }

    /// - Parameter rests: It says so only once the pointer stays, for something that is not there before. A color changes at
    ///   once.
    init(_ view: NSView, rests: Bool = false, changed: @escaping (_ isOver: Bool) -> Void) {
        self.view = view
        self.changed = changed
        self.rests = rests
        super.init()
        view.addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp, .inVisibleRect], owner: self))
        PointerLook.add(self)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    private func tell() {
        waiting?.cancel()
        guard rests, isOver else { return changed(isOver) }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.rest))
            if !Task.isCancelled { self?.changed(true) }
        }
    }

    var isLit: Bool { isOver }
    var pointerView: NSView? { view }
    func pointerIs(at point: CGPoint?) { isOver = point != nil }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) { isOver = view?.isOnTop(at: event.locationInWindow) ?? false }
    override func mouseExited(with event: NSEvent) { isOver = false }
}
