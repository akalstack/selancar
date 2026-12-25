import CoreGraphics
import Foundation

/// Puts boxes into rows, so lines go one way, cross little and never run through a box or a word. A line that is longer
/// than one row has a place of its own in every row it passes, and so have the words of a line.
struct GraphLayout {
    typealias Problem = Diagram.Problem

    /// Something that has a place in a row. Lengths are across the rows (`across`) and along the way (`deep`).
    private struct Item {
        var row: Int
        var across: CGFloat, deep: CGFloat
        /// How deep its box is, without words beside it.
        var box: CGFloat = 0
        var node: Int?
        var group: Int?
        /// The edge with its words here.
        var words: Int?
        var x: CGFloat = 0
    }

    private let graph: DiagramGraph
    private let writer: DiagramPicture.Writer
    private let isSideways: Bool
    private var items: [Item] = []
    private var rows: [[Int]] = []
    /// For each edge what it passes, from top to bottom, with both of its boxes.
    private var ways: [[Int]] = []
    private var isTurned: [Bool] = []
    private var texts: [(lines: [String], size: CGSize)] = []
    private var rowTexts: [[[(lines: [String], size: CGSize)]]] = []
    private var labels: [(lines: [String], size: CGSize)] = []
    private var titles: [(lines: [String], size: CGSize)] = []
    private var spans: [ClosedRange<Int>] = []
    private var ups: [[Int]] = [], downs: [[Int]] = []

    private static let pad: CGFloat = 14

    static func picture(_ graph: DiagramGraph, _ writer: DiagramPicture.Writer) throws(Problem) -> DiagramPicture {
        var layout = GraphLayout(graph, writer)
        layout.measure()
        layout.rank()
        layout.order()
        try layout.place()
        return layout.draw()
    }

    private init(_ graph: DiagramGraph, _ writer: DiagramPicture.Writer) {
        self.graph = Self.withOneLoop(graph)
        self.writer = writer
        isSideways = graph.direction == .left || graph.direction == .right
    }

    /// Several lines from a box to itself are one with the words of all.
    private static func withOneLoop(_ graph: DiagramGraph) -> DiagramGraph {
        var graph = graph, seen: [Int: Int] = [:], edges: [DiagramGraph.Edge] = []
        for edge in graph.edges {
            guard edge.from == edge.to, edge.line != .hidden else {
                edges.append(edge)
                continue
            }
            if let first = seen[edge.from] {
                edges[first].label = [edges[first].label, edge.label].filter { !$0.isEmpty }.joined(separator: "\n")
            } else {
                seen[edge.from] = edges.count
                edges.append(edge)
            }
        }
        graph.edges = edges
        return graph
    }

    // MARK: Sizes

    private mutating func measure() {
        for (index, node) in graph.nodes.enumerated() {
            let text = writer.wrap(node.label, .node, to: 180)
            texts.append(text)
            let rows = node.rows.map { group in group.map { writer.wrap($0, .row, to: 260) } }
            rowTexts.append(rows)
            var size = CGSize(width: max(56, text.size.width + 26), height: text.size.height + 18)
            switch node.look {
            case .begin, .end: size = CGSize(width: 16, height: 16)
            case .bar: size = isSideways ? CGSize(width: 6, height: 60) : CGSize(width: 60, height: 6)
            case .decision where node.label.isEmpty: size = CGSize(width: 24, height: 24)
            case .decision: size = CGSize(width: size.width + size.height * 0.7, height: size.height + 4)
            case .store: size.height += 12
            case .round: size.width += 8
            case .note: size = CGSize(width: text.size.width + 20, height: text.size.height + 12)
            case .box: break
            }
            for group in rows where !group.isEmpty {
                size.width = max(size.width, (group.map(\.size.width).max() ?? 0) + 24)
                size.height += group.map(\.size.height).reduce(0, +) + 14
            }
            // A line from a box to itself goes around its side, with its words.
            var extra: CGFloat = 0, deep = isSideways ? size.width : size.height
            let box = deep
            for edge in graph.edges where edge.from == index && edge.to == index && edge.line != .hidden {
                let words = writer.wrap(edge.label, .small, to: 120).size
                extra = max(extra, 26 + (isSideways ? words.height : words.width) + (edge.label.isEmpty ? 0 : 6))
                deep = max(deep, isSideways ? words.width : words.height, 24)
            }
            items.append(
                Item(
                    row: 0, across: (isSideways ? size.height : size.width) + extra * 2, deep: deep, box: box,
                    node: index, group: node.group))
        }
        labels = graph.edges.map { writer.wrap($0.label, .small, to: 150) }
    }

