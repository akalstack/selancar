import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// What is held over the pages.
enum HeldPage: Equatable {
    case tabs([TabID])
    case link(URL)
    /// A page of the split view in view, by its bar.
    case pane(TabID)
}

/// Follows something that is held over the pages. They make room for it while it is still held, and letting go
/// only makes that real.
final class PageHolder {
    /// Stands for a link that has no tab yet.
    private static let linkTab = TabID()

    private let shell: ShellModel
    private unowned let stage: StageView
    private(set) var item: HeldPage?
    private(set) var preview: SplitPreview?
    /// The pages before anything made room.
    private var panes: [TabID: CGRect] = [:]
    /// The tab to go back to when it is cancelled. Set when a held tab had to leave the view.
    private var returnsTo: TabID?
    private var isOverList = false
    private var isOverChat = false
    /// A row of the list of tasks.
    private var task: ChatID?
    /// Held over the AI button for a moment, the side panel opens.
    private var opening: Task<Void, Never>?
    /// Where on the screen tabs are held outside the window. Letting go there moves them to a window.
    private var outside: CGPoint?
    /// Escape was pressed. What the hand still does until it lets go means nothing.
    private var isCancelled = false
    private var didSay = false

    init(shell: ShellModel, stage: StageView) {
        self.shell = shell
        self.stage = stage
    }

    private var store: BrowserStore { shell.store }

    /// - Returns: False when the page does not take it here, so a link still reaches the website.
    func hold(_ item: HeldPage, lead: TabID? = nil, at point: CGPoint) -> Bool {
        if isCancelled { return false }
        if self.item != item { begin(item) }
        outside = placeOutside(item, point)
        stage.ghost.show(item, lead: lead, at: point, outside: outside, motion: shell.motion)

        let area = landingArea
        var next: SplitPreview?
        isOverList = false
        task = giving(item, to: stage.task(at: point))
        stage.aim(atTask: task)
        isOverChat = task == nil && !isOwnTask(item) && stage.takesForChat(ChatDrop(item), at: point)
        if task != nil { stage.input.aim(nil) }
        openChat(ifOver: point, with: item)
        if case .pane = item, stage.isOverTabList(point) {
            isOverList = true
        } else if isOfTask(item), stage.isOverTabs(point) {
            isOverList = true
        } else if isOverChat || task != nil {
            // It goes with the question, and the pages stay as they are.
        } else if shell.view == .page, !panes.isEmpty {
            let current = preview.map { ($0.drop, $0.landing) }
            let isPane = if case .pane = item { true } else { false }
            let strips = Set(panes.keys.filter { store.tabs.split(of: $0)?.isFolded($0) == true })
            if let drop = SplitDrop.target(at: point, panes: panes, current: current, allowsSwap: isPane, strips: strips) {
                next = make(drop, item, in: area)
            }
        }
        if next != preview {
            preview = next
            if shell.heldSplit != next?.layout { shell.heldSplit = next?.layout }
            let spring = shell.motion.layerSpring(.makeRoom)
            stage.arrangePages(.preview(spring))
            stage.pages.showLanding(next?.landing, with: spring)
        }
        stage.ghost.isOverTarget = preview != nil || isOverList || isOverChat || task != nil
        return preview != nil || isOverChat || task != nil
    }

    /// Tabs AI opened, on their way to the person's own.
    private func isOfTask(_ item: HeldPage) -> Bool {
        guard case .tabs(let ids) = item else { return false }
        return !ids.isEmpty && ids.allSatisfy { store.tabs[$0]?.task != nil }
    }

    /// The task in the panel has this tab already.
    private func isOwnTask(_ item: HeldPage) -> Bool {
        guard isOfTask(item), case .tabs(let ids) = item else { return false }
        return ids.allSatisfy { shell.chats?.owners[$0] == shell.chatID }
    }

    private func giving(_ item: HeldPage, to task: ChatID?) -> ChatID? {
        guard let task, case .tabs(let ids) = item, shell.canGive(ids, to: task) else { return nil }
        return task
    }

