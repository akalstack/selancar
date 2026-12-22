import SelancarCore
import SwiftUI

/// Back, forward and reload.
struct NavigationButtons: View {
    let shell: ShellModel

    var body: some View {
        let page = shell.view == .page ? shell.store.activePage : nil
        let isLoading = page?.isLoading ?? false
        // Each button brings half of the gap.
        HStack(spacing: 0) {
            IconButton(symbol: "chevron.left", label: "Back") { shell.perform(.back, from: .pointer) }
                .disabled(!shell.canGoBack)
            IconButton(symbol: "chevron.right", label: "Forward") { shell.perform(.forward, from: .pointer) }
                .disabled(!shell.canGoForward)
            IconButton(symbol: isLoading ? "xmark" : "arrow.clockwise", label: isLoading ? "Stop" : "Reload") {
                if let page, isLoading { page.engine.stopLoading() } else { shell.perform(.reload, from: .pointer) }
            }
            .disabled(page == nil)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// The tab list, in front of the sidebar or in the row on top.
struct TabArea: View {
    let shell: ShellModel
    /// The part of a long list that is in view, in steps, so scrolling does not redraw it all the time.
    @State private var scrolled: CGFloat = 0
    private nonisolated static let step: CGFloat = 200

    static func arrangement(for shell: ShellModel) -> any TabArrangement {
        switch shell.look.tabs {
        case .vertical:
            VerticalTabArrangement(width: ShellLayout.sidebarWidth - ShellLayout.margin * 2 - ShellLayout.tabInset * 2)
        case .horizontal:
            HorizontalTabArrangement(
                width: ShellLayout(
                    window: CGSize(width: shell.windowWidth, height: 0), tabs: .horizontal, isSidebarOpen: false,
                    isAssistantOpen: false, isFullScreen: shell.isFullScreen
                ).tabRowWidth)
        }
    }

    var body: some View {
        let isVertical = shell.look.tabs == .vertical
        GeometryReader { area in
            ScrollViewReader { scroll in
                ScrollView(isVertical ? .vertical : .horizontal) {
                    TabStrip(shell: shell, arrangement: Self.arrangement(for: shell), visible: visible(in: area.size)) {
                        shell.perform(.newTab, from: .pointer)
                    }
                    .background(alignment: .topLeading) { ScrollAnchors(shell: shell) }
                    .padding(.bottom, isVertical ? ShellLayout.tabInset : 0)
                    .onGeometryChange(for: CGFloat.self) { content in
                        let frame = content.frame(in: .named("tabArea"))
                        let position = isVertical ? -frame.minY : -frame.minX
                        return (position / Self.step).rounded(.down) * Self.step
                    } action: {
                        scrolled = $0
                    }
                }
                .coordinateSpace(.named("tabArea"))
                .scrollIndicators(.never)
                // Tabs dragged up to be pinned pass over the window buttons, long lists do not.
                .scrollClipDisabled(isVertical ? shell.store.tabs.tabs.count < 12 : true)
                .scrollDisabled(!isVertical && shell.windowWidth == 0)
                .onChange(of: shell.store.tabs.activeID) { _, id in
                    if let id { scroll.scrollTo(id) }
                }
            }
        }
        .onChange(of: shell.store.tabs.tabs.count) { (shell.stage as? StageView)?.fitTabs() }
        .onChange(of: shell.store.tabs.pinned.count) { (shell.stage as? StageView)?.fitTabs() }
    }

    /// Tabs outside this are not built.
    private func visible(in size: CGSize) -> CGRect {
        CGRect(origin: .zero, size: size)
            .insetBy(dx: -Self.step * 1.5, dy: -Self.step * 1.5)
            .offsetBy(dx: shell.look.tabs == .horizontal ? scrolled : 0, dy: shell.look.tabs == .vertical ? scrolled : 0)
    }
}

/// Tabs are placed with offsets, which scrolling to a view ignores. This has a real position.
private struct ScrollAnchors: View {
    let shell: ShellModel

    var body: some View {
        let tabs = shell.store.tabs
        let frames = TabArea.arrangement(for: shell).frames(pinned: tabs.pinned.map(\.id), regular: tabs.regular.map(\.id))
        if let id = tabs.activeID, let frame = frames.tabs[id] {
            Color.clear
                .frame(width: frame.width, height: frame.height)
                .id(id)
                .padding(.leading, max(0, frame.minX))
                .padding(.top, max(0, frame.minY))
                .transaction { $0.animation = nil }
        }
    }
}
