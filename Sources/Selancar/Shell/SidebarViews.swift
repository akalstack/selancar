import AppKit
import SelancarCore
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

/// Changes the width of the sidebar or of the AI panel. A double click brings back the usual one.
final class SurfaceEdge: NSView {
    enum Surface { case sidebar, panel }
    private let surface: Surface
    private let shell: ShellModel
    private let line = SurfaceView(fill: Theme.accent.opacity(0.8), radius: 1.5)
    private var grip: CGFloat = 0
    private var isDragging = false

    init(of surface: Surface, shell: ShellModel) {
        self.surface = surface
        self.shell = shell
        super.init(frame: .zero)
        line.alphaValue = 0
        addSubview(line)
        addTrackingArea(
            NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityEnabled(true)
        setAccessibilityRole(.splitter)
        setAccessibilityLabel(surface == .sidebar ? "Width of the sidebar" : "Width of the AI panel")
        if surface == .panel { setAccessibilityIdentifier(AIMark.prefix + "width") }
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        line.frame = CGRect(x: bounds.midX - 1.5, y: bounds.midY - 26, width: 3, height: 44)
    }

    override func accessibilityValue() -> Any? {
        "\(Int(surface == .sidebar ? shell.look.sidebarWidth : shell.look.panelWidth)) points"
    }
    override func accessibilityPerformIncrement() -> Bool { step(20); return true }
    override func accessibilityPerformDecrement() -> Bool { step(-20); return true }
    private func step(_ distance: CGFloat) {
        switch surface {
        case .sidebar: shell.stepSidebar(by: distance)
        case .panel: shell.stepPanel(by: distance)
        }
    }

    override func mouseEntered(with event: NSEvent) { line.fade(to: 1, over: MotionToken.fade) }
    override func mouseExited(with event: NSEvent) { if !isDragging { line.fade(to: 0, over: MotionToken.fade) } }

    private func position(_ event: NSEvent) -> CGFloat { superview?.convert(event.locationInWindow, from: nil).x ?? 0 }
    private var layoutNow: ShellLayout? { (superview as? StageView)?.layout }

    override func mouseDown(with event: NSEvent) {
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
        guard isDragging else { return }
        isDragging = false
        switch surface {
        case .sidebar: shell.finishSidebar()
        case .panel: shell.finishPanel()
        }
        if !bounds.contains(convert(event.locationInWindow, from: nil)) { line.fade(to: 0, over: MotionToken.fade) }
    }
}
