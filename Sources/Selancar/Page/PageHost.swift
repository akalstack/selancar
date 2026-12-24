import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// What the SwiftUI parts of a pane follow.
@Observable
final class PaneModel {
    fileprivate(set) var tab: TabID?
}

/// The part of the window that shows one web page. Its layer moves; the page inside is laid out once per
/// change, see `PageSizing`.
final class PageHostView: SurfaceView {
    private let shell: ShellModel
    let pane = PaneModel()
    /// The page and what lies on it. This slides when a chat makes room.
    private let content = SurfaceView()
    private let overlay: NSView
    /// Says which page of a split view is active, and is the grip of the handle while that shows. One thing that changes.
    private let mark = PaneMark(fill: Theme.accent, radius: PaneMark.rest.height / 2)
    let handle: PaneHandle
    private var page: (any PageEngine)?
    private var sizing = PageSizing()
    /// The page that was here before. It stays on top until the new one has drawn, or an empty frame shows between them.
    private var leaving: NSView?
    private let cover = SnapshotView()
    /// Goes up with every new size or page, so late snapshot work can tell that it is outdated.
    private var generation = 0
    /// How often a page got a new size. Read by the measurements.
    private(set) static var layoutCount = 0

    init(shell: ShellModel) {
        self.shell = shell
        let lying = HostView.of(PageOverlay(shell: shell, pane: pane), shell.motion, shell.space.look)
        overlay = lying
        handle = PaneHandle(shell: shell, pane: pane)
        super.init(fill: Theme.surface, radius: Theme.sheetRadius, clips: true, ground: .pageLayer)
        // Beside a list under a field, clicks are for the page.
        lying.clickArea = { [weak self, unowned shell, pane] in
            let page = pane.tab.flatMap { shell.store.models[$0]?.page }, size = self?.overlay.bounds.size ?? .zero
            if page?.failure != nil { return CGRect(origin: .zero, size: size) }
            return page?.suggestions.map { SuggestionList.frame($0, in: size) } ?? .zero
        }
        cover.isHidden = true
        content.addSubview(cover)
        content.addSubview(overlay)
        addSubview(content)
        mark.alphaValue = 0
        mark.setAccessibilityHidden(true)
        addSubview(handle.surroundings)
        addSubview(handle)
        addSubview(mark)
        handle.showsChanged = { [weak self] in self?.arrangeMark(over: MotionToken.fade) }
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    /// What the page is in the window.
    enum Place {
        /// The lower part of the sheet, right below the toolbar.
        case sheet
        /// A sheet of its own, below tabs on top.
        case alone
        /// One of several cards in the sheet.
        case card
    }
    func setPlace(_ place: Place, with spring: LayerSpring?) {
        guard place != self.place else { return }
        self.place = place
        corners = place == .sheet ? .lower : .all
        border = place == .sheet ? nil : place == .card ? Theme.hairline : Theme.sheetEdge
        round(to: place == .card ? Theme.buttonRadius : Theme.sheetRadius, with: spring)
    }
    private var place: Place?

    // MARK: Moving

    enum Movement {
        case spring(LayerSpring)
        /// Something is held, and the pages only show how it would be. They are not laid out for that.
        case preview(LayerSpring?)
        /// Reduce Motion: everything has its place at once, and the page gives way to how it is there.
        case fade
        /// A hand moves an edge.
        case live
        case none

        var spring: LayerSpring? {
            switch self {
            case .spring(let spring): spring
            case .preview(let spring): spring
            case .fade, .live, .none: nil
            }
        }
        var isSeen: Bool {
            switch self {
            case .spring, .fade: true
            case .preview, .live, .none: false
            }
        }
    }

    /// - Parameters:
    ///   - rest: The size the page has at the end of the movement.
    ///   - offset: How far the page waits outside, beside a full chat.
    func arrange(
        tab: TabID?, page model: PageModel?, frame: CGRect, rest: CGSize, offset: CGFloat = 0, isHidden hides: Bool,
        _ movement: Movement
    ) {
        let isNew = model?.engine !== page
        // Behind a full chat or a new tab the old page is still here, but nobody saw it last.
        let wasSeen = !isHiddenOrHasHiddenAncestor && !isHeld && bounds.intersects(content.frame)
        isLeaving = false
        if pane.tab != tab { pane.tab = tab }
        show(model, after: wasSeen)
        isHidden = model == nil || hides
        move(to: frame, with: movement.spring)

        showsGround = page is OwnTab
        keepGround(with: movement.spring)
        if isNew { sizing = PageSizing() }
        // Its edge is ahead of the page for a moment. What shows there looks like the page and not like a gap.
        fill = isNew && wasSeen ? Theme.surface : (page is OwnTab ? nil : page?.ground).map { ThemeColor($0) } ?? Theme.surface
        switch movement {
        case .preview where !isNew: break
        case .live where !isNew: apply(sizing.follow(rest))
        default:
            // Nobody waits for a picture where only the keyboard moved something.
            let isQuick = movement.spring.map { $0.duration < 0.3 } ?? false
            apply(
                sizing.begin(target: rest, isMoving: !isNew && movement.isSeen), over: isQuick ? 0.12 : MotionToken.pageCrossfade)
        }
        content.move(to: CGRect(origin: CGPoint(x: offset, y: 0), size: sizing.size), with: movement.spring)
        overlay.fill(CGRect(origin: .zero, size: rest))
        for (view, size) in [(handle, PaneHandle.size), (handle.surroundings, PaneHandle.near)] {
            view.move(
                to: CGRect(origin: CGPoint(x: ((frame.width - size.width) / 2).rounded(), y: 0), size: size),
                with: movement.spring)
        }
        mark.move(to: markFrame, with: movement.spring)
        if isNew, let tab, let model { showPicture(of: tab, until: model) }
    }

    /// One page alone has neither a mark nor a handle.
    func setPart(ofSplit isPart: Bool, isActive: Bool, isHeld: Bool = false, isMoving: Bool) {
        let becomesActive = isActive && isPart && self.isPart && !self.isActive && !isHidden
        (self.isPart, self.isActive) = (isPart, isActive)
        handle.isHidden = !isPart
        handle.surroundings.isHidden = !isPart
        handle.isHeldAnywhere = isHeld
        mark.fill = isActive ? Theme.accent : Theme.quiet
        arrangeMark(over: isMoving || becomesActive ? MotionToken.fade : nil)
        if becomesActive, shell.motion.effects != .reduced, !DisplayNeeds.shared.increasesContrast {
            mark.run(across: frame.width)
        }
    }

    private var isPart = false
    private var isActive = false

    /// At rest a short line at the middle of the top edge, and with Increase Contrast all of the edge.
    private var markFrame: CGRect {
        let size =
            handle.isShown
            ? PaneMark.grip
            : isActive && DisplayNeeds.shared.increasesContrast
                ? CGSize(width: frame.width, height: PaneMark.rest.height) : PaneMark.rest
        return CGRect(
            x: (frame.width - size.width) / 2, y: handle.isShown ? PaneHandle.gripTop : 0, width: size.width, height: size.height)
    }

    private func arrangeMark(over fade: Double?) {
        // From nothing it only fades in, where it is.
        let isSeen = mark.alphaValue > 0
        mark.move(to: markFrame, with: isSeen && fade != nil ? shell.motion.layerSpring(.toggle) : nil)
        mark.fade(to: isPart && (isActive || handle.isShown) ? 1 : 0, over: fade)
    }

    /// Increase Contrast was turned on or off.
    override func updateLayer() {
        super.updateLayer()
        if !handle.isShown, mark.frame != markFrame { mark.frame = markFrame }
    }

    /// For tests and measurements: how the mark looks now, or nil when it is not there.
    var shownMark: CGRect? { mark.alphaValue > 0 ? mark.frame : nil }
    var isMarkRunning: Bool { mark.isRunning }
    var markOnScreen: CGRect { mark.frameOnScreen }

    /// The movement is over.
    func rest() {
        apply(sizing.end())
        content.fill(CGRect(origin: content.frame.origin, size: sizing.size))
    }

    /// Its page is in the hand. It is still here, but not seen.
    var isHeld = false {
        didSet { if isHeld != oldValue { alphaValue = isHeld ? 0 : 1 } }
    }

    /// Its page is not in view any more, but another one still has to grow over it. Nobody can use it.
    var isLeaving = false {
        didSet { if isLeaving, isLeaving != oldValue { setPart(ofSplit: false, isActive: false, isMoving: false) } }
    }
    override func hitTest(_ point: NSPoint) -> NSView? { isLeaving ? nil : super.hitTest(point) }

    /// Another tab takes this place, or none.
    func leave() {
        isHeld = false
        isLeaving = false
        isHidden = true
        pane.tab = nil
        show(nil, after: false)
    }

    /// This place is taken, before the page is here.
    func claim(_ tab: TabID?) { pane.tab = tab }

    /// - Parameter wasSeen: What this place showed until now was in view, so it may stay until the new page is drawn.
    private func show(_ model: PageModel?, after wasSeen: Bool) {
        page?.view.isHidden = model?.failure != nil
        // AI may have used the page behind the window meanwhile.
        guard model?.engine !== page || (page.map { $0.view.superview !== content } ?? false) else { return }
        let previous = page
        page = model?.engine
        generation += 1
        cover.isHidden = true
        blend.stop()
        if let view = page?.view {
            view.autoresizingMask = []
            view.setFrameOrigin(.zero)
            view.isHidden = model?.failure != nil
            content.addSubview(view, positioned: .below, relativeTo: cover)
        }
        swap(previous?.view, wasSeen: wasSeen)
    }

    private func swap(_ previous: NSView?, wasSeen: Bool) {
        // After quick switches the page on top is still an older one. Those in between have never been seen.
        let top = leaving ?? previous
        if previous !== top { hide(previous) }
        leaving = nil
        guard wasSeen, let page, !page.view.isHidden, let top, top !== page.view, top.superview === content, !top.isHidden else {
            return hide(top)
        }
        leaving = top
        content.addSubview(top, positioned: .below, relativeTo: cover)
        let generation = generation
        func isDrawn() {
            guard leaving === top, self.page === page || generation == self.generation else { return }
            leaving = nil
            hide(top)
        }
        Task {
            await page.didRenderCurrentSize()
            isDrawn()
        }
        // A page that is slow to draw is still the one that was asked for.
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            isDrawn()
        }
    }

