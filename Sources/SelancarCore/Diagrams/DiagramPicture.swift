import CoreGraphics
import Foundation

/// A diagram with everything in its place, as shapes, lines and words. Whoever draws it only gives it colors.
public struct DiagramPicture: Equatable, Sendable {
    public enum Words: Sendable, CaseIterable { case title, node, row, small, group, note }
    public enum Ink: Sendable { case plain, quiet, accent }

    public struct Text: Equatable, Sendable {
        public var lines: [String]
        /// As wide as there is room, so an alignment has something to go by.
        public var frame: CGRect
        public var words: Words
        public var ink = Ink.plain
        public var isCentered = true
        /// Lines may pass behind it.
        public var hasGround = false
    }

    public enum Shape: Sendable { case box, round, decision, store, group, begin, end, bar, note, dot, active }

    public struct Box: Equatable, Sendable {
        public var frame: CGRect
        public var shape: Shape
        public var tint: DiagramTint?
        /// Lines across it, below its name and between its parts.
        public var rules: [CGFloat] = []
    }

    public enum Step: Equatable, Sendable {
        case move(CGPoint)
        case line(CGPoint)
        case curve(CGPoint, CGPoint, CGPoint)
    }

    public struct Stroke: Equatable, Sendable {
        public var steps: [Step]
        public var line = DiagramGraph.Line.plain
        public var isQuiet = false
        public var heads: [Head] = []
    }

    public struct Head: Equatable, Sendable {
        public var kind: DiagramGraph.Head
        public var tip: CGPoint
        /// Where it looks, in radians.
        public var angle: CGFloat
    }

    public var size = CGSize.zero
    public var boxes: [Box] = []
    public var strokes: [Stroke] = []
    public var texts: [Text] = []

    public init() {}

    /// How large one line of words is.
    public typealias Ruler = @Sendable (String, Words) -> CGSize

    /// Below this, words are too small to read, and the picture moves sideways instead.
    public static let smallest: CGFloat = 0.8

    /// - Parameter room: How wide the place is. A flow to the right goes down instead where it would not fit.
    public static func of(_ diagram: Diagram, room: CGFloat, ruler: @escaping Ruler) throws(Diagram.Problem) -> DiagramPicture {
        let writer = Writer(ruler: ruler)
        var picture: DiagramPicture
        switch diagram.content {
        case .graph(let graph):
            picture = try GraphLayout.picture(graph, writer)
            if picture.size.width * smallest > room, [.left, .right].contains(graph.direction) {
                var other = graph
                other.direction = graph.direction == .left ? .up : .down
                let turned = try GraphLayout.picture(other, writer)
                if turned.size.width < picture.size.width { picture = turned }
            }
        case .sequence(let sequence): picture = Self.sequence(sequence, room, writer)
        case .timeline(let timeline): picture = Self.timeline(timeline, room, writer)
        case .tree(let tree): picture = Self.tree(tree, writer)
        }
        if let title = diagram.title {
            let text = writer.wrap(title, .title, to: max(200, min(room, picture.size.width)))
            let width = max(picture.size.width, text.size.width)
            picture.move(by: CGPoint(x: ((width - picture.size.width) / 2).rounded(), y: text.size.height + 16))
            picture.size.width = width
            picture.texts.append(
                Text(lines: text.lines, frame: CGRect(x: 0, y: 0, width: width, height: text.size.height), words: .title))
        }
        guard picture.size.width < 12_000, picture.size.height < 12_000 else {
            throw Diagram.Problem(say("The diagram is too large to be read."))
        }
        return picture
    }

