import CoreGraphics

/// The bar above one of several pages: six dots to take it by, back, forward and reload, the address, and at the end the
/// menu, the button that folds the page and a cross.
/// Pure geometry. What a narrow one leaves out is in its menu.
public struct PaneBar: Sendable {
    /// In the window.
    public let frame: CGRect
    /// It is a part of the toolbar. The others stand between two pages.
    public let isOnTop: Bool
    /// Of the toolbar, in the window.
    private let toolbarMiddle: CGFloat
    public private(set) var buttons: [ToolbarButton]
    public private(set) var hasFold: Bool, hasClose = true, hasMenu = true

    /// Those that belong to a page and not to the window.
    public static let ofPage: [ToolbarButton] = [.back, .forward, .reload]
    /// The icon of a site and most names.
    static let easyAddress: CGFloat = 124
    static let smallestAddress: CGFloat = 92
    private static let step = ShellLayout.button + Corner.gap
    private static let beside: CGFloat = 8
    /// Of the six dots.
    static let dots: CGFloat = 14
    /// Where two bars meet, the cross of one is farther from the arrows of the next than from its own menu.
    private static let seam: CGFloat = 6
    private let inset: (left: CGFloat, right: CGFloat)

    /// - Parameters:
    ///   - canFold: Another page is open, so this one can be folded.
    ///   - meets: Whether another bar is beside it, at its left and right.
    init(
        frame: CGRect, isOnTop: Bool, toolbarMiddle: CGFloat = 0, buttons wanted: [ToolbarButton], canFold: Bool = true,
        meets: (left: Bool, right: Bool) = (false, false)
    ) {
        (self.frame, self.isOnTop, self.toolbarMiddle, buttons, hasFold) = (frame, isOnTop, toolbarMiddle, wanted, canFold)
        // A narrow one needs the room for its address.
        let seam = frame.width < 300 ? 0 : Self.seam
        inset = (meets.left ? seam : 0, meets.right ? seam : 0)
        // The address comes first. Forward and reload go, then the button that folds, then back, then the cross, and the
        // menu last. The dots stay.
        if room.width < Self.easyAddress { buttons = wanted.filter { $0 == .back } }
        if room.width < Self.easyAddress { hasFold = false }
        if room.width < Self.easyAddress { buttons = [] }
        if room.width < Self.easyAddress { hasClose = false }
        if room.width < Self.smallestAddress { hasMenu = false }
    }

    // MARK: In the coordinates of the bar

    private var rowMiddle: CGFloat { isOnTop ? toolbarMiddle - frame.minY : 3 + ShellLayout.addressHeight / 2 }

    private func row(_ x: CGFloat, _ count: Int) -> CGRect {
        CGRect(
            x: x, y: rowMiddle - ShellLayout.button / 2, width: count > 0 ? Self.step * CGFloat(count) - Corner.gap : 0,
            height: ShellLayout.button)
    }

    /// Where the page is taken by.
    public var grip: CGRect {
        CGRect(x: inset.left, y: rowMiddle - ShellLayout.button / 2, width: Self.dots, height: ShellLayout.button)
    }

    public var navigation: CGRect { row(grip.maxX + Corner.gap / 2, buttons.count) }

    /// The menu, the button that folds the page and the cross.
    public var end: CGRect {
        let count = [hasMenu, hasFold, hasClose].count { $0 }
        return row(frame.width - inset.right - (count > 0 ? Self.step * CGFloat(count) - Corner.gap : 0), count)
    }

    /// Between the buttons.
    private var room: (left: CGFloat, width: CGFloat) {
        let left = buttons.isEmpty ? grip.maxX + Corner.gap / 2 : navigation.maxX + Self.beside
        let right = hasMenu || hasFold || hasClose ? end.minX - Corner.gap : frame.width - inset.right
        return (left, max(0, right - left))
    }

    /// All the room between them.
    public var address: CGRect {
        CGRect(x: room.left, y: rowMiddle - ShellLayout.addressHeight / 2, width: room.width, height: ShellLayout.addressHeight)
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
                        frame: top[id] ?? below, isOnTop: top[id] != nil, toolbarMiddle: rowMiddle, buttons: paneButtons,
                        canFold: split.canFold(id),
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
            CGRect(
                x: left[$0], y: toolbarBottom - Self.toolbarHeight, width: max(0, right[$0] - left[$0]),
                height: Self.toolbarHeight)
        }
    }
}

extension SplitLayout { fileprivate static let leastTopBar: CGFloat = 94 }
