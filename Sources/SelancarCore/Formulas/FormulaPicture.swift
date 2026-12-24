import Foundation

/// Where every sign of a formula stands. The distances are those the font asks for, in parts of the size of its letters.
public struct FormulaPicture: Equatable, Sendable {
    public enum Face: Hashable, Sendable { case signs, words }

    public enum Mark: Equatable, Sendable {
        /// Begins at a point on its line.
        case text(String, Face, size: CGFloat, at: CGPoint)
        /// Signs of the font by their number: large ones, and those that are put together from pieces.
        case pieces([Piece], size: CGFloat, at: CGPoint)
        case bar(CGRect)
        case frame(CGRect)
        /// From the lower left to the upper right.
        case strike(CGRect)
    }

    public struct Piece: Equatable, Sendable {
        public var sign: UInt16
        public var offset: CGPoint
        public init(sign: UInt16, offset: CGPoint) { (self.sign, self.offset) = (sign, offset) }
    }

    /// How a sign or some words are drawn. Heights count up from the line they stand on.
    public struct Measure: Equatable, Sendable {
        public var width: CGFloat
        public var ascent: CGFloat
        public var descent: CGFloat
        /// How far it leans over its width at the top.
        public var lean: CGFloat
        /// Where the middle of an accent goes.
        public var top: CGFloat
        /// Where its ink begins and ends.
        public var ink: ClosedRange<CGFloat>

        public init(
            width: CGFloat, ascent: CGFloat, descent: CGFloat, lean: CGFloat = 0, top: CGFloat? = nil,
            ink: ClosedRange<CGFloat>? = nil
        ) {
            (self.width, self.ascent, self.descent, self.lean) = (width, ascent, descent, lean)
            self.top = top ?? width / 2
            self.ink = ink ?? 0...max(0, width)
        }
    }

    public struct Stretched: Equatable, Sendable {
        public var pieces: [Piece]
        public var measure: Measure
        public init(pieces: [Piece], measure: Measure) { (self.pieces, self.measure) = (pieces, measure) }
    }

    public protocol Ruler {
        func measure(_ text: String, _ face: Face, size: CGFloat) -> Measure
        /// The sign at least so high or wide. Nil when the font has only the one.
        func stretch(_ sign: String, to length: CGFloat, isWide: Bool, size: CGFloat) -> Stretched?
        /// The form of a sum that stands alone.
        func large(_ sign: String, size: CGFloat) -> Stretched?
    }

    public private(set) var marks: [Mark] = []
    public private(set) var width: CGFloat = 0
    /// From its line up, and down.
    public private(set) var ascent: CGFloat = 0
    public private(set) var descent: CGFloat = 0
    public var size: CGSize { CGSize(width: width, height: ascent + descent) }

    /// No answer needs more. The rest is not a formula somebody reads.
    public static let largest = CGSize(width: 6_000, height: 4_000)

    public init(_ formula: Formula, size: CGFloat, isAlone: Bool, ruler: some Ruler) throws(Formula.Problem) {
        let box = Setter(size: size, ruler: ruler).set(formula.part, isAlone ? .display : .text)
        guard box.width < Self.largest.width, box.ascent + box.descent < Self.largest.height else { throw .tooLarge }
        (marks, width, ascent, descent) = (box.marks, box.width, box.ascent, box.descent)
    }

    // MARK: Boxes

    /// A part that is set. It stands on a line at 0, and up is more.
    private struct Box {
        var marks: [Mark] = []
        var width: CGFloat = 0
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var lean: CGFloat = 0
        var top: CGFloat = 0
        /// One sign, whose scripts stand at the usual heights.
        var isSign = false

        var height: CGFloat { ascent + descent }

        mutating func add(_ box: Box, x: CGFloat = 0, y: CGFloat = 0) {
            marks += box.marks.map { $0.moved(x: x, y: y) }
            width = max(width, x + box.width)
            ascent = max(ascent, box.ascent + y)
            descent = max(descent, box.descent - y)
        }

