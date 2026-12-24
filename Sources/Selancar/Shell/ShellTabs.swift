import AppKit
import SelancarCore
import SwiftUI

/// A short message at the bottom of the window. It goes away by itself.
struct Notice: Identifiable {
    let id = UUID()
    var text: String
    /// One of the same kind changes its words in place instead of coming again.
    var kind: String?
    /// In seconds. Usually a little longer when there is something to press.
    var lasts: Double?
    /// More to do about it, in a menu called Adjust.
    var choices: [Choice] = []
    var action: (title: String, run: () -> Void)?
    /// What else can be answered, before the action.
    var other: (title: String, run: () -> Void)?

    struct Choice {
        let title: String
        let run: () -> Void
    }
}

/// What can be done with one tab or with several.
extension ShellModel {
    // MARK: Closing

    /// Closing one after the other with the pointer: the next cross comes under it, because no tab on top gets another
    /// width until the pointer leaves the bar. After the last one there is none, so they grow.
    func keepTabWidths(closing id: TabID) {
        guard let arrangement = TabArea.arrangement(for: self) as? HorizontalTabArrangement else { return }
        let outline = store.outline
        keptTabWidth = outline.units.last?.tabs.last == id ? nil : arrangement.share(outline)
    }

    func releaseTabWidths() {
        if keptTabWidth != nil { withAnimation(motion.morph(.neighbors)) { keptTabWidth = nil } }
    }

    func closeTabs(_ ids: [TabID], from origin: ActionOrigin) {
        let before = store.tabs.tabs.count
        store.close(ids, from: origin)
        let closed = before - store.tabs.tabs.count
        guard ids.count > 1, closed > 1 else { return }
        notify(Notice(text: "Closed \(closed) tabs", action: ("Undo", { [weak self] in self?.store.reopen(from: .pointer) })))
    }

    /// The tabs around the one in view. Pinned tabs and Apps stay, as they do in other browsers.
    var otherTabs: [TabID] {
        let kept = store.selection.ids.union(store.tabs.split(of: store.tabs.activeID)?.panes ?? [])
        return store.tabs.regular.filter { $0.id != store.tabs.activeID && !kept.contains($0.id) && !$0.isEarlier }.map(\.id)
    }

    // MARK: What commands are about

    /// The tabs selected together, or else the item in view.
    var chosenTabs: [TabID] {
        if !store.selection.isEmpty { return store.inOrder(store.selection.ids) }
        return store.tabs.activeID.map { store.targets(for: $0) } ?? []
    }

    var chosenGroup: TabGroup.ID? {
        if case .group(let id) = store.selection.cursor { return id }
        return chosenTabs.first.flatMap { store.tabs[$0]?.groupID }
    }

    // MARK: Groups

    /// Its name is typed right away. Without a name it is just a group.
    func group(_ ids: [TabID], from origin: ActionOrigin) {
        store.arrange(from: origin) { store.renamedGroup = $0.group(ids) }
        store.selection.clear()
        if origin == .keyboard { showSidebarForKeyboard() }
    }

    func closeGroup(_ id: TabGroup.ID, from origin: ActionOrigin) { closeTabs(store.tabs.tabs(in: id), from: origin) }

    func toggleFold(_ id: TabGroup.ID, from origin: ActionOrigin) {
        guard let group = store.tabs[group: id] else { return }
        store.markFolding(id)
        store.arrange(from: origin) { $0.setFolded(!group.isFolded, id) }
        announce(group.isFolded ? "\(group.displayName) opened" : "\(group.displayName) folded")
    }

    /// - Parameter name: Nil keeps the old one.
    func finishRenaming(_ name: String?) {
        guard let id = store.renamedGroup else { return }
        store.renamedGroup = nil
        if let name { store.arrange { $0.rename(id, name.trimmingCharacters(in: .whitespacesAndNewlines)) } }
        stage?.settlePeek()
        focusForView()
    }

    // MARK: Apps

    func toggleApp(_ id: TabID, from origin: ActionOrigin) {
        guard let tab = store.tabs[id] else { return }
        store.arrange(from: origin) {
            // Its own start page, not the article that happens to be open.
            $0.setHome(tab.isApp ? nil : tab.url, id)
        }
        announce(tab.isApp ? "\(tab.displayTitle) is an ordinary pinned tab" : "\(tab.displayTitle) is kept as an App")
    }

    func copyAddress(of id: TabID) {
        guard let url = store.models[id]?.page?.url ?? store.tabs[id]?.url else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
        announce("Address copied")
    }

    // MARK: AI

    /// The tabs lie in the input, and the question is still to be typed.
    func askAbout(_ ids: [TabID]) {
        guard chats != nil else { return }
        if view == .page, !isAssistantOpen { showPagePanel(from: .pointer) }
        for id in ids where !isShared(id) { toggleShared(id) }
        stage?.focusInput(selectingAll: false)
    }

    // MARK: Keyboard in the list

    func focusTabs() {
        showSidebarForKeyboard()
        stage?.focusTabs()
        store.showsCursor = true
    }

    func showSidebarForKeyboard() {
        if look.tabs == .vertical, look.hidesSidebar { setPeeking(true, from: .keyboard) }
    }

    /// Return on the row of the arrow keys.
    func openCursor() {
        switch store.selection.cursor {
        case .unit(let id):
            if store.selection.ids.count > 1 { return }
            if id == store.tabs.activeID { focusForView() } else { store.select(id, from: .keyboard) }
        case .group(let id): toggleFold(id, from: .keyboard)
        case .newTab: perform(.newTab, from: .keyboard)
        case .earlier: store.toggleEarlier(from: .keyboard)
        case nil: break
        }
    }

    // MARK: Telling

    func notify(_ next: Notice) {
        // The next one of its kind changes the words in place. Its card would grow or shrink on the way.
        let isSame = next.kind != nil && notice?.kind == next.kind
        withAnimation(isSame ? nil : motion.morph(.entry)) { notice = next }
        notices += 1
        let number = notices
        announce(next.text)
        Task { [weak self] in
            let time = next.lasts ?? (next.action == nil ? 4 : 7)
            guard time < .infinity else { return }
            try? await Task.sleep(for: .seconds(time))
            guard let self, notices == number else { return }
            closeNotice()
        }
    }

    func closeNotice() { withAnimation(motion.morph(.entry)) { notice = nil } }

    func announce(_ text: String) { AccessibilityNotification.Announcement(text).post() }
}
