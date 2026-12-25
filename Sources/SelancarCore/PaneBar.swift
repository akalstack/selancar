import CoreGraphics

/// The bar above one of several pages: back, forward and reload, the address, and at the end the menu and a cross.
/// Pure geometry. What a narrow one leaves out is in its menu.
public struct PaneBar: Sendable {
    /// In the window.
    public let frame: CGRect
    /// It is a part of the toolbar. The others stand between two pages.
    public let isOnTop: Bool
    public private(set) var buttons: [ToolbarButton]
    public private(set) var hasClose = true, hasMenu = true

    /// Those that belong to a page and not to the window.
    public static let ofPage: [ToolbarButton] = [.back, .forward, .reload]
    /// The icon of a site and most names.
    static let easyAddress: CGFloat = 136
    static let smallestAddress: CGFloat = 92
    static let widestAddress: CGFloat = 640
    private static let step = ShellLayout.button + Corner.gap
    private static let beside: CGFloat = 8
    /// Where two bars meet, the cross of one is farther from the arrows of the next than from its own menu.
    private static let seam: CGFloat = 6
    private let inset: (left: CGFloat, right: CGFloat)
    /// The middle of the page below, from the left edge of the bar.
    private let middle: CGFloat

    /// - Parameter meets: Whether another bar is beside it, at its left and right.
    init(
        frame: CGRect, isOnTop: Bool, buttons wanted: [ToolbarButton], page: CGRect,
        meets: (left: Bool, right: Bool) = (false, false)
    ) {
        (self.frame, self.isOnTop, buttons, middle) = (frame, isOnTop, wanted, page.midX - frame.minX)
        // A narrow one needs the room for its address.
        let seam = frame.width < 300 ? 0 : Self.seam
        inset = (meets.left ? seam : 0, meets.right ? seam : 0)
        // The address comes first. Forward and reload go, then back, then the cross, and the menu last.
        if room.width < Self.easyAddress { buttons = wanted.filter { $0 == .back } }
        if room.width < Self.easyAddress { buttons = [] }
        if room.width < Self.easyAddress { hasClose = false }
        if room.width < Self.smallestAddress { hasMenu = false }
    }

    // MARK: In the coordinates of the bar

    private var rowMiddle: CGFloat { isOnTop ? ShellLayout.rowMiddle - frame.minY : 3 + ShellLayout.addressHeight / 2 }

    private func row(_ x: CGFloat, _ count: Int) -> CGRect {
        CGRect(
            x: x, y: rowMiddle - ShellLayout.button / 2, width: count > 0 ? Self.step * CGFloat(count) - Corner.gap : 0,
            height: ShellLayout.button)
    }

    public var navigation: CGRect { row(inset.left, buttons.count) }

    /// The menu and the cross.
    public var end: CGRect {
        let count = (hasMenu ? 1 : 0) + (hasClose ? 1 : 0)
        return row(frame.width - inset.right - (count > 0 ? Self.step * CGFloat(count) - Corner.gap : 0), count)
    }

    /// Between the buttons.
    private var room: (left: CGFloat, width: CGFloat) {
        let left = buttons.isEmpty ? inset.left : navigation.maxX + Self.beside
        let right = hasMenu || hasClose ? end.minX - Corner.gap : frame.width - inset.right
        return (left, max(0, right - left))
    }

    /// Over the middle of its page as far as there is room.
    public var address: CGRect {
        let room = room, width = min(room.width, Self.widestAddress)
        let x = min(max((middle - width / 2).rounded(), room.left), room.left + room.width - width)
        return CGRect(x: x, y: rowMiddle - ShellLayout.addressHeight / 2, width: width, height: ShellLayout.addressHeight)
    }

    /// In the window.
    public var addressInWindow: CGRect { address.offsetBy(dx: frame.minX, dy: frame.minY) }
}

extension ShellLayout {
    /// The bars of the pages side by side, by their tabs. Empty for one page.
    public var paneBars: [TabID: PaneBar] {
        guard let split, view == .page else { return [:] }
        let pages = split.frames(in: page)
        // A folded page has none. The one below it may be at the top now.
        let onTop = pages.filter { $0.value.minY == page.minY }.sorted { $0.value.minX < $1.value.minX }
        let top = Dictionary(uniqueKeysWithValues: zip(onTop.map(\.key), topBars(over: onTop.map(\.value))))
        return Dictionary(
            uniqueKeysWithValues: pages.map { id, page in
                let below = CGRect(
                    x: page.minX, y: page.minY - SplitLayout.barHeight, width: page.width, height: SplitLayout.barHeight)
                return (
                    id,
                    PaneBar(
                        frame: top[id] ?? below, isOnTop: top[id] != nil, buttons: paneButtons, page: page,
                        meets: (pages.values.contains { $0.maxX <= page.minX }, pages.values.contains { $0.minX >= page.maxX }))
                )
            })
    }

    /// The toolbar divides where the pages do. What belongs to the window stays at its ends, and the bars beside that get
    /// narrower. None is ever too narrow for the icon of its site.
    private func topBars(over columns: [CGRect]) -> [CGRect] {
        let least = min(SplitLayout.leastTopBar, (barRoom.end - barRoom.start) / CGFloat(columns.count) - SplitLayout.gap)
        var left = columns.map(\.minX), right = columns.map(\.maxX)
        for index in columns.indices {
            left[index] = max(left[index], index == 0 ? barRoom.start : right[index - 1] + SplitLayout.gap)
            right[index] = max(right[index], left[index] + least)
        }
        for index in columns.indices.reversed() {
            right[index] = min(right[index], index == columns.count - 1 ? barRoom.end : left[index + 1] - SplitLayout.gap)
            left[index] = min(left[index], right[index] - least)
        }
        return columns.indices.map {
            CGRect(x: left[$0], y: 0, width: max(0, right[$0] - left[$0]), height: Self.toolbarHeight)
        }
    }
}

extension SplitLayout { fileprivate static let leastTopBar: CGFloat = 84 }
