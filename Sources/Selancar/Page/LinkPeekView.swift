import AppKit
import SelancarCore
import SwiftUI

/// The panel over the page. It is laid out once at its full size. What moves is its layer, from the link and back to it.
final class LinkPeekView: SurfaceView {
    let id: TabID
    private let shell: ShellModel
    /// Between the page below and the panel. A click on it closes.
    private let ground = SurfaceView(fill: Theme.veil)
    private let panel = SurfaceView(fill: Theme.surface, border: Theme.floatingEdge, radius: Theme.sheetRadius)
    private let head: HostView<AnyView>
    private let host: PageHostView
    /// The link, in this view. Nil when a key opened it.
    private let start: CGRect?
    private(set) var isClosing = false
    static let headHeight: CGFloat = 44

    init(_ id: TabID, shell: ShellModel, from start: CGRect?) {
        (self.id, self.shell, self.start) = (id, shell, start)
        head = HostView.of(LinkPeekHead(shell: shell, id: id), shell.motion, shell.space.look)
        host = PageHostView(shell: shell)
        super.init(clips: true)
        ground.alphaValue = VeilView.strength
        [ground, panel].forEach(addSubview)
        [head, host].forEach(panel.addSubview)
        panel.layer?.shadowOpacity = 0.3
        panel.layer?.shadowRadius = 24
        panel.layer?.shadowOffset = CGSize(width: 0, height: 10)
        host.setPlace(.sheet, with: nil)
        panel.setAccessibilityElement(false)
        panel.setAccessibilityRole(.group)
        panel.setAccessibilityLabel(say("A look at a link"))
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    // MARK: Where it is

    /// The page below stays visible around it.
    static func panel(in area: CGSize) -> CGRect {
        let side = max(16, min(96, (area.width * 0.07).rounded())), top = max(12, min(32, (area.height * 0.04).rounded()))
        let width = min(area.width - side * 2, 1240)
        return CGRect(
            x: ((area.width - width) / 2).rounded(), y: top, width: max(0, width), height: max(0, area.height - top * 2))
    }

    /// Only the page in it.
    static func page(in area: CGSize) -> CGRect {
        let panel = panel(in: area)
        return CGRect(x: panel.minX, y: panel.minY + headHeight, width: panel.width, height: max(0, panel.height - headHeight))
    }

    func follow(over area: CGRect, with spring: LayerSpring?) {
        guard !isClosing else { return }
        move(to: area, with: spring)
        ground.move(to: bounds, with: spring)
        let place = Self.panel(in: area.size)
        panel.move(to: place, with: spring)
        head.fill(CGRect(x: 0, y: 0, width: place.width, height: Self.headHeight))
        let page = CGRect(x: 0, y: Self.headHeight, width: place.width, height: max(0, place.height - Self.headHeight))
        host.arrange(tab: id, page: shell.store.models[id]?.page, frame: page, rest: page.size, isHidden: false, .none)
        layoutShadow()
    }

    private func layoutShadow() {
        panel.layer?.shadowPath = CGPath(
            roundedRect: panel.bounds, cornerWidth: Theme.sheetRadius, cornerHeight: Theme.sheetRadius, transform: nil)
        panel.layer?.shadowColor = Theme.shadow.cg(in: self)
    }

    // MARK: Open and close

    func open(over area: CGRect) {
        follow(over: area, with: nil)
        guard let start else { return }
        if let spring, let place = place(for: start) {
            panel.grow(from: place, radius: Theme.buttonRadius, with: spring)
        }
        [ground, panel].forEach { $0.fadeIn(over: MotionToken.fade) }
    }

    /// The panel keeps its shape on the way, so the link is only as wide as it.
    private func place(for link: CGRect) -> CGRect? {
        let size = panel.frame.size
        guard size.width > 0 else { return nil }
        let scale = max(0.08, min(0.4, link.width / size.width))
        let small = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(origin: CGPoint(x: link.midX - small.width / 2, y: link.midY - small.height / 2), size: small)
    }

    private var spring: LayerSpring? { shell.motion.effects == .reduced ? nil : shell.motion.layerSpring(.page) }

    /// Back to the link, from wherever it is right now.
    func close(from origin: ActionOrigin, then end: @escaping () -> Void) {
        guard !isClosing else { return end() }
        isClosing = true
        let hadKeyboard = hasKeyboard
        func gone() {
            host.leave()
            removeFromSuperview()
            end()
        }
        defer { if hadKeyboard { shell.focusForView() } }
        guard origin == .pointer else { return gone() }
        if let spring, let start, let place = place(for: start) { panel.shrink(to: place, with: spring) }
        [ground, panel].forEach { $0.fade(to: 0, over: MotionToken.fade) }
        Task {
            try? await Task.sleep(for: .seconds(MotionToken.fade + 0.05))
            gone()
        }
    }

    /// Its page is a tab now, or another one comes.
    func leave() {
        isClosing = true
        host.leave()
        removeFromSuperview()
    }

    /// Where the page is on the stage right now, also halfway through opening.
    var pageOnStage: CGRect {
        let panel = panel.frameOnScreen, scale = panel.width / max(1, self.panel.frame.width), head = Self.headHeight * scale
        return CGRect(x: panel.minX, y: panel.minY + head, width: panel.width, height: max(1, panel.height - head))
            .offsetBy(dx: frameOnScreen.minX, dy: frameOnScreen.minY)
    }
    var panelOnStage: CGRect { panel.frameOnScreen.offsetBy(dx: frameOnScreen.minX, dy: frameOnScreen.minY) }
    var isMoving: Bool { panel.isMovingOnScreen }

    // MARK: Who uses it

    var hasKeyboard: Bool { (window?.firstResponder as? NSView)?.isDescendant(of: self) == true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isClosing, let hit = super.hitTest(point) else { return nil }
        // The edge of the panel is no place beside it.
        return hit === ground ? self : hit
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }
    override func mouseDown(with event: NSEvent) {
        let place = convert(event.locationInWindow, from: nil)
        if !panel.frame.contains(place) { shell.closePeek(from: .pointer) }
    }
}

/// Whose page it is, and what can be done with it. Always in view, and no theme changes how it looks.
private struct LinkPeekHead: View {
    let shell: ShellModel
    let id: TabID

