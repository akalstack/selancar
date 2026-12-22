import Foundation

public enum BrowserCommand: String, CaseIterable, Sendable {
    case newTab, closeTab, reopenTab, togglePin
    case back, forward, reload, copyAddress
    case toggleSidebar, settings, setup
    case toggleAssistant, toggleFullChat, newChat, stopAnswer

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
        case .settings: "Settings"
        case .setup: "Show Setup Again"
        case .toggleAssistant: "Open or Close AI Panel"
        case .toggleFullChat: "Switch Between Chat and Page"
        case .newChat: "New Chat"
        case .stopAnswer: "Stop AI"
        }
    }

    /// Its icon, from SF Symbols.
    public var symbol: String {
        switch self {
        case .newTab: "plus"
        case .closeTab: "xmark"
        case .reopenTab: "arrow.uturn.backward"
        case .togglePin: "pin"
        case .back: "chevron.left"
        case .forward: "chevron.right"
        case .reload: "arrow.clockwise"
        case .copyAddress: "link"
        case .toggleSidebar: "sidebar.left"
        case .settings: "gearshape"
        case .setup: "slider.horizontal.3"
        case .toggleAssistant: "sidebar.right"
        case .toggleFullChat: "arrow.left.arrow.right"
        case .newChat: "square.and.pencil"
        case .stopAnswer: "stop.circle"
        }
    }

    /// The AI it belongs to. With that turned off, the command does not exist.
    public var feature: AIFeature? {
        switch self {
        case .toggleAssistant, .toggleFullChat, .newChat, .stopAnswer: .chat
        default: nil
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
        case .settings: "⌘,"
        case .setup: nil
        case .toggleAssistant: "⌘E"
        case .toggleFullChat: "⇧⌘E"
        case .newChat: "⌥⌘N"
        case .stopAnswer: "⌘."
        }
    }
}

/// The ways to open the bar at the top. Cmd+T opens a new tab instead, with the input in its center.
public enum CommandBarMode: Equatable, Sendable {
    /// Cmd+L: change the current address.
    case address
    /// Cmd+Shift+P: commands come first.
    case commands
}

public struct CommandBarItem: Identifiable, Equatable, Sendable {
    public enum Action: Hashable, Sendable {
        case go(Destination)
        case switchTo(TabID)
        case openPage(URL)
        case run(BrowserCommand)
        case openChat(ChatID)
    }

    public var action: Action
    public var title: String
    public var detail: String
    public var id: Action { action }
}

/// A page that was opened before.
public struct RecentPage: Equatable, Sendable {
    public var url: URL
    public var title: String
    public var visits: Int

    public init(url: URL, title: String, visits: Int = 1) {
        self.url = url
        self.title = title
        self.visits = visits
    }
}

public enum CommandBar {
    public static let limit = 7

    /// What the bar and the new tab list below the input.
    ///
    /// Where Enter goes is shown inside the input, so it is not listed again. Only when commands come
    /// first do the destinations need rows of their own.
    /// - Parameters:
    ///   - query: What the person typed. Pass an empty string while the current address is still untouched.
    ///   - destinations: Where the typed text can go, from `EnterRouting`.
    ///   - tabs: Open tabs, without the active one, used last first.
    ///   - pages: Pages opened before, newest first.
    ///   - commands: Commands that can run right now.
    ///   - chats: Recent chats, newest first. Empty while AI chat is off.
    public static func items(
        query: String,
        mode: CommandBarMode,
        destinations: [Destination],
        tabs: [BrowserTab],
        pages: [RecentPage] = [],
        commands: [BrowserCommand],
        chats: [(id: ChatID, title: String)] = []
    ) -> [CommandBarItem] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)

        let tabItems = ranked(tabs, query: query) { [$0.title, $0.url?.siteName ?? ""] }.map { tab in
            CommandBarItem(
                action: .switchTo(tab.id),
                title: tab.title.isEmpty ? (tab.url?.siteName ?? "New Tab") : tab.title,
                detail: "Switch to tab"
            )
        }
        let commandItems = ranked(commands, query: query) { [$0.title] }.map {
            CommandBarItem(action: .run($0), title: $0.title, detail: $0.shortcut ?? "")
        }

        let chatItems = ranked(chats, query: query) { [$0.title] }.map {
            CommandBarItem(action: .openChat($0.id), title: $0.title, detail: "Chat")
        }

        // What an open tab shows is listed there, and where Return goes is shown in the input.
        let listed = Set(tabs.compactMap(\.url) + destinations.compactMap { if case .open(let url) = $0 { url } else { nil } })
        let known = pages.filter { !listed.contains($0.url) }
        let often = known.filter { $0.visits >= 3 }.sorted { $0.visits > $1.visits } + known.filter { $0.visits < 3 }
        let pageItems = ranked(often, query: query) { [$0.title, $0.url.shortAddress] }.map {
            CommandBarItem(
                action: .openPage($0.url), title: $0.title.isEmpty ? $0.url.shortAddress : $0.title, detail: $0.url.siteName)
        }

        let items: [CommandBarItem]
        switch mode {
        case .commands:
            let typed = destinations.map { CommandBarItem(action: .go($0), title: query, detail: $0.kind.title) }
            items = query.isEmpty ? commandItems : commandItems + tabItems + chatItems + typed
        case .address:
            // Places to go. A command is there once its name is typed.
            items =
                Array(tabItems.prefix(4)) + pageItems.prefix(3) + chatItems.prefix(2)
                + commandItems.prefix(query.isEmpty ? 0 : 2)
        }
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