    // MARK: Rows

    private mutating func rank() {
        let count = graph.nodes.count
        var next: [[Int]] = Array(repeating: [], count: count)
        for (index, edge) in graph.edges.enumerated() where edge.from != edge.to { next[edge.from].append(index) }
        isTurned = Array(repeating: false, count: graph.edges.count)
        // A way back to where one came from is laid out the other way around.
        var state = Array(repeating: 0, count: count)
        for root in 0..<count where state[root] == 0 {
            var stack = [(root, 0)]
            state[root] = 1
            while let (node, place) = stack.last {
                if place < next[node].count {
                    stack[stack.count - 1].1 += 1
                    let edge = next[node][place], to = graph.edges[edge].to
                    if state[to] == 1 {
                        isTurned[edge] = true
                    } else if state[to] == 0 {
                        state[to] = 1
                        stack.append((to, 0))
                    }
                } else {
                    state[node] = 2
                    stack.removeLast()
                }
            }
        }
        let hasWords = labels.contains { !$0.lines.isEmpty }
        let step = hasWords ? 2 : 1
        func ends(_ index: Int) -> (Int, Int) {
            let edge = graph.edges[index]
            return isTurned[index] ? (edge.to, edge.from) : (edge.from, edge.to)
        }
        let lines = graph.edges.indices.filter { graph.edges[$0].from != graph.edges[$0].to }.map(ends)
        var row = Array(repeating: 0, count: count), changes = true, rounds = 0
        while changes, rounds <= count {
            changes = false
            rounds += 1
            for (from, to) in lines where row[to] < row[from] + step {
                row[to] = row[from] + step
                changes = true
            }
        }
        // What only leads somewhere stands right before that.
        for node in 0..<count where !lines.contains(where: { $0.1 == node }) {
            if let first = lines.filter({ $0.0 == node }).map({ row[$0.1] }).min() { row[node] = first - step }
        }
        let low = row.min() ?? 0
        for node in 0..<count { items[node].row = row[node] - low }

        ways = graph.edges.indices.map { index in
            let edge = graph.edges[index]
            guard edge.from != edge.to else { return [] }
            let (from, to) = ends(index)
            let first = items[from].row, last = items[to].row
            let group = common(edge.from, edge.to), words = labels[index]
            let middle = (first + last) / 2
            var way = [from]
            for row in (first + 1)..<max(last, first + 1) {
                var item = Item(row: row, across: 2, deep: 0, group: group)
                if row == middle, !words.lines.isEmpty {
                    item.across = (isSideways ? words.size.height : words.size.width) + 8
                    item.deep = (isSideways ? words.size.width : words.size.height) + 6
                    item.words = index
                }
                items.append(item)
                way.append(items.count - 1)
            }
            return way + [to]
        }
        ups = Array(repeating: [], count: items.count)
        downs = ups
        for way in ways {
            for (a, b) in zip(way, way.dropFirst()) {
                downs[a].append(b)
                ups[b].append(a)
            }
        }
        rows = Array(repeating: [], count: (items.map(\.row).max() ?? 0) + 1)
        spans = graph.groups.indices.map { group in
            let inside = items.indices.filter { isIn($0, group) }.map { items[$0].row }
            return (inside.min() ?? 0)...(inside.max() ?? 0)
        }
        // In the order of the text, following each line down.
        var isSeen = Array(repeating: false, count: items.count)
        for start in items.indices {
            var stack = [start]
            while let item = stack.popLast() {
                guard !isSeen[item] else { continue }
                isSeen[item] = true
                rows[items[item].row].append(item)
                stack += downs[item].reversed()
            }
        }
    }

