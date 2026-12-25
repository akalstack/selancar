import CoreGraphics
import Foundation

public enum SplitEdge: String, CaseIterable, Sendable, Codable {
    case left, right, top, bottom
}

/// How two to four pages share the window: one to three columns, each with one or two pages. Four are always a grid.
public struct SplitLayout: Equatable, Sendable, Codable, Identifiable {
    public struct ID: Hashable, Sendable, Codable {
        private let rawValue: UUID
        public init() { rawValue = UUID() }
    }

    public struct Column: Equatable, Sendable, Codable {
        public internal(set) var panes: [TabID]
        /// Its share of the width.
        var width = 1.0
        /// The share of the upper page, with two of them.
        var top = 0.5
    }

    public static let limit = 4
    public static let gap: CGFloat = 6
    /// Above a page that has another one over it. The bars of the upper pages are the toolbar.
    public static let barHeight: CGFloat = 38
    /// Below this a page is not usable. Then only the active one is shown.
    public static let minimumPane = CGSize(width: 240, height: 160)

    public let id: ID
    public private(set) var columns: [Column]
    /// The page to go to when the item is clicked in the tab list.
    public internal(set) var lastActive: TabID?

    /// Two or three in a row, four in a grid.
    public init(_ ids: [TabID]) {
        id = ID()
        columns = ids.prefix(Self.limit).map { Column(panes: [$0]) }
        normalize()
    }

    /// From left to right, and the upper row first.
    public var panes: [TabID] {
        columns.compactMap(\.panes.first) + columns.compactMap { $0.panes.count > 1 ? $0.panes[1] : nil }
    }

    public func contains(_ id: TabID) -> Bool { columns.contains { $0.panes.contains(id) } }

    // MARK: Changing

    /// Four pages in more than two columns become a grid. Widths always add up to 1.
    private mutating func normalize() {
        let count = columns.reduce(0) { $0 + $1.panes.count }
        if count == 4, columns.count == 4 {
            let all = columns.map { $0.panes[0] }
            columns = [Column(panes: [all[0], all[2]]), Column(panes: [all[1], all[3]])]
        } else if count == 4, columns.count == 3 {
            // One column has two pages already. The two others share the second one, where the first of them was.
            let singles = columns.filter { $0.panes.count == 1 }.flatMap(\.panes)
            let pair = Column(panes: singles)
            let double = columns.first { $0.panes.count == 2 }!
            columns = columns[0].panes.count == 2 ? [double, pair] : [pair, double]
            for index in columns.indices { columns[index].width = 1 }
        }
        let total = columns.reduce(0) { $0 + $1.width }
        for index in columns.indices { columns[index].width /= total }
    }

    /// Puts a page beside another one. Without room it changes nothing.
    @discardableResult
    public mutating func insert(_ new: TabID, _ edge: SplitEdge, of target: TabID) -> Bool {
        guard panes.count < Self.limit, !contains(new), let index = columns.firstIndex(where: { $0.panes.contains(target) })
        else { return false }
        let column = Column(panes: [new], width: columns.reduce(0) { $0 + $1.width } / Double(columns.count))
        switch edge {
        case .left: columns.insert(column, at: index)
        case .right: columns.insert(column, at: index + 1)
        case .top, .bottom:
            if columns[index].panes.count == 1 {
                columns[index].panes.insert(new, at: edge == .top ? 0 : 1)
                columns[index].top = 0.5
            } else if let free = columns.firstIndex(where: { $0.panes.count == 1 }) {
                columns[free].panes.insert(new, at: edge == .top ? 0 : 1)
                columns[free].top = 0.5
            } else {
                columns.insert(column, at: index + 1)
            }
        }
        normalize()
        return true
    }

    /// The others fill the space and keep their proportions.
    public mutating func remove(_ id: TabID) {
        for index in columns.indices { columns[index].panes.removeAll { $0 == id } }
        columns.removeAll { $0.panes.isEmpty }
        if lastActive == id { lastActive = nil }
        if !columns.isEmpty { normalize() }
    }

