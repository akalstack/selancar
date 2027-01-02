import AppKit
import NuaCore

/// The menu bar. Every browser shortcut is defined here once.
final class MainMenu: NSObject, NSMenuItemValidation, NSMenuDelegate {
    /// The window in front.
    private var shell: ShellModel
    private let center: WindowCenter?
    private var actions: [(item: NSMenuItem, run: () -> Void)] = []

    init(shell: ShellModel) {
        self.shell = shell
        center = nil
    }

    /// Made once there is a window.
    init(center: WindowCenter) {
        self.center = center
        shell = center.front!
    }

    /// Follows the window in front, and what is turned on in it.
    func show() {
        if let front = center?.front { shell = front }
        NSApp.mainMenu = make()
    }

    /// Made again when an AI switch changes, so nothing of what is off stays in the menus.
    func make() -> NSMenu {
        actions = []
        let main = NSMenu()
        add("Nua", to: main) { menu in
            menu.addItem(
                withTitle: say("About Nua"), action: #selector(NSApplication.showAboutNua(_:)),
                keyEquivalent: "")
            if shell.isAvailable(.checkUpdates) { command(.checkUpdates, in: menu) }
            menu.addItem(.separator())
            command(.settings, say("Settings…"), in: menu)
            command(.setup, say("Show Setup Again…"), in: menu)
            command(.importData, in: menu)
            command(.clearData, in: menu)
            menu.addItem(.separator())
            menu.addItem(withTitle: say("Hide Nua"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
            let others = menu.addItem(
                withTitle: say("Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            others.keyEquivalentModifierMask = [.command, .option]
            menu.addItem(.separator())
            item(say("Quit Nua"), "q", in: menu) { [weak center] _ in
                if let center { center.quit() } else { NSApp.terminate(nil) }
            }
            // With the Option key, as in other apps that go on in the menu bar.
            if let center {
                let completely = item(say("Quit Completely"), "q", [.command, .option], in: menu) { _ in center.background.end() }
                completely.isAlternate = true
            }
        }
        add(say("File"), to: main) { menu in
            for name in [BrowserCommand.newTab, .newWindow, .newPrivateWindow] { command(name, in: menu) }
            if let center, center.hasSeveralProfiles {
                let profiles = NSMenu(title: say("Profiles"))
                for (index, profile) in center.profiles.all.enumerated() {
                    let entry =
                        BrowserCommand.profiles.indices.contains(index)
                        ? command(BrowserCommand.profiles[index], in: profiles)
                        : item(profile.displayName, "", in: profiles) { $0.windows?.show(profile.id, from: .pointer) }
                    entry.title = profile.displayName
                    entry.state = !shell.space.isPrivate && profile.id == shell.space.profile.id ? .on : .off
                }
                menu.addItem(withTitle: say("Switch Profile"), action: nil, keyEquivalent: "").submenu = profiles
            }
            menu.addItem(.separator())
            for name in [BrowserCommand.openAddress, .openCommands] { command(name, in: menu) }
            menu.addItem(.separator())
            for name in [BrowserCommand.closeTab, .closeOtherTabs, .clearTabs, .clearEarlier, .reopenTab, .closeWindow] {
                command(name, in: menu)
            }
            menu.addItem(.separator())
            command(.installApp, in: menu)
            command(.sharePage, in: menu)
            command(.takePicture, in: menu)
            command(.printPage, in: menu)
        }
        add(say("Edit"), to: main) { menu in
            menu.addItem(withTitle: say("Undo"), action: Selector(("undo:")), keyEquivalent: "z")
            menu.addItem(withTitle: say("Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
            menu.addItem(.separator())
            menu.addItem(withTitle: say("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
            menu.addItem(withTitle: say("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
            menu.addItem(withTitle: say("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
            menu.addItem(withTitle: say("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
            menu.addItem(.separator())
            command(.copyAddress, in: menu)
            command(.makeQuickLink, in: menu)
            command(.recordMacro, in: menu)
            menu.addItem(.separator())
            for name in [BrowserCommand.find, .findNext, .findPrevious] { command(name, in: menu) }
        }
        add(say("View"), to: main) { menu in
            for name in [
                BrowserCommand.readerView, .readAloud, .translatePage, .floatVideo, .airPlay, .cast, .liveCaptions,
                .toggleSidebar,
                .switchSidebarSide, .widenSidebar,
                .narrowSidebar,
                .toggleTabLayout,
                .toggleTabSize,
            ] {
                command(name, in: menu)
            }
            menu.addItem(.separator())
            for name in [BrowserCommand.back, .forward, .reload, .pageProblems] { command(name, in: menu) }
            menu.addItem(.separator())
            for name in [BrowserCommand.zoomIn, .zoomOut, .actualSize] { command(name, in: menu) }
            menu.addItem(.separator())
            for name in [BrowserCommand.developerTools, .openConsole, .chooseElement, .pageSource] { command(name, in: menu) }
            let places = NSMenu(title: say("Place of the Developer Tools"))
            for name in [BrowserCommand.toolsRight, .toolsBottom, .toolsLeft, .toolsWindow] { command(name, in: places) }
            menu.addItem(withTitle: places.title, action: nil, keyEquivalent: "").submenu = places
            menu.addItem(.separator())
            command(.customize, in: menu)
            command(.standardLook, in: menu)
            command(.toggleFullScreen, in: menu)
        }
        add(say("Library"), to: main) { menu in
            command(.toggleBookmark, in: menu)
            menu.addItem(.separator())
            for name in [BrowserCommand.showBookmarks, .showHistory, .showDownloads] { command(name, in: menu) }
            command(.showGallery, in: menu)
            // Those that only run a macro. The others are in the menu of the chat.
            if !shell.ai.isOn(.chat), shell.hasRoutines {
                for name in [BrowserCommand.showRoutines, .newRoutine] { command(name, in: menu) }
            }
            menu.addItem(.separator())
            command(.showSite, in: menu)
            command(.clearSiteData, say("Clear Data of This Site…"), in: menu)
        }
        if shell.ai.isOn(.chat) {
            add(say("Chat"), to: main) { menu in
                for name in [BrowserCommand.toggleAssistant, .showTasks, .toggleFullChat, .newChat, .stopAnswer] {
                    command(name, in: menu)
                }
                if shell.ai.isOn(.writing) {
                    menu.addItem(.separator())
                    for name in [BrowserCommand.explainSelection, .rewriteSelection] { command(name, in: menu) }
                }
                if shell.hasRoutines {
                    menu.addItem(.separator())
                    for name in [BrowserCommand.showRoutines, .newRoutine, .routineFromChat] { command(name, in: menu) }
                }
                if shell.skills != nil {
                    menu.addItem(.separator())
                    for name in [BrowserCommand.showSkills, .newSkill, .skillFromChat] { command(name, in: menu) }
                }
                menu.addItem(.separator())
                let recent = NSMenu(title: say("Recent Chats"))
                recent.delegate = self
                menu.addItem(withTitle: say("Recent Chats"), action: nil, keyEquivalent: "").submenu = recent
            }
        }
        add(say("Tabs"), to: main) { menu in
            for name in [BrowserCommand.nextTab, .previousTab, .focusTabs, .foldTabs] { command(name, in: menu) }
            menu.addItem(.separator())
            for name in [BrowserCommand.togglePin, .backToPin, .pinThisPage, .removePin, .moveTabUp, .moveTabDown] {
                command(name, in: menu)
            }
            menu.addItem(.separator())
            for name in [BrowserCommand.groupTabs, .ungroupTabs, .nameGroup, .foldGroup] { command(name, in: menu) }
            if shell.ai.isOn(.tidy) { command(.tidyTabs, in: menu) }
            menu.addItem(.separator())
            command(.moveToNewWindow, in: menu)
            menu.addItem(.separator())
            for name in [BrowserCommand.sleepTab, .sleepOtherTabs] { command(name, in: menu) }
            menu.addItem(.separator())
            for number in 1...9 {
                item(number == 9 ? say("Last Tab") : say("Tab \(number)"), "\(number)", in: menu) {
                    $0.store.select(shortcut: number)
                }
            }
        }
        add(say("Split"), to: main) { menu in
            command(.splitView, in: menu)
            if shell.ai.isOn(.chat) { command(.openBesideMyPage, in: menu) }
            command(.separatePages, in: menu)
            menu.addItem(.separator())
            for name in [BrowserCommand.movePageLeft, .movePageRight, .movePageUp, .movePageDown] { command(name, in: menu) }
            menu.addItem(.separator())
            for name in [BrowserCommand.widenPage, .narrowPage, .equalPages] { command(name, in: menu) }
            menu.addItem(.separator())
            for name in [BrowserCommand.foldPage, .unfoldPages] { command(name, in: menu) }
        }
        add(say("Window"), to: main) { menu in
            menu.addItem(withTitle: say("Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
            menu.addItem(withTitle: say("Zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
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
    @discardableResult
    private func command(_ command: BrowserCommand, _ title: String? = nil, in menu: NSMenu) -> NSMenuItem {
        let shortcut = shell.look.shortcuts[command]
        let item = item(title ?? command.title, shortcut?.menuKey ?? "", shortcut?.menuModifiers ?? [], in: menu) {
            $0.perform(command, from: .keyboard)
        }
        item.representedObject = command.rawValue
        return item
    }

    @objc private func choose(_ item: NSMenuItem) {
        // With Settings or the library in front, closing means that window and not a tab behind it.
        let closing = [BrowserCommand.closeTab.rawValue, BrowserCommand.closeWindow.rawValue]
        if let window = NSApp.keyWindow, !(window is BrowserWindow), closing.contains(item.representedObject as? String ?? "") {
            return window.performClose(nil)
        }
        actions.first { $0.item === item }?.run()
    }

    /// Runs a browser shortcut without going through the menu bar. The menu bar flashes its title for
    /// every shortcut and holds up the next frames by about 100 ms while it does.
    func handleShortcut(_ event: NSEvent) -> Bool {
        guard var shortcut = Shortcut(event: event) else { return false }
        // Whoever presses Command and "+" holds Shift on many keyboards. Others, and the number pad, have a key for it.
        let isPlus = [Shortcut("=", [.shift, .command]), Shortcut("+"), Shortcut("+", [.shift, .command])].contains(shortcut)
        if isPlus, shell.look.shortcuts.command(for: shortcut) == nil {
            shortcut = Shortcut("=")
        }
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
        if chats.isEmpty { menu.addItem(withTitle: say("None Yet"), action: nil, keyEquivalent: "") }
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

extension ShellModel {
    /// Shift-Command-D moves the developer tools, and Command-F searches in them, but only while the keyboard is there.
    func isForTools(_ event: NSEvent, at place: NSResponder?) -> Bool {
        guard event.type == .keyDown, let place = place as? NSView, let keys = Shortcut(event: event),
            Shortcut.ofDeveloperTools.contains(keys)
        else { return false }
        return store.models.values.contains { model in
            model.page?.engine.tools.map { place.isDescendant(of: $0) } ?? false
        }
    }
}
