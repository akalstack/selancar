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

/// Settings as the page of a tab.
final class SettingsTab: OwnTab {
    let model = SettingsModel()

    init(in shell: ShellModel) {
        super.init(title: say("Settings"))
        model.show = { [unowned self] in go(to: $0.address) }
        move(to: shell)
    }

    override func host(in shell: ShellModel) -> HostView<AnyView> {
        .of(
            SettingsView(shell: shell, center: shell.windows ?? WindowCenter(), model: model)
                // Its fields and lists use the labels of macOS, as other windows do.
                .environment(\.hasHoverLabels, false), shell.motion, shell.space.look)
    }

    override func address(of url: URL) -> URL? { url.isSettings ? (SettingsPage(url) ?? .general).address : nil }

    override func arrive(at url: URL) {
        model.page = SettingsPage(url) ?? .general
        SettingsPage.last = model.page
    }

    override func search() { model.searches += 1 }

    override func goBack() {
        if state.canGoBack { model.query = "" }
        super.goBack()
    }

    override func goForward() {
        if state.canGoForward { model.query = "" }
        super.goForward()
    }

    /// Passwords are in no picture.
    override var mayBePictured: Bool { model.page != .passwords }
}

extension ShellModel {
    /// The tab in view is Settings.
    var settingsTab: SettingsTab? { ownTab as? SettingsTab }

    /// Goes to where it is open, also in another window. Otherwise it gets a tab of its own.
    func openSettings(_ place: SettingsPlace? = nil) { showSettings(place, takesKeyboard: true) }

    /// AI shows where a setting is. The keyboard stays where it was.
    func pointToSettings(_ place: SettingsPlace?) { showSettings(place, takesKeyboard: false) }

    private func showSettings(_ place: SettingsPlace?, takesKeyboard: Bool) {
        let page = place.map(SettingsPage.init) ?? SettingsPage.last
        showOwnTab(\.settingsTab, new: page.address, takesKeyboard: takesKeyboard) { shell in
            guard let tab = shell.settingsTab, let place else { return }
            tab.model.open(SettingsPage(place))
            tab.model.place = place
        }
    }

    /// Chromium's own page for the rare things, in the tab of Settings. Back returns.
    func openEngineSettings(_ setting: EngineSetting? = nil) {
        guard let id = store.settingsTab else { return }
        store.load(setting?.address ?? EngineSetting.start, in: id)
        stage?.focusPage()
    }
}