    private func path(_ group: Int?) -> [Int] {
        var path: [Int] = [], next = group
        while let at = next, path.count < 20 {
            path.append(at)
            next = graph.groups[at].parent
        }
        return path.reversed()
    }

    /// The smallest group that has both.
    private func common(_ a: Int, _ b: Int) -> Int? {
        zip(path(graph.nodes[a].group), path(graph.nodes[b].group)).prefix { $0 == $1 }.last?.0
    }

    private func isIn(_ item: Int, _ group: Int) -> Bool { path(items[item].group).contains(group) }

    // MARK: Order

    /// A row, with what belongs to a group side by side and the groups in the same order in every row.
    private indirect enum Place {
        case item(Int)
        case group(Int, [Place])
    }

    private func arranged(_ row: Int, _ x: [CGFloat], _ groupX: [CGFloat], in group: Int? = nil) -> [Place] {
        var places: [(CGFloat, Int, Place)] = []
        for (index, item) in rows[row].enumerated() where items[item].group == group {
            places.append((x[item], index, .item(item)))
        }
        for child in graph.groups.indices where graph.groups[child].parent == group && spans[child].contains(row) {
            places.append((groupX[child], -1000 + child, .group(child, arranged(row, x, groupX, in: child))))
        }
        return places.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }

    private static func flat(_ places: [Place]) -> [Int] {
        places.flatMap { place -> [Int] in
            switch place {
            case .item(let item): [item]
            case .group(_, let inside): flat(inside)
            }
        }
    }

    private func spread(_ rows: [[Int]]) -> [CGFloat] {
        var x = Array(repeating: CGFloat(0), count: items.count)
        for row in rows {
            let whole = row.reduce(0) { $0 + items[$1].across + 20 }
            var place = -whole / 2
            for item in row {
                x[item] = place + items[item].across / 2 + 10
                place += items[item].across + 20
            }
        }
        return x
    }

    private func groupPlaces(_ x: [CGFloat]) -> [CGFloat] {
        graph.groups.indices.map { group in
            let inside = items.indices.filter { items[$0].node != nil && isIn($0, group) }
            return inside.isEmpty ? 0 : inside.map { x[$0] }.reduce(0, +) / CGFloat(inside.count)
        }
    }

    private mutating func order() {
        rows = sorted(by: spread(rows))
        var best = rows, least = crossings(rows)
        let sweeps = items.count > 600 ? 4 : 14
        for sweep in 0..<sweeps where least > 0 {
            var x = spread(rows)
            let isDown = sweep.isMultiple(of: 2)
            for row in isDown ? Array(rows.indices) : rows.indices.reversed() {
                for item in rows[row] {
                    let near = isDown ? ups[item] : downs[item]
                    if !near.isEmpty { x[item] = near.map { x[$0] }.reduce(0, +) / CGFloat(near.count) }
                }
            }
            rows = sorted(by: x)
            let count = crossings(rows)
            if count < least { (best, least) = (rows, count) }
        }
        rows = best
    }

    private func sorted(by x: [CGFloat]) -> [[Int]] {
        let places = groupPlaces(x)
        return rows.indices.map { Self.flat(arranged($0, x, places)) }
    }

    private func crossings(_ rows: [[Int]]) -> Int {
        var place = Array(repeating: 0, count: items.count), count = 0
        for row in rows { for (index, item) in row.enumerated() { place[item] = index } }
        for row in rows.dropLast() {
            let lines = row.flatMap { item in downs[item].map { (place[item], place[$0]) } }
            guard lines.count < 400 else { continue }
            for (index, a) in lines.enumerated() {
                for b in lines[(index + 1)...] where (a.0 - b.0) * (a.1 - b.1) < 0 { count += 1 }
            }
        }
        return count
    }

    // MARK: Places across

    /// How far apart things in a row have to be. Everything else is a wish, so nothing ever lies over something else.
    private struct Rule { var a: Int, b: Int, gap: CGFloat }

    /// The left and the right edge of each group come after the items.
    private var edges: [CGFloat] = []

