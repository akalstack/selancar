import CoreGraphics

public enum TabLayout: String, CaseIterable, Sendable, Identifiable {
    case vertical, horizontal
    public var id: Self { self }
}

public enum SidebarSide: String, CaseIterable, Sendable, Identifiable {
    case left, right
    public var id: Self { self }
    public var title: String {
        switch self {
        case .left: say("Left", meaning: "side")
        case .right: say("Right", meaning: "side")
        }
    }
}

/// Where the parts of the window rest. Pure geometry: animation happens between two of these.
public struct ShellLayout: Equatable, Sendable {
    /// From the top of the window to the page while the tabs are in the sidebar. The toolbar is the upper part of the sheet
    /// the page lies on.
    static let toolbarHeight: CGFloat = 46
    /// The middle of the window buttons, as macOS places them, and of everything beside them.
    private static let sidebarRowMiddle: CGFloat = 26
    /// The row of tabs on top. Everything below it is as with tabs in the sidebar, only lower.
    public static let tabRow: CGFloat = 40
    /// The open tab covers the edge of the sheet below it, so there is no line between them.
    public static let tabOverlap: CGFloat = 1
    /// Behind the last tab the window can always be taken and moved.
    public static let freeTabRow: CGFloat = 60
    /// Where the tabs in the sidebar begin.
    public static let sidebarTop: CGFloat = 50
    public static let addressHeight: CGFloat = 30
    public static let sidebarWidth: CGFloat = 240
    public static let sidebarWidths: ClosedRange<CGFloat> = 180...400
    public static let assistantWidth: CGFloat = 348
    public static let assistantWidths: ClosedRange<CGFloat> = 300...720
    /// A page narrower than this is no use beside the panel, so the panel lies over it.
    private static let smallestPage: CGFloat = 360
    /// The ground that is seen around each sheet and between two of them.
    public static let margin: CGFloat = 6
    /// What can be seen of a toolbar button. A click counts a little around it, up to the next button.
    public static let button: CGFloat = 28
    public static let buttonReach = Corner.gap / 2
    /// Room for the window buttons, also with the wider mark macOS puts around them while the window is recorded.
    public static let windowButtons: CGFloat = 92
    /// Between the sidebar's edge and its tabs.
    public static let tabInset: CGFloat = 6
    /// The one input with a single line in it: the text, and a row with its buttons. The same in the center, below a chat
    /// and in the panel.
    public static let inputHeight: CGFloat = 96
    /// The logo of a new tab, and the space between it and the input.
    public static let startLogo: CGFloat = 84
    public static let startGap: CGFloat = 32
    /// How much of the room that is left lies above the two.
    static let startRise: CGFloat = 0.31
    /// Without AI there is only one button, beside the text.
    public static let plainInputHeight: CGFloat = 56
    /// A chat's title and buttons, as high as a button with its gaps.
    public static let chatHeader: CGFloat = button + Corner.edge * 2
    /// The same above the full chat, which is as large as a page: its button has the wider gap to both edges.
    public static let fullChatHeader: CGFloat = button + Corner.pageGap * 2
    private static let smallestAddressBar: CGFloat = 64
    /// The last of several pages keeps its address, its menu and its cross beside the extensions.
    private static let smallestLastBar: CGFloat = 204
    /// Where a name and the start of a path can still be read.
    private static let easyAddressBar: CGFloat = 360
    /// From one extension to the next.
    private static let extensionStep = button + Corner.gap

