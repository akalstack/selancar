import CoreGraphics

/// Where the parts of the window rest. Pure geometry: animation happens between two of these.
public struct ShellLayout: Equatable, Sendable {
    public static let toolbarHeight: CGFloat = 52
    public static let sidebarWidth: CGFloat = 240
    public static let assistantWidth: CGFloat = 348
    public static let margin: CGFloat = 8
    public static let button: CGFloat = 32
    public static let trafficLights: CGFloat = 84

    public var window: CGSize
    public var isSidebarOpen: Bool
    public var isAssistantOpen: Bool

    public init(window: CGSize, isSidebarOpen: Bool, isAssistantOpen: Bool) {
        self.window = window
        self.isSidebarOpen = isSidebarOpen
        self.isAssistantOpen = isAssistantOpen
    }

    private var buttonTop: CGFloat { (Self.toolbarHeight - Self.button) / 2 }

    /// The floating panel behind the tabs and the window buttons.
    public var sidebar: CGRect {
        CGRect(
            x: isSidebarOpen ? Self.margin : -Self.sidebarWidth,
            y: Self.margin,
            width: Self.sidebarWidth - Self.margin * 2,
            height: max(0, window.height - Self.margin * 2)
        )
    }

    public var page: CGRect {
        let left = isSidebarOpen ? Self.sidebarWidth : Self.margin
        let right = isAssistantOpen ? assistantPanel.minX - Self.margin : window.width - Self.margin
        return CGRect(
            x: left,
            y: Self.toolbarHeight,
            width: max(0, right - left),
            height: max(0, window.height - Self.toolbarHeight - Self.margin)
        )
    }

    public var sidebarButton: CGRect {
        CGRect(x: Self.trafficLights, y: buttonTop, width: Self.button, height: Self.button)
    }

    /// Back, forward and reload.
    public var navigation: CGRect {
        let x = isSidebarOpen ? page.minX : sidebarButton.maxX + 4
        return CGRect(x: x, y: buttonTop, width: Self.button * 3 + 4, height: Self.button)
    }

    public var assistantButton: CGRect {
        CGRect(x: window.width - Self.margin - 8 - Self.button, y: buttonTop, width: Self.button, height: Self.button)
    }

    /// Its top right corner sits around the button, so the same spot opens and closes it.
    public var assistantPanel: CGRect {
        let width = min(Self.assistantWidth, max(260, window.width * 0.42))
        return CGRect(
            x: window.width - Self.margin - width,
            y: Self.margin,
            width: width,
            height: max(0, window.height - Self.margin * 2)
        )
    }

    /// The closed address bar, centered over the page when there is room.
    public var addressBar: CGRect {
        let left = navigation.maxX + 8
        let right = (isAssistantOpen ? page.maxX : assistantButton.minX - 8)
        let width = min(460, max(120, right - left))
        let x = min(max(page.midX - width / 2, left), max(left, right - width))
        return CGRect(x: x, y: buttonTop - 1, width: width, height: 34)
    }

    /// The same bar when open.
    public func commandBar(height: CGFloat) -> CGRect {
        let width = min(640, window.width - Self.margin * 4)
        let x = min(max(addressBar.midX - width / 2, Self.margin * 2), window.width - Self.margin * 2 - width)
        return CGRect(x: x, y: Self.margin, width: width, height: height)
    }
}

/// Decides when the web page is laid out while its area animates.
///
/// The page is laid out once per change, never on every frame: at the start when it grows, so there is
/// something to reveal, and at the end when it shrinks, so nothing moves under the moving edge.
public struct PageSizing: Equatable, Sendable {
    public private(set) var size: CGSize = .zero

    public init() {}

    public enum Step: Equatable, Sendable {
        case keep
        case resize(CGSize)
        /// The area stopped moving and is smaller than the page.
        case settle(CGSize)
    }

    /// - Parameters:
    ///   - visible: The area on screen in this frame.
    ///   - target: Where the area will stop.
    public mutating func update(visible: CGSize, target: CGSize, isWindowResizing: Bool = false) -> Step {
        let hasStopped = abs(visible.width - target.width) < 0.5 && abs(visible.height - target.height) < 0.5
        let next =
            hasStopped || size == .zero
            ? target
            : CGSize(width: max(size.width, target.width), height: max(size.height, target.height))
        guard next != size else { return .keep }
        let shrinks = next.width < size.width || next.height < size.height
        size = next
        return shrinks && !isWindowResizing ? .settle(next) : .resize(next)
    }
}