    public mutating func swap(_ a: TabID, _ b: TabID) {
        for column in columns.indices {
            for row in columns[column].panes.indices {
                let id = columns[column].panes[row]
                if id == a { columns[column].panes[row] = b } else if id == b { columns[column].panes[row] = a }
            }
        }
    }

    /// Moves a page that is already here.
    public mutating func move(_ id: TabID, _ edge: SplitEdge, of target: TabID) {
        guard id != target, contains(id), contains(target) else { return }
        var next = self
        next.remove(id)
        next.insert(id, edge, of: target)
        next.lastActive = lastActive
        // Dropped where it already was, nothing changes, also not the sizes.
        if next.columns.map(\.panes) != columns.map(\.panes) { self = next }
    }

    // MARK: Geometry

    /// The pages, without their bars.
    public func frames(in area: CGRect) -> [TabID: CGRect] {
        var result: [TabID: CGRect] = [:]
        for (index, column) in columnFrames(in: area).enumerated() {
            let panes = columns[index].panes
            guard panes.count > 1 else { result[panes[0]] = column; continue }
            let height = topHeight(of: index, in: column), start = height + Self.gap + Self.barHeight
            result[panes[0]] = CGRect(x: column.minX, y: column.minY, width: column.width, height: height)
            result[panes[1]] = CGRect(
                x: column.minX, y: column.minY + start, width: column.width, height: max(0, column.height - start))
        }
        return result
    }

    /// Each page with the bar above it, as far as that is in the same area.
    public func places(in area: CGRect) -> [TabID: CGRect] {
        var result = frames(in: area)
        for id in columns.compactMap({ $0.panes.count > 1 ? $0.panes[1] : nil }) {
            guard let page = result[id] else { continue }
            result[id] = CGRect(
                x: page.minX, y: page.minY - Self.barHeight, width: page.width, height: page.height + Self.barHeight)
        }
        return result
    }

    /// What two pages above each other share. Their bar is not part of it, so equal ones are equally high.
    private static func room(in height: CGFloat) -> CGFloat { max(0, height - gap - barHeight) }
    private func topHeight(of index: Int, in column: CGRect) -> CGFloat {
        (Self.room(in: column.height) * columns[index].top).rounded()
    }

    func columnFrames(in area: CGRect) -> [CGRect] {
        let room = max(0, area.width - Self.gap * CGFloat(columns.count - 1))
        var share = 0.0
        return columns.enumerated().map { index, column in
            let left = (room * share).rounded()
            share += column.width
            let right = index == columns.count - 1 ? room : (room * share).rounded()
            return CGRect(
                x: area.minX + left + Self.gap * CGFloat(index), y: area.minY, width: max(0, right - left), height: area.height)
        }
    }

    /// Whether every page can have a useful size, if the lines between them are moved.
    public func fits(in size: CGSize) -> Bool {
        let count = CGFloat(columns.count)
        let hasRows = columns.contains { $0.panes.count > 1 }
        return size.width >= Self.minimumPane.width * count + Self.gap * (count - 1)
            && (hasRows ? Self.room(in: size.height) / 2 : size.height) >= Self.minimumPane.height
    }

    /// The same pages, with none of them too small for this window.
    public func fitted(in size: CGSize) -> SplitLayout {
        guard fits(in: size) else { return self }
        var next = self
        let room = size.width - Self.gap * CGFloat(columns.count - 1)
        let least = Double(Self.minimumPane.width / room)
        // What is too narrow takes the missing part from the others, by how much each can give.
        let missing = columns.reduce(0) { $0 + max(0, least - $1.width) }
        let spare = columns.reduce(0) { $0 + max(0, $1.width - least) }
        for index in columns.indices where spare > 0 {
            let width = columns[index].width
            next.columns[index].width = width < least ? least : width - missing * (width - least) / spare
        }
        let lowest = Double(Self.minimumPane.height / Self.room(in: size.height))
        for index in columns.indices where columns[index].panes.count > 1 {
            next.columns[index].top = min(max(columns[index].top, lowest), 1 - lowest)
        }
        return next
    }

    // MARK: Lines between pages

    public enum Divider: Hashable, Sendable {
        /// After this column.
        case column(Int)
        /// Between the two pages of this column.
        case row(Int)
        public var isVertical: Bool { if case .column = self { true } else { false } }
    }