    public var window: CGSize
    public var tabs: TabLayout
    /// Beside the page. Closed, it can still slide out over it.
    public var isSidebarOpen: Bool
    /// The hidden sidebar lies over the page for a moment, and nothing makes room for it.
    public var isSidebarPeeking: Bool
    public var side: SidebarSide
    /// With the margins on both of its sides.
    public var sidebarWidth: CGFloat
    public var tabSize: TabSize
    /// How many buttons there are before the address bar, and whether the one for the sidebar is shown.
    public var toolbarButtons: Int
    public var hasSidebarButton: Bool
    public var isAssistantOpen: Bool
    /// The list of all tasks, in the same place as the panel. It opens beside a new tab and a full chat too.
    public var isListOpen: Bool
    /// How wide the person made the panel.
    public var assistantWidth: CGFloat
    /// The closed AI button says what the tasks are doing, and is wider for some of it.
    public var signWidth: CGFloat
    /// False when AI chat is off. The space of its button goes to the address bar.
    public var hasAssistant: Bool
    public var view: TabPlace.View
    public var hasPage: Bool
    /// The window buttons are away, and what is beside them takes their place.
    public var isFullScreen: Bool
    public var extensionCount: Int
    /// The page of an extension is in the panel, instead of AI.
    public var isExtensionOpen: Bool
    /// Several pages: smaller cards in the sheet instead of one page that fills it.
    public var hasCards = false
    /// Pages side by side. The toolbar divides into a bar for each of them.
    public var split: SplitLayout?
    /// The one the keyboard, the menus and AI follow.
    public var activePane: TabID?
    /// The buttons of a page that the person has in the toolbar.
    public var paneButtons: [ToolbarButton] = []
    /// How wide the last buttons of a small window are.
    public var tailWidth: CGFloat = 0
    /// The editor of the looks is open. It belongs to a new tab.
    public var isCustomizing = false
    /// The letters of the profiles stand at the bottom of the sidebar.
    public var hasProfileRow: Bool
    public static let profileRowHeight: CGFloat = 40
    /// What the closed player takes at the bottom of the sidebar. The list of tabs ends above it.
    public var playerHeight: CGFloat = 0
    /// Something plays, and there is no sidebar to say it.
    public var hasMediaButton = false
    /// Downloads and an update, as long as there is something to show. They stand beside AI, away from back and forward.
    public var endButtons = 0
    /// With tabs on top: the letter of the profile, or the sign of a private window, before the first tab.
    public var tabBadgeWidth: CGFloat = 0
    /// One line of the closed player.
    public static let playerRow: CGFloat = 52
    public static let playerWidth: CGFloat = 300

    public init(
        window: CGSize, tabs: TabLayout = .vertical, isSidebarOpen: Bool, isSidebarPeeking: Bool = false,
        side: SidebarSide = .left, sidebarWidth: CGFloat = Self.sidebarWidth, tabSize: TabSize = .comfortable,
        toolbarButtons: Int = 3, hasSidebarButton: Bool = true, isAssistantOpen: Bool, isListOpen: Bool = false,
        assistantWidth: CGFloat = Self.assistantWidth, signWidth: CGFloat = Self.button, hasAssistant: Bool = true,
        view: TabPlace.View = .page, hasPage: Bool = true, isFullScreen: Bool = false,
        extensionCount: Int = 0, isExtensionOpen: Bool = false, hasProfileRow: Bool = false
    ) {
        self.window = window
        self.tabs = tabs
        self.isSidebarOpen = isSidebarOpen && tabs == .vertical
        self.isSidebarPeeking = isSidebarPeeking && !isSidebarOpen && tabs == .vertical
        self.side = side
        // The page keeps most of a small window.
        let widest = max(Self.sidebarWidths.lowerBound, min(Self.sidebarWidths.upperBound, window.width * 0.4))
        self.sidebarWidth = min(max(sidebarWidth, Self.sidebarWidths.lowerBound), widest)
        self.tabSize = tabSize
        self.toolbarButtons = toolbarButtons
        self.hasSidebarButton = hasSidebarButton && tabs == .vertical
        // One place for all of them, so there are never two panels.
        let isExtensionOpen = isExtensionOpen && view == .page && hasPage
        self.isExtensionOpen = isExtensionOpen
        self.isAssistantOpen = (isAssistantOpen || isListOpen) && hasAssistant && view == .page && !isExtensionOpen
        self.isListOpen = isListOpen && hasAssistant && !isExtensionOpen
        self.assistantWidth = min(max(assistantWidth, Self.assistantWidths.lowerBound), Self.assistantWidths.upperBound)
        self.signWidth = signWidth
        self.hasAssistant = hasAssistant
        self.view = view
        self.hasPage = hasPage
        self.isFullScreen = isFullScreen
        self.extensionCount = extensionCount
        self.hasProfileRow = hasProfileRow && tabs == .vertical
    }