    /// Only while it is still here: another part of the window may show it already.
    private func hide(_ view: NSView?) {
        if let view, view !== page?.view, view.superview === content { view.isHidden = true }
    }

    // MARK: Laying out the page

    private func apply(_ step: PageSizing.Step, over duration: Double = MotionToken.pageCrossfade) {
        switch step {
        case .keep:
            break
        case .resize(let size):
            generation += 1
            cover.isHidden = true
            blend.stop()
            setPageSize(size)
        case .blend(let size):
            generation += 1
            cover.isHidden = true
            guard let page, !page.view.isHidden, !isHiddenOrHasHiddenAncestor, window != nil else {
                blend.stop()
                return setPageSize(size)
            }
            blend.change(page, to: size, over: duration)
        }
    }
    private lazy var blend = PageBlend(in: content) { [weak self] page, size in
        if self?.page === page { self?.setPageSize(size) }
    }

    /// For tests: the page is still on its way to its size.
    var isBlending: Bool { blend.isBusy }

    /// A tab that wakes up shows how it was, until its page has something to show.
    private func showPicture(of tab: TabID, until model: PageModel) {
        let generation = generation
        Task {
            guard let image = await shell.store.picture(of: tab), generation == self.generation, model.progress < 0.6 else {
                return
            }
            let width = sizing.size.width
            cover.frame = CGRect(x: 0, y: 0, width: width, height: width * CGFloat(image.height) / CGFloat(max(image.width, 1)))
            cover.show(image)
            let start = ContinuousClock.now
            while generation == self.generation, model.progress < 0.6, model.failure == nil,
                start.duration(to: .now) < .seconds(2.5)
            {
                try? await Task.sleep(for: .milliseconds(40))
            }
            if generation == self.generation { cover.fadeOut() }
        }
    }

