import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// What the SwiftUI parts of a pane and of its bar follow.
@Observable
final class PaneModel {
    var tab: TabID?
    // Of its bar.
    var isActive = false
    var isOnTop = true
    var buttons: [ToolbarButton] = []
    var hasMenu = true
    var hasFold = true
    var hasClose = true
    /// The pointer is on its six dots.
    var isGripLit = false
    /// The color at the upper edge of the page that is seen here.
    var tint: Shade?
    /// Of the address, in the few steps that make a difference, and what the name of the site may take at most.
    var width: CGFloat = 400
    var limit: CGFloat = .infinity
}

/// The part of the window that shows one web page. It has its place and size at once, and the page inside is laid out once
/// per change, see `PageSizing`. Only while a page is held over it does its layer move.
final class PageHostView: SurfaceView {
    private let shell: ShellModel
    let pane = PaneModel()
    /// The page and what lies on it.
    private let content = SurfaceView()
    private let overlay: NSView
    /// Above it in a split view. It lies beside this view, not in it.
    let bar: PaneBarView
    private var page: (any PageEngine)?
    private weak var model: PageModel?
    private let edge = PageEdgeReader()
    private var sizing = PageSizing()
    /// The page that was here before. It stays on top until the new one has drawn, or an empty frame shows between them.
    private var leaving: NSView?
    private let cover = SnapshotView()
    /// The page whose color is not known yet.
    private weak var waitsForColor: PageModel?
    /// Goes up with every new size or page, so late snapshot work can tell that it is outdated.
    private var generation = 0
    /// How often a page got a new size. Read by the measurements.
    private(set) static var layoutCount = 0

    init(shell: ShellModel) {
        self.shell = shell
        let lying = HostView.of(PageOverlay(shell: shell, pane: pane), shell.motion, shell.space.look)
        overlay = lying
        bar = PaneBarView(shell: shell, pane: pane)
        super.init(fill: Theme.surface, radius: Theme.sheetRadius, clips: true, ground: .pageLayer)
        // Beside a list under a field, clicks are for the page.
        lying.clickArea = { [weak self, unowned shell, pane] in
            let page = pane.tab.flatMap { shell.store.models[$0]?.page }, size = self?.overlay.bounds.size ?? .zero
            if page?.trouble != nil { return CGRect(origin: .zero, size: size) }
            return page?.suggestions.map { SuggestionList.frame($0, in: size) } ?? .zero
        }
        cover.isHidden = true
        content.addSubview(cover)
        content.addSubview(overlay)
        addSubview(content)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    /// What the page is in the window.
    enum Place {
        /// The lower part of the sheet, right below the toolbar.
        case sheet
        /// A card in the sheet.
        case card
        /// The lower part of such a card, right below its bar.
        case joined
    }
    func setPlace(_ place: Place, with spring: LayerSpring?) {
        guard place != self.place else { return }
        self.place = place
        corners = place == .card ? .all : .lower
        // The bar has the one around both, see `PaneBarView.rim`.
        border = place == .card ? Theme.hairline : nil
        round(to: place == .sheet ? Theme.sheetRadius : Theme.paneRadius, with: spring)
    }
    private var place: Place?

    // MARK: Moving

    enum Movement {
        /// Something beside it came or went. The page has its new size at once, and what is read stays at its height.
        case fit
        /// Something is held, and the pages only show how it would be. They are not laid out for that.
        case preview(LayerSpring?)
        /// A hand moves an edge.
        case live
        case none

        var spring: LayerSpring? { if case .preview(let spring) = self { spring } else { nil } }
    }

    /// - Parameters:
    ///   - rest: The size the page has at the end of the movement.
    ///   - offset: How far the page waits outside, beside a full chat.
    ///   - keepsOld: Something slides over the part of the page that goes away.
    ///   - isUncovered: Something at the left slides away from the page, which reaches farther to the left then.
    func arrange(
        tab: TabID?, page model: PageModel?, frame: CGRect, rest: CGSize, offset: CGFloat = 0, isHidden hides: Bool,
        keepsOld: Bool = false, isUncovered: Bool = false, _ movement: Movement
    ) {
        letGo()
        let isNew = model?.engine !== page
        // Behind a full chat or a new tab the old page is still here, but nobody saw it last.
        let wasSeen = !isHiddenOrHasHiddenAncestor && !isHeld && bounds.intersects(content.frame)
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
            let keepsPlace = if case .fit = movement { !isNew } else { false }
            apply(sizing.begin(target: rest, keepsPlace: keepsPlace), keepsOld: keepsOld)
        }
        content.move(to: CGRect(origin: CGPoint(x: offset, y: 0), size: sizing.size), with: movement.spring)
        overlay.fill(CGRect(origin: .zero, size: rest))
        if !fit.isWaiting { settled = frame } else if keepsOld { look(as: settled) }
        if fit.isWaiting, isUncovered, drawnAt == nil, frame.width > settled.width { drawnAt = settled.minX }
        stayInPlace()
        if isNew, let tab, let model { showPicture(of: tab, until: model) }
        if self.model !== model {
            self.model = model
            edge.stop()
            followEdge()
        }
        showTint()
    }

