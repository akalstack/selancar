import AppKit
import SelancarCore
import SwiftUI

/// A surface that is worked out a little later, because nobody sees it.
protocol CatchesUp: NSView {
    var isBehind: Bool { get }
    func catchUp()
}

extension NSView {
    /// Tests and rehearsals press in a window that is not in front.
    var takesPretendMouse: Bool { HandsOff.isOn || (window as? BrowserWindow)?.pretendsToBeActive ?? false }
}

/// SwiftUI inside one of the large surfaces. The surface decides its size, never the content.
final class HostView<Content: View>: NSHostingView<Content>, CatchesUp, FeelsPointer {
    /// Where the content really is. Nil means everywhere, so clicks beside it reach what is below.
    var clickArea: (() -> CGRect)?
    /// The same for more than one place.
    var clickAreas: (() -> [CGRect])?
    /// What it is called where work is counted.
    var name = "Host"
    /// In the title bar macOS takes a drag for the window, unless a view says no.
    var movesWindow = true
    override var mouseDownCanMoveWindow: Bool { movesWindow && super.mouseDownCanMoveWindow }

    required init(rootView: Content) {
        super.init(rootView: rootView)
        sizingOptions = []
        safeAreaRegions = []
        wantsLayer = true
        PointerLook.add(self)
    }

    override func layout() {
        // Out of sight an animation of the whole app would have it worked out on every frame. Once afterwards is enough,
        // and then nothing is left to do, or to be seen changing, when it comes into view.
        if isLate || isHiddenOrHasHiddenAncestor, !isCatchingUp { return fallBehind() }
        isBehind = false
        isCatchingUp = false
        WorkCount.laidOut(name)
        super.layout()
        // What scrolled to a place that was not built yet needs another look, before anything is drawn.
        var looks = 0
        while laidOut?() == true, looks < 4 {
            looks += 1
            super.layout()
        }
    }
    /// Everything in it has its new place, and nothing of it was drawn yet. True lays it out once more.
    var laidOut: (() -> Bool)?

    /// It only carries what SwiftUI drew. A group without a name around every part is one more thing to step into.
    override func isAccessibilityElement() -> Bool { false }

    /// Shows nothing until something is opened, so the first frame of a new window does not wait for it.
    var isLate = false
    private(set) var isBehind = false
    private var isCatchingUp = false

    private func fallBehind() {
        guard !isBehind else { return }
        isBehind = true
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(self?.isLate == true ? 150 : 400))
            self?.catchUp()
        }
    }

    func catchUp() {
        guard isBehind else { return }
        isLate = false
        isCatchingUp = true
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        if isBehind { needsLayout = true }
    }

    /// macOS does not say that the pointer left what is hidden. A button would come back lit, wherever the pointer is then.
    override func viewDidHide() {
        super.viewDidHide()
        forgetPointer()
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isLit = true
        if !isOnTop(at: event.locationInWindow) { forgetPointer() }
    }

    override func mouseMoved(with event: NSEvent) {
        pointerIs(at: isOnTop(at: event.locationInWindow) ? event.locationInWindow : nil)
        if isLit { super.mouseMoved(with: event) }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isLit = false
    }

    /// SwiftUI was told that the pointer came, and not that it left. After it heard that it left, a movement is not enough
    /// for it: it waits to hear that the pointer came, and macOS says that only once.
    private(set) var isLit = false
    var pointerView: NSView? { self }

    func pointerIs(at point: CGPoint?) {
        guard let point else { return isLit ? forgetPointer() : () }
        guard !isLit else { return }
        isLit = true
        tell(.mouseEntered, at: point)
    }

    private func forgetPointer() {
        isLit = false
        tell(.mouseExited, at: CGPoint(x: -1000, y: -1000))
    }

    private func tell(_ type: NSEvent.EventType, at point: CGPoint) {
        for area in trackingAreas {
            let event = NSEvent.enterExitEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window?.windowNumber ?? 0, context: nil, eventNumber: 0,
                trackingNumber: unsafeBitCast(area, to: Int.self), userData: nil)
            guard let event, let owner = area.owner as? NSResponder else { continue }
            type == .mouseEntered ? owner.mouseEntered(with: event) : owner.mouseExited(with: event)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        takesPretendMouse || super.acceptsFirstMouse(for: event)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let clickArea, let superview, !clickArea().contains(convert(point, from: superview)) { return nil }
        if let clickAreas, let superview {
            let place = convert(point, from: superview)
            guard clickAreas().contains(where: { $0.contains(place) }) else { return nil }
        }
        return super.hitTest(point)
    }
}