    private func setPageSize(_ size: CGSize) {
        guard let view = page?.view, view.frame.size != size, size.width > 0, size.height > 0 else { return }
        view.setFrameSize(size)
        Self.layoutCount += 1
    }
}

/// The one mark at the top of a page in a split view. Clicks go through it.
final class PaneMark: SurfaceView {
    static let rest = CGSize(width: 28, height: 3)
    /// As the grip of the handle.
    static let grip = CGSize(width: 34, height: 3)

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Runs out over the whole edge once and draws back, so it is seen which page the keyboard and AI follow now.
    func run(across width: CGFloat) {
        guard let layer else { return }
        let growth = width - frame.width
        func animation(_ keyPath: String, _ most: CGFloat) -> CAKeyframeAnimation {
            let run = CAKeyframeAnimation(keyPath: keyPath)
            run.fillMode = .backwards
            run.values = [0, most, most, 0]
            run.keyTimes = [0, 0.4, 0.5, 1]
            run.timingFunctions = [
                CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1), CAMediaTimingFunction(name: .linear),
                CAMediaTimingFunction(controlPoints: 0.65, 0, 0.35, 1),
            ]
            run.duration = 0.5
            run.isAdditive = true
            run.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            return run
        }
        layer.add(animation("bounds.size.width", growth), forKey: "selancar.run")
        // To both sides, wherever the layer is held.
        layer.add(animation("position.x", growth * (layer.anchorPoint.x - 0.5)), forKey: "selancar.run.place")
    }

    var isRunning: Bool { layer?.animation(forKey: "selancar.run") != nil }
}