        mutating func bar(_ rect: CGRect) {
            marks.append(.bar(rect))
            ascent = max(ascent, rect.maxY)
            descent = max(descent, -rect.minY)
        }
    }

    // MARK: Setting

    private struct Setter<R: Ruler> {
        let size: CGFloat
        let ruler: R

        private func em(_ style: Formula.Size) -> CGFloat { size * [1, 1, 0.7, 0.55][style.rawValue] }
        private func smaller(_ style: Formula.Size) -> Formula.Size { style == .display || style == .text ? .script : .small }
        /// The middle of a minus. Fractions and brackets are centered there.
        private static var axis: CGFloat { 0.258 }
        private static var rule: CGFloat { 0.06 }

        private func text(_ text: String, _ face: Face, _ style: Formula.Size) -> Box {
            let size = em(style), measure = ruler.measure(text, face, size: size)
            return Box(
                marks: text.isEmpty ? [] : [.text(text, face, size: size, at: .zero)], width: measure.width,
                ascent: max(0, measure.ascent), descent: max(0, measure.descent), lean: measure.lean, top: measure.top,
                isSign: true)
        }

        private func box(_ sign: Stretched, _ style: Formula.Size) -> Box {
            Box(
                marks: [.pieces(sign.pieces, size: em(style), at: .zero)], width: sign.measure.width, ascent: sign.measure.ascent,
                descent: sign.measure.descent, lean: sign.measure.lean, top: sign.measure.top)
        }

        /// Its middle at the height of a minus.
        private func centered(_ box: Box, _ style: Formula.Size) -> Box {
            var result = Box()
            result.add(box, y: Self.axis * em(style) - (box.ascent - box.descent) / 2)
            result.lean = box.lean
            result.top = box.top
            return result
        }

        private func bracket(_ sign: String, height: CGFloat, _ style: Formula.Size) -> Box {
            guard !sign.isEmpty else { return Box(width: 0.12 * em(style)) }
            let plain = text(sign, .signs, style)
            guard plain.height < height, let tall = ruler.stretch(sign, to: height, isWide: false, size: em(style)) else {
                return plain
            }
            return centered(box(tall, style), style)
        }

        func set(_ part: Formula.Part, _ style: Formula.Size) -> Box {
            let em = em(style)
            switch part {
            case .sign(let sign, _): return text(sign, .signs, style)
            case .words(let words): return text(words, .words, style)
            case .name(let name, _): return text(name, .words, style)
            case .large(let sign, _):
                guard style == .display, let large = ruler.large(sign, size: em) else {
                    return centered(text(sign, .signs, style), style)
                }
                return centered(box(large, style), style)
            case .row(let parts): return row(parts, style)
            case .space(let width): return Box(width: width * em)
            case .sized(let part, let size): return set(part, size)
            case .scripts(let base, let below, let above): return scripts(base, below, above, style)
            case .fraction(let top, let bottom, let hasLine, let own): return fraction(top, bottom, hasLine, own ?? style)
            case .root(let part, let degree): return root(part, degree, style)
            case .fence(let left, let part, let right): return fence(left, part, right, style)
            case .bracket(let sign, let size, _): return bracket(sign, height: size * em, style)
            case .middle(let sign): return bracket(sign, height: 0, style)
            case .grid(let rows, let grid): return self.grid(rows, grid, style)
            case .accent(let part, let sign, let isWide): return accent(part, sign, isWide, style)
            case .line(let part, let sign, let isAbove): return line(part, sign, isAbove, style)
            case .stack(let part, let above, let below):
                return limits(set(part, style), below: below, above: above, style)
            case .arrow(let sign, let above, let below):
                let top = above.map { set($0, smaller(style)) }, bottom = below.map { set($0, smaller(style)) }
                let width = max(top?.width ?? 0, bottom?.width ?? 0) + 0.7 * em
                let arrow =
                    ruler.stretch(sign, to: width, isWide: true, size: em).map { box($0, style) } ?? text(sign, .signs, style)
                return limits(arrow, below: below, above: above, style)
            case .boxed(let part):
                let inner = set(part, style), edge = 0.3 * em
                var result = Box()
                result.add(inner, x: edge)
                result.width += edge
                (result.ascent, result.descent) = (inner.ascent + edge, inner.descent + edge)
                result.marks.append(
                    .frame(CGRect(x: 0, y: -result.descent, width: result.width, height: result.height)))
                return result
            case .struck(let part):
                var result = set(part, style)
                result.marks.append(.strike(CGRect(x: 0, y: -result.descent, width: result.width, height: result.height)))
                return result
            }
        }