    private func openChat(ifOver point: CGPoint, with item: HeldPage) {
        let isOver =
            shell.view == .page && !shell.hasPanel && !shell.isExtensionOpen
            && stage.layout.assistantButton.insetBy(dx: -8, dy: -8).contains(point)
            && ChatDrop(item).flatMap(shell.accepts) != nil
        guard isOver else {
            opening?.cancel()
            return opening = nil
        }
        guard opening == nil else { return }
        opening = Task { [stage] in
            defer { keep(stage) }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, self.item != nil, !shell.isAssistantOpen else { return }
            shell.toggleAssistant(from: .pointer)
            panes = paneFrames()
        }
    }

    /// A little past the edge does not count, or a quick hand would open windows by accident.
    private func placeOutside(_ item: HeldPage, _ point: CGPoint) -> CGPoint? {
        guard case .tabs(let ids) = item, let window = stage.window, let center = shell.windows,
            !stage.bounds.insetBy(dx: -24, dy: -24).contains(point)
        else { return nil }
        let place = window.convertPoint(toScreen: stage.convert(point, to: nil))
        return center.canDrop(ids, from: shell, at: place) ? place : nil
    }

    private func begin(_ item: HeldPage) {
        self.item = item
        didSay = false
        returnsTo = nil
        if case .tabs(let ids) = item, let active = store.tabs.activeID, ids.contains(active) {
            // The held tab was in view. Below it is the page the person came from.
            let base = store.recentIDs.first {
                // With a page, or with a chat that can take it.
                !ids.contains($0) && store.tabs[$0] != nil
                    && (store.models[$0]?.place.view == .page || store.models[$0]?.place.view == .chat && shell.center != nil)
            }
            if let base {
                returnsTo = active
                store.select(base, from: .keyboard)
            }
        }
        panes = shell.view == .page ? paneFrames() : [:]
    }

    /// Where the pages are as soon as there are several.
    private var landingArea: CGRect {
        var layout = stage.layout
        layout.hasCards = true
        return layout.page
    }

    private func paneFrames() -> [TabID: CGRect] {
        let area = stage.layout.page
        if let split = shell.splitInView(in: area.size) { return split.places(in: area) }
        return store.tabs.activeID.map { [$0: area] } ?? [:]
    }

    private func make(_ drop: SplitDrop, _ item: HeldPage, in area: CGRect) -> SplitPreview? {
        let layout: SplitLayout?
        let held: [TabID]
        switch (item, drop) {
        case (.tabs(let ids), .beside(let target, let edge)):
            // An empty tab or a chat stays in the list, the pages open.
            let ids = ids.filter(shell.isPage)
            guard !ids.isEmpty, !ids.contains(target) else { return nil }
            held = ids
            layout = store.tabs.splitting(ids, edge, of: target)
            if layout == nil { tell(ShellModel.tooMany) }
        case (.link, .beside(let target, let edge)):
            held = [Self.linkTab]
            var next = store.tabs.split(of: target) ?? SplitLayout([target])
            let fits = next.insert(Self.linkTab, edge, of: target)
            layout = fits ? next : nil
            if !fits { tell(ShellModel.tooMany) }
        case (.pane(let id), .beside(let target, let edge)):
            held = [id]
            guard target != id, var next = store.tabs.split(of: id) else { return nil }
            next.move(id, edge, of: target)
            layout = next
        case (.pane(let id), .swap(let target)):
            held = [id]
            guard target != id, var next = store.tabs.split(of: id) else { return nil }
            next.swap(id, target)
            layout = next
        case (_, .swap): return nil
        }
        guard let layout else { return nil }
        guard layout.fits(in: area.size) else {
            tell(ShellModel.tooNarrow(layout.panes.count))
            return nil
        }
        let fitted = layout.fitted(in: area.size)
        let frames = fitted.places(in: area)
        let landing = held.compactMap { frames[$0] }.reduce(CGRect.null) { $0.union($1) }
        return SplitPreview(drop: drop, layout: fitted, held: Set(held), landing: landing)
    }

