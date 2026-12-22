import AppKit
import SelancarCore
import SwiftUI

/// What is open in the window, and the commands that change it.
@Observable
final class ShellModel {
    let store: BrowserStore
    let motion: MotionSettings
    let bar = CommandBarModel()

    private(set) var isSidebarOpen = true
    private(set) var isAssistantOpen = false
    /// 0 is outside the window, 1 is open. Separate from the flag, because Reduce Motion fades the panel
    /// and does not move the page.
    private(set) var assistantProgress: CGFloat = 0
    var draft = ""

    @ObservationIgnored var openSettings: () -> Void = {}
    /// Moves the keyboard to the page.
    @ObservationIgnored var focusPage: () -> Void = {}
    /// Takes the keyboard away from whatever has it.
    @ObservationIgnored var releaseFocus: () -> Void = {}

    init(store: BrowserStore, motion: MotionSettings) {
        self.store = store
        self.motion = motion
    }

    // MARK: Sidebar and AI panel

    func toggleSidebar(from origin: ActionOrigin) {
        withAnimation(motion.move(.slide, from: origin)) { isSidebarOpen.toggle() }
    }

    func toggleAssistant(from origin: ActionOrigin) {
        let opens = !isAssistantOpen
        withAnimation(motion.move(.slide, from: origin)) { isAssistantOpen = opens }
        withAnimation(motion.morph(.slide, from: origin)) { assistantProgress = opens ? 1 : 0 }
        if !opens { focusPage() }
    }

    // MARK: Command bar

    func openBar(_ mode: CommandBarMode, from origin: ActionOrigin) {
        // The same shortcut again closes it, a different one changes what it is for.
        if bar.isOpen, bar.mode == mode { return closeBar(from: origin) }
        if !bar.isOpen { releaseFocus() }
        let address = store.activePage?.url?.absoluteString ?? ""
        withAnimation(origin == .keyboard ? nil : motion.move(.commandBar)) {
            bar.prepare(mode, text: mode == .address ? address : "")
            bar.isOpen = true
        }
        withAnimation(origin == .keyboard ? nil : motion.morph(.commandBar)) { bar.progress = 1 }
    }

    func closeBar(from origin: ActionOrigin) {
        guard bar.isOpen else { return }
        withAnimation(origin == .keyboard ? nil : motion.move(.commandBar)) { bar.isOpen = false }
        withAnimation(origin == .keyboard ? nil : motion.morph(.commandBar)) { bar.progress = 0 }
        focusPage()
    }

    var barItems: [CommandBarItem] {
        CommandBar.items(
            query: bar.query, mode: bar.mode,
            tabs: store.tabs.tabs.filter { $0.id != store.tabs.activeID },
            commands: BrowserCommand.allCases.filter { isAvailable($0) && !($0 == .newTab && bar.mode == .newTab) }
        )
    }

    func submitBar(from origin: ActionOrigin) {
        let items = barItems
        if let index = bar.selection, items.indices.contains(index) {
            run(items[index].action, from: origin)
        } else if let input = AddressInput(bar.text) {
            go(to: input.url, from: origin)
        }
    }

    func run(_ action: CommandBarItem.Action, from origin: ActionOrigin) {
        switch action {
        case .open(let url), .search(_, let url):
            go(to: url, from: origin)
        case .switchTo(let id):
            closeBar(from: origin)
            store.select(id, from: origin)
        case .run(let command):
            // A command that opens the bar again must not find it open.
            closeBar(from: origin)
            perform(command, from: origin)
        }
    }

    private func go(to url: URL, from origin: ActionOrigin) {
        if bar.mode != .newTab, let page = store.activePage {
            page.engine.load(url)
        } else {
            store.open(url, from: origin)
        }
        closeBar(from: origin)
    }

    // MARK: Commands

    func isAvailable(_ command: BrowserCommand) -> Bool {
        let page = store.activePage
        return switch command {
        case .closeTab, .togglePin, .reload: page != nil
        case .copyAddress: page?.url != nil
        case .back: page?.canGoBack ?? false
        case .forward: page?.canGoForward ?? false
        case .reopenTab: store.tabs.canReopen
        case .newTab, .toggleSidebar, .toggleAssistant, .settings: true
        }
    }

    func perform(_ command: BrowserCommand, from origin: ActionOrigin) {
        guard isAvailable(command) else { return }
        let page = store.activePage
        switch command {
        case .newTab: openBar(.newTab, from: origin)
        case .closeTab: if let id = store.tabs.activeID { store.close(id, from: origin) }
        case .reopenTab: store.reopen(from: origin)
        case .togglePin: if let tab = store.tabs.active { store.setPinned(!tab.isPinned, tab.id, from: origin) }
        case .back: page?.engine.goBack()
        case .forward: page?.engine.goForward()
        case .reload: page?.engine.reload()
        case .copyAddress:
            guard let url = page?.url else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
        case .toggleSidebar: toggleSidebar(from: origin)
        case .toggleAssistant: toggleAssistant(from: origin)
        case .settings: openSettings()
        }
    }
}

@Observable
final class CommandBarModel {
    fileprivate(set) var isOpen = false
    fileprivate(set) var progress: CGFloat = 0
    fileprivate(set) var mode = CommandBarMode.address
    private(set) var isEdited = false
    /// Nil until something is typed or chosen, so Return never picks a result nobody looked at.
    var selection: Int?
    var text = "" {
        didSet {
            guard text != oldValue else { return }
            isEdited = true
            selection = text.isEmpty && mode != .commands ? nil : 0
        }
    }

    var query: String { isEdited ? text : "" }

    fileprivate func prepare(_ mode: CommandBarMode, text: String) {
        self.mode = mode
        self.text = text
        isEdited = false
        selection = mode == .commands ? 0 : nil
    }

    func moveSelection(by offset: Int, count: Int) {
        guard count > 0 else { return }
        guard let selection else { return self.selection = offset > 0 ? 0 : count - 1 }
        self.selection = (selection + offset + count) % count
    }
}
