import SelancarCore
import SwiftUI

/// The buttons the person chose: back, forward, reload and others.
struct NavigationButtons: View {
    let shell: ShellModel

    var body: some View {
        let _ = WorkCount.built("NavigationButtons")
        // Each button brings half of the gap.
        HStack(spacing: 0) {
            ToolbarProfiles(shell: shell)
            ForEach(shell.isDivided ? shell.windowButtons : shell.toolbarButtons) { button in
                switch button {
                case .reload: reload
                default:
                    IconButton(symbol: button.command.symbol, label: button.title, keys: shell.keys(button.command)) {
                        shell.perform(button.command, from: .pointer)
                    }
                    .disabled(!shell.isAvailable(button.command))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        // Also for those at the other end, which are not there before they are needed.
        .onChange(of: shell.letters + shell.endButtons) { shell.makeRoomForButtons() }
        .onChange(of: shell.hasProfileRow) { shell.stage?.arrange(nil) }
        .contextMenu {
            if shell.canMakeQuickLink {
                Button(BrowserCommand.makeQuickLink.title) { shell.makeQuickLink() }
                Divider()
            }
            ForEach(ToolbarButton.allCases) { button in
                Toggle(
                    button.title,
                    isOn: Binding(get: { shell.look.toolbar.contains(button) }, set: { shell.look.set(button, $0) }))
            }
            if shell.isAvailable(.showGallery) {
                Divider()
                Button(say("Gallery…")) { shell.openGallery() }
            }
        }
    }

    private var reload: some View {
        let page = shell.view == .page ? shell.store.activePage : nil
        let isLoading = page?.isLoading ?? false
        return IconButton(
            symbol: isLoading ? "xmark" : "arrow.clockwise", label: isLoading ? say("Stop") : ToolbarButton.reload.title,
            keys: isLoading ? nil : shell.keys(.reload)
        ) {
            if let page, isLoading { page.engine.stopLoading() } else { shell.perform(.reload, from: .pointer) }
        }
        .disabled(page == nil)
    }
}

/// Beside AI, at the other end: what was kept, and what is ready. Only while there is something to show.
struct KeptButtons: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let _ = WorkCount.built("KeptButtons")
        HStack(spacing: 0) {
            if let updates = shell.windows?.updates, updates.readyVersion != nil {
                UpdateButton(updates: updates).transition(.opacity)
            }
            // The last one, so it stays where it is when an update comes.
            if shell.space.downloads.isUsed { DownloadButton(shell: shell).transition(.opacity) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .animation(motion.fade, value: shell.endButtons)
    }
}

/// The tab list, in front of the sidebar or in the row on top.
struct TabArea: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion
    /// The part of a long list that is in view, in steps, so scrolling does not redraw it all the time.
    @State private var scrolled: CGFloat = 0
    private nonisolated static let step: CGFloat = 200

    @State private var place = ListPlace()
    @State private var ends = SoftEnds.Ends(isAtStart: true, isAtEnd: true)
    /// What was in view before this change.
    @State private var last: (tab: TabID?, hasPanel: Bool) = (nil, false)
    private var scroller: ListScroller { shell.list }

    static func arrangement(for shell: ShellModel) -> any TabArrangement {
        let layout = shell.layout(in: CGSize(width: shell.windowWidth, height: 0))
        switch layout.tabs {
        case .vertical:
            var list = VerticalTabArrangement(width: layout.sidebar.width - ShellLayout.tabInset * 2, size: layout.tabSize)
            list.showsEmptyTile = !shell.look.knowsPins && !shell.space.isPrivate
            return list
        case .horizontal:
            return HorizontalTabArrangement(
                width: max(0, layout.tabBar.width), size: layout.tabSize, extra: shell.canTidy ? TidyButton.width : 0,
                active: shell.store.activeID, kept: shell.keptTabWidth)
        }
    }

    /// Whatever else goes wrong, no tab is wider than the list it is in.
    private func arrangement(in area: CGSize) -> any TabArrangement {
        let wanted = Self.arrangement(for: shell)
        guard var vertical = wanted as? VerticalTabArrangement, area.width > 0, vertical.width > area.width else { return wanted }
        vertical.width = area.width
        return vertical
    }

    var body: some View {
        let _ = WorkCount.built("TabArea")
        let isVertical = shell.look.tabs == .vertical, tab = isVertical ? nil : shell.store.activeID
        // With a sidebar the list does not care, and is not built for it.
        let hasPanel = !isVertical && (shell.hasPanel || shell.isExtensionOpen)
        // Another tab is there at once, and with its panel the bar has another width.
        let jumps = !isVertical && last.tab != tab && last.hasPanel != hasPanel
        GeometryReader { area in
            let isCut = !isVertical && shell.windowWidth > 0 && !fits(in: area.size)
            let frames = isCut ? Self.arrangement(for: shell).frames(shell.store.outline) : nil
            // What stands beside the list then is no part of it.
            let end = frames.map { $0.size.width - $0.newTabButton.minX } ?? 0
            ScrollView(isVertical ? .vertical : .horizontal) {
                TabStrip(
                    shell: shell, arrangement: arrangement(in: area.size), visible: visible(in: area.size), place: place,
                    scroller: scroller, isCut: isCut
                )
                .padding(.trailing, -end)
                .modifier(LiveOffset(offset: CGPoint(x: 0, y: scroller.slide), live: nil, name: "list"))
                .background(alignment: .topLeading) { ListGround(scroller: scroller) }
                .padding(.bottom, isVertical ? ShellLayout.tabInset + scroller.room : 0)
                .onGeometryChange(for: CGFloat.self) { content in
                    let frame = content.frame(in: .named("tabArea"))
                    let position = isVertical ? -frame.minY : -frame.minX
                    return (position / Self.step).rounded(.down) * Self.step
                } action: {
                    scrolled = $0
                }
                .onGeometryChange(for: SoftEnds.Ends.self) { [width = area.size.width] content in
                    let frame = content.frame(in: .named("tabArea"))
                    return SoftEnds.Ends(isAtStart: frame.minX > -1, isAtEnd: frame.maxX < width + 1)
                } action: {
                    if !isVertical { ends = $0 }
                }
                // Exact, but nothing is drawn because of it.
                .onGeometryChange(for: CGPoint.self) {
                    $0.frame(in: .named("tabArea")).origin
                } action: {
                    place.content = $0
                }
            }
            .coordinateSpace(.named("tabArea"))
            .scrollIndicators(.never)
            // Tabs dragged up to be pinned pass over the window buttons, long lists do not.
            .scrollClipDisabled(fits(in: area.size))
            .modifier(SoftEnded(isInBar: !isVertical, isOn: !fits(in: area.size), ends: ends))
            .scrollDisabled(!isVertical && shell.windowWidth == 0)
            .padding(.trailing, end)
            .overlay(alignment: .topTrailing) {
                if let frames {
                    BarEnd(shell: shell, height: frames.newTabButton.height).frame(width: end, alignment: .leading)
                        .padding(.top, frames.newTabButton.minY)
                }
            }
            .onChange(of: shell.store.activeID) { reveal { $0.activeID.flatMap($0.outline.row(of:)) } }
            .onChange(of: shell.store.selection.cursor) { reveal { $0.selection.cursor } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isVertical, let suggestion = shell.store.suggestion {
                    SuggestionCard(shell: shell, suggestion: suggestion).padding(.bottom, ShellLayout.tabInset)
                        .transition(.opacity)
                }
            }
        }
        .environment(\.profileColor, shell.profileColor)
        .onAppear { place.area = { [shell] in (shell.stage as? StageView)?.tabs.frame.origin ?? .zero } }
        .environment(\.tabCorner, Theme.tabRadius)
        .environment(\.hasTabBar, !isVertical)
        .transaction { if jumps { $0.animation = nil } }
        // The panel takes room from the page, and the bar goes with the page.
        .animation(isVertical || jumps ? nil : motion.move(.slide), value: hasPanel)
        .onChange(of: tab, initial: true) { last = (tab, hasPanel) }
        .onChange(of: hasPanel) { last = (tab, hasPanel) }
        .animation(isVertical ? nil : motion.move(.neighbors), value: shell.canTidy)
        .onChange(of: isVertical ? nil : Self.arrangement(for: shell).frames(shell.store.outline).size.width) {
            (shell.stage as? StageView)?.fitTabs()
        }
    }

    /// A row on top that is longer than its room would run under the window buttons, and a list over the edge of the
    /// sidebar.
    private func fits(in size: CGSize) -> Bool {
        let list = Self.arrangement(for: shell).frames(shell.store.outline).size
        return shell.look.tabs == .vertical ? list.height <= size.height + 1 : list.width <= size.width + 1
    }

    private func reveal(_ row: @escaping (BrowserStore) -> TabOutline.RowID?) {
        scroller.reveal { [shell] in
            row(shell.store).flatMap { Self.arrangement(for: shell).frames(shell.store.outline).rows[$0] }
        }
    }

    /// Tabs outside this are not built.
    private func visible(in size: CGSize) -> CGRect {
        CGRect(origin: .zero, size: size)
            .insetBy(dx: -Self.step * 1.5, dy: -Self.step * 1.5)
            .offsetBy(
                dx: shell.look.tabs == .horizontal ? scrolled : 0,
                dy: shell.look.tabs == .vertical ? scrolled - scroller.slide : 0)
    }
}

/// Scrolls the list. SwiftUI only scrolls to views it finds by their place in the layout, and tabs are placed with
/// offsets.
@Observable
final class ListScroller {
    @ObservationIgnored fileprivate weak var view: NSView?
    /// Moves the rows while they get another size, with the same effect that places them: another one would run on its
    /// own clock. It takes the place of scrolling until they are at rest, because a scroll and the rows would not always
    /// meet in the same frame.
    private(set) var slide: CGFloat = 0
    /// Below the list, so it stays long enough until then.
    private(set) var room: CGFloat = 0
    @ObservationIgnored private var glides = 0

    /// Changes the size of the rows. The tab in view stays where it is.
    func glide(_ shell: ShellModel, _ change: () -> Void) {
        let animation = shell.motion.morph(.tabLayout)
        guard shell.look.tabs == .vertical, view != nil else { return withAnimation(animation, change) }
        let outline = shell.store.outline, old = TabArea.arrangement(for: shell).frames(outline), sight = sight
        glides += 1
        let glide = glides
        withAnimation(animation, completionCriteria: .removed) {
            change()
            let new = TabArea.arrangement(for: shell).frames(outline)
            let target = new.scrollOffset(
                keeping: shell.store.activeID.flatMap(outline.row(of:)), from: old, at: sight.minY - slide,
                height: sight.height, end: ShellLayout.tabInset)
            slide = sight.minY - target
            room = max(0, sight.maxY + 40 - new.size.height)
        } completion: { [weak self] in
            if let self, glides == glide { settle() }
        }
    }

    /// The same picture, but scrolled.
    private func settle() {
        guard let scroll = view?.enclosingScrollView else { return }
        let target = sight.minY - slide
        slide = 0
        room = 0
        scroll.contentView.scroll(to: CGPoint(x: sight.minX, y: target))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// As little as needed, after new rows are laid out.
    func reveal(_ frame: @escaping () -> CGRect?) {
        DispatchQueue.main.async { [weak self] in
            guard let view = self?.view, let frame = frame() else { return }
            view.scrollToVisible(frame.offsetBy(dx: 0, dy: self?.slide ?? 0).insetBy(dx: 0, dy: -4))
        }
    }

    /// The part of the list in sight.
    var sight: CGRect { view?.enclosingScrollView?.contentView.bounds ?? .zero }

    /// - Returns: How far it really went. At an end that is nothing.
    func move(by distance: CGFloat, isVertical: Bool) -> CGFloat {
        guard let clip = view?.enclosingScrollView?.contentView else { return 0 }
        let before = clip.bounds
        var next = before
        if isVertical { next.origin.y += distance } else { next.origin.x += distance }
        next = clip.constrainBoundsRect(next)
        clip.scroll(to: next.origin)
        view?.enclosingScrollView?.reflectScrolledClipView(clip)
        return isVertical ? next.minY - before.minY : next.minX - before.minX
    }
}

/// Lies behind the tabs, with the same coordinates.
private struct ListGround: NSViewRepresentable {
    let scroller: ListScroller

    func makeNSView(context: Context) -> NSView {
        let view = Ground()
        view.setAccessibilityHidden(true)
        scroller.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { scroller.view = view }

    private final class Ground: NSView {
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// More tabs than fit fade out at the ends of the bar, where there are more.
private struct SoftEnds: View {
    nonisolated struct Ends: Equatable {
        var isAtStart: Bool
        var isAtEnd: Bool
    }
    let isOn: Bool
    let ends: Ends

    var body: some View {
        if isOn {
            HStack(spacing: 0) {
                LinearGradient(colors: [ends.isAtStart ? .black : .clear, .black], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 20)
                Rectangle()
                LinearGradient(colors: [.black, ends.isAtEnd ? .black : .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 20)
            }
        } else {
            // Nothing is cut off: a tab on its way to the pinned ones passes over the edge.
            Rectangle().padding(-300)
        }
    }
}

private struct SoftEnded: ViewModifier {
    let isInBar: Bool
    let isOn: Bool
    let ends: SoftEnds.Ends

    func body(content: Content) -> some View {
        if isInBar { content.mask { SoftEnds(isOn: isOn, ends: ends) } } else { content }
    }
}

/// The bar behind the tabs on top. The tabs lie in a view of their own, so what is empty moves the window.
final class TabBarView: NSView {
    private let shell: ShellModel
    private let ground: HostView<AnyView>

    init(shell: ShellModel) {
        self.shell = shell
        ground = .of(BarGround(), shell.motion, shell.space.look) { .bar }
        super.init(frame: .zero)
        wantsLayer = true
        addSubview(ground)
        addTrackingArea(
            NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityHidden(true)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        ground.frame = bounds
    }

    override func mouseExited(with event: NSEvent) { shell.releaseTabWidths() }
}

/// Behind the tabs on top, and behind the buttons of the toolbar that belong together. They lie on the ground of the
/// window. Only where that is a picture, or with Increase Contrast, something holds them together.
struct BarGround: View {
    @Environment(\.palette) private var palette

    var body: some View {
        Rounded(Theme.buttonRadius + 3).fill(palette.isOnPicture ? Theme.field : .clear)
            .strokeBorder(DisplayNeeds.shared.increasesContrast ? Theme.hairline : .clear)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Right behind the last tab on top: the plus, and the button that tidies them.
struct BarEnd: View {
    let shell: ShellModel
    /// As high as a tab.
    let height: CGFloat

    var body: some View {
        let store = shell.store, shape = Rounded(min(Theme.buttonRadius, height * 0.36))
        HStack(spacing: 0) {
            IconButton(
                symbol: "plus", label: say("New Tab"), keys: shell.keys(.newTab), size: height, iconSize: 12, reach: 0
            ) { shell.perform(.newTab, from: .pointer) }
            .background(shape.fill(store.isLinkOverList ? Theme.selected : .clear))
            .overlay {
                if store.showsCursor, store.selection.cursor == .newTab { shape.strokeBorder(Theme.accent, lineWidth: 2) }
            }
            TidyButton(shell: shell).frame(width: 28, height: height)
        }
    }
}
