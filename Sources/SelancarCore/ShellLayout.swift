import CoreGraphics

public enum TabLayout: String, CaseIterable, Sendable, Identifiable {
    case vertical, horizontal
    public var id: Self { self }
}

/// Where the parts of the window rest. Pure geometry: animation happens between two of these.
public struct ShellLayout: Equatable, Sendable {
    public static let toolbarHeight: CGFloat = 52
    /// How far the toolbar moves down to make room for tabs on top.
    public static let tabRow: CGFloat = 38
    public static let sidebarWidth: CGFloat = 240
    public static let assistantWidth: CGFloat = 348
    public static let margin: CGFloat = 8
    /// What can be seen of a toolbar button. A click counts a little around it, up to the next button.
    public static let button: CGFloat = 28
    public static let buttonReach = Corner.gap / 2
    /// Room for the window buttons, also with the wider mark macOS puts around them while the window is recorded.
    public static let windowButtons: CGFloat = 92
    /// Between the sidebar's edge and its tabs.
    public static let tabInset: CGFloat = 6
    /// The one input with a single line in it: the text, and a row with its buttons. The same in the center, below a chat
    /// and in the panel.
    public static let inputHeight: CGFloat = 92
    /// Without AI there is only one button, beside the text.
    public static let plainInputHeight: CGFloat = 56
    /// A chat's title and buttons, as high as a button with its gaps.
    public static let chatHeader: CGFloat = button + Corner.gap * 2

    public var window: CGSize
    public var tabs: TabLayout
    public var isSidebarOpen: Bool
    public var isAssistantOpen: Bool
    /// False when AI chat is off. The space of its button goes to the address bar.
    public var hasAssistant: Bool
    public var view: TabPlace.View
    public var hasPage: Bool
    /// The window buttons are away, and what is beside them takes their place.
    public var isFullScreen: Bool

    public init(
        window: CGSize, tabs: TabLayout = .vertical, isSidebarOpen: Bool, isAssistantOpen: Bool, hasAssistant: Bool = true,
        view: TabPlace.View = .page, hasPage: Bool = true, isFullScreen: Bool = false
    ) {
        self.window = window
        self.tabs = tabs
        self.isSidebarOpen = isSidebarOpen && tabs == .vertical
        self.isAssistantOpen = isAssistantOpen && hasAssistant && view == .page
        self.hasAssistant = hasAssistant
        self.view = view
        self.hasPage = hasPage
        self.isFullScreen = isFullScreen
    }

    private var top: CGFloat { tabs == .horizontal ? Self.tabRow : 0 }
    private var buttonTop: CGFloat { top + (Self.toolbarHeight - Self.button) / 2 }
    private var afterWindowButtons: CGFloat { isFullScreen ? Self.margin + Corner.gap : Self.windowButtons }
    private var left: CGFloat { isSidebarOpen ? Self.sidebarWidth : Self.margin }

    // MARK: Tabs

    /// The floating panel behind the tabs and the window buttons.
    public var sidebar: CGRect {
        CGRect(
            x: isSidebarOpen ? Self.margin : -Self.sidebarWidth,
            y: Self.margin,
            width: Self.sidebarWidth - Self.margin * 2,
            height: max(0, window.height - Self.margin * 2)
        )
    }

    /// Where the tab list is, in front of the sidebar or in the row beside the window buttons.
    /// - Parameter contentWidth: How wide all tabs are. Empty space after them still moves the window.
    public func tabArea(contentWidth: CGFloat) -> CGRect {
        switch tabs {
        case .vertical:
            let top = Self.toolbarHeight
            return CGRect(
                x: sidebar.minX + Self.tabInset, y: top, width: sidebar.width - Self.tabInset * 2,
                height: max(0, sidebar.maxY - top))
        case .horizontal:
            return CGRect(
                x: afterWindowButtons, y: 9, width: min(contentWidth, tabRowWidth), height: HorizontalTabArrangement.height)
        }
    }

    /// All the room tabs on top may use.
    public var tabRowWidth: CGFloat { max(0, window.width - afterWindowButtons - 48) }

    // MARK: Page

    /// Everything below the toolbar and beside the sidebar.
    public var card: CGRect {
        CGRect(
            x: left,
            y: top + Self.toolbarHeight,
            width: max(0, window.width - Self.margin - left),
            height: max(0, window.height - top - Self.toolbarHeight - Self.margin)
        )
    }