    private mutating func place() throws(Problem) {
        let count = items.count
        var rules: [Rule] = []
        func half(_ value: Int) -> CGFloat { value < count ? items[value].across / 2 : 0 }
        titles = graph.groups.indices.map { group in
            // To the right, the title stands above what is in the group and is no wider than that.
            let inside = items.indices.filter { isIn($0, group) && items[$0].node != nil }
            let widest = isSideways ? max(90, inside.map { items[$0].deep }.max() ?? 0) : 240
            return writer.wrap(graph.groups[group].title, .group, to: widest)
        }
        let titles = titles
        func startPad(_ group: Int) -> CGFloat {
            isSideways ? Self.pad + (titles[group].lines.isEmpty ? 0 : titles[group].size.height + 4) : Self.pad
        }
        func isWay(_ value: Int) -> Bool { value < count && items[value].node == nil && items[value].words == nil }
        func walk(_ places: [Place], _ left: inout Int?) {
            for place in places {
                switch place {
                case .item(let item):
                    if let before = left {
                        let gap: CGFloat =
                            before >= count
                            ? ((before - count).isMultiple(of: 2) ? startPad((before - count) / 2) : 20)
                            : isWay(before) && isWay(item) ? 12 : 24
                        rules.append(Rule(a: before, b: item, gap: gap + half(before) + half(item)))
                    }
                    left = item
                case .group(let group, let inside):
                    let start = count + group * 2, end = start + 1
                    if let before = left {
                        let isInside = before >= count && (before - count).isMultiple(of: 2)
                        rules.append(
                            Rule(a: before, b: start, gap: (isInside ? startPad((before - count) / 2) : 20) + half(before)))
                    }
                    var next: Int? = start
                    walk(inside, &next)
                    let last = next ?? start
                    let title = isSideways ? 0 : titles[group].size.width + 24
                    rules.append(Rule(a: start, b: end, gap: max(40, title)))
                    if last != start { rules.append(Rule(a: last, b: end, gap: Self.pad + half(last))) }
                    left = end
                }
            }
        }
        let first = spread(rows), places = groupPlaces(first)
        // The order is kept: where each stands in its row now.
        var order = Array(repeating: CGFloat(0), count: count)
        for row in rows { for (index, item) in row.enumerated() { order[item] = CGFloat(index) } }
        for row in rows.indices {
            var left: Int?
            walk(kept(row, order, first, places), &left)
        }

        let total = count + graph.groups.count * 2
        var out: [[Int]] = Array(repeating: [], count: total), into = out, waiting = Array(repeating: 0, count: total)
        for (index, rule) in rules.enumerated() {
            out[rule.a].append(index)
            into[rule.b].append(index)
            waiting[rule.b] += 1
        }
        var sorted = (0..<total).filter { waiting[$0] == 0 }, at = 0
        while at < sorted.count {
            for rule in out[sorted[at]] {
                waiting[rules[rule].b] -= 1
                if waiting[rules[rule].b] == 0 { sorted.append(rules[rule].b) }
            }
            at += 1
        }
        guard sorted.count == total else { throw Problem(say("The groups of the diagram cannot be put beside each other.")) }

        /// The nearest places that follow all rules: once pushed to the right, once to the left, and the middle of both.
        func settled(_ wish: [CGFloat]) -> [CGFloat] {
            var right = wish, left = wish
            for value in sorted {
                for rule in into[value] { right[value] = max(right[value], right[rules[rule].a] + rules[rule].gap) }
            }
            for value in sorted.reversed() {
                for rule in out[value] { left[value] = min(left[value], left[rules[rule].b] - rules[rule].gap) }
            }
            return zip(right, left).map { ($0 + $1) / 2 }
        }
        /// The edges of a group go as far in as they may.
        func hugged(_ x: [CGFloat]) -> [CGFloat] {
            var x = x
            for group in graph.groups.indices.reversed() {
                let start = count + group * 2, end = start + 1
                let low = out[start].filter { rules[$0].b != end }.map { x[rules[$0].b] - rules[$0].gap }.min()
                let high = into[end].filter { rules[$0].a != start }.map { x[rules[$0].a] + rules[$0].gap }.max()
                if let low { x[start] = low }
                if let high { x[end] = high }
            }
            return x
        }
        var x = settled(first + graph.groups.indices.flatMap { [places[$0], places[$0]] })
        let rounds = total > 1_500 ? 10 : 36
        for round in 0..<rounds {
            var wish = hugged(x)
            // First from above, then from below, then from both.
            for row in round.isMultiple(of: 2) ? Array(rows.indices) : rows.indices.reversed() {
                for item in rows[row] {
                    var sum: CGFloat = 0, weight: CGFloat = 0
                    let above = round < rounds - 8 && !round.isMultiple(of: 2) ? [] : ups[item]
                    let below = round < rounds - 8 && round.isMultiple(of: 2) ? [] : downs[item]
                    for near in above + below {
                        // Long lines are straight before anything else.
                        let worth: CGFloat =
                            items[item].node == nil && items[near].node == nil ? 8 : items[near].node == nil ? 1 : 2
                        sum += wish[near] * worth
                        weight += worth
                    }
                    if weight > 0 { wish[item] = sum / weight }
                }
            }
            x = settled(wish)
        }
        x = settled(hugged(x))
        let low = min((0..<count).map { x[$0] - items[$0].across / 2 }.min() ?? 0, x[count...].min() ?? .infinity)
        for item in 0..<count { items[item].x = x[item] - low }
        edges = x[count...].map { $0 - low }
    }