        // MARK: Rows

        private func kind(_ part: Formula.Part) -> Formula.Kind? {
            switch part {
            case .sign(_, let kind), .bracket(_, _, let kind): kind
            case .large, .name: .large
            case .scripts(let base, _, _), .stack(let base, _, _), .struck(let base), .line(let base, _, _): kind(base)
            case .fraction, .fence: .inner
            case .arrow, .middle: .relation
            case .space: nil
            default: .ordinary
            }
        }

        /// The room between two signs, in eighteenths. The larger ones are only there where there is room.
        private static func room(_ left: Formula.Kind, _ right: Formula.Kind, isSmall: Bool) -> CGFloat {
            switch (left, right) {
            case (.ordinary, .large), (.large, .ordinary), (.large, .large), (.close, .large), (.inner, .large): return 3
            case _ where isSmall: return 0
            case (.open, _): return 0
            case (.punctuation, _): return 3
            case (_, .close): return 0
            case (.relation, .relation), (.relation, .punctuation): return 0
            case (.relation, _), (_, .relation): return 5
            case (.binary, _), (_, .binary): return 4
            case (.inner, _): return 3
            case (_, .inner): return 3
            default: return 0
            }
        }

        private func row(_ parts: [Formula.Part], _ style: Formula.Size) -> Box {
            if parts.count == 1 { return set(parts[0], style) }
            var kinds = parts.map(kind)
            // A minus without anything before it is a sign, not a calculation.
            var last: Formula.Kind?
            for (index, kind) in kinds.enumerated() {
                guard let kind else { continue }
                if kind == .binary, last.map({ [.binary, .large, .relation, .open, .punctuation].contains($0) }) ?? true {
                    kinds[index] = .ordinary
                }
                if [.relation, .close, .punctuation].contains(kind), last == .binary,
                    let before = kinds[..<index].lastIndex(where: { $0 != nil })
                {
                    kinds[before] = .ordinary
                }
                last = kinds[index]
            }
            if last == .binary, let index = kinds.lastIndex(where: { $0 != nil }) { kinds[index] = .ordinary }

            var result = Box(), x: CGFloat = 0
            var left: Formula.Kind?
            let isSmall = style == .script || style == .small
            for (index, part) in parts.enumerated() {
                let box = set(part, style)
                if let kind = kinds[index] {
                    if let left { x += Self.room(left, kind, isSmall: isSmall) / 18 * em(style) }
                    left = kind
                }
                result.add(box, x: x)
                x += box.width
                // A letter that leans gets room before what stands upright.
                if box.lean > 0, index + 1 < parts.count, case .sign(_, .ordinary) = parts[index + 1] {
                } else {
                    x += box.lean * 0.6
                }
            }
            result.width = max(0, x)
            return result
        }

        // MARK: Above and below