    /// Once for each time something is held.
    private func tell(_ text: String) {
        guard !didSay else { return }
        didSay = true
        shell.notify(Notice(text: text))
    }

    /// - Parameter drops: False puts everything back.
    /// - Returns: Whether something changed.
    @discardableResult
    func letGo(drops: Bool) -> Bool {
        isCancelled = false
        guard let item else { return false }
        let done = preview, wasOverList = isOverList, wasOverChat = isOverChat, overTask = task, returnsTo = returnsTo,
            outside = outside
        self.outside = nil
        self.item = nil
        preview = nil
        if shell.heldSplit != nil { shell.heldSplit = nil }
        isOverList = false
        isOverChat = false
        task = nil
        stage.aim(atTask: nil)
        opening?.cancel()
        opening = nil
        stage.input.aim(nil)
        self.returnsTo = nil
        stage.pages.showLanding(nil, with: nil)
        stage.ghost.hide(into: drops ? done?.landing : nil)

        guard drops else {
            stage.settlePages()
            if let returnsTo { store.select(returnsTo, from: .keyboard) }
            return false
        }
        if let overTask, case .tabs(let ids) = item {
            stage.settlePages()
            shell.give(ids, to: overTask)
            return true
        }
        if wasOverList, case .tabs(let ids) = item {
            stage.settlePages()
            shell.chats?.keepTabs(ids, from: .pointer)
            return true
        }
        if wasOverChat, let drop = ChatDrop(item) {
            stage.settlePages()
            shell.add(drop)
            return true
        }
        if wasOverList, case .pane(let id) = item {
            shell.takeOut(id, from: .pointer)
            return true
        }
        if let outside, case .tabs(let ids) = item {
            stage.settlePages()
            shell.windows?.drop(ids, from: shell, at: outside)
            return true
        }
        guard let done else {
            stage.settlePages()
            if let returnsTo { store.select(returnsTo, from: .keyboard) }
            return false
        }
        switch (item, done.drop) {
        case (.tabs(let all), .beside(let target, let edge)):
            let ids = all.filter(shell.isPage)
            store.arrange { $0.split(ids, edge, of: target) }
            shell.showSplit(activating: returnsTo.flatMap { ids.contains($0) ? $0 : nil } ?? ids[0])
        case (.link(let url), .beside(let target, let edge)):
            let id = store.open(url, activate: false, opener: target, from: .pointer)
            store.arrange { $0.split([id], edge, of: target) }
            shell.showSplit(activating: id)
        case (.pane(let id), _):
            store.arrange { $0.setLayout(done.layout) }
            // A strip only has another place now. It stays folded.
            shell.showSplit(activating: done.layout.isFolded(id) ? store.tabs.activeID ?? id : id)
        default: break
        }
        return true
    }
}

extension PageHolder {
    func cancel() {
        guard item != nil else { return }
        letGo(drops: false)
        isCancelled = true
    }
}

extension PageHolder: PageLinkCatcher {
    func holdLink(_ url: URL, over page: any PageEngine, at point: NSPoint) -> Bool {
        hold(.link(url), at: stage.convert(point, from: nil))
    }

    func releaseLink() {
        // Also after Escape, so the next link can be held.
        if case .link = item { letGo(drops: false) } else if item == nil { isCancelled = false }
    }

    func dropLink() -> Bool {
        guard case .link = item, preview != nil else { return false }
        return letGo(drops: true)
    }
}

// MARK: - Ghost

/// The card that follows the pointer outside the tab list. A layer of its own, so it is exactly where the hand is.
final class GhostView: NSView {
    @Observable
    final class Model {
        var item: HeldPage?
        /// The tab the hand took, of all that come along.
        var lead: TabID?
        var isOverTarget = false
    }

