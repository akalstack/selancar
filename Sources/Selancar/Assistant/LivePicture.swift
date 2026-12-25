import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// The page AI works on, small: the page itself, laid out as large as it is beside the panel and drawn smaller. So it is
/// always how the page is now, and it can grow into the real page without anything being laid out again.
///
/// It takes neither the keyboard nor clicks for the page. Out of sight it lets go of the page, and then nothing of it is
/// left to do. A page that is in view in another window, or belongs to one, is shown as a picture that is taken anew.
final class LivePicture: SurfaceView, ShapesPointer {
    static let radius: CGFloat = 12
    private let shell: ShellModel
    /// Draws what lies on it smaller. The page does not know.
    private let lens = SurfaceView(fill: Theme.surface, radius: LivePicture.radius, clips: true)
    private let still = NSView()
    private let sign: HostView<AnyView>
    private(set) var tab: TabID?
    private var pageView: NSView?
    private var taking: Task<Void, Never>?
    private var pageSize: CGSize = .zero
    private let edge = SurfaceView(border: Theme.hairline, radius: LivePicture.radius)

    private var watch: PointerWatch?
    /// What a click does, where that is not going to the page.
    var chosen: ((TabID, ActionOrigin) -> Void)?

    init(shell: ShellModel) {
        self.shell = shell
        sign = .of(ExpandSign(), shell.motion, shell.space.look)
        super.init(fill: Theme.surface, radius: Self.radius)
        still.wantsLayer = true
        still.layer?.contentsGravity = .resizeAspectFill
        still.layer?.masksToBounds = true
        still.layer?.cornerRadius = Self.radius
        for view in [lens, still, edge, sign] { addSubview(view) }
        sign.alphaValue = 0
        isHidden = true
        watch = PointerWatch(self, rests: true) { [unowned self] in sign.fade(to: $0 ? 1 : 0, over: MotionToken.fade) }
        setAccessibilityElement(true)
        setAccessibilityEnabled(true)
        setAccessibilityRole(.button)
        KeyboardRing.shared.rule(self)
        setAccessibilityIdentifier(AIMark.prefix + "picture")
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    /// The page itself is on screen, not a picture of it.
    var isLive: Bool { pageView != nil }

    override func updateLayer() {
        super.updateLayer()
        still.layer?.cornerRadius = liveColors.style.radius(Self.radius)
        layer?.shadowColor = Theme.shadow.cg(in: self)
        layer?.shadowOpacity = shell.motion.effects == .full ? 0.16 : 0
        layer?.shadowRadius = 10
        layer?.shadowOffset = CGSize(width: 0, height: 4)
    }

    // MARK: What it shows

    /// - Parameters:
    ///   - size: How large the page is in the window.
    ///   - takesPageInView: The picture covers the page of its own window, so it can have it.
    func show(_ tab: TabID, at size: CGSize, takesPageInView: Bool = false) {
        guard let page = shell.profile.model(tab)?.page, size.width > 0 else { return hide() }
        let isOwn = shell.store.models[tab] != nil && (takesPageInView || shell.center?.hands.isInView(tab) != true)
        let isNew = self.tab != tab
        if isNew { letGo() }
        self.tab = tab
        pageSize = size
        if isOwn {
            taking?.cancel()
            taking = nil
            still.isHidden = true
            let view = page.engine.view
            if view.superview !== lens {
                view.autoresizingMask = []
                view.isHidden = false
                lens.addSubview(view)
                view.setFrameOrigin(.zero)
            }
            if view.frame.size != size { view.setFrameSize(size) }
            pageView = view
        } else if taking == nil {
            letGoOfPage()
            still.isHidden = false
            taking = Task { [weak self] in
                while !Task.isCancelled {
                    guard let image = await page.engine.snapshot(), !Task.isCancelled else { return }
                    self?.still.layer?.contents = image
                    try? await Task.sleep(for: .seconds(2), tolerance: .milliseconds(500))
                }
            }
        }
        fit()
        let title = page.displayTitle
        setAccessibilityLabel(say("Watch: \(title)"))
        toolTip = say("Show \(title)")
    }

    /// The page goes back behind the window, where AI goes on with it.
    func letGo() {
        taking?.cancel()
        taking = nil
        still.layer?.contents = nil
        letGoOfPage()
        tab = nil
    }

    private func letGoOfPage() {
        guard let view = pageView else { return }
        pageView = nil
        // Another part of the window may show it already.
        guard view.superview === lens else { return }
        view.removeFromSuperview()
        shell.center?.hands.viewChanged()
    }

    func hide() {
        letGo()
        isHidden = true
    }

    private func fit() {
        for view in [lens, still, edge] { view.fill(bounds) }
        sign.fill(CGRect(x: bounds.width - 36, y: 8, width: 28, height: 28))
        guard pageSize.width > 0 else { return }
        let scale = bounds.width / pageSize.width
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        lens.layer?.sublayerTransform = CATransform3DMakeScale(scale, scale, 1)
        CATransaction.commit()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fit()
    }

    // MARK: Using it

    override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled && !isHidden }
    override var canBecomeKeyView: Bool { acceptsFirstResponder }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: Self.radius, yRadius: Self.radius).fill()
    }
    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " || event.keyCode == 36 {
            open(from: .keyboard)
        } else {
            super.keyDown(with: event)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    var pointerShape: (area: CGRect, cursor: NSCursor)? { (bounds, .pointingHand) }
    override func resetCursorRects() { addPointerShape() }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { open(from: .pointer) }
    }

    private func open(from origin: ActionOrigin) {
        guard let tab else { return }
        if let chosen { chosen(tab, origin) } else { shell.showPage(ofTask: tab, from: origin) }
    }

    override func accessibilityPerformPress() -> Bool {
        open(from: .keyboard)
        return true
    }
    /// The page is read in its own place, not in here.
    override func accessibilityChildren() -> [Any]? { [] }
}

private struct ExpandSign: View {
    var body: some View {
        Sign("arrow.up.left.and.arrow.down.right").font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.ink)
            .frame(width: 26, height: 26)
            .background(Circle().fill(Theme.input).strokeBorder(Theme.hairline))
            .accessibilityHidden(true)
    }
}