        private func scripts(
            _ base: Formula.Part, _ below: Formula.Part?, _ above: Formula.Part?, _ style: Formula.Size
        ) -> Box {
            var hasLimits = false, isLarge = false
            switch base {
            case .large(_, let limits): (hasLimits, isLarge) = (limits, true)
            case .name(_, let limits): hasLimits = limits
            case .line(_, "⏞", _), .line(_, "⏟", _): return limits(set(base, style), below: below, above: above, style)
            default: break
            }
            let box = set(base, style)
            if hasLimits, style == .display { return limits(box, below: below, above: above, style) }
            let em = em(style), small = smaller(style), smallEm = self.em(small)
            let isPrimes = if case .sign(let sign, _)? = above { sign.first == "′" } else { false }
            let top = above.map { set($0, isPrimes ? style : small) }, bottom = below.map { set($0, small) }
            var up: CGFloat = 0, down: CGFloat = 0
            if let top {
                up = max(isPrimes ? 0 : 0.36 * em, top.descent + 0.12 * em)
                if !box.isSign { up = max(up, box.ascent - (isPrimes ? 0.7 * em : 0.23 * smallEm)) }
                if isPrimes, box.isSign { up = max(0, box.ascent - 0.7 * em) }
            }
            if let bottom {
                down = max(0.21 * em, bottom.ascent - 0.368 * em)
                if !box.isSign { down = max(down, box.descent + 0.16 * smallEm) }
            }
            if let top, let bottom {
                let gap = (up - top.descent) - (bottom.ascent - down)
                if gap < 0.15 * em { down += 0.15 * em - gap }
            }
            var result = Box()
            result.add(box)
            // An integral leans so much that what is below it moves in.
            let right = box.width + (isLarge ? 0 : box.lean), left = isLarge ? box.width - box.lean : box.width
            if let top { result.add(top, x: right, y: up) }
            if let bottom { result.add(bottom, x: left, y: -down) }
            result.width += 0.04 * em
            return result
        }

        private func limits(_ box: Box, below: Formula.Part?, above: Formula.Part?, _ style: Formula.Size) -> Box {
            let small = smaller(style), em = em(style)
            let top = above.map { set($0, small) }, bottom = below.map { set($0, small) }
            let width = max(box.width, top?.width ?? 0, bottom?.width ?? 0)
            var result = Box()
            result.add(box, x: (width - box.width) / 2)
            if let top { result.add(top, x: (width - top.width) / 2 + box.lean / 2, y: box.ascent + 0.135 * em + top.descent) }
            if let bottom {
                result.add(bottom, x: (width - bottom.width) / 2 - box.lean / 2, y: -(box.descent + 0.135 * em + bottom.ascent))
            }
            // What leans out at the left would lie on what comes before.
            let first = min(0, (width - (bottom?.width ?? 0)) / 2 - box.lean / 2)
            guard first < 0, bottom != nil else { return result }
            var moved = Box()
            moved.add(result, x: -first)
            return moved
        }

        private func fraction(_ top: Formula.Part, _ bottom: Formula.Part, _ hasLine: Bool, _ style: Formula.Size) -> Box {
            let inner: Formula.Size = style == .display ? .text : smaller(style)
            let above = set(top, inner), below = set(bottom, inner)
            let em = em(style), isAlone = style == .display
            let rule = hasLine ? Self.rule * em : 0, axis = Self.axis * em
            let gap = (hasLine ? (isAlone ? 0.15 : 0.08) : (isAlone ? 0.15 : 0.08)) * em
            let up = max((isAlone ? 0.64 : 0.5) * em, axis + rule / 2 + gap + above.descent)
            let down = max((isAlone ? 0.64 : 0.45) * em, below.ascent + gap + rule / 2 - axis)
            let edge = (hasLine ? 0.08 : 0) * em, width = max(above.width, below.width) + 2 * edge, side = 0.06 * em
            var result = Box()
            result.add(above, x: side + (width - above.width) / 2, y: up)
            result.add(below, x: side + (width - below.width) / 2, y: -down)
            if hasLine { result.bar(CGRect(x: side, y: axis - rule / 2, width: width, height: rule)) }
            result.width = width + 2 * side
            return result
        }

