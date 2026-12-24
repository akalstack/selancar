import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// What Settings shows. It belongs to the tab, so what is typed is still there when the tab comes back into view.
@Observable
final class SettingsModel {
    fileprivate(set) var page = SettingsPage.general
    var query = ""
    /// Comes into view once the page is there.
    var place: SettingsPlace?
    /// Counts up when the search should have the keyboard.
    fileprivate(set) var searches = 0
    @ObservationIgnored fileprivate var show: (SettingsPage) -> Void = { _ in }

    init(_ page: SettingsPage = .general) { self.page = page }

    func open(_ page: SettingsPage) {
        query = ""
        show(page)
    }
}

/// Settings as the page of a tab: native, but with a title, an address, back and forward as any other page. So it can stand
/// beside a page and comes back after a restart, without a word about it in the tabs, the toolbar or the split view.
final class SettingsTab: PageEngine {
    let model = SettingsModel()
    let view = NSView()
    private(set) var state = PageState()
    weak var delegate: (any PageEngineDelegate)?
    weak var linkCatcher: (any PageLinkCatcher)?
    var isMuted = false
    var zoom = 1.0
    private var visited: [SettingsPage] = []
    private var position = 0

    init(in shell: ShellModel) {
        state.title = "Settings"
        model.show = { [unowned self] in go(to: $0) }
        move(to: shell)
    }

    /// Another window has the tab now, and what is changed there is about its profile.
    func move(to shell: ShellModel) {
        view.subviews.forEach { $0.removeFromSuperview() }
        let host = HostView<AnyView>.of(
            SettingsView(shell: shell, center: shell.windows ?? WindowCenter(), model: model)
                // Its fields and lists use the labels of macOS, as other windows do.
                .environment(\.hasHoverLabels, false), shell.motion)
        host.frame = view.bounds
        host.autoresizingMask = [.width, .height]
        view.addSubview(host)
    }

    func search() { model.searches += 1 }

    private func go(to page: SettingsPage) {
        guard visited.isEmpty || page != model.page else { return }
        visited = visited.prefix(position + 1) + [page]
        position = visited.count - 1
        show()
    }

    private func show() {
        model.page = visited[position]
        SettingsPage.last = model.page
        state.url = model.page.address
        state.canGoBack = position > 0
        state.canGoForward = position < visited.count - 1
        delegate?.pageDidChange(self)
    }

    private func step(_ offset: Int) {
        guard visited.indices.contains(position + offset) else { return }
        position += offset
        model.query = ""
        show()
    }

    func load(_ url: URL) { go(to: SettingsPage(url) ?? .general) }
    func goBack() { step(-1) }
    func goForward() { step(1) }
    func reload() {}
    func stopLoading() {}
    func focus() { view.window?.makeFirstResponder(view.subviews.first) }

    /// Passwords are in no picture.
    func snapshot() async -> CGImage? {
        guard model.page != .passwords, !view.bounds.isEmpty, let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { return nil }
        view.cacheDisplay(in: view.bounds, to: picture)
        return picture.cgImage
    }
    func didRenderCurrentSize() async { view.layoutSubtreeIfNeeded() }
    func activity() async -> PageActivity { PageActivity() }
    var ground: NSColor? { NSColor(Theme.surface) }

    /// The search of Settings takes its place.
    func find(_ text: String, forward: Bool) async -> FindResult { FindResult(isFound: false) }
    func endFind() {}
    func printPage() {}
    func savedState() -> Data? { nil }
    func restore(_ state: Data, url: URL) { load(url) }
    func memoryUse() -> Int? { nil }
    func close() { view.subviews.forEach { $0.removeFromSuperview() } }
}

extension ShellModel {
    /// The tab in view is Settings.
    var settingsTab: SettingsTab? { view == .page ? store.activePage?.engine as? SettingsTab : nil }

    /// Goes to where it is open, also in another window. Otherwise it gets a tab of its own.
    func openSettings(_ place: SettingsPlace? = nil) { showSettings(place, takesKeyboard: true) }

    /// AI shows where a setting is. The keyboard stays where it was.
    func pointToSettings(_ place: SettingsPlace?) { showSettings(place, takesKeyboard: false) }

    private func showSettings(_ place: SettingsPlace?, takesKeyboard: Bool) {
        let others = windows?.windows.filter { $0.isInView && $0.shell !== self && $0.shell.space === space }.map(\.shell) ?? []
        let shell = ([self] + others).first { $0.store.settingsTab != nil } ?? self
        if let id = shell.store.settingsTab {
            if shell.store.activeID != id { shell.store.select(id, from: .keyboard) }
        } else {
            shell.store.open((place.map(SettingsPage.init) ?? SettingsPage.last).address, from: .keyboard)
        }
        if let tab = shell.settingsTab, let place {
            tab.model.open(SettingsPage(place))
            tab.model.place = place
        }
        let window = (shell.stage as? NSView)?.window
        guard takesKeyboard else { window?.orderFront(nil); return }
        window?.makeKeyAndOrderFront(nil)
        shell.stage?.focusPage()
    }

    /// Chromium's own page for the rare things, in the tab of Settings. Back returns.
    func openEngineSettings(_ setting: EngineSetting? = nil) {
        guard let id = store.settingsTab else { return }
        store.load(setting?.address ?? EngineSetting.start, in: id)
        stage?.focusPage()
    }
}
