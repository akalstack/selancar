import SelancarCore
import SwiftUI

/// The buttons the person chose: back, forward, reload and others.
struct NavigationButtons: View {
    let shell: ShellModel

    var body: some View {
        // Each button brings half of the gap.
        HStack(spacing: 0) {
            ForEach(shell.toolbarButtons) { button in
                switch button {
                case .reload: reload
                default:
                    IconButton(symbol: button.command.symbol, label: label(button)) {
                        shell.perform(button.command, from: .pointer)
                    }
                    .disabled(!shell.isAvailable(button.command))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contextMenu {
            ForEach(ToolbarButton.allCases) { button in
                Toggle(
                    button.title,
                    isOn: Binding(get: { shell.look.toolbar.contains(button) }, set: { shell.look.set(button, $0) }))
            }
        }
    }

    private func label(_ button: ToolbarButton) -> String {
        shell.look.shortcuts[button.command].map { "\(button.title) (\($0.label))" } ?? button.title
    }

    private var reload: some View {
        let page = shell.view == .page ? shell.store.activePage : nil
        let isLoading = page?.isLoading ?? false
        return IconButton(symbol: isLoading ? "xmark" : "arrow.clockwise", label: isLoading ? "Stop" : label(.reload)) {
            if let page, isLoading { page.engine.stopLoading() } else { shell.perform(.reload, from: .pointer) }
        }
        .disabled(page == nil)
    }
}

/// The tab list, in front of the sidebar or in the row on top.
struct TabArea: View {
    let shell: ShellModel
    /// The part of a long list that is in view, in steps, so scrolling does not redraw it all the time.
    @State private var scrolled: CGFloat = 0
    private nonisolated static let step: CGFloat = 200

    @State private var place = ListPlace()
    /// Where the list is scrolled to when its rows get another size. `slide` makes up for it at first and then glides
    /// away with the rows, so nothing jumps.
    @State private var target: CGFloat = 0
    @State private var scroller = ListScroller()
    @State private var slide: CGFloat = 0
    @State private var resizes = 0

    static func arrangement(for shell: ShellModel) -> any TabArrangement {
        let layout = shell.layout(in: CGSize(width: shell.windowWidth, height: 0))
        return switch layout.tabs {
        case .vertical: VerticalTabArrangement(width: layout.sidebar.width - ShellLayout.tabInset * 2, size: layout.tabSize)
        case .horizontal: HorizontalTabArrangement(width: layout.tabRowWidth, size: layout.tabSize)
        }
    }

    var body: some View {
        let isVertical = shell.look.tabs == .vertical
        GeometryReader { area in
            ScrollView(isVertical ? .vertical : .horizontal) {
                TabStrip(
                    shell: shell, arrangement: Self.arrangement(for: shell), visible: visible(in: area.size), place: place
                )
                .offset(y: slide)
                .background(alignment: .topLeading) { ListGround(scroller: scroller) }
                .padding(.bottom, isVertical ? ShellLayout.tabInset : 0)
                .onGeometryChange(for: CGFloat.self) { content in
                    let frame = content.frame(in: .named("tabArea"))
                    let position = isVertical ? -frame.minY : -frame.minX
                    return (position / Self.step).rounded(.down) * Self.step
                } action: {
                    scrolled = $0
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
            .scrollClipDisabled(isVertical ? shell.store.tabs.tabs.count < 12 : true)
            .scrollDisabled(!isVertical && shell.windowWidth == 0)
            .onChange(of: shell.store.tabs.activeID) { reveal { $0.tabs.activeID.flatMap($0.outline.row(of:)) } }
            .onChange(of: shell.look.tabSize) { old, _ in
                guard isVertical else { return }
                let outline = shell.store.outline, width = area.size.width
                let now = -place.content.y
                target = VerticalTabArrangement(width: width, size: shell.look.tabSize).frames(outline).scrollOffset(
                    keeping: shell.store.tabs.activeID.flatMap(outline.row(of:)),
                    from: VerticalTabArrangement(width: width, size: old).frames(outline), at: now,
                    height: area.size.height, end: ShellLayout.tabInset)
                slide = target - now
                resizes += 1
            }
            .onChange(of: resizes) {
                scroller.jump(to: target)
                withAnimation(shell.motion.morph(.tabLayout)) { slide = 0 }
            }
            .onChange(of: shell.store.selection.cursor) { reveal { $0.selection.cursor } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isVertical, let suggestion = shell.store.suggestion {
                    SuggestionCard(shell: shell, suggestion: suggestion).padding(.bottom, ShellLayout.tabInset)
                        .transition(.opacity)
                }
            }
        }
        .onAppear { place.area = { [shell] in (shell.stage as? StageView)?.tabs.frame.origin ?? .zero } }
        .onChange(of: isVertical ? nil : shell.store.outline) { (shell.stage as? StageView)?.fitTabs() }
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
            .offsetBy(dx: shell.look.tabs == .horizontal ? scrolled : 0, dy: shell.look.tabs == .vertical ? scrolled : 0)
    }
}

/// Scrolls the list. SwiftUI only scrolls to views it finds by their place in the layout, and tabs are placed with
/// offsets.
final class ListScroller {
    fileprivate weak var view: NSView?

    /// As little as needed, after new rows are laid out.
    func reveal(_ frame: @escaping () -> CGRect?) {
        DispatchQueue.main.async { [weak self] in
            guard let view = self?.view, let frame = frame() else { return }
            view.scrollToVisible(frame.insetBy(dx: 0, dy: -4))
        }
    }

    func jump(to offset: CGFloat) {
        guard let scroll = view?.enclosingScrollView else { return }
        scroll.contentView.scroll(to: CGPoint(x: scroll.contentView.bounds.minX, y: offset))
        scroll.reflectScrolledClipView(scroll.contentView)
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