    /// How much lower everything is that belongs to the page, below the row of tabs.
    private var step: CGFloat { tabs == .vertical ? 0 : Self.tabRow - Self.margin }
    /// Where the sheet, the panel and the editor begin.
    var top: CGFloat { Self.margin + step }
    /// Where the toolbar ends and the page begins.
    public var toolbarBottom: CGFloat { Self.toolbarHeight + step }
    /// The part of the sheet above the page.
    public var toolbarOfSheet: CGFloat { toolbarBottom - top }
    /// The middle of the toolbar.
    public var rowMiddle: CGFloat { Self.sidebarRowMiddle + step }
    private var buttonTop: CGFloat { rowMiddle - Self.button / 2 }
    private static let beside: CGFloat = 8
    private var afterWindowButtons: CGFloat { isFullScreen ? Self.margin + Corner.edge : Self.windowButtons }
    private var left: CGFloat { isSidebarOpen && side == .left ? sidebarWidth : Self.margin }
    /// Something is in the panel: a chat, the list or an extension.
    public var hasPanel: Bool { isAssistantOpen || isListOpen || isExtensionOpen }
    /// In a narrow window the panel lies over the page, and nothing makes room for it.
    public var isPanelFloating: Bool { hasPanel && besidePanel < Self.smallestPage }
    private var isPanelBeside: Bool { hasPanel && !isPanelFloating }
    /// What is left for the page.
    private var besidePanel: CGFloat { assistantPanel.minX - Self.margin - left }
    private var right: CGFloat { isEditorBeside ? end - Self.editorWidth - Self.margin : end }
    /// Before anything makes room for the editor.
    private var end: CGFloat { window.width - (isSidebarOpen && side == .right ? sidebarWidth : Self.margin) }

    // MARK: Editor

    private static let editorWidth: CGFloat = 320
    /// The new tab shows every change, so it makes room. In a narrow window the editor lies over it.
    public var isEditorBeside: Bool {
        isCustomizing && view == .start && end - left - Self.editorWidth - Self.margin >= Self.smallestPage
    }

    /// Where the editor of the looks is while it is open.
    public var editor: CGRect {
        let gap = isEditorBeside ? 0 : Self.margin
        let top = isEditorBeside ? self.top : card.minY + gap
        return CGRect(
            x: end - Self.editorWidth - gap, y: top, width: Self.editorWidth,
            height: max(0, window.height - Self.margin - gap - top))
    }

    // MARK: Tabs

    public var isSidebarShown: Bool { isSidebarOpen || isSidebarPeeking }

    /// The floating panel behind the tabs and the window buttons. Hidden, it waits right outside the window, so it travels
    /// exactly as far as the sheet beside it and the gap between them never gets wider.
    public var sidebar: CGRect {
        let x: CGFloat =
            switch side {
            case .left: isSidebarShown ? Self.margin : Self.margin * 2 - sidebarWidth
            case .right: isSidebarShown ? window.width - sidebarWidth + Self.margin : window.width
            }
        return CGRect(
            x: x, y: Self.margin, width: sidebarWidth - Self.margin * 2, height: max(0, window.height - Self.margin * 2))
    }

    /// Reaching this strip brings out a hidden sidebar. Not beside the toolbar, where the window is moved.
    public var peekStrip: CGRect {
        CGRect(
            x: side == .left ? 0 : window.width - 4, y: Self.toolbarHeight, width: 4,
            height: max(0, window.height - Self.toolbarHeight))
    }

    /// While the pointer is in here, the sidebar stays out. A little wider than it is, so nobody loses it by accident.
    public var peekArea: CGRect {
        let reach: CGFloat = 16
        let shown = CGRect(
            x: side == .left ? 0 : window.width - sidebarWidth - reach + Self.margin, y: 0,
            width: sidebarWidth + reach - Self.margin,
            height: window.height)
        return shown
    }

    /// The empty space between the sidebar and what is beside it, as high as that is.
    public var sidebarGap: CGRect {
        CGRect(
            x: side == .left ? sidebar.maxX : sidebar.minX - Self.margin, y: sidebar.minY, width: Self.margin,
            height: sidebar.height)
    }

