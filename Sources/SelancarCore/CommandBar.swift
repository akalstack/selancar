import Foundation

public enum BrowserCommand: String, CaseIterable, Sendable {
    case newTab, closeTab, reopenTab, togglePin
    case back, forward, reload, copyAddress
    case toggleSidebar, toggleAssistant, settings

    public var title: String {
        switch self {
        case .newTab: "New Tab"
        case .closeTab: "Close Tab"
        case .reopenTab: "Reopen Closed Tab"
        case .togglePin: "Pin or Unpin Tab"
        case .back: "Back"
        case .forward: "Forward"
        case .reload: "Reload Page"
        case .copyAddress: "Copy Address"
        case .toggleSidebar: "Show or Hide Sidebar"
        case .toggleAssistant: "Open or Close AI Panel"
        case .settings: "Settings"
        }
    }

    public var shortcut: String? {
        switch self {
        case .newTab: "⌘T"
        case .closeTab: "⌘W"
        case .reopenTab: "⇧⌘T"
        case .togglePin: "⇧⌘D"
        case .back: "⌘["
        case .forward: "⌘]"
        case .reload: "⌘R"
        case .copyAddress: "⇧⌘C"
        case .toggleSidebar: "⌘S"
        case .toggleAssistant: "⌘E"
        case .settings: "⌘,"
        }
    }
}

/// The three ways to open the one command bar.
public enum CommandBarMode: Equatable, Sendable {
    /// Cmd+L: change the current address.
    case address
    /// Cmd+T: the choice opens in a new tab.
    case newTab
    /// Cmd+Shift+P: commands come first.
    case commands
}

public struct CommandBarItem: Identifiable, Equatable, Sendable {
    public enum Action: Hashable, Sendable {
        case open(URL)
        case search(String, URL)
        case switchTo(TabID)
        case run(BrowserCommand)
    }

    public var action: Action
    public var title: String
    public var detail: String
    public var id: Action { action }
}

public enum CommandBar {
    public static let limit = 7

    /// - Parameters:
    ///   - query: What the person typed. Pass an empty string while the current address is still untouched.
    ///   - tabs: Open tabs, without the active one.
    ///   - commands: Commands that can run right now.
    public static func items(
        query: String,
        mode: CommandBarMode,
        tabs: [BrowserTab],
        commands: [BrowserCommand]
    ) -> [CommandBarItem] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)

        let tabItems = ranked(tabs, query: query) { [$0.title, $0.url?.siteName ?? ""] }.map { tab in
            CommandBarItem(
                action: .switchTo(tab.id),
                title: tab.title.isEmpty ? (tab.url?.siteName ?? "Untitled") : tab.title,
                detail: "Switch to tab"
            )
        }
        let commandItems = ranked(commands, query: query) { [$0.title] }.map {
            CommandBarItem(action: .run($0), title: $0.title, detail: $0.shortcut ?? "")
        }

        guard let input = AddressInput(query) else {
            let items = mode == .commands ? commandItems : Array(tabItems.prefix(4)) + commandItems.prefix(3)
            return Array(items.prefix(limit))
        }

        var typed: [CommandBarItem] = []
        if case .address(let url) = input {
            typed.append(CommandBarItem(action: .open(url), title: query, detail: "Open"))
        }
        typed.append(CommandBarItem(action: .search(query, AddressInput.searchURL(for: query)), title: query, detail: "Search"))

        let items =
            mode == .commands
            ? commandItems + tabItems + typed
                // Return always does what was typed, so results never steal it.
            : typed + tabItems.prefix(3) + commandItems.prefix(2)
        return Array(items.prefix(limit))
    }

    private static func ranked<T>(_ values: [T], query: String, text: (T) -> [String]) -> [T] {
        guard !query.isEmpty else { return values }
        return values.enumerated()
            .compactMap { index, value in
                text(value).compactMap { score($0, query) }.max().map { (index, $0, value) }
            }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
            .map(\.2)
    }

    /// 3 starts with the query, 2 a word starts with it, 1 contains it.
    static func score(_ text: String, _ query: String) -> Int? {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        guard let range = text.range(of: query, options: options) else { return nil }
        if range.lowerBound == text.startIndex { return 3 }
        let startsWord = text.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .contains { $0.range(of: query, options: options.union(.anchored)) != nil }
        return startsWord ? 2 : 1
    }
}
