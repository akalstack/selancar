import AppKit
import SelancarCore

/// The menu bar. Every browser shortcut is defined here once.
final class MainMenu: NSObject, NSMenuItemValidation, NSMenuDelegate {
    private let shell: ShellModel
    private var actions: [(item: NSMenuItem, run: () -> Void)] = []

    init(shell: ShellModel) { self.shell = shell }

    /// Made again when an AI switch changes, so nothing of what is off stays in the menus.
    func make() -> NSMenu {
        actions = []
        let main = NSMenu()
        add("Selancar", to: main) { menu in
            menu.addItem(
                withTitle: "About Selancar", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
            menu.addItem(.separator())
            command(.settings, "Settings…", ",", in: menu)
            command(.setup, "Show Setup Again…", "", in: menu)
            menu.addItem(.separator())
            menu.addItem(withTitle: "Hide Selancar", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
            let others = menu.addItem(
                withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            others.keyEquivalentModifierMask = [.command, .option]
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit Selancar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        }
        add("File", to: main) { menu in
            command(.newTab, "New Tab", "t", in: menu)
            item("Open Address…", "l", in: menu) { $0.openBar(.address, from: .keyboard) }
            item("Commands…", "p", [.command, .shift], in: menu) { $0.openBar(.commands, from: .keyboard) }
            menu.addItem(.separator())
            item("Close Tab", "w", in: menu) { shell in
                // With no tab left, the same shortcut closes the window.
                if shell.store.tabs.active == nil {
                    NSApp.keyWindow?.performClose(nil)
                } else {
                    shell.perform(.closeTab, from: .keyboard)
                }
            }
            command(.reopenTab, "Reopen Closed Tab", "t", [.command, .shift], in: menu)
        }
        add("Edit", to: main) { menu in
            menu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
            menu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
            menu.addItem(.separator())
            menu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
            menu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
            menu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
            menu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
            menu.addItem(.separator())
            command(.copyAddress, "Copy Address", "c", [.command, .shift], in: menu)
        }
        add("View", to: main) { menu in
            command(.toggleSidebar, "Show or Hide Sidebar", "s", in: menu)
            menu.addItem(.separator())
            command(.back, "Back", "[", in: menu)
            command(.forward, "Forward", "]", in: menu)
            command(.reload, "Reload Page", "r", in: menu)
            menu.addItem(.separator())
            item("Slow Motion", "m", [.command, .option], in: menu) { $0.motion.isSlow.toggle() }
            menu.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
                .keyEquivalentModifierMask = [.command, .control]
        }
        if shell.ai.isOn(.chat) {
            add("Chat", to: main) { menu in
                command(.toggleAssistant, "Open or Close AI Panel", "e", in: menu)
                command(.toggleFullChat, "Switch Between Chat and Page", "e", [.command, .shift], in: menu)
                command(.newChat, "New Chat", "n", [.command, .option], in: menu)
                command(.stopAnswer, "Stop AI", ".", in: menu)
                menu.addItem(.separator())
                let recent = NSMenu(title: "Recent Chats")
                recent.delegate = self
                menu.addItem(withTitle: "Recent Chats", action: nil, keyEquivalent: "").submenu = recent
            }
        }
        add("Tabs", to: main) { menu in
            command(.togglePin, "Pin or Unpin Tab", "d", [.command, .shift], in: menu)
            menu.addItem(.separator())
            item("Next Tab", "\t", [.control], in: menu) { $0.store.selectNeighbor(offset: 1) }
            item("Previous Tab", "\t", [.control, .shift], in: menu) { $0.store.selectNeighbor(offset: -1) }
            menu.addItem(.separator())
            for number in 1...9 {
                item(number == 9 ? "Last Tab" : "Tab \(number)", "\(number)", in: menu) { $0.store.select(shortcut: number) }
            }
        }
        add("Window", to: main) { menu in
            menu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
            menu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
            NSApp.windowsMenu = menu
        }
        return main
    }

    private func add(_ title: String, to main: NSMenu, _ fill: (NSMenu) -> Void) {
        let menu = NSMenu(title: title)
        fill(menu)
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        main.addItem(item)
    }

    @discardableResult
    private func item(
        _ title: String, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command, in menu: NSMenu,
        _ action: @escaping (ShellModel) -> Void
    ) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: #selector(choose(_:)), keyEquivalent: key)
        item.target = self
        item.keyEquivalentModifierMask = modifiers
        actions.append((item, { [shell] in action(shell) }))
        return item
    }

    private func command(
        _ command: BrowserCommand, _ title: String, _ key: String,
        _ modifiers: NSEvent.ModifierFlags = .command, in menu: NSMenu
    ) {
        item(title, key, modifiers, in: menu) { $0.perform(command, from: .keyboard) }.representedObject = command.rawValue
    }

    @objc private func choose(_ item: NSMenuItem) { actions.first { $0.item === item }?.run() }

    /// Runs a browser shortcut without going through the menu bar. The menu bar flashes its title for
    /// every shortcut and holds up the next frames by about 100 ms while it does.
    func handleShortcut(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        // Shift and Tab arrives as its own character.
        guard let key = event.charactersIgnoringModifiers?.lowercased().replacingOccurrences(of: "\u{19}", with: "\t"),
            !key.isEmpty
        else { return false }
        guard
            let action = actions.first(where: {
                $0.item.keyEquivalent == key && $0.item.keyEquivalentModifierMask == modifiers
            })
        else { return false }
        if validateMenuItem(action.item) { action.run() }
        return true
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        actions.removeAll { $0.item.menu === menu }
        menu.removeAllItems()
        let chats = shell.chats?.recentChats ?? []
        for chat in chats.prefix(20) { item(chat.title, "", in: menu) { $0.openChat(chat.id, from: .pointer) } }
        if chats.isEmpty { menu.addItem(withTitle: "None Yet", action: nil, keyEquivalent: "") }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let name = item.representedObject as? String, let command = BrowserCommand(rawValue: name) else {
            return !shell.isInSetup
        }
        return shell.isAvailable(command)
    }
}