    private func kept(_ row: Int, _ order: [CGFloat], _ x: [CGFloat], _ groups: [CGFloat], in group: Int? = nil) -> [Place] {
        var places: [(CGFloat, CGFloat, Place)] = []
        for item in rows[row] where items[item].group == group { places.append((order[item], 0, .item(item))) }
        for child in graph.groups.indices where graph.groups[child].parent == group && spans[child].contains(row) {
            let inside = rows[row].filter { isIn($0, child) }.map { order[$0] }
            // A group without anything in this row goes where it is in the others.
            let before = rows[row].filter { x[$0] < groups[child] }.map { order[$0] }.max()
            let place = inside.min() ?? before.map { $0 + 0.5 } ?? -1
            places.append((place, groups[child], .group(child, kept(row, order, x, groups, in: child))))
        }
        // Groups keep one order among themselves in all rows, or their edges could not be straight.
        let own = places.filter { if case .group = $0.2 { true } else { false } }.sorted { $0.1 < $1.1 }.map(\.2)
        var next = own.makeIterator()
        return places.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map { place in
            if case .group = place.2 { next.next() ?? place.2 } else { place.2 }
        }
    }

    // MARK: Picture

    private func draw() -> DiagramPicture {
        // How deep each row is, and how much room groups need that begin or end there.
        let deep = rows.map { row in row.map { items[$0].deep }.max() ?? 0 }
        func titleRoom(_ group: Int) -> CGFloat {
            isSideways || titles[group].lines.isEmpty ? 0 : titles[group].size.height + 6
        }
        func before(_ group: Int) -> CGFloat {
            let inside = graph.groups.indices.filter {
                graph.groups[$0].parent == group && spans[$0].lowerBound == spans[group].lowerBound
            }
            return Self.pad + titleRoom(group) + (inside.map(before).max() ?? 0)
        }
        func after(_ group: Int) -> CGFloat {
            let inside = graph.groups.indices.filter {
                graph.groups[$0].parent == group && spans[$0].upperBound == spans[group].upperBound
            }
            return Self.pad + (inside.map(after).max() ?? 0)
        }
        let hasWords = labels.contains { !$0.lines.isEmpty }
        let gap: CGFloat = hasWords ? 20 : 40
        var tops: [CGFloat] = [], y: CGFloat = 0
        for row in rows.indices {
            let starts = graph.groups.indices.filter { spans[$0].lowerBound == row }.map(before).max() ?? 0
            let ends = row == 0 ? 0 : graph.groups.indices.filter { spans[$0].upperBound == row - 1 }.map(after).max() ?? 0
            // A steep line needs more way, or it lies flat over the row.
            y += starts + ends + (row == 0 ? 0 : gap + min(24, farthest(to: row) / 14))
            tops.append(y)
            y += deep[row]
        }
        let last = rows.count - 1
        let length = y + (graph.groups.indices.filter { spans[$0].upperBound == last }.map(after).max() ?? 0)
        let width = max(items.map { $0.x + $0.across / 2 }.max() ?? 0, edges.max() ?? 0)

        let direction = graph.direction
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            switch direction {
            case .down: CGPoint(x: x, y: y)
            case .up: CGPoint(x: x, y: length - y)
            case .right: CGPoint(x: y, y: x)
            case .left: CGPoint(x: length - y, y: x)
            }
        }
        func frame(_ x: CGFloat, _ y: CGFloat, _ across: CGFloat, _ deep: CGFloat) -> CGRect {
            let a = point(x, y), b = point(x + across, y + deep)
            return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        }
        func band(_ item: Int) -> (CGFloat, CGFloat) {
            let row = items[item].row, middle = tops[row] + deep[row] / 2
            guard items[item].node != nil || items[item].words != nil else { return (tops[row], tops[row] + deep[row]) }
            let half = (items[item].node == nil ? items[item].deep : items[item].box) / 2
            return (middle - half, middle + half)
        }

