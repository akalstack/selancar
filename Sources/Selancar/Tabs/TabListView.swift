import AppKit
import SelancarCore
import SwiftUI

/// Holds the tab list. SwiftUI draws it; this takes the keyboard for it, and links that are dropped on it.
final class TabListView: NSView, StandsOnPicture {
    private let shell: ShellModel
    private let host: HostView<AnyView>
    private var store: BrowserStore { shell.store }
    var placeColors: LiveColors { shell.space.look.live(at: shell.tabPlace) }

    init(shell: ShellModel) {
        self.shell = shell
        host = HostView.of(TabArea(shell: shell), shell.motion, shell.space.look) { [unowned shell] in shell.tabPlace }
        super.init(frame: .zero)
        host.movesWindow = false
        wantsLayer = true
        addSubview(host)
        registerForDraggedTypes([.URL, .string])
        setAccessibilityElement(true)
        setAccessibilityEnabled(true)
        setAccessibilityRole(.list)
        setAccessibilityLabel(say("Tabs"))
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    /// On top the tabs lie in the title bar. A drag there is for a tab.
    override var mouseDownCanMoveWindow: Bool { false }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        host.frame = bounds
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }

    // MARK: Keyboard

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        store.selection.beginKeyboard(in: store.outline, active: store.tabs.activeID)
        // A new window gives its list the keyboard too, and nobody asked where it is then. Tab does.
        let event = NSApp.currentEvent
        store.showsCursor = event?.type == .keyDown && [.tab, .backTab].contains(event?.specialKey) && event?.window === window
        return true
    }

    override func resignFirstResponder() -> Bool {
        store.selection.endKeyboard()
        store.showsCursor = false
        shell.stage?.settlePeek()
        return true
    }

    /// The ring is only in the window that has the keyboard.
    func windowChanged(isKey: Bool) {
        guard window?.firstResponder === self else { return hadCursor = false }
        if isKey {
            if hadCursor { store.showsCursor = true }
            hadCursor = false
        } else {
            hadCursor = store.showsCursor
            store.showsCursor = false
        }
    }
    private var hadCursor = false
    /// A click takes the ring away, also from a window that comes back because of it.
    func dropCursor() {
        hadCursor = false
        store.showsCursor = false
    }

    override func selectAll(_ sender: Any?) { store.selection.selectAll(in: store.outline) }

    override func keyDown(with event: NSEvent) {
        store.showsCursor = event.characters != "\u{1B}"
        let flags = event.modifierFlags
        let isVertical = shell.look.tabs == .vertical
        switch event.specialKey {
        case .upArrow, .leftArrow:
            move(
                by: flags.contains(.command) ? -100_000 : event.specialKey == .upArrow || !isVertical ? -1 : 0, flags, folds: true
            )
        case .downArrow, .rightArrow:
            move(
                by: flags.contains(.command) ? 100_000 : event.specialKey == .downArrow || !isVertical ? 1 : 0, flags,
                folds: false)
        case .home: move(by: -100_000, flags, folds: nil)
        case .end: move(by: 100_000, flags, folds: nil)
        case .carriageReturn, .enter: shell.openCursor()
        case .delete, .deleteForward: closeChosen()
        case .tab where shell.glance.isShown: (shell.stage as? StageView)?.focusGlance()
        case .tab, .backTab: shell.focusForView()
        default:
            switch event.characters {
            case " ": toggle()
            case "\u{1B}":
                if store.selection.isEmpty { shell.focusForView() } else { store.selection.clear() }
            default: super.keyDown(with: event)
            }
        }
    }

    /// - Parameter folds: Left and right in the sidebar close and open a group.
    private func move(by offset: Int, _ flags: NSEvent.ModifierFlags, folds: Bool?) {
        if offset == 0 {
            if let folds, let id = shell.chosenGroupAtCursor, store.tabs[group: id]?.isFolded == !folds {
                shell.toggleFold(id, from: .keyboard)
            }
            return
        }
        if flags.contains(.option) {
            let ids = shell.cursorTabs
            store.arrange(from: .keyboard) { $0.shift(ids, by: offset < 0 ? -1 : 1) }
            if let id = ids.first, let row = store.outline.row(of: id) { store.selection.point(at: row) }
            return
        }
        store.selection.moveCursor(by: offset, extending: flags.contains(.shift), in: store.outline, active: store.tabs.activeID)
        if let text = shell.cursorDescription { shell.announce(text) }
    }

    private func toggle() {
        guard let row = store.selection.cursor else { return }
        store.selection.toggle(row, in: store.outline, active: store.tabs.activeID)
        shell.announce(say("\(store.selection.ids.count) selected"))
    }

    private func closeChosen() {
        let rows = store.outline.rowIDs
        let index = store.selection.cursor.flatMap(rows.firstIndex)
        shell.closeTabs(shell.cursorTabs, from: .keyboard)
        // The keyboard stays in the list, on what took the place.
        let next = store.outline.rowIDs
        window?.makeFirstResponder(self)
        store.showsCursor = true
        if let index, !next.isEmpty { store.selection.point(at: next[min(index, next.count - 1)]) }
    }

    // MARK: Links

    private func address(_ info: any NSDraggingInfo) -> URL? {
        if let url = NSURL(from: info.draggingPasteboard) as URL?, url.scheme?.hasPrefix("http") == true { return url }
        guard let text = info.draggingPasteboard.string(forType: .string) else { return nil }
        if case .address(let url)? = AddressInput(text) { return url }
        return nil
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard address(sender) != nil else { return [] }
        store.isLinkOverList = true
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { store.isLinkOverList = false }
    override func draggingEnded(_ sender: any NSDraggingInfo) { store.isLinkOverList = false }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let url = address(sender) else { return false }
        store.open(url, activate: false, from: .pointer)
        return true
    }
}

extension ShellModel {
    /// What Delete and Option with an arrow are about: the selection, or the row of the arrow keys.
    var cursorTabs: [TabID] {
        if !store.selection.isEmpty { return store.inOrder(store.selection.ids) }
        return store.selection.cursor.map { store.outline.tabs(of: $0) } ?? []
    }

    var chosenGroupAtCursor: TabGroup.ID? {
        switch store.selection.cursor {
        case .group(let id): id
        case .unit(let id): store.tabs[id]?.groupID
        default: nil
        }
    }

    /// What VoiceOver says when the arrow keys reach a row.
    var cursorDescription: String? {
        switch store.selection.cursor {
        case .unit(let id):
            store.outline.tabs(of: .unit(id)).compactMap { store.tabs[$0]?.displayTitle }.joined(
                separator: say(", side by side with "))
                + (store.selection.ids.count > 1 ? ", " + say("\(store.selection.ids.count) selected") : "")
        case .group(let id):
            store.tabs[group: id].map {
                $0.isFolded ? say("Group \($0.displayName), folded") : say("Group \($0.displayName), open")
            }
        case .newTab: say("New Tab")
        case .earlier: say("Earlier")
        case nil: nil
        }
    }
}
