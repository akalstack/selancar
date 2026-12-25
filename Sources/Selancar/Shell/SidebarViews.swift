import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// Brings out a hidden sidebar when the pointer rests at the edge of the window, and puts it back when the
/// pointer has left it.
final class PeekWatch: NSResponder {
    /// Passing the edge on the way to something else is not enough.
    private static let dwell = Duration.milliseconds(80)
    /// Leaving it by accident is forgiven.
    private static let patience = Duration.milliseconds(260)

    private let shell: ShellModel
    private unowned let stage: StageView
    private var isInside = false
    private var isMenuOpen = false
    private var waiting: Task<Void, Never>?

    init(shell: ShellModel, stage: StageView) {
        self.shell = shell
        self.stage = stage
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    func start() {
        stage.addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(menuOpened), name: NSMenu.didBeginTrackingNotification, object: nil)
        center.addObserver(self, selector: #selector(menuClosed), name: NSMenu.didEndTrackingNotification, object: nil)
    }

    @objc private func menuOpened() { isMenuOpen = true }
    @objc private func menuClosed() {
        isMenuOpen = false
        settle()
    }

    override func mouseMoved(with event: NSEvent) { pointer(at: stage.convert(event.locationInWindow, from: nil)) }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { leave() }

    func pointer(at point: CGPoint) {
        guard shell.look.hidesSidebar, shell.look.tabs == .vertical else { return }
        let layout = stage.layout
        let isInside = (shell.isPeeking ? layout.peekArea : layout.peekStrip).contains(point)
        guard isInside != self.isInside else { return }
        self.isInside = isInside
        if isInside { wait(Self.dwell, thenPeek: true) } else { wait(Self.patience, thenPeek: false) }
    }

    private func leave() {
        isInside = false
        if shell.isPeeking { wait(Self.patience, thenPeek: false) } else { waiting?.cancel() }
    }

    /// Something that kept the sidebar out is over.
    func settle() { if shell.isPeeking, !isInside { wait(Self.patience, thenPeek: false) } }

    private func wait(_ time: Duration, thenPeek peeks: Bool) {
        waiting?.cancel()
        waiting = Task { [weak self] in
            try? await Task.sleep(for: time)
            guard let self, !Task.isCancelled, peeks == isInside, peeks || !isInUse else { return }
            shell.setPeeking(peeks, from: .pointer)
        }
    }

    /// A menu is open, a tab is held, a name is typed, or the arrow keys are in the list.
    private var isInUse: Bool {
        isMenuOpen || shell.cancelHold != nil || shell.store.renamedGroup != nil || shell.store.selection.cursor != nil
    }
}

/// The small line in the middle of a gap that can be dragged. The same one between all parts of the window.
final class ResizeHandle: SurfaceView, EdgeHandle {
    static let length: CGFloat = 44
    /// An even width, so it is exactly in the middle of a gap of 8 points on every screen.
    static let width: CGFloat = 4

    init() {
        super.init(fill: Theme.accent.opacity(0.8), radius: Self.width / 2)
        alphaValue = 0
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    private var waiting: Task<Void, Never>?
    private var isPressed = false

    /// It comes when the pointer stays, not when it only passes.
    func pointer(isOver: Bool) {
        waiting?.cancel()
        guard isOver else {
            // The hand is quicker than the edge it drags.
            if !isPressed { fade(to: 0, over: MotionToken.fade) }
            return
        }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(PointerWatch.rest))
            if !Task.isCancelled { self?.fade(to: 1, over: MotionToken.fade) }
        }
    }

    func press() {
        waiting?.cancel()
        isPressed = true
        fade(to: 1, over: nil)
    }

    func release(isOver: Bool) {
        isPressed = false
        if !isOver { pointer(isOver: false) }
    }

    /// - Parameter gap: What can be seen between the two parts, and not the area that takes the mouse.
    func center(in gap: CGRect, isVertical: Bool) {
        let long = min(Self.length, (max(gap.width, gap.height) * 0.4 / 2).rounded() * 2)
        let size = isVertical ? CGSize(width: Self.width, height: long) : CGSize(width: long, height: Self.width)
        frame = CGRect(
            origin: CGPoint(x: (gap.midX - size.width / 2).rounded(), y: (gap.midY - size.height / 2).rounded()), size: size)
    }
}

/// Changes the width of the sidebar or of the AI panel. A double click brings back the usual one.
final class SurfaceEdge: NSView, ShapesPointer {
    enum Surface { case sidebar, panel }
    private let surface: Surface
    private let shell: ShellModel
    let line = ResizeHandle()
    private var grip: CGFloat = 0
    private var isDragging = false
    private var watch: PointerWatch?

    init(of surface: Surface, shell: ShellModel) {
        self.surface = surface
        self.shell = shell
        super.init(frame: .zero)
        addSubview(line)
        watch = PointerWatch(self) { [unowned self] in line.pointer(isOver: $0) }
        setAccessibilityElement(true)
        setAccessibilityEnabled(true)
        setAccessibilityRole(.splitter)
        setAccessibilityLabel(surface == .sidebar ? say("Width of the sidebar") : say("Width of the panel"))
        if surface == .panel, shell.chats != nil { setAccessibilityIdentifier(AIMark.prefix + "width") }
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    var pointerShape: (area: CGRect, cursor: NSCursor)? { (bounds, .resizeLeftRight) }
    override func resetCursorRects() { addPointerShape() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        // It takes the mouse on both sides of the gap alike, so their middle is the same.
        line.center(in: bounds, isVertical: true)
    }

    override func accessibilityValue() -> Any? {
        say("\(Int(surface == .sidebar ? shell.sides.sidebar : shell.sides.panel)) points")
    }
    override func accessibilityPerformIncrement() -> Bool { step(20); return true }
    override func accessibilityPerformDecrement() -> Bool { step(-20); return true }
    private func step(_ distance: CGFloat) {
        switch surface {
        case .sidebar: shell.stepSidebar(by: distance)
        case .panel: shell.stepPanel(by: distance)
        }
    }

    private func position(_ event: NSEvent) -> CGFloat { superview?.convert(event.locationInWindow, from: nil).x ?? 0 }
    private var layoutNow: ShellLayout? { (superview as? StageView)?.layout }

    override func mouseDown(with event: NSEvent) {
        line.press()
        guard let layout = layoutNow else { return }
        switch surface {
        case .sidebar:
            if event.clickCount == 2 { return shell.finishSidebar(at: ShellLayout.sidebarWidth) }
            grip = position(event) - (shell.look.side == .left ? layout.sidebar.maxX : layout.sidebar.minX)
        case .panel:
            if event.clickCount == 2 { return shell.finishPanel(at: ShellLayout.assistantWidth) }
            grip = position(event) - layout.assistantPanel.minX
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let layout = layoutNow else { return }
        isDragging = true
        let x = position(event) - grip
        switch surface {
        case .sidebar: shell.resizeSidebar(to: layout.sidebarWidth(draggedTo: x))
        case .panel: shell.resizePanel(to: layout.assistantWidth(draggedTo: x))
        }
    }

    override func mouseUp(with event: NSEvent) {
        line.release(isOver: bounds.contains(convert(event.locationInWindow, from: nil)))
        guard isDragging else { return }
        isDragging = false
        switch surface {
        case .sidebar: shell.finishSidebar()
        case .panel: shell.finishPanel()
        }
    }
}
