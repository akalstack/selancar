import AppKit
import SelancarCore
import SwiftUI

/// A page of a split view that made room for the others: a strip with its icon, in its place. The page itself goes on out
/// of sight and keeps its size.
final class FoldedPageView: SurfaceView, ShapesPointer {
    private let shell: ShellModel
    private let pane = PaneModel()
    private let face: HostView<AnyView>
    private let drag: PaneDrag
    private var watch: PointerWatch?
    private static let radius = Theme.buttonRadius
    var tab: TabID? { pane.tab }

    init(shell: ShellModel) {
        self.shell = shell
        face = .of(FoldedPageFace(shell: shell, pane: pane), shell.motion, shell.space.look, isCalm: true)
        drag = PaneDrag(shell: shell, pane: pane)
        super.init(fill: Theme.field, border: Theme.hairline, radius: Self.radius)
        addSubview(face)
        isHidden = true
        watch = PointerWatch(self) { [weak self] in self?.pointer(isOver: $0) }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    func arrange(_ tab: TabID, frame: CGRect, with spring: LayerSpring?) {
        let isNew = isHidden || pane.tab != tab
        if pane.tab != tab { pane.tab = tab }
        isHidden = false
        move(to: frame, with: isNew ? nil : spring)
        face.fill(CGRect(origin: .zero, size: frame.size))
        // It comes where its page was, while the others move over that.
        if isNew, spring != nil { fadeIn(over: MotionToken.fade) }
    }

    func leave() {
        guard !isHidden else { return }
        pointer(isOver: false)
        isHidden = true
        pane.tab = nil
    }

    private func pointer(isOver: Bool) {
        fill = isOver ? Theme.hover : Theme.field
        let owner = ObjectIdentifier(self)
        guard isOver, let tab, let name = shell.name(ofPage: tab) else { return shell.labels.leave(owner) }
        shell.labels.enter(owner, HoverLabels.Label(text: name, detail: say("Click to open it"))) { [weak self] in
            guard let self, !isHidden, let stage = shell.stage as? NSView else { return nil }
            // Beside the icon, not at the end of the long strip.
            return stage.convert(CGRect(x: 0, y: 0, width: bounds.width, height: FoldedPageFace.head), from: self)
        }
    }

    // MARK: Using it

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    var pointerShape: (area: CGRect, cursor: NSCursor)? { (bounds, .pointingHand) }
    override func resetCursorRects() { addPointerShape() }
    override func mouseDown(with event: NSEvent) {
        shell.labels.hide()
        drag.began(event)
    }
    override func mouseDragged(with event: NSEvent) { drag.moved(event) }
    override func mouseUp(with event: NSEvent) {
        if drag.ended(event) { return }
        if bounds.contains(convert(event.locationInWindow, from: nil)) { open(from: .pointer) }
    }

    private func open(from origin: ActionOrigin) { if let tab { shell.unfoldPage(tab, from: origin) } }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let tab else { return nil }
        let menu = NSMenu()
        menu.add(say("Open Page")) { [weak self] in self?.open(from: .pointer) }
        menu.add(say("Take Out of Split View")) { [shell] in shell.takeOut(tab, from: .pointer) }
        menu.addItem(.separator())
        menu.add(say("Close Page")) { [shell] in shell.closeTabs([tab], from: .pointer) }
        return menu
    }

    // MARK: By keyboard

    override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled && !isHidden }
    override var canBecomeKeyView: Bool { acceptsFirstResponder }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() {
        let radius = liveColors.style.radius(Self.radius)
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }
    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " || event.keyCode == 36 {
            open(from: .keyboard)
        } else {
            super.keyDown(with: event)
        }
    }

    override func accessibilityLabel() -> String? { tab.flatMap { shell.name(ofPage: $0) } }
    override func accessibilityValue() -> Any? {
        guard let tab else { return nil }
        return [say("Folded"), shell.needsAnswer(tab) ? say("Needs an answer") : nil].compactMap { $0 }.joined(separator: ", ")
    }
    override func accessibilityPerformPress() -> Bool {
        open(from: .keyboard)
        return true
    }
    override func accessibilityChildren() -> [Any]? { [] }
}

extension ShellModel {
    /// A site or AI waits for the person there.
    func needsAnswer(_ tab: TabID) -> Bool {
        chats?.marks[tab] == .needsAnswer || questions.contains { $0.tab == tab }
    }
}

private struct FoldedPageFace: View {
    /// As high as the bar of a page, so the icon stands beside those of the others.
    static let head = SplitLayout.barHeight
    let shell: ShellModel
    let pane: PaneModel

    var body: some View {
        let _ = WorkCount.built("FoldedPageFace")
        VStack(spacing: 6) {
            if let id = pane.tab, let model = shell.store.models[id] {
                let page = model.page
                Group {
                    if let page {
                        LoadingGlyph(
                            icon: shell.store.icon(of: id), isLoading: page.isLoading, progress: page.progress,
                            hasFailed: page.failure != nil)
                    } else {
                        SiteTile(name: shell.name(ofPage: id) ?? "", size: 16)
                    }
                }
                .frame(width: 20, height: 20)
                .frame(height: Self.head)
                if page?.hasSound == true, !shell.store.isMuted(id) { SoundBars(isMoving: true) }
                if shell.needsAnswer(id) { AgentMarkView(mark: .needsAnswer) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