        var picture = DiagramPicture()
        // The outer groups first, so the ones in them lie on top.
        for group in graph.groups.indices.sorted(by: { path($0).count < path($1).count }) {
            let start = tops[spans[group].lowerBound] - before(group)
            let end = tops[spans[group].upperBound] + deep[spans[group].upperBound] + after(group)
            let rect = frame(edges[group * 2], start, edges[group * 2 + 1] - edges[group * 2], end - start)
            picture.boxes.append(.init(frame: rect, shape: .group))
            guard !titles[group].lines.isEmpty else { continue }
            let y = direction == .up ? rect.maxY - titles[group].size.height - 8 : rect.minY + 8
            picture.texts.append(
                .init(
                    lines: titles[group].lines, frame: CGRect(origin: CGPoint(x: rect.minX + 12, y: y), size: titles[group].size),
                    words: .group, ink: .quiet, isCentered: false, hasGround: true))
        }

        var frames: [CGRect] = []
        for (index, node) in graph.nodes.enumerated() {
            let item = items[index], (top, _) = band(index)
            let loops = graph.edges.enumerated().filter { $1.from == index && $1.to == index && $1.line != .hidden }
            var across = item.across
            if let widest = loops.map({ loopRoom($0.offset) }).max() { across -= widest * 2 }
            let rect = frame(item.x - across / 2, top, across, item.box)
            frames.append(rect)
            for (edge, _) in loops { drawLoop(edge, rect, &picture) }
            var box = DiagramPicture.Box(frame: rect, shape: Self.shape(node.look), tint: node.tint)
            let hasRows = node.rows.contains { !$0.isEmpty }
            let text = texts[index]
            if hasRows {
                var y = rect.minY + 9
                picture.texts.append(
                    .init(
                        lines: text.lines,
                        frame: CGRect(x: rect.minX + 10, y: y, width: rect.width - 20, height: text.size.height),
                        words: .node))
                y += text.size.height + 9
                for group in rowTexts[index] where !group.isEmpty {
                    box.rules.append(y)
                    y += 7
                    for row in group {
                        picture.texts.append(
                            .init(
                                lines: row.lines,
                                frame: CGRect(x: rect.minX + 12, y: y, width: rect.width - 24, height: row.size.height),
                                words: .row, isCentered: false))
                        y += row.size.height
                    }
                    y += 7
                }
            } else if !text.lines.isEmpty {
                let down: CGFloat = node.look == .store ? 5 : 0
                picture.texts.append(
                    .init(
                        lines: text.lines,
                        frame: CGRect(
                            x: rect.midX - text.size.width / 2, y: rect.midY - text.size.height / 2 + down,
                            width: text.size.width,
                            height: text.size.height), words: node.look == .note ? .note : .node))
            }
            picture.boxes.append(box)
        }