    /// The edge of the sidebar that changes its width: the gap, and a little of both sides so it is easy to hit.
    public var sidebarEdge: CGRect { sidebarGap.insetBy(dx: -1, dy: 0) }

    /// How wide the sidebar is when its edge is dragged to `x`.
    public func sidebarWidth(draggedTo x: CGFloat) -> CGFloat {
        let width = side == .left ? x + Self.margin : window.width - x + Self.margin
        return min(max(width, Self.sidebarWidths.lowerBound), Self.sidebarWidths.upperBound)
    }

    /// Where the tab list is, in front of the sidebar or in the bar above the page.
    /// - Parameter contentWidth: How wide all tabs are. Empty space after them still moves the window.
    public func tabArea(contentWidth: CGFloat) -> CGRect {
        switch tabs {
        case .vertical:
            let top = Self.sidebarTop
            return CGRect(
                x: sidebar.minX + Self.tabInset, y: top, width: sidebar.width - Self.tabInset * 2,
                height: max(
                    0,
                    sidebar.maxY - top - (hasProfileRow ? Self.profileRowHeight : 0)
                        - (playerHeight > 0 ? playerHeight + playerEdge : 0)))
        case .horizontal:
            var bar = tabBar
            bar.size.width = min(contentWidth, bar.width)
            return bar
        }
    }

    /// The row of profiles has space of its own above it.
    private var playerEdge: CGFloat { hasProfileRow ? 0 : Self.tabInset }

    /// Where the player may be: at the bottom of the sidebar, and open upward over the tabs. It leaves together with it.
    public var playerInSidebar: CGRect {
        let top = Self.sidebarTop
        return CGRect(
            x: sidebar.minX + Self.tabInset, y: top, width: sidebar.width - Self.tabInset * 2,
            height: max(0, sidebar.maxY - top - (hasProfileRow ? Self.profileRowHeight : 0) - playerEdge))
    }

    /// Or it hangs below its button, when there is no sidebar.
    public var playerBelowButton: CGRect {
        let width = min(Self.playerWidth, window.width - Self.margin * 2), top = mediaButton.maxY + Self.margin
        return CGRect(
            x: min(max(mediaButton.maxX - width, Self.margin), window.width - Self.margin - width), y: top, width: width,
            height: max(0, window.height - top - Self.margin))
    }

    /// Below the tabs, as wide as the sidebar. The list of tabs ends above it.
    public var profileRow: CGRect {
        CGRect(
            x: sidebar.minX, y: sidebar.maxY - Self.profileRowHeight, width: sidebar.width, height: Self.profileRowHeight)
    }

    /// Before the tabs on top, because they belong to it.
    public var tabBadge: CGRect {
        CGRect(
            x: isFullScreen ? Self.margin + Corner.edge : Self.windowButtons, y: (Self.tabRow - Self.button) / 2,
            width: tabBadgeWidth, height: Self.button)
    }

    /// The row of the tabs on top. It has the whole width of the window, so none of them moves when the panel opens.
    public var tabBar: CGRect {
        // The open tab begins where the corner of the sheet ends.
        let first =
            if tabBadgeWidth > 0 { tabBadge.maxX + Self.beside } else {
                isFullScreen ? Self.margin + Corner.sheet + HorizontalTabArrangement.flare : Self.windowButtons
            }
        let x = first - HorizontalTabArrangement.inset
        return CGRect(
            x: x, y: 0, width: max(0, window.width - Self.margin - Self.freeTabRow - x),
            height: Self.tabRow + Self.tabOverlap)
    }

    /// How the open tab stands on the sheet. The row is as wide as the window, and the sheet ends where the panel begins.
    public struct TabFoot: Equatable, Sendable {
        /// The panel is below it and not the sheet, so nothing can join.
        public var isFree = false
        /// Where the sheet below it ends, from the left of the window.
        public var end: CGFloat = .infinity
        /// The tab stands on the round corner of the sheet, which is square then.
        public var coversCorner = false
        public init() {}
    }