    // MARK: Until the page has its new size

    /// Where this was when its page got the size it still has.
    private var settled = CGRect.zero

    /// For the moment in which its old picture is taken, the page still is what it was, and at its old place.
    private func look(as old: CGRect) {
        guard !old.isEmpty, old != frame, let layer else { return }
        func hold(_ keyPath: String, _ value: NSValue) {
            let animation = CABasicAnimation(keyPath: keyPath)
            (animation.fromValue, animation.toValue) = (value, value)
            animation.isAdditive = true
            animation.fillMode = .backwards
            // It is let go before. This is only for an engine that says nothing at all.
            animation.duration = 0.3
            layer.add(animation, forKey: Self.held + keyPath)
        }
        hold("position", NSValue(point: CGPoint(x: old.minX - frame.minX, y: old.minY - frame.minY)))
        hold("bounds.size", NSValue(size: CGSize(width: old.width - frame.width, height: old.height - frame.height)))
    }
    private static let held = "held."

    /// Where the left edge of the page is in what it has drawn last. The page gets wider to the left when the sidebar goes,
    /// and until it is drawn anew there would be an empty strip at its right, where nothing covers it.
    private var drawnAt: CGFloat?

    /// Until then what is drawn stays where it was, and what is missing is below the sidebar.
    private func stayInPlace() {
        let key = Self.held + "drawn"
        content.layer?.removeAnimation(forKey: key)
        guard let drawnAt, drawnAt > frame.minX else { return }
        let animation = CABasicAnimation(keyPath: "position.x")
        (animation.fromValue, animation.toValue) = (drawnAt - frame.minX, drawnAt - frame.minX)
        animation.isAdditive = true
        animation.fillMode = .backwards
        // It is let go before. This is only for an engine that says nothing at all.
        animation.duration = 1
        content.layer?.add(animation, forKey: key)
    }

    private func letGo() { for keyPath in ["position", "bounds.size"] { layer?.removeAnimation(forKey: Self.held + keyPath) } }

    // MARK: The color at its upper edge

    /// Another document, one that is ready, and one that says it has another ground now.
    private func followEdge() {
        guard let model else { return }
        withObservationTracking {
            _ = (model.document, model.isLoading, model.trouble == nil, model.groundHex)
        } onChange: { [weak self, weak model] in
            Task { @MainActor in if let self, let model, self.model === model { self.followEdge() } }
        }
        showTint()
        edge.read(model) { [weak self] in self?.showTint() }
    }

    /// The bar changes with the page: while the old one is still seen, its color stays.
    private func showTint(waits: Bool = true) {
        guard leaving == nil else { return }
        let page = model.flatMap { $0.engine is OwnTab || $0.trouble != nil ? nil : $0 }
        let color = page?.edge?.color
        guard pane.tint != color else { return }
        // Seen for the first time, and its color is found in a moment. The one of the theme would only flash in between.
        if waits, let page, page.edge == nil {
            guard waitsForColor !== page else { return }
            waitsForColor = page
            Task { [weak self, weak page] in
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, let page, waitsForColor === page else { return }
                waitsForColor = nil
                if model === page { showTint(waits: false) }
            }
            return
        }
        waitsForColor = nil
        pane.tint = color
        bar.showTint()
        shell.stage?.showTint()
    }

