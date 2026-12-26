import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// What Settings shows. It belongs to the tab, so what is typed is still there when the tab comes back into view.
@Observable
final class SettingsModel {
    fileprivate(set) var page = SettingsPage.general
    var query = "" { didSet { seek() } }
    /// What the pages are searched for. A letter shows at once, and this follows when no other one comes.
    private(set) var sought = ""
    /// How many pages the search has looked through. All of them at once would hold back what is typed next.
    private(set) var reached = 0
    var isSeeking: Bool { sought != Self.words(query) || !sought.isEmpty && reached < SettingsPage.allCases.count }
    /// How long no other letter may come before the search begins.
    @ObservationIgnored var patience = Duration.milliseconds(150)
    @ObservationIgnored private var seeking: Task<Void, Never>?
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

    private static func words(_ query: String) -> String { query.trimmingCharacters(in: .whitespaces) }

    private func seek() {
        let next = Self.words(query)
        seeking?.cancel()
        guard !next.isEmpty else {
            (sought, reached) = ("", 0)
            return
        }
        guard isSeeking else { return }
        seeking = Task { [weak self] in
            try? await Task.sleep(for: self?.patience ?? .zero)
            guard !Task.isCancelled else { return }
            self?.sought = next
            while let self, !Task.isCancelled, reached < SettingsPage.allCases.count {
                reached += 1
                await Frame.isOnScreen()
            }
        }
    }
}

/// Settings as the page of a tab. The Gallery is one of its pages, with addresses of its own.
final class SettingsTab: OwnTab {
    let model = SettingsModel()
    let gallery = GalleryModel()

    init(in shell: ShellModel) {
        super.init(title: say("Settings"))
        model.show = { [unowned self] in
            if $0 == .gallery { gallery.open(.part(.discover)) } else { go(to: $0.address) }
        }
        gallery.show = { [unowned self] in
            model.query = ""
            go(to: $0.url)
        }
        move(to: shell)
    }

    override func host(in shell: ShellModel) -> HostView<AnyView> {
        .of(
            SettingsView(shell: shell, center: shell.windows ?? WindowCenter(), model: model, gallery: gallery)
                // Its fields and lists use the labels of macOS, as other windows do.
                .environment(\.hasHoverLabels, false), shell.motion, shell.space.look)
    }

    override func address(of url: URL) -> URL? {
        if url == GalleryAddress.oldMacros { return GalleryAddress.yours(.macros).url }
        return GalleryAddress(url)?.url ?? (url.isSettings ? (SettingsPage(url) ?? .general).address : nil)
    }

    override func arrive(at url: URL) {
        model.page = SettingsPage(url) ?? .general
        if let address = GalleryAddress(url) { gallery.arrive(at: address) }
        SettingsPage.last = model.page
    }

    override var section: String? { model.page.title }

    override func search() { model.searches += 1 }

    override func goBack() {
        if state.canGoBack { model.query = "" }
        super.goBack()
    }

    override func goForward() {
        if state.canGoForward { model.query = "" }
        super.goForward()
    }

    /// Passwords are in no picture, and neither is the page of an app, where a key is typed.
    override var mayBePictured: Bool {
        if model.page == .gallery, case .item = gallery.address { return false }
        return model.page != .passwords
    }
}

extension ShellModel {
    /// The tab in view is Settings.
    var settingsTab: SettingsTab? { ownTab as? SettingsTab }

    /// Goes to where it is open, also in another window. Otherwise it gets a tab of its own.
    func openSettings(_ place: SettingsPlace? = nil) { showSettings(place, takesKeyboard: true) }

    /// AI shows where a setting is. The keyboard stays where it was.
    func pointToSettings(_ place: SettingsPlace?) { showSettings(place, takesKeyboard: false) }

    private func showSettings(_ place: SettingsPlace?, takesKeyboard: Bool) {
        if place == .macros { return openGallery(.yours(.macros), takesKeyboard: takesKeyboard) }
        let page = place.map(SettingsPage.init) ?? SettingsPage.last
        showOwnTab(\.settingsTab, new: page.address, takesKeyboard: takesKeyboard) { shell in
            guard let tab = shell.settingsTab, let place else { return }
            tab.model.open(SettingsPage(place))
            tab.model.place = place
        }
    }

    /// Chromium's own page for the rare things, in a tab right beside Settings, which stays as it is. Another rare thing
    /// opens in the same tab.
    func openEngineSettings(_ setting: EngineSetting? = nil) {
        let address = setting?.address ?? EngineSetting.start
        if let id = store.engineSettingsTab {
            store.load(address, in: id)
            store.select(id, from: .keyboard)
        } else {
            store.open(address, opener: store.settingsTab, from: .keyboard)
        }
        stage?.focusPage()
    }

    /// A link on that page led to something that Selancar does itself. The page stays where it was.
    /// - Returns: False for every other address.
    func leadsToSettings(_ tab: TabID, _ url: URL) -> Bool {
        guard let place = EngineSettingsAddress.place(in: url), store.tabs[tab]?.task == nil else { return false }
        Task {
            if let page = store.models[tab]?.page?.engine, page.state.url == url, page.state.canGoBack {
                page.goBack()
            } else {
                store.close(tab, from: .keyboard)
            }
            openSettings(place)
        }
        return true
    }
}