    /// - Parameter tab: Its place in the window.
    public func foot(ofTab tab: CGRect) -> TabFoot {
        var foot = TabFoot()
        let end = isPanelFloating ? assistantPanel.minX : sheet.maxX, flare = HorizontalTabArrangement.flare
        if isPanelFloating {
            foot.isFree = tab.maxX + flare > end
        } else {
            // Less than its icon on the sheet would be a thin stalk.
            foot.isFree = tab.maxX > end && end - tab.minX < 44
            foot.end = end
            foot.coversCorner = !foot.isFree && tab.maxX + flare > end - Corner.sheet
        }
        return foot
    }

    // MARK: Page

    /// What the toolbar and the page lie on. With tabs on top the open one grows out of it.
    public var sheet: CGRect {
        let row = isPanelBeside && view == .page ? pageArea : card
        return CGRect(x: row.minX, y: top, width: row.width, height: max(0, window.height - top - Self.margin))
    }

    /// Around pages side by side, of the sheet they lie on: half of the gap between two of them.
    static let cardInset = SplitLayout.gap / 2
    private var cardInset: CGFloat { hasCards && view == .page && hasPage ? Self.cardInset : 0 }

    /// Everything below the toolbar and beside the sidebar.
    public var card: CGRect {
        CGRect(
            x: left,
            y: toolbarBottom,
            width: max(0, isPanelBeside && view != .page ? besidePanel : right - left),
            height: max(0, window.height - toolbarBottom - Self.margin)
        )
    }

    public var page: CGRect {
        var page = pageArea
        page.origin.x += cardInset
        page.size.width = max(0, page.width - cardInset * 2)
        page.size.height = max(0, page.height - cardInset)
        return page
    }

    private var pageArea: CGRect {
        var page = card
        if view == .page, isPanelBeside {
            page.size.width = max(0, besidePanel)
        } else if view == .chat, hasPage {
            // Beside the chat and out of sight, so its edge and the chat's edge move together.
            page.origin.x -= Self.margin
            page.size.width = 0
        }
        return page
    }

    /// The size the page is laid out for. It is ready before the page slides in.
    public var pageRest: CGSize {
        guard view == .chat, hasPage else { return page.size }
        return CGSize(width: besidePanel < Self.smallestPage ? max(0, right - left) : besidePanel, height: card.height)
    }

    // MARK: Toolbar

    public var sidebarButton: CGRect {
        CGRect(x: afterWindowButtons, y: buttonTop, width: Self.button, height: Self.button)
    }

    /// The buttons the person chose, such as back, forward and reload.
    public var navigation: CGRect {
        let x: CGFloat =
            if isSidebarOpen && side == .left || tabs == .horizontal { left + Corner.edge } else {
                hasSidebarButton ? sidebarButton.maxX + Corner.gap : sidebarButton.minX
            }
        let count = CGFloat(toolbarButtons)
        return CGRect(x: x, y: buttonTop, width: max(0, Self.button * count + Corner.gap * (count - 1)), height: Self.button)
    }

    /// In the corner of the side panel, also while the panel is closed: the same spot opens and closes it.
    public var assistantButton: CGRect {
        var button = Corner.topRight(of: assistantPanel, size: Self.button)
        guard !hasPanel else { return button }
        button.origin.x -= signWidth - button.width
        button.size.width = signWidth
        return button
    }

    private var endBesideAssistant: CGFloat {
        if isPanelBeside || !hasAssistant { return edge }
        return assistantButton.minX - Corner.gap
    }

    /// Beside the AI button. It opens the player.
    public var mediaButton: CGRect {
        CGRect(x: endBesideAssistant - Self.button, y: buttonTop, width: Self.button, height: Self.button)
    }

    /// Before the one for what plays.
    public var keptButtons: CGRect {
        guard endButtons > 0 else { return .zero }
        let right = hasMediaButton ? mediaButton.minX - Corner.gap : endBesideAssistant
        let width = Self.button * CGFloat(endButtons) + Corner.gap * CGFloat(endButtons - 1)
        return CGRect(x: right - width, y: buttonTop, width: width, height: Self.button)
    }

    /// Of the row above the page.
    var edge: CGFloat { (isPanelBeside ? right - assistantPanel.width - Self.margin : right) - Corner.edge }

    /// Only in a small window for a link: what stands at the end of its toolbar.
    public var tail: CGRect { CGRect(x: edge - tailWidth, y: buttonTop, width: tailWidth, height: Self.button) }