    var body: some View {
        let page = shell.store.models[id]?.page
        HStack(spacing: 8) {
            if shell.peekAsks {
                Text(ShellModel.peekQuestion).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 8)
                NoticeButton(title: say("Close Anyway"), isMain: false) { shell.closePeek(from: .pointer, always: true) }
                NoticeButton(title: say("Keep Open"), isMain: true) { shell.stayInPeek() }
            } else {
                LoadingGlyph(
                    icon: page?.favicon, isLoading: page?.isLoading == true, progress: page?.progress ?? 0,
                    hasFailed: page?.failure != nil)
                if page?.url?.isInsecure == true, page?.failure == nil { NotSecure(bar: 400) }
                if let page {
                    PeekAddress(url: page.url, name: AddressSite.name(of: page, in: shell))
                }
                Spacer(minLength: 8)
                NoticeButton(title: say("Open as Tab"), isMain: true) { shell.openPeekAsTab(from: .pointer) }
                    .help(say("Open as Tab (⌘↩)"))
                IconButton(symbol: "xmark", label: say("Close"), keys: "esc", iconSize: 12) { shell.closePeek(from: .pointer) }
            }
        }
        .padding(.leading, 14).padding(.trailing, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .keepingPeopleSafe()
        .accessibilityElement(children: .contain)
    }
}

/// The site in full, and behind it as much of the address as there is room for.
struct PeekAddress: View {
    let url: URL?
    let name: String

    var body: some View {
        HStack(spacing: 6) {
            Text(name).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.head).layoutPriority(1)
            if let rest = url.map(Self.rest), !rest.isEmpty {
                Text(rest).words(12).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.tail)
            }
        }
        .help(url?.absoluteString ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
    }

    static func rest(_ url: URL) -> String {
        let path = url.path(percentEncoded: false)
        return (path == "/" ? "" : path) + (url.query(percentEncoded: false).map { "?" + $0 } ?? "")
    }
}