/// What lies on the page: a message when it could not be shown, and the pointer of AI.
private struct PageOverlay: View {
    let shell: ShellModel
    let pane: PaneModel

    private var page: PageModel? { pane.tab.flatMap { shell.store.models[$0]?.page } }

    var body: some View {
        ZStack {
            if let page, let failure = page.failure {
                FailureView(failure: failure) { page.engine.reload() }.keepingPeopleSafe()
            }
            if let page, let suggestions = page.suggestions, page.failure == nil {
                GeometryReader { SuggestionList(shell: shell, page: page, suggestions: suggestions, size: $0.size) }
                    .transition(.opacity)
            }
            AIItem(.browsing, "pointer", shell.ai) {
                if let id = pane.tab, let presence = shell.chats?.presences[id] {
                    AgentPointer(presence: presence)
                }
                if let id = pane.tab, let mark = shell.chats?.marks[id], mark == .working || mark == .paused {
                    AgentFrame(mark: mark).transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(page?.failure != nil || page?.suggestions != nil)
    }
}

/// Shows what AI is about to do: the pointer glides there and the target lights up before the click.
private struct AgentPointer: View {
    let presence: AgentPresence
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let target = presence.target {
                Rounded(6)
                    .fill(Theme.accent.opacity(0.16))
                    .strokeBorder(Theme.accent, lineWidth: 2)
                    .frame(width: target.width + 12, height: target.height + 8)
                    .offset(x: target.minX - 6, y: target.minY - 4)
                    .transition(.opacity)
            }
            if let pointer = presence.pointer {
                Sign("cursorarrow")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .shadow(color: Theme.shadow.opacity(0.35), radius: 3, y: 1)
                    .scaleEffect(presence.isPressing ? 0.8 : 1, anchor: .topLeading)
                    .animation(motion.move(presence.isPressing ? .pressDown : .pressUp), value: presence.isPressing)
                    .offset(x: pointer.x - 2, y: pointer.y - 2)
                    .transition(.opacity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("AI is working on this page")
    }
}

private struct FailureView: View {
    let failure: PageState.Failure
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Text(title).words(20, .semibold).foregroundStyle(Theme.ink)
            Text(detail).words(13).foregroundStyle(Theme.quiet)
                .multilineTextAlignment(.center).frame(maxWidth: 380)
            Button(action: retry) {
                Text("Try Again").words(13, .medium).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 14).frame(height: 32)
                    .background(Rounded(9).fill(Theme.field))
            }
            .buttonStyle(PressStyle(scale: 0.96))
            .padding(.top, 8)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // A page that drew nothing is white in every theme.
        .background(Theme.surface)
    }

    private var title: String {
        switch failure {
        case .couldNotLoad(let url, _): "Could not open \(url?.siteName ?? "this page")"
        case .crashed: "This page stopped working"
        }
    }

    private var detail: String {
        switch failure {
        case .couldNotLoad(_, let reason): reason
        case .crashed: "Load it again to continue."
        }
    }
}