    /// Where the parts between the page and the buttons at the end stop.
    private var toolbarEnd: CGFloat {
        if tailWidth > 0 { return tail.minX - 8 }
        if endButtons > 0 || hasMediaButton {
            return (endButtons > 0 ? keptButtons : mediaButton).minX - Self.beside
        }
        // Under a panel that floats nothing moves.
        return isPanelBeside || !hasAssistant ? edge : assistantButton.minX - 8
    }

    /// The address comes first. Extensions that do not fit beside it are left out.
    public var visibleExtensions: Int {
        guard view == .page else { return 0 }
        if let last = split?.columnFrames(in: page).last {
            return min(extensionCount, max(0, Int((toolbarEnd - last.minX - 8 - Self.smallestLastBar) / Self.extensionStep)))
        }
        let room = toolbarEnd - navigation.maxX - 16 - Self.smallestAddressBar
        return min(extensionCount, max(0, Int(room / Self.extensionStep)))
    }

    public var extensionButtons: CGRect {
        let width = max(0, Self.extensionStep * CGFloat(visibleExtensions) - Corner.gap)
        return CGRect(x: toolbarEnd - width, y: buttonTop, width: width, height: Self.button)
    }

    public func extensionButton(at index: Int) -> CGRect {
        CGRect(
            x: extensionButtons.minX + Self.extensionStep * CGFloat(index), y: buttonTop, width: Self.button, height: Self.button)
    }

    /// Where the first thing of the window stands in the toolbar, and where the last one ends. Nil for none.
    var windowItems: (start: CGFloat?, end: CGFloat?) {
        let hasWindowButtons = tabs == .vertical && !(isSidebarOpen && side == .left)
        return (
            hasWindowButtons || toolbarButtons > 0 ? left + Corner.edge : nil,
            visibleExtensions > 0 || toolbarEnd < edge ? edge : nil
        )
    }

    /// Where bars of pages can be in the toolbar.
    var barRoom: (start: CGFloat, end: CGFloat) {
        let start = toolbarButtons > 0 ? navigation.maxX + Self.beside : navigation.minX
        return (start, visibleExtensions > 0 ? extensionButtons.minX - 8 : toolbarEnd)
    }

    /// The closed address bar: from the buttons before it to those at the end of the row. With pages side by side it is the
    /// one of the active page.
    public var addressBar: CGRect {
        if let activePane, let bar = paneBars[activePane] { return bar.addressInWindow }
        let left = navigation.maxX + Self.beside
        let right = visibleExtensions > 0 ? extensionButtons.minX - 8 : toolbarEnd
        return CGRect(
            x: left, y: rowMiddle - Self.addressHeight / 2, width: max(Self.smallestAddressBar, right - left),
            height: Self.addressHeight)
    }

    /// The bar while an address is typed: in the same place and as wide as at rest, however wide that is, so nothing moves.
    /// Only where it is too narrow to type in, it reaches further.
    public func openAddressBar(height: CGFloat) -> CGRect {
        let bar = addressBar
        let side = Self.margin + Self.openBarEdge.width
        let width = min(max(bar.width, Self.easyAddressBar), window.width - side * 2)
        let x = min(max(bar.minX, side), window.width - side - width)
        return CGRect(x: x, y: bar.minY, width: width, height: height)
    }

    /// The panel around the open bar and its list is a little larger than the bar, so that the text stays where it was.
    /// - Parameter height: Of the bar with its list.
    public func addressPanel(height: CGFloat) -> CGRect {
        var panel = openAddressBar(height: height).insetBy(dx: -Self.openBarEdge.width, dy: -Self.openBarEdge.height)
        // Of a page in the lower row. A longer list scrolls.
        panel.size.height = min(panel.height, max(0, window.height - Self.margin - panel.minY))
        return panel
    }
    public static let openBarEdge = CGSize(width: 6, height: 4)

    /// What is known about a site opens below its icon, and above it where a page low in the window leaves too little room.
    public func sitePanel(size: CGSize) -> CGRect {
        let bar = addressBar, width = min(size.width, window.width - Self.margin * 2)
        let above = bar.minY - 6 - size.height
        let y = bar.maxY + 6 + size.height > window.height - Self.margin && above >= Self.margin ? above : bar.maxY + 6
        return CGRect(
            x: min(max(bar.minX, Self.margin), window.width - Self.margin - width), y: y, width: width,
            height: min(size.height, max(0, window.height - Self.margin - y)))
    }