    mutating func move(by offset: CGPoint) {
        func moved(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x + offset.x, y: point.y + offset.y) }
        for index in boxes.indices {
            boxes[index].frame.origin = moved(boxes[index].frame.origin)
            boxes[index].rules = boxes[index].rules.map { $0 + offset.y }
        }
        for index in texts.indices { texts[index].frame.origin = moved(texts[index].frame.origin) }
        for index in strokes.indices {
            strokes[index].steps = strokes[index].steps.map { $0.map(moved) }
            for head in strokes[index].heads.indices { strokes[index].heads[head].tip = moved(strokes[index].heads[head].tip) }
        }
        size = CGSize(width: size.width + offset.x, height: size.height + offset.y)
    }

    /// Wraps words, and never cuts them.
    struct Writer {
        let ruler: Ruler

        func height(_ words: Words) -> CGFloat { ceil(ruler("Ag", words).height) }

        func wrap(_ text: String, _ words: Words, to width: CGFloat) -> (lines: [String], size: CGSize) {
            var lines: [String] = [], widest: CGFloat = 0
            func end(_ line: String) {
                lines.append(line)
                widest = max(widest, ruler(line, words).width)
            }
            for part in text.split(separator: "\n", omittingEmptySubsequences: true) {
                var line = ""
                for piece in Self.pieces(part) {
                    let longer = line + piece
                    if ruler(longer.trimmingCharacters(in: .whitespaces), words).width <= width {
                        line = longer
                        continue
                    }
                    let whole = line.trimmingCharacters(in: .whitespaces)
                    if !whole.isEmpty { end(whole) }
                    line = String(piece)
                    // A word that is wider than any line goes on in the next one.
                    while ruler(line, words).width > width, line.count > 1 {
                        var count = max(1, Int(CGFloat(line.count) * width / ruler(line, words).width))
                        while count > 1, ruler(String(line.prefix(count)), words).width > width { count -= 1 }
                        end(String(line.prefix(count)))
                        line = String(line.dropFirst(count))
                    }
                }
                let last = line.trimmingCharacters(in: .whitespaces)
                if !last.isEmpty { end(last) }
            }
            return (lines, CGSize(width: ceil(widest), height: CGFloat(lines.count) * height(words)))
        }

        /// Words with the space behind them. In languages without spaces, each sign.
        private static func pieces(_ text: Substring) -> [Substring] {
            var pieces: [Substring] = [], start = text.startIndex
            for index in text.indices {
                let next = text.index(after: index)
                if text[index].isWhitespace || String(text[index]).wholeWords.count == 1 {
                    pieces.append(text[start..<next])
                    start = next
                }
            }
            if start < text.endIndex { pieces.append(text[start...]) }
            return pieces
        }
    }

    // MARK: Who talks to whom

    private static func sequence(_ sequence: DiagramSequence, _ room: CGFloat, _ writer: Writer) -> DiagramPicture {
        var picture = DiagramPicture()
        let people = sequence.people.map { writer.wrap($0.label, .node, to: 130) }
        let count = people.count
        let widths = people.map { max(64, $0.size.width + 24) }
        /// Words get narrower lines where there is less room.
        let widest: CGFloat = room < 520 ? 130 : 210
        // How far apart two neighbors have to be, for the words between them.
        var gaps = (0..<max(0, count - 1)).map { (widths[$0] + widths[$0 + 1]) / 2 + 20 }
        var number = 0
        let texts: [(lines: [String], size: CGSize)] = sequence.steps.map { step in
            switch step {
            case .message(_, _, let text, _, _):
                number += 1
                return writer.wrap(sequence.isNumbered ? "\(number). \(text)" : text, .small, to: widest)
            case .note(_, _, _, let text): return writer.wrap(text, .note, to: widest)
            case .begin(let kind, let text):
                return writer.wrap([kind, text].filter { !$0.isEmpty }.joined(separator: ": "), .group, to: 320)
            case .otherwise(let text):
                return writer.wrap(text.isEmpty ? say("Otherwise") : say("Otherwise: \(text)"), .group, to: 320)
            case .end: return ([], .zero)
            }
        }
        var before: CGFloat = 0, after: CGFloat = 0
        for (step, text) in zip(sequence.steps, texts) {
            switch step {
            case .message(let from, let to, _, _, _):
                let low = min(from, to), high = max(from, to)
                if low == high {
                    if low < gaps.count {
                        gaps[low] = max(gaps[low], text.size.width + 56)
                    } else {
                        after = max(after, text.size.width + 44)
                    }
                } else {
                    widen(&gaps, low, high, to: text.size.width + 34)
                }
            case .note(let from, let to, let side, _):
                let need = text.size.width + 20
                if from != to {
                    widen(&gaps, from, to, to: need - 40)
                } else if side == 0 {
                    if from > 0 { gaps[from - 1] = max(gaps[from - 1], need / 2 + 30) } else { before = max(before, need / 2) }
                    if from < gaps.count { gaps[from] = max(gaps[from], need / 2 + 30) } else { after = max(after, need / 2) }
                } else if side > 0 {
                    if from < gaps.count { gaps[from] = max(gaps[from], need + 30) } else { after = max(after, need + 12) }
                } else if from > 0 {
                    gaps[from - 1] = max(gaps[from - 1], need + 30)
                } else {
                    before = max(before, need + 12)
                }
            default: break
            }
        }
        var depth = 0, deepest = 0
        for step in sequence.steps {
            if case .begin = step { depth += 1 } else if step == .end { depth -= 1 }
            deepest = max(deepest, depth)
        }
        let inset: CGFloat = 10
        let left = max(before, (widths.first ?? 0) / 2 + 4) + CGFloat(deepest) * inset
        var places = [left]
        for gap in gaps { places.append((places[places.count - 1] + gap).rounded()) }
        let right = (places.last ?? 0) + max(after, (widths.last ?? 0) / 2 + 4) + CGFloat(deepest) * inset
        let top = (people.map(\.size.height).max() ?? 0) + 18
        var y = top + 18
        var frames: [(top: CGFloat, level: Int, rules: [CGFloat], ends: ClosedRange<Int>?)] = []
        var groups: [Box] = [], strokes: [Stroke] = [], labels: [Text] = [], notes: [Box] = []

        for (step, text) in zip(sequence.steps, texts) {
            switch step {
            case .message(let from, let to, _, let isDashed, let head):
                let a = places[from], b = places[to]
                if from == to {
                    let start = y + 6, end = start + max(22, text.size.height)
                    labels.append(
                        Text(
                            lines: text.lines,
                            frame: CGRect(
                                x: a + 36, y: (start + end - text.size.height) / 2, width: text.size.width,
                                height: text.size.height),
                            words: .small, isCentered: false))
                    strokes.append(
                        Stroke(
                            steps: [
                                .move(CGPoint(x: a, y: start)), .line(CGPoint(x: a + 14, y: start)),
                                .curve(CGPoint(x: a + 32, y: start), CGPoint(x: a + 32, y: end), CGPoint(x: a + 14, y: end)),
                                .line(CGPoint(x: a + 1, y: end)),
                            ], line: isDashed ? .dashed : .plain,
                            heads: [Head(kind: head, tip: CGPoint(x: a + 1, y: end), angle: .pi)]))
                    y = end + 18
                } else {
                    let low = min(a, b), high = max(a, b)
                    // Lines of other people pass behind it.
                    labels.append(
                        Text(
                            lines: text.lines,
                            frame: CGRect(
                                x: ((low + high - text.size.width) / 2).rounded(), y: y, width: text.size.width,
                                height: text.size.height),
                            words: .small, hasGround: true))
                    y += text.size.height + 7
                    let end = b > a ? b - 1 : b + 1
                    strokes.append(
                        Stroke(
                            steps: [.move(CGPoint(x: a, y: y)), .line(CGPoint(x: end, y: y))], line: isDashed ? .dashed : .plain,
                            heads: [Head(kind: head, tip: CGPoint(x: end, y: y), angle: b > a ? 0 : .pi)]))
                    y += 18
                }
                for index in frames.indices { frames[index].ends = join(frames[index].ends, min(from, to)...max(from, to)) }
            case .note(let from, let to, let side, _):
                let size = CGSize(width: text.size.width + 20, height: text.size.height + 12)
                var frame = CGRect(x: 0, y: y, width: size.width, height: size.height)
                if from != to {
                    frame.size.width = max(size.width, places[to] - places[from] + 40)
                    frame.origin.x = (places[from] + places[to] - frame.width) / 2
                } else {
                    frame.origin.x =
                        side == 0 ? places[from] - size.width / 2 : side > 0 ? places[from] + 12 : places[from] - 12 - size.width
                }
                notes.append(Box(frame: frame, shape: .note))
                labels.append(Text(lines: text.lines, frame: frame.insetBy(dx: 10, dy: 6), words: .note))
                y = frame.maxY + 16
                for index in frames.indices { frames[index].ends = join(frames[index].ends, from...to) }
            case .begin:
                frames.append((y, frames.count, [], nil))
                if !text.lines.isEmpty {
                    let x = left - (widths.first ?? 0) / 2 - CGFloat(deepest - frames.count + 1) * inset + 14
                    labels.append(
                        Text(
                            lines: text.lines, frame: CGRect(origin: CGPoint(x: x, y: y + 7), size: text.size), words: .group,
                            ink: .quiet, isCentered: false, hasGround: true))
                }
                y += text.size.height + 20
            case .otherwise:
                guard !frames.isEmpty else { continue }
                frames[frames.count - 1].rules.append(y)
                let x = left - (widths.first ?? 0) / 2 - CGFloat(deepest - frames.count + 1) * inset + 14
                labels.append(
                    Text(
                        lines: text.lines, frame: CGRect(origin: CGPoint(x: x, y: y + 7), size: text.size), words: .group,
                        ink: .quiet,
                        isCentered: false, hasGround: true))
                y += text.size.height + 20
            case .end:
                guard let frame = frames.popLast() else { continue }
                // Frames go across everybody, each a little further in than the one around it.
                let out = CGFloat(deepest - frame.level) * inset
                let start = left - (widths.first ?? 0) / 2 - out + 4
                let end = (places.last ?? 0) + (widths.last ?? 0) / 2 + out - 4
                groups.append(
                    Box(
                        frame: CGRect(x: start, y: frame.top, width: max(end - start, 60), height: y - frame.top), shape: .group,
                        rules: frame.rules))
                y += 14
            }
        }
        let bottom = y + 2
        picture.boxes = groups.reversed()
        for (index, person) in people.enumerated() {
            let frame = CGRect(x: places[index] - widths[index] / 2, y: 0, width: widths[index], height: top)
            picture.strokes.append(
                Stroke(
                    steps: [.move(CGPoint(x: places[index], y: top)), .line(CGPoint(x: places[index], y: bottom))], isQuiet: true)
            )
            picture.boxes.append(Box(frame: frame, shape: .box))
            picture.texts.append(
                Text(lines: person.lines, frame: frame.insetBy(dx: 12, dy: (top - person.size.height) / 2), words: .node))
        }
        // Text inside a frame may be wider than all people together.
        let words = labels.map(\.frame.maxX).max() ?? 0
        picture.strokes += strokes
        picture.boxes += notes
        picture.texts += labels
        picture.size = CGSize(width: ceil(max(right, words + 6, groups.map(\.frame.maxX).max() ?? 0)), height: ceil(bottom))
        return picture
    }

    private static func join(_ a: ClosedRange<Int>?, _ b: ClosedRange<Int>) -> ClosedRange<Int> {
        a.map { min($0.lowerBound, b.lowerBound)...max($0.upperBound, b.upperBound) } ?? b
    }

    private static func widen(_ gaps: inout [CGFloat], _ low: Int, _ high: Int, to need: CGFloat) {
        let has = gaps[low..<high].reduce(0, +)
        guard has < need else { return }
        for index in low..<high { gaps[index] += (need - has) / CGFloat(high - low) }
    }

    // MARK: Timeline

    private static func timeline(_ timeline: DiagramTimeline, _ room: CGFloat, _ writer: Writer) -> DiagramPicture {
        var picture = DiagramPicture()
        let times = timeline.moments.map { writer.wrap($0.time, .node, to: 130) }
        let line = (times.map(\.size.width).max() ?? 0) + 18
        let start = line + 20
        let widest = max(150, min(460, room - start - 4))
        var y: CGFloat = 2, section: String?, first: CGFloat?, last: CGFloat = 0, right = start
        for (moment, time) in zip(timeline.moments, times) {
            if let name = moment.section, name != section {
                section = name
                let text = writer.wrap(name, .group, to: widest)
                if y > 2 { y += 8 }
                picture.texts.append(
                    Text(
                        lines: text.lines, frame: CGRect(origin: CGPoint(x: start, y: y), size: text.size), words: .group,
                        ink: .quiet,
                        isCentered: false))
                right = max(right, start + text.size.width)
                y += text.size.height + 10
            }
            let middle = y + writer.height(.node) / 2
            first = first ?? middle
            last = middle
            picture.boxes.append(Box(frame: CGRect(x: line - 4.5, y: middle - 4.5, width: 9, height: 9), shape: .dot))
            picture.texts.append(
                Text(
                    lines: time.lines,
                    frame: CGRect(x: line - 18 - time.size.width, y: y, width: time.size.width, height: time.size.height),
                    words: .node,
                    ink: .accent))
            var low = y
            for event in moment.events {
                let text = writer.wrap(event, .row, to: widest)
                picture.texts.append(
                    Text(
                        lines: text.lines, frame: CGRect(origin: CGPoint(x: start, y: low), size: text.size), words: .row,
                        isCentered: false))
                right = max(right, start + text.size.width)
                low += text.size.height + 5
            }
            y = max(low - 5, y + time.size.height) + 18
        }
        if let first, last > first {
            picture.strokes.append(
                Stroke(steps: [.move(CGPoint(x: line, y: first)), .line(CGPoint(x: line, y: last))], isQuiet: true))
        }
        picture.size = CGSize(width: ceil(right), height: ceil(y - 16))
        return picture
    }

    // MARK: Mind map

    private static func tree(_ tree: DiagramTree, _ writer: Writer) -> DiagramPicture {
        var picture = DiagramPicture()
        let texts = tree.branches.map { writer.wrap($0.label, .node, to: 170) }
        let sizes = texts.map { CGSize(width: max(36, $0.size.width + 22), height: $0.size.height + 14) }
        var children: [[Int]] = tree.branches.map { _ in [] }, level = tree.branches.map { _ in 0 }
        for (index, branch) in tree.branches.enumerated() {
            guard let parent = branch.parent else { continue }
            children[parent].append(index)
            level[index] = level[parent] + 1
        }
        var columns: [CGFloat] = []
        for index in sizes.indices {
            while columns.count <= level[index] { columns.append(0) }
            columns[level[index]] = max(columns[level[index]], sizes[index].width)
        }
        var starts: [CGFloat] = [0]
        for width in columns { starts.append(starts[starts.count - 1] + width + 38) }
        // Children stand before their parent here, so each knows how much room its own need.
        var heights = sizes.map(\.height)
        for index in tree.branches.indices.reversed() where !children[index].isEmpty {
            let own = children[index].map { heights[$0] }.reduce(0, +) + CGFloat(children[index].count - 1) * 10
            heights[index] = max(heights[index], own)
        }
        var tops = heights.map { _ in CGFloat(0) }
        for index in tree.branches.indices {
            let own = children[index].map { heights[$0] }.reduce(0, +) + CGFloat(max(0, children[index].count - 1)) * 10
            var y = tops[index] + (heights[index] - own) / 2
            for child in children[index] {
                tops[child] = y
                y += heights[child] + 10
            }
        }
        for index in tree.branches.indices {
            let frame = CGRect(
                x: starts[level[index]], y: tops[index] + (heights[index] - sizes[index].height) / 2, width: sizes[index].width,
                height: sizes[index].height)
            picture.boxes.append(
                Box(frame: frame, shape: .round, tint: tree.branches[index].tint ?? (index == 0 ? .accent : nil)))
            picture.texts.append(Text(lines: texts[index].lines, frame: frame.insetBy(dx: 11, dy: 7), words: .node))
            guard let parent = tree.branches[index].parent else { continue }
            let from = picture.boxes[parent].frame, a = CGPoint(x: from.maxX, y: from.midY),
                b = CGPoint(x: frame.minX, y: frame.midY)
            // Straight until the widest box of the column ends, so a line never crosses its neighbors.
            let edge = starts[level[parent]] + columns[level[parent]], middle = (edge + b.x) / 2
            picture.strokes.append(
                Stroke(steps: [
                    .move(a), .line(CGPoint(x: edge, y: a.y)), .curve(CGPoint(x: middle, y: a.y), CGPoint(x: middle, y: b.y), b),
                ]))
        }
        picture.size = CGSize(width: ceil(picture.boxes.map(\.frame.maxX).max() ?? 0), height: ceil(heights.first ?? 0))
        return picture
    }
}

extension DiagramPicture.Step {
    func map(_ move: (CGPoint) -> CGPoint) -> Self {
        switch self {
        case .move(let a): .move(move(a))
        case .line(let a): .line(move(a))
        case .curve(let a, let b, let c): .curve(move(a), move(b), move(c))
        }
    }
}