        for (index, way) in ways.enumerated() where !way.isEmpty && graph.edges[index].line != .hidden {
            let edge = graph.edges[index]
            // Where the line passes: down through each row, and in a soft turn between two of them.
            var stops: [(x: CGFloat, top: CGFloat, bottom: CGFloat, isCut: Bool)] = way.map { item in
                let (top, bottom) = band(item)
                return (items[item].x, top, bottom, items[item].words != nil)
            }
            let ends = isTurned[index] ? (edge.toGroup, edge.fromGroup) : (edge.fromGroup, edge.toGroup)
            stops[0].x = port(way[0], toward: way[1], isBelow: true, edge: index)
            stops[stops.count - 1].x = port(way[way.count - 1], toward: way[way.count - 2], isBelow: false, edge: index)
            var start = stops[0].bottom + inset(way[0], stops[0].x)
            var end = stops[stops.count - 1].top - inset(way[way.count - 1], stops[stops.count - 1].x)
            if let group = ends.0 { start = tops[spans[group].upperBound] + deep[spans[group].upperBound] + after(group) }
            if let group = ends.1 { end = tops[spans[group].lowerBound] - before(group) }
            var steps: [DiagramPicture.Step] = [.move(point(stops[0].x, start))]
            var at = (x: stops[0].x, y: start)
            // Beside the boxes of its own row it goes straight. Only between two rows it turns.
            func leave(_ item: Int) {
                let edge = tops[items[item].row] + deep[items[item].row]
                guard edge > at.y + 0.5 else { return }
                steps.append(.line(point(at.x, edge)))
                at.y = edge
            }
            leave(way[0])
            for (place, stop) in stops.enumerated().dropFirst() {
                let isLast = place == stops.count - 1
                let end = isLast ? end : stop.top, top = min(end, tops[items[way[place]].row])
                let middle = (at.y + top) / 2
                if abs(stop.x - at.x) < 0.5 {
                    steps.append(.line(point(stop.x, top)))
                } else {
                    steps.append(.curve(point(at.x, middle), point(stop.x, middle), point(stop.x, top)))
                }
                if end > top + 0.5 { steps.append(.line(point(stop.x, end))) }
                if isLast { break }
                steps.append(stop.isCut ? .move(point(stop.x, stop.bottom)) : .line(point(stop.x, stop.bottom)))
                at = (stop.x, stop.bottom)
                leave(way[place])
            }
            // Where a line looks at its end: along the way, down or up.
            let onward = Self.angle(direction, isForward: true), back = Self.angle(direction, isForward: false)
            let low = DiagramPicture.Head(
                kind: isTurned[index] ? edge.start : edge.end, tip: point(stops[stops.count - 1].x, end), angle: onward)
            let high = DiagramPicture.Head(
                kind: isTurned[index] ? edge.end : edge.start, tip: point(stops[0].x, start), angle: back)
            picture.strokes.append(.init(steps: steps, line: edge.line, heads: [high, low].filter { $0.kind != .none }))
            if let item = way.first(where: { items[$0].words == index }) {
                let (top, bottom) = band(item), center = point(items[item].x, (top + bottom) / 2), size = labels[index].size
                picture.texts.append(
                    .init(
                        lines: labels[index].lines,
                        frame: CGRect(
                            x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height),
                        words: .small, ink: .quiet))
            }
        }
        let whole = isSideways ? CGSize(width: length, height: width) : CGSize(width: width, height: length)
        picture.size = CGSize(width: ceil(whole.width), height: ceil(whole.height))
        return picture
    }

    private func farthest(to row: Int) -> CGFloat {
        rows[row].flatMap { item in ups[item].map { abs(items[item].x - items[$0].x) } }.max() ?? 0
    }

    private static func angle(_ direction: DiagramGraph.Direction, isForward: Bool) -> CGFloat {
        let angle: CGFloat =
            switch direction {
            case .down: .pi / 2
            case .up: -.pi / 2
            case .right: 0
            case .left: .pi
            }
        return isForward ? angle : angle + .pi
    }

    private static func shape(_ look: DiagramGraph.Look) -> DiagramPicture.Shape {
        switch look {
        case .box: .box
        case .round: .round
        case .decision: .decision
        case .store: .store
        case .begin: .begin
        case .end: .end
        case .bar: .bar
        case .note: .note
        }
    }

    /// Where on a box a line begins. Several stand beside each other, in the order of where they go.
    private func port(_ item: Int, toward next: Int, isBelow: Bool, edge: Int) -> CGFloat {
        let center = items[item].x
        guard let node = items[item].node else { return center }
        let neighbors = ways.enumerated().compactMap { index, way -> (Int, CGFloat)? in
            guard way.count > 1, graph.edges[index].line != .hidden else { return nil }
            if isBelow, way[0] == item { return (index, items[way[1]].x) }
            if !isBelow, way[way.count - 1] == item { return (index, items[way[way.count - 2]].x) }
            return nil
        }.sorted { ($0.1, $0.0) < ($1.1, $1.0) }
        let isNarrow = [.decision, .begin, .end].contains(graph.nodes[node].look)
        var own = items[item].across
        for (index, line) in graph.edges.enumerated() where line.from == node && line.to == node {
            own = min(own, items[item].across - loopRoom(index) * 2)
        }
        let room = max(0, own / 2 - 14) * (isNarrow ? 0.35 : 1)
        guard neighbors.count > 1, let place = neighbors.firstIndex(where: { $0.0 == edge }) else {
            // Straight down when the next one is right below.
            let there = items[next].x
            return abs(there - center) <= min(room, 12) ? there : center
        }
        let step = min(26, room * 2 / CGFloat(neighbors.count - 1))
        return center + (CGFloat(place) - CGFloat(neighbors.count - 1) / 2) * step
    }

    /// The side of a box that has a point in the middle is not flat.
    private func inset(_ item: Int, _ x: CGFloat) -> CGFloat {
        guard let node = items[item].node, isSideways, graph.nodes[node].look == .decision else { return 0 }
        let half = items[item].across / 2
        return half > 0 ? -abs(x - items[item].x) / half * items[item].across * 0.35 : 0
    }

    private func loopRoom(_ edge: Int) -> CGFloat {
        let words = writer.wrap(graph.edges[edge].label, .small, to: 120)
        return 26 + (isSideways ? words.size.height : words.size.width) + (words.lines.isEmpty ? 0 : 6)
    }

    private func drawLoop(_ index: Int, _ rect: CGRect, _ picture: inout DiagramPicture) {
        let edge = graph.edges[index], words = writer.wrap(edge.label, .small, to: 120)
        if isSideways {
            let a = CGPoint(x: rect.midX - 10, y: rect.maxY), b = CGPoint(x: rect.midX + 10, y: rect.maxY)
            picture.strokes.append(
                .init(
                    steps: [.move(a), .curve(CGPoint(x: a.x - 4, y: a.y + 26), CGPoint(x: b.x + 4, y: b.y + 26), b)],
                    line: edge.line,
                    heads: [.init(kind: edge.end, tip: b, angle: -.pi / 2)]))
            picture.texts.append(
                .init(
                    lines: words.lines,
                    frame: CGRect(
                        x: rect.midX - words.size.width / 2, y: rect.maxY + 24, width: words.size.width, height: words.size.height
                    ),
                    words: .small, ink: .quiet))
        } else {
            let a = CGPoint(x: rect.maxX, y: rect.midY - 8), b = CGPoint(x: rect.maxX, y: rect.midY + 8)
            picture.strokes.append(
                .init(
                    steps: [.move(a), .curve(CGPoint(x: a.x + 26, y: a.y - 4), CGPoint(x: b.x + 26, y: b.y + 4), b)],
                    line: edge.line,
                    heads: [.init(kind: edge.end, tip: b, angle: .pi)]))
            picture.texts.append(
                .init(
                    lines: words.lines,
                    frame: CGRect(
                        x: rect.maxX + 26, y: rect.midY - words.size.height / 2, width: words.size.width,
                        height: words.size.height),
                    words: .small, ink: .quiet, isCentered: false))
        }
    }
}
