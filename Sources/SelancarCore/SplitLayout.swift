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
    /// Nil when there are none, as in everything that was saved before pages could be folded.
    private var foldedIDs: Set<TabID>?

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

    // MARK: Folding

    /// How wide a folded page is.
    public static let strip: CGFloat = 36

    public func isFolded(_ id: TabID) -> Bool { foldedIDs?.contains(id) == true }
    public var folded: [TabID] { panes.filter(isFolded) }
    public var open: [TabID] { panes.filter { !isFolded($0) } }

    /// One page always stays open.
    public func canFold(_ id: TabID) -> Bool { contains(id) && !isFolded(id) && open.count > 1 }

    /// It keeps its place and its share of the room, so it comes back as it was.
    public mutating func fold(_ id: TabID) { if canFold(id) { foldedIDs = (foldedIDs ?? []).union([id]) } }

    public mutating func unfold(_ id: TabID) {
        foldedIDs?.remove(id)
        if foldedIDs?.isEmpty == true { foldedIDs = nil }
    }

    /// Who is active once this one is folded: the open page nearest to it.
    public func openNeighbor(of id: TabID) -> TabID? {
        [SplitEdge.right, .left, .bottom, .top].lazy.compactMap { neighbor(of: id, $0) }.first { !isFolded($0) }
            ?? open.first { $0 != id }
    }

    private func open(in column: Column) -> [TabID] { column.panes.filter { !isFolded($0) } }
    /// Nothing of it is open, so all of it is one strip.
    private func isStrip(_ column: Column) -> Bool { open(in: column).isEmpty }
    /// One of two is folded, and stands beside the other one.
    private func hasStrip(_ column: Column) -> Bool { column.panes.count == 2 && open(in: column).count == 1 && wide == nil }

    /// In a grid a folded page gives its room to the one beside it, which then has the whole row. This is the column of
    /// that one. Nil when a whole row or a whole column is folded: then the others simply share the window.
    private var wide: Int? {
        guard foldedIDs != nil, columns.count == 2, columns.allSatisfy({ $0.panes.count == 2 && !isStrip($0) }) else {
            return nil
        }
        let rows = (0...1).map { row in columns.indices.filter { !isFolded(columns[$0].panes[row]) } }
        guard rows.allSatisfy({ !$0.isEmpty }) else { return nil }
        return rows.first { $0.count == 1 }?.first
    }

    /// At the edge of the window where there is one.
    private func strip(at index: Int, in frame: CGRect) -> CGRect {
        let isLast = index > 0 && index == columns.count - 1
        return CGRect(
            x: isLast ? frame.maxX - Self.strip : frame.minX, y: frame.minY, width: Self.strip, height: frame.height)
    }
    private func beside(stripAt index: Int, in frame: CGRect) -> CGRect {
        let isLast = index > 0 && index == columns.count - 1, width = Self.strip + Self.gap
        return CGRect(
            x: isLast ? frame.minX : frame.minX + width, y: frame.minY, width: max(0, frame.width - width), height: frame.height)
    }

    /// Where the folded pages stand, as high as their row with its bar.
    public func strips(in area: CGRect) -> [TabID: CGRect] {
        guard foldedIDs != nil else { return [:] }
        var result: [TabID: CGRect] = [:]
        if let rows = rows(in: area) {
            for (index, column) in columns.enumerated() {
                for (row, id) in column.panes.enumerated() where isFolded(id) { result[id] = strip(at: index, in: rows[row]) }
            }
            return result
        }
        for (index, frame) in columnFrames(in: area).enumerated() {
            let column = columns[index]
            if isStrip(column) {
                let height = (frame.height - Self.gap * CGFloat(column.panes.count - 1)) / CGFloat(column.panes.count)
                for (row, id) in column.panes.enumerated() {
                    result[id] = CGRect(
                        x: frame.minX, y: frame.minY + (height + Self.gap) * CGFloat(row), width: frame.width, height: height)
                }
            } else if let id = column.panes.first(where: isFolded) {
                result[id] = strip(at: index, in: frame)
            }
        }
        return result
    }

    /// The two rows with their bars, while a page has one of them alone.
    private func rows(in area: CGRect) -> [CGRect]? {
        guard let wide else { return nil }
        let (top, rest) = area.divided(atDistance: topHeight(of: wide, in: area), from: .minYEdge)
        return [top, rest.divided(atDistance: Self.gap, from: .minYEdge).remainder]
    }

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
        unfold(id)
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
        next.foldedIDs = foldedIDs
        // Dropped where it already was, nothing changes, also not the sizes.
        if next.columns.map(\.panes) != columns.map(\.panes) { self = next }
    }

    // MARK: Geometry

    /// The pages, without their bars.
    public func frames(in area: CGRect) -> [TabID: CGRect] {
        var result: [TabID: CGRect] = [:]
        let across = columnFrames(in: area)
        if let rows = rows(in: area) {
            for (row, frame) in rows.enumerated() {
                let open = columns.indices.filter { !isFolded(columns[$0].panes[row]) }
                for index in open {
                    var page = open.count == 1 ? beside(stripAt: 1 - index, in: frame) : frame
                    if open.count > 1 { (page.origin.x, page.size.width) = (across[index].minX, across[index].width) }
                    if row > 0 { page = page.divided(atDistance: Self.barHeight, from: .minYEdge).remainder }
                    result[columns[index].panes[row]] = page
                }
            }
            return result
        }
        for (index, column) in across.enumerated() {
            let panes = open(in: columns[index])
            guard let first = panes.first else { continue }
            guard panes.count > 1 else {
                result[first] = hasStrip(columns[index]) ? beside(stripAt: index, in: column) : column
                continue
            }
            let height = topHeight(of: index, in: column), start = height + Self.gap + Self.barHeight
            result[panes[0]] = CGRect(x: column.minX, y: column.minY, width: column.width, height: height)
            result[panes[1]] = CGRect(
                x: column.minX, y: column.minY + start, width: column.width, height: max(0, column.height - start))
        }
        return result
    }

    /// Each page with the bar above it, as far as that is in the same area. The folded ones too.
    public func places(in area: CGRect) -> [TabID: CGRect] {
        frames(in: area).mapValues { page in
            guard page.minY > area.minY else { return page }
            return CGRect(x: page.minX, y: page.minY - Self.barHeight, width: page.width, height: page.height + Self.barHeight)
        }.merging(strips(in: area)) { page, _ in page }
    }

    /// What two pages above each other share. Their bar is not part of it, so equal ones are equally high.
    private static func room(in height: CGFloat) -> CGFloat { max(0, height - gap - barHeight) }
    private func topHeight(of index: Int, in column: CGRect) -> CGFloat {
        (Self.room(in: column.height) * columns[index].top).rounded()
    }

    /// What the columns share: everything but the gaps and the strips.
    private func room(across width: CGFloat) -> CGFloat {
        max(0, width - Self.gap * CGFloat(columns.count - 1) - Self.strip * CGFloat(columns.count(where: isStrip)))
    }
    private var openWidth: Double { columns.reduce(0) { $0 + (isStrip($1) ? 0 : $1.width) } }

    func columnFrames(in area: CGRect) -> [CGRect] {
        let room = room(across: area.width), total = openWidth
        let last = columns.lastIndex { !isStrip($0) }
        var share = 0.0, strips: CGFloat = 0
        return columns.enumerated().map { index, column in
            let left = (room * share).rounded(), x = area.minX + left + strips + Self.gap * CGFloat(index)
            guard !isStrip(column) else {
                strips += Self.strip
                return CGRect(x: x, y: area.minY, width: Self.strip, height: area.height)
            }
            share += column.width / total
            let right = index == last ? room : (room * share).rounded()
            return CGRect(x: x, y: area.minY, width: max(0, right - left), height: area.height)
        }
    }

    private func leastWidth(of column: Column) -> CGFloat {
        isStrip(column) ? Self.strip : Self.minimumPane.width + (hasStrip(column) ? Self.strip + Self.gap : 0)
    }
    /// Two pages share its height.
    private func isDivided(_ index: Int) -> Bool { wide.map { $0 == index } ?? (open(in: columns[index]).count > 1) }

    /// Whether every page can have a useful size, if the lines between them are moved.
    public func fits(in size: CGSize) -> Bool {
        let hasRows = columns.indices.contains(where: isDivided)
        let gaps = Self.gap * CGFloat(columns.count - 1)
        // In a grid with one page of each row folded, no two pages are beside each other.
        let width =
            wide != nil && folded.count > 1
            ? Self.minimumPane.width + Self.gap + Self.strip : columns.reduce(gaps) { $0 + leastWidth(of: $1) }
        return size.width >= width && (hasRows ? Self.room(in: size.height) / 2 : size.height) >= Self.minimumPane.height
    }

    /// The same pages, with none of them too small for this window.
    public func fitted(in size: CGSize) -> SplitLayout {
        guard fits(in: size) else { return self }
        var next = self
        let room = Double(room(across: size.width)), total = openWidth, open = columns.indices.filter { !isStrip(columns[$0]) }
        let least = columns.map { Double(leastWidth(of: $0)) / room * total }
        // What is too narrow takes the missing part from the others, by how much each can give.
        let missing = open.reduce(0) { $0 + max(0, least[$1] - columns[$1].width) }
        let spare = open.reduce(0) { $0 + max(0, columns[$1].width - least[$1]) }
        for index in open where spare > 0 {
            let width = columns[index].width
            next.columns[index].width =
                width < least[index] ? least[index] : width - missing * (width - least[index]) / spare
        }
        let lowest = Double(Self.minimumPane.height / Self.room(in: size.height))
        for index in columns.indices where isDivided(index) {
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

    /// The next column that has a width to share.
    private func next(after index: Int) -> Int? { columns.indices.first { $0 > index && !isStrip(columns[$0]) } }

    /// The gaps between pages, where they can be dragged. There is none beside a strip, except where pages go on behind it.
    public func dividers(in area: CGRect) -> [(divider: Divider, frame: CGRect)] {
        let frames = columnFrames(in: area)
        var result: [(Divider, CGRect)] = []
        if let wide, let rows = rows(in: area) {
            for (row, frame) in rows.enumerated() where columns.allSatisfy({ !isFolded($0.panes[row]) }) {
                result.append((.column(0), CGRect(x: frames[0].maxX, y: frame.minY, width: Self.gap, height: frame.height)))
            }
            result.append((.row(wide), CGRect(x: area.minX, y: rows[0].maxY, width: area.width, height: Self.gap)))
            return result
        }
        for index in columns.indices {
            if !isStrip(columns[index]), next(after: index) != nil {
                result.append(
                    (.column(index), CGRect(x: frames[index].maxX, y: area.minY, width: Self.gap, height: area.height)))
            }
            if isDivided(index) {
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
            guard columns.indices.contains(index), let other = next(after: index) else { return }
            let frames = columnFrames(in: area)
            let pair = frames[index].width + frames[other].width
            let least = (min(leastWidth(of: columns[index]), pair / 2), min(leastWidth(of: columns[other]), pair / 2))
            let left = min(max(position - Self.gap / 2 - frames[index].minX, least.0), pair - least.1)
            let both = columns[index].width + columns[other].width
            columns[index].width = both * Double(left / pair)
            columns[other].width = both - columns[index].width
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
    ///   - strips: Those that are folded.
    public static func target(
        at point: CGPoint, panes: [TabID: CGRect], current: (drop: SplitDrop, landing: CGRect)?, allowsSwap: Bool = false,
        strips: Set<TabID> = []
    ) -> SplitDrop? {
        if let current, current.landing.contains(point) { return current.drop }
        guard let (id, frame) = panes.first(where: { $0.value.contains(point) }), frame.width > 0, frame.height > 0 else {
            return nil
        }
        // Too narrow for more than its two sides.
        if strips.contains(id) { return .beside(id, point.x < frame.midX ? .left : .right) }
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
