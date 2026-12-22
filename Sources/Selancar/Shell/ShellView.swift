import SelancarCore
import SelancarEngine
import SwiftUI

struct ShellView: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        GeometryReader { geometry in
            let layout = ShellLayout(
                window: geometry.size, isSidebarOpen: shell.isSidebarOpen, isAssistantOpen: shell.isAssistantOpen)
            ZStack(alignment: .topLeading) {
                ChromeBackground()
                WindowDragArea()
                Sidebar(shell: shell)
                    .frame(width: layout.sidebar.width, height: layout.sidebar.height)
                    .offset(x: layout.sidebar.minX, y: layout.sidebar.minY)
                    .allowsHitTesting(shell.isSidebarOpen)
                    .accessibilityHidden(!shell.isSidebarOpen)
                IconButton(symbol: "sidebar.left", label: "Show or hide sidebar") {
                    shell.toggleSidebar(from: .pointer)
                }
                .offset(x: layout.sidebarButton.minX, y: layout.sidebarButton.minY)
                NavigationButtons(shell: shell)
                    .offset(x: layout.navigation.minX, y: layout.navigation.minY)
                PageCard(shell: shell, restingSize: layout.page.size)
                    .frame(width: layout.page.width, height: layout.page.height)
                    .offset(x: layout.page.minX, y: layout.page.minY)
                AssistantPanel(shell: shell, layout: layout)
                AssistantButton(shell: shell)
                    .offset(x: layout.assistantButton.minX, y: layout.assistantButton.minY)
                CommandBarView(shell: shell, layout: layout)
            }
        }
        .ignoresSafeArea()
        .tint(Theme.accent)
    }
}

struct Sidebar: View {
    let shell: ShellModel

    /// Between the panel's edge and the tabs.
    static let inset: CGFloat = 6
    static let top = ShellLayout.toolbarHeight - ShellLayout.margin
    static let arrangement = VerticalTabArrangement(
        width: ShellLayout.sidebarWidth - ShellLayout.margin * 2 - inset * 2)
    private var arrangement: VerticalTabArrangement { Self.arrangement }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(.vertical) {
                TabStrip(store: shell.store, arrangement: arrangement) { shell.openBar(.newTab, from: .pointer) }
                    .background(alignment: .topLeading) { scrollAnchors }
                    .padding(.horizontal, Self.inset)
                    .padding(.bottom, Self.inset)
            }
            .scrollIndicators(.never)
            .scrollClipDisabled(shell.store.tabs.tabs.count < 12)
            .onChange(of: shell.store.tabs.activeID) { _, id in
                if let id { scroll.scrollTo(id) }
            }
        }
        .padding(.top, Self.top)
        // Tabs dragged up to be pinned pass over the window buttons, long lists do not.
        .floatingSurface(
            RoundedRectangle(cornerRadius: Theme.sidebarRadius, style: .continuous), for: .navigation)
    }

    /// Tabs are placed with offsets, which scrolling to a view ignores. These have real positions.
    private var scrollAnchors: some View {
        let tabs = shell.store.tabs
        let frames = arrangement.frames(pinned: tabs.pinned.map(\.id), regular: tabs.regular.map(\.id))
        return VStack(spacing: 0) {
            Color.clear.frame(height: tabs.regular.first.flatMap { frames.tabs[$0.id]?.minY } ?? 0)
                .id(tabs.pinned.first?.id)
            ForEach(tabs.regular) { tab in
                Color.clear.frame(height: arrangement.rowHeight + arrangement.gap).id(tab.id)
            }
        }
        .transaction { $0.animation = nil }
    }
}

private struct NavigationButtons: View {
    let shell: ShellModel

    var body: some View {
        let page = shell.store.activePage
        HStack(spacing: 2) {
            IconButton(symbol: "chevron.left", label: "Back") { shell.perform(.back, from: .pointer) }
                .disabled(!(page?.canGoBack ?? false))
            IconButton(symbol: "chevron.right", label: "Forward") { shell.perform(.forward, from: .pointer) }
                .disabled(!(page?.canGoForward ?? false))
            IconButton(
                symbol: page?.isLoading ?? false ? "xmark" : "arrow.clockwise",
                label: page?.isLoading ?? false ? "Stop" : "Reload"
            ) {
                if let page, page.isLoading { page.engine.stopLoading() } else { shell.perform(.reload, from: .pointer) }
            }
            .disabled(page == nil)
        }
    }
}

private struct PageCard: View {
    let shell: ShellModel
    let restingSize: CGSize
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let page = shell.store.activePage
        let shape = RoundedRectangle(cornerRadius: Theme.pageRadius, style: .continuous)
        ZStack {
            shape.fill(Theme.surface)
                .shadow(color: .black.opacity(motion.effects == .full ? 0.10 : 0), radius: 5, y: 1)
            PageHost(page: page?.engine, restingSize: restingSize, crossfades: motion.effects == .full)
                .opacity(page == nil || page?.failure != nil ? 0 : 1)
            if let page, let failure = page.failure {
                FailureView(failure: failure) { page.engine.reload() }
            } else if page == nil {
                StartView { shell.openBar(.newTab, from: .pointer) }
            }
            shape.strokeBorder(Theme.hairline, lineWidth: 1).allowsHitTesting(false)
        }
    }
}

private struct StartView: View {
    let open: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text("Where to?")
                .font(.system(size: 30, weight: .semibold)).tracking(-0.5).foregroundStyle(Theme.ink)
            Button(action: open) {
                Text("Search or enter address").font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.quiet)
                    .padding(.horizontal, 14).frame(height: 34)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.field))
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.96))
        }
    }
}

private struct FailureView: View {
    let failure: PageState.Failure
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
            Text(detail).font(.system(size: 13)).foregroundStyle(Theme.quiet)
                .multilineTextAlignment(.center).frame(maxWidth: 380)
            Button(action: retry) {
                Text("Try Again").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 14).frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.field))
            }
            .buttonStyle(PressStyle(scale: 0.96))
            .padding(.top, 8)
        }
        .padding(24)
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