        private func root(_ part: Formula.Part, _ degree: Formula.Part?, _ style: Formula.Size) -> Box {
            let inner = set(part, style), em = em(style), rule = Self.rule * em
            let gap = (style == .display ? 0.17 : 0.085) * em
            // Roots beside each other look alike when they are at least as high as a letter with its lower part.
            let ascent = max(inner.ascent, 0.5 * em), descent = max(inner.descent, 0.1 * em)
            let height = ascent + descent + gap + rule
            let sign = ruler.stretch("√", to: height, isWide: false, size: em).map { box($0, style) } ?? text("√", .signs, style)
            // A sign that is too high shares what is too much between above and below.
            let extra = max(0, sign.height - height) / 2, top = ascent + gap + extra + rule
            var result = Box(), x: CGFloat = 0
            if let degree {
                let small = set(degree, .small)
                let bottom = top - sign.height
                x = max(0, 0.065 * em + small.width - 0.335 * em)
                result.add(small, x: max(0, x - small.width + 0.335 * em), y: bottom + 0.55 * sign.height + small.descent)
            }
            result.add(sign, x: x, y: top - sign.ascent)
            x += sign.width
            result.bar(CGRect(x: x - 0.01 * em, y: top - rule, width: inner.width + inner.lean + 0.06 * em, height: rule))
            result.add(inner, x: x)
            result.width = x + inner.width + inner.lean + 0.1 * em
            result.ascent += 0.05 * em
            return result
        }

        private func fence(_ left: String, _ part: Formula.Part, _ right: String, _ style: Formula.Size) -> Box {
            let em = em(style), axis = Self.axis * em
            let hasMiddle =
                if case .row(let parts) = part { parts.contains { if case .middle = $0 { true } else { false } } } else { false }
            var inner = set(part, style)
            let half = max(inner.ascent - axis, inner.descent + axis)
            // It may be a little lower than what it holds.
            let height = max(2 * half * 0.92, 2 * half - 0.4 * em)
            if hasMiddle, case .row(let parts) = part {
                inner = row(
                    parts.map { if case .middle(let sign) = $0 { .bracket(sign, height / em, .relation) } else { $0 } }, style)
            }
            var result = Box()
            let begin = bracket(left, height: height, style), end = bracket(right, height: height, style)
            result.add(begin)
            result.add(inner, x: begin.width)
            result.add(end, x: begin.width + inner.width)
            return result
        }

        // MARK: Signs over and under

        private func accent(_ part: Formula.Part, _ sign: String, _ isWide: Bool, _ style: Formula.Size) -> Box {
            var base = set(part, style)
            let em = em(style)
            let over: Box, ink: ClosedRange<CGFloat>
            if isWide, let wide = ruler.stretch(sign, to: base.width * 0.9, isWide: true, size: em) {
                (over, ink) = (box(wide, style), wide.measure.ink)
            } else {
                (over, ink) = (text(sign, .signs, style), ruler.measure(sign, .signs, size: em).ink)
            }
            let middle = base.isSign ? base.top : base.width / 2 + base.lean / 2
            let x = middle - (ink.lowerBound + ink.upperBound) / 2, y = max(0, base.ascent - 0.48 * em)
            base.marks += over.marks.map { $0.moved(x: x, y: y) }
            base.ascent = max(base.ascent, over.ascent + y)
            base.isSign = false
            return base
        }