    /// The icon of the site in the address bar, as large as a click needs. In the coordinates of the bar.
    public static let siteButton = CGRect(x: 7, y: 2, width: 26, height: 26)

    /// The widest an input gets, in the middle of a page or of the window.
    public static let widestInput: CGFloat = 680

    /// The command window: in the middle of the window, whatever is beside the page. Its top edge does not depend on how
    /// long the list is, so what is typed never moves. A list that is too long for the window scrolls.
    public func commandWindow(height: CGFloat) -> CGRect {
        let width = max(0, min(Self.widestInput, window.width - Self.margin * 4))
        let top = (window.height * 0.2).rounded()
        return CGRect(
            x: ((window.width - width) / 2).rounded(), y: top, width: width,
            height: min(height, max(0, window.height - top - Self.margin * 2)))
    }

    /// A list that belongs to the input: below it when there is room, else above it. It is never cut off by the window,
    /// and never covers what is typed.
    public func picker(at input: CGRect, size: CGSize) -> CGRect {
        let below = window.height - Self.margin - (input.maxY + Self.margin)
        let above = input.minY - Self.margin * 2
        let goesDown = below >= size.height || below >= above
        let height = min(size.height, max(0, goesDown ? below : above))
        let width = min(size.width, window.width - Self.margin * 2)
        return CGRect(
            x: min(max(input.minX, Self.margin), window.width - Self.margin - width),
            y: goesDown ? input.maxY + Self.margin : input.minY - Self.margin - height, width: width, height: height)
    }

    // MARK: Chat

    public var assistantPanel: CGRect {
        let width = min(assistantWidth, max(260, window.width * (assistantWidth > Self.assistantWidth ? 0.6 : 0.42)))
        return CGRect(
            x: right - width,
            y: top,
            width: width,
            height: max(0, window.height - top - Self.margin)
        )
    }

    /// The empty space between the panel and the page, as high as the page.
    public var panelGap: CGRect {
        CGRect(x: assistantPanel.minX - Self.margin, y: assistantPanel.minY, width: Self.margin, height: assistantPanel.height)
    }

    /// The edge of the panel that changes its width. Not wider than the gap, or it would lie over the page's scroll bar.
    public var panelEdge: CGRect { panelGap }

    /// How wide the panel is when its edge is dragged to `x`.
    public func assistantWidth(draggedTo x: CGFloat) -> CGFloat {
        min(max(right - x, Self.assistantWidths.lowerBound), Self.assistantWidths.upperBound)
    }

    /// The list of all tasks. Closed, it waits outside the window, like the chat.
    public func list(slidesOut: Bool = true) -> CGRect {
        assistantPanel.offsetBy(dx: hasPanel || !slidesOut ? 0 : panelTravel, dy: 0)
    }

    /// What is left between the sidebar and the panel, with the empty space beside each. Closed, they wait outside the
    /// window, and this reaches to its edge.
    public var betweenPanels: CGRect {
        let start = side == .left && isSidebarShown ? sidebar.maxX + Self.margin : 0
        let end = min(
            hasPanel ? assistantPanel.minX - Self.margin : window.width,
            side == .right && isSidebarShown ? sidebar.minX - Self.margin : window.width)
        return CGRect(x: start, y: 0, width: max(0, end - start), height: window.height)
    }

    /// The page of an extension has the same place as the chat and the list.
    public func extensionPanel(slidesOut: Bool = true) -> CGRect { list(slidesOut: slidesOut) }

    /// The live picture of AI's page, above the input of a task: as wide as the input, in the shape of the page.
    public func picture(aboveInput height: CGFloat = inputHeight) -> CGRect {
        let input = input(height: height)
        let shape = max(0.6, pageRest.width / max(pageRest.height, 1))
        // The chat keeps most of a low window.
        let width = min(input.width, assistantPanel.height * 0.36 * shape).rounded()
        let size = CGSize(width: width, height: (width / shape).rounded())
        return CGRect(x: input.midX - width / 2, y: input.minY - 10 - size.height, width: size.width, height: size.height)
    }