    private let model = Model()
    private let host: NSView
    /// The same card on its own, for outside the window.
    private lazy var panel = makePanel()
    private let shell: ShellModel
    private static let size = CGSize(width: 210, height: 36)
    var isOverTarget: Bool {
        get { model.isOverTarget }
        set { if model.isOverTarget != newValue { model.isOverTarget = newValue } }
    }

    init(shell: ShellModel) {
        self.shell = shell
        host = HostView(rootView: GhostCard(shell: shell, model: model).stageEnvironment(shell.motion, shell.space.look))
        super.init(frame: CGRect(origin: .zero, size: CGSize(width: Self.size.width + 40, height: Self.size.height + 40)))
        wantsLayer = true
        host.frame = bounds
        addSubview(host)
        isHidden = true
        setAccessibilityHidden(true)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// - Parameter outside: On the screen, when it is held outside the window.
    func show(_ item: HeldPage, lead: TabID?, at point: CGPoint, outside: CGPoint?, motion: MotionSettings) {
        if model.lead != lead { model.lead = lead }
        if model.item != item { model.item = item }
        if let outside {
            isHidden = true
            panel.setFrame(
                CGRect(x: outside.x - 34, y: outside.y + 38 - frame.height, width: frame.width, height: frame.height),
                display: true)
            return panel.orderFront(nil)
        }
        panelIsOut { $0.orderOut(nil) }
        // Never outside the window, where it would be cut off at the pointer.
        let room = superview?.bounds.width ?? .infinity
        let origin = CGPoint(x: min(max(point.x - 34, -12), room - frame.width + 12), y: point.y - 38)
        if isHidden || alphaValue == 0 {
            stopMoving()
            isHidden = false
            alphaValue = 1
            setFrameOrigin(origin)
            pop(from: 0.94, at: CGPoint(x: 34, y: 38), with: motion.layerSpring(.pressUp), fade: 0.08)
        } else {
            setFrameOrigin(origin)
        }
    }

    /// It fades where it was let go.
    func hide(into landing: CGRect?) {
        panelIsOut {
            $0.orderOut(nil)
            model.item = nil
        }
        guard !isHidden else { return }
        fade(to: 0, over: 0.12)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { [weak self] in
            guard let self, alphaValue == 0 else { return }
            isHidden = true
            model.item = nil
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.level = .popUpMenu
        panel.contentView = HostView(
            rootView: GhostCard(shell: shell, model: model).stageEnvironment(shell.motion, shell.space.look))
        return panel
    }

    private func panelIsOut(_ body: (NSPanel) -> Void) { if model.item != nil, isHidden, panel.isVisible { body(panel) } }

    private struct GhostCard: View {
        let shell: ShellModel
        let model: Model

        var body: some View {
            let tabs = tabs
            let shape = Rounded(Theme.tabRadius)
            HStack(spacing: 8) {
                if let id = lead {
                    TabIcon(shell: shell, id: id, name: shell.store.tabs[id]?.url?.siteName ?? "", size: 16)
                } else {
                    Sign("link").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.symbol)
                }
                Text(title).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 0)
                if tabs.count > 1 { CountBadge(count: tabs.count) }
            }
            .padding(.horizontal, 10)
            .frame(width: GhostView.size.width, height: GhostView.size.height)
            .background(FloatingPanel(shape: shape))
            .opacity(model.isOverTarget ? 1 : 0.86)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }

        private var tabs: [TabID] {
            switch model.item {
            case .tabs(let ids): ids
            case .pane(let id): [id]
            case .link, nil: []
            }
        }

        private var lead: TabID? { model.lead ?? tabs.first }

        private var title: String {
            if case .link(let url) = model.item { return url.shortAddress }
            return lead.flatMap { shell.store.tabs[$0]?.displayTitle } ?? ""
        }
    }
}

/// How many tabs are held together.
struct CountBadge: View {
    let count: Int

    var body: some View {
        Text("\(count)").words(11, .semibold).monospacedDigit().foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 6).frame(minWidth: 18, minHeight: 18)
            .background(Capsule().fill(Theme.accent))
            .fixedSize()
    }
}