        private func line(_ part: Formula.Part, _ sign: String, _ isAbove: Bool, _ style: Formula.Size) -> Box {
            let base = set(part, style), em = em(style), gap = 0.12 * em
            var result = Box()
            result.add(base)
            result.lean = base.lean
            if sign == "\u{305}" || sign == "\u{332}" {
                let rule = Self.rule * em
                result.bar(
                    CGRect(
                        x: 0.04 * em, y: isAbove ? base.ascent + gap : -base.descent - gap - rule,
                        width: max(0, base.width + base.lean - 0.08 * em), height: rule))
                return result
            }
            guard let wide = ruler.stretch(sign, to: base.width, isWide: true, size: em) else { return result }
            let over = box(wide, style), middle = (wide.measure.ink.lowerBound + wide.measure.ink.upperBound) / 2
            // Its lowest ink may lie high over its own line.
            let y = isAbove ? base.ascent + gap * 0.7 + over.descent : -base.descent - gap * 0.7 - over.ascent
            let width = max(base.width, over.width)
            var moved = Box()
            moved.add(result, x: (width - base.width) / 2)
            moved.marks += over.marks.map { $0.moved(x: width / 2 - middle, y: y) }
            moved.width = width
            moved.ascent = max(moved.ascent, y + over.ascent)
            moved.descent = max(moved.descent, over.descent - y)
            return moved
        }

        // MARK: Lines and columns

        private func grid(_ rows: [[Formula.Part]], _ grid: Formula.Grid, _ style: Formula.Size) -> Box {
            let inner: Formula.Size =
                switch grid {
                case .aligned, .centered: style
                case .small: smaller(style)
                default: style == .display ? .text : style
                }
            let em = em(inner), count = rows.map(\.count).max() ?? 0
            let cells = rows.map { row in
                row.enumerated().map { column, part in
                    // What begins with a sign after the place where lines meet keeps the room before it.
                    if grid == .aligned, column % 2 == 1 { return set(.row([.sign("", .ordinary)] + Self.parts(part)), inner) }
                    return set(part, inner)
                }
            }
            let widths = (0..<count).map { column in cells.compactMap { column < $0.count ? $0[column].width : nil }.max() ?? 0 }
            func gap(after column: Int) -> CGFloat {
                switch grid {
                case .aligned: column % 2 == 0 ? 0 : 2 * em
                case .small: 0.5 * em
                default: 1 * em
                }
            }
            func isLeft(_ column: Int) -> CGFloat {
                switch grid {
                case .aligned: return column % 2 == 0 ? (count == 1 ? 0 : 1) : 0
                case .cases: return 0
                case .columns(let columns):
                    let letters = Array(columns)
                    return column < letters.count ? (letters[column] == "l" ? 0 : letters[column] == "r" ? 1 : 0.5) : 0.5
                default: return 0.5
                }
            }
            let apart = (grid == .small ? 1.15 : grid == .aligned || grid == .centered ? 1.5 : 1.3) * em, space = 0.25 * em
            var result = Box(), y: CGFloat = 0, below: CGFloat = 0
            for (index, row) in cells.enumerated() {
                let ascent = row.map(\.ascent).max() ?? 0
                if index > 0 { y -= max(apart, below + space + ascent) }
                below = row.map(\.descent).max() ?? 0
                var x: CGFloat = 0
                for (column, cell) in row.enumerated() {
                    result.add(cell, x: x + (widths[column] - cell.width) * isLeft(column), y: y)
                    x += widths[column] + gap(after: column)
                }
            }
            result.width = widths.reduce(0, +) + (0..<max(0, count - 1)).reduce(0) { $0 + gap(after: $1) }
            return cells.count == 1 ? result : centered(result, style)
        }

        private static func parts(_ part: Formula.Part) -> [Formula.Part] {
            if case .row(let parts) = part { parts } else { [part] }
        }
    }
}

extension FormulaPicture.Mark {
    fileprivate func moved(x: CGFloat, y: CGFloat) -> Self {
        func moved(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x + x, y: point.y + y) }
        return switch self {
        case .text(let text, let face, let size, let at): .text(text, face, size: size, at: moved(at))
        case .pieces(let pieces, let size, let at): .pieces(pieces, size: size, at: moved(at))
        case .bar(let rect): .bar(rect.offsetBy(dx: x, dy: y))
        case .frame(let rect): .frame(rect.offsetBy(dx: x, dy: y))
        case .strike(let rect): .strike(rect.offsetBy(dx: x, dy: y))
        }
    }
}
