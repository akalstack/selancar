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
            ScrollViewReader { scroll in
                ScrollView(isVertical ? .vertical : .horizontal) {
                    TabStrip(
                        shell: shell, arrangement: Self.arrangement(for: shell), visible: visible(in: area.size), place: place
                    )
                    .background(alignment: .topLeading) { ScrollAnchors(shell: shell) }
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
                .onChange(of: shell.store.tabs.activeID) { scroll.scrollTo(ScrollAnchors.active) }
                .onChange(of: shell.store.selection.cursor) { _, row in if row != nil { scroll.scrollTo(ScrollAnchors.cursor) } }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if isVertical, let suggestion = shell.store.suggestion {
                        SuggestionCard(shell: shell, suggestion: suggestion).padding(.bottom, ShellLayout.tabInset)
                            .transition(.opacity)
                    }
                }
            }
        }
        .onAppear { place.area = { [shell] in (shell.stage as? StageView)?.tabs.frame.origin ?? .zero } }
        .onChange(of: isVertical ? nil : shell.store.outline) { (shell.stage as? StageView)?.fitTabs() }
    }

    /// Tabs outside this are not built.
    private func visible(in size: CGSize) -> CGRect {
        CGRect(origin: .zero, size: size)
            .insetBy(dx: -Self.step * 1.5, dy: -Self.step * 1.5)
            .offsetBy(dx: shell.look.tabs == .horizontal ? scrolled : 0, dy: shell.look.tabs == .vertical ? scrolled : 0)
    }
}

/// Tabs are placed with offsets, which scrolling to a view ignores. These have a real position.
private struct ScrollAnchors: View {
    static let active = "active", cursor = "cursor"
    let shell: ShellModel

    var body: some View {
        let outline = shell.store.outline
        let frames = TabArea.arrangement(for: shell).frames(outline)
        ZStack(alignment: .topLeading) {
            if let frame = shell.store.tabs.activeID.flatMap(outline.row(of:)).flatMap({ frames.rows[$0] }) {
                anchor(frame, Self.active)
            }
            if let frame = shell.store.selection.cursor.flatMap({ frames.rows[$0] }) { anchor(frame, Self.cursor) }
        }
    }

    private func anchor(_ frame: CGRect, _ id: String) -> some View {
        Color.clear
            .frame(width: frame.width, height: frame.height)
            .id(id)
            .padding(.leading, max(0, frame.minX))
            .padding(.top, max(0, frame.minY))
            .transaction { $0.animation = nil }
    }
}
