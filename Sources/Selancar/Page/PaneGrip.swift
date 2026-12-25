import AppKit
import SelancarCore
import SwiftUI

/// Six small dots at the start of the bar of a page. Pulling them takes the page along, and a click opens its menu, also
/// where there is no room for the button of the menu.
final class PaneGripView: SurfaceView, ShapesPointer {
    private let shell: ShellModel
    private let pane: PaneModel
    let face: HostView<AnyView>
    private let drag: PaneDrag
    private let showMenu: () -> Void
    private var watch: PointerWatch?

    init(
        shell: ShellModel, pane: PaneModel, on place: @escaping () -> PicturePlace?, tint: @escaping () -> Shade?,
        showMenu: @escaping () -> Void
    ) {
        self.shell = shell
        self.pane = pane
        self.showMenu = showMenu
        face = .of(PaneDots(pane: pane), shell.motion, shell.space.look, isCalm: true, on: place, tint: tint)
        drag = PaneDrag(shell: shell, pane: pane)
        super.init()
        addSubview(face)
        watch = PointerWatch(self) { [weak self] in self?.pointer(isOver: $0) }
        setAccessibilityElement(true)
        setAccessibilityRole(.menuButton)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        face.fill(bounds)
    }

    private func pointer(isOver: Bool) {
        pane.isGripLit = isOver
        let owner = ObjectIdentifier(self)
        guard isOver else { return shell.labels.leave(owner) }
        let label = HoverLabels.Label(text: say("Drag to move the page"), detail: say("Click for more"))
        shell.labels.enter(owner, label) { [weak self] in
            guard let self, let stage = shell.stage as? NSView else { return nil }
            return stage.convert(bounds, from: self)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    var pointerShape: (area: CGRect, cursor: NSCursor)? { (bounds, .openHand) }
    override func resetCursorRects() { addPointerShape() }
    override func mouseDown(with event: NSEvent) {
        shell.labels.hide()
        drag.began(event)
    }
    override func mouseDragged(with event: NSEvent) { drag.moved(event) }
    override func mouseUp(with event: NSEvent) {
        if drag.ended(event) { return }
        if bounds.contains(convert(event.locationInWindow, from: nil)) { showMenu() }
    }

    // MARK: By keyboard

    override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled && !isHidden }
    override var canBecomeKeyView: Bool { acceptsFirstResponder }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill() }
    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " || event.keyCode == 36 { showMenu() } else { super.keyDown(with: event) }
    }
    override func accessibilityLabel() -> String? { say("Move and More") }
    override func accessibilityPerformPress() -> Bool {
        showMenu()
        return true
    }
    override func accessibilityPerformShowMenu() -> Bool { accessibilityPerformPress() }
    override func accessibilityChildren() -> [Any]? { [] }
}

private struct PaneDots: View {
    let pane: PaneModel
    private static let dot: CGFloat = 2.5, step: CGFloat = 5

    var body: some View {
        let _ = WorkCount.built("PaneDots")
        VStack(spacing: Self.step - Self.dot) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: Self.step - Self.dot) {
                    ForEach(0..<2, id: \.self) { _ in Circle().frame(width: Self.dot, height: Self.dot) }
                }
            }
        }
        .foregroundStyle(pane.isGripLit ? Theme.ink : Theme.symbol)
        .opacity(pane.isActive || pane.isGripLit ? 1 : Theme.presence(0.7))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Rounded(5).fill(pane.isGripLit ? Theme.hover : .clear).padding(.vertical, 3))
        .accessibilityHidden(true)
    }
}
