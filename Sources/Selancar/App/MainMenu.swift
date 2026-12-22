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
            command(.settings, "Settings…", in: menu)
            command(.setup, "Show Setup Again…", in: menu)
            menu.addItem(.separator())
            menu.addItem(withTitle: "Hide Selancar", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
            let others = menu.addItem(
                withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            others.keyEquivalentModifierMask = [.command, .option]
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit Selancar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        }
        add("File", to: main) { menu in
            for name in [BrowserCommand.newTab, .openAddress, .openCommands] { command(name, in: menu) }
            menu.addItem(.separator())
            for name in [BrowserCommand.closeTab, .closeOtherTabs, .reopenTab] { command(name, in: menu) }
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
            command(.copyAddress, in: menu)
        }
        add("View", to: main) { menu in
            for name in [BrowserCommand.toggleSidebar, .switchSidebarSide, .toggleTabLayout, .toggleTabSize] {
                command(name, in: menu)
            }
            menu.addItem(.separator())
            for name in [BrowserCommand.back, .forward, .reload] { command(name, in: menu) }
            menu.addItem(.separator())
            item("Slow Motion", "m", [.command, .option], in: menu) { $0.motion.isSlow.toggle() }
            menu.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
                .keyEquivalentModifierMask = [.command, .control]
        }
        if shell.ai.isOn(.chat) {
            add("Chat", to: main) { menu in
                for name in [BrowserCommand.toggleAssistant, .toggleFullChat, .newChat, .stopAnswer] { command(name, in: menu) }
                if shell.ai.isOn(.writing) {
                    menu.addItem(.separator())
                    for name in [BrowserCommand.explainSelection, .rewriteSelection] { command(name, in: menu) }
                }
                menu.addItem(.separator())
                let recent = NSMenu(title: "Recent Chats")
                recent.delegate = self
                menu.addItem(withTitle: "Recent Chats", action: nil, keyEquivalent: "").submenu = recent
            }
        }
        add("Tabs", to: main) { menu in
            for name in [BrowserCommand.nextTab, .previousTab, .focusTabs] { command(name, in: menu) }
            menu.addItem(.separator())
            for name in [BrowserCommand.togglePin, .toggleApp, .moveTabUp, .moveTabDown] { command(name, in: menu) }
            menu.addItem(.separator())
            for name in [BrowserCommand.groupTabs, .ungroupTabs, .nameGroup, .foldGroup] { command(name, in: menu) }
            menu.addItem(.separator())
            for number in 1...9 {
                item(number == 9 ? "Last Tab" : "Tab \(number)", "\(number)", in: menu) { $0.store.select(shortcut: number) }
            }
        }
        add("Split", to: main) { menu in
            for name in [BrowserCommand.splitView, .separatePages] { command(name, in: menu) }
            menu.addItem(.separator())
            for name in [BrowserCommand.movePageLeft, .movePageRight, .movePageUp, .movePageDown] { command(name, in: menu) }
            menu.addItem(.separator())
            for name in [BrowserCommand.widenPage, .narrowPage, .equalPages] { command(name, in: menu) }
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

    /// The keys are the ones the person chose.
    private func command(_ command: BrowserCommand, _ title: String? = nil, in menu: NSMenu) {
        let shortcut = shell.look.shortcuts[command]
        item(title ?? command.title, shortcut?.menuKey ?? "", shortcut?.menuModifiers ?? [], in: menu) {
            $0.perform(command, from: .keyboard)
        }
        .representedObject = command.rawValue
    }

    @objc private func choose(_ item: NSMenuItem) { actions.first { $0.item === item }?.run() }

    /// Runs a browser shortcut without going through the menu bar. The menu bar flashes its title for
    /// every shortcut and holds up the next frames by about 100 ms while it does.
    func handleShortcut(_ event: NSEvent) -> Bool {
        guard let shortcut = Shortcut(event: event) else { return false }
        if let command = shell.look.shortcuts.command(for: shortcut) {
            // What is turned off does not exist, and its keys belong to the page.
            if let feature = command.feature, !shell.ai.isOn(feature) { return false }
            shell.perform(command, from: .keyboard)
            return true
        }
        guard
            let action = actions.first(where: {
                $0.item.representedObject == nil && $0.item.keyEquivalent == shortcut.menuKey
                    && $0.item.keyEquivalentModifierMask == shortcut.menuModifiers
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

// MARK: - Keys

extension Shortcut {
    /// The keys without a character, as events and menus write them.
    private static let special: [String: Int] = [
        "left": NSLeftArrowFunctionKey, "right": NSRightArrowFunctionKey, "up": NSUpArrowFunctionKey,
        "down": NSDownArrowFunctionKey,
        "home": NSHomeFunctionKey, "end": NSEndFunctionKey, "pageup": NSPageUpFunctionKey, "pagedown": NSPageDownFunctionKey,
        "tab": 9, "return": 13, "space": 32, "delete": 127,
    ]

    init?(event: NSEvent) {
        guard var key = event.charactersIgnoringModifiers?.lowercased(), let first = key.unicodeScalars.first else { return nil }
        if key == "\u{19}" {
            // Shift and Tab arrives as its own character.
            key = "\t"
        } else if event.modifierFlags.contains(.shift), first.value > 32, first.value < 0xF700, !first.properties.isAlphabetic,
            let plain = event.characters(byApplyingModifiers: []), !plain.isEmpty
        {
            // Shift changes digits and signs. Shortcuts are written without that.
            key = plain
        }
        if let code = key.unicodeScalars.first?.value, let name = Self.special.first(where: { $0.value == Int(code) })?.key {
            key = name
        }
        guard key.count == 1 || Self.named[key] != nil else { return nil }
        var modifiers: Modifiers = []
        for (flag, modifier) in Self.flags where event.modifierFlags.contains(flag) { modifiers.insert(modifier) }
        self.init(key, modifiers)
    }

    private static let flags: [(NSEvent.ModifierFlags, Modifiers)] = [
        (.control, .control), (.option, .option), (.shift, .shift), (.command, .command),
    ]

    var menuKey: String { Self.special[key].flatMap(UnicodeScalar.init).map { String(Character($0)) } ?? key }

    var menuModifiers: NSEvent.ModifierFlags {
        Self.flags.reduce(into: NSEvent.ModifierFlags()) { if modifiers.contains($1.1) { $0.insert($1.0) } }
    }
}