extension HostView<AnyView> {
    /// Any view of the shell, with what all of them need.
    /// - Parameter isCalm: It only plays animations of its own. A spring that moves the tabs would otherwise have it laid
    ///   out on every frame too, for a change nobody can see.
    static func of(
        _ view: some View, _ motion: MotionSettings, _ look: ProfileLook?, isCalm: Bool = false,
        on place: @escaping () -> PicturePlace? = { nil }, tint: @escaping () -> Shade? = { nil }
    ) -> HostView<AnyView> {
        let content = view.stageEnvironment(motion, look, on: place, tint: tint)
        let host = HostView(rootView: isCalm ? AnyView(content.transaction { $0.animation = nil }) : AnyView(content))
        host.name = name(of: view)
        return host
    }

    /// "ModifiedContent<ChatTitle, …>" is called ChatTitle.
    private static func name(of view: some View) -> String {
        let name = String(describing: type(of: view))
        return String(name.replacing("ModifiedContent<", with: "").prefix { $0 != "," && $0 != "<" })
    }
}

extension NSView {
    /// SwiftUI lays its content out again whenever a frame is set, also when it is the same one.
    func fill(_ frame: CGRect) { if self.frame != frame { self.frame = frame } }
}

/// Holds views that belong together, at the place of the window's content. It never moves, so what is in it can change as one
/// picture. Nothing of it can be clicked but the views in it.
final class StillView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }
    convenience init(_ views: [NSView]) {
        self.init(frame: .zero)
        for view in views { addSubview(view) }
    }
    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}

/// A flat colored surface whose layer can move, grow and round its corners. It follows light and dark.
class SurfaceView: NSView {
    var fill: ThemeColor? { didSet { needsDisplay = true } }
    var border: ThemeColor? { didSet { needsDisplay = true } }
    enum BorderRule { case always, withContrast }
    /// Which corners are round. The others belong to a larger surface.
    var corners: CACornerMask = .all { didSet { if corners != oldValue { needsDisplay = true } } }
    var showsBorder = BorderRule.always
    /// In the standard look. The theme can make corners rounder or square.
    private var radius: CGFloat = 0

    /// In a theme with colors.
    private var ground: WindowGround?

    /// - Parameter ground: It lies on the frame of the window as this layer. Such a surface clips.
    init(
        fill: ThemeColor? = nil, border: ThemeColor? = nil, radius: CGFloat = 0, clips: Bool = false,
        ground role: Palette.Role? = nil
    ) {
        self.fill = fill
        self.border = border
        super.init(frame: .zero)
        if let role {
            let ground = WindowGround(role)
            self.ground = ground
            addSubview(ground)
        }
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = radius
        self.radius = radius
        layer?.masksToBounds = clips || ground != nil
    }

    /// The gradient of the window stays where it is while the surface goes to its new place.
    func keepGround(with spring: LayerSpring?) { ground?.follow(with: spring) }
    var showsGround: Bool {
        get { ground?.isHidden == false }
        set { ground?.isHidden = !newValue }
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    /// Corners that follow the surface to where it goes.
    func round(to radius: CGFloat, with spring: LayerSpring?) {
        self.radius = radius
        setCornerRadius(liveColors.style.radius(radius), with: spring)
    }

    override func updateLayer() {
        layer?.cornerRadius = liveColors.style.radius(radius)
        layer?.maskedCorners = corners
        layer?.backgroundColor = fill?.cg(in: self)
        let strong = DisplayNeeds.shared.increasesContrast
        layer?.borderColor = border.map { (strong ? Theme.strongEdge : $0).cg(in: self) }
        layer?.borderWidth = border == nil || (showsBorder == .withContrast && !strong) ? 0 : 1
    }

    /// The model is already where the movement ends. While it is on its way, a click counts only where the
    /// surface can be seen.
    override func hitTest(_ point: NSPoint) -> NSView? {
        if isMovingOnScreen, !frameOnScreen.contains(point) { return nil }
        let hit = super.hitTest(point)
        return hit === self && fill == nil ? nil : hit
    }
}

extension CACornerMask {
    static let all: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
    /// In a view that counts from its top.
    static let upper: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    static let lower: CACornerMask = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
}

/// The sheet that the toolbar and the page lie on. It is seen above the page, between cards, and as the paper of a new tab.
final class SheetView: SurfaceView {
    init() { super.init(fill: Theme.surface, border: Theme.sheetEdge, radius: Theme.sheetRadius) }
    required init?(coder: NSCoder) { fatalError("Not used") }

    var toolbarBottom: CGFloat = 0
    /// The empty space of the toolbar moves the window.
    override func hitTest(_ point: NSPoint) -> NSView? { point.y < toolbarBottom ? nil : super.hitTest(point) }

    override func updateLayer() {
        super.updateLayer()
        layer?.shadowColor = Theme.shadow.cg(in: self)
        layer?.shadowOpacity = effectiveAppearance.side.isDark ? 0 : 0.10
        layer?.shadowRadius = 5
        layer?.shadowOffset = CGSize(width: 0, height: 1)
    }
}
