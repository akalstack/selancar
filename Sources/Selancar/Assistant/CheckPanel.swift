import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// A small window over the person's own page, with the part of AI's page that tests whether a person is there. It is the
/// real page, as large as it was laid out, so the site sees no other window and nothing begins anew. The page below stays
/// as it is.
///
/// What the person does in here is not taking over from AI, and no AI sees it.
final class CheckPanel: SurfaceView {
    private static let head: CGFloat = 60
    private static let foot: CGFloat = 54
    private static let side: CGFloat = 12
    private let shell: ShellModel
    private let checks: PersonChecks
    /// Shows a part of the page.
    private let lens = SurfaceView(fill: Theme.surface, radius: 8, clips: true)
    private let edge = SurfaceView(border: Theme.hairline, radius: 8)
    private let top: NSView
    private let bottom: NSView
    private var pageView: NSView?
    private var shown: String?
    private var isClosing = false
    var closed: () -> Void = {}

    init(_ checks: PersonChecks, shell: ShellModel) {
        self.shell = shell
        self.checks = checks
        top = HostView.of(CheckHead(checks: checks), shell.motion, shell.space.look)
        bottom = HostView.of(CheckFoot(checks: checks), shell.motion, shell.space.look)
        super.init(fill: Theme.input, border: Theme.floatingEdge, radius: Theme.sheetRadius)
        for view in [lens, edge, top, bottom] { addSubview(view) }
        setAccessibilityElement(false)
        setAccessibilityRole(.group)
        setAccessibilityLabel(say("Test of a site"))
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func updateLayer() {
        super.updateLayer()
        layer?.shadowColor = Theme.shadow.cg(in: self)
        layer?.shadowOpacity = 0.3
        layer?.shadowRadius = 24
        layer?.shadowOffset = CGSize(width: 0, height: 10)
    }

    // MARK: Open and close

    /// - Parameter start: Where the page was small, or nil when it was nowhere.
    func open(in stage: NSView, below: NSView?, over area: CGRect, from start: CGRect?) {
        if superview == nil { stage.addSubview(self, positioned: below == nil ? .above : .below, relativeTo: below) }
        let isFirst = shown == nil
        shown = checks.openID
        take()
        frame = place(over: area)
        arrange()
        if isFirst {
            if let start, let spring = shell.motion.layerSpring(.message), shell.motion.effects != .reduced {
                grow(from: start, radius: LivePicture.radius, with: spring)
                fadeIn(over: MotionToken.fade)
            } else {
                fadeIn(over: MotionToken.fade)
            }
        }
        if let pageView { window?.makeFirstResponder(pageView) }
        if let words = checks.open?.words {
            shell.announce(say("\(words.site) wants to know that a person is there") + ". " + (checks.count ?? ""))
        }
    }

    /// The page goes back to where AI had it.
    /// - Parameter end: Where that is on screen now.
    func close(to end: CGRect?) {
        guard !isClosing else { return }
        isClosing = true
        letGo()
        closed()
        let now = frameOnScreen
        fade(to: 0, over: MotionToken.fade)
        if let end, let spring = shell.motion.layerSpring(.message), shell.motion.effects != .reduced {
            // It lets go of its place, and shrinks around the middle of where the page is small now.
            let scale = max(0.2, end.width / max(1, now.width))
            let size = CGSize(width: now.width * scale, height: now.height * scale)
            move(
                to: CGRect(x: end.midX - size.width / 2, y: end.midY - size.height / 2, width: size.width, height: size.height),
                with: spring)
        }
        Task {
            try? await Task.sleep(for: .seconds(MotionToken.fade + 0.05))
            removeFromSuperview()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { isClosing ? nil : super.hitTest(point) }

    /// Another part of the window takes no keys while the person is in here.
    var hasKeyboard: Bool { (window?.firstResponder as? NSView)?.isDescendant(of: self) == true }

    /// Escape puts it away, also while the site's own test has the keyboard. The task still waits.
    func escape() -> Bool {
        guard !isClosing else { return false }
        checks.close()
        return true
    }

    // MARK: The page

    private func take() {
        guard let item = checks.open, let page = shell.profile.model(item.tab)?.page else { return letGo() }
        let view = page.engine.view
        guard view !== pageView || view.superview !== lens else { return }
        letGo()
        // It keeps the size it has. Another one would let the site lay everything out again, and begin its test anew.
        view.autoresizingMask = []
        view.isHidden = false
        lens.addSubview(view)
        pageView = view
    }

    private func letGo() {
        guard let view = pageView else { return }
        pageView = nil
        guard view.superview === lens else { return }
        view.removeFromSuperview()
        shell.center?.hands.viewChanged()
    }

    // MARK: Where everything is

    /// The part of the page that matters, with a little around it.
    private func part(in room: CGSize) -> CGRect {
        let page = pageView?.frame.size ?? CGSize(width: 480, height: 480)
        let test = checks.open?.place
        let wanted =
            test.map { CGSize(width: max($0.width + 48, 440), height: max($0.height + 48, 400)) }
            // Nobody knows where it is, so nothing at the sides may be cut off.
            ?? CGSize(width: page.width, height: 480)
        let size = CGSize(
            width: min(wanted.width, page.width, room.width).rounded(),
            height: min(wanted.height, page.height, room.height).rounded())
        let middle = test.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: page.width / 2, y: size.height / 2)
        return CGRect(
            x: min(max(0, middle.x - size.width / 2), page.width - size.width).rounded(),
            y: min(max(0, middle.y - size.height / 2), page.height - size.height).rounded(), width: size.width,
            height: size.height)
    }

    private func place(over area: CGRect) -> CGRect {
        let bounds = superview?.bounds ?? area
        let room = CGSize(width: bounds.width - 32 - Self.side * 2, height: bounds.height - 32 - Self.head - Self.foot)
        let part = part(in: room)
        let size = CGSize(
            width: max(part.width + Self.side * 2, min(420, bounds.width - 32)), height: part.height + Self.head + Self.foot)
        // Over the page, or over as much of it as there is.
        return CGRect(
            x: min(max(16, area.midX - size.width / 2), bounds.width - size.width - 16).rounded(),
            y: min(max(16, area.midY - size.height / 2), bounds.height - size.height - 16).rounded(), width: size.width,
            height: size.height)
    }

    /// The test got larger, for example when its pictures come, or the window has another size.
    func follow(over area: CGRect, with spring: LayerSpring?) {
        guard !isClosing else { return }
        let next = place(over: area)
        if next != frame { move(to: next, with: spring) }
        arrange()
    }

    private func arrange() {
        top.fill(CGRect(x: 0, y: 0, width: bounds.width, height: Self.head))
        bottom.fill(CGRect(x: 0, y: bounds.height - Self.foot, width: bounds.width, height: Self.foot))
        let middle = CGRect(
            x: Self.side, y: Self.head, width: bounds.width - Self.side * 2, height: bounds.height - Self.head - Self.foot)
        let part = part(in: middle.size)
        let hole = CGRect(x: (middle.midX - part.width / 2).rounded(), y: middle.minY, width: part.width, height: part.height)
        lens.fill(hole)
        edge.fill(hole)
        pageView?.setFrameOrigin(CGPoint(x: -part.minX, y: -part.minY))
    }
}

private struct CheckHead: View {
    let checks: PersonChecks

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(say("\(checks.open?.words.site ?? say("The site")) wants to know that a person is there")).words(
                    13, .semibold
                )
                .foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                Text(detail).words(12).foregroundStyle(Theme.quiet).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let count = checks.count { Text(count).words(12, .medium).foregroundStyle(Theme.quiet).monospacedDigit() }
            IconButton(symbol: "xmark", label: say("Later")) { checks.close() }
        }
        .padding(.leading, 16).padding(.trailing, 10).frame(maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }

    private var detail: String {
        guard let words = checks.open?.words else { return "" }
        return words.times >= 3
            ? say("It asks again and again. It may help to go on later.")
            : say("\(words.maker) checks it. AI sees nothing of this.")
    }
}

private struct CheckFoot: View {
    let checks: PersonChecks

    var body: some View {
        HStack(spacing: 8) {
            ChoiceButton(title: say("Open Page"), isMain: false) { checks.openPage() }
            ChoiceButton(title: say("Skip This Site"), isMain: false) { checks.skip() }
            Spacer(minLength: 0)
            ChoiceButton(title: say("Stop"), isMain: false) { checks.stop() }
        }
        .padding(.horizontal, 12).frame(maxHeight: .infinity)
    }
}
