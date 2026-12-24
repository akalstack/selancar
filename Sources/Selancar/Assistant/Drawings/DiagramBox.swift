import AppKit
import SelancarCore
import SwiftUI

/// A diagram in an answer. While AI writes it, one quiet line stands in its place, and then it is there as a whole.
final class DiagramBox: AnswerBox {
    /// It shall be seen large.
    var open: (DiagramBox) -> Void = { _ in }
    private var code = AnswerDocument.Code(id: 0, language: "mermaid")
    private(set) var diagram: Diagram?
    private var pictures: [CGFloat: DiagramPicture] = [:]
    private let scroll = SidewaysScroll()
    let canvas = DiagramCanvas()
    private let motion: MotionSettings
    private let line: HostView<AnyView>
    private let button: HostView<AnyView>
    private let nearness = DiagramNearness()
    private var isNew = true
    private var elements: [NSAccessibilityElement] = []
    private static let waiting: CGFloat = 40, edge: CGFloat = 6

    init(motion: MotionSettings) {
        self.motion = motion
        line = HostView(rootView: AnyView(EmptyView()))
        button = HostView(rootView: AnyView(EmptyView()))
        super.init(frame: .zero)
        wantsLayer = true
        line.rootView = AnyView(DrawingLine().environment(motion))
        button.rootView = AnyView(
            DiagramButton(nearness: nearness) { [weak self] in self.map { $0.open($0) } }
                .environment(motion).environment(\.hasHoverLabels, true).tint(Theme.accent).ruledRing())
        scroll.documentView = canvas
        scroll.isHidden = true
        button.isHidden = true
        for view in [line, scroll, button] { addSubview(view) }
        canvas.clicked = { [weak self] in self.map { $0.open($0) } }
        addTrackingArea(
            NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Drawing a diagram")
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    static func isDiagram(_ code: AnswerDocument.Code) -> Bool {
        guard code.language == "mermaid" else { return false }
        guard code.isClosed else { return true }
        if case .success = DiagramShelf.shared.diagram(code.lines.joined(separator: "\n")) { return true }
        return false
    }

    override var paper: Color { didSet { canvas.paper = paper } }
    var source: String { code.lines.joined(separator: "\n") }
    override var words: String { source }
    override func takes(_ code: AnswerDocument.Code) -> Bool { Self.isDiagram(code) }

    override func show(_ code: AnswerDocument.Code) {
        let isSame = code == self.code
        self.code = code
        guard !isSame, code.isClosed, case .success(let diagram) = DiagramShelf.shared.diagram(source) else { return }
        self.diagram = diagram
        pictures = [:]
        isNew = true
        line.isHidden = true
        scroll.isHidden = false
        button.isHidden = false
        setAccessibilityLabel(diagram.summary)
        elements = diagram.parts.map { part in
            let element = NSAccessibilityElement()
            element.setAccessibilityRole(.staticText)
            element.setAccessibilityValue(part)
            element.setAccessibilityParent(self)
            return element
        }
        needsLayout = true
    }

    /// The layout depends on the room only in steps, so dragging an edge does not draw it anew all the time.
    private func picture(for width: CGFloat) -> DiagramPicture? {
        guard let diagram else { return nil }
        let room = max(200, (width / 40).rounded(.down) * 40)
        if let known = pictures[room] { return known }
        if pictures.count > 12 { pictures = [:] }
        let picture = DiagramShelf.shared.picture(diagram, room: room)
        pictures[room] = picture
        return picture
    }

    /// Made to fit as long as it can be read. Otherwise it has its full size and moves sideways.
    private static func scale(_ picture: DiagramPicture, in width: CGFloat) -> CGFloat {
        let fits = width / max(picture.size.width + 2, 1)
        return fits >= 1 ? 1 : fits >= DiagramPicture.smallest ? fits : 1
    }

    override func height(for width: CGFloat) -> CGFloat {
        guard let picture = picture(for: width) else { return Self.waiting }
        return ceil(picture.size.height * Self.scale(picture, in: width)) + Self.edge * 2
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        line.frame = CGRect(x: 0, y: 0, width: bounds.width, height: Self.waiting)
        guard let picture = picture(for: bounds.width) else { return }
        let scale = Self.scale(picture, in: bounds.width)
        scroll.frame = bounds
        canvas.show(picture, scale: scale)
        let size = CGSize(width: ceil(picture.size.width * scale), height: ceil(picture.size.height * scale))
        let left = max(0, ((bounds.width - size.width) / 2).rounded(.down))
        canvas.offset = CGPoint(x: left, y: Self.edge)
        canvas.frame = CGRect(x: 0, y: 0, width: max(bounds.width, size.width + 2), height: bounds.height)
        button.frame = CGRect(x: bounds.width - 32, y: 2, width: 30, height: 30)
        for element in elements { element.setAccessibilityFrameInParentSpace(NSRect(origin: .zero, size: bounds.size)) }
    }

    override func takeNew() -> [(line: Int, rect: CGRect)] {
        guard isNew else { return [] }
        isNew = false
        return [(diagram == nil ? 0 : 1, bounds)]
    }

    override func mouseEntered(with event: NSEvent) { nearness.isNear = true }
    override func mouseExited(with event: NSEvent) { nearness.isNear = false }
    override func accessibilityChildren() -> [Any]? { elements + (diagram == nil ? [] : [button]) }
}

/// Draws a diagram at a size, sharp at every one.
final class DiagramCanvas: NSView {
    private(set) var picture = DiagramPicture()
    private(set) var scale: CGFloat = 1
    var offset = CGPoint.zero { didSet { if offset != oldValue { needsDisplay = true } } }
    var paper = Theme.surface { didSet { needsDisplay = true } }
    var clicked: (() -> Void)?
    /// The hand moves it.
    var isGrabbed = false

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    func show(_ picture: DiagramPicture, scale: CGFloat) {
        guard picture != self.picture || scale != self.scale else { return }
        self.picture = picture
        self.scale = scale
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.translateBy(x: offset.x, y: offset.y)
        context.scaleBy(x: scale, y: scale)
        DiagramPainter(picture: picture, paper: paper).draw(in: context)
        context.restoreGState()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func resetCursorRects() {
        if clicked != nil { addCursorRect(visibleRect, cursor: .pointingHand) }
        if isGrabbed { addCursorRect(visibleRect, cursor: .openHand) }
    }

    override func mouseDown(with event: NSEvent) { if clicked == nil, !isGrabbed { super.mouseDown(with: event) } }
    override func mouseDragged(with event: NSEvent) {
        guard isGrabbed, let scroll = enclosingScrollView else { return super.mouseDragged(with: event) }
        let clip = scroll.contentView, zoom = scroll.magnification
        let place = CGPoint(x: clip.bounds.minX - event.deltaX / zoom, y: clip.bounds.minY - event.deltaY / zoom)
        clip.scroll(to: clip.constrainBoundsRect(CGRect(origin: place, size: clip.bounds.size)).origin)
        scroll.reflectScrolledClipView(clip)
    }
    override func mouseUp(with event: NSEvent) {
        guard let clicked else { return super.mouseUp(with: event) }
        if visibleRect.contains(convert(event.locationInWindow, from: nil)) { clicked() }
    }
}

@Observable
private final class DiagramNearness { var isNear = false }

private struct DrawingLine: View {
    var body: some View {
        Label("Drawing a diagram", systemImage: "point.3.connected.trianglepath.dotted")
            .font(.system(size: 13)).foregroundStyle(Theme.quiet)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// Quiet until the pointer or the keyboard is there.
private struct DiagramButton: View {
    let nearness: DiagramNearness
    let open: () -> Void
    @FocusState private var isFocused: Bool
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        IconButton(
            symbol: "arrow.up.left.and.arrow.down.right", label: "Open the diagram large", size: 26, iconSize: 11, reach: 0,
            action: open
        )
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.surface.opacity(0.85)))
        .focused($isFocused)
        .animation(motion.fade) { $0.opacity(nearness.isNear || isFocused ? 1 : 0) }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
