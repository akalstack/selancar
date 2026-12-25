import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// A page of Selancar in a tab: native, but with a title, an address, back and forward as any other page. So it can stand
/// beside a page and comes back after a restart, without a word about it in the tabs, the toolbar or the split view.
class OwnTab: PageEngine {
    let view = NSView()
    private(set) var state = PageState()
    weak var delegate: (any PageEngineDelegate)?
    weak var linkCatcher: (any PageLinkCatcher)?
    var isMuted = false
    var zoom = 1.0
    private var visited: [URL] = []
    private var position = 0

    init(title: String) { state.title = title }

    func name(_ title: String) {
        guard state.title != title else { return }
        state.title = title
        delegate?.pageDidChange(self)
    }

    // MARK: What each of them says

    /// The interface, for the window the tab is in.
    func host(in shell: ShellModel) -> HostView<AnyView> { .of(EmptyView(), shell.motion, shell.space.look) }
    /// The address that is kept for this one. Nil when it belongs to somebody else.
    func address(of url: URL) -> URL? { nil }
    func arrive(at url: URL) {}
    /// The page of it that is open, for the address bar.
    var section: String? { nil }
    /// The keyboard goes to its own search.
    func search() {}
    /// False for what belongs into no picture.
    var mayBePictured: Bool { true }

    // MARK: Moving about

    /// Another window has the tab now, and what is changed there is about its profile.
    func move(to shell: ShellModel) {
        view.subviews.forEach { $0.removeFromSuperview() }
        let host = host(in: shell)
        host.frame = view.bounds
        host.autoresizingMask = [.width, .height]
        view.addSubview(host)
    }

    func shows(_ url: URL) -> Bool { address(of: url) != nil }

    func go(to url: URL) {
        guard let url = address(of: url), visited.isEmpty || url != visited[position] else { return }
        visited = visited.prefix(position + 1) + [url]
        position = visited.count - 1
        show()
    }

    private func show() {
        arrive(at: visited[position])
        state.url = visited[position]
        state.canGoBack = position > 0
        state.canGoForward = position < visited.count - 1
        delegate?.pageDidChange(self)
    }

    private func step(_ offset: Int) {
        guard visited.indices.contains(position + offset) else { return }
        position += offset
        show()
    }

    func load(_ url: URL) { go(to: url) }
    func goBack() { step(-1) }
    func goForward() { step(1) }
    func reload() {}
    func stopLoading() {}
    func focus() { view.window?.makeFirstResponder(view.subviews.first) }

    func snapshot() async -> CGImage? {
        guard mayBePictured, !view.bounds.isEmpty, let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { return nil }
        // In a theme with colors its ground is not in the view.
        if let context = NSGraphicsContext(bitmapImageRep: picture) {
            context.cgContext.setFillColor(Theme.pageLayer.seen(in: view).cg(in: view))
            context.cgContext.fill([CGRect(x: 0, y: 0, width: picture.pixelsWide, height: picture.pixelsHigh)])
        }
        view.cacheDisplay(in: view.bounds, to: picture)
        return picture.cgImage
    }
    func didRenderCurrentSize() async { view.layoutSubtreeIfNeeded() }
    func activity() async -> PageActivity { PageActivity() }
    /// The page color of the theme, as it is now.
    var ground: NSColor? { Theme.pageLayer.seen(in: view).ns(in: view) }

    /// Its own search takes the place of this one.
    func find(_ text: String, forward: Bool) async -> FindResult { FindResult(isFound: false) }
    func endFind() {}
    func printPage() {}
    func savedState() -> Data? { nil }
    func restore(_ state: Data, url: URL) { load(url) }
    func memoryUse() -> Int? { nil }
    func close() { view.subviews.forEach { $0.removeFromSuperview() } }
}

extension URL {
    /// Instead of a site's icon.
    var ownSymbol: String? {
        isReplay ? "play.rectangle" : isOwnPage ? SettingsPage.general.symbol : nil
    }
}

extension ShellModel {
    /// The tab in view is a page of Selancar.
    var ownTab: OwnTab? { view == .page ? store.activePage?.engine as? OwnTab : nil }

    /// Goes to where it is open, also in another window. Otherwise it gets a tab of its own.
    /// - Returns: The window it is in.
    func showOwnTab(
        _ tab: (BrowserStore) -> TabID?, new address: URL, takesKeyboard: Bool, then: (ShellModel) -> Void = { _ in }
    ) {
        let others = windows?.windows.filter { $0.isInView && $0.shell !== self && $0.shell.space === space }.map(\.shell) ?? []
        let shell = ([self] + others).first { tab($0.store) != nil } ?? self
        if let id = tab(shell.store) {
            if shell.store.activeID != id { shell.store.select(id, from: .keyboard) }
        } else {
            shell.store.open(address, from: .keyboard)
        }
        then(shell)
        let window = (shell.stage as? NSView)?.window
        guard takesKeyboard else { window?.orderFront(nil); return }
        window?.makeKeyAndOrderFront(nil)
        shell.stage?.focusPage()
    }
}