    /// The movement is over.
    func rest() {
        apply(sizing.end())
        content.fill(CGRect(origin: content.frame.origin, size: sizing.size))
    }

    /// Its page is in the hand. It is still here, but not seen.
    var isHeld = false {
        didSet { if isHeld != oldValue { for view in [self, bar] { view.alphaValue = isHeld ? 0 : 1 } } }
    }

    /// Another tab takes this place, or none.
    func leave() {
        letGo()
        isHeld = false
        isHidden = true
        bar.leave()
        pane.tab = nil
        show(nil, after: false)
    }

    /// This place is taken, before the page is here.
    func claim(_ tab: TabID?) { pane.tab = tab }

    /// - Parameter wasSeen: What this place showed until now was in view, so it may stay until the new page is drawn.
    private func show(_ model: PageModel?, after wasSeen: Bool) {
        page?.view.isHidden = model?.trouble != nil
        // AI may have used the page behind the window meanwhile.
        guard model?.engine !== page || (page.map { $0.view.superview !== content } ?? false) else { return }
        let previous = page
        page = model?.engine
        generation += 1
        cover.isHidden = true
        fit.stop()
        if let view = page?.view {
            view.autoresizingMask = []
            view.setFrameOrigin(.zero)
            view.isHidden = model?.trouble != nil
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
            showTint()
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

    private func apply(_ step: PageSizing.Step, keepsOld: Bool = false) {
        switch step {
        case .keep:
            break
        case .resize(let size):
            generation += 1
            cover.isHidden = true
            fit.stop()
            setPageSize(size)
        case .fit(let size):
            generation += 1
            cover.isHidden = true
            guard let page, !page.view.isHidden, !isHiddenOrHasHiddenAncestor, window != nil else {
                fit.stop()
                return setPageSize(size)
            }
            fit.change(page, to: size, keepsOld: keepsOld)
        }
    }
    private lazy var fit = {
        let fit = PageFit(in: content) { [weak self] page, size, before in
            guard let self, self.page === page else { return }
            if let before, let tab = pane.tab { (superview as? PagesView)?.oldPicture(before, tab) }
            letGo()
            settled = frame
            setPageSize(size)
        }
        fit.didEnd = { [weak self] in
            self?.drawnAt = nil
            self?.stayInPlace()
        }
        return fit
    }()

    var placeInView: PagesView.Place? {
        guard !isHidden, !isHeld, let tab = pane.tab, let page else { return nil }
        return PagesView.Place(tab: tab, frame: frame, ground: page is OwnTab ? nil : page.ground, head: bar.head.place)
    }

    /// The page has not drawn itself at its size yet.
    var isFitting: Bool { fit.isBusy }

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

/// What lies on the page: a message when it could not be shown, and the pointer of AI.
private struct PageOverlay: View {
    let shell: ShellModel
    let pane: PaneModel

    private var page: PageModel? { pane.tab.flatMap { shell.store.models[$0]?.page } }

    var body: some View {
        ZStack {
            if let page, let id = pane.tab, let failure = page.trouble {
                TroubleView(
                    failure: failure, isTrying: page.failure == nil,
                    leave: page.canGoBack
                        ? (say("Go Back"), { shell.store.goBack(page) })
                        : (
                            shell.store.peek?.id == id ? say("Close") : say("Close Tab"),
                            { shell.store.close(id, from: .pointer) }
                        ),
                    openAnyway: { shell.store.openAnyway(id) }, close: { shell.store.close(id, from: .pointer) },
                    proxy: shell.space.proxy.choice.map { ($0.host, { shell.openSettings(.profiles) }) },
                    retry: { shell.store.tryAgain(id) }
                )
                .id(id)
            }
            if let page, let suggestions = page.suggestions, page.trouble == nil {
                GeometryReader { SuggestionList(shell: shell, page: page, suggestions: suggestions, size: $0.size) }
                    .transition(.opacity)
            }
            if let page, page.choosesPicture, page.trouble == nil { PicturePart(shell: shell, page: page) }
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
        .allowsHitTesting(page?.trouble != nil || page?.suggestions != nil || page?.choosesPicture == true)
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
        .accessibilityLabel(say("AI is working on this page"))
    }
}
