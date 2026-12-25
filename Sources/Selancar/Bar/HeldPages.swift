import SelancarCore
import SelancarEngine
import SwiftUI

/// One click does one thing: what a page wanted to open on top of it stays closed, and a short line says so. Only the person
/// opens it or allows it for the site. No page, no AI and no macro has a way here.
extension ShellModel {
    static let heldKind = "held"

    func tellHeld(_ tab: TabID) {
        guard tab == store.activeID, view == .page, let page = store.models[tab]?.page, let last = page.held.last,
            let here = page.url
        else { return }
        let count = page.held.count
        let allow = (
            title: say("Always Allow on This Site"),
            run: { [weak self] in
                self?.space.blocking.setOpens(true, on: here)
                self?.closeNotice()
            }
        )
        let action: (title: String, run: () -> Void)? =
            if count > 1 {
                (say("Show"), { [weak self] in self?.showHeld(tab) })
            } else if last.url != nil {
                (say("Open"), { [weak self] in self?.openHeld(last, from: tab) })
            } else {
                nil
            }
        notify(
            Notice(
                text: count > 1
                    ? say("Stopped \(count) pages from opening")
                    : last.url == nil
                        ? say("Stopped an empty window from opening") : say("Stopped a page from opening: \(last.shownName)"),
                kind: Self.heldKind, lasts: 10, action: action ?? allow, other: action == nil ? nil : allow))
    }

    private func showHeld(_ tab: TabID) {
        closeNotice()
        guard tab == store.activeID, !sitePanel.isOpen else { return }
        toggleSitePanel(from: .pointer)
    }

    /// As the page wanted it: in a tab of its own, or in its place.
    func openHeld(_ held: StoppedPage) {
        guard let tab = store.activeID else { return }
        closeSitePanel()
        openHeld(held, from: tab)
    }

    private func openHeld(_ held: StoppedPage, from tab: TabID) {
        guard let url = held.url, let page = store.models[tab]?.page else { return }
        if notice?.kind == Self.heldKind { closeNotice() }
        page.engine.personLeads()
        if held.isWindow { store.open(url, opener: tab, from: .pointer) } else { page.engine.load(url) }
    }

    var opensPagesOnSite: Bool { sitePanel.site.flatMap { space.blocking.choice.opens(on: $0.url) } ?? false }

    func setOpensPages(_ mayOpen: Bool) {
        guard let url = sitePanel.site?.url, opensPagesOnSite != mayOpen else { return }
        space.blocking.setOpens(mayOpen, on: url)
    }
}

extension StoppedPage {
    /// The site, as the address bar shows it.
    var shownName: String { url?.siteName ?? say("An empty window") }
}
