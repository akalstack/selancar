import SelancarCore
import SelancarEngine

/// AI and the pages of extensions share the panel. One of them is in it, and the others keep what they have.
extension ShellModel {
    var isExtensionOpen: Bool { extensions.panel != nil && isExtensionInFront && view == .page && tab?.page != nil }

    func extensionPanelChanged(_ change: ExtensionsModel.PanelChange) {
        switch change {
        case .opened:
            // It is about the page, so a chat over the whole tab makes room first.
            if view != .page { tab?.place.show(.page) }
            if hasPanel, !isExtensionOpen {
                beneathExtension = panel
                if !isShowingTask {
                    // Closing the extension closes the panel. What is typed and the chat itself stay.
                    panel = .page
                    tab?.isPanelOpen = false
                }
            }
            tab?.isExtensionBehind = false
            isExtensionInFront = true
            stage?.arrange(motion.layerSpring(.slide))
        case .cameWithTab:
            isExtensionInFront = tab?.isExtensionBehind != true
            extensions.coverPanel(!isExtensionInFront)
            arrangeSoon()
        case .closed:
            // The tab it belongs to left the view, and nothing slides for that.
            if store.activeID != lastID { return arrangeSoon() }
            isExtensionInFront = false
            beneathExtension = nil
            stage?.arrange(motion.layerSpring(.slide))
        }
    }

    /// The tab changes in the same moment, and with it the rest of the window.
    private func arrangeSoon() { Task { stage?.arrange(nil) } }

    /// AI takes the place of an extension, which keeps its page and what was typed in it.
    /// - Returns: Whether there was one in front.
    @discardableResult
    func bringAIForward() -> Bool {
        guard chats != nil, extensions.panel != nil, isExtensionInFront else { return false }
        let wasOpen = isExtensionOpen
        isExtensionInFront = false
        tab?.isExtensionBehind = true
        extensions.coverPanel(true)
        return wasOpen
    }

    /// Its icon in the head of the panel: it opens it, and closes the one that is open.
    func pressPanel(of id: String) {
        if isExtensionOpen, extensions.panel?.id == id { closeExtension(from: .pointer) } else { extensions.openPanel(id) }
    }

    func closeExtension(from origin: ActionOrigin) {
        guard isExtensionOpen else { return }
        extensions.closePanel()
        stage?.focusPage()
    }

    // MARK: One that controls pages

    /// The pages in view with an extension that controls them, or wants to again.
    var drivenPages: [(tab: TabID, driver: PageDriver)] {
        guard view == .page, let active = store.activeID else { return [] }
        let shown = store.tabs.split(of: active)?.open ?? [active]
        return shown.compactMap { id in store.models[id]?.page?.driver.map { (id, $0) } }
    }

    /// At once, in all of its tabs. It cannot begin again without the person.
    func stopDriving(_ tab: TabID) {
        guard let page = store.models[tab]?.page, let driver = page.driver else { return }
        extensions.engine?.stopDriving(driver.id, on: page.engine)
        if driver.state == .began { announce(say("\(driver.name) was stopped")) }
    }

    func allowDriving(_ tab: TabID) {
        guard let page = store.models[tab]?.page, let driver = page.driver else { return }
        extensions.engine?.allowDriving(driver.id, on: page.engine)
        notify(Notice(text: say("\(driver.name) can control tabs again. Start it once more."), kind: "driving"))
    }
}