    public var page: CGRect {
        var page = card
        if isAssistantOpen {
            page.size.width = max(0, assistantPanel.minX - Self.margin - page.minX)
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
        return CGSize(width: max(0, assistantPanel.minX - Self.margin - card.minX), height: card.height)
    }

    // MARK: Toolbar

    public var sidebarButton: CGRect {
        CGRect(x: afterWindowButtons, y: buttonTop, width: Self.button, height: Self.button)
    }

    /// Back, forward and reload.
    public var navigation: CGRect {
        let x = isSidebarOpen ? left : tabs == .horizontal ? Self.margin + Corner.gap : sidebarButton.maxX + Corner.gap
        return CGRect(x: x, y: buttonTop, width: Self.button * 3 + Corner.gap * 2, height: Self.button)
    }

    /// In the corner of the side panel, also while the panel is closed: the same spot opens and closes it.
    public var assistantButton: CGRect { Corner.topRight(of: assistantPanel, size: Self.button) }

    /// The closed address bar, centered over the page when there is room.
    public var addressBar: CGRect {
        let left = navigation.maxX + 8
        let right = isAssistantOpen ? page.maxX : hasAssistant ? assistantButton.minX - 8 : window.width - Self.margin
        let width = min(460, max(64, right - left))
        let center = isAssistantOpen ? page.midX : card.midX
        let x = min(max(center - width / 2, left), max(left, right - width))
        return CGRect(x: x, y: top + (Self.toolbarHeight - 34) / 2, width: width, height: 34)
    }

    /// The bar while an address is typed: in the same place, so nothing moves. Only where it is too narrow
    /// to type in, it reaches further.
    public func openAddressBar(height: CGFloat) -> CGRect {
        let bar = addressBar
        let width = max(bar.width, min(320, window.width - Self.margin * 2))
        let x = min(max(bar.midX - width / 2, Self.margin), window.width - Self.margin - width)
        return CGRect(x: x, y: bar.minY, width: width, height: height)
    }

    /// The list of commands grows out of the address bar.
    public func commandBar(height: CGFloat) -> CGRect {
        let width = min(640, window.width - Self.margin * 4)
        let x = min(max(addressBar.midX - width / 2, Self.margin * 2), window.width - Self.margin * 2 - width)
        return CGRect(x: x, y: top + Self.margin, width: width, height: height)
    }

    /// A list that belongs to the input: below it when there is room, else above it. It is never cut off by the window,
    /// and never covers what is typed.
    public func picker(at input: CGRect, size: CGSize) -> CGRect {
        let below = window.height - Self.margin - (input.maxY + Self.margin)
        let above = input.minY - Self.margin - (top + Self.margin)
        let goesDown = below >= size.height || below >= above
        let height = min(size.height, max(0, goesDown ? below : above))
        let width = min(size.width, window.width - Self.margin * 2)
        return CGRect(
            x: min(max(input.minX, Self.margin), window.width - Self.margin - width),
            y: goesDown ? input.maxY + Self.margin : input.minY - Self.margin - height, width: width, height: height)
    }

    // MARK: Chat

    public var assistantPanel: CGRect {
        let width = min(Self.assistantWidth, max(260, window.width * 0.42))
        return CGRect(
            x: window.width - Self.margin - width,
            y: top + Self.margin,
            width: width,
            height: max(0, window.height - top - Self.margin * 2)
        )
    }

    /// The transcript: it fills the tab or it is the side panel. Closed, the panel waits outside the window.
    public func chat(slidesOut: Bool = true) -> CGRect {
        guard view == .page else { return card }
        return assistantPanel.offsetBy(dx: isAssistantOpen || !slidesOut ? 0 : panelTravel, dy: 0)
    }

    private var panelTravel: CGFloat { assistantPanel.width + Self.margin * 2 }

    /// The one input: in the center of a new tab, or at the bottom of the chat.
    /// - Parameter height: Taller than `inputHeight` when the text has several lines.
    public func input(height: CGFloat = inputHeight, slidesOut: Bool = true) -> CGRect {
        switch view {
        case .start:
            let width = min(680, max(0, card.width - 40))
            // Room for the logo and the greeting above, also in a small window.
            return CGRect(x: card.midX - width / 2, y: card.minY + max(card.height * 0.36, 172), width: width, height: height)
        case .chat:
            let width = min(680, max(0, card.width - 32))
            return CGRect(x: card.midX - width / 2, y: card.maxY - 16 - height, width: width, height: height)
        case .page:
            let panel = chat(slidesOut: slidesOut)
            return CGRect(x: panel.minX + 10, y: panel.maxY - 10 - height, width: panel.width - 20, height: height)
        }
    }
}

/// Decides when the web page is laid out while its area moves.
///
/// The page is laid out once per change, never on every frame: at the start when it grows, so there is
/// something to reveal, and at the end when it shrinks, so nothing moves under the moving edge.
public struct PageSizing: Equatable, Sendable {
    public private(set) var size: CGSize = .zero
    private var target: CGSize = .zero

    public init() {}

    public enum Step: Equatable, Sendable {
        case keep
        case resize(CGSize)
        /// The area stopped moving and is smaller than the page.
        case settle(CGSize)
    }

    /// The area sets off for a new size. Without a movement it is already there.
    public mutating func begin(target: CGSize, isMoving: Bool) -> Step {
        self.target = target
        let next =
            isMoving && size != .zero
            ? CGSize(width: max(size.width, target.width), height: max(size.height, target.height))
            : target
        guard next != size else { return .keep }
        size = next
        return .resize(next)
    }

    /// The movement ended and no other one began.
    public mutating func end() -> Step {
        guard size != target else { return .keep }
        size = target
        return .settle(target)
    }
}