    /// The widest line of a chat.
    public static let chatColumn: CGFloat = 640
    private static let chatPictureWidths: ClosedRange<CGFloat> = 180...280

    /// How wide the live picture is in a full chat: what is free beside the text. Nil where that is too little.
    public var chatPictureWidth: CGFloat? {
        guard view == .chat else { return nil }
        let free = (card.width - Self.chatColumn) / 2 - 12 - 24
        return free < Self.chatPictureWidths.lowerBound ? nil : min(free, Self.chatPictureWidths.upperBound).rounded(.down)
    }

    /// The live picture in a full chat, at the top right beside the text, in the shape of the page. No text moves for it.
    public var chatPicture: CGRect? {
        guard let widest = chatPictureWidth else { return nil }
        let shape = max(0.6, pageRest.width / max(pageRest.height, 1))
        // Most of a low window stays free.
        let height = min(widest / shape, card.height * 0.5)
        let size = CGSize(width: (height * shape).rounded(), height: height.rounded())
        return CGRect(
            x: card.maxX - 12 - size.width, y: card.minY + Self.fullChatHeader + 4, width: size.width, height: size.height)
    }

    /// The transcript: it fills the tab or it is the side panel. Closed, the panel waits outside the window.
    public func chat(slidesOut: Bool = true) -> CGRect {
        guard view == .page else { return card }
        return assistantPanel.offsetBy(dx: isAssistantOpen || !slidesOut ? 0 : panelTravel, dy: 0)
    }

    private var panelTravel: CGFloat { window.width - assistantPanel.minX }

    /// The one input: in the center of a new tab, or at the bottom of the chat.
    /// - Parameter height: Taller than `inputHeight` when the text has several lines.
    public func input(height: CGFloat = inputHeight, slidesOut: Bool = true) -> CGRect {
        switch view {
        case .start:
            let width = min(680, max(0, card.width - 40))
            // The logo and the input are one group, a little above the middle. More lines make it grow down, so the logo stays.
            let group = Self.startLogo + Self.startGap + Self.inputHeight
            let top = max((card.height - group) * Self.startRise, 24).rounded()
            return CGRect(
                x: card.midX - width / 2, y: card.minY + top + Self.startLogo + Self.startGap, width: width, height: height)
        case .chat:
            let width = min(680, max(0, card.width - 32))
            return CGRect(x: card.midX - width / 2, y: card.maxY - 16 - height, width: width, height: height)
        case .page:
            let panel = chat(slidesOut: slidesOut)
            return CGRect(x: panel.minX + 10, y: panel.maxY - 10 - height, width: panel.width - 20, height: height)
        }
    }
}

/// Decides when the web page is laid out while its area changes.
///
/// The page is laid out once per change, at the click. Only under a hand it follows in steps.
public struct PageSizing: Equatable, Sendable {
    public private(set) var size: CGSize = .zero
    private var target: CGSize = .zero

    public init() {}

    public enum Step: Equatable, Sendable {
        case keep
        case resize(CGSize)
        /// The same, and what is read stays at its height.
        case fit(CGSize)
    }

    /// The area has a new size.
    /// - Parameter keepsPlace: Something beside the page came or went, and somebody goes on reading.
    public mutating func begin(target: CGSize, keepsPlace: Bool) -> Step {
        self.target = target
        guard target != size else { return .keep }
        defer { size = target }
        return keepsPlace && size != .zero ? .fit(target) : .resize(target)
    }

    /// A hand moves the edge. The page may be larger than its area for a while, and grows in steps: a page that
    /// is laid out for every point of the way cannot follow the hand.
    public mutating func follow(_ target: CGSize) -> Step {
        self.target = target
        guard target.width > size.width || target.height > size.height else { return .keep }
        let step: CGFloat = 160
        size = CGSize(
            width: target.width > size.width ? target.width + step : size.width,
            height: target.height > size.height ? target.height + step : size.height)
        return .resize(size)
    }

    /// The hand let go, or the movement ended and no other one began.
    public mutating func end() -> Step {
        guard size != target else { return .keep }
        size = target
        return .fit(target)
    }
}