    /// The gaps between pages, where they can be dragged.
    public func dividers(in area: CGRect) -> [(divider: Divider, frame: CGRect)] {
        let frames = columnFrames(in: area)
        var result: [(Divider, CGRect)] = []
        for index in columns.indices {
            if index < columns.count - 1 {
                result.append(
                    (.column(index), CGRect(x: frames[index].maxX, y: area.minY, width: Self.gap, height: area.height)))
            }
            if columns[index].panes.count > 1 {
                let y = frames[index].minY + topHeight(of: index, in: frames[index])
                result.append((.row(index), CGRect(x: frames[index].minX, y: y, width: frames[index].width, height: Self.gap)))
            }
        }
        return result
    }

    /// Drags a line to a place in `area`. It stops before a page gets too small.
    public mutating func move(_ divider: Divider, to position: CGFloat, in area: CGRect) {
        switch divider {
        case .column(let index):
            guard columns.indices.contains(index + 1) else { return }
            let frames = columnFrames(in: area)
            let pair = frames[index].width + frames[index + 1].width
            let least = min(Self.minimumPane.width, pair / 2)
            let left = min(max(position - Self.gap / 2 - frames[index].minX, least), pair - least)
            let both = columns[index].width + columns[index + 1].width
            columns[index].width = both * Double(left / pair)
            columns[index + 1].width = both - columns[index].width
        case .row(let index):
            guard columns.indices.contains(index), columns[index].panes.count > 1 else { return }
            let height = Self.room(in: area.height)
            let least = min(Self.minimumPane.height, height / 2)
            columns[index].top = Double(min(max(position - Self.gap / 2 - area.minY, least), height - least) / height)
        }
    }

    public mutating func equalize(_ divider: Divider) {
        switch divider {
        case .column: for index in columns.indices { columns[index].width = 1 / Double(columns.count) }
        case .row(let index): if columns.indices.contains(index) { columns[index].top = 0.5 }
        }
    }

    /// The page beside this one, for moving with the keyboard.
    public func neighbor(of id: TabID, _ edge: SplitEdge) -> TabID? {
        guard let column = columns.firstIndex(where: { $0.panes.contains(id) }),
            let row = columns[column].panes.firstIndex(of: id)
        else { return nil }
        func pane(_ column: Int, _ row: Int) -> TabID? {
            guard columns.indices.contains(column) else { return nil }
            return columns[column].panes[min(row, columns[column].panes.count - 1)]
        }
        switch edge {
        case .left: return pane(column - 1, row)
        case .right: return pane(column + 1, row)
        case .top: return row > 0 ? pane(column, row - 1) : nil
        case .bottom: return row + 1 < columns[column].panes.count ? pane(column, row + 1) : nil
        }
    }
}

/// What letting go would do, while something is held over the pages.
public enum SplitDrop: Equatable, Sendable {
    case beside(TabID, SplitEdge)
    /// Only for a page that is dragged inside its own split view.
    case swap(TabID)

    private static let reach = CGSize(width: 0.3, height: 0.26)

    /// - Parameters:
    ///   - panes: Where the pages were before any of them made room.
    ///   - current: What was found last, and where the held page would land. It stays while the pointer is there,
    ///     so the pages do not jump back and forth.
    public static func target(
        at point: CGPoint, panes: [TabID: CGRect], current: (drop: SplitDrop, landing: CGRect)?, allowsSwap: Bool = false
    ) -> SplitDrop? {
        if let current, current.landing.contains(point) { return current.drop }
        guard let (id, frame) = panes.first(where: { $0.value.contains(point) }), frame.width > 0, frame.height > 0 else {
            return nil
        }
        let x = (point.x - frame.minX) / frame.width, y = (point.y - frame.minY) / frame.height
        let distances: [(SplitEdge, CGFloat)] = [
            (.left, x / reach.width), (.right, (1 - x) / reach.width), (.top, y / reach.height),
            (.bottom, (1 - y) / reach.height),
        ]
        let nearest = distances.min { $0.1 < $1.1 }!
        if nearest.1 < 1 { return .beside(id, nearest.0) }
        return allowsSwap ? .swap(id) : nil
    }
}
